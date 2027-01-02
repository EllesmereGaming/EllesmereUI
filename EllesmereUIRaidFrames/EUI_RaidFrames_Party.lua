if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_Party.lua
--
--  The party container, the party header, the party settings proxy and the
--  indicator auto-resize.
--  Reads the earlier Raid Frames files through ns and ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EllesmereUIRaidFrames.lua or an earlier Raid Frames file failed to load.
if not I or I.broken then return end
I.broken = true

local pairs        = pairs
local ipairs       = ipairs
local wipe         = wipe
local type         = type
local UnitClass             = UnitClass
local IsInGroup             = IsInGroup
local InCombatLockdown      = InCombatLockdown
local GetNumGroupMembers    = GetNumGroupMembers
local CreateFrame           = CreateFrame

local GetFFD, PixelSnap, UpdateButton = I.GetFFD, I.PixelSnap, I.UpdateButton
local UpdateReadyCheck, UpdateDistance = I.UpdateReadyCheck, I.UpdateDistance

local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end
local containerFrame
I.containerFrameSetters[#I.containerFrameSetters + 1] = function(v) containerFrame = v end

-------------------------------------------------------------------------------
--  Unlock mode registration
-------------------------------------------------------------------------------
-- Party container frame (placeholder for unlock mode positioning)
ns._partyContainerFrame = CreateFrame("Frame", nil, UIParent)
ns._partyContainerFrame:SetSize(125, 308)
-- File-scope creation: ns._ResolveFrameStrata is not defined yet here. The
-- saved strata lands via OnEnable's ApplyFrameStrata call every login.
ns._partyContainerFrame:SetFrameStrata("LOW")
ns._partyContainerFrame:Hide()

-------------------------------------------------------------------------------
--  Party frames: real SecureGroupHeader (5 buttons, reuses all raid rendering)
--  Minimal infrastructure -- StyleButton, UpdateButton, etc.
--  are the same functions used by raid buttons. Party buttons just get
--  party-specific sizing via ReloadPartyFrames.
-------------------------------------------------------------------------------
ns._partyAllButtons    = {}
ns._partyUnitToButton  = {}
ns._partyHeader        = nil
ns._partyFramesVisible = false

-------------------------------------------------------------------------------
--  Party settings proxy
--  Per-section sync: partySyncSections[sectionKey] = true (synced) or false
--  (custom). Party buttons read "party_<key>" only for keys whose section
--  is unsynced. Falls through to raid value otherwise.
--  ALL tables/functions stored on ns.
-------------------------------------------------------------------------------
ns._PARTY_KEY_SECTION = {}

ns._PARTY_SECTION_ORDER = {
    "healthBar", "absorbs", "powerBar", "textDisplay", "indicators", "dispels", "topNameBar",
    "rangeTooltip",
}
ns._PARTY_SECTION_LABELS = {
    healthBar     = "Health Bar",
    absorbs       = "Absorbs",
    powerBar      = "Power Bar",
    textDisplay   = "Text Display",
    indicators    = "Indicators",
    dispels       = "Dispels",
    topNameBar    = "Top Name Bar",
    rangeTooltip  = "Range & Tooltip",
}

do
    local map = {
        healthBar = {
            "healthBarTexture", "healthBarOpacity", "healthColorMode",
            "customFillColor", "dynamicColor100", "dynamicColor50", "dynamicColor0", "dynamicLow", "dynamicHigh",
            "healthGradientEnabled", "healthGradientDir", "healthGradientColor", "healthGradientEndMode",
            "bgGradientEnabled", "bgGradientDir", "bgGradientColor", "bgGradientEndMode",
            "customBgColor", "bgClassColored", "bgDarkness", "smoothBars",
            "healPrediction", "healPredictionPets", "healPredOpacity", "healPredColor",
            "healthVerticalFill", "healthInvertFill",
            "textureBg",
            -- Drawn as "Threat Borders" (and its cog) on the Health Bar row, so they file here.
            "threatBorderSize", "threatCustomBorder",
        },
        absorbs = {
            "absorbStyle", "absorbOpacity", "absorbColor", "absorbEdgeMode", "showOvershield",
            "overshieldMode", "absorbGlowLine",
            "absorbBarEnabled", "absorbBarPosition", "absorbBarHeight", "absorbBarColor",
            "absorbBarGrowDir",
            "healAbsorbBarPosition", "healAbsorbBarHeight", "healAbsorbBarColor",
            "healAbsorbBarGrowDir",
            "healAbsorbStyle", "healAbsorbOpacity", "healAbsorbColor", "healAbsorbEdgeMode",
            "healAbsorbBgOpacity", "healAbsorbOverDispel",
            "maxHealthStyle", "maxHealthOpacity", "maxHealthColor", "maxHealthBgOpacity",
        },
        powerBar = {
            "showPowerBar", "powerHeight", "powerBgDarkness", "powerBgColor", "powerBgPowerColored",
            "powerBorderStyle", "powerBorderMatchFrame", "powerBorderMatchColor", "powerBorderSize", "powerBorderColor", "powerBorderAlpha",
            "powerShowForHealer", "powerShowForTank", "powerShowForDPS", "smoothPowerBars",
            "powerUniformAnchors", "extendHealthBehindPower",
            "powerGradientEnabled", "powerGradientDir", "powerGradientColor",
        },
        textDisplay = {
            "nameSize", "nameMaxLength", "nameFormat", "nameColorMode", "nameCustomColor",
            "namePosition", "nameOffsetX", "nameOffsetY",
            "levelTextSize", "levelTextPosition", "levelTextOffsetX", "levelTextOffsetY",
            "healthTextMode", "healthTextColorMode", "healthTextCustomColor",
            "healthTextSize", "healthTextPosition", "healthTextOffsetX", "healthTextOffsetY",
            "healAbsorbTextMode", "healAbsorbTextColorMode", "healAbsorbTextCustomColor",
            "healAbsorbTextSize", "healAbsorbTextPosition", "healAbsorbTextOffsetX", "healAbsorbTextOffsetY",
            "powerTextMode", "powerTextColorMode", "powerTextCustomColor",
            "powerTextSize", "powerTextPosition", "powerTextOffsetX", "powerTextOffsetY",
            "nameTextAboveIcons",
            -- Plus the second Health Text and the Custom texts (ns.RF_TEXT_NEW_KEYS).
        },
        indicators = {
            "roleIconStyle", "roleIconSize", "roleIconPosition", "roleIconOffsetX", "roleIconOffsetY", "roleIconHideInCombat",
            "roleIconBehindBorder", "roleText",
            "roleTextTankColor", "roleTextHealerColor", "roleTextDPSColor",
            "showRoleForTank", "showRoleForHealer", "showRoleForDPS",
            "showRaidMarker", "raidMarkerSize", "raidMarkerPosition", "raidMarkerOffsetX", "raidMarkerOffsetY",
            "showPingMarker", "pingMarkerSize", "pingMarkerPosition", "pingMarkerOffsetX", "pingMarkerOffsetY",
            "showMissingBuffs", "missingBuffsSize", "missingBuffsPosition", "missingBuffsOffsetX", "missingBuffsOffsetY",
            "missingBuffsFort", "missingBuffsMark", "missingBuffsIntellect", "missingBuffsSpirit", "missingBuffsThorns",
            "missingBuffsSalvation", "missingBuffsBlessing",
            "missingBuffsThornsTank", "missingBuffsBlessingTank", "missingBuffsBlessingHealer", "missingBuffsBlessingDPS",
            "missingBuffsBlessingExTank", "missingBuffsBlessingExHealer", "missingBuffsBlessingExDPS",
            "missingBuffsGlowType", "missingBuffsGlowColorMode", "missingBuffsGlowR", "missingBuffsGlowG", "missingBuffsGlowB",
            "missingBuffsGlowLines", "missingBuffsGlowThickness", "missingBuffsGlowSpeed", "missingBuffsGlowBackground",
            "missingBuffsGlowBackgroundR", "missingBuffsGlowBackgroundG", "missingBuffsGlowBackgroundB",
            "showReadyCheck", "showSummonPending", "showIncomingRez", "showInOtherPhase", "showInOtherParty",
            "readyCheckSize", "readyCheckPosition", "readyCheckOffsetX", "readyCheckOffsetY",
            "statusTextPosition", "statusTextOffsetX", "statusTextOffsetY", "statusTextSize", "statusTextColor",
            "statusShowAFK",
            "showLeaderIcon", "showLeaderIconInCombat", "leaderIconPosition", "leaderIconSize", "leaderIconOffsetX", "leaderIconOffsetY",
            "leaderIconRoleSpot",
            "showCombatIndicator", "combatIndicatorStyle", "combatIndicatorColor", "combatIndicatorCustomColor",
            "combatIndicatorSize", "combatIndicatorPosition", "combatIndicatorOffsetX", "combatIndicatorOffsetY",
            "borderSize", "borderColor", "borderAlpha", "borderTexture",
            "borderBehind", "borderTextureOffset", "borderTextureOffsetY",
            "borderTextureShiftX", "borderTextureShiftY", "cornerRadius", "cornerMask",
            "hoverBorderEnabled", "hoverBorderSize", "hoverBorderColor", "hoverBorderAlpha",
            "targetBorderEnabled", "targetBorderSize", "targetBorderColor", "targetBorderAlpha",
            -- Exact-size companions (see ns._PARTY_PX_SIBLING): same section as their siblings.
            "borderSizePx", "hoverBorderSizePx", "targetBorderSizePx",
        },
        -- Must list every key the DISPELS section of the options page draws:
        -- the party tab's blocking overlay is sized from that section's y-range,
        -- so a control there is editable whenever "dispels" is unsynced. A key
        -- filed under another section (or missing) is still editable but writes
        -- the shared raid value.
        dispels = {
            "dispelBorderSize", "dispelOverlay", "dispelOverlayOpacity", "dispelShowAll",
            "showDispelIcons", "dispelIconPosition", "dispelIconOffsetX", "dispelIconOffsetY", "dispelIconSize",
            "dispelColorMagic", "dispelColorCurse", "dispelColorDisease",
            "dispelColorPoison", "dispelColorBleed",
            "dispelIconBorderSize", "dispelOverlayPosition", "dispelCustomBorder",
            "dispelClockBorder", "dispelClockExtraBorder",
            "dispellableDebuffLocation", "dispellableDebuffGrowDirection",
            "dispellableDebuffOffsetX", "dispellableDebuffOffsetY", "dispellableDebuffSize",
        },
        topNameBar = {
            "topNameBarEnabled", "topNameBarHeight",
            "topNameBarDivider", "topNameBarDividerMatchColor",
            "topNameBarBgColor", "topNameBarBgOpacity",
            "topNameBarTextSize", "topNameBarTextColorMode", "topNameBarTextColor",
            "topNameBarTextOffsetX", "topNameBarTextOffsetY", "topNameBarTextAlign",
            "topNameBarBottom",
            -- Attach Role Icons and its cog are drawn in this section.
            "roleIconOnNameBar", "roleNameBarPosition", "roleNameBarOffsetX", "roleNameBarOffsetY",
        },
        rangeTooltip = {
            "oorAlpha", "showTooltip", "tooltipMode", "frameStrata",
        },
    }
    for section, keys in pairs(map) do
        for _, k in ipairs(keys) do
            ns._PARTY_KEY_SECTION[k] = section
        end
    end
    for _, k in ipairs(ns.RF_TEXT_NEW_KEYS) do ns._PARTY_KEY_SECTION[k] = "textDisplay" end
end

-- A border's exact-size companion ("<key>Px", read through EllesmereUI.BorderPx)
-- is ONE setting with its legacy sibling: wherever the party reads a stored
-- party_<sibling>, the companion resolves ONLY to party_<companion> (nil
-- included), never through to the raid companion. Applied by the proxy
-- __index, the materializer and the ReloadPartyFrames temp-swap. The Blizzard
-- Glow Line pairs with Absorb Style the same way: unset, it follows the style
-- it is read with, so a party that keeps its own style never takes the raid's.
ns._PARTY_PX_SIBLING = {
    borderSizePx       = "borderSize",
    hoverBorderSizePx  = "hoverBorderSize",
    targetBorderSizePx = "targetBorderSize",
    absorbGlowLine     = "absorbStyle",
}

ns._IsPartySectionCustom = function(section)
    if not db or not db.profile then return false end
    local ss = db.profile.partySyncSections
    if not ss then return false end
    return ss[section] == false
end

-- Party inherits raid strata unless its Extras section is unsynced.
function ns._ResolveFrameStrata(isParty)
    local strata
    if isParty and ns._IsPartySectionCustom("rangeTooltip") then
        strata = db.profile.party_frameStrata
    end
    strata = strata or db.profile.frameStrata or "LOW"
    if strata ~= "BACKGROUND" and strata ~= "LOW" and strata ~= "MEDIUM"
        and strata ~= "HIGH" and strata ~= "DIALOG" then
        strata = "LOW"
    end
    return strata
end

function ns.ApplyFrameStrata()
    if not db or not db.profile then return false end
    if InCombatLockdown() then
        ns._frameStrataDirty = true
        return false
    end

    ns._frameStrataDirty = nil
    local raidStrata = ns._ResolveFrameStrata(false)
    local partyStrata = ns._ResolveFrameStrata(true)
    local changed = false

    if containerFrame and containerFrame:GetFrameStrata() ~= raidStrata then
        containerFrame:SetFrameStrata(raidStrata)
        changed = true
    end
    if ns._partyContainerFrame and ns._partyContainerFrame:GetFrameStrata() ~= partyStrata then
        ns._partyContainerFrame:SetFrameStrata(partyStrata)
        changed = true
    end
    if changed and ns._RefreshPreviewMouseBlockStrata then
        ns._RefreshPreviewMouseBlockStrata()
    end

    return changed
end

-- The Absorbs section was split out of Health Bar: profiles saved before the
-- split carry no "absorbs" sync state, so they inherit the Health Bar state
-- that governed those settings at the time. Idempotent (only fills a nil key)
-- and runs on every enable/profile swap, so imported profiles are covered too.
ns._NormalizePartySyncSections = function()
    if not (db and db.profile) then return end
    local ss = db.profile.partySyncSections
    if ss and ss.absorbs == nil and ss.healthBar == false then
        ss.absorbs = false
    end
    -- Enable/profile-swap chokepoint: recompute the proxy fast modes against
    -- the (possibly new) profile table and section state.
    if ns._RefreshProxyModes then ns._RefreshProxyModes() end
end

ns._partyProxy = setmetatable({}, {
    __index = function(_, key)
        local section = ns._PARTY_KEY_SECTION[key]
        if section and db and db.profile and ns._IsPartySectionCustom(section) then
            local sib = ns._PARTY_PX_SIBLING[key]
            if sib and rawget(db.profile, "party_" .. sib) ~= nil then
                return rawget(db.profile, "party_" .. key)
            end
            local pv = rawget(db.profile, "party_" .. key)
            if pv ~= nil then return pv end
        end
        -- Raid-only border color mode and gradient settings always fall through to Raid.
        return db and db.profile and db.profile[key]
    end,
})

-------------------------------------------------------------------------------
--  Auto-resize indicators: scale all indicator sizes/offsets proportionally
--  when a custom raid size tier is active.  Uses a metatable proxy so
--  rendering functions read scaled values transparently.
-------------------------------------------------------------------------------
ns._indicatorScale = 1
-- Separate scale for party frames (party + raid never display together, but the
-- single global was a conflict trap). Computed by ns._UpdatePartyIndicatorScale.
ns._partyIndicatorScale = 1
-- Buff Manager scales: identical formulas but NOT gated on the Auto Resize
-- toggles -- BM indicators always track frame size (raid tier / party size).
ns._bmScale = 1
ns._partyBmScale = 1
-- Extra Frames duplicates: scale ratio from the Extra Width/Height offsets, relative to
-- the size the real raid frames currently render at. ALWAYS on (not gated by Auto
-- Resize): a custom-sized duplicate scales its texts, indicators, auras and BM buffs to
-- match. Composes with the raid tier scales -- the extra proxy chains through
-- ns._scaledProfile, and the BM scale multiplies ns._bmScale. Both set by XF.Layout.
ns._xfExtraRatio = 1
ns._xfBmScale = 1

local INDICATOR_SCALE_KEYS = {}
for _, k in ipairs({
    -- Font sizes
    "nameSize", "healthTextSize", "healAbsorbTextSize", "statusTextSize", "powerTextSize", "levelTextSize",
    "debuffStacksTextSize", "debuffDurTextSize", "defDurTextSize",
    -- Icon sizes
    "roleIconSize", "leaderIconSize", "raidMarkerSize", "combatIndicatorSize", "pingMarkerSize",
    "missingBuffsSize",
    "debuffSize", "defSize", "dispellableDebuffSize",
    -- Offsets
    "nameOffsetX", "nameOffsetY",
    "healthTextOffsetX", "healthTextOffsetY",
    "healAbsorbTextOffsetX", "healAbsorbTextOffsetY",
    "powerTextOffsetX", "powerTextOffsetY",
    "levelTextOffsetX", "levelTextOffsetY",
    "statusTextOffsetX", "statusTextOffsetY",
    "roleIconOffsetX", "roleIconOffsetY",
    "leaderIconOffsetX", "leaderIconOffsetY",
    "raidMarkerOffsetX", "raidMarkerOffsetY",
    "missingBuffsOffsetX", "missingBuffsOffsetY",
    "combatIndicatorOffsetX", "combatIndicatorOffsetY",
    "debuffOffsetX", "debuffOffsetY",
    "dispellableDebuffOffsetX", "dispellableDebuffOffsetY",
    "debuffStacksOffsetX", "debuffStacksOffsetY",
    "debuffDurTextOffsetX", "debuffDurTextOffsetY",
    "defOffsetX", "defOffsetY",
    "defDurTextOffsetX", "defDurTextOffsetY",
    "dispelIconOffsetX", "dispelIconOffsetY",
}) do INDICATOR_SCALE_KEYS[k] = true end
-- The second Health Text and the Custom texts: font size and offsets.
for _, k in ipairs(ns.RF_TEXT_NEW_SCALE_KEYS) do INDICATOR_SCALE_KEYS[k] = true end

ns._scaledProfile = setmetatable({}, { __index = function(_, key)
    -- Return active tier dimensions so all rendering uses the correct size
    if key == "frameWidth"  and ns._activeSizeW then return ns._activeSizeW end
    if key == "frameHeight" and ns._activeSizeH then return ns._activeSizeH end
    local val = db and db.profile and db.profile[key]
    if INDICATOR_SCALE_KEYS[key] and type(val) == "number" and ns._indicatorScale ~= 1 then
        return val * ns._indicatorScale
    end
    return val
end })

-- Raid preview at another size (Preview Size): that size tier's frame size and,
-- with Auto Resize Icons, its indicator scale, as the live frames take them.
-- s: the settings the preview reads; ov: the size tier override.
do
    local src, w, h, scale
    local proxy = setmetatable({}, { __index = function(_, key)
        if key == "frameWidth" then return w end
        if key == "frameHeight" then return h end
        local val = src[key]
        if INDICATOR_SCALE_KEYS[key] and type(val) == "number" and scale ~= 1 then
            return val * scale
        end
        return val
    end })
    function ns.PvTierProxy(s, ov)
        local baseW, baseH = s.frameWidth or 72, s.frameHeight or 46
        local bmSc, indSc = ns.RF_ResolveTierScales(s, ov)
        src, w, h, scale = s, ov.width or baseW, ov.height or baseH, indSc
        return proxy, bmSc
    end
end

-- Extra Frames proxy: chains through ns._scaledProfile (so the raid tier
-- indicator scale still applies) and multiplies the scale keys by the Extra
-- Width/Height offset ratio on top. Selected wherever rendering picks a
-- settings source for a d._isExtra button.
ns._scaledExtraProxy = setmetatable({}, { __index = function(_, key)
    local val = ns._scaledProfile[key]
    if INDICATOR_SCALE_KEYS[key] and type(val) == "number" and ns._xfExtraRatio ~= 1 then
        return val * ns._xfExtraRatio
    end
    return val
end })

ns._scaledPartyProxy = setmetatable({}, { __index = function(_, key)
    -- Return party dimensions for frameWidth/frameHeight reads. The real-
    -- preview effective overlay (ns._pvOverlayProxy) shadows live while a
    -- panel view swap is active; it falls through to db.profile itself.
    if key == "frameWidth" or key == "frameHeight" then
        local p = ns._pvOverlayProxy or (db and db.profile)
        if not p then return nil end
        -- The bars' width: an attached portrait's share of the box is not theirs.
        local w, h, _, res = ns.RF_PartyDims(p)
        if key == "frameWidth" then return w - (res or 0) end
        return h
    end
    -- Party Frames kit: the settings its layout decides (neutral keys, the
    -- debuff row under the frame) read the kit's values. Only the overlay
    -- view reaches here for them: otherwise the materializer holds them.
    local ovp = ns._pvOverlayProxy
    if ovp and ns.RF_PartyKit() then
        local kv = ns.RF_KitViewKeys(ovp)
        if kv and kv[key] ~= nil then return kv[key] end
    end
    local val
    local resolved = false
    -- Effective overlay first (preview-scoped ONLY -- ns._partyProxy also serves the
    -- REAL party frames and must never consult it): party_ variant wins over the base
    -- key, mirroring _partyProxy's precedence. Sentinel deletions resolve to nil
    -- WITHOUT falling through to the live view value.
    local ov = ns._pvOverlayProxy and ns._pvOverlay
    if ov then
        local pv
        local section = ns._PARTY_KEY_SECTION[key]
        if section and ns._IsPartySectionCustom(section) then
            pv = ov["party_" .. key]
        end
        if pv == nil then
            -- An exact-size companion whose party sibling is stored, and whose
            -- raid sibling the overlay does not own, stays unresolved so the
            -- party rule in _partyProxy decides (never the raid companion).
            local sib = ns._PARTY_PX_SIBLING and ns._PARTY_PX_SIBLING[key]
            if not (sib and section and ns._IsPartySectionCustom(section)
                    and rawget(db.profile, "party_" .. sib) ~= nil and ov[sib] == nil) then
                pv = ov[key]
            end
        end
        if pv ~= nil then
            resolved = true
            if pv ~= EllesmereUI.SPECOV_NIL then val = pv end
        end
    end
    if not resolved then val = ns._partyProxy[key] end
    if INDICATOR_SCALE_KEYS[key] and type(val) == "number" and ns._partyIndicatorScale ~= 1 then
        return val * ns._partyIndicatorScale
    end
    return val
end })

-- Default Editing Mode (the options window) and Compare Profiles have the default
-- values live, editing another spec's or condition's override has that one's. The
-- debuffs on the frames keep the overrides of the current spec or condition meanwhile:
-- an aura button cannot be restyled while auras are secret, so a pull would leave the
-- other ones on it. ns._heldRF: those values, nil otherwise. The icon scales count too,
-- and the Blizzard style party frames' own debuff size and place.
do
    local F = "EllesmereUIRaidFrames"
    local MORE = { hideLustDebuff = true, showDispelIcons = true }
    local function IsDebuffKey(key)
        return MORE[key] or key:find("^debuff") ~= nil or key:find("^dispel") ~= nil
    end

    local SIZES = {
        autoResizeIndicators = "raid",
        partyAutoResizeIndicators = "party", partyCustomIconScale = "party", partyIndicatorScale = "party",
        partyKitDebuffSize = "kit", partyKitDebuffX = "kit", partyKitDebuffY = "kit",
    }
    -- Which size of the debuffs a setting decides, nil for none.
    local function SizeKind(path)
        local leaf = path:match("^raidSizeOverrides\30[^\30]+\30(.+)$")
        return SIZES[path] or (leaf == "customIconScale" or leaf == "indicatorScale") and "raid" or nil
    end

    -- Does the current spec or the applied condition hold this key itself? A key only
    -- another spec overrides stays live, so an import shows on it.
    local function Owned(path)
        local gid = EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid()
        local sid = EllesmereUI.SpecOverrides_CurrentSpecID()
        for _, h in ipairs(EllesmereUI.SpecOverrides_CapturedBy(F, { path })) do
            if h.kind == "spec" and h.id == sid or h.kind == "cond" and h.id == gid then return true end
        end
        return false
    end

    -- Read anew by every containers reload while other values are live (RFC_ReloadAll).
    -- Ended by a pull: kept to the end of the fight, the live values come back only then.
    local flat   -- _heldRF by full key
    local raidScale, partyScale, kitHeld   -- the icon scales with the held values, nil while live ones

    -- The held value of a path, else live.
    local function HeldOr(path, live)
        local v = flat[F .. "\31" .. path]
        if v == nil then return live end
        if v == EllesmereUI.SPECOV_NIL then return nil end
        return v
    end

    local function HoldScales(kinds)
        raidScale, partyScale, kitHeld = nil, nil, kinds and (kinds.kit or kinds.party)
        local s = db.profile
        if kinds and kinds.raid then
            local ov, key = ns._activeTierOverride, nil
            for tier, t in pairs(s.raidSizeOverrides or {}) do
                if t == ov then key = "raidSizeOverrides\30" .. tier .. "\30" end
            end
            raidScale = select(2, ns.RF_ResolveTierScales({
                frameWidth = s.frameWidth, frameHeight = s.frameHeight,
                autoResizeIndicators = HeldOr("autoResizeIndicators", s.autoResizeIndicators),
            }, key and {
                width = ov.width, height = ov.height,
                customIconScale = HeldOr(key .. "customIconScale", ov.customIconScale),
                indicatorScale = HeldOr(key .. "indicatorScale", ov.indicatorScale),
            }))
        end
        if kinds and kinds.party then
            if HeldOr("partyCustomIconScale", s.partyCustomIconScale) then
                partyScale = select(2, ns.RF_CustomIconScales(nil, HeldOr("partyIndicatorScale", s.partyIndicatorScale)))
            else
                partyScale = HeldOr("partyAutoResizeIndicators", s.partyAutoResizeIndicators)
                    and ns._PartySizeScale(s) or 1
            end
        end
    end

    -- The icon scale a frame kind's debuffs take: "raid", "party" or "extra".
    function ns.RF_DebuffScale(class)
        if class == "party" then return partyScale or ns._partyIndicatorScale or 1 end
        local scale = raidScale or ns._indicatorScale or 1
        if class == "extra" then scale = scale * (ns._xfExtraRatio or 1) end
        return scale
    end

    function ns.RF_HeldSync()
        local session = EllesmereUI.SpecOverrides_EditSessionInfo()
        if not (EllesmereUI._soDmHeld or EllesmereUI.SpecOverrides_ViewActive()) then
            if ns._heldRF and InCombatLockdown() then return end
            if not session then ns._heldRF, flat = nil, nil; HoldScales(nil); return end
        end
        local own, kinds
        for fkey, v in pairs(EllesmereUI.SpecOverrides_PeekEffectiveValues(F) or {}) do
            local path = fkey:match("^[^\31]+\31(.+)$")
            local top = path and path:match("^[^\30]+"):gsub("^party_", "")
            local kind = top and SizeKind(path)
            if kind or top and IsDebuffKey(top) then
                local hold
                if session then hold = EllesmereUI.SpecOverrides_SessionCovers(fkey, v) else hold = Owned(path) end
                if hold then
                    own = own or {}
                    own[fkey] = v
                    if kind then kinds = kinds or {}; kinds[kind] = true end
                end
            end
        end
        flat = own
        HoldScales(kinds)
        ns._heldRF = own and ns.RF_OverlayTable(own) or nil
    end

    -- The core calls it a frame after an override came or went with the window open.
    _G._ERF_HeldSync = function()
        if InCombatLockdown() then
            if ns._heldRF then ns._rfcLiftDirty = true end
            return
        end
        local old = flat or {}
        ns.RF_HeldSync()
        local now, same = flat or {}, true
        for k, v in pairs(old) do same = same and now[k] == v end
        for k, v in pairs(now) do same = same and old[k] == v end
        if not same then ns.RFC_ReloadAll() end
    end

    -- Closing the window refreshes the frames only where a live value changed. An override
    -- removed right before (_ERF_HeldSync not yet called) changes none, so what is still
    -- held is let go here.
    EllesmereUI:RegisterOnHide(function()
        if ns._heldRF then C_Timer.After(0, _G._ERF_HeldSync) end
    end)

    -- The party settings with the held values, for the Blizzard style's debuff row.
    local kitView = setmetatable({}, { __index = function(_, key)
        return HeldOr(key, ns._partyProxy[key])
    end })

    -- found, value: what the held values give for key (party: the party view's rules).
    -- A third true: the value has its scale already.
    local function Held(key, party)
        local ov = ns._heldRF
        if not ov or type(key) ~= "string" or not IsDebuffKey(key) then return false end
        local NIL_SENT = EllesmereUI.SPECOV_NIL
        local v = ov[key]
        if party then
            local kit = ns.RF_PartyKit() and ns.RF_KitViewKeys(ns._partyProxy)
            if kit and kit[key] ~= nil then
                if not kitHeld then return false end
                return true, ns.RF_KitViewKeys(kitView, ns.RF_DebuffScale("party"))[key], true
            end
            local section = ns._PARTY_KEY_SECTION[key]
            if section and ns._IsPartySectionCustom(section) then
                local pv = ov["party_" .. key]
                if pv == nil then pv = rawget(db.profile, "party_" .. key) end
                if pv ~= nil and pv ~= NIL_SENT then return true, pv end
                if pv == NIL_SENT and v == nil then return true, db.profile[key] end
            end
        end
        if v == nil then return false end
        if v == NIL_SENT then v = nil end
        return true, v
    end

    -- base: the live settings, scaled. class: the frame kind, nil for the unscaled profile.
    local function View(base, class)
        local party = class == "party"
        return setmetatable({}, { __index = function(_, key)
            local found, v, scaled = Held(key, party)
            local scales = class and INDICATOR_SCALE_KEYS[key]
            if not found then
                local held = scales and IsDebuffKey(key) and (party and partyScale or not party and raidScale)
                if not held then return base()[key] end
                v = (party and ns._partyProxy or db.profile)[key]
            end
            if scales and not scaled and type(v) == "number" then return v * ns.RF_DebuffScale(class) end
            return v
        end })
    end
    local raid = View(function() return ns._scaledProfile end, "raid")
    local extra = View(function() return ns._scaledExtraProxy end, "extra")
    local party = View(function() return ns._scaledPartyProxy end, "party")
    local plain = View(function() return db.profile end)

    -- The settings a button's debuffs read: d's frame kind, or nil for the unscaled profile.
    function ns.RF_DebuffSettings(d)
        if ns._heldRF then
            return not d and plain or d._isParty and party or d._isExtra and extra or raid
        end
        if not d then return db and db.profile end
        if d._isParty then return ns._scaledPartyProxy end
        if d._isExtra then return ns._scaledExtraProxy end
        return ns._scaledProfile
    end
end

-- Settings with no default that a paint path reads, materialized as false while
-- unset (no profile and no party value), so the read is a plain table hit and
-- never the proxies' __index: the Gradients' End modes (EllesmereUI.GradientEndColor;
-- the border's is the raid's alone and falls through on the party view) and the
-- Gradients' on switches, which the paints test for truth only (the background's
-- on every health tick).
local UNSET_FALSE_KEYS = { "borderGradientEndMode", "healthGradientEndMode", "bgGradientEndMode",
    "healthGradientEnabled", "bgGradientEnabled", "powerGradientEnabled",
    "statusDeadGradientEnabled", "statusOfflineGradientEnabled" }
local function FillUnsetFalse(t)
    for i = 1, #UNSET_FALSE_KEYS do
        local k = UNSET_FALSE_KEYS[i]
        if rawget(t, k) == nil then rawset(t, k, false) end
    end
end

-- MATERIALIZED effective settings: every render-path read goes through the four proxies,
-- whose __index closures (section checks, overlay checks, scale multiplies) were
-- per-read Lua dispatch on the hottest path in group combat. Since the transforms'
-- INPUTS only change on discrete edges (settings writes, scale recompute, section sync
-- flips, overlay set/clear, spec/profile swaps), effective values are computed ONCE per
-- edge and rawset INTO the proxy tables: reads between edges are raw C-speed table hits.
-- The original full-chain closures REMAIN as each proxy's permanent metatable -- identity
-- compares still work, and any key the materializer misses falls through to the live
-- chain (a gap costs dispatch, never correctness). While the real-preview overlay is
-- active, _scaledPartyProxy stays EMPTY so every read falls through to the full chain
-- (overlay values are panel-scoped and edit live). Rebuilt by every _RefreshProxyModes
-- caller (scales, tier size, sync sections, overlay, enable/profile swap) plus
-- _BumpAbsorbGen (the SSet/SWrite options funnel).
function ns._RefreshProxyModes()
    local p = db and db.profile
    if not p then return end
    ns._proxySrc = p
    local scaleKeys = INDICATOR_SCALE_KEYS

    -- _partyProxy: base profile + party_ overrides for custom sections.
    local pp = ns._partyProxy
    wipe(pp)
    for k, v in pairs(p) do rawset(pp, k, v) end
    local keySection = ns._PARTY_KEY_SECTION
    local pxSib = ns._PARTY_PX_SIBLING
    if keySection and ns._IsPartySectionCustom then
        for k, section in pairs(keySection) do
            if ns._IsPartySectionCustom(section) then
                local pv = rawget(p, "party_" .. k)
                local sib = pxSib[k]
                if sib and rawget(p, "party_" .. sib) ~= nil then
                    -- Companion of a stored party sibling: the party value only
                    -- (a nil unsets the raid copy; the __index rule answers nil too).
                    rawset(pp, k, pv)
                elseif pv ~= nil then
                    rawset(pp, k, pv)
                end
            end
        end
    end
    FillUnsetFalse(pp)

    -- _scaledProfile: raid tier dimensions + indicator scale.
    local sp = ns._scaledProfile
    wipe(sp)
    local iScale = ns._indicatorScale or 1
    for k, v in pairs(p) do
        if iScale ~= 1 and scaleKeys[k] and type(v) == "number" then
            rawset(sp, k, v * iScale)
        else
            rawset(sp, k, v)
        end
    end
    if ns._activeSizeW then rawset(sp, "frameWidth", ns._activeSizeW) end
    if ns._activeSizeH then rawset(sp, "frameHeight", ns._activeSizeH) end
    FillUnsetFalse(sp)

    -- _scaledPartyProxy: party view + party dimensions + party scale.
    -- Overlay active = stay empty (full-chain fallthrough serves the panel).
    local spp = ns._scaledPartyProxy
    wipe(spp)
    if not ns._pvOverlayProxy then
        local pScale = ns._partyIndicatorScale or 1
        for k, v in pairs(pp) do
            if pScale ~= 1 and scaleKeys[k] and type(v) == "number" then
                rawset(spp, k, v * pScale)
            else
                rawset(spp, k, v)
            end
        end
        local pw, ph, _, pres = ns.RF_PartyDims(pp)
        rawset(spp, "frameWidth", pw - (pres or 0))
        rawset(spp, "frameHeight", ph)
        if ns.RF_PartyKit() then
            local kv = ns.RF_KitViewKeys(pp)
            if kv then
                for k, v in pairs(kv) do rawset(spp, k, v) end
            end
        end
    end

    -- _scaledExtraProxy: the scaled view with the extra-frames ratio on top.
    local sep = ns._scaledExtraProxy
    wipe(sep)
    local xRatio = ns._xfExtraRatio or 1
    for k, v in pairs(sp) do
        if xRatio ~= 1 and scaleKeys[k] and type(v) == "number" then
            rawset(sep, k, v * xRatio)
        else
            rawset(sep, k, v)
        end
    end

    -- Any pass through here can mean absorb-relevant settings changed:
    -- invalidate every button's absorb value-memo (and the gen-gated
    -- settings pushes inside UpdateAbsorb).
    ns._absorbGen = (ns._absorbGen or 0) + 1
    -- The text plans are rebuilt on their next use (EUI_RaidFrames_TextPaint.lua).
    if ns.RF_TextPlanDirty then ns.RF_TextPlanDirty() end
    -- The level's event follows the views (defined once the unit trackers exist).
    if ns._RFSyncLevelRegistration then ns._RFSyncLevelRegistration() end
    -- Custom texts' UNIT_TARGET and power events follow the views too (Lifecycle).
    if ns._RFSyncCustomRegistration then ns._RFSyncCustomRegistration() end
