if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_DamageMeters_Format.lua
--
--  Fonts, bar textures, row metrics, number and name formatting, source
--  keys, timer text, class icons and the per-target lists.
--  Reads the earlier Damage Meters files through ns and ns._dmInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._dmInternals
-- EllesmereUIDamageMeters.lua or an earlier EUI_DamageMeters_*.lua file
-- failed to load.
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI

local BAR_TEX, DB, _deathStamps = I.BAR_TEX, I.DB, I._deathStamps
local _targetsCache, CleanupFeignCache = I._targetsCache, I.CleanupFeignCache
local IsGroupInCombat = I.IsGroupInCombat
local GetCurrentViewDuration = I.GetCurrentViewDuration

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._dmInternals, which hands the value to every copy.
local _inCombat = I._inCombat
I.inCombatSetters[#I.inCombatSetters + 1] = function(v) _inCombat = v end
local _needsFinalRefresh = I._needsFinalRefresh
I.needsFinalRefreshSetters[#I.needsFinalRefreshSetters + 1] = function(v) _needsFinalRefresh = v end
local StartSharedTicker
I.startSharedTickerSetters[#I.startSharedTickerSetters + 1] = function(v) StartSharedTicker = v end
local _sharedTicker
I.sharedTickerSetters[#I.sharedTickerSetters + 1] = function(v) _sharedTicker = v end

-- Every meter text (rows, headers, the breakdown tooltip) can show a player's
-- name, so each takes a font family: Cyrillic, Korean and Chinese names draw in
-- the client's own faces where the chosen font has no such letters. Every font
-- write to these strings goes through here (a plain SetFont would pin the face).
local function SetDMFont(fs, size, flagsOverride, fontOverride)
    EllesmereUI.ApplyModuleFontFamily(fs, fontOverride, size, "damageMeters", flagsOverride)
end

-- Accent color helper
local function GetAccentRGB()
    local EG = EUI.ELLESMERE_GREEN
    if EG then return EG.r, EG.g, EG.b end
    return EUI.DEFAULT_ACCENT_R or 12/255,
           EUI.DEFAULT_ACCENT_G or 210/255,
           EUI.DEFAULT_ACCENT_B or 157/255
end
-- A header title's "Use Accent" color: WoW Forever's gold under the variant
-- (its kit carries no EllesmereUI accent), the accent otherwise.
function ns.DMTitleRGB()
    if ns.DMForever() then local c = ns.DM_FV.gold; return c.r, c.g, c.b end
    return GetAccentRGB()
end

-- Bar texture tables
local DM_BAR_TEXTURES, DM_BAR_TEXTURE_NAMES, DM_BAR_TEXTURE_ORDER =
    EllesmereUI.BuildBarTextureTables(true)
-- Meter-only extra entry, second in the list: the game's own bar fill (the
-- vanilla status bar), pointed at directly so it needs no SharedMedia
-- registration; Classic WoW UI seeds it.
DM_BAR_TEXTURES["blizzard"]      = "Interface\\TargetingFrame\\UI-StatusBar"
DM_BAR_TEXTURE_NAMES["blizzard"] = "Blizzard"
table.insert(DM_BAR_TEXTURE_ORDER, 2, "blizzard")
_G._EDM_BarTextures     = DM_BAR_TEXTURES
_G._EDM_BarTextureOrder = DM_BAR_TEXTURE_ORDER
_G._EDM_BarTextureNames = DM_BAR_TEXTURE_NAMES

local function AppendDMSharedMedia()
    if not EUI.AppendSharedMediaTextures then return end
    EUI.AppendSharedMediaTextures(
        DM_BAR_TEXTURE_NAMES,
        DM_BAR_TEXTURE_ORDER,
        nil,
        DM_BAR_TEXTURES
    )
end

local function GetBarTexturePath()
    local cfg = DB()
    local key = cfg and cfg.barTexture or "none"
    return EUI.ResolveTexturePath(DM_BAR_TEXTURES, key, BAR_TEX), key
end

local function GetBreakdownBarTexturePath()
    local cfg = DB()
    local key = cfg and cfg.breakdownBarTexture
    if not key or key == "match" then
        key = cfg and cfg.barTexture or "none"
    end
    return EUI.ResolveTexturePath(DM_BAR_TEXTURES, key, BAR_TEX), key
end

-- Thin-line overlay: a hairline bar at the top/bottom edge of a StatusBar. Hooks bar.fill's color/value setters to forward to the overlay when active, instead of touching every call site.
local THIN_LINE_KEYS = { ["thin-line-top"] = "TOP", ["thin-line-bottom"] = "BOTTOM" }
local THIN_LINE_PX = 1

local function SetupThinLine(fill, edge)
    if not fill._thinLine then
        local tl = CreateFrame("StatusBar", nil, fill)
        tl:SetStatusBarTexture(BAR_TEX)
        fill._thinLine = tl
        -- A rounded window masks the new line at its next refresh (ns.DMRoundSettle).
        ns._dmRoundStale = true
        -- Hook SetStatusBarColor to forward to overlay
        local origSSBC = fill.SetStatusBarColor
        fill.SetStatusBarColor = function(self, r, g, b, a)
            if self._thinLine and self._thinLineActive then
                self._thinLine:SetStatusBarColor(r, g, b, a)
                origSSBC(self, 0, 0, 0, 0)
            else
                origSSBC(self, r, g, b, a)
            end
        end
        -- Hook SetMinMaxValues + SetValue to sync overlay. An interpolation
        -- (a row fill easing under Relaxed Animations) goes to both bars; a
        -- call without one stays the two-value call it always was.
        local origSMMV = fill.SetMinMaxValues
        fill.SetMinMaxValues = function(self, lo, hi, interp)
            if interp then origSMMV(self, lo, hi, interp) else origSMMV(self, lo, hi) end
            if self._thinLine and self._thinLineActive then
                if interp then self._thinLine:SetMinMaxValues(lo, hi, interp) else self._thinLine:SetMinMaxValues(lo, hi) end
            end
        end
        local origSV = fill.SetValue
        fill.SetValue = function(self, v, interp)
            if interp then origSV(self, v, interp) else origSV(self, v) end
            if self._thinLine and self._thinLineActive then
                if interp then self._thinLine:SetValue(v, interp) else self._thinLine:SetValue(v) end
            end
        end
    end
    local tl = fill._thinLine
    local PP = EUI and EUI.PP
    local px = THIN_LINE_PX * ((PP and PP.mult) or 1)
    tl:ClearAllPoints()
    if edge == "TOP" then
        tl:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, 0)
        tl:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, 0)
    else
        tl:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", 0, 0)
        tl:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 0)
    end
    tl:SetHeight(px)
    tl:Show()
    fill._thinLineActive = true
