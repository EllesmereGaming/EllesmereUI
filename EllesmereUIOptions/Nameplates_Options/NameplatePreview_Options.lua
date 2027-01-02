if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  Nameplates_Options\NameplatePreview_Options.lua
--  Nameplates options: the enemy nameplate preview in the content header of
--  the Display page (BuildNameplatePreview) and, drawn as the target, the
--  focus or the hovered plate, of the Target, Focus & Hover page
--  (ns.NPO_BuildTFHHeader). Definitions only; the shared helpers come from
--  ns._NPO_OptEnv (filled by EUI_Nameplates_Options.lua).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUINameplates"]
if not ns then return end  -- module disabled: no options page

-- The options page frame pool (EllesmereUI_FramePool.lua): under page reuse the
-- preview is built into the page's kept header root, and every frame the preview
-- makes there is handed back to the header's next build.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- The name slot's Strata, as on the live plate: a slot's text host sits at
-- level 900 in the slot's strata and the aura icons at 800 in MEDIUM (HIGH with
-- Raise Strata). MEDIUM keeps the name where the preview's text tier puts it
-- (over the auras, under raised ones); LOW and BACKGROUND draw it under every
-- aura, HIGH and up over raised auras too, its raid marker with it. Preview
-- levels over the health bar: text +10/+11, auras +9, raised auras +13 (their
-- duration text +15). The refresh re-parents the name and its marker to the
-- text tier before this runs, so MEDIUM needs nothing.
local function PreviewNameStrata(pf, health, nameFS, nameRaidFrame, strata)
    if strata == "MEDIUM" then return end
    local low = (strata == "BACKGROUND" or strata == "LOW")
    local key = low and "_npNameLowHost" or "_npNameHighHost"
    local host = pf[key]
    if not host then
        host = CreateFrame("Frame", nil, pf)
        host:SetAllPoints(health)
        pf[key] = host
    end
    host:SetFrameLevel(health:GetFrameLevel() + (low and 7 or 16))
    nameFS:SetParent(host)
    if nameRaidFrame:IsShown() then
        nameRaidFrame:SetParent(host)
        nameRaidFrame:SetFrameLevel(host:GetFrameLevel() + 1)
    end
end