end
ns._RefreshProxyModes()

-- Options-funnel invalidation: SSet/SWrite call this on EVERY profile write
-- (colors, styles, heights...). It now rebuilds the materialized tables too,
-- so an options write can never leave a stale effective value behind.
ns._BumpAbsorbGen = function()
    ns._RefreshProxyModes()
    -- Settings writes also break the same-frame paint-stamp window: a full pass after
    -- an options write must never dedupe against a paint from before the write.
    ns._paintGen = (ns._paintGen or 0) + 1
    -- Heal-prediction toggles ride this same funnel: re-sync the conditional
    -- UNIT_HEAL_PREDICTION registrations (idempotent, 45 trackers).
    if ns._RFSyncPredRegistration then ns._RFSyncPredRegistration() end
end

-- Compute the party indicator/aura scale (mirrors the raid auto-resize in
-- ReloadFrames). Party frames have a fixed size (no tiers), so the scale is the
-- party frame size relative to the configured raid base, clamped to [0.7, 1.5].
-- Independent of raid: gated on partyAutoResizeIndicators (default off).
function ns._PartySizeScale(s)
    if ns.RF_PartyKit() then
        -- Party Frames kit: its Frame Scale is the frame size (at 100% the
        -- user's own icon and text sizes apply, whatever the raid size), and
        -- icons follow it over its whole range.
        return s.partyKitScale or ns.RF_KIT_SCALE or 1.2
    end
    local baseW = s.frameWidth or 72
    local baseH = s.frameHeight or 46
    -- The bars' size (an attached portrait does not enlarge the icons).
    local pw, ph, _, pres = ns.RF_PartyDims(s)
    pw = pw - (pres or 0)
    return math.max(math.min(math.min(pw / baseW, ph / baseH), 1.3), 0.7)
end
ns._UpdatePartyIndicatorScale = function()
    if not (db and db.profile) then return end
    local s = db.profile
    -- Custom Icon Scale: fixed percentages in place of the frame-size scale.
    if s.partyCustomIconScale then
        ns._partyBmScale, ns._partyIndicatorScale = ns.RF_CustomIconScales(s.partyBmScale, s.partyIndicatorScale)
        if ns._RefreshProxyModes then ns._RefreshProxyModes() end
        return
    end
    local scale = ns._PartySizeScale(s)
    -- Auto Resize Icons (two independent checkboxes): Tracked Buffs gates the
    -- Buff Manager scale; Indicators & Auras gates indicator/aura/text sizes.
    -- Tracked Buffs defaults on (nil treated as on) to preserve the prior
    -- hardcoded always-on behavior.
    ns._partyBmScale = (s.partyAutoResizeTrackedBuffs ~= false) and scale or 1
    ns._partyIndicatorScale = s.partyAutoResizeIndicators and scale or 1
    if ns._RefreshProxyModes then ns._RefreshProxyModes() end
end

-- Compare Profiles draws a preview under the other profile, which fills the
-- tables above from it: filled from the live profile again right after, since
-- the real frames read them (tables only, so legal in combat).
EllesmereUI._compareAfter = EllesmereUI._compareAfter or {}
EllesmereUI._compareAfter.EllesmereUIRaidFrames = function()
    if ns._proxySrc == db.profile then return end
    if ns._RebuildPvOverlay then ns._RebuildPvOverlay() end
    ns._UpdatePartyIndicatorScale()
end

-- Create a single SecureGroupHeader for party frames (5 buttons max).
-- Called once from OnEnable.
ns._CreatePartyHeader = function()
    if ns._partyHeader then return end
    local s = db.profile
    local pw, ph, pcs = ns.RF_PartyDims(s)
    local bw, bh, cs = PixelSnap(pw), PixelSnap(ph), PixelSnap(pcs)

    local initConfig = ([[
        self:SetWidth(%d)
        self:SetHeight(%d)
    ]]):format(bw, bh)

    -- The header and the self button sit on a plain frame, which carries Show
    -- Self in Raid's raid hide (see ns._RFSyncVisDrivers).
    local hider = CreateFrame("Frame", nil, ns._partyContainerFrame)
    hider:SetAllPoints(ns._partyContainerFrame)
    hider:SetFrameLevel(ns._partyContainerFrame:GetFrameLevel())
    ns._partyHider = hider

    local hdr = CreateFrame("Frame", "ERFPartyHeader", hider, "SecureGroupHeaderTemplate")
        hdr:SetAttribute("auraContainerTemplate", "CustomAuraContainerTemplate")
    hdr:SetAttribute("template", "SecureUnitButtonTemplate")
    hdr:SetAttribute("templateType", "Button")
    hdr:SetAttribute("initialConfigFunction", initConfig)
    hdr:SetAttribute("point", "TOP")
    hdr:SetAttribute("xOffset", 0)
    hdr:SetAttribute("yOffset", -cs)
    hdr:SetAttribute("groupFilter", "1,2,3,4,5,6,7,8")
    -- showRaid=true so the header binds raid units inside an arena, where the
    -- team is a raid group, and in Small Raid mode (group 1 only, via the
    -- groupFilter / nameList set in _LayoutPartyFrames). Inert in a normal
    -- 5-man party (no raid units exist), so it only takes effect when the
    -- header is actually shown in a raid group -- which we do only for those
    -- two modes (see _UpdatePartyVisibility). Otherwise the header is hidden
    -- in a real raid, so this never shows 40 raid units.
    hdr:SetAttribute("showRaid", true)
    hdr:SetAttribute("showParty", true)
    hdr:SetAttribute("showPlayer", true)
    hdr:SetAttribute("showSolo", s.partyShowWhenSolo or false)
    hdr:SetAttribute("maxColumns", 1)
    hdr:SetAttribute("unitsPerColumn", 5)

    -- Pre-create 5 buttons. Container must be visible for SecureGroupHeaderTemplate to
    -- process children (IsVisible checks parent chain). Show temporarily, then hide.
    -- The header itself stays shown from here on: the container (and, with Show
    -- Self in Raid, the hider) hides instead (their visibility drivers can then
    -- show the party frames in combat, the header re-reading the roster on that show).
    ns._partyContainerFrame:Show()
    hdr:SetAttribute("startingIndex", -4)
    hdr:Show()
    hdr:SetAttribute("startingIndex", 1)
    ns._partyContainerFrame:Hide()

    -- Window-phase secure styling; insecure bodies run in the deferred pass.
    -- _isParty goes first: the secure pass sizes party buttons to the party
    -- box (the header's own initConfig size would otherwise be overwritten
    -- with the raid size).
    for i = 1, 5 do
        local btn = hdr[i]
        if btn then
            GetFFD(btn)._isParty = true
            ns._StyleButtonSecure(btn)
            ns._partyAllButtons[#ns._partyAllButtons + 1] = btn
        end
    end

    -- Self button for "Show Self First": a static unit="player" secure button
    -- (composition). Because the unit is fixed, nothing the header does can
    -- ever move it -- it is always slot 0 and cannot flicker. When self-first
    -- is on, the party header runs showPlayer=false and this button owns the
    -- player frame; when off, it is hidden and the header shows the player.
    local selfBtn = CreateFrame("Button", "ERFPartySelfButton", hider, "SecureUnitButtonTemplate")
    selfBtn:SetAttribute("unit", "player")
    local sd = GetFFD(selfBtn)
    sd._isParty = true
    sd._isSelf = true
    ns._StyleButtonSecure(selfBtn)
    selfBtn:Hide()
    ns._partyAllButtons[#ns._partyAllButtons + 1] = selfBtn
    ns._partySelfButton = selfBtn

    ns._partyHeader = hdr
    if s.partyShowSelfInRaid then ns._EnsureRaidSelfButton() end
end

-- Show Self in Raid: a second static unit="player" button, built only once the
-- option is on. ReloadPartyFrames styles one built after login.
ns._EnsureRaidSelfButton = function()
    if ns._partyRaidSelfButton or InCombatLockdown() then return end
    local btn = CreateFrame("Button", "ERFPartyRaidSelfButton", ns._partyContainerFrame, "SecureUnitButtonTemplate")
    btn:SetAttribute("unit", "player")
    GetFFD(btn)._isParty = true
    ns._StyleButtonSecure(btn)
    btn:Hide()
    ns._partyAllButtons[#ns._partyAllButtons + 1] = btn
    ns._partyRaidSelfButton = btn
end

-- Rebuild party unit map from visible party buttons.
ns._RebuildPartyUnitMap = function()
    wipe(ns._partyUnitToButton)
    for _, btn in ipairs(ns._partyAllButtons) do
        if btn:IsVisible() then
            local u = btn:GetAttribute("unit")
            if u then
                ns._partyUnitToButton[u] = btn
                local d = GetFFD(btn)
                local _, classToken = UnitClass(u)
                d.classToken = classToken
            end
        end
    end
end

-- Full update for all visible party buttons (shared rendering functions).
ns._UpdateAllPartyButtons = function()
    if ns._partyPvActive then return end
    for _, btn in ipairs(ns._partyAllButtons) do
        local u = btn:GetAttribute("unit")
        if u and btn:IsVisible() then
            UpdateButton(btn)
            UpdateDistance(btn, u)
            UpdateReadyCheck(btn, u)
        end
    end
end

-- Position the self button + party header at their slot offsets, sized from the CURRENT
-- frame dimensions. Shared by the full layout pass and the width/height slider hot path
-- (_ResizePartyButtons): the slot offsets and the header's own size both derive from
-- the frame size, so a live resize must re-apply them or the self button drifts from
-- the header stack and the header's centered child anchors keep growing around the
-- stale width. Returns useSelf for the caller's showPlayer attribute logic.
ns._PositionPartySlots = function(bw, bh, cs, unitGrowth)
    if not ns._partyHeader then return false end
    local s = db.profile
    local pSelfFirst = s.partyShowSelfFirst
    if pSelfFirst == nil then pSelfFirst = s.showSelfFirst end
    local pSelfLast = s.partySelfLast
    if pSelfLast == nil then pSelfLast = s.showSelfLast end
    local hideSelf = s.partyHideSelf
    -- Party-in-raid mode (arena, Small Raid) binds the header to raid units,
    -- which include the player, and showPlayer=false cannot exclude the player
    -- in a raid group. The static self button would then duplicate the player,
    -- so disable it there and let the header show the player natively (there
    -- showPlayer reduces to "not hideSelf" in _LayoutPartyFrames; the raid
    -- nameList -- not showPlayer -- is what omits the player when Hide Self is on).
    -- Sort By = FrameSort: its list places the player, so the self button
    -- stands down and the player stays inside the header.
    -- A party set the group state hides is laid out native (no self button, no
    -- centering): the visibility driver can show it mid-fight, when neither can
    -- be placed, and the header alone then shows every member from the first slot.
    local _, live = ns._RFVisWanted()
    local useSelf = live and (pSelfFirst or pSelfLast) and not hideSelf and IsInGroup() and not ns._PartyInRaid()
        and not ns._FsPartyMode()

    -- The header's own size feeds the first child's centered anchor
    -- (point=TOP centers on header width; point=LEFT centers on height).
    -- Anchors track size changes live, so this re-centers the stack with NO
    -- secure child re-process (and therefore no blink) during slider drags.
    -- The header re-derives the same size on its next natural child pass.
    ns._partyHeader:SetSize(bw, bh)

    -- Step between adjacent unit slots along the growth axis. Slot 0 sits at
    -- the container corner the growth direction moves AWAY from (Flip Frame
    -- Growth turns DOWN into UP and RIGHT into LEFT), so the container always
    -- bounds the visual stack.
    local slotStepX, slotStepY = 0, 0
    local basePoint = "TOPLEFT"
    if unitGrowth == "RIGHT" then
        slotStepX = bw + cs
    elseif unitGrowth == "LEFT" then
        slotStepX = -(bw + cs); basePoint = "TOPRIGHT"
    elseif unitGrowth == "UP" then
        slotStepY = bh + cs; basePoint = "BOTTOMLEFT"
    else -- DOWN
        slotStepY = -(bh + cs)
    end

    -- Centered growth shifts the whole stack (self button + header) so the
    -- shown frames sit centered in the always-5-slot container: (5 - shown)/2
    -- slots along the growth axis. Solo is the shown=1 case of the same math,
    -- and the Center When Solo cog forces it while solo regardless of the growth mode.
    local centerShift = 0
    local centered = (s.partyFlipGrowth == "centered")
    if not live then
        -- Hidden set: the stack starts at the first slot (see useSelf above).
    elseif not IsInGroup() then
        if centered or s.partyCenterWhenSolo then centerShift = 2 end
    elseif centered then
        local shown = GetNumGroupMembers() or 0
        if shown > 5 then shown = 5 end
        if hideSelf then shown = shown - 1 end
        if shown < 1 then shown = 1 end
        centerShift = (5 - shown) / 2
    end
    local cShiftX = PixelSnap(slotStepX * centerShift)
    local cShiftY = PixelSnap(slotStepY * centerShift)

    -- Show Self in Raid: your frame stands where it does solo.
    local me = s.partyShowSelfInRaid and ns._partyRaidSelfButton
    if me and not InCombatLockdown() then
        local slot = (centered or s.partyCenterWhenSolo) and 2 or 0
        me:SetSize(bw, bh)
        me:ClearAllPoints()
        me:SetPoint(basePoint, ns._partyContainerFrame, basePoint, PixelSnap(slotStepX * slot), PixelSnap(slotStepY * slot))
    end

    local sb = ns._partySelfButton
    if useSelf then
        local hdrSlot = pSelfLast and 0 or 1
        ns._partyHeader:ClearAllPoints()
        ns._partyHeader:SetPoint(basePoint, ns._partyContainerFrame, basePoint, PixelSnap(slotStepX * hdrSlot) + cShiftX, PixelSnap(slotStepY * hdrSlot) + cShiftY)
        -- The gap between the header's far edge and the self button (Self Last).
        local selfGap = cs
        if pSelfLast then
            -- Self Last: the self button hangs off the header's far edge. The
            -- header sizes itself to its shown children on every child pass,
            -- in combat too, so a member who joins mid-fight pushes the self
            -- button along instead of covering it. Pre-size it the same way.
            local numOthers = (GetNumGroupMembers() or 1) - 1
            if numOthers < 1 then
                -- A group that counts nobody but you (an invite not yet
                -- answered): the header's pass leaves it 0.1 long with no child
                -- to show. Sized to that, with the self button pulled back by
                -- the same 0.1, your frame stands exactly on the first slot.
                if slotStepX ~= 0 then
                    ns._partyHeader:SetSize(0.1, bh)
                else
                    ns._partyHeader:SetSize(bw, 0.1)
                end
                selfGap = -0.1
            elseif slotStepX ~= 0 then
                ns._partyHeader:SetSize(numOthers * bw + (numOthers - 1) * cs, bh)
            else
                ns._partyHeader:SetSize(bw, numOthers * bh + (numOthers - 1) * cs)
            end
        end
        if sb then
            sb:SetSize(bw, bh)
            sb:ClearAllPoints()
            if not pSelfLast then
                sb:SetPoint(basePoint, ns._partyContainerFrame, basePoint, cShiftX, cShiftY)
            elseif unitGrowth == "RIGHT" then
                sb:SetPoint("TOPLEFT", ns._partyHeader, "TOPRIGHT", selfGap, 0)
            elseif unitGrowth == "LEFT" then
                sb:SetPoint("TOPRIGHT", ns._partyHeader, "TOPLEFT", -selfGap, 0)
            elseif unitGrowth == "UP" then
                sb:SetPoint("BOTTOMLEFT", ns._partyHeader, "TOPLEFT", 0, selfGap)
            else -- DOWN
                sb:SetPoint("TOPLEFT", ns._partyHeader, "BOTTOMLEFT", 0, -selfGap)
            end
            if not InCombatLockdown() then sb:Show() end
        end
    else
        if sb and not InCombatLockdown() then sb:Hide() end
        ns._partyHeader:ClearAllPoints()
        ns._partyHeader:SetPoint(basePoint, ns._partyContainerFrame, basePoint, cShiftX, cShiftY)
    end
    -- The pet frames line up with whichever frame holds slot 0, and your own pet (Beside Owner)
    -- goes with whichever frame shows you.
    local first = (useSelf and not pSelfLast and sb) or ns._partyHeader
    local selfMode = (useSelf and "button") or (hideSelf and "hidden") or "header"
    if first ~= ns._partyFirstSlot or selfMode ~= ns._partySelfMode then
        ns._partyFirstSlot, ns._partySelfMode = first, selfMode
        ns.PF_ReAnchor()
    end
    return useSelf
end

-- Party growth direction. Explicit true only: "centered" keeps the default
-- direction.
ns._PartyGrowth = function(s)
    -- (Party Frames kit: horizontal frames carry their buffs above each
    -- frame -- ns.RF_KitBmView -- so the next frame beside it stays clear.)
    if s.partyHorizontal then return (s.partyFlipGrowth == true) and "LEFT" or "RIGHT" end
    return (s.partyFlipGrowth == true) and "UP" or "DOWN"
end

-- Size the party container (the unlock mover's rect: always 5 slots) from
-- snapped slot dimensions. Every sizer goes through here so they all agree.
-- Resizing the container triggers an implicit SecureGroupHeader child
-- re-process, and that implicit pass has been observed landing with units
-- unassigned (NAMELIST sort especially): children left hidden with unit=nil
-- until the next clean re-process. The resize is bracketed with an explicit
-- header Hide/Show -- the implicit pass runs while hidden (inert) and the
-- Show() performs a clean, reliable re-process -- and skipped when unchanged.
-- Out of combat only (callers gate).
ns._SizePartyContainer = function(bw, bh, cs, unitGrowth)
    local c = ns._partyContainerFrame
    if not c then return end
    local cw, ch
    if unitGrowth == "RIGHT" or unitGrowth == "LEFT" then
        cw, ch = 5 * bw + 4 * cs, bh
    else
        cw, ch = bw, 5 * bh + 4 * cs
    end
    cw, ch = PixelSnap(cw), PixelSnap(ch)
    local curW, curH = c:GetSize()
    if math.abs((curW or 0) - cw) > 0.01 or math.abs((curH or 0) - ch) > 0.01 then
        local hdr = ns._partyHeader
        local shown = hdr and hdr:IsShown()
        if shown then hdr:Hide() end
        c:SetSize(cw, ch)
        if shown then hdr:Show() end
    end
end

I.broken = false