end

local function ClearThinLine(fill)
    if not fill._thinLineActive then return end
    fill._thinLineActive = false
    if fill._thinLine then fill._thinLine:Hide() end
    -- Thin-line mode left the fill transparent; reset to opaque so the bar is visible immediately (RefreshUI applies the real color)
    fill:SetStatusBarColor(1, 1, 1, 1)
end

local function ApplyBarTexture(fill, texPath, texKey)
    -- Blizzard Style: the user's texture as below, plus the stock bevel over
    -- it (strips on the fill, independent of the texture path). Classic WoW
    -- UI bars are plain rectangles: no strips.
    if ns.DMStyle() == "blizzard" then ns.DMApplyBlizzFill(fill) end
    local edge = THIN_LINE_KEYS[texKey]
    -- A new path can mint a new fill texture: a rounded window masks it at its
    -- next refresh (ns.DMRoundSettle). Flagged only when the path moved.
    local path = edge and BAR_TEX or texPath
    if fill._dmTexPath ~= path then
        fill._dmTexPath = path
        ns._dmRoundStale = true
    end
    if edge then
        fill:SetStatusBarTexture(BAR_TEX)
        SetupThinLine(fill, edge)
    else
        fill:SetStatusBarTexture(texPath)
        ClearThinLine(fill)
    end
end

-- Physical pixel spacing: convert user values to physical pixels (user setting = physical pixel count).
-- Snapped through PP.Scale so accumulated row offsets (stride * index) don't drift off the pixel
-- grid from float dust -- without this, a spacing of 1 can round to 0px on some rows and 2px on others.
local function PhysicalPixels(userValue)
    local PP = EUI and EUI.PP
    local mult = (PP and PP.mult) or 1
    local value = (userValue or 0) * mult
    if PP and PP.Scale then return PP.Scale(value) end
    return value
end

