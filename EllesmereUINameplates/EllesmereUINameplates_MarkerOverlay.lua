if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local addon, ns = ...

if not ns then return end

-- Markers In Front of Nameplates (friendlyMarkersInFront, default off).
--
-- Plates composite as whole units (see _CastOverlay), so a friendly player's raid
-- marker leaves its plate for a HIGH strata frame under UIParent, spanning an in-plate
-- frame so it tracks the plate's live scale (it can change with distance). A full
-- plate's raidFrame is reparented; a name-only plate's marker is Blizzard's
-- RaidTargetFrame, never touched, so a copy spans it. Nothing is built while off.

local LIFT_STRATA = "HIGH"
local GetRaidTargetIndex, SetRaidTargetIconTexture = GetRaidTargetIndex, SetRaidTargetIconTexture
local MARKER_TEX = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"

local function Enabled()
    local prof = ns.db and ns.db.profile
    return prof ~= nil and prof.friendlyMarkersInFront == true
end
ns.NP_FriendlyMarkersInFront = Enabled

local function NewHighFrame()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata(LIFT_STRATA)
    f:EnableMouse(false)
    if f.EnableMouseMotion then f:EnableMouseMotion(false) end
    return f
end

-- Plates whose raidFrame is lifted, live or pooled (a pooled one goes back into its
-- plate on its next spawn): while none is, the settings pass has nothing to put back.
local lifted = 0

-- Full plates. Idempotent; run from FriendlyFrame:UpdateRaidIcon. Returns the frame
-- to place: lifted, an in-plate spot the raidFrame spans, so it follows the plate's
-- live scale through its anchors.
function ns.NP_LiftFriendlyMarker(plate)
    local rf = plate.raidFrame
    if Enabled() then
        local spot = plate._markerSpot
        if not spot then
            spot = CreateFrame("Frame", nil, plate)
            plate._markerSpot = spot
        end
        if not plate._markerLifted then
            plate._markerLifted = true
            lifted = lifted + 1
            rf:SetParent(UIParent)
            rf:SetFrameStrata(LIFT_STRATA)
            rf:ClearAllPoints()
            rf:SetAllPoints(spot)
        end
        return spot
    end
    if plate._markerLifted then
        plate._markerLifted = nil
        lifted = lifted - 1
        rf:SetParent(plate)
        rf:SetFrameStrata(plate:GetFrameStrata())
    end
    return rf
end

-- Name-only player plates: [nameplate] = copy.
local mirrors, mirrorPool = {}, {}

local function PaintMirror(m)
    -- type() is taint-safe: "nil" / "number" without reading a secret index
    local idx = m.unit and GetRaidTargetIndex(m.unit)
    if type(idx) == "nil" then m:Hide(); return end
    -- 12.2 UNTAGGED [GetRaidTargetIndex]: once tagged, drop the IS_122 branch.
    -- The copy spans Blizzard's marker frame, which scales with the plate, so a
    -- marker glyph of a fixed size cannot follow it: Blizzard's own marker
    -- (never written) shows instead, not lifted in front.
    if EllesmereUI.IS_122 == true then m:Hide(); return end
    SetRaidTargetIconTexture(m.icon, idx)
    m:Show()
end

function ns.NP_MirrorNameOnlyMarker(nameplate, unit, anchor)
    local m = mirrors[nameplate]
    if not m then
        m = table.remove(mirrorPool)
        if not m then
            m = NewHighFrame()
            m.icon = m:CreateTexture(nil, "ARTWORK")
            m.icon:SetAllPoints()
            m.icon:SetTexture(MARKER_TEX)
        end
        mirrors[nameplate] = m
    end
    m.unit = unit
    m:ClearAllPoints()
    m:SetAllPoints(anchor)
    PaintMirror(m)
end

function ns.NP_DropNameOnlyMarker(nameplate)
    local m = nameplate and mirrors[nameplate]
    if not m then return end
    mirrors[nameplate] = nil
    m.unit = nil
    m:Hide()
    m:ClearAllPoints()
    mirrorPool[#mirrorPool + 1] = m
end

function ns.NP_RepaintNameOnlyMarkers()
    if next(mirrors) == nil then return end
    for _, m in pairs(mirrors) do PaintMirror(m) end
end

-- Settings pass (every settings pass and the friendly style / zone pass): every live
-- plate takes the current setting. Off with nothing lifted or copied, it reads two
-- counts and returns.
function ns.NP_RefreshFriendlyMarkersInFront()
    local on = Enabled()
    if (on or lifted > 0) and ns.friendlyPlates then
        for _, plate in pairs(ns.friendlyPlates) do
            if plate.unit then plate:UpdateRaidIcon() end
        end
    end
    if on then
        -- Each copy is checked against its own plate first (a style switch away from
        -- Name Only drops it), then every friendly plate gets one where it belongs.
        -- ns.pendingUnits (unit -> nameplate) is the live friendly set:
        -- C_NamePlate.GetNamePlates() leaves friendly player plates out.
        for nameplate, m in pairs(mirrors) do ns.NP_SyncNameOnlyMarker(nameplate, m.unit) end
        local pending = ns.pendingUnits
        if pending then
            for unit, nameplate in pairs(pending) do ns.NP_SyncNameOnlyMarker(nameplate, unit) end
        end
    elseif next(mirrors) ~= nil then
        for nameplate in pairs(mirrors) do ns.NP_DropNameOnlyMarker(nameplate) end
    end
end
