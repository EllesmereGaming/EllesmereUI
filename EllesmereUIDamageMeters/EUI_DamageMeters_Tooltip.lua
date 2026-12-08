if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_DamageMeters_Tooltip.lua
--
--  The breakdown tooltip shared by all windows: its frame, PopulatePreview,
--  the anchor and the hover poll.
--  Reads the earlier Damage Meters files through ns and ns._dmInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._dmInternals
-- EllesmereUIDamageMeters.lua or an earlier EUI_DamageMeters_*.lua file
-- failed to load.
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI
local L = _G.EllesmereUI.L

local BAR_TEX, DB, DM_TYPE_NAMES = I.BAR_TEX, I.DB, I.DM_TYPE_NAMES
local AbbrevNumber, AggregateEnemyPlayers = I.AbbrevNumber, I.AggregateEnemyPlayers
local ApplyBarTexture, BuildPlayerTargets = I.ApplyBarTexture, I.BuildPlayerTargets
local FormatBarValue = I.FormatBarValue
local GetBreakdownBarTexturePath = I.GetBreakdownBarTexturePath
local GetBreakdownDuration, IsOwnRow, IsSecret = I.GetBreakdownDuration, I.IsOwnRow, I.IsSecret
local PhysicalPixels, ResolveGroupGUID = I.PhysicalPixels, I.ResolveGroupGUID
local SetDMFont, StripRealm, SetTTFrame = I.SetDMFont, I.StripRealm, I.SetTTFrame
local SetTTLastScale = I.SetTTLastScale

-- Hover tooltip (shared across all windows)
local TT_DEFAULT_MAX = 8
local TT_BAR_H = 18
local TT_BAR_SP = 1
local TT_WIDTH = 275
local function TT_MAX()
    local cfg = DB and DB()
    return (cfg and cfg.showAllBreakdownSpells == false) and TT_DEFAULT_MAX or 15
end