-- Row geometry with both terms on ONE pixel grid. barHeight and barSpacing are
-- both coordinate units, like the window width and fonts, so bars keep their
-- proportion to the window at any UI scale and a shared profile renders the
-- same relative size for everyone. Both are snapped against the same effective
-- scale: a stride between two grids drifts down the list (-((i-1) * stride)),
-- rendering a spacing of 1 as 0px on some rows and 2px on others.
-- Returns barH, barSp, stride and one physical pixel, in coordinate units.
local function RowMetrics(height, spacingCoord, es)
    local PP = EUI and EUI.PP
    if PP and PP.perfect and PP.SnapForES then
        if not es or es <= 0 then es = (UIParent and UIParent:GetEffectiveScale()) or 1 end
        local barH = PP.SnapForES(height or 18, es)
        local barSp = PP.SnapForES(spacingCoord or 2, es)
        return barH, barSp, barH + barSp, PP.perfect / es
    end
    local barH, barSp = height or 18, spacingCoord or 2
    return barH, barSp, barH + barSp, (PP and PP.mult) or 1
end
-- On ns as well: CreateDMWindow sits at Lua 5.1's 60-upvalue cap, so its call
-- sites reach the helper through ns (already one of its upvalues).
ns._RowMetrics = RowMetrics

-- Number formatting: delegates to the shared EllesmereUI_NumberFormat.lua engine
-- (breakpoint tables, the CJK wan/yi grouping tables and the
-- AbbreviateNumbers/CreateAbbreviateConfig plumbing all live there now,
-- shared with EllesmereUIDataBars' gold abbreviation). Values take the profile's
-- Number Format ("meter" value type); Force English Units keeps its K/M/B.
local _forceEnglishUnits = false

-- Re-read the saved setting: once at load (DB not ready yet -> reads false),
-- once after DB creation, and on every options toggle flip.
local function RebuildAbbrevCfg()
    _forceEnglishUnits = false
    if ns.EDM and ns.EDM.DB then
        local db = ns.EDM.DB()
        if db and db.forceEnglishUnits then _forceEnglishUnits = true end
    end
end
RebuildAbbrevCfg()
ns.RebuildNumberFormat = RebuildAbbrevCfg
-- A Number Format change repaints every window; before the DB exists there is
-- nothing to repaint.
EllesmereUI.RegisterNumberFormatCallback(function()
    if _G._EDM_DB and ns.RefreshMeter then ns.RefreshMeter() end
end)

local function AbbrevNumber(n)
    if n == nil then return "0" end
    return EllesmereUI.AbbreviateNumber(n, _forceEnglishUnits)
end

local function FormatBarValue(amt, perSec, numFmt)
    if numFmt == 0 then
        return AbbrevNumber(perSec)
    end
    if numFmt == 2 and perSec then
        return format("%s (%s)", AbbrevNumber(amt), AbbrevNumber(perSec))
    end
    if numFmt == 3 and perSec then
        return format("%s | %s", AbbrevNumber(amt), AbbrevNumber(perSec))
    end
    return AbbrevNumber(amt)
end

-- A combatant's name without its realm. The Name Format (dm.nameFormat, the
-- Left Text cog) then shapes a PLAYER's name: src is the meter row the name
-- belongs to (a player has a class, no creature id and is no Threat list pet;
-- the Pull Aggro line has no class), attacker an Enemy Damage Taken attacker
-- (AggregateEnemyPlayers: a class, neither pet nor mob); with neither, the
-- name is only stripped. Your own row (isLocalPlayer is never secret) always
-- takes your name from your unit, so it reads the same in and out of combat;
-- any other secret name (combat) cannot be split and shows whole. With no
-- Name Format set, src and attacker are never read.
local ShortName = EUI.ShortName
local function StripRealm(name, src, attacker)
    if not name then return "Unknown" end
    if Ambiguate then name = Ambiguate(name, "short") or name end
    local mode = (src or attacker) and DB().nameFormat
    if not mode then return name end
    local player
    if not src then
        local cls = attacker.class
        player = cls ~= nil and cls ~= "" and not attacker.isPet and not attacker.isMob
    else
        local own = src.isLocalPlayer
        if own ~= nil and not issecretvalue(own) and own == true then
            return ShortName(EUI.WithSurname(UnitName("player")), mode) or name
        end
        if issecretvalue(name) then return name end
        local cls = src.classFilename
        player = cls ~= nil and cls ~= "" and src.sourceCreatureID == nil and not src.threatPet
    end
    if not player then return name end
    return ShortName(name, mode)
end

local IsSecret = EUI.IsSecret