-- Core Positions chains in the preview (mirror ns.NP_CoreChain in
-- EUI_Nameplates_AuraContainers.lua): a slot holding two or more elements lays
-- them out one after another in its order (<pos>SlotOrder),
-- <pos>SlotElementSpacing apart (unset: the first aura row's gap in that order,
-- else the global aura spacing). The first shown element keeps the spot the
-- refresh gave it (at Top and Bottom the first aura row, which stays centred:
-- the elements before it in the order hang off its left edge); each later one
-- hangs off the one before it, keeping its own height (an icon centred on the
-- bar, a row on the bar's bottom). A chained aura row is laid out icon by icon
-- from its pinned end. Fills cx.sideEnd[side] with a side chain's outermost
-- element that meets the target arrows' span ({ frame, y, h }: the frame, its
-- bottom over the bar's bottom, its height), for the arrows to hug.
-- cx: DBVal, defaults, barH, arrowH, debuffY, rows[id] = { list, count, sz, h,
-- gap, slot }, icons[id] = { frame, slot, sz } (sz: the element's height; a
-- faction riding an indicator is slot "none" there), classFaction,
-- factionFrame, sideEnd. A saved order that holds "quest" but not "questtext"
-- reads the Quest Objective Text right after the Quest Indicator, as live.
local CHAIN_MEMBER = { debuffs = "debuffs", buffs = "buffs", ccs = "ccs", raidmarker = "raidmarker",
    rare = "class", quest = "quest", questtext = "qtext", faction = "faction" }
local CHAIN_DEFAULT = { "debuffs", "buffs", "ccs", "raidmarker", "rare", "quest", "questtext", "faction" }
local CHAIN_POS = { "top", "right", "left", "topright", "topleft", "bottom" }
local function ChainPreview(cx)
    local DBVal, defaults = cx.DBVal, cx.defaults
    local barH = cx.barH
    cx.sideEnd.left, cx.sideEnd.right = nil, nil
    local a0, a1 = (barH - cx.arrowH) / 2, (barH + cx.arrowH) / 2
    for _, pos in ipairs(CHAIN_POS) do
        -- The slot's members in its order.
        local members, seen = {}, {}
        local function take(id)
            if seen[id] then return end
            seen[id] = true
            local r, ic = cx.rows[id], cx.icons[id]
            if r and DBVal("independentAuraPositions") and DBVal("auraPositionSchema") == 2 then return end
            local at = (r and r.slot) or (ic and ic.slot) or "none"
            if at == pos then members[#members + 1] = id end
        end
        local src = DBVal(pos .. "SlotOrder")
        if type(src) == "string" then
            local noQText = not string.find(src, "questtext", 1, true)
            for key in string.gmatch(src, "[^,]+") do
                if CHAIN_MEMBER[key] then take(CHAIN_MEMBER[key]) end
                if key == "quest" and noQText then take("qtext") end
            end
        end
        for i = 1, #CHAIN_DEFAULT do take(CHAIN_MEMBER[CHAIN_DEFAULT[i]]) end
        if #members >= 2 then
            local yOff = DBVal(pos .. "SlotYOffset") or 0
            local side = (pos == "left" or pos == "right")
            local corner = (pos == "topleft" or pos == "topright")
            -- The shown members: a row (list, count, sz, h, gap) or an icon (frame, sz),
            -- with the bottom edge its own placement gives it over the slot's reference.
            local shown = {}
            for i = 1, #members do
                local id = members[i]
                local r = cx.rows[id]
                if r then
                    local base = 0
                    if side then base = yOff elseif corner then base = cx.debuffY + yOff end
                    shown[#shown + 1] = { id = id, row = r, base = base }
                else
                    local ic = cx.icons[id]
                    local f = ic.frame
                    -- Rare/Quest + Faction with no indicator: the badge stands in for them.
                    if id == "class" and not f:IsShown() and cx.classFaction
                        and not cx.icons.quest.frame:IsShown() then
                        f = cx.factionFrame
                    end
                    if f:IsShown() then
                        local base = 0
                        if side then base = yOff + barH / 2 - ic.sz / 2
                        elseif corner then base = ((id == "raidmarker") and 0 or 2) + yOff end
                        shown[#shown + 1] = { id = id, frame = f, sz = ic.sz, base = base }
                    end
                end
            end
            local k = #shown
            if k > 0 then
                local s = DBVal(pos .. "SlotElementSpacing")
                if type(s) ~= "number" then
                    s = nil
                    for i = 1, #members do
                        local r = cx.rows[members[i]]
                        if r then s = r.gap; break end
                    end
                    s = s or DBVal("auraSpacing") or defaults.auraSpacing
                end
                local dir = "right"
                if pos == "left" then dir = "left"
                elseif corner then
                    local g = DBVal(pos .. "SlotGrowth") or defaults[pos .. "SlotGrowth"]
                    if g == "up" or g == "left" then dir = g end
                end
                local centred = (pos == "top" or pos == "bottom")
                local pivot = 1
                if centred then
                    for i = 1, k do
                        if shown[i].row then pivot = i; break end
                    end
                end
                -- A member's outer frame in direction d: a row the refresh placed grows
                -- outward from its first icon, so its last is the outer one; a row the
                -- chain pinned leftward is pinned at its last icon, so its first is.
                local function Outer(m, d)
                    if not m.row then return m.frame end
                    if d == "left" and m.pinned then return m.row.list[1] end
                    return m.row.list[m.row.count]
                end
                -- Hangs member m off prev (member j's outer frame) in direction d.
                local function Place(m, j, prev, d)
                    local dy = m.base - shown[j].base
                    local r = m.row
                    local pin = m.frame
                    if r then
                        pin = (d == "left") and r.list[r.count] or r.list[1]
                        m.pinned = true
                    end
                    pin:ClearAllPoints()
                    if d == "up" then
                        local sd = (pos == "topleft") and "LEFT" or "RIGHT"
                        pin:SetPoint("BOTTOM" .. sd, prev, "TOP" .. sd, 0, s)
                    elseif pos == "bottom" then
                        if d == "left" then pin:SetPoint("TOPRIGHT", prev, "TOPLEFT", -s, 0)
                        else pin:SetPoint("TOPLEFT", prev, "TOPRIGHT", s, 0) end
                    elseif d == "left" then
                        pin:SetPoint("BOTTOMRIGHT", prev, "BOTTOMLEFT", -s, dy)
                    else
                        pin:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", s, dy)
                    end
                    if not r then return end
                    -- The row's other icons, from the pinned one.
                    local sp = r.gap + r.sz
                    for n = 1, r.count do
                        local f = r.list[n]
                        if f ~= pin then
                            f:ClearAllPoints()
                            if d == "up" then
                                f:SetPoint("BOTTOMLEFT", pin, "BOTTOMLEFT", 0, (n - 1) * (sp - r.sz + r.h))
                            elseif d == "left" then
                                f:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", -(r.count - n) * sp, 0)
                            else
                                f:SetPoint("BOTTOMLEFT", pin, "BOTTOMLEFT", (n - 1) * sp, 0)
                            end
                        end
                    end
                end
                for i = pivot + 1, k do
                    Place(shown[i], i - 1, Outer(shown[i - 1], dir), dir)
                end
                if centred then
                    for i = pivot - 1, 1, -1 do
                        local pm = shown[i + 1]
                        local prev = (i + 1 == pivot) and (pm.row and pm.row.list[1] or pm.frame) or Outer(pm, "left")
                        Place(shown[i], i + 1, prev, "left")
                    end
                end
                if side then
                    for i = k, 1, -1 do
                        local m = shown[i]
                        local y, h = m.base, m.row and m.row.h or m.sz
                        if y < a1 and a0 < y + h then
                            cx.sideEnd[pos] = { frame = Outer(m, dir), y = y, h = h }
                            break
                        end
                    end
                end
            end
        end
    end
end

-- Deterministic Class Power top push matching runtime GetClassPowerTopPush
-- (EUI_Nameplates_ClassPower.lua): square-footprint shapes use pip width (8)
-- instead of pip height (3), include classPowerYOffset, and include the
-- Forever Energy bar height, gap, and positive outer Y offset when active.
local CP_TOP_SQUARE = { square = true, circle = true, diamond = true, hexagon = true, shield = true }
function ns.NPO_ClassPowerTopPush(db, defaults, energyOn)
    local function val(key)
        if db and db[key] ~= nil then return db[key] end
        return defaults and defaults[key]
    end
    if val("showClassPower") ~= true then return 0 end
    if (val("classPowerPos") or "bottom") ~= "top" then return 0 end
    local cpScale = val("classPowerScale") or 1
    local cpYOff = val("classPowerYOffset") or 0
    local cpShape = val("classPowerShape") or "rectangle"
    local sq = (ns.CP_SHAPE and ns.CP_SHAPE.SQUARE) or CP_TOP_SQUARE
    local h = (sq and sq[cpShape]) and 8 or 3
    local push = h * cpScale + cpYOff
    if energyOn then
        local cpGap = val("classPowerGap") or 0
        push = push + (val("classPowerEnergyHeight") or 0) + math.max(cpGap * cpScale, 1)
        if (val("classPowerEnergyAnchor") or "outer") ~= "inner" then
            push = push + math.max(val("classPowerEnergyYOffset") or 0, 0)
        end
    end
    return push
end

-- Core Text slot colors by the slot's Text Coloring mode. The preview is a
-- hostile NPC at the player's level: Hostility / Class shows the Hostile name
-- color, Level Difficulty that level's difficulty color (friendly levels
-- included, as the player stands in for the mob), Custom the slot color.
-- File level, so the custom text popup (DisplayLayout_Options.lua) shares it
-- without holding a preview build. PV_LVL_COLOR is reused by every level read.
local PV_LVL_COLOR = { r = 1, g = 1, b = 1 }
function ns.NPO_PreviewSlotColor(slotKey, dbOverride)
    local env = ns._NPO_OptEnv
    local db, defaults = dbOverride or env.DB(), env.defaults
    local mode = ns.NP_SlotColorMode(slotKey, db)
    if mode == "class" then
        return (db and db.enemyNameHostileColor) or defaults.hostile
    elseif mode == "level" then
        local r, g, b = EllesmereUI.GetLevelColor("player", UnitEffectiveLevel("player"), true)
        if r then
            PV_LVL_COLOR.r, PV_LVL_COLOR.g, PV_LVL_COLOR.b = r, g, b
            return PV_LVL_COLOR
        end
    end
    return (db and db[slotKey .. "Color"]) or defaults[slotKey .. "Color"]
end

--- Build the nameplate preview in the content header area: an exact 1:1
--- replica of a real enemy nameplate (same pixel sizes, anchors, fonts,
--- borders; no glow, no added effects).
--- @param parent  Frame   contentHeaderFrame
--- @param parentW number  available width
--- @param mode    string? "target" | "focus" | "hover": the plate in that state, drawn
---                        bare: its health bar, its texts and the state's own effects
---                        (no cast bar, no Core Positions element, no class resource)
---                        (the Target, Focus & Hover page's preview, kept in
---                        optState.tfhPreview); nil: an untargeted plate (the
---                        Display page's, kept in optState.activePreview)
--- @param standalone boolean? render without updating the options header
--- @return number height consumed
--- @return Frame preview
local function BuildNameplatePreview(parent, parentW, mode, standalone, profileSource)
    local env = ns._NPO_OptEnv
    local ADDON_NAME, BAR_W, DB, DBVal = env.ADDON_NAME, env.BAR_W, env.DB, env.DBVal
    if profileSource then
        DB = profileSource
        DBVal = function(key)
            local db = DB()
            if db[key] ~= nil then return db[key] end
            return env.defaults[key]
        end
    end
    local defaults, displayCastIcons, GetNPOptOutline, NAME_RAID_MARKER_GAP = env.defaults, env.displayCastIcons, env.GetNPOptOutline, env.NAME_RAID_MARKER_GAP
    local optState, pcall, PP, RandomizePreviewValues = env.optState, env.pcall, env.PP, env.RandomizePreviewValues
    local SetPVFont = env.SetPVFont
    local FONT_PATH = (EllesmereUI.GetFontPath("nameplates")) or DBVal("font")

    -- Constants matching the real addon exactly
    local CAST_H = 17
    local BORDER_CORNER = 6
    local BORDER_TEX = "Interface\\AddOns\\EllesmereUINameplates\\Media\\border-colorless.png"

    -- Container sized in Update()
    local pf = CreateFrame("Frame", nil, parent)

    -- Scale so the preview matches real nameplate size: real plates render at UIParent's effective scale, the panel's is smaller; this ratio keeps pixel values (bar/font/icon) physically sized, and Snap() still works via pf:GetEffectiveScale().
    local previewScale = UIParent:GetEffectiveScale() / parent:GetEffectiveScale()
    pf:SetScale(previewScale)
    pf:SetPoint("TOP", parent, "TOP", 0, 0)
    -- parentW in preview-local coordinates (used for centering the bar)
    local localParentW = parentW / previewScale

    -- Pixel-snap helper for the preview's scale; defined early so AddBorder and CreatePreviewBorderSet can use it.
    local function IsDragging()
        return EllesmereUI._sliderDragging and EllesmereUI._sliderDragging > 0
    end

    local function Snap(val)
        local s = pf:GetEffectiveScale()
        return math.floor(val * s + 0.5) / s
    end

    -- 1px in preview-scale coordinates (used for borders and icon insets)
    local px = Snap(1)

    -- Icon textures whose insets (px, -px) need refreshing when scale changes
    local _insetIcons = {}

    -- 1px black border helper uses Snap(), not PixelUtil (screen-pixel snap that can disagree with the preview's own grid); returns a refresh fn that re-snaps sizes on scale change.
    local _borderRefreshers = {}
    local function AddBorder(f)
        local function mkB()
            local x = f:CreateTexture(nil, "OVERLAY", nil, 7)
            x:SetColorTexture(0, 0, 0, 1)
            if x.SetSnapToPixelGrid then x:SetSnapToPixelGrid(false); x:SetTexelSnappingBias(0) end
            return x
        end
        local px = Snap(1)
        local t = mkB(); t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); t:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); t:SetHeight(px)
        local b = mkB(); b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0); b:SetHeight(px)
        -- Vertical edges inset between horizontal edges to avoid corner overlap
        local l = mkB(); l:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, 0); l:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 0, 0); l:SetWidth(px)
        local r = mkB(); r:SetPoint("TOPRIGHT", t, "BOTTOMRIGHT", 0, 0); r:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", 0, 0); r:SetWidth(px)
        f._euiIconEdges = { t, b, l, r }
        _borderRefreshers[#_borderRefreshers + 1] = function()
            local npx = Snap(1)
            t:SetHeight(npx); b:SetHeight(npx)
            l:SetWidth(npx);  r:SetWidth(npx)
        end
    end

    -- Disable WoW's automatic pixel snapping on a texture (prevents sub-pixel jitter vs borders)
    local UnsnapTex = EllesmereUI.PP.DisablePixelSnap

    -- Health bar the central anchor for everything
    local health = CreateFrame("StatusBar", nil, pf)
    health:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    UnsnapTex(health:GetStatusBarTexture())
    -- Preview constants packed to reduce upvalue count
    local PV_CONST = {
        FAKE_MAX_HP = 10000,
        DEBUFF_COUNT = 2,
        BUFF_COUNT = 1,
        CC_COUNT = 1,
    }
    -- There is one preview buff slot, so it shows the type THIS character
    -- removes -- and nil (no glow at all) for a character with no
    -- offensive dispel, which is what their nameplates will do.
    local function PreviewDispelType()
        local magic, enrage = false, false
        if ns.GetOffensiveDispelTypes then magic, enrage = ns.GetOffensiveDispelTypes() end
        if magic then return "magic" end
        if enrage then return "enrage" end
        return nil
    end
    if not optState._previewHpPct then RandomizePreviewValues() end
    local previewHpPct = optState._previewHpPct
    local previewHpVal = math.floor(PV_CONST.FAKE_MAX_HP * previewHpPct / 100)
    health:SetMinMaxValues(0, PV_CONST.FAKE_MAX_HP)
    health:SetValue(previewHpVal)
    health:SetFrameLevel(pf:GetFrameLevel() + 10)
    health:SetStatusBarColor(0.85, 0.20, 0.20, 1)

    local healthBG = health:CreateTexture(nil, "BACKGROUND")
    healthBG:SetAllPoints()
    local _hbg = (DB() and DB().bgColor) or defaults.bgColor
    local _hba = (DBVal("bgAlpha") or defaults.bgAlpha)
    healthBG:SetColorTexture(_hbg.r, _hbg.g, _hbg.b, _hba)
    UnsnapTex(healthBG)

    -- Hash line on preview health bar
    local previewHashLine = health:CreateTexture(nil, "OVERLAY", nil, 3)
    previewHashLine:SetColorTexture(1, 1, 1, 0.8)
    UnsnapTex(previewHashLine)
    previewHashLine:SetWidth(Snap(2))
    previewHashLine:SetPoint("TOP", health, "TOP", 0, 0)
    previewHashLine:SetPoint("BOTTOM", health, "BOTTOM", 0, 0)
    previewHashLine:Hide()

    -- Absorb preview: the live plates' own clip-frame bars and placement
    -- (ns.NP_BuildAbsorbBars), so the preview draws exactly what plates do.
    -- Clamped like the live plates' mask (EUI_Nameplates_PlatePool.lua), so it bounds the bar.
    local absorbMask = health:CreateMaskTexture()
    absorbMask:SetAllPoints(health)
    absorbMask:SetTexture("Interface\\Buttons\\WHITE8X8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "NEAREST")
    local pvAbs = {}
    ns.NP_BuildAbsorbBars(pvAbs, health, absorbMask)
    local function ApplyPreviewAbsorbStyle()
        local style = DBVal("absorbStyle") or "blizzard"
        local tex = ns.NP_ABSORB_STYLE_TEX[style] or ns.ResolveOverlayTexPath(style) or ns.NP_ABSORB_STYLE_TEX.blizzard
        local alpha = DBVal("absorbAlpha")
        if alpha then
            alpha = alpha / 100
        elseif style == "clean" then
            alpha = (DBVal("absorbCleanAlpha") or 30) / 100
        else
            alpha = ns.NP_ABSORB_STYLE_ALPHA[style] or 0.8
        end
        local r, g, b = 1, 1, 1
        if style ~= "blizzard" then
            local c = (DB() and DB().absorbColor) or defaults.absorbColor or { r = 1, g = 1, b = 1 }
            r, g, b = c.r, c.g, c.b
        end
        for _, bar in ipairs({ pvAbs.absorb, pvAbs.absorbForward }) do
            bar:SetStatusBarTexture(tex)
            bar:SetStatusBarColor(r, g, b, alpha)
            local fill = bar:GetStatusBarTexture()
            if fill then fill:SetDrawLayer("ARTWORK", 1); fill:AddMaskTexture(absorbMask) end
        end
    end
    local function ToggleAbsorbPreview()
        if optState.showAbsorbPreview then
            local mode = DBVal("absorbEdgeMode") or "overlay"
            -- A shield smaller than the empty health (preview health is
            -- 60-75%), so each placement draws somewhere different: past the
            -- health edge, back over it, or at either end of the bar. A shield
            -- past empty health would draw Overlay and From Right Edge alike.
            local shield = 0.15
            ns.NP_SizeAbsorbBars(pvAbs, health:GetWidth(), health:GetHeight())
            if pvAbs._absEdge ~= mode or pvAbs._absFill ~= health:GetStatusBarTexture() then
                ns.NP_LayoutAbsorbBars(pvAbs, health, mode)
            end
            ApplyPreviewAbsorbStyle()
            pvAbs.absorb:SetMinMaxValues(0, 1)
            pvAbs.absorb:SetValue(shield)
            pvAbs._absCurClip:Show()
            if pvAbs._absFwOn then
                pvAbs.absorbForward:SetMinMaxValues(0, 1)
                pvAbs.absorbForward:SetValue(shield)
                pvAbs._absMissClip:Show()
            end
        else
            pvAbs._absCurClip:Hide()
            pvAbs._absMissClip:Hide()
        end
    end

    -- Bar texture applied directly via SetStatusBarTexture (no overlay); updated in the preview refresh below.

    local BORDER_TEX_SIMPLE = "Interface\\AddOns\\EllesmereUINameplates\\Media\\border-simple.png"

    -- Wrapper frame around the health bar: a plain Frame (not StatusBar) so the image border parented to it never interacts with StatusBar internals; sized to match the health bar exactly.
    local healthWrapper = CreateFrame("Frame", nil, pf)
    healthWrapper:SetFrameLevel(health:GetFrameLevel() + 4)

    -- Border set builder: 9-slice image border on a plain Frame, using PixelUtil (mirrors the UnitFrames preview).
    local function CreatePreviewBorderSet(parent, tex)
        local bc = (DB() and DB().borderColor) or defaults.borderColor
        local f = CreateFrame("Frame", nil, parent)
        f:SetFrameLevel(parent:GetFrameLevel() + 1)
        f:SetAllPoints()
        f._texs = {}
        local function Mk()
            local t = f:CreateTexture(nil, "OVERLAY", nil, 7)
            t:SetTexture(tex)
            t:SetVertexColor(bc.r, bc.g, bc.b, bc.a or 1)
            if t.SetSnapToPixelGrid then
                t:SetSnapToPixelGrid(false)
                t:SetTexelSnappingBias(0)
            end
            f._texs[#f._texs + 1] = t
            return t
        end
        -- Corners inset UV by half a texel (T) from edges (0/1) so the GPU fully samples the outermost solid pixel line.
        local T = 0.042
        local function UnsnapAfter(t)
            if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
        end
        local tl = Mk(); PP.Size(tl, BORDER_CORNER, BORDER_CORNER); PP.Point(tl, "TOPLEFT", f, "TOPLEFT", 0, 0); tl:SetTexCoord(T, 0.5, T, 0.5); UnsnapAfter(tl)
        local tr = Mk(); PP.Size(tr, BORDER_CORNER, BORDER_CORNER); PP.Point(tr, "TOPRIGHT", f, "TOPRIGHT", 0, 0); tr:SetTexCoord(0.5, 1-T, T, 0.5); UnsnapAfter(tr)
        local bl = Mk(); PP.Size(bl, BORDER_CORNER, BORDER_CORNER); PP.Point(bl, "BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0); bl:SetTexCoord(T, 0.5, 0.5, 1-T); UnsnapAfter(bl)
        local br = Mk(); PP.Size(br, BORDER_CORNER, BORDER_CORNER); PP.Point(br, "BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0); br:SetTexCoord(0.5, 1-T, 0.5, 1-T); UnsnapAfter(br)
        -- Edges: sample the center column/row with half-texel width
        local H = 0.042
        local top = Mk(); PP.Height(top, BORDER_CORNER); PP.Point(top, "TOPLEFT", tl, "TOPRIGHT", 0, 0); PP.Point(top, "TOPRIGHT", tr, "TOPLEFT", 0, 0); top:SetTexCoord(0.5-H, 0.5+H, T, 0.5); UnsnapAfter(top)
        local bot = Mk(); PP.Height(bot, BORDER_CORNER); PP.Point(bot, "BOTTOMLEFT", bl, "BOTTOMRIGHT", 0, 0); PP.Point(bot, "BOTTOMRIGHT", br, "BOTTOMLEFT", 0, 0); bot:SetTexCoord(0.5-H, 0.5+H, 0.5, 1-T); UnsnapAfter(bot)
        local lft = Mk(); PP.Width(lft, BORDER_CORNER); PP.Point(lft, "TOPLEFT", tl, "BOTTOMLEFT", 0, 0); PP.Point(lft, "BOTTOMLEFT", bl, "TOPLEFT", 0, 0); lft:SetTexCoord(T, 0.5, 0.5-H, 0.5+H); UnsnapAfter(lft)
        local rgt = Mk(); PP.Width(rgt, BORDER_CORNER); PP.Point(rgt, "TOPRIGHT", tr, "BOTTOMRIGHT", 0, 0); PP.Point(rgt, "BOTTOMRIGHT", br, "TOPRIGHT", 0, 0); rgt:SetTexCoord(0.5, 1-T, 0.5-H, 0.5+H); UnsnapAfter(rgt)
        f._corners = { tl, tr, bl, br }
        f._hEdges  = { top, bot }
        f._vEdges  = { lft, rgt }
        function f:ApplySize(sz)
            for _, c in ipairs(self._corners) do PP.Size(c, sz, sz) end
            for _, e in ipairs(self._hEdges)  do PP.Height(e, sz) end
            for _, e in ipairs(self._vEdges)  do PP.Width(e, sz) end
        end
        return f
    end

    local borderFrame = CreatePreviewBorderSet(healthWrapper, BORDER_TEX)
    local simpleBorderFrame = CreatePreviewBorderSet(healthWrapper, BORDER_TEX_SIMPLE)
    -- Custom border preview: dedicated child frame the shared border engine draws onto when Custom Border is enabled; stored on the wrapper (a frame we own) so it adds no new builder local.
    healthWrapper._customBorder = CreateFrame("Frame", nil, healthWrapper)
    healthWrapper._customBorder:SetAllPoints(healthWrapper)
    healthWrapper._customBorder:Hide()

    -- Solid 1px edge lines on all 4 sides of healthWrapper: the image border's outermost pixel can vanish at non-native scales (texture filtering), so these sit below it as a pixel-perfect fallback.
    local function MkSolidEdge()
        local t = healthWrapper:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetColorTexture(0, 0, 0, 1)  -- placeholder; color updated in Update()
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
        return t
    end
    local solidT = MkSolidEdge(); solidT:SetHeight(1); PP.Point(solidT, "TOPLEFT", healthWrapper, "TOPLEFT", 0, 0); PP.Point(solidT, "TOPRIGHT", healthWrapper, "TOPRIGHT", 0, 0)
    local solidB = MkSolidEdge(); solidB:SetHeight(1); PP.Point(solidB, "BOTTOMLEFT", healthWrapper, "BOTTOMLEFT", 0, 0); PP.Point(solidB, "BOTTOMRIGHT", healthWrapper, "BOTTOMRIGHT", 0, 0)
    local solidL = MkSolidEdge(); solidL:SetWidth(1); PP.Point(solidL, "TOPLEFT", healthWrapper, "TOPLEFT", 0, 0); PP.Point(solidL, "BOTTOMLEFT", healthWrapper, "BOTTOMLEFT", 0, 0)
    local solidR = MkSolidEdge(); solidR:SetWidth(1); PP.Point(solidR, "TOPRIGHT", healthWrapper, "TOPRIGHT", 0, 0); PP.Point(solidR, "BOTTOMRIGHT", healthWrapper, "BOTTOMRIGHT", 0, 0)
    local _solidEdges = { solidT, solidB, solidL, solidR }

    -- 9-slice soft glow frame for the Target Effect / Hover Effect glow; matches the real nameplate glow (background.png, ADD blend, blue tint), packed into one table to stay under Lua's 60-upvalue limit.
    local previewGlow = {}
    do
        local GLOW_TEX = "Interface\\AddOns\\EllesmereUINameplates\\Media\\background.png"
        local GM = 0.48  -- margin
        local GC = ns.NP_GLOW_CORNER
        previewGlow.extend = ns.NP_GLOW_EXTEND
        local gf = CreateFrame("Frame", nil, pf)
        gf:SetFrameLevel(pf:GetFrameLevel() + 1)
        previewGlow.frame = gf
        -- Collected so previewGlow.state can re-tint the preview glow with the effect's Glow Color/Opacity, matching live nameplates.
        previewGlow.texs = {}
        local gc0 = ns.GetTargetGlowColor()
        local ga0 = ns.GetTargetGlowAlpha()
        local function Mk(coords)
            local t = gf:CreateTexture(nil, "BACKGROUND")
            t:SetTexture(GLOW_TEX)
            t:SetVertexColor(gc0.r, gc0.g, gc0.b, ga0)
            t:SetBlendMode("ADD")
            t:SetTexCoord(unpack(coords))
            previewGlow.texs[#previewGlow.texs + 1] = t
            return t
        end
        local tl = Mk({0,GM,0,GM}); PP.Size(tl,GC,GC); tl:SetPoint("TOPLEFT")
        local tr = Mk({1-GM,1,0,GM}); PP.Size(tr,GC,GC); tr:SetPoint("TOPRIGHT")
        local bl = Mk({0,GM,1-GM,1}); PP.Size(bl,GC,GC); bl:SetPoint("BOTTOMLEFT")
        local br = Mk({1-GM,1,1-GM,1}); PP.Size(br,GC,GC); br:SetPoint("BOTTOMRIGHT")
        local top = Mk({GM,1-GM,0,GM}); PP.Height(top,GC); top:SetPoint("TOPLEFT",tl,"TOPRIGHT"); top:SetPoint("TOPRIGHT",tr,"TOPLEFT")
        local bot = Mk({GM,1-GM,1-GM,1}); PP.Height(bot,GC); bot:SetPoint("BOTTOMLEFT",bl,"BOTTOMRIGHT"); bot:SetPoint("BOTTOMRIGHT",br,"BOTTOMLEFT")
        local lft = Mk({0,GM,GM,1-GM}); PP.Width(lft,GC); lft:SetPoint("TOPLEFT",tl,"BOTTOMLEFT"); lft:SetPoint("BOTTOMLEFT",bl,"TOPLEFT")
        local rgt = Mk({1-GM,1,GM,1-GM}); PP.Width(rgt,GC); rgt:SetPoint("TOPRIGHT",tr,"BOTTOMRIGHT"); rgt:SetPoint("BOTTOMRIGHT",br,"TOPRIGHT")
        -- Same field names as the live plates, for ns.NP_FitGlow.
        previewGlow.glowTL, previewGlow.glowTR, previewGlow.glowBL, previewGlow.glowBR = tl, tr, bl, br
        previewGlow.glowTop, previewGlow.glowBottom, previewGlow.glowLeft, previewGlow.glowRight = top, bot, lft, rgt
        gf:Hide()
    end

    -- "Highlight" wash across the health bar: the Target Effect's, or the Hover Effect's while no Hover Texture is picked. previewGlow.state colors, layers and shows it.
    previewGlow.highlight = health:CreateTexture(nil, "OVERLAY", nil, 5)
    previewGlow.highlight:SetAllPoints(health)
    previewGlow.highlight:Hide()
    -- Classic WoW UI (Global Settings > Style), latched for the session
    -- like the live plates: the mock wears the plain 1px black edge on the
    -- health and cast bars. Stashed here so Update gains no upvalue.
    previewGlow.classic = EllesmereUI.BlizzStyle.Active("nameplates") == "classic"
    previewGlow.black = { r = 0, g = 0, b = 0 }
    -- The WoW Forever variant (latched the same way): the level box right
    -- of the bar.
    previewGlow.forever = EllesmereUI.BlizzStyle.Forever("nameplates")

    -- Text overlay frame: renders above health bar fill and borders (same as real addon)
    local healthTextFrame = CreateFrame("Frame", nil, health)
    healthTextFrame:SetAllPoints(health)
    healthTextFrame:SetFrameLevel(health:GetFrameLevel() + 11)

    -- Top text overlay: renders above health bar + borders so top-slot text is never hidden
    local topTextFrame = CreateFrame("Frame", nil, pf)
    topTextFrame:SetAllPoints(health)
    topTextFrame:SetFrameLevel(health:GetFrameLevel() + 10)

    -- Name text (anchored BOTTOM to health TOP, +4px gap, width 113)
    local nameFS = pf:CreateFontString(nil, "OVERLAY")
    SetPVFont(nameFS, FONT_PATH, 11, GetNPOptOutline())
    nameFS:SetPoint("BOTTOM", health, "TOP", 0, 4)
    nameFS:SetWordWrap(false)
    nameFS:SetMaxLines(1)
    nameFS:SetText(EllesmereUI.L("Enemy Name Text"))
    nameFS:SetTextColor(1, 1, 1, 1)

    local nameRaidFrame = CreateFrame("Frame", nil, pf)
    nameRaidFrame:SetFrameLevel(health:GetFrameLevel() + 12)
    nameRaidFrame:Hide()
    local nameRaidIcon = nameRaidFrame:CreateTexture(nil, "ARTWORK")
    nameRaidIcon:SetAllPoints()
    nameRaidIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    if SetRaidTargetIconTexture then SetRaidTargetIconTexture(nameRaidIcon, 1) end

    -- Health percentage text (right-aligned inside health bar)
    local hpText = healthTextFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(hpText, FONT_PATH, 10, GetNPOptOutline())
    hpText:SetPoint("RIGHT", health, -2, 0)
    hpText:SetText(previewHpPct .. "%")

    -- Health number (centered, hidden by default)
    local hpNumber = healthTextFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(hpNumber, FONT_PATH, 10, GetNPOptOutline())
    hpNumber:SetPoint("CENTER", health, "CENTER", 0, 0)
    local hpNumStr = tostring(previewHpVal):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    hpNumber:SetText(hpNumStr)
    hpNumber:Hide()

    -- Standalone level FontString mirrors the live plate's levelText; the player's level stands in for the mob level. Plain text: its color comes from the slot's Text Coloring mode (previewGlow.slotColor).
    local lvlText = healthTextFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(lvlText, FONT_PATH, 10, GetNPOptOutline())
    lvlText:SetPoint("CENTER", health, "CENTER", 0, 0)
    lvlText:SetText((ns.GetUnitLevelText and ns.GetUnitLevelText("player")) or "??")
    lvlText:Hide()
    -- Target of Target sample: the preview mob targets the player (WoW Forever:
    -- with the surname, in the slot's Name Format, as live).
    pf._totFS = healthTextFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(pf._totFS, FONT_PATH, 10, GetNPOptOutline())
    pf._totFS:Hide()
    -- Custom texts: one font string per position, as live, showing the tag samples.
    pf._customFS = {}
    for _, key in ipairs(ns.textSlotKeys) do
        local fs = healthTextFrame:CreateFontString(nil, "OVERLAY")
        SetPVFont(fs, FONT_PATH, 10, GetNPOptOutline())
        fs:Hide()
        pf._customFS[key] = fs
    end
    -- Paints a custom text's sample; true when it names the unit (its width then
    -- ends where the name's would, as live).
    pf._pvCustom = function(fs, slotKey)
        local c = ns.NP_CustomCompiled(slotKey, DB())
        if c then ns.NP_PaintCustom(fs, c, nil, slotKey) else fs:SetText("") end
        return c and c.has.name
    end
    pf._totSample = function(slotKey)
        return ns.NP_FormatName(EllesmereUI.WithSurname(UnitName("player")) or "", slotKey)
    end
    -- Its color: in Class mode the player's class color (the sample target),
    -- else the slot color passed in.
    pf._totSampleColor = function(slotKey, r, g, b)
        if slotKey and ns.NP_SlotColorMode(slotKey, DB()) == "class" then
            local _, ct = UnitClass("player")
            local cc = ct and EllesmereUI.GetClassColor(ct)
            if cc then return cc.r, cc.g, cc.b end
        end
        return r, g, b
    end

    -- Raid marker: custom marker.png image, position/size from settings
    local MARKER_PATH = "Interface\\AddOns\\EllesmereUI\\media\\marker.png"
    local raidFrame = CreateFrame("Frame", nil, health)
    -- +12 keeps the marker above name/health text (healthTextFrame is health+11), matching the live plate.
    raidFrame:SetFrameLevel(health:GetFrameLevel() + 12)
    local raidIcon = raidFrame:CreateTexture(nil, "ARTWORK")
    raidIcon:SetAllPoints()
    raidIcon:SetTexture(MARKER_PATH)

    -- Target arrows packed into a table to reduce upvalue count
    local ARROW_PATH = ns.TARGET_ARROW_DIR
    local arrows = {}
    arrows.left = pf:CreateTexture(nil, "OVERLAY")
    arrows.left:SetTexture(ARROW_PATH .. "arrow_left.png")
    arrows.left:SetSize(11, 16)
    arrows.left:SetPoint("RIGHT", health, "LEFT", -8, 0)
    arrows.left:Hide()
    arrows.right = pf:CreateTexture(nil, "OVERLAY")
    arrows.right:SetTexture(ARROW_PATH .. "arrow_right.png")
    arrows.right:SetSize(11, 16)
    arrows.right:SetPoint("LEFT", health, "RIGHT", 8, 0)
    arrows.right:Hide()
    pf._arrows = arrows  -- expose for Update resizing

    -- Classification icon (elite dragon) shown when transient toggle is on
    local classIcon = pf:CreateTexture(nil, "OVERLAY")
    classIcon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\elite-rare-indicator.png")
    classIcon:SetSize(24, 24)
    classIcon:Hide()
    -- Quest Indicator sample: the quest icon, an element of its own beside the elite
    -- sample (a mob that is both shows both). Its state rides pf._qi (Update fills
    -- shown, sz and ext for the passes below).
    pf._qi = { icon = pf:CreateTexture(nil, "OVERLAY"), shown = false, sz = 20, ext = 0 }
    pf._qi.icon:SetAtlas("Crosshair_Quest_64")
    pf._qi.icon:Hide()
    -- Faction badge preview (Core Positions "Faction" element)
    -- factionIcon is the badge's square box (the chain and the click overlay place and
    -- measure it) and draws nothing; its art (factionIcon._art) sits centred on it at
    -- its own proportions, as live (EllesmereUI.FitFactionArt), shown and hidden with it.
    local factionIcon = pf:CreateTexture(nil, "OVERLAY", nil, -1)  -- under classIcon when stacked
    factionIcon:SetSize(20, 20)
    factionIcon:Hide()
    factionIcon._art = pf:CreateTexture(nil, "OVERLAY", nil, -1)
    factionIcon._art:SetPoint("CENTER", factionIcon, "CENTER")
    factionIcon._art:Hide()
    -- Quest Objective Text sample (Core Positions "Quest Objective Text" element):
    -- a quest mob's progress text in a frame of its own, sized to the text, on the
    -- live element's tier (health + 2). Its placement rides pf._qt (Update fills
    -- pos, x, y, w, h and shown for the extent passes).
    do
        local f = CreateFrame("Frame", nil, pf)
        f:SetFrameLevel(health:GetFrameLevel() + 2)
        local fs = f:CreateFontString(nil, "OVERLAY")
        SetPVFont(fs, FONT_PATH, 12, GetNPOptOutline())
        fs:SetPoint("CENTER", f, "CENTER", 0, 0)
        fs:SetJustifyH("CENTER")
        fs:SetTextColor(1, 1, 1, 1)
        fs:SetText("2/6")
        f:Hide()
        pf._qt = { frame = f, fs = fs, shown = false, pos = "none", x = 0, y = 0, w = 0, h = 0 }
    end

    -- Cast bar (icon + bar fill health bar width)
    local cast = CreateFrame("StatusBar", nil, pf)
    cast:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    UnsnapTex(cast:GetStatusBarTexture())
    cast:SetMinMaxValues(0, 1)
    cast:SetValue(optState._previewCastFill)
    cast:SetFrameLevel(pf:GetFrameLevel() + 10)

    local castBG = cast:CreateTexture(nil, "BACKGROUND")
    castBG:SetAllPoints()
    local _pcbg = (DB() and DB().castBgColor) or defaults.castBgColor
    local _pcba = (DBVal("castBgAlpha") or defaults.castBgAlpha)
    castBG:SetColorTexture(_pcbg.r, _pcbg.g, _pcbg.b, _pcba)
    UnsnapTex(castBG)

    -- Cast bar parts packed into a table to reduce upvalue count
    local castParts = {}
    castParts.bg = castBG

    -- Cast icon (flush to the left of the cast bar)
    castParts.iconFrame = CreateFrame("Frame", nil, cast)
    castParts.iconFrame:SetFrameLevel(health:GetFrameLevel() + 1)
    castParts.iconFrame:SetSize(CAST_H, CAST_H)
    castParts.iconFrame:SetPoint("TOPRIGHT", cast, "TOPLEFT", 0, 0)
    AddBorder(castParts.iconFrame)
    castParts.icon = castParts.iconFrame:CreateTexture(nil, "ARTWORK")
    UnsnapTex(castParts.icon)
    castParts.icon:SetAllPoints()
    castParts.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    castParts.icon:SetTexture(displayCastIcons[optState._previewCastIconIdx])

    castParts.spark = cast:CreateTexture(nil, "OVERLAY", nil, 1)
    castParts.spark:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\cast_spark.tga")
    UnsnapTex(castParts.spark)
    castParts.spark:SetSize(8, CAST_H)
    castParts.spark:SetPoint("CENTER", cast:GetStatusBarTexture(), "RIGHT", 0, 0)
    castParts.spark:SetBlendMode("ADD")

    -- Cast text frame: dedicated child ABOVE the cast border so name/target/timer render in front (mirrors the live castTextFrame); the PP border is cast+1 and would otherwise draw over text on cast's own OVERLAY layer.
    castParts.textFrame = CreateFrame("Frame", nil, cast)
    castParts.textFrame:SetAllPoints(cast)
    castParts.textFrame:SetFrameLevel(cast:GetFrameLevel() + 10)

    -- Cast name (left, width 70)
    castParts.nameFS = castParts.textFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(castParts.nameFS, FONT_PATH, 10, GetNPOptOutline())
    castParts.nameFS:SetPoint("LEFT", cast, 5, 0)
    castParts.nameFS:SetJustifyH("LEFT")
    castParts.nameFS:SetWordWrap(false)
    castParts.nameFS:SetMaxLines(1)
    castParts.nameFS:SetText(EllesmereUI.L("Spell Name"))

    -- Cast timer (far right)
    castParts.timerFS = castParts.textFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(castParts.timerFS, FONT_PATH, 10, GetNPOptOutline())
    castParts.timerFS:SetPoint("RIGHT", cast, -3, 0)
    castParts.timerFS:SetJustifyH("RIGHT")
    castParts.timerFS:SetWordWrap(false)
    castParts.timerFS:SetMaxLines(1)
    castParts.timerFS:SetTextColor(1, 1, 1, 1)
    castParts.timerFS:SetText("2.3")

    -- Cast target (right, anchored left of timer)
    castParts.targetFS = castParts.textFrame:CreateFontString(nil, "OVERLAY")
    SetPVFont(castParts.targetFS, FONT_PATH, 10, GetNPOptOutline())
    castParts.targetFS:SetPoint("RIGHT", castParts.timerFS, "LEFT", -4, 0)
    castParts.targetFS:SetJustifyH("RIGHT")
    castParts.targetFS:SetWordWrap(false)
    castParts.targetFS:SetMaxLines(1)
    castParts.targetFS:SetText(UnitName("player") or EllesmereUI.L("Spell Target"))

    -- Blizzard Style (Global Settings > Style): the stock plate look over the
    -- mock at the end of every Update, as the live plates get it -- the
    -- shadowed background art around the bar (the user's own fill texture
    -- stays), the bar's inner shadow, no EUI borders, the selection ring or
    -- deselected overlay, and the stock cast bar art. Stashed on previewGlow
    -- (an Update upvalue already) so Update stays under Lua's 60-upvalue cap.
    previewGlow.applyBlizz = function()
        local B, ok = ns.NP_BLIZZ, ns.NP_AtlasOK
        if not (B and ok) then return end
        borderFrame:Hide(); simpleBorderFrame:Hide()
        for _, e in ipairs(_solidEdges) do e:Hide() end
        if healthWrapper._customBorder then healthWrapper._customBorder:Hide() end
        if ok(B.barBg) then
            healthBG:SetAtlas(B.barBg)
            healthBG:SetVertexColor(1, 1, 1, 1)
            healthBG:ClearAllPoints()
            healthBG:SetPoint("TOPLEFT", health, "TOPLEFT", -2, 3)
            healthBG:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 6, -6)
        end
        -- The stock fill art's footprint masks the fill, the highlight
        -- wash and the shadow inside the background's rim, as live.
        local mask = previewGlow.blizzMask
        if not mask and ok(B.bar) then
            mask = health:CreateMaskTexture()
            mask:SetAtlas(B.bar)
            ns.NP_SeatBarMask(mask, health)
            previewGlow.blizzMask = mask
        end
        if mask then
            local fill = health:GetStatusBarTexture()
            if fill and previewGlow.blizzMaskedFill ~= fill then
                pcall(fill.RemoveMaskTexture, fill, mask)
                fill:AddMaskTexture(mask)
                previewGlow.blizzMaskedFill = fill
            end
            if not previewGlow.blizzMaskedHL then
                previewGlow.highlight:AddMaskTexture(mask)
                previewGlow.blizzMaskedHL = true
            end
        end
        if ns.NP_BlizzBarShadow then ns.NP_BlizzBarShadow(health, health:GetHeight(), mask) end
        -- Selection ring on the target and focus previews, else the
        -- deselected overlay every other plate carries (as live,
        -- ns.NP_ApplyBlizzSelection).
        local sel, desel = previewGlow.blizzSel, previewGlow.blizzDesel
        local fv = previewGlow.forever and ok(B.selYellow)
        if not sel and (fv or ok(B.selected)) and ok(B.deselected) then
            sel = health:CreateTexture(nil, "OVERLAY", nil, 5)
            if fv then
                -- WoW Forever's thin yellow ring, as live.
                sel:SetAtlas(B.selYellow)
                sel:SetPoint("TOPLEFT", healthBG, "TOPLEFT", -3, 2)
                sel:SetPoint("BOTTOMRIGHT", healthBG, "BOTTOMRIGHT", 0, 2)
            else
                sel:SetAtlas(B.selected)
                sel:SetPoint("TOPLEFT", healthBG, "TOPLEFT", -1, 1)
                sel:SetPoint("BOTTOMRIGHT", healthBG, "BOTTOMRIGHT", -3, 3)
            end
            previewGlow.blizzSel = sel
            desel = health:CreateTexture(nil, "OVERLAY", nil, 4)
            desel:SetAtlas(B.deselected)
            desel:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 1)
            desel:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, -1)
            previewGlow.blizzDesel = desel
        end
        if sel then
            local state = pf._mode
            if state == "target" or state == "focus" then
                local c
                if state == "target" then c = NAMEPLATE_BORDER_TARGET_COLOR else c = NAMEPLATE_BORDER_FOCUS_TARGET_COLOR end
                if c and c.r then
                    sel:SetVertexColor(c.r, c.g, c.b)
                elseif state == "target" then
                    sel:SetVertexColor(1, 1, 1)
                else
                    sel:SetVertexColor(1, 0.8, 0)
                end
                sel:Show(); desel:Hide()
            else
                sel:Hide(); desel:Show()
            end
        end
        -- Cast bar: stock background (the retail art under WoW
        -- Forever too, as live), fill art and pip; no EUI border.
        if ok(B.castBg) then
            EllesmereUI.StockAtlas(castParts.bg, B.castBg)
            castParts.bg:SetVertexColor(1, 1, 1, 1)
            castParts.bg:ClearAllPoints()
            castParts.bg:SetPoint("TOPLEFT", cast, "TOPLEFT", 1, 0)
            castParts.bg:SetPoint("BOTTOMRIGHT", cast, "BOTTOMRIGHT", -1, 0)
        end
        if ok(B.cast) then
            cast:GetStatusBarTexture():SetAtlas(B.cast)
            cast:SetStatusBarColor(1, 1, 1, 1)
        end
        if ok(B.castPip) then
            castParts.spark:SetAtlas(B.castPip)
            castParts.spark:SetWidth(4)
        end
        if PP.GetBorders(cast) then PP.HideBorder(cast) end
        castParts.icon:SetTexCoord(0, 1, 0, 1)
        -- WoW Forever: the level box right of the bar, as live
        -- (ns.NP_ApplyForeverLevelBox), with a level 60 at an even match.
        if previewGlow.forever and ok(B.lvlBg) then
            local L = ns.NP_FOREVER_LVL
            local box = previewGlow.fvBox
            if not box then
                -- The live box's own frame; the mock paints its text.
                box = ns.NP_BuildForeverLevelBox(health)
                local fs = box._fs
                -- Font BEFORE any SetText: a FontString with no font raises.
                SetPVFont(fs, FONT_PATH, L.font, GetNPOptOutline())
                fs:SetText("60")
                local c = FAIR_DIFFICULTY_COLOR
                if c and c.r then fs:SetTextColor(c.r, c.g, c.b, 1) else fs:SetTextColor(1, 0.82, 0, 1) end
                previewGlow.fvBox = box
                -- Exposed for the click-navigation hit overlays (built
                -- after the first pf:Update()); the overlay hides with it.
                pf._fvLevelBox = box
            end
            local bh = health:GetHeight() + L.pad
            box:SetSize(L.w, bh)
            SetPVFont(box._fs, FONT_PATH, ns.NP_ForeverLevelFont(bh), GetNPOptOutline())
            -- Its border on the target and focus previews, in that state's
            -- color (as live, ns.NP_ForeverLevelSel).
            if box._sel then
                local sc = (pf._mode == "target" and L.target) or (pf._mode == "focus" and L.focus) or nil
                if sc then box._sel:SetVertexColor(sc[1], sc[2], sc[3]) end
                box._sel:SetShown(sc ~= nil)
            end
            -- Show Level Box, as live.
            box:SetShown(ns.NP_ForeverBoxOn())
        end
    end
    -- Classic WoW UI: the vanilla borders over the mock, as the live plates
    -- get them (ns.NP_ApplyClassicHealthArt / CastArt): the health border
    -- with a level in its plate, the cast border with the icon in its
    -- plate, the vanilla spark; no EUI border. Same stash as applyBlizz.
    previewGlow.applyClassic = function(barH, castH)
        local C = ns.NP_CLASSIC
        if not (C and C.health and ns.NP_ClassicBorderPieces and ns.NP_SeatClassicBorder and ns.NP_ClassicLevelOffset) then return end
        borderFrame:Hide(); simpleBorderFrame:Hide()
        for _, e in ipairs(_solidEdges) do e:Hide() end
        if healthWrapper._customBorder then healthWrapper._customBorder:Hide() end
        local hp = previewGlow.classicHealthArt
        if not hp then
            local host = CreateFrame("Frame", nil, health)
            host:SetAllPoints(health)
            host:EnableMouse(false)
            host:SetFrameLevel(health:GetFrameLevel() + 6)
            hp = ns.NP_ClassicBorderPieces(host, C.health)
            previewGlow.classicHealthArt = hp
            local lv = healthTextFrame:CreateFontString(nil, "OVERLAY")
            -- Font BEFORE any SetText: a FontString with no font raises.
            SetPVFont(lv, FONT_PATH, 10, GetNPOptOutline())
            lv:SetJustifyH("CENTER")
            lv:SetText("60")
            lv:SetTextColor(1, 0.82, 0, 1)
            previewGlow.classicLevel = lv
            -- Exposed for the click-navigation hit overlays below; this
            -- runs from the build's first pf:Update(), before they build.
            pf._classicLevel = lv
            local ch = CreateFrame("Frame", nil, cast)
            ch:SetAllPoints(cast)
            ch:EnableMouse(false)
            ch:SetFrameLevel(cast:GetFrameLevel() + 2)
            previewGlow.classicCastArt = ns.NP_ClassicBorderPieces(ch, C.cast)
            castParts.iconFrame:SetFrameLevel(ch:GetFrameLevel() + 1)
        end
        local kh, kc = barH, castH
        ns.NP_SeatClassicBorder(hp, health, kh)
        ns.NP_SeatClassicBorder(previewGlow.classicCastArt, cast, kc)
        local lv = previewGlow.classicLevel
        SetPVFont(lv, FONT_PATH, ns.NP_ClassicLevelSize(kh), GetNPOptOutline())
        local lx, ly = ns.NP_ClassicLevelOffset(kh)
        lv:ClearAllPoints()
        lv:SetPoint("CENTER", health, "RIGHT", lx, ly)
        lv:Show()
        castParts.spark:SetTexture(C.spark)
        castParts.spark:SetSize(C.sparkSize * kc, C.sparkSize * kc)
        castParts.spark:ClearAllPoints()
        castParts.spark:SetPoint("CENTER", cast:GetStatusBarTexture(), "RIGHT", 0, C.sparkY * kc)
        if PP.GetBorders(cast) then PP.HideBorder(cast) end
        castParts.icon:SetTexCoord(0, 1, 0, 1)
    end

    -- Class power pips (cosmetic preview queries live class/spec resource count); packed into a single table to stay under Lua's 60-upvalue limit.
    local CP = {
        PIP_W = 8, PIP_H = 3, PIP_GAP = 2,
        EMPTY_R = 0.35, EMPTY_G = 0.35, EMPTY_B = 0.35, EMPTY_A = 0.85,
        MAX_POSSIBLE = 10,
        FILL_FRAC = 0.70,
        DEFAULT_COLOR = { 1.00, 0.84, 0.30 },
        CLASS_MAP = {  -- as the plates' CLASS_POWER_MAP, less Arms (drawn only with Resource Bars on)
            ROGUE   = { Enum.PowerType.ComboPoints,   5 },
            DRUID   = { [103] = { Enum.PowerType.ComboPoints, 5 },
                        [105] = { Enum.PowerType.ComboPoints, 5 } },
            PALADIN = { Enum.PowerType.HolyPower,     5 },
            MONK    = { [268] = { "BREWMASTER_STAGGER", 1 },
                        [269] = { Enum.PowerType.Chi, 5 } },
            WARLOCK = { Enum.PowerType.SoulShards,     5 },
            MAGE    = { [62] = { Enum.PowerType.ArcaneCharges, 4 },
                        [64] = { "ICICLES", 5 } },
            PRIEST  = { [258] = { "INSANITY_BAR", 1 } },
            EVOKER  = { Enum.PowerType.Essence,        5 },
            DEMONHUNTER = { [581] = { "SOUL_FRAGMENTS_VENGEANCE", 6 },
                            [1480] = { "SOUL_FRAGMENTS_DEVOURER", 1 } },
            SHAMAN  = { [263] = { "MAELSTROM_WEAPON", 10 } },
            HUNTER  = { [255] = { "TIP_OF_THE_SPEAR", 3 } },
            WARRIOR = { [72]  = { "WHIRLWIND_STACKS", 4 } },
            DEATHKNIGHT = { [250] = { Enum.PowerType.Runes, 6 },
                            [251] = { Enum.PowerType.Runes, 6 },
                            [252] = { Enum.PowerType.Runes, 6 } },
        },
        WHITE = "Interface\\Buttons\\WHITE8X8",
        SQUARE_SHAPE = { square = true, circle = true, diamond = true, hexagon = true, shield = true },
    }
    CP.pips = {}
    for i = 1, CP.MAX_POSSIBLE do
        local bg = pf:CreateTexture(nil, "OVERLAY", nil, 2)
        bg:SetTexture(CP.WHITE)
        bg:SetVertexColor(0.082, 0.082, 0.082, 1)
        bg:Hide()
        local pip = pf:CreateTexture(nil, "OVERLAY", nil, 3)
        pip:SetTexture(CP.WHITE)
        pip:SetVertexColor(1, 1, 1, 1)
        pip:SetSize(CP.PIP_W, CP.PIP_H)
        pip:Hide()
        pip._bg = bg
        CP.pips[i] = pip
    end
    -- Bar-type class resource (e.g. stagger) preview
    CP.bar = CreateFrame("StatusBar", nil, pf)
    CP.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    CP.bar:SetFrameLevel(pf:GetFrameLevel() + 5)
    CP.bar:Hide()
    CP.bar._bg = CP.bar:CreateTexture(nil, "BACKGROUND")
    CP.bar._bg:SetAllPoints()
    CP.bar._bg:SetColorTexture(0.082, 0.082, 0.082, 1)
    -- Energy bar preview (WoW Forever rogues and druids: ns.NP_ENERGY_BAR)
    if ns.NP_ENERGY_BAR then
        CP.energy = CreateFrame("StatusBar", nil, pf)
        CP.energy:SetStatusBarTexture(CP.WHITE)
        CP.energy:SetFrameLevel(pf:GetFrameLevel() + 5)
        CP.energy:Hide()
        CP.energy._bg = CP.energy:CreateTexture(nil, "BACKGROUND")
        CP.energy._bg:SetAllPoints()
    end
    function CP.EnergyOn()
        return ns.NP_ENERGY_BAR and DBVal("classPowerEnergyBar") == true
    end
    function CP.HideEnergy()
        if CP.energy then CP.energy:Hide() end
    end

    -- Offset badge: shown by UpdateCP (via CP.Clamp) only when the class-resource
    -- Y offset is clamped to the plate in the preview. Reports the real offset
    -- at the clamped pip position so the configured value is still communicated
    -- without the pips dragging the header or leaving the frame.
    CP.offBadge = pf:CreateFontString(nil, "OVERLAY")
    SetPVFont(CP.offBadge, FONT_PATH, 9, GetNPOptOutline())
    CP.offBadge:SetTextColor(1, 0.82, 0.30)  -- gold: marks a clamped value
    CP.offBadge:Hide()
    -- Delta arrow drawn beside the badge, pointing the way the offset continues
    -- past the clamped pips.
    CP.offArrow = pf:CreateTexture(nil, "OVERLAY")
    CP.offArrow:SetVertexColor(1, 0.82, 0.30)
    CP.offArrow:Hide()
    CP.ARROW_UP   = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-up3.png"
    CP.ARROW_DOWN = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png"

    -- Preview-only: clamp the class-resource pips to the plate's own edges so a
    -- large Y offset can't drag the header or push pips out of frame.
    -- Position-aware: a bottom-anchored resource may travel the whole plate
    -- height; a top-anchored one only the room above the health bar. healthTopY
    -- is the health bar's top and botY the bottom anchor's bottom edge in pf
    -- coordinates (the cast bar's while it hangs below the health bar, else
    -- the health bar's). Returns the offset to draw, the real offset (only when
    -- clamped), and the clamped group's inboard edge with the direction into
    -- the plate (for the badge).
    function CP.Clamp(topPos, yDir, off, ph, healthTopY, botY)
        local anchorY = topPos and healthTopY or botY
        local bandTop = -2                     -- just inside pf top
        -- Just below the bottom anchor: measured from botY (which includes the
        -- cast Y offset) so the band matches the pip anchor -- a skin with a
        -- cast drop (classic) must not read as clamped at tiny offsets.
        -- 13 = the preview's 15px lower pad minus the 2px margin.
        local bandBot = botY - ph - 13
        local edge    = anchorY + yDir * off
        local gTop    = (yDir == 1) and (edge + ph) or edge
        local gBot    = (yDir == 1) and edge or (edge - ph)
        local shift   = 0
        if gTop > bandTop then shift = bandTop - gTop
        elseif gBot < bandBot then shift = bandBot - gBot end
        -- Pips pinned at the top edge (shift < 0) -> badge below them (dir -1,
        -- arrow up); pinned at the bottom -> badge above them (dir +1, arrow down).
        local edgeInboard = (shift < 0) and (gBot + shift) or (gTop + shift)
        local dirInboard  = (shift < 0) and -1 or 1
        return yDir * ((edge + shift) - anchorY),   -- clamped offset (cpYShown)
               (shift ~= 0) and off or nil,         -- real offset, only when clamped
               edgeInboard, dirInboard
    end

    -- Shows the real offset centred on centerX (pf coordinates) beside the
    -- clamped pips, with the arrow just left of the number pointing the way the
    -- offset continues.
    function CP.ShowBadge(edgeInboard, dirInboard, centerX, realOff)
        local b = CP.offBadge
        b:SetText(string.format("%+d", math.floor(realOff + 0.5)))
        local textH = b:GetStringHeight()
        local cy = Snap(edgeInboard + dirInboard * (textH / 2 + 3))
        b:ClearAllPoints()
        b:SetPoint("CENTER", pf, "TOPLEFT", Snap(centerX), cy)
        b:Show()
        local a = CP.offArrow
        a:SetTexture((dirInboard == -1) and CP.ARROW_UP or CP.ARROW_DOWN)
        -- The chevron fills 22 x 12 of its 30 px image.
        local asz = math.max(8, math.floor(textH * 1.1 + 0.5))
        a:SetSize(asz, asz)
        a:ClearAllPoints()
        a:SetPoint("RIGHT", b, "LEFT", -1, 0)
        a:Show()
    end

    -- Debuffs: 2 icons centered above name
    local debuffs = {}
    local debuffData = {
        { icon = 136207, text = "8",  dur = 12, elapsed = 4, stacks = 3 },  -- SW:P  (12s total, 4s elapsed 8s left, 3 stacks)
        { icon = 135978, text = "14", dur = 18, elapsed = 4, stacks = 0 },  -- VT    (18s total, 4s elapsed 14s left)
    }
    for i = 1, PV_CONST.DEBUFF_COUNT do
        local d = CreateFrame("Frame", nil, pf)
        d:SetSize(26, 26)
        d:SetPoint("BOTTOM", nameFS, "TOP", (i - (PV_CONST.DEBUFF_COUNT + 1) / 2) * 30, 2)
        d:SetFrameLevel(health:GetFrameLevel() + 9)
        AddBorder(d)

        d.icon = d:CreateTexture(nil, "ARTWORK")
        UnsnapTex(d.icon)
        d.icon:SetPoint("TOPLEFT", d, "TOPLEFT", px, -px)
        d.icon:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -px, px)
        d.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        d.icon:SetTexture(debuffData[i].icon)
        _insetIcons[#_insetIcons + 1] = { tex = d.icon, parent = d, kind = "debuffs" }

        -- Text child frame: sits above the icon frame so highlights can be sandwiched between icon artwork and text via frame levels.
        local textFrame = CreateFrame("Frame", nil, d)
        textFrame:SetAllPoints()
        textFrame:SetFrameLevel(d:GetFrameLevel() + 2)

        d.durationText = textFrame:CreateFontString(nil, "OVERLAY")
        -- Preview aura text mirrors runtime: SlugFlag drops slug when the toggle is on.
        d.durationText:SetFont(FONT_PATH, 11, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
        d.durationText:SetPoint("TOPLEFT", d, "TOPLEFT", -3, 4)
        d.durationText:SetJustifyH("LEFT")
        d.durationText:SetText(debuffData[i].text)

        -- Stack count text (bottom-right)
        d.stackText = textFrame:CreateFontString(nil, "OVERLAY")
        d.stackText:SetFont(FONT_PATH, 11, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
        d.stackText:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 1, 1)
        d.stackText:SetJustifyH("RIGHT")
        if debuffData[i].stacks > 0 then
            d.stackText:SetText(tostring(debuffData[i].stacks))
        else
            d.stackText:SetText("")
        end

        debuffs[i] = d
    end

    -- Buffs: 2 icons (left of health bar by default)
    local buffs = {}
    local buffData = {
        { icon = 136224, text = "12", frac = 0.20 },  -- Enrage
        { icon = 132333, text = "7",  frac = 0.45 },  -- Battle Shout
    }
    for i = 1, PV_CONST.BUFF_COUNT do
        local bf = CreateFrame("Frame", nil, pf)
        bf:SetSize(24, 24)
        bf:SetFrameLevel(health:GetFrameLevel() + 9)
        AddBorder(bf)
        bf.icon = bf:CreateTexture(nil, "ARTWORK")
        UnsnapTex(bf.icon)
        bf.icon:SetPoint("TOPLEFT", bf, "TOPLEFT", px, -px)
        bf.icon:SetPoint("BOTTOMRIGHT", bf, "BOTTOMRIGHT", -px, px)
        bf.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        bf.icon:SetTexture(buffData[i].icon)
        _insetIcons[#_insetIcons + 1] = { tex = bf.icon, parent = bf, kind = "buffs" }
        local bfTextFrame = CreateFrame("Frame", nil, bf)
        bfTextFrame:SetAllPoints()
        bfTextFrame:SetFrameLevel(bf:GetFrameLevel() + 2)
        bf.durationText = bfTextFrame:CreateFontString(nil, "OVERLAY")
        bf.durationText:SetFont(FONT_PATH, 12, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
        bf.durationText:SetPoint("CENTER", bf, "CENTER", 0, 0)
        bf.durationText:SetText(buffData[i].text)
        buffs[i] = bf
    end

    -- CC: 2 icons (right of health bar by default)
    local ccs = {}
    local ccData = {
        { icon = 136071, text = "5",  frac = 0.55 },  -- Polymorph
        { icon = 118699, text = "3",  frac = 0.70 },  -- Fear
    }
    for i = 1, PV_CONST.CC_COUNT do
        local cf = CreateFrame("Frame", nil, pf)
        cf:SetSize(24, 24)
        cf:SetFrameLevel(health:GetFrameLevel() + 9)
        AddBorder(cf)
        cf.icon = cf:CreateTexture(nil, "ARTWORK")
        UnsnapTex(cf.icon)
        cf.icon:SetPoint("TOPLEFT", cf, "TOPLEFT", px, -px)
        cf.icon:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", -px, px)
        cf.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        cf.icon:SetTexture(ccData[i].icon)
        _insetIcons[#_insetIcons + 1] = { tex = cf.icon, parent = cf, kind = "ccs" }
        local cfTextFrame = CreateFrame("Frame", nil, cf)
        cfTextFrame:SetAllPoints()
        cfTextFrame:SetFrameLevel(cf:GetFrameLevel() + 2)
        cf.durationText = cfTextFrame:CreateFontString(nil, "OVERLAY")
        cf.durationText:SetFont(FONT_PATH, 12, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
        cf.durationText:SetPoint("CENTER", cf, "CENTER", 0, 0)
        cf.durationText:SetText(ccData[i].text)
        ccs[i] = cf
    end

    -- Icon Borders cog (Custom Border on Aura Icons / on Spell Icon), as the live plates
    -- draw them: an owned border child over the icon in place of its 1px edges, the aura
    -- icon inset at 0, the plate's custom border style, size (exact px included), color
    -- and offsets. Update calls it after the 1px edge and inset refreshes and the cast
    -- icon layout, and it overrides them only where a custom icon border draws. Stashed on
    -- previewGlow (already an Update upvalue) so Update gains no upvalue.
    do
        -- The custom border style, read once per pass by iconBorders for every icon.
        local sTex, sPath, sSz, sPx, sR, sG, sB, sA, sOX, sOY, sSX, sSY, sMult
        -- One icon, built once. ApplyBorderStyle runs only when an input it draws from
        -- changed since this icon's last paint: texture key and its resolved file, size
        -- step, exact px, color and alpha, offsets, shifts, the pixel grid, the icon's
        -- effective scale (the anchor snap), its frame level, or its shown state. The
        -- 1px edges and the inset are reset by every Update pass, so they are overridden
        -- on every pass.
        local function paint(f, on, lvlAdd, iconTex, radius)
            local cb = f._pvCustomBorder
            if on then
                if not cb then
                    cb = CreateFrame("Frame", nil, f)
                    cb:SetAllPoints(f)
                    f._pvCustomBorder = cb
                end
                local lvl = f:GetFrameLevel() + lvlAdd
                local es = cb:GetEffectiveScale()
                if not cb:IsShown() or cb:GetFrameLevel() ~= lvl or cb._sES ~= es
                    or cb._sMult ~= sMult or cb._sTex ~= sTex or cb._sPath ~= sPath
                    or cb._sSz ~= sSz or cb._sPx ~= sPx
                    or cb._sR ~= sR or cb._sG ~= sG or cb._sB ~= sB or cb._sA ~= sA
                    or cb._sOX ~= sOX or cb._sOY ~= sOY or cb._sSX ~= sSX or cb._sSY ~= sSY then
                    cb:SetFrameLevel(lvl)
                    EllesmereUI.ApplyBorderStyle(cb, sSz, sR, sG, sB, sA, sTex,
                        sOX, sOY, sSX, sSY, "nameplates", sSz, nil, sPx)
                    cb._sES, cb._sMult, cb._sTex, cb._sPath = es, sMult, sTex, sPath
                    cb._sSz, cb._sPx = sSz, sPx
                    cb._sR, cb._sG, cb._sB, cb._sA = sR, sG, sB, sA
                    cb._sOX, cb._sOY, cb._sSX, cb._sSY = sOX, sOY, sSX, sSY
                end
                local e = f._euiIconEdges
                if e then for k = 1, #e do e[k]:Hide() end end
                if iconTex then
                    iconTex:ClearAllPoints()
                    iconTex:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
                    iconTex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
                end
            elseif cb and cb:IsShown() then
                -- Off through ApplyBorderStyle(frame, 0), so no UI scale re-apply revives it.
                EllesmereUI.ApplyBorderStyle(cb, 0)
                cb:Hide()
            end
            if iconTex then
                EllesmereUI.PreviewAuraCorners(f, iconTex, nil, cb,
                    on and radius, sTex, sSz)
            end
        end
        -- One aura kind's icons, as the live icons draw them (ns.NP_AuraIconBorder: the
        -- kind's own Border Style, the custom border under Custom Border on Aura Icons, or
        -- the plain 1px edge; false = none), each with the kind's Corner Radius. The plain
        -- edge with a radius is a rounded copy of the 1px black border.
        local function kindPass(kind, list, n)
            local tex, sz, px, r, g, b, a, ox, oy, sx, sy = ns.NP_AuraIconBorder(kind)
            local radius = ns.NP_AuraIconRadius(kind)
            local on = tex and true or false
            if tex then
                sTex, sPath, sSz, sPx = tex, EllesmereUI.ResolveBorderTexture(tex), sz, px
                sR, sG, sB, sA = r, g, b, a
                sOX, sOY, sSX, sSY = ox, oy, sx, sy
            elseif tex == nil and radius then
                sTex, sPath, sSz, sPx = "solid", nil, 1, nil
                sR, sG, sB, sA = 0, 0, 0, 1
                sOX, sOY, sSX, sSY = nil, nil, nil, nil
                on = true
            end
            -- Under the aura text frame (icon level + 2).
            for i = 1, n do paint(list[i], on, 1, list[i].icon, radius) end
        end
        previewGlow.iconBorders = function(customOn, showIcon)
            if EllesmereUI._prebuilding then return end
            local ib = ns.GetIconBorderEnabled
            local db = DB()
            if (db and db.castIconSeparator) or cast._iconSeam then
                ns.NP_ApplyCastIconSeparator(cast, castParts.iconFrame, db, customOn and showIcon)
            end
            sTex = DBVal("customBorderTexture") or defaults.customBorderTexture
            sPath = EllesmereUI.ResolveBorderTexture(sTex)
            sSz = DBVal("customBorderSize") or defaults.customBorderSize
            sPx = EllesmereUI.BorderPx(db and db.customBorderSizePx, sSz, sTex)
            local ccol = (db and db.customBorderColor) or defaults.customBorderColor
            sR, sG, sB = ccol.r, ccol.g, ccol.b
            sA = DBVal("customBorderAlpha") or defaults.customBorderAlpha or 1
            sOX, sOY = DBVal("customBorderOffset"), DBVal("customBorderOffsetY")
            sSX, sSY = DBVal("customBorderShiftX"), DBVal("customBorderShiftY")
            sMult = EllesmereUI.PP.mult
            local castOn = customOn and showIcon and DBVal("castIconCustomBorder") == true
                and DBVal("castbarIconInWidth") ~= true
                and (not ib or ib("cast"))
            -- Above the icon, as the live border sits at the icon's level + 3.
            paint(castParts.iconFrame, castOn, 3)
            kindPass("debuffs", debuffs, PV_CONST.DEBUFF_COUNT)
            kindPass("buffs", buffs, PV_CONST.BUFF_COUNT)
            kindPass("ccs", ccs, PV_CONST.CC_COUNT)
        end
        -- The base border's color as the preview draws it (custom: the Custom
        -- border's, else the Basic border's): the player's own class color under
        -- Border Color's Class Colored, as a sample of a player's plate.
        previewGlow.baseBorder = function(custom)
            local key = custom and "customBorderColor" or "borderColor"
            if ns.NP_BorderClassColored() then
                local c = EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                if c then return c end
            end
            return (DB() and DB()[key]) or defaults[key]
        end
        -- The Basic border's alpha (kept in its color; class color too).
        previewGlow.basicAlpha = function()
            local c = (DB() and DB().borderColor) or defaults.borderColor
            return c.a or 1
        end
    end
    -- Core Text slot colors (file level, shared with the custom text popup).
    previewGlow.slotColor = profileSource
        and function(slotKey) return ns.NPO_PreviewSlotColor(slotKey, DB()) end
        or ns.NPO_PreviewSlotColor

    -- Cached position values for the health bar anchor (see health block).
    local _cachedRawBarW, _cachedXOff

    -------------------------------------------------------------------
    --  The plate as the target, the focus or the hovered one (mode: the
    --  Target, Focus & Hover page's preview), each part as the live plate
    --  draws it. Stashed on previewGlow so Update gains no upvalue.
    -------------------------------------------------------------------
    -- Target Effect / Hover Effect on the border (NameplateFrame:ApplyTarget,
    -- ns.ApplyHoverExtras): the Border Size channel's size and the Border Color
    -- channel's color, each nil while its channel is off or the plate is in no
    -- such state, then the Border Color's Gradient (direction and end color, nil
    -- while it does not draw). Update's border passes draw the border with them.
    previewGlow.fxBorder = function(m)
        local P = (m == "target" and "Target") or (m == "hover" and "Hover") or nil
        if not P then return end
        local sz = ns["Get" .. P .. "GlowBorderSize"]() and ns["Get" .. P .. "BorderSizeValue"]() or nil
        if not ns["Get" .. P .. "GlowBorderColor"]() then return sz end
        return sz, ns["Get" .. P .. "BorderColor"](), ns["Get" .. P .. "BorderGradient"]()
    end
    if mode then
        -- Scale Target Nameplate (NameplateFrame:ApplyScale): the target's whole plate
        -- at that scale. k: the plate's own scale, 1 for the focus and the hovered
        -- plate. The header's top pad (pf._topPad, in the header's units) follows,
        -- and the bar is centred again in the new width (a slider drag included).
        previewGlow.baseScale = previewScale
        previewGlow.plateScale = function(k)
            local s = previewGlow.baseScale * k
            if s == previewScale then return end
            previewScale, localParentW = s, parentW / s
            _cachedRawBarW = nil
            pf:SetScale(s)
            pf:SetPoint("TOP", parent, "TOP", 0, -(pf._topPad or 0) / s)
        end
        -- Target / Focus / Hover Texture (ns.EnsureTargetOverlay): one texture clipped
        -- to the fill and one to the empty part of the bar, both spanning the whole
        -- bar so a pattern runs unbroken across the split.
        local function Clip(sublayer)
            local clip = CreateFrame("Frame", nil, health)
            clip:SetClipsChildren(true)
            clip:SetFrameLevel(health:GetFrameLevel() + 1)
            clip:Hide()
            local tex = clip:CreateTexture(nil, "ARTWORK", nil, sublayer)
            tex:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
            tex:SetPoint("BOTTOMLEFT", health, "BOTTOMLEFT", 0, 0)
            tex:SetPoint("RIGHT", health, "RIGHT", 0, 0)
            return clip, tex
        end
        previewGlow.ovFill, previewGlow.ovFillTex = Clip(2)
        previewGlow.ovBg, previewGlow.ovBgTex = Clip(1)
        -- The Focus Letter (ns.ApplyFocusLetter) and the Distance to Target Text (the
        -- range text of EUI_Nameplates_Init.lua), hidden until state shows them; made
        -- with the plate so the page's click navigation can sit on them.
        previewGlow.focusLetter = healthTextFrame:CreateFontString(nil, "OVERLAY")
        previewGlow.focusLetter:SetJustifyH("CENTER")
        previewGlow.focusLetter:SetJustifyV("MIDDLE")
        previewGlow.focusLetter:Hide()
        do
            local host = CreateFrame("Frame", nil, health)
            host:SetAllPoints(health)
            host:SetFrameLevel(health:GetFrameLevel() + 8)
            previewGlow.rangeText = host:CreateFontString(nil, "OVERLAY")
            previewGlow.rangeText:Hide()
        end
        -- The glow's reach round the bar, outlined whether the glow shows or not: the
        -- page's click navigation takes that band for the effect.
        PP.Point(previewGlow.frame, "TOPLEFT", healthWrapper, "TOPLEFT", -previewGlow.extend, previewGlow.extend)
        PP.Point(previewGlow.frame, "BOTTOMRIGHT", healthWrapper, "BOTTOMRIGHT", previewGlow.extend, -previewGlow.extend)
        -- Paints the state m ("target" | "focus" | "hover") over the plate Update
        -- laid out: the texts are placed and the bar wears its color.
        previewGlow.state = function(m, fontPath, npOutline)
            local P = (m == "target" and "Target") or (m == "hover" and "Hover") or nil
            -- EUI Glow (ApplyTarget, ns.ApplyHoverExtras): the background glow, tinted
            -- and faded with the effect's Glow Color and Opacity.
            local pgf = previewGlow.frame
            if P and ns["Get" .. P .. "GlowEllesmereUI"]() then
                local ge = previewGlow.extend
                pgf:ClearAllPoints()
                PP.Point(pgf, "TOPLEFT", healthWrapper, "TOPLEFT", -ge, ge)
                PP.Point(pgf, "BOTTOMRIGHT", healthWrapper, "BOTTOMRIGHT", ge, -ge)
                -- Fitted to what this preview draws: its own profile's height, snapped as
                -- the bar is, and the pieces' snapped corner and reach
                ns.NP_FitGlow(previewGlow, Snap(DBVal("healthBarHeight")),
                    PP.Scale(ns.NP_GLOW_CORNER), PP.Scale(ge))
                local gc, ga = ns["Get" .. P .. "GlowColor"](), ns["Get" .. P .. "GlowAlpha"]()
                for _, t in ipairs(previewGlow.texs) do t:SetVertexColor(gc.r, gc.g, gc.b, ga) end
                pgf:Show()
            else
                pgf:Hide()
            end
            -- Target / Focus / Hover Texture (UpdateHealthColor's overlay passes,
            -- ns.ShowHoverEffect): the hover one rides the Hover Effect's Highlight
            -- channel and takes that channel's color and opacity.
            local pre = m .. "Overlay"
            local tex = DBVal(pre .. "Texture")
            if m == "hover" and not ns.GetHoverGlowHighlight() then tex = "none" end
            local ovOn = tex ~= nil and tex ~= "none"
            if ovOn then
                local a = DBVal(m == "hover" and "hoverAlpha" or (pre .. "Alpha"))
                local c = DBVal(m == "hover" and "hoverColor" or (pre .. "Color"))
                local r, g, b = c.r, c.g, c.b
                -- No Tint: the bar's own color.
                if m ~= "hover" and DBVal(pre .. "NoTint") then r, g, b = health:GetStatusBarColor() end
                local path = ns.ResolveOverlayTexPath(tex)
                -- A stripe pattern is cropped to the bar's share of its 200px span.
                local u = ns.OVERLAY_STRIPE_KEYS[tex] and math.min(ns.GetHealthBarWidth() / 200, 1) or 1
                local fill = health:GetStatusBarTexture()
                local fc, bc = previewGlow.ovFill, previewGlow.ovBg
                fc:ClearAllPoints()
                fc:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
                fc:SetPoint("BOTTOMLEFT", health, "BOTTOMLEFT", 0, 0)
                fc:SetPoint("RIGHT", fill, "RIGHT", 0, 0)
                bc:ClearAllPoints()
                bc:SetPoint("TOPRIGHT", health, "TOPRIGHT", 0, 0)
                bc:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
                bc:SetPoint("LEFT", fill, "RIGHT", 0, 0)
                local ft, bt = previewGlow.ovFillTex, previewGlow.ovBgTex
                ft:SetTexture(path); ft:SetTexCoord(0, u, 0, 1); ft:SetVertexColor(r, g, b)
                bt:SetTexture(path); bt:SetTexCoord(0, u, 0, 1); bt:SetVertexColor(r, g, b)
                ft:SetAlpha(a)
                -- The empty part at 30%, or as the fill with Full alpha on empty part of bar.
                bt:SetAlpha(DBVal(pre .. "FullBgAlpha") and a or a * 0.3)
            end
            previewGlow.ovFill:SetShown(ovOn)
            previewGlow.ovBg:SetShown(ovOn)
            -- Highlight: the Target Effect's wash (ApplyTarget), or the Hover Effect's
            -- flat one while no Hover Texture is picked (ns.ShowHoverEffect). The hover
            -- wash sits a sublayer over the target's; Blizzard Style keeps both under
            -- its ring.
            local hl, hc, ha = previewGlow.highlight
            if m == "target" and ns.GetTargetGlowHighlight() then
                hc, ha = ns.GetTargetHighlightColor(), ns.GetTargetHighlightAlpha()
            elseif m == "hover" and not ovOn and ns.GetHoverGlowHighlight() then
                hc, ha = DBVal("hoverColor"), DBVal("hoverAlpha")
            end
            if hc then
                hl:SetColorTexture(hc.r, hc.g, hc.b, ha)
                hl:SetDrawLayer("OVERLAY", (m == "hover" and 1 or 0)
                    + ((not previewGlow.classic and EllesmereUI.BlizzStyle.Get("nameplates")) and 0 or 5))
            end
            hl:SetShown(hc ~= nil)
            -- Focus Letter (ns.ApplyFocusLetter)
            local fl = previewGlow.focusLetter
            if m == "focus" and DBVal("focusLetterEnabled") == true then
                -- Font BEFORE any SetText: a FontString with no font raises.
                SetPVFont(fl, fontPath, DBVal("focusLetterSize"), npOutline)
                fl:SetText("F")
                local anchor = ns.GetFocusLetterAnchor(DB())
                fl:ClearAllPoints()
                fl:SetPoint(anchor, health, anchor, DBVal("focusLetterX"), DBVal("focusLetterY"))
                fl:SetTextColor(1, 1, 1, 1)
                fl:Show()
            else
                fl:Hide()
            end
            -- Distance to Target Text (the range text of EUI_Nameplates_Init.lua): a
            -- sample range bucket 5 left of the Right text while one shows (of the widest
            -- that text gets, ns.NP_RangeTextRoom, as live), else just past the bar's right
            -- end (and WoW Forever's level box). Over the bar and its border, under the
            -- text and aura tiers.
            local rt = previewGlow.rangeText
            if m == "target" and DBVal("rangeTextEnabled") then
                SetPVFont(rt, fontPath, DBVal("rangeTextSize"), npOutline)
                rt:SetText("30+")
                local c = DBVal("rangeTextColor")
                rt:SetTextColor(c.r, c.g, c.b, 1)
                local x, y = DBVal("rangeTextOffsetX") or 0, DBVal("rangeTextOffsetY") or 0
                local el = DBVal("textSlotRight")
                local to = (ns.IsNameElement(el) and nameFS) or (el == "level" and lvlText)
                    or (el == "targetOfTarget" and pf._totFS) or (el == "custom" and pf._customFS.textSlotRight)
                    or (el == "healthNumber" and hpNumber) or (el ~= "none" and hpText) or nil
                rt:ClearAllPoints()
                local room = to and to:IsShown() and ns.NP_RangeTextRoom(DB())
                if room then
                    rt:SetPoint("RIGHT", to, "RIGHT", -room - 5 + x, y)
                elseif to and to:IsShown() then
                    rt:SetPoint("RIGHT", to, "LEFT", -5 + x, y)
                else
                    rt:SetPoint("LEFT", health, "RIGHT", 5 + x + ns.NP_ForeverSide(), y)
                end
                rt:Show()
            else
                rt:Hide()
            end
        end
    end

    -------------------------------------------------------------------
    --  Update re-reads DB, applies to existing frames. No rebuilds.
    -------------------------------------------------------------------
    pf.Update = function(self)
        -- The target's plate at its scale, before anything snaps to the pixel grid.
        if self._mode then
            previewGlow.plateScale(self._mode == "target" and ns.GetTargetScale() / 100 or 1)
        end
        local fontPath   = (EllesmereUI.GetFontPath("nameplates")) or DBVal("font")
        -- Body-text outline, already slug-gated at the source (GetFontOutlineFlag).
        local npOutline  = (EllesmereUI.GetFontOutlineFlag("nameplates")) or "OUTLINE, SLUG"
        local barH       = Snap(DBVal("healthBarHeight"))
        local rawBarW    = BAR_W + DBVal("healthBarWidth")
        local barW       = IsDragging() and rawBarW or Snap(rawBarW)
        local castH      = Snap(DBVal("castBarHeight") or defaults.castBarHeight)
        -- Target Arrows: on the target's plate only.
        local showArrows = (self._mode == "target" or standalone) and DBVal("showTargetArrows") == true
        local arrowStyleKey = DBVal("targetArrowStyle") or (DBVal("targetArrowDouble") and "double") or "simple"
        local arrowSt = ns.TARGET_ARROW_STYLES[arrowStyleKey] or ns.TARGET_ARROW_STYLES.simple
        local arrowScale = DBVal("targetArrowScale") or defaults.targetArrowScale or 1.0
        local arrowW = math.floor(arrowSt.w * arrowScale + 0.5)
        local arrowH = math.floor(16 * arrowScale + 0.5)
        if showArrows then
            local _acr, _acg, _acb = ns.GetTargetArrowColor(DB())
            pf._arrows.left:SetTexture(ns.TARGET_ARROW_DIR .. arrowSt.l .. ".png")
            pf._arrows.right:SetTexture(ns.TARGET_ARROW_DIR .. arrowSt.r .. ".png")
            pf._arrows.left:SetVertexColor(_acr, _acg, _acb)
            pf._arrows.right:SetVertexColor(_acr, _acg, _acb)
            pf._arrows.left:SetSize(arrowW, arrowH)
            pf._arrows.right:SetSize(arrowW, arrowH)
        end
        local cbColor    = (DB() and DB().castBar) or defaults.castBar
        local debuffY    = DBVal("debuffYOffset") or defaults.debuffYOffset

        -- The class resource: on the Display page's plate only (the Target, Focus & Hover
        -- preview is bare). Read by UpdateCP too.
        previewGlow.cpOn = DBVal("showClassPower") == true and not self._mode
        -- Class power top push: matches runtime GetClassPowerTopPush so preview and migration
        -- agree on square-shape height, classPowerYOffset, and Forever Energy bar Y offset.
        local cpPush = 0
        if previewGlow.cpOn then
            cpPush = ns.NPO_ClassPowerTopPush(DB(), defaults, CP.EnergyOn())
        end
        -- Apply current random preview values (regenerated on tab switch only)
        local curHpPct = optState._previewHpPct or 70
        local curHpVal = math.floor(PV_CONST.FAKE_MAX_HP * curHpPct / 100)
        health:SetValue(curHpVal)
        local pctStr = curHpPct .. "%"
        local pctNoSignStr = tostring(curHpPct)
        local hpNumStr = tostring(curHpVal):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        local hpMaxStr = tostring(PV_CONST.FAKE_MAX_HP):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        -- Synthetic fractional percent so "Show % Decimal" is visible here (the fake preview HP is a whole number).
        local pctStrDec = string.format("%.1f%%", curHpPct + 0.4)
        local pctNoSignStrDec = string.format("%.1f", curHpPct + 0.4)
        -- Text on hpText/hpNumber is set later by the slot-based positioning logic
        cast:SetValue(optState._previewCastFill or 0.60)
        castParts.icon:SetTexture(displayCastIcons[optState._previewCastIconIdx or 1])
        do
            -- Backgrounds and Textured Background as live (the Blizzard Style
            -- pass below wins).
            local hbgC = (DB() and DB().bgColor) or defaults.bgColor
            local cbgC = (DB() and DB().castBgColor) or defaults.castBgColor
            -- The health background's Gradient, as live (not under Blizzard Style,
            -- whose stock art the pass below draws there).
            local gDir, gR, gG, gB
            if not ns.NP_BlizzOnly() then gDir, gR, gG, gB = ns.NP_HealthBgGradient(DB()) end
            ns.NP_TexBgPaint(healthBG, ns.NP_TexBgPath(DB(), false),
                hbgC.r, hbgC.g, hbgC.b, DBVal("bgAlpha") or defaults.bgAlpha, gDir, gR, gG, gB)
            ns.NP_TexBgPaint(castParts.bg, ns.NP_TexBgPath(DB(), true),
                cbgC.r, cbgC.g, cbgC.b, DBVal("castBgAlpha") or defaults.castBgAlpha)
        end

        -- Cast bar border (pixel-perfect, mirrors the real nameplates)
        do
            local cbSz = DBVal("castBorderSize") or defaults.castBorderSize or 0
            local cbC = (DB() and DB().castBorderColor) or defaults.castBorderColor
            -- Classic WoW UI: no EUI edge; the vanilla cast border is drawn at the end of Update.
            if previewGlow.classic then cbSz = 0; cbC = previewGlow.black end
            if PP and PP.CreateBorder then
                if cbSz and cbSz > 0 then
                    if PP.GetBorders(cast) then
                        PP.SetBorderColor(cast, cbC.r, cbC.g, cbC.b, cbC.a or 1)
                        PP.SetBorderSize(cast, cbSz)
                        PP.ShowBorder(cast)
                    else
                        PP.CreateBorder(cast, cbC.r, cbC.g, cbC.b, cbC.a or 1, cbSz, "OVERLAY", 7)
                    end
                elseif PP.GetBorders(cast) then
                    PP.HideBorder(cast)
                end
            end
        end

        -- Border style toggle
        local customOn = DBVal("customBorderEnabled")
        if customOn == nil then customOn = defaults.customBorderEnabled end
        -- Classic WoW UI: the plain 1px black edge, as live (no custom border).
        if previewGlow.classic then customOn = false end
        local pcb = healthWrapper._customBorder
        -- The Target Effect's or Hover Effect's Border Size and Border Color, as live:
        -- the border is drawn at that size (never the exact pixel size, which is the
        -- plate's own) and in that color, opaque, or in its Gradient (fxDir set).
        local fxSz, fxCol, fxDir, fxER, fxEG, fxEB = previewGlow.fxBorder(self._mode)
        if customOn then
            -- Custom border (shared engine) replaces the simple preview border.
            borderFrame:Hide(); simpleBorderFrame:Hide()
            for _, e in ipairs(_solidEdges) do e:Hide() end
            if pcb and EllesmereUI.ApplyBorderStyle then
                local ctex   = DBVal("customBorderTexture") or defaults.customBorderTexture
                local csz    = fxSz or DBVal("customBorderSize") or defaults.customBorderSize
                local ccol   = fxCol or previewGlow.baseBorder(true)
                local ca     = fxCol and 1 or DBVal("customBorderAlpha") or defaults.customBorderAlpha or 1
                local cbehind = DBVal("customBorderBehind")
                if cbehind == nil then cbehind = defaults.customBorderBehind end
                pcb:SetFrameLevel(cbehind and math.max(0, healthWrapper:GetFrameLevel() - 1) or (healthWrapper:GetFrameLevel() + 2))
                local cpx = not fxSz and EllesmereUI.BorderPx(DB() and DB().customBorderSizePx, csz, ctex) or nil
                EllesmereUI.ApplyBorderStyle(pcb, csz, ccol.r, ccol.g, ccol.b, ca, ctex,
                    DBVal("customBorderOffset"), DBVal("customBorderOffsetY"),
                    DBVal("customBorderShiftX"), DBVal("customBorderShiftY"),
                    "nameplates", csz, nil, cpx)
                -- The effect's Gradient, through the style's painter (as
                -- ns.NP_PaintFxBorderGradient; fxDir is set only for a style that has one).
                if fxDir then
                    local paint = EllesmereUI.GetBorderGradientPainter(ctex)
                    if paint then paint(pcb, ccol.r, ccol.g, ccol.b, fxER, fxEG, fxEB, 1, fxDir) end
                end
                -- Show Seam Line, as the live wrap draws it (with or without Casts In
                -- Front of Nameplates: both draw the same single outline).
                ns.NP_SetWrapSeam(pcb, cast, not self._mode and DBVal("wrapBorderCastbar") == true
                    and DBVal("wrapBorderSeam") == true,
                    ctex, csz, cpx, ccol.r, ccol.g, ccol.b, ca, health)
                -- The mock cast bar sits above this border's frame: lift the seam over its
                -- fill, under its text (cast + 5), as it draws on a live plate.
                if pcb._cbSeamHost then pcb._cbSeamHost:SetFrameLevel(cast:GetFrameLevel() + 3) end
            end
        else
            if pcb and EllesmereUI.ApplyBorderStyle then
                EllesmereUI.ApplyBorderStyle(pcb, 0)
                pcb:Hide()
                ns.NP_SetWrapSeam(pcb, nil, false)
            end
            local bOn = DBVal("showBorder")
            if bOn == nil then bOn = defaults.showBorder end
            -- Classic WoW UI: no EUI edge; the vanilla health border is drawn at the end of Update.
            if previewGlow.classic then bOn = false end
            if bOn then
                borderFrame:Hide(); simpleBorderFrame:Show()
                for _, e in ipairs(_solidEdges) do e:Show() end
                simpleBorderFrame:ApplySize(previewGlow.classic and 1 or fxSz or (DBVal("borderSize") or defaults.borderSize))
            else
                borderFrame:Hide(); simpleBorderFrame:Hide()
                for _, e in ipairs(_solidEdges) do e:Hide() end
            end
        end
        -- Rounded corners, as on a live plate. The image border cannot round,
        -- so a rounded Basic border draws as a Solid one on the custom border
        -- frame (the live plate's Basic border is that same Solid border). The
        -- effect's Gradient draws there too, square or rounded: the image border
        -- takes no gradient.
        do
            local radius = (not EllesmereUI.BlizzStyle.Get("nameplates") and DBVal("cornerRadius")) or 0
            -- Wrap Around Castbar keeps the plates square, as on a live plate.
            if DBVal("wrapBorderCastbar") == true then radius = 0 end
            local style = customOn and (DBVal("customBorderTexture") or defaults.customBorderTexture) or "solid"
            -- A custom style that cannot round keeps the cast bar square too.
            if not EllesmereUI.RoundedStyleOK(style) then radius = 0 end
            if (radius > 0 or fxDir) and not customOn and pcb and simpleBorderFrame:IsShown() then
                local bc = fxCol or previewGlow.baseBorder()
                simpleBorderFrame:Hide()
                for _, e in ipairs(_solidEdges) do e:Hide() end
                pcb:Show()
                EllesmereUI.ApplyBorderStyle(pcb, fxSz or DBVal("borderSize") or defaults.borderSize,
                    bc.r, bc.g, bc.b, fxCol and 1 or previewGlow.basicAlpha(), "solid")
                if fxDir then
                    EllesmereUI.GetBorderGradientPainter("solid")(pcb, bc.r, bc.g, bc.b, fxER, fxEG, fxEB, 1, fxDir)
                end
            end
            if radius > 0 then
                -- Join Cast Bar: the Display page's preview always shows its cast bar;
                -- the bare preview shows none, so its health bar keeps its own corners,
                -- as a live plate that is not casting.
                local corners, castCorners = DBVal("cornerMask"), DBVal("cornerMask")
                if DBVal("cornerJoinCast") and not self._mode then
                    corners, castCorners = EllesmereUI.RoundedJoinCorners(corners)
                end
                -- The Target / Focus / Hover Texture clips (nil on the Display page's
                -- preview), the hash line and the highlight wash join the body, as live.
                EllesmereUI.RoundCorners(pf, radius, {
                    roots = { previewGlow.ovFill, previewGlow.ovBg }, rect = health, border = pcb, style = style,
                    corners = corners,
                    textures = { health:GetStatusBarTexture(), healthBG,
                        pvAbs.absorb:GetStatusBarTexture(), pvAbs.absorbForward:GetStatusBarTexture(),
                        previewHashLine, previewGlow.highlight },
                })
                EllesmereUI.RoundCorners(cast, radius, {
                    roots = {}, border = cast, corners = castCorners,
                    textures = { cast:GetStatusBarTexture(), castBG },
                })
            else
                EllesmereUI.RoundCorners(pf, 0)
                EllesmereUI.RoundCorners(cast, 0)
            end
        end

        -- Refresh all 1px AddBorder edges (cast icon, aura icons)
        for _, refreshFn in ipairs(_borderRefreshers) do refreshFn() end
        do
            local function setEdges(f, on)
                local e = f and f._euiIconEdges
                if not e then return end
                for i = 1, #e do e[i]:SetShown(on) end
            end
            local ib = ns.GetIconBorderEnabled
            setEdges(castParts.iconFrame, not ib or ib("cast"))
            for i = 1, PV_CONST.DEBUFF_COUNT do setEdges(debuffs[i], not ib or ib("debuffs")) end
            for i = 1, PV_CONST.BUFF_COUNT do setEdges(buffs[i], not ib or ib("buffs")) end
            for i = 1, PV_CONST.CC_COUNT do setEdges(ccs[i], not ib or ib("ccs")) end
        end

        -- Refresh icon insets (1px from border) for current scale
        local curPx = Snap(1)
        for _, entry in ipairs(_insetIcons) do
            local inset = curPx
            if entry.kind and ns.GetIconBorderEnabled and not ns.GetIconBorderEnabled(entry.kind) then
                inset = 0
            end
            entry.tex:ClearAllPoints()
            entry.tex:SetPoint("TOPLEFT", entry.parent, "TOPLEFT", inset, -inset)
            entry.tex:SetPoint("BOTTOMRIGHT", entry.parent, "BOTTOMRIGHT", -inset, inset)
        end

        local bc = fxCol or previewGlow.baseBorder()
        local ba = (fxCol or previewGlow.classic) and 1 or previewGlow.basicAlpha()
        if previewGlow.classic then bc = previewGlow.black end
        for _, tex in ipairs(borderFrame._texs) do tex:SetVertexColor(bc.r, bc.g, bc.b, ba) end
        for _, tex in ipairs(simpleBorderFrame._texs) do tex:SetVertexColor(bc.r, bc.g, bc.b, ba) end
        for _, e in ipairs(_solidEdges) do e:SetColorTexture(bc.r, bc.g, bc.b, ba); if e.SetSnapToPixelGrid then e:SetSnapToPixelGrid(false); e:SetTexelSnappingBias(0) end end

        -- "Wrap Around Castbar" preview: skipped while never enabled (borders keep their original anchoring). When on, extends the border down to the cast bar and restores anchors on toggle-off; no re-leveling needed.
        local wrapOn = DBVal("wrapBorderCastbar")
        if wrapOn == nil then wrapOn = defaults.wrapBorderCastbar end
        local borderVisible
        if customOn then
            borderVisible = true
        else
            local b = DBVal("showBorder")
            if b == nil then b = defaults.showBorder end
            borderVisible = b
        end
        if previewGlow.classic then borderVisible = true end
        previewGlow.borderOn = borderVisible
        -- (never on the bare preview: it draws no cast bar to wrap; or while the cast bar moved independently)
        local wrapActive = wrapOn and borderVisible and not self._mode
            and not (ns.NP_ElementPositions and ns.NP_ElementPositions.CastBarDetached and ns.NP_ElementPositions.CastBarDetached(DB()))
        if wrapActive or self._wrapPrev then
            local bottomF = healthWrapper
            if wrapActive then bottomF = cast end
            simpleBorderFrame:ClearAllPoints()
            simpleBorderFrame:SetPoint("TOPLEFT", healthWrapper, "TOPLEFT", 0, 0)
            simpleBorderFrame:SetPoint("TOPRIGHT", healthWrapper, "TOPRIGHT", 0, 0)
            simpleBorderFrame:SetPoint("BOTTOMLEFT", bottomF, "BOTTOMLEFT", 0, 0)
            simpleBorderFrame:SetPoint("BOTTOMRIGHT", bottomF, "BOTTOMRIGHT", 0, 0)
            pcb:ClearAllPoints()
            pcb:SetPoint("TOPLEFT", healthWrapper, "TOPLEFT", 0, 0)
            pcb:SetPoint("TOPRIGHT", healthWrapper, "TOPRIGHT", 0, 0)
            pcb:SetPoint("BOTTOMLEFT", bottomF, "BOTTOMLEFT", 0, 0)
            pcb:SetPoint("BOTTOMRIGHT", bottomF, "BOTTOMRIGHT", 0, 0)
            -- Solid 1px fallback edges: extend bottom + side bottoms too (_solidEdges = {top, bottom, left, right}; top is untouched).
            local sB, sL, sR = _solidEdges[2], _solidEdges[3], _solidEdges[4]
            sB:ClearAllPoints()
            sB:SetPoint("BOTTOMLEFT", bottomF, "BOTTOMLEFT", 0, 0)
            sB:SetPoint("BOTTOMRIGHT", bottomF, "BOTTOMRIGHT", 0, 0)
            sL:ClearAllPoints()
            sL:SetPoint("TOPLEFT", healthWrapper, "TOPLEFT", 0, 0)
            sL:SetPoint("BOTTOMLEFT", bottomF, "BOTTOMLEFT", 0, 0)
            sR:ClearAllPoints()
            sR:SetPoint("TOPRIGHT", healthWrapper, "TOPRIGHT", 0, 0)
            sR:SetPoint("BOTTOMRIGHT", bottomF, "BOTTOMRIGHT", 0, 0)
            self._wrapPrev = wrapActive
        end

        -- Slots and each element's own icon size (its slot's size while unset), as live.
        -- The bare preview reads every Core Positions element as in no slot, so the
        -- passes below hide it and leave it out of the chains, arrows and height.
        local debuffSlotVal = self._mode and "none" or DBVal("debuffSlot") or defaults.debuffSlot
        local buffSlotVal   = self._mode and "none" or DBVal("buffSlot")   or defaults.buffSlot
        local ccSlotVal     = self._mode and "none" or DBVal("ccSlot")     or defaults.ccSlot
        local debuffSz = ns.NP_ElementSize("debuffs", DB())
        local buffSz   = ns.NP_ElementSize("buffs", DB())
        local ccSz     = ns.NP_ElementSize("ccs", DB())

        -- Aura tier as on the live plate: auras (800) sit below the text tier (900),
        -- unless the slot's Raise Strata lifts them to HIGH, above everything else.
        -- Here: text health+10/+11, auras +9, raised auras +13 (hit overlays +15).
        do
            local hl = health:GetFrameLevel()
            local dbNow = DB()
            local indepOn = dbNow and dbNow.independentAuraPositions == true and dbNow.auraPositionSchema == 2
                and ns.NP_ElementPositions and ns.NP_ElementPositions.ElementRaiseStrata
            for k = 1, 3 do
                local list = (k == 1 and debuffs) or (k == 2 and buffs) or ccs
                local slotVal = (k == 1 and debuffSlotVal) or (k == 2 and buffSlotVal) or ccSlotVal
                local kindName = (k == 1 and "debuffs") or (k == 2 and "buffs") or "cc"
                local raised = indepOn and ns.NP_ElementPositions.ElementRaiseStrata(dbNow, kindName)
                    or (slotVal ~= "none" and DBVal(slotVal .. "SlotRaiseStrata"))
                local lvl = hl + (raised and 13 or 9)
                for i = 1, #list do
                    local f = list[i]
                    if f:GetFrameLevel() ~= lvl then
                        f:SetFrameLevel(lvl)
                        f.durationText:GetParent():SetFrameLevel(lvl + 2)
                    end
                end
            end
        end

        -- Per-element gap between icons (user setting), then compute per-type center-to-center spacing
        local debuffGap = DBVal("debuffSpacing") or defaults.debuffSpacing
        local buffGap   = DBVal("buffSpacing")   or defaults.buffSpacing
        local ccGap     = DBVal("ccSpacing")     or defaults.ccSpacing
        local debuffSpacing = debuffGap + debuffSz
        local buffSpacing   = buffGap + buffSz
        local ccSpacing     = ccGap + ccSz

        -- Cropped icons mirror runtime: height = 80% of width + matching texcoord trim (off by default). ns.GetAuraCrop returns the height FACTOR (truthy number) when cropped, so preview follows the slider.
        local debuffCrop = ns.GetAuraCrop("debuffs")
        local buffCrop   = ns.GetAuraCrop("buffs")
        local ccCrop     = ns.GetAuraCrop("ccs")
        local debuffH = ns.GetAuraCropHeight(debuffCrop, debuffSz)
        local buffH   = ns.GetAuraCropHeight(buffCrop, buffSz)
        local ccH     = ns.GetAuraCropHeight(ccCrop, ccSz)

        -- Arrow visibility deferred until after auras are placed (arrows go OUTSIDE the outermost side aura).

        -- Raid marker position and size (slot-based)
        local rmPos = self._mode and "none" or DBVal("raidMarkerPos") or defaults.raidMarkerPos
        local rmSize = ns.NP_ElementSize("raidmarker", DB())
        local rmXOff, rmYOff = 0, 0
        if rmPos ~= "none" then
            rmXOff = DBVal(rmPos .. "SlotXOffset") or 0
            rmYOff = DBVal(rmPos .. "SlotYOffset") or 0
        end

        -- Classification slot
        local clPos = self._mode and "none" or DBVal("classificationSlot") or defaults.classificationSlot

        -- Clear drag-show flags when not dragging
        if not IsDragging() then
            optState._sliderDragShowRaidMarker = false
            optState._sliderDragShowClassification = false
        end

        local showRM = standalone or optState.showRaidMarkerPreview or optState._sliderDragShowRaidMarker

        -- Cast spell icon settings (mirror ns.GetCastIconReserve), computed once and reused by the core icons, cast bar, and target arrows below; barH/castH are already-snapped profile numbers in scope.
        local icdb = DB()
        local showIcon = true
        if icdb and icdb.showCastIcon ~= nil then showIcon = icdb.showCastIcon end
        local iconInWidth = defaults.castbarIconInWidth
        if icdb and icdb.castbarIconInWidth ~= nil then iconInWidth = icdb.castbarIconInWidth end
        local onRight = (icdb and icdb.castIconOnRight) or false
        local fullSize = (icdb and icdb.castIconFullSize) or false
        local iconScale = (icdb and icdb.castIconScale) or defaults.castIconScale
        local iconXOff = (icdb and icdb.castIconOffsetX) or defaults.castIconOffsetX or 0
        local iconYOff = (icdb and icdb.castIconOffsetY) or defaults.castIconOffsetY or 0
        local castIconLeftPush, castIconRightPush = 0, 0
        if previewGlow.classic then
            -- Classic WoW UI, as live: the spell icon sits inside the cast
            -- border's own plate and reserves nothing of its own, while the
            -- border art counts as part of the bar on both sides.
            castIconLeftPush, castIconRightPush = ns.NP_ClassicBarReserve()
        elseif showIcon and onRight and not iconInWidth and not fullSize then
            castIconRightPush = castH * iconScale
        end
        -- WoW Forever, as live: right-side elements clear the level box
        -- (it never counts for centring).
        if previewGlow.forever then castIconRightPush = castIconRightPush + ns.NP_ForeverSide() end
        -- The full-size icon pushes an element beside it only where their spans
        -- meet, as live during a cast (ns.NP_FullIconPush; the Display page's
        -- preview always shows its cast bar, the bare preview never, so there it
        -- pushes nothing, as on a live plate that is not casting): the element
        -- centres on the bar plus y, sz tall.
        local function FullPush(side, y, sz)
            if self._mode or previewGlow.classic or not (showIcon and fullSize) or (side == "right") ~= onRight then return 0 end
            local mid = barH / 2 + y
            local castBottom = (DBVal("castBarOffsetY") or defaults.castBarOffsetY) - castH
            return ns.NP_MeetsFullIcon(mid - sz / 2, mid + sz / 2, barH, castBottom) and (barH + castH) or 0
        end

        raidFrame:ClearAllPoints()
        raidFrame:SetSize(rmSize, rmSize)
        if rmPos == "none" or not showRM then
            raidFrame:Hide()
            if pf._raidOverlay then pf._raidOverlay:Hide() end
        else
            if rmPos == "top" then
                raidFrame:SetPoint("BOTTOM", health, "TOP", rmXOff, debuffY + cpPush + rmYOff)
            elseif rmPos == "left" then
                local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                raidFrame:SetPoint("RIGHT", health, "LEFT", -sideOff - castIconLeftPush - FullPush("left", rmYOff, rmSize) + rmXOff, rmYOff)
            elseif rmPos == "right" then
                local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                raidFrame:SetPoint("LEFT", health, "RIGHT", sideOff + castIconRightPush + FullPush("right", rmYOff, rmSize) + rmXOff, rmYOff)
            elseif rmPos == "topleft" then
                raidFrame:SetPoint("BOTTOMLEFT", health, "TOPLEFT", rmXOff, cpPush + ns.NP_TopCornerLift("topleft", DB()) + rmYOff)
            elseif rmPos == "topright" then
                raidFrame:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", rmXOff, cpPush + ns.NP_TopCornerLift("topright", DB()) + rmYOff)
            elseif rmPos == "bottom" then
                raidFrame:SetPoint("TOP", cast, "BOTTOM", rmXOff, -2 + rmYOff)
            end
            raidFrame:SetAlpha(1)
            raidFrame:Show()
            if pf._raidOverlay then pf._raidOverlay:Show() end
        end

        -- Classification icon (elite dragon) slot-based
        classIcon:ClearAllPoints()
        local clXOff, clYOff = 0, 0
        if clPos ~= "none" then
            clXOff = DBVal(clPos .. "SlotXOffset") or 0
            clYOff = DBVal(clPos .. "SlotYOffset") or 0
        end
        local hideRare = DBVal("classificationHideRare")
        -- The elite sample at the Elite/Rare Indicator's own size.
        local reIconSz = ns.NP_ElementSize("rare", DB())
        local showCL = standalone or optState.showClassificationPreview or optState._sliderDragShowClassification
        classIcon:SetSize(reIconSz, reIconSz)
        -- Its box off (the WoW Forever look's seed can leave that): live plates draw no
        -- elite or rare mark.
        if clPos == "none" or not showCL or hideRare then
            classIcon:Hide()
            if pf._classOverlay then pf._classOverlay:Hide() end
        else
            if clPos == "top" then
                classIcon:SetPoint("BOTTOM", health, "TOP", clXOff, debuffY + cpPush + clYOff)
            elseif clPos == "left" then
                local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                classIcon:SetPoint("RIGHT", health, "LEFT", -sideOff - castIconLeftPush - FullPush("left", clYOff, reIconSz) + clXOff, clYOff)
            elseif clPos == "right" then
                local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                classIcon:SetPoint("LEFT", health, "RIGHT", sideOff + castIconRightPush + FullPush("right", clYOff, reIconSz) + clXOff, clYOff)
            elseif clPos == "topleft" then
                classIcon:SetPoint("BOTTOMLEFT", health, "TOPLEFT", clXOff, 2 + cpPush + ns.NP_TopCornerLift("topleft", DB()) + clYOff)
            elseif clPos == "topright" then
                classIcon:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", clXOff, 2 + cpPush + ns.NP_TopCornerLift("topright", DB()) + clYOff)
            elseif clPos == "bottom" then
                classIcon:SetPoint("TOP", cast, "BOTTOM", clXOff, -2 + clYOff)
            end
            classIcon:Show()
            if pf._classOverlay then pf._classOverlay:Show() end
        end
        -- Quest Indicator sample: the quest icon at its own size, placed by the same rule
        -- (the chain below sets the two side by side, as live on a mob that is both).
        do
            local qi = pf._qi
            local icon = qi.icon
            icon:ClearAllPoints()
            if clPos == "none" or not showCL or not ns.NP_QuestIconOn(DB()) then
                qi.shown = false
                icon:Hide()
            else
                local sz = ns.NP_ElementSize("quest", DB())
                icon:SetSize(sz, sz)
                if clPos == "top" then
                    icon:SetPoint("BOTTOM", health, "TOP", clXOff, debuffY + cpPush + clYOff)
                elseif clPos == "left" then
                    local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                    icon:SetPoint("RIGHT", health, "LEFT", -sideOff - castIconLeftPush - FullPush("left", clYOff, sz) + clXOff, clYOff)
                elseif clPos == "right" then
                    local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                    icon:SetPoint("LEFT", health, "RIGHT", sideOff + castIconRightPush + FullPush("right", clYOff, sz) + clXOff, clYOff)
                elseif clPos == "topleft" then
                    icon:SetPoint("BOTTOMLEFT", health, "TOPLEFT", clXOff, 2 + cpPush + ns.NP_TopCornerLift("topleft", DB()) + clYOff)
                elseif clPos == "topright" then
                    icon:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", clXOff, 2 + cpPush + ns.NP_TopCornerLift("topright", DB()) + clYOff)
                elseif clPos == "bottom" then
                    icon:SetPoint("TOP", cast, "BOTTOM", clXOff, -2 + clYOff)
                end
                qi.sz, qi.shown = sz, true
                icon:Show()
            end
            if pf._questIconOverlay then pf._questIconOverlay:SetShown(qi.shown) end
            -- The taller of the shown samples (the height passes and a riding badge).
            qi.ext = math.max(classIcon:IsShown() and reIconSz or 0, qi.shown and qi.sz or 0)
        end

        -- Faction badge, slot-based like the classification icon above. Shows the
        -- other faction's badge (what Opposite Faction Only would show).
        local fcCombined = DBVal("classificationIncludeFaction") == true
        local fcPos = self._mode and "none" or (fcCombined and clPos or (DBVal("factionSlot") or defaults.factionSlot or "none"))
        local factionTopExtent = 0 -- height above the health bar, read by the height calculation
        factionIcon:ClearAllPoints()
        if fcPos == "none" then
            factionIcon:Hide()
            factionIcon._art:Hide()
            if pf._factionOverlay then pf._factionOverlay:Hide() end
        else
            local fcX = DBVal(fcPos .. "SlotXOffset") or 0
            local fcY = DBVal(fcPos .. "SlotYOffset") or 0
            local fcSz = ns.NP_ElementSize("faction", DB())
            -- Sharing the slot with a showing indicator (the elite sample, else the
            -- quest icon): stack behind it, overlapping by 40%, up or down in the
            -- Bottom slot (matches NameplateFrame:UpdateFaction).
            if fcCombined and pf._qi.ext > 0 then
                local step = math.floor((classIcon:IsShown() and reIconSz or pf._qi.sz) * 0.6 + 0.5)
                fcY = fcY + ((fcPos == "bottom") and -step or step)
            end
            local mine = UnitFactionGroup("player")
            local fac = (mine == "Horde") and "Alliance" or "Horde"
            local fStyle = DBVal("factionStyle") or defaults.factionStyle
            EllesmereUI.SetFactionArt(factionIcon._art, fStyle, fac, EllesmereUI.FactionBadgeFor(fStyle, "player"))
            EllesmereUI.FitFactionArt(factionIcon._art, fcSz)
            factionIcon:SetSize(fcSz, fcSz)
            if fcPos == "top" then
                factionTopExtent = debuffY + fcSz + fcY
            elseif fcPos == "topleft" or fcPos == "topright" then
                factionTopExtent = 2 + fcSz + ns.NP_TopCornerLift(fcPos, DB()) + fcY
            end
            if fcPos == "top" then
                factionIcon:SetPoint("BOTTOM", health, "TOP", fcX, debuffY + cpPush + fcY)
            elseif fcPos == "left" then
                local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                factionIcon:SetPoint("RIGHT", health, "LEFT", -sideOff - castIconLeftPush - FullPush("left", fcY, fcSz) + fcX, fcY)
            elseif fcPos == "right" then
                local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                factionIcon:SetPoint("LEFT", health, "RIGHT", sideOff + castIconRightPush + FullPush("right", fcY, fcSz) + fcX, fcY)
            elseif fcPos == "topleft" then
                factionIcon:SetPoint("BOTTOMLEFT", health, "TOPLEFT", fcX, 2 + cpPush + ns.NP_TopCornerLift("topleft", DB()) + fcY)
            elseif fcPos == "topright" then
                factionIcon:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", fcX, 2 + cpPush + ns.NP_TopCornerLift("topright", DB()) + fcY)
            elseif fcPos == "bottom" then
                factionIcon:SetPoint("TOP", cast, "BOTTOM", fcX, -2 + fcY)
            end
            factionIcon:Show()
            factionIcon._art:Show()
            if pf._factionOverlay then pf._factionOverlay:Show() end
        end

        -- Quest Objective Text sample, placed like the Rare/Quest icon above (its
        -- hit overlay is the frame's child, so it shows and hides with it). The
        -- name width, chain, arrow and height passes below read pf._qt.
        do
            local qt = pf._qt
            local f = qt.frame
            local pos = self._mode and "none" or ns.NP_GetQuestTextSlot(DB())
            qt.pos = pos
            f:ClearAllPoints()
            if pos == "none" or (not standalone and not optState.showQuestTextPreview) then
                qt.shown = false
                f:Hide()
                if qt.icon then qt.icon:Hide() end
            else
                local x = DBVal(pos .. "SlotXOffset") or 0
                local y = DBVal(pos .. "SlotYOffset") or 0
                local fs = qt.fs
                local textSize = ns.NP_QuestTextSize(DB())
                SetPVFont(fs, fontPath, textSize, npOutline)
                local counterW = math.max(math.ceil(fs:GetStringWidth() or 0), 1)
                local counterH = math.max(math.ceil(fs:GetStringHeight() or 0), 1)
                local w, h = counterW, counterH
                if DBVal("showQuestObjectiveTypeIcon") == true then
                    local scale = DBVal("questObjectiveTypeIconScale") or 100
                    local textX, iconX, iconSize
                    w, h, textX, iconX, iconSize = ns.NP_QuestTypeIconLayout(counterW, counterH, textSize, scale,
                        DBVal("questObjectiveTypeIconSide") == "left")
                    local icon = qt.icon
                    if not icon then
                        icon = f:CreateTexture(nil, "ARTWORK")
                        qt.icon = icon
                    end
                    local style = DBVal("questObjectiveTypeIconStyle") or "blizzard"
                    if qt.iconStyle ~= style then
                        ns.NP_QuestTypeIconArt(icon, "item", style)
                        qt.iconStyle = style
                    end
                    fs:ClearAllPoints()
                    fs:SetPoint("CENTER", f, "CENTER", textX, 0)
                    icon:ClearAllPoints()
                    icon:SetSize(iconSize, iconSize)
                    icon:SetPoint("LEFT", f, "CENTER", iconX, 0)
                    icon:Show()
                    qt.iconLayoutOn = true
                else
                    if qt.iconLayoutOn then
                        fs:ClearAllPoints()
                        fs:SetPoint("CENTER", f, "CENTER", 0, 0)
                        qt.iconLayoutOn = nil
                    end
                    if qt.icon and qt.icon:IsShown() then qt.icon:Hide() end
                end
                f:SetSize(w, h)
                if pos == "top" then
                    f:SetPoint("BOTTOM", health, "TOP", x, debuffY + cpPush + y)
                elseif pos == "left" then
                    local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                    f:SetPoint("RIGHT", health, "LEFT", -sideOff - castIconLeftPush - FullPush("left", y, h) + x, y)
                elseif pos == "right" then
                    local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
                    f:SetPoint("LEFT", health, "RIGHT", sideOff + castIconRightPush + FullPush("right", y, h) + x, y)
                elseif pos == "topleft" then
                    f:SetPoint("BOTTOMLEFT", health, "TOPLEFT", x, 2 + cpPush + ns.NP_TopCornerLift("topleft", DB()) + y)
                elseif pos == "topright" then
                    f:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", x, 2 + cpPush + ns.NP_TopCornerLift("topright", DB()) + y)
                elseif pos == "bottom" then
                    f:SetPoint("TOP", cast, "BOTTOM", x, -2 + y)
                end
                qt.x, qt.y, qt.w, qt.h, qt.shown = x, y, w, h, true
                f:Show()
            end
        end

        -- Arrow positioning happens after all auras are placed (arrows sit OUTSIDE the auras).

        -- Cast bar spans the health bar width. With "Make Icon Part of the Bar" it shrinks + shifts right so the icon (anchored to its left edge) sits inside the width; otherwise the icon hangs outside.
        local pIconW = 0
        local pShiftX = 0
        local pCastW = barW
        local pCastY = (DBVal("castBarOffsetY") or defaults.castBarOffsetY)
        if previewGlow.classic and ns.NP_ClassicCastLayout then
            -- Classic WoW UI, as live (ns.LayoutCastBar): the vanilla cast border
            -- hangs under the health border, plate under plain end, the stock gap lower.
            local drop
            pShiftX, pCastW, drop = ns.NP_ClassicCastLayout(barW, barH, castH)
            pCastY = pCastY + drop
        elseif showIcon and iconInWidth and not fullSize then
            pIconW = castH * iconScale
            if not onRight then pShiftX = pIconW end
        end
        cast:ClearAllPoints()
        cast:SetSize(math.max(1, pCastW - pIconW), castH)
        cast:SetPoint("TOPLEFT", health, "BOTTOMLEFT", pShiftX + ns.GetCastBarOffsetX(), pCastY)
        do
            local cTexKey = DBVal("castBarTexture") or "none"
            local cTexPath = EllesmereUI.ResolveTexturePath(ns.healthBarTextures, cTexKey, "Interface\\Buttons\\WHITE8x8")
            cast:SetStatusBarTexture(cTexPath)
            UnsnapTex(cast:GetStatusBarTexture())
        end
        cast:SetStatusBarColor(cbColor.r, cbColor.g, cbColor.b, 1)
        -- Cast icon: size/anchor per side or full-size; SetSize (not SetScale) keeps AddBorder pixel-perfect. Full-size pins to the cast bottom so the square reaches the health top (zero-gap bar stack).
        castParts.iconFrame:ClearAllPoints()
        castParts.iconFrame:SetScale(1)
        if showIcon and previewGlow.classic and ns.NP_ClassicIconOffset then
            -- Classic WoW UI, as live (ns.LayoutCastIcon): the icon in the
            -- vanilla cast border's plate.
            local C = ns.NP_CLASSIC
            local ix, iy = ns.NP_ClassicIconOffset(castH)
            castParts.iconFrame:SetSize(C.icon * castH, C.icon * castH)
            castParts.iconFrame:SetPoint("CENTER", cast, "LEFT", ix + iconXOff, iy + iconYOff)
            castParts.iconFrame:Show()
        elseif showIcon then
            if fullSize then
                local fs = barH + castH
                castParts.iconFrame:SetSize(fs, fs)
                if onRight then
                    castParts.iconFrame:SetPoint("BOTTOMLEFT", cast, "BOTTOMRIGHT", iconXOff, iconYOff)
                else
                    castParts.iconFrame:SetPoint("BOTTOMRIGHT", cast, "BOTTOMLEFT", iconXOff, iconYOff)
                end
            else
                local scaledH = castH * iconScale
                castParts.iconFrame:SetSize(scaledH, scaledH)
                if onRight then
                    castParts.iconFrame:SetPoint("TOPLEFT", cast, "TOPRIGHT", iconXOff, iconYOff)
                else
                    castParts.iconFrame:SetPoint("TOPRIGHT", cast, "TOPLEFT", iconXOff, iconYOff)
                end
            end
            castParts.iconFrame:Show()
        else
            castParts.iconFrame:SetSize(castH, castH)
            castParts.iconFrame:SetPoint("TOPRIGHT", cast, "TOPLEFT", 0, 0)
            castParts.iconFrame:Hide()
        end
        -- Custom icon borders (Icon Borders cog), over the 1px edges and insets set above.
        previewGlow.iconBorders(customOn, showIcon)
        -- The classic spark is a square sized by applyClassic below.
        if not previewGlow.classic then castParts.spark:SetHeight(castH) end
        -- Show Spark (Cast Color cog): default on; explicit false hides it.
        castParts.spark:SetShown(DBVal("castBarSparkEnabled") ~= false)
        -- No cast bar on the bare preview (its icon, texts, spark and stock art are its
        -- children); it stays laid out, so nothing anchored to it loses its place.
        cast:SetShown(not self._mode)

        -- Name font + color + position (font size set per-slot below)
        local nameYOff = DBVal("nameYOffset") or defaults.nameYOffset

        -- Slot-based text positioning Read slot assignments
        local slotTop    = DBVal("textSlotTop") or defaults.textSlotTop
        local slotRight  = DBVal("textSlotRight") or defaults.textSlotRight
        local slotLeft   = DBVal("textSlotLeft") or defaults.textSlotLeft
        local slotCenter = DBVal("textSlotCenter") or defaults.textSlotCenter
        local slotBL = DBVal("textSlotBottomLeft") or defaults.textSlotBottomLeft
        local slotBR = DBVal("textSlotBottomRight") or defaults.textSlotBottomRight

        -- Hide all text elements first
        nameFS:Hide()
        hpText:Hide()
        hpNumber:Hide()
        lvlText:Hide()
        pf._totFS:Hide()
        nameFS:ClearAllPoints()
        hpText:ClearAllPoints()
        hpNumber:ClearAllPoints()
        lvlText:ClearAllPoints()
        pf._totFS:ClearAllPoints()
        for _, fs in pairs(pf._customFS) do
            fs:Hide()
            fs:ClearAllPoints()
        end

        -- Helper: position a health-related element in a bar slot
        local function PlaceHealthInBar(element, anchor, point, xOff, yOff, fontSize, cr, cg, cb, slotKey)
            if element == "none" then return end  -- an empty slot styles no other slot's text
            yOff = yOff or 0
            local namesUnit
            local dec = slotKey and DBVal(slotKey .. "PctDecimal") == true
            local hfs = (element == "custom") and pf._customFS[slotKey]
                or (element == "healthNumber") and hpNumber
                or (element == "level") and lvlText
                or (element == "targetOfTarget") and pf._totFS or hpText
            -- A font string a saved profile gives two slots goes to the one live places
            -- last: a later bar slot here, but Top, placed first here, is placed last live.
            local fsKey = ns.NP_ElementFSKey(element, slotKey)
            if fsKey and not ns.IsNameElement(slotTop) and fsKey == ns.NP_ElementFSKey(slotTop, "textSlotTop") then return end
            if fsKey then hfs:ClearAllPoints() end
            if element == "healthPercent" or element == "healthPercentNoSign" then
                SetPVFont(hpText, fontPath, fontSize, npOutline)
                hpText:SetParent(healthTextFrame)
                hpText:SetText(element == "healthPercentNoSign" and (dec and pctNoSignStrDec or pctNoSignStr) or (dec and pctStrDec or pctStr))
                hpText:SetPoint(point, health, anchor, xOff, yOff)
                hpText:SetTextColor(cr, cg, cb, 1)
                hpText:Show()
            elseif element == "healthNumber" then
                SetPVFont(hpNumber, fontPath, fontSize, npOutline)
                hpNumber:SetParent(healthTextFrame)
                hpNumber:SetText(hpNumStr)
                hpNumber:SetPoint(point, health, anchor, xOff, yOff)
                hpNumber:SetTextColor(cr, cg, cb, 1)
                hpNumber:Show()
            elseif ns.IsComboHealthText(element) then
                SetPVFont(hpText, fontPath, fontSize, npOutline)
                hpText:SetParent(healthTextFrame)
                ns.SetCombinedHealthText(hpText, element, dec and pctStrDec or pctStr, hpNumStr, hpMaxStr)
                hpText:SetPoint(point, health, anchor, xOff, yOff)
                hpText:SetTextColor(cr, cg, cb, 1)
                hpText:Show()
            elseif element == "level" or element == "targetOfTarget" then
                local fs = (element == "level") and lvlText or pf._totFS
                if fs ~= lvlText then cr, cg, cb = pf._totSampleColor(slotKey, cr, cg, cb) end
                SetPVFont(fs, fontPath, fontSize, npOutline)
                if fs ~= lvlText then fs:SetText(pf._totSample(slotKey)) end
                fs:SetParent(healthTextFrame)
                fs:SetPoint(point, health, anchor, xOff, yOff)
                fs:SetTextColor(cr, cg, cb, 1)
                fs:Show()
            elseif element == "custom" then
                local fs = pf._customFS[slotKey]
                SetPVFont(fs, fontPath, fontSize, npOutline)
                fs:SetParent(healthTextFrame)
                namesUnit = pf._pvCustom(fs, slotKey)
                fs:SetPoint(point, health, anchor, xOff, yOff)
                fs:SetTextColor(cr, cg, cb, 1)
                fs:Show()
            end
            -- Per-slot Width % + Wrap mirrors runtime. At 100% (default) the FontString stays UNCONSTRAINED (SetWidth 0): a width box on a single-point-anchored FontString ignores SetJustifyH and drifts to centre, so only impose one below 100%.
            -- Corner slots anchor by a corner of their own; justify by its side.
            hfs:SetJustifyH(((point == "TOPLEFT" or point == "BOTTOMLEFT") and "LEFT")
                or ((point == "TOPRIGHT" or point == "BOTTOMRIGHT") and "RIGHT") or point)
            -- The corner slots never truncate (no Width % or Wrap), as live.
            local noClip = slotKey == "textSlotBottomLeft" or slotKey == "textSlotBottomRight"
                or slotKey == "textSlotTopLeft" or slotKey == "textSlotTopRight"
            local hwpct = (not noClip and slotKey and DBVal(slotKey .. "WidthPct")) or 100
            local hw = 0
            if namesUnit and not noClip then
                -- The bar left by the other bar texts (live: NP_BarRestWidth).
                hw = math.max((barW - ns.GetHealthBarWidth() + ns.NP_BarRestWidth(slotKey, DB())) * hwpct / 100, 20)
            elseif hwpct < 100 then
                hw = barW * hwpct / 100
            end
            hfs:SetWidth(hw)
            local hwrap = false
            if not noClip and slotKey and DBVal(slotKey .. "Wrap") == true then hwrap = true end
            hfs:SetWordWrap(hwrap)
            hfs:SetMaxLines(hwrap and 2 or 1)
            if element == "custom" and hw > 0 then ns.ReflowFontString(hfs) end
        end

        -- Helper: position a health-related element in the top slot
        local function PlaceHealthOnTop(element, txOff, tyOff, fontSize, cr, cg, cb, slotKey)
            txOff = txOff or 0
            tyOff = tyOff or 0
            local namesUnit
            local dec = slotKey and DBVal(slotKey .. "PctDecimal") == true
            if element == "healthPercent" or element == "healthPercentNoSign" then
                SetPVFont(hpText, fontPath, fontSize, npOutline)
                hpText:SetText(element == "healthPercentNoSign" and (dec and pctNoSignStrDec or pctNoSignStr) or (dec and pctStrDec or pctStr))
                hpText:SetParent(topTextFrame)
                hpText:SetPoint("BOTTOM", health, "TOP", txOff, 4 + nameYOff + cpPush + tyOff)
                hpText:SetTextColor(cr, cg, cb, 1)
                hpText:Show()
            elseif element == "healthNumber" then
                SetPVFont(hpNumber, fontPath, fontSize, npOutline)
                hpNumber:SetText(hpNumStr)
                hpNumber:SetParent(topTextFrame)
                hpNumber:SetPoint("BOTTOM", health, "TOP", txOff, 4 + nameYOff + cpPush + tyOff)
                hpNumber:SetTextColor(cr, cg, cb, 1)
                hpNumber:Show()
            elseif ns.IsComboHealthText(element) then
                SetPVFont(hpText, fontPath, fontSize, npOutline)
                ns.SetCombinedHealthText(hpText, element, dec and pctStrDec or pctStr, hpNumStr, hpMaxStr)
                hpText:SetParent(topTextFrame)
                hpText:SetPoint("BOTTOM", health, "TOP", txOff, 4 + nameYOff + cpPush + tyOff)
                hpText:SetTextColor(cr, cg, cb, 1)
                hpText:Show()
            elseif element == "level" or element == "targetOfTarget" then
                local fs = (element == "level") and lvlText or pf._totFS
                if fs ~= lvlText then cr, cg, cb = pf._totSampleColor(slotKey, cr, cg, cb) end
                SetPVFont(fs, fontPath, fontSize, npOutline)
                if fs ~= lvlText then fs:SetText(pf._totSample(slotKey)) end
                fs:SetParent(topTextFrame)
                fs:SetPoint("BOTTOM", health, "TOP", txOff, 4 + nameYOff + cpPush + tyOff)
                fs:SetTextColor(cr, cg, cb, 1)
                fs:Show()
            elseif element == "custom" then
                local fs = pf._customFS[slotKey]
                SetPVFont(fs, fontPath, fontSize, npOutline)
                namesUnit = pf._pvCustom(fs, slotKey)
                fs:SetParent(topTextFrame)
                fs:SetPoint("BOTTOM", health, "TOP", txOff, 4 + nameYOff + cpPush + tyOff)
                fs:SetTextColor(cr, cg, cb, 1)
                fs:Show()
            end
            -- Per-slot Width % + Wrap mirrors runtime. Top slot is centered and stays unconstrained at 100% (see PlaceHealthInBar for why a width box mis-positions the text).
            local hfs = (element == "custom") and pf._customFS[slotKey]
                or (element == "healthNumber") and hpNumber
                or (element == "level") and lvlText
                or (element == "targetOfTarget") and pf._totFS or hpText
            hfs:SetJustifyH("CENTER")
            local hwpct = (slotKey and DBVal(slotKey .. "WidthPct")) or 100
            local hw = 0
            if namesUnit then
                -- Centred between the Top Left / Top Right texts, as live.
                hw = math.max((barW - 2 * math.max(ns.NP_TopCornerTextWidth("textSlotTopLeft", DB()),
                    ns.NP_TopCornerTextWidth("textSlotTopRight", DB()))) * hwpct / 100, 20)
            elseif hwpct < 100 then
                hw = barW * hwpct / 100
            end
            hfs:SetWidth(hw)
            local hwrap = false
            if slotKey and DBVal(slotKey .. "Wrap") == true then hwrap = true end
            hfs:SetWordWrap(hwrap)
            hfs:SetMaxLines(hwrap and 2 or 1)
        end

        -- Enemy name truncation mirrors runtime (width % of bar-derived width + wrap toggle), applied to the shared preview name FontString.
        local pvNameWPct = DBVal("enemyNameWidthPct") or defaults.enemyNameWidthPct
        local pvNameWrap = DBVal("enemyNameWrap") == true
        nameFS:SetWordWrap(pvNameWrap)
        nameFS:SetNonSpaceWrap(false)
        nameFS:SetMaxLines(pvNameWrap and 2 or 1)
        local pvNameMarkerEnabled = DBVal("nameRaidMarkerEnabled") == true
        local pvNameMarkerSize = DBVal("nameRaidMarkerSize") or defaults.nameRaidMarkerSize or 14
        local pvNameMarkerReserve = pvNameMarkerEnabled and (pvNameMarkerSize + NAME_RAID_MARKER_GAP) or 0
        local pvNameSlotKey

        local function LayoutPreviewNameRaidMarker()
            if not (pvNameMarkerEnabled and pvNameSlotKey and nameFS:IsShown()) then
                nameRaidFrame:Hide()
                return
            end
            nameRaidFrame:SetParent((pvNameSlotKey == "textSlotTop") and topTextFrame or healthTextFrame)
            nameRaidFrame:SetFrameLevel(health:GetFrameLevel() + 12)
            nameRaidFrame:SetSize(pvNameMarkerSize, pvNameMarkerSize)
            nameRaidFrame:ClearAllPoints()
            nameRaidFrame:SetPoint("RIGHT", nameFS, "LEFT", -NAME_RAID_MARKER_GAP, 0)
            if SetRaidTargetIconTexture then SetRaidTargetIconTexture(nameRaidIcon, 1) end
            nameRaidFrame:Show()
        end

        -- Helper: position the name in a bar slot
        local function PlaceNameInBar(anchor, point, xOff, justify, txOff, tyOff, fontSize, cr, cg, cb, nameSlotKey)
            txOff = txOff or 0
            tyOff = tyOff or 0
            pvNameSlotKey = nameSlotKey
            local markerShift = 0
            if pvNameMarkerEnabled then
                markerShift = (justify == "LEFT") and pvNameMarkerReserve or ((justify == "CENTER") and (pvNameMarkerReserve * 0.5) or 0)
            end
            SetPVFont(nameFS, fontPath, fontSize, npOutline)
            nameFS:SetParent(healthTextFrame)
            nameFS:SetPoint(point, health, anchor, xOff + txOff + markerShift, tyOff)
            nameFS:SetJustifyH(justify)
            if nameSlotKey == "textSlotBottomLeft" or nameSlotKey == "textSlotBottomRight"
                or nameSlotKey == "textSlotTopLeft" or nameSlotKey == "textSlotTopRight" then
                -- On a corner of the bar the name never truncates (no width box, one line), as live.
                nameFS:SetWidth(0)
                nameFS:SetWordWrap(false)
                nameFS:SetMaxLines(1)
            else
                -- Estimate health text width in opposing bar slots
                local usedWidth = 0
                local barSlotInfo = {
                    { key = "textSlotRight",  slot = slotRight },
                    { key = "textSlotLeft",   slot = slotLeft },
                    { key = "textSlotCenter", slot = slotCenter },
                }
                for _, info in ipairs(barSlotInfo) do
                    if info.key ~= nameSlotKey then
                        local el = info.slot
                        if el == "custom" then
                            usedWidth = usedWidth + ns.NP_CustomWidth(info.key, DB())
                        elseif el ~= "none" and not ns.IsNameElement(el) then
                            usedWidth = usedWidth + ns.EstimateHealthTextWidth(el)
                        end
                    end
                end
                nameFS:SetWidth(math.max((barW - usedWidth - pvNameMarkerReserve) * pvNameWPct / 100, 20))
            end
            nameFS:SetTextColor(cr, cg, cb, 1)
            nameFS:Show()
        end

        -- Process top slot
        local topXOff = DBVal("textSlotTopXOffset") or 0
        local topYOff = DBVal("textSlotTopYOffset") or 0
        local topFontSz = DBVal("textSlotTopSize") or defaults.textSlotTopSize
        local topC = previewGlow.slotColor("textSlotTop")
        if ns.IsNameElement(slotTop) then
            pvNameSlotKey = "textSlotTop"
            SetPVFont(nameFS, fontPath, topFontSz, npOutline)
            nameFS:SetParent(topTextFrame)
            nameFS:SetPoint("BOTTOM", health, "TOP", topXOff + (pvNameMarkerReserve * 0.5), 4 + nameYOff + cpPush + topYOff)
            nameFS:SetJustifyH("CENTER")
            -- Centred between the Top Left / Top Right texts, as live.
            local nameW = barW - pvNameMarkerReserve - 2 * math.max(ns.NP_TopCornerTextWidth("textSlotTopLeft", DB()),
                ns.NP_TopCornerTextWidth("textSlotTopRight", DB()))
            -- Room is taken only by what shows on the name's row (Top or a top corner), as
            -- live (ns.NP_OnNameRow): the raid marker, the two indicators, the Quest
            -- Objective Text, and the faction badge where it stands alone.
            if showRM and ns.NP_OnNameRow(rmPos) then
                nameW = nameW - 2 * (rmSize - 2) - 7
            end
            if ns.NP_OnNameRow(clPos) then
                if classIcon:IsShown() then nameW = nameW - (reIconSz + 4) end
                if pf._qi.shown then nameW = nameW - (pf._qi.sz + 4) end
            end
            if pf._qt.shown and ns.NP_OnNameRow(pf._qt.pos) then nameW = nameW - (pf._qt.w + 4) end
            if factionIcon:IsShown() and not (fcCombined and pf._qi.ext > 0) and ns.NP_OnNameRow(fcPos) then
                nameW = nameW - (ns.NP_ElementSize("faction", DB()) + 4)
            end
            nameFS:SetWidth(math.max(nameW * pvNameWPct / 100, 20))
            nameFS:SetTextColor(topC.r, topC.g, topC.b, 1)
            nameFS:Show()
        else
            PlaceHealthOnTop(slotTop, topXOff, topYOff, topFontSz, topC.r, topC.g, topC.b, "textSlotTop")
        end

        -- Process right slot
        local rightXOff = DBVal("textSlotRightXOffset") or 0
        local rightYOff = DBVal("textSlotRightYOffset") or 0
        local rightFontSz = DBVal("textSlotRightSize") or defaults.textSlotRightSize
        local rightC = previewGlow.slotColor("textSlotRight")
        if ns.IsNameElement(slotRight) then
            PlaceNameInBar("RIGHT", "RIGHT", -2, "RIGHT", rightXOff, rightYOff, rightFontSz, rightC.r, rightC.g, rightC.b, "textSlotRight")
        else
            PlaceHealthInBar(slotRight, "RIGHT", "RIGHT", -2 + rightXOff, rightYOff, rightFontSz, rightC.r, rightC.g, rightC.b, "textSlotRight")
        end

        -- Process left slot
        local leftXOff = DBVal("textSlotLeftXOffset") or 0
        local leftYOff = DBVal("textSlotLeftYOffset") or 0
        local leftFontSz = DBVal("textSlotLeftSize") or defaults.textSlotLeftSize
        local leftC = previewGlow.slotColor("textSlotLeft")
        if ns.IsNameElement(slotLeft) then
            PlaceNameInBar("LEFT", "LEFT", 4, "LEFT", leftXOff, leftYOff, leftFontSz, leftC.r, leftC.g, leftC.b, "textSlotLeft")
        else
            PlaceHealthInBar(slotLeft, "LEFT", "LEFT", 4 + leftXOff, leftYOff, leftFontSz, leftC.r, leftC.g, leftC.b, "textSlotLeft")
        end

        -- Process center slot
        local centerXOff = DBVal("textSlotCenterXOffset") or 0
        local centerYOff = DBVal("textSlotCenterYOffset") or 0
        local centerFontSz = DBVal("textSlotCenterSize") or defaults.textSlotCenterSize
        local centerC = previewGlow.slotColor("textSlotCenter")
        if ns.IsNameElement(slotCenter) then
            PlaceNameInBar("CENTER", "CENTER", 0, "CENTER", centerXOff, centerYOff, centerFontSz, centerC.r, centerC.g, centerC.b, "textSlotCenter")
        else
            PlaceHealthInBar(slotCenter, "CENTER", "CENTER", centerXOff, centerYOff, centerFontSz, centerC.r, centerC.g, centerC.b, "textSlotCenter")
        end

        -- Process the bottom slots: under the health bar's corners, below the
        -- cast bar (the Display page's preview always shows one), as live while
        -- casting; right under the health bar on the bare preview, as live otherwise.
        do
            -- Clamped at 0 like live: a raised cast bar never lifts them.
            local by = (self._mode and 0 or math.min(0, pCastY - castH)) - 2
            local ext = 0
            for i = 1, 2 do
                local key = (i == 1) and "textSlotBottomLeft" or "textSlotBottomRight"
                local el = (i == 1) and slotBL or slotBR
                local corner = (i == 1) and "LEFT" or "RIGHT"
                local c = previewGlow.slotColor(key)
                local sz = DBVal(key .. "Size") or defaults[key .. "Size"]
                local bx, byo = DBVal(key .. "XOffset") or 0, by + (DBVal(key .. "YOffset") or 0)
                if ns.IsNameElement(el) then
                    PlaceNameInBar("BOTTOM" .. corner, "TOP" .. corner, 0, corner, bx, byo, sz, c.r, c.g, c.b, key)
                elseif el ~= "none" then
                    PlaceHealthInBar(el, "BOTTOM" .. corner, "TOP" .. corner, bx, byo, sz, c.r, c.g, c.b, key)
                end
                if el ~= "none" then ext = math.max(ext, sz + 2 - (DBVal(key .. "YOffset") or 0)) end
            end
            -- Read by the preview height below (a table field: no new pf.Update local).
            previewGlow.botTextH = ext
        end
        -- Process the top corner slots: over the health bar's top corners at the Top
        -- text's height, above the class power pips while the preview shows them, as live.
        do
            for i = 1, 2 do
                local key = (i == 1) and "textSlotTopLeft" or "textSlotTopRight"
                local el = DBVal(key) or defaults[key]
                local corner = (i == 1) and "LEFT" or "RIGHT"
                local c = previewGlow.slotColor(key)
                local sz = DBVal(key .. "Size") or defaults[key .. "Size"]
                local tx = DBVal(key .. "XOffset") or 0
                local ty = 4 + nameYOff + cpPush + (DBVal(key .. "YOffset") or 0)
                if ns.IsNameElement(el) then
                    PlaceNameInBar("TOP" .. corner, "BOTTOM" .. corner, 0, corner, tx, ty, sz, c.r, c.g, c.b, key)
                elseif el ~= "none" then
                    PlaceHealthInBar(el, "TOP" .. corner, "BOTTOM" .. corner, tx, ty, sz, c.r, c.g, c.b, key)
                end
            end
        end
        -- Preview sample for whichever name-family variant is slotted (player level stands in for mob level), run after slot branches so text re-flows under the new justify (SetJustifyH alone won't re-flow it). The name slot's key carries its Level | Name part colors.
        ns.SetNameElementText(nameFS,
            (ns.IsNameElement(slotTop) and slotTop)
            or (ns.IsNameElement(slotRight) and slotRight)
            or (ns.IsNameElement(slotLeft) and slotLeft)
            or (ns.IsNameElement(slotCenter) and slotCenter)
            or (ns.IsNameElement(slotBL) and slotBL)
            or (ns.IsNameElement(slotBR) and slotBR)
            or (ns.IsNameElement(DBVal("textSlotTopLeft")) and DBVal("textSlotTopLeft"))
            or (ns.IsNameElement(DBVal("textSlotTopRight")) and DBVal("textSlotTopRight"))
            or "enemyName",
            -- The slot's Name Format, as live; a Name | Level name cut to its box, as live.
            ns.NP_FormatName(EllesmereUI.L("Enemy Name Text"), pvNameSlotKey), "player", pvNameSlotKey,
            ns.NP_NameHasBox(pvNameSlotKey) and nameFS:GetWidth() or nil)
        ns.ReflowFontString(nameFS)
        -- As live, only a casting plate hides its name; the bare preview draws no cast bar.
        if not self._mode and DBVal("hideEnemyNameWhileCasting") == true then nameFS:Hide() end
        LayoutPreviewNameRaidMarker()
        PreviewNameStrata(pf, health, nameFS, nameRaidFrame,
            pvNameSlotKey and DBVal(pvNameSlotKey .. "Strata") or "MEDIUM")

        -- Health bar color: the "enemies in combat" color, or the Target / Focus Color
        -- on that preview while it is enabled (as live, GetReactionColor).
        local eic = (DB() and DB().enemyInCombat) or defaults.enemyInCombat
        if (self._mode == "target" or self._mode == "focus") and DBVal(self._mode .. "ColorEnabled") then
            eic = DBVal(self._mode) or eic
        end
        health:SetStatusBarColor(eic.r, eic.g, eic.b, 1)

        -- Cast text sizes, colors, and offsets
        local cns = DBVal("castNameSize") or defaults.castNameSize
        local cts = DBVal("castTargetSize") or defaults.castTargetSize
        local cnc = (DB() and DB().castNameColor) or defaults.castNameColor
        local ctmSz = DBVal("castTimerSize") or defaults.castTimerSize
        local ctmC = (DB() and DB().castTimerColor) or defaults.castTimerColor
        local cnOX = DBVal("castNameOffsetX") or defaults.castNameOffsetX
        local cnOY = DBVal("castNameOffsetY") or defaults.castNameOffsetY
        local ctOX = DBVal("castTargetOffsetX") or defaults.castTargetOffsetX
        local ctOY = DBVal("castTargetOffsetY") or defaults.castTargetOffsetY
        local tmOX = DBVal("castTimerOffsetX") or defaults.castTimerOffsetX
        local tmOY = DBVal("castTimerOffsetY") or defaults.castTimerOffsetY
        SetPVFont(castParts.nameFS, fontPath, cns, npOutline)
        SetPVFont(castParts.targetFS, fontPath, cts, npOutline)
        SetPVFont(castParts.timerFS, fontPath, ctmSz, npOutline)
        castParts.timerFS:SetTextColor(ctmC.r, ctmC.g, ctmC.b, 1)
        castParts.nameFS:SetTextColor(cnc.r, cnc.g, cnc.b, 1)
        local dbRef = DB()
        local pvShowTimer = defaults.showCastTimer
        if dbRef and dbRef.showCastTimer ~= nil then pvShowTimer = dbRef.showCastTimer end
        local pvNameSide   = (dbRef and dbRef.castNameSide)   or defaults.castNameSide
        local pvTargetSide = (dbRef and dbRef.castTargetSide) or defaults.castTargetSide
        local pvTimerSide  = (dbRef and dbRef.castTimerSide)  or defaults.castTimerSide
        local pvCombine = dbRef and dbRef.castCombineNameTarget == true
        local pvTimerW = ctmSz * 2.2
        -- Per-element cast text truncation (% of cast bar width + wrap), mirroring runtime.
        local pvNameTextW = barW * (DBVal("castNameWidthPct") or defaults.castNameWidthPct) / 100
        local pvTgtTextW  = barW * (DBVal("castTargetWidthPct") or defaults.castTargetWidthPct) / 100
        local pvCNameWrap = DBVal("castNameWrap") == true
        local pvCTgtWrap  = DBVal("castTargetWrap") == true
        castParts.nameFS:SetWordWrap(pvCNameWrap)
        castParts.nameFS:SetMaxLines(pvCNameWrap and 2 or 1)
        castParts.targetFS:SetWordWrap(pvCTgtWrap)
        castParts.targetFS:SetNonSpaceWrap(false)
        castParts.targetFS:SetMaxLines(pvCTgtWrap and 2 or 1)
        -- Spell name
        castParts.nameFS:ClearAllPoints()
        if pvNameSide == "none" then
            castParts.nameFS:Hide()
        else
            local pt, xb, jh = ns.GetCastTextAnchor(pvNameSide, pvShowTimer and pvTimerSide == pvNameSide, pvTimerW, false)
            castParts.nameFS:SetWidth(pvCombine and (barW * (DBVal("castCombinedWidthPct") or defaults.castCombinedWidthPct) / 100) or pvNameTextW)
            castParts.nameFS:SetJustifyH(jh)
            castParts.nameFS:SetPoint(pt, cast, pt, xb + cnOX, cnOY)
            castParts.nameFS:Show()
        end
        -- Spell target
        castParts.targetFS:ClearAllPoints()
        if pvCombine or pvTargetSide == "none" then
            castParts.targetFS:Hide()
        else
            local pt, xb, jh = ns.GetCastTextAnchor(pvTargetSide, pvShowTimer and pvTimerSide == pvTargetSide, pvTimerW, false)
            castParts.targetFS:SetWidth(pvTgtTextW)
            castParts.targetFS:SetJustifyH(jh)
            castParts.targetFS:SetPoint(pt, cast, pt, xb + ctOX, ctOY)
            castParts.targetFS:Show()
        end
        -- Cast timer (side only "left"/"right"; visibility via showCastTimer)
        castParts.timerFS:ClearAllPoints()
        if pvShowTimer then
            local tpt, txb, tjh = ns.GetCastTextAnchor(pvTimerSide, false, pvTimerW, true)
            castParts.timerFS:SetWidth(pvTimerW)
            castParts.timerFS:SetJustifyH(tjh)
            castParts.timerFS:SetPoint(tpt, cast, tpt, txb + tmOX, tmOY)
            castParts.timerFS:Show()
        else
            castParts.timerFS:Hide()
        end
        -- Force new justify onto already-rendered text (JustifyH alone won't re-flow it; see ns.ReflowFontString).
        ns.ReflowFontString(castParts.nameFS)
        ns.ReflowFontString(castParts.targetFS)
        ns.ReflowFontString(castParts.timerFS)
        local useClassColor = defaults.castTargetClassColor
        if dbRef and dbRef.castTargetClassColor ~= nil then useClassColor = dbRef.castTargetClassColor end
        local pvTargetHex
        if useClassColor then
            local _, pClass = UnitClass("player")
            local c = pClass and RAID_CLASS_COLORS and RAID_CLASS_COLORS[pClass]
            if c then
                castParts.targetFS:SetTextColor(c.r, c.g, c.b, 1)
                pvTargetHex = (c.GenerateHexColor and c:GenerateHexColor()) or c.colorStr or "ffffffff"
            else
                castParts.targetFS:SetTextColor(1, 1, 1, 1)
                pvTargetHex = "ffffffff"
            end
        else
            local ctc = (dbRef and dbRef.castTargetColor) or defaults.castTargetColor
            castParts.targetFS:SetTextColor(ctc.r, ctc.g, ctc.b, 1)
            pvTargetHex = string.format("ff%02x%02x%02x",
                math.floor(ctc.r * 255 + 0.5), math.floor(ctc.g * 255 + 0.5), math.floor(ctc.b * 255 + 0.5))
        end
        local pvTargetText = UnitName("player") or EllesmereUI.L("Spell Target")
        castParts.targetFS:SetText(pvTargetText)
        if pvCombine then
            castParts.nameFS:SetFormattedText("%s - |c" .. pvTargetHex .. "%s|r",
                EllesmereUI.L("Spell Name"), pvTargetText)
        else
            castParts.nameFS:SetText(EllesmereUI.L("Spell Name"))
        end

        -- Name/target/timer widths are set per-element above (each uses its configured % of bar width; timer uses its reserved slot) to mirror the in-game layout.

        -- Helper: position a single preview frame into a slot
        local function PlaceInSlot(frame, slotName, index, count, iconW, iconH, slotSpacing, sxOff, syOff, kind)
            if DBVal("independentAuraPositions") and DBVal("auraPositionSchema") == 2 then
                ns.NPO_PlaceIndependentPreview(frame, health, DB(), kind, slotName, index, count, iconW, iconH, slotSpacing)
                return
            end
            sxOff = sxOff or 0
            syOff = syOff or 0
            -- Vertical center-to-center distance: cropped icons are shorter, so "up"-growth stacked slots pack tighter. slotSpacing is horizontal (gap+width); swap width for height here (equal when uncropped).
            local slotSpacingV = slotSpacing - iconW + iconH
            frame:ClearAllPoints()
            if slotName == "top" then
                -- Anchor auras to whichever FontString is in the top slot
                local anchor
                if ns.IsNameElement(slotTop) then
                    anchor = nameFS
                elseif slotTop == "healthNumber" then
                    anchor = hpNumber
                elseif slotTop == "level" then
                    anchor = lvlText
                elseif slotTop == "targetOfTarget" then
                    anchor = pf._totFS
                elseif slotTop == "custom" then
                    anchor = pf._customFS.textSlotTop
                elseif slotTop ~= "none" then
                    anchor = hpText
                else
                    anchor = health
                end
                -- Only add cpPush when anchoring to health bar (top slot is "none")
                local slotCpPush = (slotTop == "none") and cpPush or 0
                frame:SetPoint("BOTTOM", anchor, "TOP",
                    (index - (count + 1) / 2) * slotSpacing + sxOff, debuffY + slotCpPush + syOff)
            elseif slotName == "left" or slotName == "right" then
                -- Classic WoW UI: gap off the border art, as live does; the
                -- full-size spell icon pushes the row out where they meet (the
                -- row spans its Y offset up by one icon).
                local sideOff = (DBVal("sideAuraXOffset") or defaults.sideAuraXOffset) + ns.NP_ClassicSide(slotName)
                    + FullPush(slotName, syOff + iconH / 2 - barH / 2, iconH) + (index - 1) * slotSpacing
                if slotName == "left" then
                    frame:SetPoint("BOTTOMRIGHT", health, "BOTTOMLEFT", -sideOff + sxOff, syOff)
                else
                    frame:SetPoint("BOTTOMLEFT", health, "BOTTOMRIGHT", sideOff + sxOff, syOff)
                end
            elseif slotName == "topleft" then
                local growth = DBVal("topleftSlotGrowth") or defaults.topleftSlotGrowth
                local idx = index - 1  -- 0 for icon 1, never moves
                local baseX = sxOff
                -- Above the Top Left text while one shows, as live.
                local baseY = debuffY + cpPush + ns.NP_TopCornerLift("topleft", DB()) + syOff
                if growth == "up" then
                    frame:SetPoint("BOTTOMLEFT", health, "TOPLEFT", baseX, baseY + idx * slotSpacingV)
                elseif growth == "right" then
                    frame:SetPoint("BOTTOMLEFT", health, "TOPLEFT", baseX + idx * slotSpacing, baseY)
                else
                    frame:SetPoint("BOTTOMLEFT", health, "TOPLEFT", baseX - idx * slotSpacing, baseY)
                end
            elseif slotName == "topright" then
                local growth = DBVal("toprightSlotGrowth") or defaults.toprightSlotGrowth
                local idx = index - 1  -- 0 for icon 1, never moves
                local baseX = sxOff
                -- Above the Top Right text while one shows, as live.
                local baseY = debuffY + cpPush + ns.NP_TopCornerLift("topright", DB()) + syOff
                if growth == "up" then
                    frame:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", baseX, baseY + idx * slotSpacingV)
                elseif growth == "left" then
                    frame:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", baseX - idx * slotSpacing, baseY)
                else
                    frame:SetPoint("BOTTOMRIGHT", health, "TOPRIGHT", baseX + idx * slotSpacing, baseY)
                end
            elseif slotName == "bottom" then
                frame:SetPoint("TOP", cast, "BOTTOM",
                    (index - (count + 1) / 2) * slotSpacing + sxOff, -2 + syOff)
            end
        end

        local function AuraDurationVal(kind, suffix)
            local db = DB()
            local key = kind .. "DurationText" .. suffix
            local oldKey = "auraDurationText" .. suffix
            if db and db[key] ~= nil then return db[key] end
            if db and db[oldKey] ~= nil then return db[oldKey] end
            return defaults[oldKey]
        end
        local debuffDurSz = AuraDurationVal("debuff", "Size")
        local debuffDurX = AuraDurationVal("debuff", "X")
        local debuffDurY = AuraDurationVal("debuff", "Y")
        local debuffDurC = AuraDurationVal("debuff", "Color")
        local buffDurSz = AuraDurationVal("buff", "Size")
        local buffDurX = AuraDurationVal("buff", "X")
        local buffDurY = AuraDurationVal("buff", "Y")
        local buffDurC = AuraDurationVal("buff", "Color")
        local ccDurSz = AuraDurationVal("cc", "Size")
        local ccDurX = AuraDurationVal("cc", "X")
        local ccDurY = AuraDurationVal("cc", "Y")
        local ccDurC = AuraDurationVal("cc", "Color")
        local auraStackSz = DBVal("auraStackTextSize") or defaults.auraStackTextSize
        local auraStackC = (DB() and DB().auraStackTextColor) or defaults.auraStackTextColor
        local auraStackX = DBVal("auraStackTextX") or defaults.auraStackTextX
        local auraStackY = DBVal("auraStackTextY") or defaults.auraStackTextY
        local auraStackPos = DBVal("auraStackTextPosition") or defaults.auraStackTextPosition
        local atPos = DBVal("auraTextPosition") or defaults.auraTextPosition
        local debuffTPos = DBVal("debuffTimerPosition") or atPos
        local buffTPos   = DBVal("buffTimerPosition")   or atPos
        local ccTPos     = DBVal("ccTimerPosition")     or atPos

        -- Helper: apply timer position to a duration text fontstring
        local function ApplyTimerPos(durText, auraFrame, pos, size, x, y, color)
            if pos == "none" then
                durText:Hide()
                return
            end
            durText:Show()
            durText:SetFont(fontPath, size, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
            durText:SetTextColor(color.r, color.g, color.b, 1)
            durText:ClearAllPoints()
            if pos == "center" then
                durText:SetPoint("CENTER", auraFrame, "CENTER", x, y)
                durText:SetJustifyH("CENTER")
            elseif pos == "topright" then
                durText:SetPoint("TOPRIGHT", auraFrame, "TOPRIGHT", 3 + x, 4 + y)
                durText:SetJustifyH("RIGHT")
            elseif pos == "bottomleft" then
                durText:SetPoint("BOTTOMLEFT", auraFrame, "BOTTOMLEFT", -3 + x, -4 + y)
                durText:SetJustifyH("LEFT")
            elseif pos == "bottomright" then
                durText:SetPoint("BOTTOMRIGHT", auraFrame, "BOTTOMRIGHT", 3 + x, -4 + y)
                durText:SetJustifyH("RIGHT")
            else
                durText:SetPoint("TOPLEFT", auraFrame, "TOPLEFT", -3 + x, 4 + y)
                durText:SetJustifyH("LEFT")
            end
        end

        -- Helper: apply stack-count position to a stack text fontstring
        local function ApplyStackPos(countText, auraFrame)
            if auraStackPos == "none" then
                countText:Hide()
                return
            end
            countText:Show()
            countText:SetFont(fontPath, auraStackSz, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
            countText:SetTextColor(auraStackC.r, auraStackC.g, auraStackC.b, 1)
            countText:ClearAllPoints()
            if auraStackPos == "center" then
                countText:SetPoint("CENTER", auraFrame, "CENTER", auraStackX, auraStackY)
                countText:SetJustifyH("CENTER")
            elseif auraStackPos == "topright" then
                countText:SetPoint("TOPRIGHT", auraFrame, "TOPRIGHT", 3 + auraStackX, 4 + auraStackY)
                countText:SetJustifyH("RIGHT")
            elseif auraStackPos == "bottomleft" then
                countText:SetPoint("BOTTOMLEFT", auraFrame, "BOTTOMLEFT", -3 + auraStackX, -4 + auraStackY)
                countText:SetJustifyH("LEFT")
            elseif auraStackPos == "topleft" then
                countText:SetPoint("TOPLEFT", auraFrame, "TOPLEFT", -3 + auraStackX, 4 + auraStackY)
                countText:SetJustifyH("LEFT")
            else
                countText:SetPoint("BOTTOMRIGHT", auraFrame, "BOTTOMRIGHT", 3 + auraStackX, -4 + auraStackY)
                countText:SetJustifyH("RIGHT")
            end
        end

        -- Aura slot XY offsets (slot-based)
        local debuffXOff, debuffYOff = 0, 0
        if debuffSlotVal ~= "none" then
            debuffXOff = DBVal(debuffSlotVal .. "SlotXOffset") or 0
            debuffYOff = DBVal(debuffSlotVal .. "SlotYOffset") or 0
        end
        local buffXOff, buffYOff = 0, 0
        if buffSlotVal ~= "none" then
            buffXOff = DBVal(buffSlotVal .. "SlotXOffset") or 0
            buffYOff = DBVal(buffSlotVal .. "SlotYOffset") or 0
        end
        local ccXOff, ccYOff = 0, 0
        if ccSlotVal ~= "none" then
            ccXOff = DBVal(ccSlotVal .. "SlotXOffset") or 0
            ccYOff = DBVal(ccSlotVal .. "SlotYOffset") or 0
        end

        for i = 1, PV_CONST.DEBUFF_COUNT do
            if debuffSlotVal == "none" then
                debuffs[i]:Hide()
            else
                debuffs[i]:Show()
                debuffs[i]:SetSize(Snap(debuffSz), Snap(debuffH))
                ns.SetAuraIconCrop(debuffs[i].icon, debuffCrop, debuffSz, debuffH)
                debuffs[i].durationText:SetFont(fontPath, debuffDurSz, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
                debuffs[i].durationText:SetTextColor(debuffDurC.r, debuffDurC.g, debuffDurC.b, 1)
                ApplyTimerPos(debuffs[i].durationText, debuffs[i], debuffTPos, debuffDurSz, debuffDurX, debuffDurY, debuffDurC)
                ApplyStackPos(debuffs[i].stackText, debuffs[i])
                PlaceInSlot(debuffs[i], debuffSlotVal, i, PV_CONST.DEBUFF_COUNT, debuffSz, debuffH, debuffSpacing, debuffXOff, debuffYOff, "debuffs")
            end
        end

        -- Buff size + duration text styling + slot position
        for i = 1, PV_CONST.BUFF_COUNT do
            if buffSlotVal == "none" then
                buffs[i]:Hide()
                if buffs[i].dispelGlow and buffs[i].dispelGlow.active then
                    ns.StopDispelGlow(buffs[i])
                end
            else
                buffs[i]:Show()
                buffs[i]:SetSize(Snap(buffSz), Snap(buffH))
                ns.SetAuraIconCrop(buffs[i].icon, buffCrop, buffSz, buffH)
                buffs[i].durationText:SetFont(fontPath, buffDurSz, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
                buffs[i].durationText:SetTextColor(buffDurC.r, buffDurC.g, buffDurC.b, 1)
                ApplyTimerPos(buffs[i].durationText, buffs[i], buffTPos, buffDurSz, buffDurX, buffDurY, buffDurC)
                PlaceInSlot(buffs[i], buffSlotVal, i, PV_CONST.BUFF_COUNT, buffSz, buffH, buffSpacing, buffXOff, buffYOff, "buffs")
                -- Dispel glow preview: the live buff row's glow. StartSpecGlow
                -- restarts it only when the style or a setting changed.
                local previewType = PreviewDispelType()
                if DBVal("dispelGlow") == true and previewType then
                    ns.StartDispelGlow(buffs[i], buffSz, previewType, buffH)
                elseif buffs[i].dispelGlow and buffs[i].dispelGlow.active then
                    ns.StopDispelGlow(buffs[i])
                end
            end
        end

        -- CC size + duration text styling + slot position
        for i = 1, PV_CONST.CC_COUNT do
            if ccSlotVal == "none" then
                ccs[i]:Hide()
            else
                ccs[i]:Show()
                ccs[i]:SetSize(Snap(ccSz), Snap(ccH))
                ns.SetAuraIconCrop(ccs[i].icon, ccCrop, ccSz, ccH)
                ccs[i].durationText:SetFont(fontPath, ccDurSz, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
                ccs[i].durationText:SetTextColor(ccDurC.r, ccDurC.g, ccDurC.b, 1)
                ApplyTimerPos(ccs[i].durationText, ccs[i], ccTPos, ccDurSz, ccDurX, ccDurY, ccDurC)
                PlaceInSlot(ccs[i], ccSlotVal, i, PV_CONST.CC_COUNT, ccSz, ccH, ccSpacing, ccXOff, ccYOff, "cc")
            end
        end

        -- Core Positions chains: a slot holding two or more elements lays them out one
        -- after another (ChainPreview, mirroring the live chain); its inputs ride one
        -- kept table (this function is near Lua 5.1's 200-local cap).
        do
            local state = standalone and pf or optState
            local cx = state._pvChain
            if not cx then
                cx = { rows = { debuffs = {}, buffs = {}, ccs = {} },
                       icons = { raidmarker = {}, class = {}, quest = {}, qtext = {}, faction = {} }, sideEnd = {} }
                state._pvChain = cx
            end
            cx.DBVal, cx.defaults = DBVal, defaults
            cx.barH, cx.arrowH, cx.debuffY = barH, arrowH, debuffY
            local r = cx.rows.debuffs
            r.list, r.count, r.sz, r.h, r.gap, r.slot = debuffs, PV_CONST.DEBUFF_COUNT, debuffSz, debuffH, debuffGap, debuffSlotVal
            r = cx.rows.buffs
            r.list, r.count, r.sz, r.h, r.gap, r.slot = buffs, PV_CONST.BUFF_COUNT, buffSz, buffH, buffGap, buffSlotVal
            r = cx.rows.ccs
            r.list, r.count, r.sz, r.h, r.gap, r.slot = ccs, PV_CONST.CC_COUNT, ccSz, ccH, ccGap, ccSlotVal
            r = cx.icons.raidmarker
            r.frame, r.slot, r.sz = raidFrame, rmPos, rmSize
            -- The Elite/Rare member counts while its box is on or the badge rides it, the
            -- Quest Indicator while its box is (as live).
            r = cx.icons.class
            r.frame, r.sz = classIcon, reIconSz
            r.slot = (hideRare and not fcCombined) and "none" or clPos
            r = cx.icons.quest
            r.frame, r.sz = pf._qi.icon, pf._qi.sz
            r.slot = ns.NP_QuestIconOn(DB()) and clPos or "none"
            r = cx.icons.qtext
            r.frame, r.slot, r.sz = pf._qt.frame, pf._qt.pos, pf._qt.h
            r = cx.icons.faction
            r.frame, r.slot = factionIcon, fcCombined and "none" or fcPos
            r.sz = ns.NP_ElementSize("faction", DB())
            cx.classFaction, cx.factionFrame = fcCombined, factionIcon
            ChainPreview(cx)
        end

        -- Position target arrows OUTSIDE the side elements they meet (mirror live
        -- PositionArrowsOutsideAuras): they centre on the bar, arrowH tall, and an
        -- element its slot's Y offset moved above or below them is passed over.
        if showArrows then
            arrows.left:ClearAllPoints()
            arrows.right:ClearAllPoints()
            local sideOff = DBVal("sideAuraXOffset") or defaults.sideAuraXOffset
            -- The cast icon (and Classic WoW UI's border) on the arrows' own span.
            local leftExtent = castIconLeftPush + FullPush("left", 0, arrowH)
            local rightExtent = castIconRightPush + FullPush("right", 0, arrowH)
            -- One element on `side`, centred on the bar plus y, sz tall, reaching
            -- `reach` past the bar's edge.
            local function add(side, y, sz, reach)
                if math.abs(y) >= (sz + arrowH) / 2 then return end
                if side == "left" then leftExtent = math.max(leftExtent, reach)
                elseif side == "right" then rightExtent = math.max(rightExtent, reach) end
            end
            -- Aura slots (debuffs, buffs, ccs): a row spans its Y offset up by one
            -- icon, sits past Classic WoW UI's border art and steps out for the
            -- full-size spell icon where it meets it, as live.
            local function addAuraSide(slotVal, count, sz, h, sp, xOff, yOff)
                if slotVal ~= "left" and slotVal ~= "right" then return end
                local y = yOff + h / 2 - barH / 2
                -- Less the side aura gap the row starts at, as live.
                add(slotVal, y, h, ns.NP_ClassicSide(slotVal) + FullPush(slotVal, y, h)
                    + (count - 1) * sp + sz + ((slotVal == "left") and -xOff or xOff))
            end
            addAuraSide(debuffSlotVal, PV_CONST.DEBUFF_COUNT, debuffSz, debuffH, debuffSpacing, debuffXOff, debuffYOff)
            addAuraSide(buffSlotVal, PV_CONST.BUFF_COUNT, buffSz, buffH, buffSpacing, buffXOff, buffYOff)
            addAuraSide(ccSlotVal, PV_CONST.CC_COUNT, ccSz, ccH, ccSpacing, ccXOff, ccYOff)
            -- Side icons (raid marker, classification, Quest Objective Text,
            -- faction), each past its own cast icon push; w: the element's width
            -- (sz, its height, when nil).
            local function addIcon(side, y, sz, xOff, w)
                if side ~= "left" and side ~= "right" then return end
                add(side, y, sz, sideOff + ((side == "left") and castIconLeftPush or castIconRightPush)
                    + FullPush(side, y, sz) + (w or sz) + ((side == "left") and -xOff or xOff))
            end
            if raidFrame:IsShown() then addIcon(rmPos, rmYOff, rmSize, rmXOff) end
            if classIcon:IsShown() then addIcon(clPos, clYOff, reIconSz, clXOff) end
            if pf._qi.shown then addIcon(clPos, clYOff, pf._qi.sz, clXOff) end
            if pf._qt.shown then
                local qt = pf._qt
                addIcon(qt.pos, qt.y, qt.h, qt.x, qt.w)
            end
            if factionIcon:IsShown() and (fcPos == "left" or fcPos == "right") then
                -- Stacked behind a showing indicator it sits higher.
                local fy = (DBVal(fcPos .. "SlotYOffset") or 0)
                    + ((fcCombined and pf._qi.ext > 0)
                        and math.floor((classIcon:IsShown() and reIconSz or pf._qi.sz) * 0.6 + 0.5) or 0)
                addIcon(fcPos, fy, ns.NP_ElementSize("faction", DB()),
                    DBVal(fcPos .. "SlotXOffset") or 0)
            end
            -- A side chain's outermost element is hugged at its outer bottom corner,
            -- the arrow centred on the bar, as live.
            local chainEnd = (standalone and pf or optState)._pvChain.sideEnd
            if chainEnd.left then
                arrows.left:SetPoint("RIGHT", chainEnd.left.frame, "BOTTOMLEFT", sideOff - 8, barH / 2 - chainEnd.left.y)
            else
                arrows.left:SetPoint("RIGHT", health, "LEFT", -(leftExtent + 8), 0)
            end
            if chainEnd.right then
                arrows.right:SetPoint("LEFT", chainEnd.right.frame, "BOTTOMRIGHT", 8 - sideOff, barH / 2 - chainEnd.right.y)
            else
                arrows.right:SetPoint("LEFT", health, "RIGHT", rightExtent + 8, 0)
            end
            arrows.left:Show(); arrows.right:Show()
        else
            arrows.left:Hide(); arrows.right:Hide()
        end

        -- Height calculation: "top" slot auras stack above the top text; corner items (and a "top" raid marker or classification icon) anchor to the health bar beside it, so the two count as max, not sum.
        -- Its working locals live in a block: this function is near Lua 5.1's 200-local cap.
        local healthFromTop
        do
            local stackExtent, cornerExtent = 0, 0
            local function isCorner(s) return s == "topleft" or s == "topright" end
            -- Extents use iconH: a cropped icon is shorter than its size (width).
            local function addAura(slotVal, count, sz, iconH, spacing, yOff)
                if slotVal == "top" then
                    stackExtent = math.max(stackExtent, iconH + yOff)
                elseif isCorner(slotVal) then
                    -- "up" growth stacks the icons, as PlaceInSlot does
                    local stackH = 0
                    if (DBVal(slotVal .. "SlotGrowth") or defaults[slotVal .. "SlotGrowth"]) == "up" then
                        stackH = (count - 1) * (spacing - sz + iconH)
                    end
                    cornerExtent = math.max(cornerExtent,
                        debuffY + ns.NP_TopCornerLift(slotVal, DB()) + iconH + stackH + yOff)
                end
            end
            addAura(debuffSlotVal, PV_CONST.DEBUFF_COUNT, debuffSz, debuffH, debuffSpacing, debuffYOff)
            addAura(buffSlotVal, PV_CONST.BUFF_COUNT, buffSz, buffH, buffSpacing, buffYOff)
            addAura(ccSlotVal, PV_CONST.CC_COUNT, ccSz, ccH, ccSpacing, ccYOff)
            if showRM then
                if rmPos == "top" then cornerExtent = math.max(cornerExtent, debuffY + rmSize + rmYOff)
                elseif isCorner(rmPos) then
                    cornerExtent = math.max(cornerExtent, ns.NP_TopCornerLift(rmPos, DB()) + rmSize + rmYOff)
                end
            end
            if pf._qi.ext > 0 then
                if clPos == "top" then cornerExtent = math.max(cornerExtent, debuffY + pf._qi.ext + clYOff)
                elseif isCorner(clPos) then
                    cornerExtent = math.max(cornerExtent, 2 + ns.NP_TopCornerLift(clPos, DB()) + pf._qi.ext + clYOff)
                end
            end
            -- The Quest Objective Text, placed like the Rare/Quest icon.
            local qt = pf._qt
            if qt.shown then
                if qt.pos == "top" then cornerExtent = math.max(cornerExtent, debuffY + qt.h + qt.y)
                elseif isCorner(qt.pos) then
                    cornerExtent = math.max(cornerExtent, 2 + ns.NP_TopCornerLift(qt.pos, DB()) + qt.h + qt.y)
                end
            end
            cornerExtent = math.max(cornerExtent, factionTopExtent)
            -- The Top Left / Top Right texts themselves (their top over the bar).
            cornerExtent = math.max(cornerExtent, ns.NP_TopCornerLift("topleft", DB()),
                ns.NP_TopCornerLift("topright", DB()))
            -- Only include name text height when something is actually in the top slot
            local topTextH = (slotTop ~= "none") and (topFontSz + 4 + nameYOff + topYOff) or 0
            -- Only add debuffY gap when an aura occupies the center "top" position or the top text slot is used
            local hasTopAura = (debuffSlotVal == "top") or (buffSlotVal == "top") or (ccSlotVal == "top")
            local effectiveDebuffY = (hasTopAura or slotTop ~= "none") and debuffY or 0
            local topStackH = topTextH + effectiveDebuffY + stackExtent
            -- 15 matches the bottom margin below the cast bar in totalH
            healthFromTop = Snap(15 + math.max(topStackH, cornerExtent) + math.max(0, cpPush))
        end
        health:ClearAllPoints()
        health:SetSize(barW, barH)

        -- Size the plain-Frame wrapper to match the health bar exactly; the image border lives on this wrapper (not the StatusBar).
        healthWrapper:ClearAllPoints()
        healthWrapper:SetSize(barW, barH)

        local pfW = localParentW
        local dragging = IsDragging()
        local xOff
        if dragging and _cachedRawBarW then
            local delta = (rawBarW - _cachedRawBarW) / 2
            xOff = _cachedXOff - delta
            health:SetPoint("TOPLEFT", pf, "TOPLEFT", xOff, -healthFromTop)
            healthWrapper:SetPoint("TOPLEFT", pf, "TOPLEFT", xOff, -healthFromTop)
        else
            -- The state plate under the WoW Forever style: the level box right of
            -- the bar is centred with it (the bar and the box as one body). The
            -- Display page's plate keeps its bar on the middle.
            xOff = Snap((pfW - barW - ((self._mode and previewGlow.forever) and ns.NP_ForeverSide() or 0)) / 2)
            _cachedRawBarW = rawBarW
            _cachedXOff    = xOff
            health:SetPoint("TOPLEFT", pf, "TOPLEFT", xOff, -healthFromTop)
            healthWrapper:SetPoint("TOPLEFT", pf, "TOPLEFT", xOff, -healthFromTop)
        end

        -- Preview hash line: on the target's plate only, as live
        local hlEnabled = self._mode == "target" and DBVal("hashLineEnabled")
        local hlPct = DBVal("hashLinePercent") or defaults.hashLinePercent
        if hlEnabled and hlPct and hlPct > 0 then
            local hlX = barW * (hlPct / 100)
            previewHashLine:ClearAllPoints()
            previewHashLine:SetPoint("TOP", health, "TOPLEFT", hlX, 0)
            previewHashLine:SetPoint("BOTTOM", health, "BOTTOMLEFT", hlX, 0)
            local hlc = (DB() and DB().hashLineColor) or defaults.hashLineColor
            previewHashLine:SetColorTexture(hlc.r, hlc.g, hlc.b, 0.8)
            previewHashLine:Show()
        else
            previewHashLine:Hide()
        end

        -- Preview bar texture: apply via SetStatusBarTexture
        do
            local texKey = DBVal("healthBarTexture") or "none"
            local texPath = EllesmereUI.ResolveTexturePath(ns.healthBarTextures, texKey, "Interface\\Buttons\\WHITE8x8")
            health:SetStatusBarTexture(texPath)
            UnsnapTex(health:GetStatusBarTexture())
        end

        -- Class power pips (preview): the renderer is a nested function, defined and called once right here so its ~38 locals live in their own scope -- pf.Update was over Lua 5.1's 200-local-per-function cap.
        pf.UpdateCP = function()
        local showCP = previewGlow.cpOn
        local cpExtraH = 0
        local cpIsBarType = false
        local cpResourceName = nil
        -- Hide the clamp badge/arrow by default; the render branches below re-show
        -- them only when the offset is actually clamped to the plate.
        CP.offBadge:Hide(); CP.offArrow:Hide()
        if showCP then
            -- The pips are clamped to the plate (CP.Clamp) and the real offset is
            -- badged when clamped, so the preview frame size never changes with
            -- the offset.
            local cpCenterX = xOff + barW / 2   -- health-bar center (barW is shadowed in branches)
            local castIndepDy = 0
            if DBVal("independentAuraPositions") == true and DBVal("auraPositionSchema") == 2
                and ns.NP_ElementPositions and ns.NP_ElementPositions.Offset then
                local _, dy = ns.NP_ElementPositions.Offset(DB(), "castBar")
                castIndepDy = dy or 0
            end
            local castBotY  = -healthFromTop - barH + pCastY + castIndepDy - castH
            -- Bottom pips sit under the cast bar only when it hangs below the
            -- health bar, as live; a raised cast bar leaves them on the health bar.
            local cpBotFrame, cpBotY = cast, castBotY
            if castBotY >= -healthFromTop - barH then cpBotFrame, cpBotY = health, -healthFromTop - barH end
            -- Determine pip count from player's class, using live UnitPowerMax when available
            local _, playerClass = UnitClass("player")
            local cpInfo = CP.CLASS_MAP[playerClass]
            -- Match the module: vanilla content has only these two resources,
            -- so previewing the rest would promise pips that never appear.
            if EllesmereUI.IS_FOREVER then
                cpInfo = (playerClass == "ROGUE" or playerClass == "DRUID")
                    and CP.CLASS_MAP.ROGUE or nil
            end
            local cpMax = 0
            if cpInfo then
                -- Resolve spec-specific entries (numeric specID keys)
                if cpInfo[1] == nil then
                    local spec = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
                    local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
                    cpInfo = specID and cpInfo[specID]
                end
                if cpInfo then
                    cpResourceName = type(cpInfo[1]) == "string" and cpInfo[1] or nil
                    if type(cpInfo[1]) == "string" then
                        if cpInfo[1] == "BREWMASTER_STAGGER" or cpInfo[1] == "INSANITY_BAR"
                            or cpInfo[1] == "SOUL_FRAGMENTS_DEVOURER" then
                            cpIsBarType = true
                            cpMax = 1
                        elseif cpInfo[1] == "SOUL_FRAGMENTS_VENGEANCE" then
                            cpMax = 6
                        elseif cpInfo[1] == "MAELSTROM_WEAPON" and EllesmereUI and EllesmereUI.GetMaelstromWeapon then
                            local _, mMax = EllesmereUI.GetMaelstromWeapon()
                            cpMax = (mMax and mMax > 0) and mMax or cpInfo[2]
                        elseif cpInfo[1] == "TIP_OF_THE_SPEAR" then
                            cpMax = cpInfo[2]
                        elseif cpInfo[1] == "WHIRLWIND_STACKS" then
                            cpMax = cpInfo[2]
                        else
                            cpMax = cpInfo[2]
                        end
                    else
                        local liveMax = UnitPowerMax("player", cpInfo[1])
                        cpMax = (liveMax and liveMax > 0) and liveMax or cpInfo[2]
                    end
                end
            end
            local cpCur = math.floor(cpMax * CP.FILL_FRAC + 0.5)
            local useClassColors = DBVal("classPowerClassColors")
            if useClassColors == nil then useClassColors = defaults.classPowerClassColors end
            local cpColor = CP.DEFAULT_COLOR
            if useClassColors then
                cpColor = { ns.NP_ClassPipColor() }
            else
                local cc = (DB() and DB().classPowerCustomColor) or defaults.classPowerCustomColor
                cpColor = { cc.r, cc.g, cc.b }
            end

            local cpBgCol = (DB() and DB().classPowerBgColor) or defaults.classPowerBgColor

            if cpIsBarType then
                -- Bar-type preview (stagger, insanity, a Devourer's fragments): single StatusBar
                for i = 1, CP.MAX_POSSIBLE do
                    CP.pips[i]:Hide()
                    if CP.pips[i]._bg then CP.pips[i]._bg:Hide() end
                    ns.HidePipDecor(CP.pips[i])
                end
                local cpScale = DBVal("classPowerScale") or defaults.classPowerScale
                local cpYOff  = DBVal("classPowerYOffset") or defaults.classPowerYOffset
                local cpXOff  = DBVal("classPowerXOffset") or defaults.classPowerXOffset
                local cpPos   = DBVal("classPowerPos") or defaults.classPowerPos
                local scaledH = Snap(CP.PIP_H * cpScale)
                local barW    = Snap(CP.PIP_W * cpScale * 6)

                local anchorPoint, anchorRelPoint, anchorFrame, yDir
                if cpPos == "top" then
                    anchorPoint    = "BOTTOM"
                    anchorRelPoint = "TOP"
                    anchorFrame    = health
                    yDir = 1
                else
                    anchorPoint    = "TOP"
                    anchorRelPoint = "BOTTOM"
                    anchorFrame    = cpBotFrame
                    yDir = -1
                end
                local cpYShown, cpYReal, cpEdgeIn, cpDirIn = CP.Clamp(cpPos == "top", yDir, cpYOff, scaledH, -healthFromTop, cpBotY)

                CP.HideEnergy()
                local bar = CP.bar
                bar:ClearAllPoints()
                bar:SetSize(barW, scaledH)
                bar:SetPoint(anchorPoint, anchorFrame, anchorRelPoint,
                    Snap(cpXOff), Snap(yDir * cpYShown))
                bar:SetMinMaxValues(0, 100)
                bar:SetValue(45)  -- preview at 45% (moderate stagger)
                if cpResourceName == "BREWMASTER_STAGGER" then
                    bar:SetStatusBarColor(1.0, 0.85, 0.2, 1)  -- yellow for preview
                else
                    bar:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)
                end
                bar._bg:SetColorTexture(cpBgCol.r, cpBgCol.g, cpBgCol.b, cpBgCol.a)
                bar:Show()

                if cpPos ~= "top" then
                    cpExtraH = scaledH
                end
                if cpYReal then CP.ShowBadge(cpEdgeIn, cpDirIn, cpCenterX + cpXOff, cpYReal) end
            elseif cpMax <= 0 then
                for i = 1, CP.MAX_POSSIBLE do
                    CP.pips[i]:Hide()
                    if CP.pips[i]._bg then CP.pips[i]._bg:Hide() end
                    ns.HidePipDecor(CP.pips[i])
                end
                CP.bar:Hide()
                CP.HideEnergy()
            else
                CP.bar:Hide()
                local cpScale = DBVal("classPowerScale") or defaults.classPowerScale
                local cpYOff  = DBVal("classPowerYOffset") or defaults.classPowerYOffset
                local cpXOff  = DBVal("classPowerXOffset") or defaults.classPowerXOffset
                local cpPos   = DBVal("classPowerPos") or defaults.classPowerPos
                local cpGap   = DBVal("classPowerGap") or defaults.classPowerGap
                local cpShape     = DBVal("classPowerShape") or defaults.classPowerShape
                if cpResourceName == "SOUL_FRAGMENTS_VENGEANCE" then cpShape = "rectangle" end  -- as live
                local cpBorderOn  = DBVal("classPowerBorder") == true
                local cpBorderCol = (DB() and DB().classPowerBorderColor) or defaults.classPowerBorderColor
                -- Thickness in screen pixels, as on the real plates (Snap rounds to UI units).
                local cpES        = pf:GetEffectiveScale()
                local cpBorderPx  = cpBorderOn and ((DBVal("classPowerBorderSize") or defaults.classPowerBorderSize) * ((cpES and cpES > 0) and (EllesmereUI.PP.perfect / cpES) or 1)) or 0
                local cpIconKind  = ns.GetPipIconKind(cpShape)
                local cpSquare    = CP.SQUARE_SHAPE[cpShape] or (cpIconKind ~= nil)
                local scaledW   = Snap(CP.PIP_W * cpScale)
                local scaledH   = cpSquare and scaledW or Snap(CP.PIP_H * cpScale)
                local scaledGap = Snap(cpGap * cpScale)
                local totalPipW = cpMax * scaledW + (cpMax - 1) * scaledGap
                -- Energy bar: "inner" sits against the health bar and pushes the pips outward.
                local eOn    = CP.EnergyOn()
                local eH     = eOn and Snap(DBVal("classPowerEnergyHeight") or defaults.classPowerEnergyHeight) or 0
                local eGap   = eOn and math.max(scaledGap, 1) or 0
                local eInner = eOn and (DBVal("classPowerEnergyAnchor") or defaults.classPowerEnergyAnchor) == "inner"

                -- Determine anchor frame and direction
                local anchorPoint, anchorRelPoint, anchorFrame, yDir
                if cpPos == "top" then
                    anchorPoint    = "BOTTOM"
                    anchorRelPoint = "TOP"
                    anchorFrame    = health
                    yDir = 1
                else
                    -- Bottom: below the cast bar, or the health bar when it is raised
                    anchorPoint    = "TOP"
                    anchorRelPoint = "BOTTOM"
                    anchorFrame    = cpBotFrame
                    yDir = -1
                end
                local cpYShown, cpYReal, cpEdgeIn, cpDirIn = CP.Clamp(cpPos == "top", yDir, cpYOff, scaledH + eH + eGap, -healthFromTop, cpBotY)
                local pipY = Snap(yDir * (cpYShown + (eInner and (eH + eGap) or 0)))

                local cpEmptyCol = (DB() and DB().classPowerEmptyColor) or defaults.classPowerEmptyColor

                -- Pre-compute each pip's left-edge X in group-local coords; anchor via BOTTOMLEFT/TOPLEFT to avoid half-pixel center offsets.
                local pipPositions = {}
                for i = 1, cpMax do
                    pipPositions[i] = Snap((i - 1) * (scaledW + scaledGap))
                end
                local groupW = pipPositions[cpMax] + scaledW
                local halfGroup = Snap(groupW / 2)

                local leftAnchor = (anchorPoint == "BOTTOM") and "BOTTOMLEFT" or "TOPLEFT"

                for i = 1, CP.MAX_POSSIBLE do
                    local pip = CP.pips[i]
                    if i <= cpMax then
                        pip:ClearAllPoints()
                        pip:SetSize(scaledW, scaledH)
                        local pipLeftX = Snap(pipPositions[i] - halfGroup + cpXOff)
                        pip:SetPoint(leftAnchor, anchorFrame, anchorRelPoint,
                            pipLeftX, pipY)

                        -- Background behind each pip
                        local bg = pip._bg
                        if bg then
                            bg:ClearAllPoints()
                            bg:SetAllPoints(pip)
                            bg:SetTexture(CP.WHITE)
                            bg:SetTexCoord(0, 1, 0, 1)
                            bg:SetDesaturated(false)
                            bg:SetVertexColor(cpBgCol.r, cpBgCol.g, cpBgCol.b, cpBgCol.a)
                            bg:Show()
                        end

                        ns.ApplyPipShape(pf, pip, cpShape, cpBorderOn, cpBorderCol, cpBorderPx)

                        if cpIconKind == "holypower" then
                            local n = (i - 1) % 5 + 1
                            local flip = (n == 5)
                            local idx = flip and 4 or n
                            if bg then
                                bg:SetAtlas("nameplates-holypower" .. idx .. "-off")
                                bg:SetDesaturated(true)
                                if flip then bg:SetTexCoord(1, 0, 0, 1) end
                                bg:SetVertexColor(1, 1, 1, cpBgCol.a)
                                bg:Show()
                            end
                            if i <= cpCur then
                                pip:SetAtlas("nameplates-holypower" .. idx .. "-on")
                                if flip then pip:SetTexCoord(1, 0, 0, 1) end
                                pip:SetVertexColor(1, 1, 1, 1)
                                UnsnapTex(pip)
                                pip:Show()
                            else
                                pip:Hide()
                            end
                        elseif cpIconKind then
                            pip:SetAtlas(ns.GetPipIconAtlas(cpIconKind, i <= cpCur, i))
                            if (i > cpCur) and ns.CP_ICON_DIM_EMPTY[cpIconKind] then
                                pip:SetVertexColor(0.35, 0.35, 0.35, 1)
                            else
                                pip:SetVertexColor(1, 1, 1, 1)
                            end
                            UnsnapTex(pip)
                            pip:Show()
                        else
                            pip:SetTexture(CP.WHITE)
                            pip:SetTexCoord(0, 1, 0, 1)
                            if i <= cpCur then
                                pip:SetVertexColor(cpColor[1], cpColor[2], cpColor[3], 1)
                            else
                                pip:SetVertexColor(cpEmptyCol.r, cpEmptyCol.g, cpEmptyCol.b, cpEmptyCol.a)
                            end
                            UnsnapTex(pip)
                            pip:Show()
                        end
                    else
                        pip:Hide()
                        if pip._bg then pip._bg:Hide() end
                        ns.HidePipDecor(pip)
                    end
                end
                if eOn then
                    local e = CP.energy
                    local eW = Snap(groupW * (DBVal("classPowerEnergyWidth") or defaults.classPowerEnergyWidth))
                    local eEdge = eInner and cpYShown or (cpYShown + scaledH + eGap)
                    e:ClearAllPoints()
                    e:SetSize(eW, eH)
                    e:SetPoint(leftAnchor, anchorFrame, anchorRelPoint,
                        Snap(cpXOff - eW / 2 + (DBVal("classPowerEnergyXOffset") or defaults.classPowerEnergyXOffset)),
                        Snap(yDir * eEdge + (DBVal("classPowerEnergyYOffset") or defaults.classPowerEnergyYOffset)))
                    e:SetMinMaxValues(0, 100)
                    e:SetValue(65)
                    e:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)
                    e._bg:SetColorTexture(cpBgCol.r, cpBgCol.g, cpBgCol.b, cpBgCol.a)
                    e:Show()
                else
                    CP.HideEnergy()
                end
                -- Base reservation only -- the offset never grows the frame (pips
                -- are clamped to the plate by CP.Clamp instead).
                if cpPos ~= "top" then
                    cpExtraH = scaledH + eH + eGap
                end
                if cpYReal then CP.ShowBadge(cpEdgeIn, cpDirIn, cpCenterX + cpXOff, cpYReal) end
            end
        else
            for i = 1, CP.MAX_POSSIBLE do
                CP.pips[i]:Hide()
                if CP.pips[i]._bg then CP.pips[i]._bg:Hide() end
                ns.HidePipDecor(CP.pips[i])
            end
            CP.bar:Hide()
            CP.HideEnergy()
        end
        return cpExtraH
        end
        local cpExtraH = pf.UpdateCP()

        local totalH = Snap(healthFromTop + barH + (self._mode and 0 or castH) + cpExtraH + 15)
        -- Add extra height for auras in the "bottom" slot (below cast bar)
        local bottomExtent = 0
        local function isBottomSlot(s) return s == "bottom" end
        if isBottomSlot(debuffSlotVal) then bottomExtent = math.max(bottomExtent, debuffH + 2 - debuffYOff) end
        if isBottomSlot(buffSlotVal) then bottomExtent = math.max(bottomExtent, buffH + 2 - buffYOff) end
        if isBottomSlot(ccSlotVal) then bottomExtent = math.max(bottomExtent, ccH + 2 - ccYOff) end
        if isBottomSlot(rmPos) and showRM then bottomExtent = math.max(bottomExtent, rmSize + 2 - rmYOff) end
        if isBottomSlot(clPos) and pf._qi.ext > 0 then bottomExtent = math.max(bottomExtent, pf._qi.ext + 2 - clYOff) end
        if pf._qt.shown and isBottomSlot(pf._qt.pos) then
            bottomExtent = math.max(bottomExtent, pf._qt.h + 2 - pf._qt.y)
        end
        -- The Bottom Left / Bottom Right texts hang there too.
        bottomExtent = math.max(bottomExtent, previewGlow.botTextH or 0)
        totalH = totalH + bottomExtent
        self:SetSize(localParentW, totalH)

        -- The target, focus or hover state over the plate (the glow, texture, highlight,
        -- Focus Letter and Distance to Target Text); the Display page's plate has none.
        if self._mode then previewGlow.state(self._mode, fontPath, npOutline) end

        -- Stock styles: the stock look over everything laid out above.
        if previewGlow.classic then
            -- Classic WoW UI: the vanilla borders round both bars (the
            -- border block hid the EUI edges); the cast icon shows its
            -- whole art in the cast border's plate and the harmful aura
            -- mocks wear the stock dispel-type border like the live
            -- cells. No ring, overlay or mask.
            previewGlow.applyClassic(barH, castH)
            if ns.NP_ApplyClassicIconArt then
                for i = 1, PV_CONST.DEBUFF_COUNT do ns.NP_ApplyClassicIconArt(debuffs[i]) end
                for i = 1, PV_CONST.CC_COUNT do ns.NP_ApplyClassicIconArt(ccs[i]) end
            end
        elseif EllesmereUI.BlizzStyle.Get("nameplates") then
            previewGlow.applyBlizz()
            -- Aura mocks: the stock rounded mask and ring, as the live cells
            -- (sized above, so the ring geometry reads the frames).
            if ns.NP_ApplyBlizzIconArt then
                for i = 1, PV_CONST.DEBUFF_COUNT do ns.NP_ApplyBlizzIconArt(debuffs[i], debuffs[i].icon) end
                for i = 1, PV_CONST.BUFF_COUNT do ns.NP_ApplyBlizzIconArt(buffs[i], buffs[i].icon) end
                for i = 1, PV_CONST.CC_COUNT do ns.NP_ApplyBlizzIconArt(ccs[i], ccs[i].icon) end
            end
        end

        -- Absorb preview: update and toggle
        ToggleAbsorbPreview()

        if standalone then
            local kdb = _G._EMT_AceDB
            local kcfg = kdb and kdb.profile and kdb.profile.kickTracker
            local kOn = kcfg and kcfg.enabled == true and kcfg.showPlates ~= false
            if kOn then
                if not pf._kickFrame then
                    local kf = CreateFrame("Frame", nil, pf)
                    kf:SetFrameLevel(health:GetFrameLevel() + 5)
                    kf._icons = {}
                    for ki = 1, 2 do
                        local ic = kf:CreateTexture(nil, "ARTWORK")
                        ic:SetTexture("Interface\\Icons\\Ability_Kick")
                        ic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                        kf._icons[ki] = ic
                    end
                    pf._kickFrame = kf
                end
                local kf = pf._kickFrame
                local kSz = PP.Scale(math.floor(math.max(16, math.min(48, tonumber(kcfg.size) or 28)) + 0.5))
                local kGap = PP.Scale(2)
                local kSide = kcfg.anchor
                local kx = PP.Scale(tonumber(kcfg.offsetX) or -4)
                local ky = PP.Scale(tonumber(kcfg.offsetY) or 0)
                local independent = DBVal("independentAuraPositions") and DBVal("auraPositionSchema") == 2
                if independent and ns.NP_AuraPosition then
                    local dx, dy = ns.NP_AuraPosition(DB(), "kick")
                    kx, ky = kx + dx, ky + dy
                end
                local first, second = kf._icons[1], kf._icons[2]
                kf:SetSize(kSz * 2 + kGap, kSz)
                first:ClearAllPoints()
                first:SetSize(kSz, kSz)
                second:ClearAllPoints()
                second:SetSize(kSz, kSz)
                kf:ClearAllPoints()
                if kSide == "RIGHT" or kSide == "TOP" or kSide == "BOTTOM" then
                    first:SetPoint("LEFT", kf, "LEFT")
                    second:SetPoint("LEFT", first, "RIGHT", kGap, 0)
                    if kSide == "RIGHT" then
                        kf:SetPoint("LEFT", health, "RIGHT", kx, ky)
                    elseif kSide == "TOP" then
                        kf:SetPoint("BOTTOMLEFT", health, "TOP", kx - kSz / 2, ky)
                    else
                        kf:SetPoint("TOPLEFT", independent and health or cast, "BOTTOM", kx - kSz / 2, ky)
                    end
                else
                    first:SetPoint("RIGHT", kf, "RIGHT")
                    second:SetPoint("RIGHT", first, "LEFT", -kGap, 0)
                    kf:SetPoint("RIGHT", health, "LEFT", kx, ky)
                end
                -- The side the arrows read (NPO_IndependentPreviewArrows, below: after the sample is placed).
                kf._side = kSide
                kf:Show()
            elseif pf._kickFrame then
                pf._kickFrame:Hide()
            end
        end

        if DBVal("independentAuraPositions") and DBVal("auraPositionSchema") == 2 then
            ns.NPO_IndependentPreviewArrows(health, arrows, arrowW, arrowH,
                ns.NP_ClassicSide and ns.NP_ClassicSide("left") or 0,
                ns.NP_ClassicSide and ns.NP_ClassicSide("right") or 0, DB(), self)
        elseif DBVal("independentAuraPositions") then
            ns.NPO_OffsetPreviewAuras(self, DB(), raidFrame, classIcon, pf._qi.icon,
                pf._qt.frame, factionIcon, arrows.left, arrows.right)
        end

        if ns.NP_ElementPositions then ns.NP_ElementPositions.Preview(self, DB()) end

        -- Standalone previews render the same plate without owning an options header.
        if not standalone and self:IsVisible() then
            -- Independent positions move elements after totalH came from the slot
            -- layout: the plate grows to its lowest shown element, with the same
            -- 15 px pad under it, so the header keeps it in view.
            local depth = ns.NP_ElementPositions and ns.NP_ElementPositions.PreviewDepth(self, DB())
            if depth and depth + 15 > totalH then
                totalH = Snap(depth + 15)
                self:SetSize(localParentW, totalH)
            end
            local base = totalH * previewScale + (pf._headerExtra or 0)
            local hintH = ns._NPO_OptEnv.Nav.HintH(self._mode and ns._NPO_OptEnv.PAGE_TFH or ns._NPO_OptEnv.PAGE_DISPLAY, base)
            EllesmereUI:UpdateContentHeaderHeight(base + hintH)
            if not self._mode and ns.NPO_RefreshOpenAuraEditor then ns.NPO_RefreshOpenAuraEditor() end
        end

        -- Refresh text overlay sizes (font/text may have changed)
        if pf._textOverlays then
            for _, ov in ipairs(pf._textOverlays) do
                if ov._syncFS then ov:SetShown(ov._syncFS:IsShown()) end
                if ov._resizeToText then ov._resizeToText() end
            end
        end
        -- The Target, Focus & Hover page's click overlays follow the state and what shows.
        if self._navSync then self._navSync() end
    end

    -- Expose preview elements for click-navigation hit overlays
    pf._nameFS       = nameFS
    pf._hpText       = hpText
    pf._hpNumber     = hpNumber
    pf._lvlText      = lvlText
    pf._debuffs      = debuffs
    pf._buffs        = buffs
    pf._ccs          = ccs
    pf._cast         = cast
    pf._castIconFrame = castParts.iconFrame
    pf._castNameFS   = castParts.nameFS
    pf._castTargetFS = castParts.targetFS
    pf._castTimerFS  = castParts.timerFS
    pf._raidFrame    = raidFrame
    pf._classIcon    = classIcon
    pf._questIcon    = pf._qi.icon
    pf._factionIcon  = factionIcon
    pf._questTextFrame = pf._qt.frame
    pf._health       = health
    pf._healthWrapper = healthWrapper
    pf._cpPips       = CP.pips
    pf._cpBar        = CP.bar
    pf._cpEnergy     = CP.energy
    pf._cpMax        = CP.MAX_POSSIBLE
    -- The parts of a state the Target, Focus & Hover page's click overlays sit on
    if mode then
        pf._hashLine    = previewHashLine
        pf._wash        = previewGlow.highlight
        pf._texture     = previewGlow.ovFill
        pf._glowFrame   = previewGlow.frame
        pf._focusLetter = previewGlow.focusLetter
        pf._rangeText   = previewGlow.rangeText
        -- Whether the state's effect draws at the bar's edge: its glow, or its Border
        -- Size / Border Color on the plate's own border (a stock style draws its own).
        pf._fxEdge = function()
            if previewGlow.frame:IsShown() then return true end
            if not previewGlow.borderOn or EllesmereUI.BlizzStyle.Get("nameplates") then
                return false
            end
            local sz, col = previewGlow.fxBorder(pf._mode)
            return sz ~= nil or col ~= nil
        end
    end

    -- A preview drawn from a profile of its own (the Nameplate Element Editor's draft):
    -- the runtime helpers its Update calls (Show Level Box, slot colors, sizes) read
    -- that profile too, not the saved one.
    if profileSource then
        local update = pf.Update
        pf.Update = function(self)
            return ns.NP_WithProfile(DB(), update, self)
        end
    end

    -- Each page's header keeps its own preview: the one on screen is the one repainted.
    pf._mode = mode
    if not standalone then optState[mode and "tfhPreview" or "activePreview"] = pf end
    pf:Update()
    return pf:GetHeight() * previewScale, pf
end

-- Used by EUI_Nameplates_Options.lua
ns.NPO_BuildNameplatePreview = BuildNameplatePreview

-- The content header of the Target, Focus & Hover page: the same preview drawn as the
-- target, the focus or the hovered plate, and under it the picker of that state.
-- The pick is the session's (optState.tfhMode, Target until one is made) and repaints
-- the preview at once. Under the picker, the click hint (env.Nav).
function ns.NPO_BuildTFHHeader(headerParent, headerW)
    local env = ns._NPO_OptEnv
    local optState = env.optState
    -- Header px: above the preview, between it and the picker, the picker's own
    -- height (a dropdown control's) and under the picker.
    local TOP_PAD, PICK_GAP, PICK_H, BOTTOM_PAD = 5, 2, 30, 18
    local EXTRA = TOP_PAD + PICK_GAP + PICK_H + BOTTOM_PAD
    local previewH = BuildNameplatePreview(headerParent, headerW, optState.tfhMode or "target")
    local pf = optState.tfhPreview
    -- The pads are in the header's units; a later scale change keeps the top one.
    -- The preview adds the rest to its own height when it sizes the header.
    pf._topPad, pf._headerExtra = TOP_PAD, EXTRA
    pf:SetPoint("TOP", headerParent, "TOP", 0, -TOP_PAD / pf:GetScale())
    -- Over the plate and the page's click overlays (health + 15 to + 22, with their borders).
    local dd = EllesmereUI.BuildDropdownControl(headerParent, 170, pf:GetFrameLevel() + 40,
        { target = "Target", focus = "Focus", hover = "Hover" }, { "target", "focus", "hover" },
        function() return pf._mode end,
        function(v)
            optState.tfhMode = v
            pf._mode = v
            pf:Update()
        end)
    -- Centred under the preview, whose bottom it follows as the plate's height
    -- changes with the state and the settings.
    dd:SetPoint("TOP", pf, "BOTTOM", 0, -PICK_GAP)
    -- The hint at the Display page preview's scale, whatever Scale Target Nameplate
    -- does to the plate.
    local hintHost = CreateFrame("Frame", nil, headerParent)
    hintHost:SetAllPoints(headerParent)
    hintHost:SetScale(UIParent:GetEffectiveScale() / headerParent:GetEffectiveScale())
    return (env.Nav.Hint(env.PAGE_TFH, hintHost, headerParent, 17, previewH + EXTRA))
end