local _ttFrame, _ttBars = nil, {}
local _activeRow = nil
I.ttFrameSetters[#I.ttFrameSetters + 1] = function(v) _ttFrame = v end
I.activeRowSetters[#I.activeRowSetters + 1] = function(v) _activeRow = v end

local TT_HDR_H = 20

-- Same conversion as PhysicalPixels(), but snapped against the tooltip frame's own
-- effective scale. The hover tooltip has its own user-configurable hoverTooltipScale
-- (SetScale), independent of the addon-wide UI scale that PP.mult is derived from --
-- using the global PhysicalPixels() here rounds bar spacing to the wrong pixel grid
-- whenever hoverTooltipScale isn't 100%.
local function TTPhysicalPixels(userValue)
    local PP = EUI and EUI.PP
    if not PP or not PP.perfect or not PP.SnapForES or not _ttFrame then return PhysicalPixels(userValue) end
    local es = _ttFrame:GetEffectiveScale()
    local onePixel = PP.perfect / es
    return PP.SnapForES((userValue or 0) * onePixel, es)
end

-- Row stride for the tooltip list. TT_BAR_H is a raw coordinate height while the
-- gap is snapped to whole pixels, so their sum sits between two pixel rows and
-- -((i-1) * stride) drifts down the list, the same defect the main bars had.
-- Snap the sum; the row height itself keeps its current size.
local function TTStride()
    local sp = TTPhysicalPixels(1)
    local PP = EUI and EUI.PP
    if not PP or not PP.SnapForES or not _ttFrame then return TT_BAR_H + sp end
    return PP.SnapForES(TT_BAR_H + sp, _ttFrame:GetEffectiveScale())
end

local function BlizzardSkinBordersAvailable()
    return C_AddOns and C_AddOns.IsAddOnLoaded
        and C_AddOns.IsAddOnLoaded("EllesmereUIBlizzardSkin")
        and EUI and EUI._applyBlizzardConfiguredBorder
end

local function ApplyInheritedBlizzardBorder(frame, prefix)
    if not frame or not BlizzardSkinBordersAvailable() then return false end
    if prefix == "tooltip" and frame._bg and EUI.GetTooltipBg then
        frame._bg:SetColorTexture(EUI.GetTooltipBg())
    end
    local ok = pcall(EUI._applyBlizzardConfiguredBorder, frame, prefix, 1)
    if ok and frame._legacyBorder and frame._legacyBorder._frame then
        frame._legacyBorder._frame:Hide()
    elseif not ok and frame._legacyBorder and frame._legacyBorder._frame then
        frame._legacyBorder._frame:Show()
    end
    return ok
end

-- A part built inside the body since its last rounding (a row, a target row,
-- an enemy panel): the next show walks the body again (RoundTTBody).
local _ttRoundR, _ttRoundStale = 0, false

local function EnsureTooltipFrame()
    if _ttFrame then return end
    SetTTFrame(CreateFrame("Frame", nil, UIParent))
    _ttFrame:SetFrameStrata("TOOLTIP")
    _ttFrame:SetSize(TT_WIDTH, 10)
    _ttFrame:SetClampedToScreen(true)
    -- WoW Forever: the bronze line round the outside (the rows run flush) on
    -- a dark body. Otherwise the look every tooltip of ours wears (owner
    -- 2026-11-30: "the breakdown tooltip should follow tooltip border/corner
    -- radius and relaxed animations"): the game tooltip's skin while Blizzard
    -- Skins+ reskins it (background, border, Corner Radius), else the EUI
    -- look, painted at every show (ShowTT).
    if ns.DMFvFrameArt(_ttFrame, true) then
        _ttFrame._bg = _ttFrame:CreateTexture(nil, "BACKGROUND")
        _ttFrame._bg:SetAllPoints()
        _ttFrame._bg:SetColorTexture(0, 0, 0, 0.95)
    else
        EUI.MakeTooltipLook(_ttFrame)
        -- Its outline over the body, which runs to the edges, where the
        -- skin puts its own (the tooltip's level + 4).
        _ttFrame._tipBrd._frame:SetFrameLevel(_ttFrame:GetFrameLevel() + 4)
    end
    -- The body: everything the tooltip shows, so it rounds with the look.
    local body = CreateFrame("Frame", nil, _ttFrame)
    body:SetAllPoints()
    _ttFrame._body = body

    -- Header bar
    _ttFrame._hdr = CreateFrame("Frame", nil, body)
    _ttFrame._hdr:SetHeight(TT_HDR_H)
    _ttFrame._hdr:SetPoint("TOPLEFT", _ttFrame, "TOPLEFT", 0, 0)
    _ttFrame._hdr:SetPoint("TOPRIGHT", _ttFrame, "TOPRIGHT", 0, 0)
    local hdrBg = _ttFrame._hdr:CreateTexture(nil, "BACKGROUND", nil, 1)
    hdrBg:SetAllPoints()
    _ttFrame._hdrBg = hdrBg
    _ttFrame._hdrText = _ttFrame._hdr:CreateFontString(nil, "OVERLAY")
    _ttFrame._hdrText:SetPoint("LEFT", _ttFrame._hdr, "LEFT", 5, 0)
    _ttFrame._hdrText:SetWidth(TT_WIDTH - 25); _ttFrame._hdrText:SetJustifyH("LEFT"); _ttFrame._hdrText:SetWordWrap(false)
    SetDMFont(_ttFrame._hdrText, 10)

    -- Combat lockdown message (shown instead of bars), centred in the body
    -- under the header: the note's own 40-unit body, or the taller one sized
    -- for the mid-fight enemy panels.
    local msgArea = CreateFrame("Frame", nil, body)
    msgArea:SetPoint("TOPLEFT", _ttFrame._hdr, "BOTTOMLEFT", 0, 0)
    msgArea:SetPoint("BOTTOMRIGHT", _ttFrame, "BOTTOMRIGHT", 0, 0)
    _ttFrame._combatMsg = _ttFrame:CreateFontString(nil, "OVERLAY")
    _ttFrame._combatMsg:SetPoint("LEFT", msgArea, "LEFT", 8, 0)
    _ttFrame._combatMsg:SetPoint("RIGHT", msgArea, "RIGHT", -8, 0)
    _ttFrame._combatMsg:SetJustifyH("CENTER"); _ttFrame._combatMsg:SetWordWrap(true)
    SetDMFont(_ttFrame._combatMsg, 10)
    _ttFrame._combatMsg:SetTextColor(0.6, 0.6, 0.6, 1)
    _ttFrame._combatMsg:SetText(EllesmereUI.L("Detailed information is\nsecret while in combat"))
    _ttFrame._combatMsg:Hide()

    _ttFrame:Hide()
end

-- The body rounds with the look's outline (EllesmereUI.TooltipLookRadius: the
-- game tooltip skin's Corner Radius, or the EUI look's), so the header bar,
-- the rows and their icons never run past its corners. Walked again only when
-- that radius changes or a part was built since; square under the bronze rim.
local function RoundTTBody()
    local r = _ttFrame._fvRim and 0 or EUI.TooltipLookRadius(_ttFrame)
    if r == _ttRoundR and not (_ttRoundStale and r > 0) then return end
    _ttRoundR, _ttRoundStale = r, false
    EUI.RoundCorners(_ttFrame._body, r)
end

-- Show and hide through the helpers every tooltip of ours uses: the look is
-- painted at each show, and with Relaxed Animations' Tooltips on it fades in
-- from hidden and out (a show while fading out stays up). _ttFor: the row the
-- tooltip shows for (the hover poll shows it again for any other row).
local _ttFor
local function ShowTT(forRow)
    _ttFor = forRow
    EUI.ShowTooltipFrame(_ttFrame)
    RoundTTBody()
end
local function HideTT(instant)
    _ttFor = nil
    EUI.HideTooltipFrame(_ttFrame, instant)
end
-- For the window's own notes (no recap, combat), inside CreateDMWindow, which
-- sits at Lua's upvalue cap: through ns.
ns.DMShowTooltip, ns.DMHideTooltip = ShowTT, HideTT

-- One breakdown row (fill, icon, name and amount), built hidden; the caller
-- places it.
local function NewTTRow(parent)
    _ttRoundStale = true
    local b = {}
    b.row = CreateFrame("Frame", nil, parent)
    b.row:SetHeight(TT_BAR_H)
    b.fill = CreateFrame("StatusBar", nil, b.row)
    b.fill:SetAllPoints(); b.fill:SetMinMaxValues(0, 1); b.fill:SetValue(0); b.fill:SetStatusBarTexture(BAR_TEX)
    b.spellIcon = b.row:CreateTexture(nil, "OVERLAY")
    b.spellIcon:SetSize(TT_BAR_H, TT_BAR_H)
    b.spellIcon:SetPoint("LEFT", b.row, "LEFT", 0, 0)
    b.spellIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.spellIcon:Hide()
    -- Spell and spec icons at the row's left end: the rounded body gives them
    -- one-corner caps, never its sliced mask, which blanks game icon art.
    EUI.RoundedIcon(b.spellIcon, 5)
    local tf = CreateFrame("Frame", nil, b.fill)
    tf:SetAllPoints(b.fill); tf:SetFrameLevel(b.fill:GetFrameLevel() + 2)
    b.label = tf:CreateFontString(nil, "OVERLAY"); b.label:SetPoint("LEFT", tf, "LEFT", 2, 0); b.label:SetJustifyH("LEFT"); SetDMFont(b.label, 10)
    b.amount = tf:CreateFontString(nil, "OVERLAY"); b.amount:SetPoint("RIGHT", tf, "RIGHT", -2, 0); b.amount:SetJustifyH("RIGHT"); SetDMFont(b.amount, 10)
    b.label:SetPoint("RIGHT", b.amount, "LEFT", -3, 0)
    b.row:Hide()
    return b
end

-- Lazy bar pool: creates bars on demand up to the requested index
local function EnsureTTBar(i)
    if _ttBars[i] then return _ttBars[i] end
    EnsureTooltipFrame()
    local ttStride = TTStride()
    local b = NewTTRow(_ttFrame._body)
    b.row:SetPoint("TOPLEFT", _ttFrame, "TOPLEFT", 0, -(TT_HDR_H + (i-1) * ttStride))
    b.row:SetPoint("TOPRIGHT", _ttFrame, "TOPRIGHT", 0, -(TT_HDR_H + (i-1) * ttStride))
    _ttBars[i] = b
    return b
end

local _ttLastStride = -1
local _ttSorted = {}
local _ttEnemyRows = {}

-- Hide the "Targets" sub-section left over from a prior tooltip
local function HideTTTargets()
    if _ttFrame and _ttFrame._tgtDivider then
        _ttFrame._tgtDivider:Hide(); _ttFrame._tgtLabel:Hide()
        for ti = 1, 3 do _ttFrame._tgtBars[ti].row:Hide() end
    end
end

-- An Enemy Damage Taken attacker row (AggregateEnemyPlayers): spec icon or
-- class art, class colored fill, name and amount. A secret name or amount
-- passes whole to the bar and text setters.
local function PaintAttackerRow(b, p, maxAmt, texPath, texKey, numFmt)
    local specIcon = p.specIcon
    if specIcon and type(specIcon) == "number" and specIcon ~= 0 then
        b.spellIcon:SetTexture(specIcon)
        b.spellIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.spellIcon:Show()
    elseif p.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[p.class] then
        b.spellIcon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        b.spellIcon:SetTexCoord(unpack(CLASS_ICON_TCOORDS[p.class]))
        b.spellIcon:Show()
    else
        b.spellIcon:Hide()
    end
    -- The pool's rows are shared: record the anchor left, for the spell breakdown's memo
    if b.spellIcon:IsShown() then
        b.fill:ClearAllPoints(); b.fill:SetPoint("TOPLEFT", b.spellIcon, "TOPRIGHT", 0, 0); b.fill:SetPoint("BOTTOMRIGHT", b.row, "BOTTOMRIGHT", 0, 0)
        b._lastHasIcon = true
    else
        b.fill:ClearAllPoints(); b.fill:SetAllPoints(b.row)
        b._lastHasIcon = false
    end
    ApplyBarTexture(b.fill, texPath, texKey)
    -- 12.2 UNTAGGED [C_DamageMeter amounts]: once tagged, drop the IS_122 branch.
    if EUI.IS_122 == true and (issecretvalue(maxAmt) or issecretvalue(p.total)) then ns.DMSecretFill(b.fill)
    else b.fill:SetMinMaxValues(0, maxAmt); b.fill:SetValue(p.total) end
    local cc = p.class and RAID_CLASS_COLORS[p.class] and EUI.GetClassColor(p.class)
    if cc then b.fill:SetStatusBarColor(cc.r, cc.g, cc.b)
    else b.fill:SetStatusBarColor(0x33/255, 0x33/255, 0x33/255) end
    b.label:SetTextColor(1, 1, 1); b.amount:SetTextColor(1, 1, 1)
    b.label:SetText(StripRealm(p.name, nil, p))
    b.amount:SetText(FormatBarValue(p.total, p.amountPerSecond, numFmt))
    b.row:Show()
end

-------------------------------------------------------------------------------
--  Enemy Damage Taken mid-fight, inside this season's dungeons
--
--  Combat hides each enemy row's own creature ID, and the breakdown getters
--  refuse a secret ID from addon code, but a plain NPC ID still fetches that
--  mob's live attackers. ns.DM_SEASON_MOBS lists the NPC IDs of this season's
--  dungeons, so a hover fetches every listed mob in the fight and gives each
--  one a panel. Each panel sits behind two hidden bars fed the hovered row's
--  secret ID: the first fills once the ID reaches the panel's NPC ID, the
--  second once it passes it. One clip runs up to the first fill's edge, a
--  second from the second fill's edge, so a panel shows only while the ID is
--  its NPC ID. Lua never learns which panel that is; the engine draws the
--  match. The combat note sits under the panels' opaque bodies, so it shows
--  only when no listed mob matches the row.
-------------------------------------------------------------------------------
local GATE_MAX = 16   -- listed mobs in one fight that get a panel
local ENEMY_DAMAGE_TAKEN = Enum.DamageMeterType.EnemyDamageTaken
local _seasonByInstance
local _gateHost, _gateReveal
local _gatePanels, _gateUsed = {}, 0

-- This instance's listed NPC IDs, or nil outside this season's dungeons, raids
-- and boss lairs. A raid or lair is named by the map ID the game reports inside
-- it (ns.DM_SEASON_RAIDS). A dungeon in a key by its Mythic+ map ID; on any
-- other difficulty by the reported map ID, matched through each Mythic+ map's
-- own (GetMapUIInfo's sixth return), resolved once every map answers.
local function SeasonMobsHere()
    local data = ns.DM_SEASON_MOBS
    if not data then return nil end
    local raid = ns.DM_SEASON_RAIDS[select(8, GetInstanceInfo())]
    if raid then return raid end
    local keyMap = C_ChallengeMode.GetActiveChallengeMapID()
    if keyMap and data[keyMap] then return data[keyMap] end
    local byInstance = _seasonByInstance
    if not byInstance then
        byInstance = {}
        local complete = true
        for keyMapID, mobs in pairs(data) do
            local mapID = select(6, C_ChallengeMode.GetMapUIInfo(keyMapID))
            if mapID then byInstance[mapID] = mobs else complete = false end
        end
        if complete then _seasonByInstance = byInstance end
    end
    return byInstance[select(8, GetInstanceInfo())]
end
-- For the row hover gate in CreateDMWindow, which sits at Lua 5.1's
-- 60-upvalue cap and reaches helpers through ns.
ns.DMSeasonMobsHere = SeasonMobsHere

local function FetchEnemy(session, sessionID, npcID)
    local ok, sd
    if sessionID then
        ok, sd = pcall(C_DamageMeter.GetCombatSessionSourceFromID, sessionID, ENEMY_DAMAGE_TAKEN, nil, npcID)
    else
        ok, sd = pcall(C_DamageMeter.GetCombatSessionSourceFromType, session, ENEMY_DAMAGE_TAKEN, nil, npcID)
    end
    return ok and sd or nil
end

-- A hidden bar: its fill draws nothing and is never snapped to the pixel
-- grid, so its edge sits exactly where the value puts it.
local function NewGateBar(parent)
    local gate = CreateFrame("StatusBar", nil, parent)
    gate:EnableMouse(false)
    gate:SetAllPoints(parent)
    gate:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    local fill = gate:GetStatusBarTexture()
    fill:SetVertexColor(0, 0, 0, 0)
    fill:SetSnapToPixelGrid(false)
    fill:SetTexelSnappingBias(0)
    gate:SetAlpha(0)
    gate:SetMinMaxValues(0, 1)
    gate:SetValue(0)
    return gate, fill
end

local function NewGateClip(parent)
    local clip = CreateFrame("Frame", nil, parent)
    clip:SetClipsChildren(true)
    clip:EnableMouse(false)
    return clip
end

-- The clips again from the fills' current edges: after every feed and once
-- more on the next frame, so neither keeps the edge of a fill that moved.
local function HangGatePanel(gp)
    local clipA, clipB = gp.clipA, gp.clipB
    clipA:ClearAllPoints()
    clipA:SetPoint("TOPLEFT", gp.gateA, "TOPLEFT", 0, 0)
    clipA:SetPoint("BOTTOMLEFT", gp.gateA, "BOTTOMLEFT", 0, 0)
    clipA:SetPoint("TOPRIGHT", gp.fillA, "TOPRIGHT", 0, 0)
    clipA:SetPoint("BOTTOMRIGHT", gp.fillA, "BOTTOMRIGHT", 0, 0)
    clipB:ClearAllPoints()
    clipB:SetPoint("TOPLEFT", gp.fillB, "TOPRIGHT", 0, 0)
    clipB:SetPoint("BOTTOMLEFT", gp.fillB, "BOTTOMRIGHT", 0, 0)
    clipB:SetPoint("TOPRIGHT", gp.gateB, "TOPRIGHT", 0, 0)
    clipB:SetPoint("BOTTOMRIGHT", gp.gateB, "BOTTOMRIGHT", 0, 0)
end

local function EnsureGateHost()
    if _gateHost then return end
    _gateHost = CreateFrame("Frame", nil, _ttFrame._body)
    _gateHost:EnableMouse(false)
    -- Shown one frame after a hover's feed: the clips are hung again, then
    -- the panels and the note behind them appear together.
    _gateReveal = CreateFrame("Frame")
    _gateReveal:Hide()
    _gateReveal:SetScript("OnUpdate", function(self)
        self:Hide()
        if not _gateHost:IsShown() then return end
        for i = 1, _gateUsed do HangGatePanel(_gatePanels[i]) end
        _gateHost:SetAlpha(1)
        _ttFrame._combatMsg:Show()
    end)
end

local function EnsureGatePanel(k)
    local gp = _gatePanels[k]
    if gp then return gp end
    gp = { data = {}, rows = {} }
    gp.gateA, gp.fillA = NewGateBar(_gateHost)
    gp.gateB, gp.fillB = NewGateBar(_gateHost)
    gp.clipA = NewGateClip(_gateHost)
    gp.clipB = NewGateClip(gp.clipA)
    gp.body = CreateFrame("Frame", nil, gp.clipB)
    gp.body:SetAllPoints(_gateHost)
    gp.bg = gp.body:CreateTexture(nil, "BACKGROUND")
    gp.bg:SetAllPoints()
    _ttRoundStale = true
    _gatePanels[k] = gp
    return gp
end

local function ShowGatePanel(gp, shown)
    gp.gateA:SetShown(shown); gp.gateB:SetShown(shown); gp.clipA:SetShown(shown)
end

-- The tooltip's own background color, opaque, so a panel covers the note:
-- the tooltip background both looks paint, or the bronze rim's black body.
local function TooltipBgRGB()
    if not _ttFrame._fvRim and EUI.GetTooltipBg then
        local r, g, b = EUI.GetTooltipBg()
        return r, g, b
    end
    return 0, 0, 0
end

-- The hovered enemy's attackers from the listed NPC IDs. Returns false
-- outside this season's dungeons (the row waits for combat to end), true
-- otherwise: the panels, or the combat note when no listed mob is in the
-- fight.
local function GatedEnemyPreview(bar, curSession, curSessionID, ApplyTTHeader, ttStride, ttSp)
    -- 12.2 UNTAGGED [C_DamageMeter sourceCreatureID]: once a tagged (or plain)
    -- value, drop this line. The gate bars take the row's secret creature ID, and a bar takes a
    -- secret only when it is a tagged quantity: no panel can be chosen, so the
    -- row waits for combat to end, as it does outside this season's dungeons.
    if EUI.IS_122 == true and issecretvalue(bar._src.sourceCreatureID) then return false end
    local mobs = SeasonMobsHere()
    if not mobs then return false end
    EnsureGateHost()
    ApplyTTHeader(StripRealm(bar._src.name, bar._src) or "Unknown", L("Damage Taken"))
    for bi = 1, #_ttBars do _ttBars[bi].row:Hide() end
    local rowID = bar._src.sourceCreatureID
    local used, tallest = 0, 0
    if rowID ~= nil then
        local duration = GetBreakdownDuration(curSession, curSessionID)
        local texPath, texKey = GetBreakdownBarTexturePath()
        local numFmt = DB().numberFormat or 2
        local ttMax = TT_MAX()
        local bgR, bgG, bgB = TooltipBgRGB()
        for i = 1, #mobs do
            if used == GATE_MAX then break end
            local npcID = mobs[i]
            local sd = FetchEnemy(curSession, curSessionID, npcID)
            local spells = sd and sd.combatSpells
            if spells and #spells > 0 then
                local gp = EnsureGatePanel(used + 1)
                local players, n = AggregateEnemyPlayers(sd, duration, gp.data)
                if players then
                    used = used + 1
                    if n > ttMax then n = ttMax end
                    if n > tallest then tallest = n end
                    gp.gateA:SetMinMaxValues(npcID - 1, npcID)
                    gp.gateA:SetValue(rowID)
                    gp.gateB:SetMinMaxValues(npcID, npcID + 1)
                    gp.gateB:SetValue(rowID)
                    HangGatePanel(gp)
                    gp.bg:SetColorTexture(bgR, bgG, bgB, 1)
                    local maxAmt = players[1].total
                    local rows = gp.rows
                    for ri = 1, math.max(n, #rows) do
                        local b = rows[ri]
                        if ri <= n then
                            if not b then b = NewTTRow(gp.body); rows[ri] = b end
                            b.row:ClearAllPoints()
                            b.row:SetPoint("TOPLEFT", gp.body, "TOPLEFT", 0, -((ri - 1) * ttStride))
                            b.row:SetPoint("TOPRIGHT", gp.body, "TOPRIGHT", 0, -((ri - 1) * ttStride))
                            PaintAttackerRow(b, players[ri], maxAmt, texPath, texKey, numFmt)
                        else
                            b.row:Hide()
                        end
                    end
                    ShowGatePanel(gp, true)
                end
            end
        end
    end
    for k = used + 1, #_gatePanels do ShowGatePanel(_gatePanels[k], false) end
    _gateUsed = used
    _ttFrame._combatMsg:SetText(EllesmereUI.L("Detailed information is\nsecret while in combat"))
    local bodyH = math.max(40, tallest * ttStride - (tallest > 0 and ttSp or 0))
    _ttFrame:SetSize(TT_WIDTH, TT_HDR_H + bodyH)
    if used == 0 then
        _gateHost:Hide()
        _ttFrame._combatMsg:Show()
        return true
    end
    _gateHost:ClearAllPoints()
    _gateHost:SetPoint("TOPLEFT", _ttFrame, "TOPLEFT", 0, -TT_HDR_H)
    _gateHost:SetSize(TT_WIDTH, bodyH)
    _gateHost:SetAlpha(0)
    _gateHost:Show()
    _gateReveal:Show()
    return true
end

local function PopulatePreview(bar, curSession, curSessionID, curDMType)

    if _ttFrame and _ttFrame._combatMsg then _ttFrame._combatMsg:Hide() end
    if _gateHost then _gateHost:Hide() end
    HideTTTargets()
    if not bar._src then return false end
    if not bar._srcGUID and not bar._src.sourceCreatureID then return false end
    if not C_DamageMeter then return false end

    -- Reposition tooltip bars with physical-pixel spacing (only when the stride changes)
    local ttSp = TTPhysicalPixels(1)
    local ttStride = TTStride()
    if ttStride ~= _ttLastStride then
        _ttLastStride = ttStride
        for ti = 1, #_ttBars do
            local b = _ttBars[ti]
            if b then
                b.row:ClearAllPoints()
                b.row:SetPoint("TOPLEFT", _ttFrame, "TOPLEFT", 0, -(TT_HDR_H + (ti-1) * ttStride))
                b.row:SetPoint("TOPRIGHT", _ttFrame, "TOPRIGHT", 0, -(TT_HDR_H + (ti-1) * ttStride))
            end
        end
    end

    -- Helper: apply header styling
    local function ApplyTTHeader(playerName, typeName)
        EnsureTooltipFrame()
        _ttFrame._hdrText:SetText(EllesmereUI.Lf("%1$s's %2$s Breakdown", playerName, typeName))
        local cfg = DB()
        local hc = cfg.hdrBgColor; local hR = hc and hc.r or 0x1B/255; local hG = hc and hc.g or 0x1B/255; local hB = hc and hc.b or 0x1B/255
        ns.DMPaintHeaderBg(_ttFrame._hdrBg, hR, hG, hB, cfg.hdrBgAlpha or 1)
        local tR, tG, tB
        if cfg.hdrTextUseAccent ~= false then tR, tG, tB = ns.DMTitleRGB()
        else local tc = cfg.hdrTextColor; tR = tc and tc.r or 1; tG = tc and tc.g or 1; tB = tc and tc.b or 1 end
        _ttFrame._hdrText:SetTextColor(tR, tG, tB, 1)
    end

    -- Death recap tooltip: show last few events before death
    if curDMType == Enum.DamageMeterType.Deaths then
        local recapID = bar._src.deathRecapID
        if recapID and issecretvalue and issecretvalue(recapID) then recapID = nil end
        if not recapID or recapID <= 0 or not C_DeathRecap or not C_DeathRecap.GetRecapEvents then return false end
        local ok, raw = pcall(C_DeathRecap.GetRecapEvents, recapID)
        if not ok or not raw or #raw == 0 then return false end
        -- The recap event fields are undocumented for secrecy and may come back
        -- SECRET mid-combat, so every read below is either guarded before Lua
        -- touches it or handed whole to an engine sink (StatusBar, FontString,
        -- SetFormattedText, AbbrevNumber -- all take secret arguments). Plain
        -- values produce byte-identical output to the pre-combat rendering.
        local maxHP, maxHPSecret = 1, nil
        if C_DeathRecap.GetRecapMaxHealth then
            local ok2, hp = pcall(C_DeathRecap.GetRecapMaxHealth, recapID)
            if ok2 and hp then
                if IsSecret(hp) then maxHPSecret = hp
                elseif type(hp) == "number" and hp > 0 then maxHP = hp end
            end
        end
        -- Reverse to oldest-first
        local reversed = {}
        for ri = #raw, 1, -1 do reversed[#reversed + 1] = raw[ri] end
        ApplyTTHeader(StripRealm(bar._src.name, bar._src), EllesmereUI.L("Death Recap"))
        local texPath, texKey = GetBreakdownBarTexturePath()
        local deathTime = reversed[#reversed] and reversed[#reversed].timestamp
        if IsSecret(deathTime) then deathTime = nil end
        deathTime = deathTime or GetTime()
        local total = #reversed
        local ttMax = TT_MAX()
        local count = math.min(ttMax, total)
        local startIdx = total - count  -- skip oldest events, show last N
        for i = 1, math.max(ttMax, #_ttBars) do
            local b = EnsureTTBar(i)
            if i <= count then
                local ev = reversed[startIdx + i]
                local spID = ev.spellId
                local spIcon
                -- GetSpellTexture takes a secret id (AllowedWhenTainted); only
                -- the id > 0 filter needs the value, so a secret id goes in whole.
                if spID and (IsSecret(spID) or spID > 0) then spIcon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spID) end
                if not spIcon then spIcon = 135274 end
                b.spellIcon:SetTexture(spIcon); b.spellIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92); b.spellIcon:Show()
                b.fill:ClearAllPoints(); b.fill:SetPoint("TOPLEFT", b.spellIcon, "TOPRIGHT", 0, 0); b.fill:SetPoint("BOTTOMRIGHT", b.row, "BOTTOMRIGHT", 0, 0)
                b._lastHasIcon = true -- the spell breakdown's anchor memo (shared pool)
                -- HP fill: plain numbers keep the Lua-computed fraction; secret
                -- ones go to the StatusBar whole, which divides engine-side.
                local curHP = ev.currentHP or 0
                local hpPct
                if not IsSecret(curHP) and not maxHPSecret and type(curHP) == "number" then
                    hpPct = maxHP > 0 and (curHP / maxHP) or 0
                    hpPct = math.min(1, math.max(0, hpPct))
                end
                ApplyBarTexture(b.fill, texPath, texKey)
                if hpPct then b.fill:SetMinMaxValues(0, 1); b.fill:SetValue(hpPct)
                -- 12.2 UNTAGGED [C_DeathRecap health]: a secret recap HP is no
                -- tagged quantity: an empty fill. Once tagged, drop this branch.
                elseif EUI.IS_122 == true then b.fill:SetMinMaxValues(0, 1); b.fill:SetValue(0)
                else b.fill:SetMinMaxValues(0, maxHPSecret or maxHP); b.fill:SetValue(curHP) end
                local evType = ev.event or ""
                if IsSecret(evType) then evType = "" end
                local isHeal = (evType == "SPELL_HEAL" or evType == "SPELL_PERIODIC_HEAL")
                local isFatal = (i == count and not isHeal)
                if isHeal then b.fill:SetStatusBarColor(0.10, 0.50, 0.10)
                else b.fill:SetStatusBarColor(0.60, 0.08, 0.08) end
                -- A secret name is KEPT: FontStrings display secrets, and the
                -- fallback words would erase a name the engine will show.
                local spellName = ev.spellName
                local nameSecret = IsSecret(spellName)
                if not nameSecret and (not spellName or spellName == "") then
                    if isHeal then spellName = "Heal"
                    elseif evType == "SWING_DAMAGE" then spellName = "Melee"
                    else spellName = "Unknown" end
                end
                b.label:SetTextColor(1, 1, 1); b.amount:SetTextColor(1, 1, 1)
                -- Label: time before death + spell name, engine-formatted so a
                -- secret name never meets Lua concatenation.
                local ts = ev.timestamp
                local td
                if not IsSecret(ts) then td = deathTime - (ts or deathTime) end
                if td then b.label:SetFormattedText("-%.1fs %s", td, spellName)
                else b.label:SetFormattedText("%s", spellName) end
                -- Amount: damage/heal + overkill on killing blow + HP%
                local amt = ev.amount or 0
                local pctStr = hpPct and format(" (%.0f%%)", hpPct * 100) or ""
                if IsSecret(amt) then
                    -- Secret amount: engine abbreviation, no sign/overkill dressing
                    b.amount:SetFormattedText("%s%s", AbbrevNumber(amt), pctStr)
                else
                    local amtStr = isHeal and ("+" .. AbbrevNumber(math.abs(amt))) or ("-" .. AbbrevNumber(amt))
                    local overkill = ev.overkill
                    if isFatal and overkill and not IsSecret(overkill) and type(overkill) == "number" and overkill > 0 then
                        b.amount:SetText(amtStr .. " |cffff3333(" .. EllesmereUI.Lf("%1$s overkill", AbbrevNumber(overkill)) .. ")|r" .. pctStr)
                    else
                        b.amount:SetText(amtStr .. pctStr)
                    end
                end
                b.row:Show()
            else b.row:Hide() end
        end
        _ttFrame:SetSize(TT_WIDTH, TT_HDR_H + count * ttStride - (count > 0 and ttSp or 0))
        return true
    end

    -- Enemy Damage Taken tooltip: show per-player breakdown
    if curDMType == Enum.DamageMeterType.EnemyDamageTaken then
        local guid = bar._srcGUID
        local cid = bar._src.sourceCreatureID
        -- Mid-fight the row's own ID is secret: this season's listed NPC IDs.
        if issecretvalue and (issecretvalue(guid) or issecretvalue(cid)) then
            return GatedEnemyPreview(bar, curSession, curSessionID, ApplyTTHeader, ttStride, ttSp)
        end
        local srcData
        if curSessionID and C_DamageMeter.GetCombatSessionSourceFromID then
            srcData = C_DamageMeter.GetCombatSessionSourceFromID(curSessionID, curDMType, guid, cid)
        elseif C_DamageMeter.GetCombatSessionSourceFromType then
            srcData = C_DamageMeter.GetCombatSessionSourceFromType(curSession, curDMType, guid, cid)
        end
        local players, playerCount = AggregateEnemyPlayers(srcData, GetBreakdownDuration(curSession, curSessionID), _ttEnemyRows)
        if not players then return false end

        ApplyTTHeader(StripRealm(bar._src.name, bar._src) or "Unknown", L("Damage Taken"))
        local texPath, texKey = GetBreakdownBarTexturePath()
        local maxAmt = players[1].total
        local ttMax = TT_MAX()
        local count = math.min(ttMax, playerCount)
        local numFmt = DB().numberFormat or 2
        for i = 1, math.max(ttMax, #_ttBars) do
            local b = EnsureTTBar(i)
            if i <= count then
                PaintAttackerRow(b, players[i], maxAmt, texPath, texKey, numFmt)
            else b.row:Hide() end
        end
        _ttFrame:SetSize(TT_WIDTH, TT_HDR_H + count * ttStride - (count > 0 and ttSp or 0))
        return true
    end

    -- Standard spell breakdown tooltip
    local guid = bar._srcGUID
    local cid = bar._src.sourceCreatureID
    if issecretvalue and (issecretvalue(guid) or issecretvalue(cid)) then
        -- Mid-combat the row guids are SECRET and the getters refuse secret
        -- ARGUMENTS from addon code -- but plain guids stay legal. Own row:
        -- UnitGUID("player"). Group rows: the identity-exempt token channel
        -- (ResolveGroupGUID). Anything unresolvable (enemies, creature rows,
        -- identity-restricted content) stays blocked until combat ends.
        if IsOwnRow(bar._src) then
            guid, cid = UnitGUID("player"), nil
        else
            guid, cid = ResolveGroupGUID(bar._src), nil
            if not guid then return false end
        end
    end
    local srcData
    if curSessionID and C_DamageMeter.GetCombatSessionSourceFromID then
        srcData = C_DamageMeter.GetCombatSessionSourceFromID(curSessionID, curDMType, guid, cid)
    elseif C_DamageMeter.GetCombatSessionSourceFromType then
        srcData = C_DamageMeter.GetCombatSessionSourceFromType(curSession, curDMType, guid, cid)
    end
    if not srcData or not srcData.combatSpells or #srcData.combatSpells == 0 then return false end

    ApplyTTHeader(StripRealm(bar._src.name, bar._src), L(DM_TYPE_NAMES[curDMType] or "Damage Done"))

    wipe(_ttSorted)
    for _, spell in ipairs(srcData.combatSpells) do
        local amt = spell.totalAmount
        -- A secret amount is KEPT whole: StatusBar and FontString sinks take
        -- it, and zeroing it emptied every in-combat row. canPercent below is
        -- what keeps it out of Lua arithmetic.
        if not IsSecret(amt) and type(amt) ~= "number" then amt = 0 end
        _ttSorted[#_ttSorted + 1] = { spell = spell, amount = amt }
    end
    local maxAmt = _ttSorted[1] and _ttSorted[1].amount or 1
    local totalDmg = 0
    local canPercent = type(maxAmt) == "number" and (not issecretvalue or not issecretvalue(maxAmt))
    if canPercent then for _, e in ipairs(_ttSorted) do totalDmg = totalDmg + e.amount end end
    local texPath, texKey = GetBreakdownBarTexturePath()
    local ttMax = TT_MAX()
    local count = math.min(ttMax, #_ttSorted)
    for i = 1, math.max(ttMax, #_ttBars) do
        local b = EnsureTTBar(i)
        if i <= count then
            local entry = _ttSorted[i]
            local spell = entry.spell
            local hasIcon = false
            -- A combatSpells spellID is secret in combat. GetSpellTexture takes a
            -- secret id (AllowedWhenTainted; Blizzard's own meter passes it straight
            -- in) but rejects some outright ("bad argument #1": open-world non-group
            -- participants), so a secret id goes through pcall and its result is
            -- tested by type() only, never by truthiness (it may come back secret).
            local spID = spell.spellID
            local getTex = C_Spell and C_Spell.GetSpellTexture
            if spID and getTex then
                if IsSecret(spID) then
                    local ok, spIcon = pcall(getTex, spID)
                    if ok and type(spIcon) ~= "nil" then
                        hasIcon = true
                        b.spellIcon:SetTexture(spIcon); b.spellIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92); b.spellIcon:Show()
                    end
                else
                    local spIcon = getTex(spID)
                    if spIcon then
                        hasIcon = true
                        b.spellIcon:SetTexture(spIcon); b.spellIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92); b.spellIcon:Show()
                    end
                end
            end
            if not hasIcon then b.spellIcon:Hide() end
            -- Only re-anchor fill when icon state changes
            if hasIcon ~= b._lastHasIcon then
                b._lastHasIcon = hasIcon
                b.fill:ClearAllPoints()
                if hasIcon then
                    b.fill:SetPoint("TOPLEFT", b.spellIcon, "TOPRIGHT", 0, 0)
                    b.fill:SetPoint("BOTTOMRIGHT", b.row, "BOTTOMRIGHT", 0, 0)
                else
                    b.fill:SetAllPoints(b.row)
                end
            end
            ApplyBarTexture(b.fill, texPath, texKey)
            -- 12.2 UNTAGGED [C_DamageMeter amounts]: once tagged, drop the IS_122 branch.
            if EUI.IS_122 == true and (issecretvalue(maxAmt) or issecretvalue(entry.amount)) then ns.DMSecretFill(b.fill)
            else b.fill:SetMinMaxValues(0, maxAmt); b.fill:SetValue(entry.amount) end
            b.fill:SetStatusBarColor(0x33/255, 0x33/255, 0x33/255)
            local spellName
            if spell.spellID then
                -- GetSpellName takes a secret id, and a secret NAME is kept:
                -- SetText displays it, where the old nil-out fell to "Unknown".
                spellName = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell.spellID)
            end
            b.label:SetText(I.SpellEntryLabel(spellName, spell.creatureName) or L("Unknown"))
            if canPercent and totalDmg > 0 then
                b.amount:SetText(format("%s  %.1f%%", AbbrevNumber(entry.amount), (entry.amount / totalDmg) * 100))
            else
                b.amount:SetText(AbbrevNumber(entry.amount))
            end
            b.row:Show()
        else b.row:Hide() end
    end
    -- Targets sub-section (DamageDone only): top 3 enemies this player hit.
    -- Skipped in combat: it is built by cross-referencing and COMPARING
    -- amounts across sources in Lua, which secrets cannot survive.
    local ttTargetCount = 0
    if curDMType == Enum.DamageMeterType.DamageDone and not InCombatLockdown() then
        local rawName = bar._src and bar._src.name
        local targets = BuildPlayerTargets(rawName, curSession, curSessionID, 3)
        if targets then
            -- Lazy-create tooltip target elements
            if not _ttFrame._tgtDivider then
                _ttRoundStale = true
                _ttFrame._tgtDivider = _ttFrame._body:CreateTexture(nil, "ARTWORK")
                _ttFrame._tgtDivider:SetHeight(TTPhysicalPixels(1)); _ttFrame._tgtDivider:SetColorTexture(1, 1, 1, 0.15)
                _ttFrame._tgtLabel = _ttFrame:CreateFontString(nil, "OVERLAY")
                SetDMFont(_ttFrame._tgtLabel, 9); _ttFrame._tgtLabel:SetTextColor(0.6, 0.6, 0.6, 1)
                _ttFrame._tgtLabel:SetText(EllesmereUI.L("Targets"))
                _ttFrame._tgtBars = {}
                for ti = 1, 3 do
                    local tb = {}
                    tb.row = CreateFrame("Frame", nil, _ttFrame._body); tb.row:SetHeight(TT_BAR_H)
                    tb.fill = CreateFrame("StatusBar", nil, tb.row); tb.fill:SetAllPoints(); tb.fill:SetMinMaxValues(0, 1); tb.fill:SetStatusBarTexture(BAR_TEX)
                    local tf = CreateFrame("Frame", nil, tb.fill); tf:SetAllPoints(tb.fill); tf:SetFrameLevel(tb.fill:GetFrameLevel() + 2)
                    tb.label = tf:CreateFontString(nil, "OVERLAY"); tb.label:SetPoint("LEFT", tf, "LEFT", 2, 0); tb.label:SetJustifyH("LEFT"); SetDMFont(tb.label, 10)
                    tb.amount = tf:CreateFontString(nil, "OVERLAY"); tb.amount:SetPoint("RIGHT", tf, "RIGHT", -2, 0); tb.amount:SetJustifyH("RIGHT"); SetDMFont(tb.amount, 10)
                    tb.label:SetPoint("RIGHT", tb.amount, "LEFT", -3, 0)
                    tb.row:Hide()
                    _ttFrame._tgtBars[ti] = tb
                end
            end
            local baseY = -(TT_HDR_H + count * ttStride + ttSp * 2)
            _ttFrame._tgtDivider:ClearAllPoints()
            _ttFrame._tgtDivider:SetPoint("TOPLEFT", _ttFrame, "TOPLEFT", 0, baseY)
            _ttFrame._tgtDivider:SetPoint("TOPRIGHT", _ttFrame, "TOPRIGHT", 0, baseY)
            _ttFrame._tgtDivider:Show()
            local lblY = baseY - 10
            _ttFrame._tgtLabel:ClearAllPoints()
            _ttFrame._tgtLabel:SetPoint("LEFT", _ttFrame, "TOPLEFT", 3, lblY)
            _ttFrame._tgtLabel:Show()
            local tStartY = lblY - 10
            local tMaxAmt = targets[1].total
            for ti = 1, 3 do
                local tb = _ttFrame._tgtBars[ti]
                if ti <= #targets then
                    local t = targets[ti]
                    tb.row:ClearAllPoints()
                    tb.row:SetPoint("TOPLEFT", _ttFrame, "TOPLEFT", 0, tStartY - ((ti-1) * ttStride))
                    tb.row:SetPoint("TOPRIGHT", _ttFrame, "TOPRIGHT", 0, tStartY - ((ti-1) * ttStride))
                    ApplyBarTexture(tb.fill, texPath, texKey)
                    -- 12.2 UNTAGGED [C_DamageMeter amounts]: once tagged, drop the IS_122 branch.
                    if EUI.IS_122 == true and (issecretvalue(tMaxAmt) or issecretvalue(t.total)) then ns.DMSecretFill(tb.fill)
                    else tb.fill:SetMinMaxValues(0, tMaxAmt); tb.fill:SetValue(t.total) end
                    tb.fill:SetStatusBarColor(0xDD/255, 0x31/255, 0x31/255)
                    tb.label:SetTextColor(1, 1, 1); tb.amount:SetTextColor(1, 1, 1)
                    tb.label:SetText(t.name)
                    tb.amount:SetText(FormatBarValue(t.total, t.amountPerSecond, DB().numberFormat or 2))
                    tb.row:Show()
                    ttTargetCount = ttTargetCount + 1
                else tb.row:Hide() end
            end
        end
    end
    -- Hide target elements if not used
    if ttTargetCount == 0 and _ttFrame and _ttFrame._tgtDivider then
        _ttFrame._tgtDivider:Hide(); _ttFrame._tgtLabel:Hide()
        for ti = 1, 3 do _ttFrame._tgtBars[ti].row:Hide() end
    end
    local totalH = TT_HDR_H + count * ttStride - (count > 0 and ttSp or 0)
    if ttTargetCount > 0 then
        totalH = totalH + (ttSp * 2) + 1 + 10 + 10 + (ttTargetCount * ttStride)
    end
    _ttFrame:SetSize(TT_WIDTH, totalH)

    return true
end

local _ttLastScale
I.ttLastScaleSetters[#I.ttLastScaleSetters + 1] = function(v) _ttLastScale = v end

-- Single anchor chokepoint for the breakdown frame. Modes: "row" (above hovered row, default),
-- "center" (screen center), "left"/"right" (beside the meter window, falls back to "row" if the window frame is missing).
local function AnchorBreakdownFrame(rowFrame, winFrame)
    local mode = DB().breakdownAnchorPoint
    _ttFrame:ClearAllPoints()
    if mode == "center" then
        _ttFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    elseif mode == "left" and winFrame then
        _ttFrame:SetPoint("TOPRIGHT", winFrame, "TOPLEFT", -6, 0)
    elseif mode == "right" and winFrame then
        _ttFrame:SetPoint("TOPLEFT", winFrame, "TOPRIGHT", 6, 0)
    else
        _ttFrame:SetPoint("BOTTOMRIGHT", rowFrame, "TOPRIGHT", 0, 0)
    end
end
-- ns alias for call sites inside CreateDMWindow: referencing the local there
-- would add an upvalue, and CreateDMWindow sits at Lua 5.1's 60-upvalue cap.
ns._AnchorBreakdownFrame = AnchorBreakdownFrame

-- The enemy panels go with it: the window's combat note shows the tooltip
-- again without PopulatePreview, so none may wait inside it.
local function HideBarTooltip(instant)
    if _ttFrame then HideTT(instant) end
    if _gateHost then _gateHost:Hide() end
end

local function ShowBarTooltip(bar, curSession, curSessionID, curDMType)
    local cfg = DB()
    if cfg.showHoverTooltip == false then return end
    EnsureTooltipFrame()

    -- Scale before populating: the row stride snaps against the frame's effective scale.
    local scale = (cfg.hoverTooltipScale or 100) / 100
    if scale ~= _ttLastScale then
        _ttFrame:SetScale(scale)
        SetTTLastScale(scale)
    end

    -- Always rebuild from fresh data (no GUID cache); PopulatePreview costs ~0.5ms, fine for a hover action
    if PopulatePreview(bar, curSession, curSessionID, curDMType) then
        AnchorBreakdownFrame(bar.row, bar._win and bar._win.frame)
        ShowTT(bar)
    else
        HideBarTooltip()
    end
end

-- While a row is hovered: shows the tooltip for it until it is up for that
-- row (data that is not there yet is asked again each frame). A tooltip
-- still fading out from the last row counts as not shown for this one.
local _hoverPollFrame = CreateFrame("Frame")
_hoverPollFrame:Hide()
_hoverPollFrame:SetScript("OnUpdate", function()
    if not _activeRow then return end
    if _ttFor ~= _activeRow and _activeRow._win then
        local W = _activeRow._win
        ShowBarTooltip(_activeRow, W.curSession, W.curSessionID, W.curDMType)
    end
end)

I._hoverPollFrame, I._ttBars = _hoverPollFrame, _ttBars
I.ApplyInheritedBlizzardBorder = ApplyInheritedBlizzardBorder
I.EnsureTooltipFrame, I.HideBarTooltip = EnsureTooltipFrame, HideBarTooltip
I.HideTTTargets, I.TT_HDR_H, I.TT_WIDTH = HideTTTargets, TT_HDR_H, TT_WIDTH
I.broken = false