-- Is this bar the local player's? isLocalPlayer is documented NeverSecret, so
-- the read is legal mid-combat -- but a doc being wrong must degrade to "not
-- own" (the row stays blocked, today's behavior), never to a thrown compare.
local function IsOwnRow(src)
    local own = src and src.isLocalPlayer
    if own == nil or IsSecret(own) then return false end
    return own == true
end
-- On ns as well: CreateDMWindow sits at Lua 5.1's 60-upvalue cap, so it
-- re-reads both helpers through ns (already one of its upvalues) instead of
-- spending two upvalues of its own.
ns._IsSecret, ns._IsOwnRow = IsSecret, IsOwnRow

-- Resolve a group member's row to a PLAIN guid. Field truth (three debug
-- rounds): in combat the row's `name` and `sourceGUID` are SECRET (the
-- header only renders the name because engine sinks accept secrets) while
-- `classFilename` + `specIconID` are NeverSecret -- and OUT of combat the
-- whole source list reads plain. Group TOKEN reads (UnitGUID/name) stay
-- plain even in combat, but they cannot be JOINED to a row through a secret
-- name. So the bridge is CLASS+SPECICON: out of combat the session's own
-- sources are snapshotted into key "CLASS:specIconID" -> guid (a duplicate
-- key banks FALSE = ambiguous, honest block for e.g. two same-spec
-- players), and the in-combat resolver joins the row's two NeverSecret
-- fields against that snapshot. Guids never change for a player, so
-- pre-combat snapshots stay correct all fight; sources first seen only
-- mid-combat resolve after it ends.
local _srcKeyGuid = {}
-- The group-row resolve channel runs in DUNGEONS ONLY (user rule). Raids
-- mostly ambiguous-block anyway (duplicate specs collapse the class:spec
-- key), while the Overall harvest walk and its session fetch scale with
-- source count; outside instanced parties there is no group audience worth
-- the fetches. Own-row breakdowns and death recaps are separate lanes and
-- keep working everywhere (every caller checks IsOwnRow first).
local function AllyResolveZone()
    local _, instType = IsInInstance()
    return instType == "party"
end
local function SnapshotSourceKeys()
    if not AllyResolveZone() then return end
    -- Declassification LAGS regen (field-confirmed: a post-combat snapshot
    -- banked only the own row): while the Combat addon-restriction is still
    -- active the source list reads partially secret. Skip WITHOUT wiping so
    -- the previous good snapshot survives the lag window; the
    -- ADDON_RESTRICTION_STATE_CHANGED lift edge re-runs this at the exact
    -- declassified moment (the probe reads false during that dispatch by
    -- documented design).
    if C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive
       and Enum.AddOnRestrictionType
       and C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat) then
        return
    end
    -- ADDITIVE, never wiped here: guids are valid for the whole run, and the
    -- Current session ROLLS after each pull -- a refresh against the fresh
    -- (empty) session must not empty the map ("worked once then never
    -- again" was exactly that). The roster branch owns the wipe; Overall is
    -- harvested because it stays populated for the entire run.
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType) then return end
    local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType,
        Enum.DamageMeterSessionType.Overall, Enum.DamageMeterType.DamageDone)
    if not ok or not s or not s.combatSources then return end
    for _, src in ipairs(s.combatSources) do
        local g, cls, ic = src.sourceGUID, src.classFilename, src.specIconID
        if g and cls and ic
           and not (IsSecret(g) or IsSecret(cls) or IsSecret(ic))
           and type(cls) == "string" and type(ic) == "number" then
            local key = cls .. ":" .. ic
            if _srcKeyGuid[key] ~= nil and _srcKeyGuid[key] ~= g then
                _srcKeyGuid[key] = false   -- two sources share the key: ambiguous
            else
                _srcKeyGuid[key] = g
            end
        end
    end
end
ns._SnapshotSourceKeys = SnapshotSourceKeys
local function ResolveGroupGUID(src)
    if not src then return nil end
    if not AllyResolveZone() then return nil end
    -- Out of combat the callers' row guids are plain and the gates never
    -- fire, so a resolve call here is a cheap chance to refresh the
    -- snapshot instead (one session fetch at hover edge cadence).
    if not InCombatLockdown() then SnapshotSourceKeys() end
    local cls, ic = src.classFilename, src.specIconID
    if not cls or not ic or IsSecret(cls) or IsSecret(ic) then return nil end
    if type(cls) ~= "string" or type(ic) ~= "number" then return nil end
    local g = _srcKeyGuid[cls .. ":" .. ic]
    if g == false then return nil end
    return g
end
ns._ResolveGroupGUID = ResolveGroupGUID

local function FormatTimer(seconds)
    if not seconds or (issecretvalue and issecretvalue(seconds)) then return "0:00" end
    return format("%d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
end

-- Keeps a listed death's time for the passes that cannot read it: the game's own while
-- it reads plain (you are dead or out of combat), else the clock at the row's first
-- appearance. Only for a list of the Current view: a past segment viewed during the next
-- pull is secret too, and its deaths must not borrow this pull's clock. Published on ns:
-- CreateDMWindow sits at the 60-upvalue cap and already holds ns.
function ns._DMNoteDeath(src)
    local rid, t = src.deathRecapID, src.deathTimeSeconds
    if not rid or (issecretvalue and issecretvalue(rid)) or rid <= 0 then return end
    if t ~= nil and not (issecretvalue and issecretvalue(t)) then
        _deathStamps[rid] = t
    elseif not _deathStamps[rid] and (_inCombat or _needsFinalRefresh) then
        local now = GetCurrentViewDuration()
        -- 0 = no live duration yet; leave unstamped so a later refresh can.
        if now and now > 0 then _deathStamps[rid] = now end
    end
end

-- Deaths row time text. Plain deathTimeSeconds wins; a secret one (in combat)
-- falls back to the time kept by ns._DMNoteDeath.
function ns._DeathTimeText(src)
    local t = src.deathTimeSeconds
    if t ~= nil and not (issecretvalue and issecretvalue(t)) then
        return FormatTimer(t)
    end
    local rid = src.deathRecapID
    if not rid or (issecretvalue and issecretvalue(rid)) then return "0:00" end
    return FormatTimer(_deathStamps[rid])
end

-- A hidden window never paints, but a Deaths row's in-combat time is stamped on first
-- sight and the feign cache only drops a GUID it sees at 0 HP: a hidden Deaths window
-- keeps both moving without a paint, so it reads right the moment it shows. On ns:
-- CreateDMWindow sits at the 60-upvalue cap.
function ns._DMHiddenDeathsPass(w, session, feignCacheCleaned)
    if not (_inCombat or _needsFinalRefresh) or w.curDMType ~= Enum.DamageMeterType.Deaths then return end
    if not feignCacheCleaned then CleanupFeignCache() end
    -- Only the live Current view stamps (see ns._DMNoteDeath)
    if w.curSessionID or w.curSession ~= Enum.DamageMeterSessionType.Current then return end
    -- A window switched onto this view while the ticks were off (combat-start auto-Current)
    if not _sharedTicker then StartSharedTicker() end
    if session == nil then
        session = C_DamageMeter and C_DamageMeter.GetCombatSessionFromType
            and C_DamageMeter.GetCombatSessionFromType(Enum.DamageMeterSessionType.Current, Enum.DamageMeterType.Deaths)
    end
    local srcs = session and session.combatSources
    if not srcs then return end
    for i = 1, #srcs do ns._DMNoteDeath(srcs[i]) end
end

local function FormatTimerDecimal(seconds)
    if not seconds or (issecretvalue and issecretvalue(seconds)) then return "0:00.0" end
    return format("%d:%02d.%d", math.floor(seconds / 60), math.floor(seconds % 60),
        math.floor((seconds * 10) % 10))
end

local function GetBreakdownDuration(session, sessionID)
    if sessionID then
        if C_DamageMeter and C_DamageMeter.GetAvailableCombatSessions then
            local sess = C_DamageMeter.GetAvailableCombatSessions()
            if sess then
                for _, s in ipairs(sess) do
                    if s.sessionID == sessionID and type(s.durationSeconds) == "number" and not (issecretvalue and issecretvalue(s.durationSeconds)) then
                        return s.durationSeconds
                    end
                end
            end
        end
    elseif session == Enum.DamageMeterSessionType.Current then
        return GetCurrentViewDuration()
    elseif C_DamageMeter and C_DamageMeter.GetSessionDurationSeconds then
        local d = C_DamageMeter.GetSessionDurationSeconds(session)
        if type(d) == "number" and not (issecretvalue and issecretvalue(d)) then return d end
    end
end

local function AmountPerSecond(total, duration)
    if type(total) ~= "number" or not duration or duration <= 0 then return nil end
    return total / duration
end

-- Class icon sprite system
local CLASS_ICON_SPRITE_BASE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\class-full\\"
local CLASS_ICON_SPRITE_TEX = {}
local CLASS_SPRITE_COORDS = EllesmereUI.CLASS_ICON_SPRITE_COORDS

local ICON_STYLE_VALUES = {
    none     = "None",
    spec     = "Default Spec Icons",
    blizzard = "Blizzard",
    modern   = "Modern",
    pixel    = "Pixel",
    pixelsComic = "Comic",
    glyph    = "Glyph",
    arcade   = "Arcade",
    legend   = "Legend",
    midnight = "Midnight",
    runic    = "Runic",
}
local ICON_STYLE_ORDER = {
    "none", "spec", "---", "blizzard", "modern", "pixel", "pixelsComic", "glyph",
    "arcade", "legend", "midnight", "runic",
}
-- One sheet path per theme in the list, built once: none, spec, the divider
-- and blizzard draw without one.
for _, style in ipairs(ICON_STYLE_ORDER) do
    if ICON_STYLE_VALUES[style] and style ~= "none" and style ~= "spec" and style ~= "blizzard" then
        CLASS_ICON_SPRITE_TEX[style] = CLASS_ICON_SPRITE_BASE .. style .. ".tga"
    end
end
_G._EDM_IconStyleValues = ICON_STYLE_VALUES
_G._EDM_IconStyleOrder  = ICON_STYLE_ORDER

local function ZoomCoords(u1, u2, v1, v2, z)
    local du = (u2 - u1) * z
    local dv = (v2 - v1) * z
    return u1 + du, u2 - du, v1 + dv, v2 - dv
end

local function ResolveIcon(src, iconTex, barH)
    local cfg = DB()
    local style = cfg.iconStyle or "spec"
    local zoom = cfg.classIconZoom or 0.07
    if style == "none" then iconTex:Hide(); return 0 end

    local classFile = src.classFilename
    if not classFile or (issecretvalue and issecretvalue(classFile)) or classFile == "" then iconTex:Hide(); return 0 end

    -- A Threat list's pet row (WoW Forever) shows the pet icon in every style, not its owner's class.
    if src.threatPet and type(src.specIconID) == "number" then
        iconTex:SetTexture(src.specIconID)
        iconTex:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
    elseif style == "spec" then
        -- Retail (12.1.7) keeps specIconID secret in combat: as Blizzard's own meter does, the
        -- secret goes straight to SetTexture (allowed tainted). WoW Forever hides it for good
        -- (always secret since 1.60.1): the class icon below stands in there.
        local specIcon = src.specIconID
        local secret = specIcon ~= nil and IsSecret(specIcon)
        if (secret and not EllesmereUI.IS_FOREVER)
            or (specIcon and not secret and type(specIcon) == "number" and specIcon ~= 0) then
            iconTex:SetTexture(specIcon)
            iconTex:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
            iconTex:SetSize(barH, barH)
            iconTex:SetDesaturated(false)
            iconTex:SetVertexColor(1, 1, 1, 1)
            iconTex:Show()
            return barH
        end
        iconTex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
        if coords then
            iconTex:SetTexCoord(ZoomCoords(coords[1], coords[2], coords[3], coords[4], zoom))
        else
            iconTex:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
        end
    elseif style == "blizzard" then
        iconTex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
        if coords then
            iconTex:SetTexCoord(ZoomCoords(coords[1], coords[2], coords[3], coords[4], zoom))
        else
            iconTex:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
        end
    else
        local coords = CLASS_SPRITE_COORDS[classFile]
        if coords then
            iconTex:SetTexture(CLASS_ICON_SPRITE_TEX[style] or (CLASS_ICON_SPRITE_BASE .. style .. ".tga"))
            local zoom = cfg.spriteIconZoom or 0
            if zoom ~= 0 then iconTex:SetTexCoord(ZoomCoords(coords[1], coords[2], coords[3], coords[4], zoom))
            else iconTex:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) end
        else
            iconTex:Hide(); return 0
        end
    end
    iconTex:SetSize(barH, barH)
    iconTex:SetDesaturated(false)
    iconTex:SetVertexColor(1, 1, 1, 1)
    iconTex:Show()
    return barH
end

-- Enemy Damage Taken: one enemy's attackers as rows { name, class, specIcon,
-- total, amountPerSecond, isPet, isMob }, largest first. They are written into
-- the caller's own list `rows`, whose row tables are reused by index, and the
-- call returns rows and their count, or nil. The engine lists one entry per
-- attacker, largest first. Out of combat, entries that share a name are summed
-- and sorted again. Mid-combat the names and amounts are secret, so Lua can
-- neither key a table by them nor add them up: the entries pass through in the
-- engine's order and reach the screen only through the text and bar setters.
-- The class and spec icon never read secret, which keeps the icon and color.
local _enemyByName = {}
local function AggregateEnemyPlayers(srcData, duration, rows)
    local spells = srcData and srcData.combatSpells
    local count = spells and #spells or 0
    if count == 0 then return nil end
    local secret = false
    for i = 1, count do
        local spell = spells[i]
        local det = spell.combatSpellDetails
        if IsSecret(spell.totalAmount) or (det and IsSecret(det.unitName)) then
            secret = true
            break
        end
    end
    local n = 0
    for i = 1, count do
        local spell = spells[i]
        local det = spell.combatSpellDetails
        local name = det and det.unitName
        if name ~= nil then
            local p = not secret and _enemyByName[name]
            if p then
                p.total = p.total + (spell.totalAmount or 0)
            else
                n = n + 1
                p = rows[n]
                if not p then p = {}; rows[n] = p end
                local cls, icon, pet, mob = det.unitClassFilename, det.specIconID, det.isPet, det.isMob
                p.name = name
                p.class = not IsSecret(cls) and cls or nil
                p.specIcon = not IsSecret(icon) and icon or nil
                -- The Name Format leaves a pet's or a mob's name whole
                -- (StripRealm); a flag that cannot be read counts as set.
                p.isPet, p.isMob = IsSecret(pet) or pet, IsSecret(mob) or mob
                p.total = spell.totalAmount or 0
                p.amountPerSecond = spell.amountPerSecond
                if not secret then _enemyByName[name] = p end
            end
        end
    end
    wipe(_enemyByName)
    if n == 0 then return nil end
    if not secret then
        for i = 1, n do
            local p = rows[i]
            p.amountPerSecond = AmountPerSecond(p.total, duration)
        end
        -- Largest first; an insertion sort, since only the first n rows are live.
        for i = 2, n do
            local p, j = rows[i], i - 1
            while j >= 1 and rows[j].total < p.total do
                rows[j + 1] = rows[j]
                j = j - 1
            end
            rows[j + 1] = p
        end
    end
    return rows, n
end

-- Damage Done targets: cross-reference EnemyDamageTaken to build a complete map of ALL players'
-- damage per enemy in one pass. First hover builds it; later hovers are instant cache lookups. _targetsCache
-- (declared with the event state above) is wiped on DAMAGE_METER_RESET and when combat starts or ends. A session
-- update marks it stale: rebuilt at the next read, but only once the group is out of combat (a dead player's open
-- breakdown reads it at every update of a fight still going on).
local function BuildAllPlayerTargets(session, sessionID)

    local cacheKey = tostring(session) .. "|" .. tostring(sessionID)
    if _targetsCache.key == cacheKey and (not _targetsCache.stale or IsGroupInCombat()) then
        return _targetsCache.map
    end

    if not C_DamageMeter then return nil end
    _targetsCache.stale = nil

    local enemySession
    if sessionID and C_DamageMeter.GetCombatSessionFromID then
        local ok, s = pcall(C_DamageMeter.GetCombatSessionFromID, sessionID, Enum.DamageMeterType.EnemyDamageTaken)
        if ok then enemySession = s end
    elseif C_DamageMeter.GetCombatSessionFromType then
        local ok, s = pcall(C_DamageMeter.GetCombatSessionFromType, session, Enum.DamageMeterType.EnemyDamageTaken)
        if ok then enemySession = s end
    end
    if not enemySession or not enemySession.combatSources or #enemySession.combatSources == 0 then
        _targetsCache.key = cacheKey; _targetsCache.map = nil

        return nil
    end

    -- Build per-player target totals keyed by unitName; enemy key is creatureID (numeric, never secret) to avoid secret table keys
    local enemyNames = {}  -- creatureID -> display name
    local byPlayer = {}    -- unitName -> { [creatureID] = totalDamage }
    for ei = 1, #enemySession.combatSources do
        local enemy = enemySession.combatSources[ei]
        local rawCID = enemy.sourceCreatureID
        local eKey = (rawCID and not (issecretvalue and issecretvalue(rawCID))) and rawCID or ei
        enemyNames[eKey] = enemy.name
        local srcData
        if sessionID and C_DamageMeter.GetCombatSessionSourceFromID then
            local ok, sd = pcall(C_DamageMeter.GetCombatSessionSourceFromID, sessionID, Enum.DamageMeterType.EnemyDamageTaken, enemy.sourceGUID, enemy.sourceCreatureID)
            if ok then srcData = sd end
        elseif C_DamageMeter.GetCombatSessionSourceFromType then
            local ok, sd = pcall(C_DamageMeter.GetCombatSessionSourceFromType, session, Enum.DamageMeterType.EnemyDamageTaken, enemy.sourceGUID, enemy.sourceCreatureID)
            if ok then srcData = sd end
        end
        if srcData and srcData.combatSpells then
            for _, spell in ipairs(srcData.combatSpells) do
                local det = spell.combatSpellDetails
                if det and det.unitName and not (issecretvalue and issecretvalue(det.unitName)) then
                    local pName = det.unitName
                    local ok, amt = pcall(function() return spell.totalAmount end)
                    local amount = (ok and amt) or 0
                    if amount > 0 then
                        local pt = byPlayer[pName]
                        if not pt then pt = {}; byPlayer[pName] = pt end
                        pt[eKey] = (pt[eKey] or 0) + amount
                    end
                end
            end
        end
    end

    -- Convert each player's enemy map to a sorted array
    local duration = GetBreakdownDuration(session, sessionID)
    local map = {}
    for pName, enemies in pairs(byPlayer) do
        local list = {}
        for eKey, total in pairs(enemies) do
            list[#list + 1] = { name = enemyNames[eKey], total = total, amountPerSecond = AmountPerSecond(total, duration) }
        end
        table.sort(list, function(a, b) return a.total > b.total end)
        map[pName] = list
    end

    _targetsCache.key = cacheKey; _targetsCache.map = map

    return map
end

local function BuildPlayerTargets(playerName, session, sessionID, maxTargets)

    if not playerName then return nil end
    if issecretvalue and issecretvalue(playerName) then return nil end
    if playerName == "" then return nil end

    local map = BuildAllPlayerTargets(session, sessionID)
    if not map then return nil end

    local list = map[playerName]
    if not list or #list == 0 then return nil end

    if #list > maxTargets then
        local trimmed = {}
        for i = 1, maxTargets do trimmed[i] = list[i] end

        return trimmed
    end

    return list
end

-- Pet spells read "Spell (Pet)" as in Blizzard's meter. A secret pet name
-- (combat) can't be told from the empty one, so it keeps the plain spell name;
-- the format is handed plain strings only (the spell name tested too).
local function SpellEntryLabel(spellName, creatureName)
    if not spellName then return creatureName end
    local pet = EUI.PlainString(creatureName)
    if pet and not IsSecret(spellName) and DAMAGE_METER_SPELL_ENTRY_CREATURE then
        return DAMAGE_METER_SPELL_ENTRY_CREATURE:format(spellName, pet)
    end
    return spellName
end
I.SpellEntryLabel = SpellEntryLabel
-- On ns as well: CreateDMWindow sits at the 60-upvalue cap and already holds ns.
ns._SpellEntryLabel = SpellEntryLabel

I._srcKeyGuid, I.AbbrevNumber = _srcKeyGuid, AbbrevNumber
I.AggregateEnemyPlayers, I.AppendDMSharedMedia = AggregateEnemyPlayers, AppendDMSharedMedia
I.ApplyBarTexture, I.BuildPlayerTargets = ApplyBarTexture, BuildPlayerTargets
I.FormatBarValue, I.FormatTimer = FormatBarValue, FormatTimer
I.FormatTimerDecimal, I.GetAccentRGB = FormatTimerDecimal, GetAccentRGB
I.GetBarTexturePath = GetBarTexturePath
I.GetBreakdownBarTexturePath = GetBreakdownBarTexturePath
I.GetBreakdownDuration, I.IsOwnRow, I.IsSecret = GetBreakdownDuration, IsOwnRow, IsSecret
I.PhysicalPixels, I.ResolveGroupGUID = PhysicalPixels, ResolveGroupGUID
I.ResolveIcon, I.SetDMFont, I.SnapshotSourceKeys = ResolveIcon, SetDMFont, SnapshotSourceKeys
I.StripRealm = StripRealm
I.broken = false
