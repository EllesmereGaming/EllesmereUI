if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_Shifter.lua
--  Shift+drag to permanently reposition Blizzard panels.
--  Ctrl+drag for a temporary move that resets when the panel closes.
-------------------------------------------------------------------------------
local GetFFD = EllesmereUI._GetFFD
local ns = select(2, ...)

-- Temporary positions (per-frame, cleared on hide, not persisted)
local tempPos = {}

-- Temporary scales (per-frame, cleared on hide, not persisted)
local tempScale = {}

-- Every hooked frame, for the scroll-wheel overlay's mouseover targeting
local hookedFrames = {}

-- Forward-declare; created in the event-driven initialization section below
local eventFrame

-------------------------------------------------------------------------------
--  Frame registry
-------------------------------------------------------------------------------
local PRELOADED = {
    "ContainerFrameCombinedBags",
    "CharacterFrame",
    "FriendsFrame",
    "PVEFrame",
    "DressUpFrame",
    "BankFrame",
    "MailFrame",
    "OpenMailFrame",          -- the window of one opened mail
    "GossipFrame",
    "QuestFrame",
    "MerchantFrame",
    "AddonList",
    "ChatConfigFrame",
    "ItemTextFrame",
    "LFGDungeonReadyDialog",
    "GuildInviteFrame",
    "TabardFrame",
    "GuildRegistrarFrame",
    "SettingsPanel",          -- the game options (Blizzard_Settings_Shared, loaded at startup)
    "PVPMatchScoreboard",     -- the battleground scoreboard (Blizzard_PVPMatch, loaded at startup)
    "PVPMatchResults",        -- the scoreboard's end-of-match window
}

local ADDON_FRAMES = {
    ["Blizzard_AchievementUI"]                     = { "AchievementFrame" },
    ["Blizzard_AlliedRacesUI"]                     = { "AlliedRacesFrame" },
    ["Blizzard_ArchaeologyUI"]                     = { "ArchaeologyFrame" },
    ["Blizzard_ArtifactUI"]                        = { "ArtifactFrame" },
    ["Blizzard_AuctionHouseUI"]                    = { "AuctionHouseFrame" },
    ["Blizzard_BlackMarketUI"]                     = { "BlackMarketFrame" },
    ["Blizzard_Calendar"]                          = { "CalendarFrame", "CalendarViewEventFrame" },
    ["Blizzard_ChallengesUI"]                      = { "ChallengesKeystoneFrame" },
    ["Blizzard_ChromieTimeUI"]                     = { "ChromieTimeFrame" },
    ["Blizzard_ClassTalentUI"]                     = { "ClassTalentFrame" },
    ["Blizzard_Collections"]                       = { "CollectionsJournal", "WardrobeFrame" },
    ["Blizzard_Communities"]                       = { "CommunitiesFrame" },
    ["Blizzard_CooldownViewer"]                    = { "CooldownViewerSettings" },
    ["Blizzard_EncounterJournal"]                  = { "EncounterJournal" },
    ["Blizzard_ExpansionLandingPage"]              = { "ExpansionLandingPage" },
    ["Blizzard_FlightMap"]                         = { "FlightMapFrame" },
    ["Blizzard_GenericTraitUI"]                    = { "GenericTraitFrame" },
    ["Blizzard_GroupFinder_VanillaStyle"]          = { "LFGParentFrame" },  -- WoW Forever's group finder
    ["Blizzard_GuildBankUI"]                       = { "GuildBankFrame" },
    ["Blizzard_GuildControlUI"]                    = { "GuildControlUI" },
    ["Blizzard_InspectUI"]                         = { "InspectFrame" },
    ["Blizzard_ItemInteractionUI"]                 = { "ItemInteractionFrame" },
    ["Blizzard_ItemSocketingUI"]                   = { "ItemSocketingFrame" },
    ["Blizzard_ItemUpgradeUI"]                     = { "ItemUpgradeFrame" },
    ["Blizzard_LegacySystem"]                      = { "LegacySystemFrame" },  -- WoW Forever's Legacy window
    ["Blizzard_MacroUI"]                           = { "MacroFrame" },
    ["Blizzard_MajorFactions"]                     = { "MajorFactionRenownFrame" },
    ["Blizzard_PlayerSpells"]                      = { "PlayerSpellsFrame" },
    ["Blizzard_Professions"]                       = { "ProfessionsFrame" },
    ["Blizzard_ProfessionsBook"]                   = { "ProfessionsBookFrame" },
    ["Blizzard_ProfessionsCustomerOrders"]         = { "ProfessionsCustomerOrdersFrame" },
    ["Blizzard_ScrappingMachineUI"]                = { "ScrappingMachineFrame" },
    ["Blizzard_SocialUI"]                          = { "SocialUIFrame" },
    ["Blizzard_StableUI"]                          = { "StableFrame", "PetStableFrame" },  -- PetStableFrame: WoW Forever's
    ["Blizzard_TokenUI"]                           = { "CurrencyTransferMenu" },
    ["Blizzard_TrainerUI"]                         = { "ClassTrainerFrame" },
    ["Blizzard_TradeSkillUI"]                      = { "TradeSkillFrame" },
    ["Blizzard_Transmog"]                          = { "TransmogFrame" },
    ["Blizzard_WeeklyRewards"]                     = { "WeeklyRewardsFrame" },
    ["Blizzard_WorldMap"]                          = { "WorldMapFrame" },
    -- Midnight Housing
    ["Blizzard_HousingDashboard"]                  = { "HousingDashboardFrame" },
    ["Blizzard_HousingCornerstone"]                = { "HousingCornerstonePurchaseFrame" },
    ["Blizzard_HousingHouseFinder"]                = { "HouseFinderFrame" },
    ["Blizzard_HousingHouseSettings"]              = { "HousingHouseSettingsFrame" },
    ["Blizzard_HousingBulletinBoard"]              = { "HousingBulletinBoardFrame" },
    ["Blizzard_HousingModelPreview"]               = { "HousingModelPreviewFrame" },
    -- Delves
    ["Blizzard_DelvesCompanionConfigurationFrame"] = { "DelvesCompanionConfigurationFrame", "DelvesCompanionAbilityListFrame" },
    ["Blizzard_DelvesDifficultyPicker"]            = { "DelvesDifficultyPickerFrame" },
}

-- For these frames the drag target is a child header element, not the frame
-- itself (avoids fighting model-rotate or interior click regions).
local DRAG_HEADERS = {
    ["WorldMapFrame"] = "WorldMapTitleButton",
}

-- Extra drag handles layered ON TOP of the frame body. Used when a
-- mouse-enabled child sits over the frame and would otherwise swallow the
-- drag (e.g. the Achievement frame's floating points header). Values resolve
-- to a child frame: either a global name or a function(frame) -> child, or a
-- list of global names.
local EXTRA_DRAG_TARGETS = {
    ["AchievementFrame"] = function(frame) return frame.Header or _G["AchievementFrameHeader"] end,
    ["ContainerFrameCombinedBags"] = function(frame) return frame.TitleContainer or _G["ContainerFrameCombinedBags"] end,
    -- WoW Forever's group finder: each tab is a full window laid over the parent
    ["LFGParentFrame"] = { "LFGBrowseFrame", "LFGListingFrame", "LFGWhoListFrame" },
    -- WoW Forever's keyring (below): the bag window's title bar
    ["Keyring"] = function(frame) return frame.TitleContainer end,
}

-- WoW Forever's keyring opens in one of Blizzard's pooled bag windows
-- (ContainerFrame1..N, whichever is free), so those windows are hooked under
-- the one name "Keyring". Each hook acts only while its window shows the
-- keyring and no visible bag window comes after it: Blizzard stacks the shown
-- bags in window-number order, each on the one before, and moving the keyring
-- would carry the bags after it along. Read from that order, not from the
-- anchors, which Blizzard is rewriting while our hooks run. Bags kept shown
-- but out of sight (EUI Bags parks Blizzard's) do not count.
local KEYRING = EllesmereUI.IS_FOREVER and Enum.BagIndex and Enum.BagIndex.Keyring or nil
local KEYRING_NAME = "Keyring"

local function HoldsKeyring(frame)
    if not (frame:IsShown() and frame.MatchesBagID and frame:MatchesBagID(KEYRING)) then return false end
    local n = tonumber((frame:GetName() or ""):match("(%d+)$"))
    if not n then return false end
    for i = n + 1, NUM_CONTAINER_FRAMES or 0 do
        local other = _G["ContainerFrame" .. i]
        if other and other:IsVisible() then return false end
    end
    return true
end

-- Windows hooked under a name that is theirs only at times: name -> test.
local GATES = { [KEYRING_NAME] = HoldsKeyring }

-- Blizzard windows that normally dock beside CharacterFrame (Item Upgrade, Transmog,
-- Item Socketing, Merchant -- covers vendors like the Crest Exchange -- plus Friends,
-- Guild/Communities, and Professions, which normally sit to CharacterFrame's left with
-- CharacterFrame staying put). See the docking hook in HookFrame for why and how.
--
-- PVEFrame is deliberately NOT here: EllesmereUIBlizzardSkin_GroupFinder.lua owns that
-- pairing instead, docking CharacterFrame beside PVEFrame (rather than the reverse)
-- with room-detection that also accounts for third-party companion panels bolted onto
-- PVEFrame. Both mechanisms at once would fight: this one's plain room check knows
-- nothing of such a panel, so it could re-dock PVEFrame right on top of it the moment
-- CharacterFrame got any saved/temp Shifter position at all. PVEFrame being protected
-- already skips this module's strata/Raise writes (see the `else` branch below), so
-- leaving it entirely to GroupFinder.lua loses nothing.
local DOCKING_COMPANIONS = {
    ItemUpgradeFrame = true,
    TransmogFrame = true,
    ItemSocketingFrame = true,
    MerchantFrame = true,
    FriendsFrame = true,
    SocialUIFrame = true,
    CommunitiesFrame = true,
    ProfessionsFrame = true,
    ProfessionsBookFrame = true,
    WorldMapFrame = true,
    HousingDashboardFrame = true,
    EncounterJournal = true,
}

-- Unprotected windows that take the protected path all the same (Secured):
-- an insecure SetMovable, SetClampedToScreen, StartMoving, SetPoint, SetScale,
-- strata or Raise write of ours taints the window's tree, as it did PVEFrame's,
-- and the Guild & Communities list hands secret club data to a call allowed
-- only untainted (C_Club.SetAvatarTexture, in Mythic+ and raids). The
-- battleground scoreboard and its end-of-match window compare scores that are
-- secret during a match, and retail's end-of-match window lays out a widget set.
local SECURE_PATH = { CommunitiesFrame = true, PVPMatchScoreboard = true, PVPMatchResults = true }

-- Windows whose strata is never changed when lifted over a moved CharacterFrame
-- (Raise only): a strata change leaves the Adventure Guide's boss loot list blank,
-- and WoW Forever's Legacy Challenges list as well (Blizzard gives that list its own
-- strata, HIGH; reset to the window's it lands at frame level 4, under its page at 100).
local NO_STRATA_LIFT = { EncounterJournal = true, LegacySystemFrame = true }

-- Whether a hooked window takes the protected path: secure positioning and
-- scaling, the cursor-delta drag, position-only docking, never moved in combat.
local function Secured(frame)
    return frame:IsProtected() or GetFFD(frame)._shSecure == true
end

-------------------------------------------------------------------------------
--  Position helpers
-------------------------------------------------------------------------------
local function IsEnabled()
    return EllesmereUIDB and EllesmereUIDB.shifterEnabled or false
end

local function GetSavedPos(name)
    local db = EllesmereUIDB
    return db and db.shifterPositions and db.shifterPositions[name]
end

local function SavePos(name, point, relPoint, x, y)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not EllesmereUIDB.shifterPositions then
        EllesmereUIDB.shifterPositions = {}
    end
    EllesmereUIDB.shifterPositions[name] = {
        point = point, relPoint = relPoint, x = x, y = y,
    }
    EllesmereUI:RefreshPage(true)
end

local function GetSavedScale(name)
    local db = EllesmereUIDB
    return db and db.shifterScales and db.shifterScales[name]
end

local function SaveScale(name, scale)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not EllesmereUIDB.shifterScales then
        EllesmereUIDB.shifterScales = {}
    end
    EllesmereUIDB.shifterScales[name] = scale
end

-------------------------------------------------------------------------------
--  Secure repositioning (for PROTECTED frames)
--
--  A plain frame:SetPoint() / StartMoving() / SetMovable() called from insecure
--  addon code TAINTS the frame's execution. That is invisible on most panels,
--  but PVEFrame parents the LFGList applicant viewer, which does secret-value
--  comparisons in 12.0 -- a tainted tree throws "attempt to compare a secret
--  number" there. So protected frames are NEVER touched with those calls; we
--  run ClearAllPoints/SetPoint inside a SecureHandler restricted-environment
--  snippet instead, which executes securely and never taints the frame.
--  Parented to UIParent so self:GetParent() inside the snippet IS UIParent.
-------------------------------------------------------------------------------
local securePositioner = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
local function SecureSetPoint(frame, point, relPoint, x, y)
    if InCombatLockdown() then return false end
    securePositioner:SetFrameRef("f", frame)
    securePositioner:SetAttribute("p", point)
    securePositioner:SetAttribute("rp", relPoint)
    securePositioner:SetAttribute("x", x)
    securePositioner:SetAttribute("y", y)
    securePositioner:Execute([[
        local f = self:GetFrameRef("f")
        if not f then return end
        f:ClearAllPoints()
        f:SetPoint(self:GetAttribute("p"), self:GetParent(), self:GetAttribute("rp"), self:GetAttribute("x"), self:GetAttribute("y"))
    ]])
    return true
end

-- The same write, anchored to the frame's own parent instead of UIParent.
-- "$parent" and not a frame ref: a relative frame handed in by ref must be
-- explicitly protected (RestrictedFrames.lua), and a parent that is only
-- protected through its children is not.
local function SecureSetPointParent(frame, point, relPoint, x, y)
    if InCombatLockdown() then return false end
    securePositioner:SetFrameRef("f", frame)
    securePositioner:SetAttribute("p", point)
    securePositioner:SetAttribute("rp", relPoint)
    securePositioner:SetAttribute("x", x)
    securePositioner:SetAttribute("y", y)
    securePositioner:Execute([[
        local f = self:GetFrameRef("f")
        if not f then return end
        f:ClearAllPoints()
        f:SetPoint(self:GetAttribute("p"), "$parent", self:GetAttribute("rp"), self:GetAttribute("x"), self:GetAttribute("y"))
    ]])
    return true
end

-- Where a point sits in a box, as fractions of its width and height from the
-- bottom left corner.
local function PointFrac(p)
    local x = p:find("LEFT") and 0 or (p:find("RIGHT") and 1 or 0.5)
    local y = p:find("TOP") and 1 or (p:find("BOTTOM") and 0 or 0.5)
    return x, y
end

-- A window kept shown but anchored fully off screen, or shrunk below any
-- Shifter zoom (SCALE_MIN), is hidden on purpose by other code: leave it be.
local PARK_LIMIT = 10000
local HIDDEN_SCALE = 0.05

local function IsParked(frame)
    local p, rel, rp, x, y = frame:GetPoint(1)
    -- All five returns read secret while the frame's anchoring is: the offsets
    -- are tested before anything else is.
    if type(x) ~= "number" or type(y) ~= "number" then return false end
    if issecretvalue(x) or issecretvalue(y) or not p then return false end
    if x >= PARK_LIMIT or x <= -PARK_LIMIT or y >= PARK_LIMIT or y <= -PARK_LIMIT then
        return true
    end
    -- Only a UIParent anchor maps to a screen position without a layout walk.
    if rel == nil then rel = frame:GetParent() end
    if rel ~= UIParent then return false end
    local es, ues = frame:GetEffectiveScale() or 1, UIParent:GetEffectiveScale() or 1
    local sw, sh = (UIParent:GetWidth() or 0) * ues, (UIParent:GetHeight() or 0) * ues
    if sw <= 0 or sh <= 0 then return false end
    local w, h = (frame:GetWidth() or 0) * es, (frame:GetHeight() or 0) * es
    -- A window with no size yet has no rect to lie off screen.
    if w <= 0 or h <= 0 then return false end
    local rx, ry = PointFrac(rp or p)
    local px, py = PointFrac(p)
    local left = rx * sw + x * es - px * w
    local bottom = ry * sh + y * es - py * h
    return left >= sw or left + w <= 0 or bottom >= sh or bottom + h <= 0
end

local function IsHiddenByScale(frame)
    local s = frame:GetScale()
    return type(s) == "number" and s < HIDDEN_SCALE
end

-- Tracks park edges (a foreign SetPoint, each show) and drops our screen clamp
-- while parked (it would pull the window back). Returns parked, justReturned.
local function SyncParkState(frame)
    local ffd = GetFFD(frame)
    local parked = IsParked(frame)
    local was = ffd._shParked or false
    if parked == was then return parked, false end
    ffd._shParked = parked
    if not Secured(frame) and not ffd._shGated then
        frame:SetClampedToScreen(not parked)
    end
    return parked, not parked
end

-- Whether a window placed at its saved position would overlap CharacterFrame
-- (screen-absolute units, so Shifter scaling on either frame is accounted for).
local function SavedPosOverlaps(frame, pos, cf)
    local es, cs = frame:GetEffectiveScale() or 1, cf:GetEffectiveScale() or 1
    local ues = UIParent:GetEffectiveScale() or 1
    local cl, cr, cb, ct = cf:GetLeft(), cf:GetRight(), cf:GetBottom(), cf:GetTop()
    if not (cl and cr and cb and ct and pos.point) then return false end
    local w, h = (frame:GetWidth() or 0) * es, (frame:GetHeight() or 0) * es
    local rx, ry = PointFrac(pos.relPoint or pos.point)
    local px, py = PointFrac(pos.point)
    local left = rx * UIParent:GetWidth() * ues + (pos.x or 0) * es - px * w
    local bottom = ry * UIParent:GetHeight() * ues + (pos.y or 0) * es - py * h
    return left < cr * cs and left + w > cl * cs and bottom < ct * cs and bottom + h > cb * cs
end

-- Offset from one point of a w x h box to another: a mover saves where one
-- point of its box is, and the frame it places may hang from another (so a
-- frame that grows keeps that edge where the player put it).
local function AnchorShift(point, anchor, w, h)
    local px, py = PointFrac(point)
    local ax, ay = PointFrac(anchor)
    return (ax - px) * w, (ay - py) * h
end

local function ApplyPosition(frame, name)
    if InCombatLockdown() and Secured(frame) then return end
    if GetFFD(frame)._shParked then return end
    local pos = tempPos[frame] or GetSavedPos(name)
    if not pos or not pos.point then return end
    local ffd = GetFFD(frame)
    ffd._shIgnoreSP = true
    if Secured(frame) then
        SecureSetPoint(frame, pos.point, pos.relPoint, pos.x, pos.y)
    else
        frame:ClearAllPoints()
        frame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
        ffd._shIgnoreSP = false
        -- Other code that parks the window from its own SetPoint hook did so
        -- inside ours, unseen: an anchor that is no longer ours is read (our
        -- own spot, even off screen, stays clamped).
        local p, _, rp, x, y = frame:GetPoint(1)
        if p ~= pos.point or rp ~= pos.relPoint or x ~= pos.x or y ~= pos.y then
            SyncParkState(frame)
        end
    end
    ffd._shIgnoreSP = false
end

-------------------------------------------------------------------------------
--  The way back from a temporary move
--
--  Blizzard's panel manager places its windows at every opening; others are
--  anchored once (an opened letter) or shown without it, and would open again
--  where the move left them. _shHome holds the anchors from before the move.
--  They go back as the window closes, and only from the spot of the move
--  (_shMoved): a window other code has placed since stays there. The restricted
--  path anchors to UIParent alone, so a secured window goes back only to one
--  point on it.
-------------------------------------------------------------------------------
local function AtSpot(frame, pos)
    local p, _, rp, x, y = frame:GetPoint(1)
    if not pos or type(x) ~= "number" or issecretvalue(x) or issecretvalue(y) then return false end
    return p == pos.point and rp == pos.relPoint
        and math.abs(x - pos.x) < 0.01 and math.abs(y - pos.y) < 0.01
end

-- A window's bottom left corner, or nil while it has no rect or a secret one.
local function Corner(frame)
    local l, b = frame:GetLeft(), frame:GetBottom()
    if issecretvalue(l) or issecretvalue(b) then return nil end
    return l, b
end

-- The anchors a window stands on, or nil while the game keeps them secret.
local function ReadAnchors(frame)
    local list = {}
    for i = 1, frame:GetNumPoints() do
        local p, rel, rp, x, y = frame:GetPoint(i)
        if issecretvalue(x) or issecretvalue(y) then return nil end
        list[i] = { p, rel, rp, x, y }
    end
    return list
end

-- Puts a window back on anchors read before (never a secured one).
local function StandOn(frame, anchors)
    local ffd = GetFFD(frame)
    ffd._shIgnoreSP = true
    frame:ClearAllPoints()
    for _, h in ipairs(anchors) do frame:SetPoint(h[1], h[2], h[3], h[4], h[5]) end
    ffd._shIgnoreSP = false
end

-- Called before a temporary move. A gated window needs none: Blizzard places its bags at every opening.
local function NoteHome(frame, name)
    local ffd = GetFFD(frame)
    if GATES[name] or tempPos[frame] or AtSpot(frame, ffd._shMoved) then return end
    ffd._shHome = nil
    local home = ReadAnchors(frame)
    if not home then return end
    if Secured(frame) and not (#home == 1 and home[1][2] == UIParent) then return end
    ffd._shHome = home
end

local function GoHome(frame, name)
    local ffd = GetFFD(frame)
    if tempPos[frame] or not ffd._shHome then return end
    if InCombatLockdown() and Secured(frame) then
        ns.CombatQueue.Defer("ShifterHome" .. name, function() GoHome(frame, name) end)
        return
    end
    local home, moved = ffd._shHome, ffd._shMoved
    ffd._shHome, ffd._shMoved = nil, nil
    if not AtSpot(frame, moved) then return end
    if Secured(frame) then
        local h = home[1]
        ffd._shIgnoreSP = true
        SecureSetPoint(frame, h[1], h[3], h[4], h[5])
        ffd._shIgnoreSP = false
    else
        StandOn(frame, home)
    end
end

-------------------------------------------------------------------------------
--  Scaling (Shift+Scroll = permanent, Ctrl+Scroll = temporary)
--
--  Same protection split as positioning: non-protected frames take a plain
--  SetScale, protected frames are scaled inside the SecureHandler snippet so
--  the write cannot taint by construction. Position offsets are stored in
--  frame-local units, so on a scale change the active offsets are multiplied
--  by oldScale/newScale and re-applied -- the frame stays visually put.
-------------------------------------------------------------------------------
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 2, 0.1

local function SecureSetScale(frame, scale)
    if InCombatLockdown() then return false end
    securePositioner:SetFrameRef("f", frame)
    securePositioner:SetAttribute("s", scale)
    securePositioner:Execute([[
        local f = self:GetFrameRef("f")
        if f then f:SetScale(self:GetAttribute("s")) end
    ]])
    return true
end

local function SetShifterScale(frame, scale)
    -- Guard the SetScale reentry hook (below) so our own re-scale never
    -- recurses -- mirrors the _shIgnoreSP guard used for SetPoint.
    local ffd = GetFFD(frame)
    ffd._shIgnoreSS = true
    local ok
    if Secured(frame) then
        ok = SecureSetScale(frame, scale)
    else
        frame:SetScale(scale)
        ok = true
    end
    ffd._shIgnoreSS = false
    return ok
end

-- OnShow / init restore: temp > saved > (original, if we scaled it earlier).
local function ApplyScale(frame, name)
    if InCombatLockdown() and Secured(frame) then return end
    local ffd = GetFFD(frame)
    if ffd._shParked or IsHiddenByScale(frame) then return end
    local target = tempScale[frame] or GetSavedScale(name)
    if target then
        if ffd._shOrigScale == nil then ffd._shOrigScale = frame:GetScale() end
        ffd._shScaled = true
    else
        if not (ffd._shScaled and ffd._shOrigScale) then return end
        target = ffd._shOrigScale
        ffd._shScaled = nil
    end
    if math.abs(frame:GetScale() - target) < 0.001 then return end
    SetShifterScale(frame, target)
end

-- The zoom a window's saved spot is in units of: the one it opens at, which
-- under a temporary zoom is not the one it wears.
local function RestScale(frame, name)
    if tempScale[frame] then return GetSavedScale(name) or GetFFD(frame)._shOrigScale end
    return frame:GetScale()
end

-- Saves the spot a window was dropped at, measured at the zoom it wears. Under a
-- temporary zoom the spot as measured holds it until it closes.
local function SaveDrop(frame, name, p, rp, x, y)
    local temp = tempScale[frame]
    local k = temp and temp / RestScale(frame, name) or 1
    SavePos(name, p, rp, x * k, y * k)
    tempPos[frame] = temp and { point = p, relPoint = rp, x = x, y = y } or nil
    GetFFD(frame)._shHome = nil  -- it has a spot of its own now
end

local function ApplyScaleStep(frame, name, delta, mode)
    if InCombatLockdown() and Secured(frame) then return end
    local ffd = GetFFD(frame)
    if ffd._shOrigScale == nil then ffd._shOrigScale = frame:GetScale() end
    local oldS, restS = frame:GetScale(), RestScale(frame, name)
    local cur = tempScale[frame] or GetSavedScale(name) or oldS
    local new = math.floor((cur + SCALE_STEP * delta) * 100 + 0.5) / 100
    if new < SCALE_MIN then new = SCALE_MIN elseif new > SCALE_MAX then new = SCALE_MAX end
    if new == cur and math.abs(oldS - new) < 0.005 then return end
    if not SetShifterScale(frame, new) then return end
    ffd._shScaled = true
    if mode ~= "save" then NoteHome(frame, name) end

    -- Keep the frame visually in place: rescale whichever position table is
    -- (or becomes) active, then re-apply it.
    local ratio, savedRatio = oldS / new, restS / new
    -- With NO stored position, Blizzard's panel manager re-seats the scaled window on
    -- its next layout pass (first tab switch) and it visibly jumps. Zooming therefore
    -- claims the seat like dragging does: capture the current visual spot
    -- (center-based, frame-local units at the NEW scale) so the pin holds it.
    local function CaptureCenter()
        local fcx, fcy = frame:GetCenter()
        local ucx, ucy = UIParent:GetCenter()
        if not fcx or not ucx then return nil end
        local es = frame:GetEffectiveScale()
        local ues = UIParent:GetEffectiveScale()
        return (fcx * es - ucx * ues) / es, (fcy * es - ucy * ues) / es
    end
    if mode == "save" then
        SaveScale(name, new)
        tempScale[frame] = nil
        local saved = GetSavedPos(name)
        if saved then
            SavePos(name, saved.point, saved.relPoint, saved.x * savedRatio, saved.y * savedRatio)
        elseif not tempPos[frame] then
            local cx, cy = CaptureCenter()
            if cx then SavePos(name, "CENTER", "CENTER", cx, cy) end
        end
        if tempPos[frame] then
            tempPos[frame].x = tempPos[frame].x * ratio
            tempPos[frame].y = tempPos[frame].y * ratio
        end
    else
        tempScale[frame] = new
        if tempPos[frame] then
            tempPos[frame].x = tempPos[frame].x * ratio
            tempPos[frame].y = tempPos[frame].y * ratio
        else
            local saved = GetSavedPos(name)
            if saved then
                tempPos[frame] = {
                    point = saved.point, relPoint = saved.relPoint,
                    x = saved.x * savedRatio, y = saved.y * savedRatio,
                }
            else
                local cx, cy = CaptureCenter()
                if cx then
                    tempPos[frame] = {
                        point = "CENTER", relPoint = "CENTER", x = cx, y = cy,
                    }
                end
            end
        end
    end
    ApplyPosition(frame, name)
end

-------------------------------------------------------------------------------
--  Scroll-wheel capture overlay
--
--  No Blizzard frame ever gets EnableMouseWheel (input-state writes are the
--  exact call class that tainted PVEFrame). Instead one overlay frame of our
--  own sits over the hovered registered panel while Shift/Ctrl is held and
--  takes the wheel. EnableMouse stays false so clicks (and the existing
--  drag hooks) pass straight through; with no modifier held it is hidden and
--  costs nothing.
-------------------------------------------------------------------------------
local wheelTarget, wheelTargetName
local wheelOverlay = CreateFrame("Frame", nil, UIParent)
wheelOverlay:Hide()
wheelOverlay:EnableMouse(false)
wheelOverlay:EnableMouseWheel(true)
wheelOverlay:SetFrameStrata("TOOLTIP")

-- True zero cost while no registered panel is open: the wheel machinery is
-- armed by panel VISIBILITY. WheelArm.shown counts visible registry frames
-- (OnShow/OnHide hooks installed in HookFrame); the 0<->1 edges register and
-- unregister MODIFIER_STATE_CHANGED itself, so with every panel closed a
-- modifier press never enters Lua and the overlay (with its 10Hz poll) stays
-- hidden. The drag path needs none of this -- its hooks are click-driven.
-- One table = one file-scope local; Sync/Note defined below UpdateWheelOverlay.
local WheelArm = { shown = 0 }

local function FindWheelTarget()
    for i = 1, #hookedFrames do
        local e = hookedFrames[i]
        if e.frame:IsVisible() and e.frame:IsMouseOver() and not (e.gate and not e.gate(e.frame)) then
            return e.frame, e.name
        end
    end
end

local function UpdateWheelOverlay()
    if WheelArm.shown == 0
       or not (IsEnabled() and (IsShiftKeyDown() or IsControlKeyDown())) then
        wheelTarget, wheelTargetName = nil, nil
        wheelOverlay:Hide()
        return
    end
    local f, name = FindWheelTarget()
    wheelTarget, wheelTargetName = f, name
    wheelOverlay:ClearAllPoints()
    if f then
        wheelOverlay:SetAllPoints(f)
        wheelOverlay:EnableMouseWheel(true)
    else
        -- Parked but shown: the OnUpdate keeps polling so hovering onto a
        -- panel AFTER pressing the modifier still arms the wheel.
        wheelOverlay:SetSize(1, 1)
        wheelOverlay:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -20, -20)
        wheelOverlay:EnableMouseWheel(false)
    end
    wheelOverlay:Show()
end

do
    local acc = 0
    wheelOverlay:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + elapsed
        if acc < 0.1 then return end
        acc = 0
        UpdateWheelOverlay()
    end)
end

wheelOverlay:SetScript("OnMouseWheel", function(_, delta)
    local frame, name = wheelTarget, wheelTargetName
    if not frame or not IsEnabled() then return end
    if IsShiftKeyDown() then
        ApplyScaleStep(frame, name, delta, "save")
    elseif IsControlKeyDown() then
        ApplyScaleStep(frame, name, delta, "temp")
    end
end)

-- Arm/disarm the modifier listener from the visible-panel count. IsEnabled is
-- re-read here, so count edges while the feature is toggled off keep the
-- listener down, and the mid-session enable path (InitShifter tail) re-arms
-- even with a panel already open. UpdateWheelOverlay runs on both edges: on
-- arm a modifier may already be held as the panel opens; on disarm its head
-- gate parks the overlay.
function WheelArm.Sync()
    if not eventFrame then return end
    if WheelArm.shown > 0 and IsEnabled() then
        eventFrame:RegisterEvent("MODIFIER_STATE_CHANGED")
    else
        eventFrame:UnregisterEvent("MODIFIER_STATE_CHANGED")
    end
    UpdateWheelOverlay()
end

function WheelArm.Note(delta)
    local was = WheelArm.shown
    local now = was + delta
    if now < 0 then now = 0 end
    WheelArm.shown = now
    if (was == 0) ~= (now == 0) then WheelArm.Sync() end
end

-------------------------------------------------------------------------------
--  Cursor-delta drag (for PROTECTED frames)
--
--  We can't StartMoving a protected frame without tainting it, so for those we
--  track the cursor ourselves and reposition the frame live via SecureSetPoint
--  each update. Position is stored center-relative to UIParent (scale-clean).
--  Only one protected frame can be dragged at a time.
-------------------------------------------------------------------------------
local secureDrag = {}  -- { frame, name, mode, slack, cursorX, cursorY, startX, startY, curX, curY }
local secureDragUpdater = CreateFrame("Frame")
secureDragUpdater:Hide()

local function StopSecureDrag()
    secureDragUpdater:Hide()
    local frame = secureDrag.frame
    if not frame then return end
    if secureDrag.curX then
        if secureDrag.mode == "save" then
            SaveDrop(frame, secureDrag.name, "CENTER", "CENTER", secureDrag.curX, secureDrag.curY)
        else
            tempPos[frame] = { point = "CENTER", relPoint = "CENTER", x = secureDrag.curX, y = secureDrag.curY }
        end
    end
    secureDrag.frame = nil
end

secureDragUpdater:SetScript("OnUpdate", function()
    local frame = secureDrag.frame
    if not frame then secureDragUpdater:Hide(); return end
    if InCombatLockdown() then StopSecureDrag(); return end
    local cx, cy = GetCursorPosition()
    -- Until the cursor moves the press is a click: nothing to place or to save.
    if not secureDrag.curX and math.abs(cx - secureDrag.cursorX) <= secureDrag.slack
        and math.abs(cy - secureDrag.cursorY) <= secureDrag.slack then return end
    local es = frame:GetEffectiveScale()
    local ues = UIParent:GetEffectiveScale()
    local ucx, ucy = UIParent:GetCenter()
    local newScreenX = secureDrag.startX + (cx - secureDrag.cursorX)
    local newScreenY = secureDrag.startY + (cy - secureDrag.cursorY)
    -- Keep the frame's center on screen (protected frames skip SetClampedToScreen).
    local sw, sh = GetScreenWidth() * ues, GetScreenHeight() * ues
    if newScreenX < 0 then newScreenX = 0 elseif newScreenX > sw then newScreenX = sw end
    if newScreenY < 0 then newScreenY = 0 elseif newScreenY > sh then newScreenY = sh end
    local x = (newScreenX - ucx * ues) / es
    local y = (newScreenY - ucy * ues) / es
    secureDrag.curX, secureDrag.curY = x, y
    local ffd = GetFFD(frame)
    ffd._shIgnoreSP = true
    SecureSetPoint(frame, "CENTER", "CENTER", x, y)
    ffd._shIgnoreSP = false
end)

local function StartSecureDrag(frame, name, mode, slack)
    local fcx, fcy = frame:GetCenter()
    if not fcx then return end
    local es = frame:GetEffectiveScale()
    secureDrag.frame = frame
    secureDrag.name = name
    secureDrag.mode = mode
    secureDrag.slack = slack
    secureDrag.cursorX, secureDrag.cursorY = GetCursorPosition()
    secureDrag.startX, secureDrag.startY = fcx * es, fcy * es
    secureDrag.curX, secureDrag.curY = nil, nil
    secureDragUpdater:Show()
end

-------------------------------------------------------------------------------
--  Companion re-dock on CharacterFrame changes.
--
--  Each DOCKING_COMPANIONS frame only re-evaluates its own docked position
--  when ITS OWN OnShow/SetPoint fires -- never when CharacterFrame itself
--  moves or rescales. So a companion (WorldMap, Guild/Communities, PVEFrame,
--  etc.) that's already open and correctly docked goes stale the moment
--  CharacterFrame is scaled or repositioned afterward, since nothing tells
--  it to re-check. Every companion registers its ShouldDock/DockToCharacter-
--  Frame closures here as it's hooked; CharacterFrame's own SetPoint/SetScale
--  (hooked separately below) walks this list and re-docks anything that
--  should currently be docked, closing that gap.
-------------------------------------------------------------------------------
local dockedCompanions = {}

local function RedockCompanions()
    for i = 1, #dockedCompanions do
        local c = dockedCompanions[i]
        if c.frame:IsShown() and c.shouldDock() then
            if c.liftStrata and not Secured(c.frame) then c.frame:SetFrameStrata("DIALOG") end
            c.dock()
            if not Secured(c.frame) then c.frame:Raise() end
        end
    end
end

-------------------------------------------------------------------------------
--  Hook a single frame
-------------------------------------------------------------------------------
local function HookFrame(frame, name)
    local ffd = GetFFD(frame)
    if ffd._shHooked then return end
    ffd._shHooked = true
    -- A gated window (GATES) is Shifter's only while its test passes.
    local gate = GATES[name]
    local function Off() return gate ~= nil and not gate(frame) end
    hookedFrames[#hookedFrames + 1] = { frame = frame, name = name, gate = gate }

    if SECURE_PATH[name] then ffd._shSecure = true end
    -- Lifted over a moved CharacterFrame by strata and Raise, or by Raise alone (NO_STRATA_LIFT).
    local liftStrata = not NO_STRATA_LIFT[name]

    -- A secured window shown, placed or scaled by Blizzard in combat keeps
    -- Blizzard's spot and zoom (the restricted path is closed until combat
    -- ends); once it ends, Resume gives it ours while it is still open and
    -- Shifter still on (owner pick 2026-11-29: else a zoom or drag right after
    -- combat measured from Blizzard's zoom and the saved spot drifted; the
    -- battleground end-of-match window opens by itself, often mid-fight).
    -- Built once per secured window (assigned below, once the dock is known);
    -- Later queues it only for a window with a spot, a zoom or a dock of ours.
    local resumeKey, Resume
    local ShouldDock, DockToCharacterFrame
    local function Later()
        if not Resume then return end
        if tempPos[frame] or GetSavedPos(name) or tempScale[frame] or GetSavedScale(name)
            or ffd._shScaled or DockToCharacterFrame then
            ns.CombatQueue.Defer(resumeKey, Resume)
        end
    end

    -- Wheel arming rides panel visibility (WheelArm.Note): registry frames
    -- are all top-level closable panels, so OnShow/OnHide track exactly the
    -- IsVisible state FindWheelTarget tests. A frame hooked while already
    -- open (LoD addon load, /reload with the map up) counts immediately.
    -- A gated window counts only while it is Shifter's (an ordinary bag
    -- does not arm the wheel): from its show, or from the SetPoint that
    -- places it once the bag after it closes; it comes off as it hides.
    local Count
    if gate then
        Count = function()
            if not ffd._shCounted and gate(frame) then
                ffd._shCounted = true
                WheelArm.Note(1)
            end
        end
        frame:HookScript("OnShow", Count)
        frame:HookScript("OnHide", function()
            if ffd._shCounted then
                ffd._shCounted = nil
                WheelArm.Note(-1)
            end
        end)
        if frame:IsShown() then Count() end
    else
        frame:HookScript("OnShow", function() WheelArm.Note(1) end)
        frame:HookScript("OnHide", function() WheelArm.Note(-1) end)
        if frame:IsShown() then WheelArm.Note(1) end
    end

    -- Non-protected frames use the cheap native StartMoving path. Protected frames
    -- (and SECURE_PATH windows) are NEVER made movable / SetMovable'd / StartMoving'd /
    -- SetPoint'd by insecure code (it taints them); they drag via the secure
    -- cursor-delta path above. SetMovable is only needed for StartMoving, so they
    -- skip it entirely.
    ffd._shParked = IsParked(frame)
    -- A gated window also shows Blizzard's other bags: it keeps its own clamp
    -- (here, in SyncParkState, InitShifter and _ShutdownShifter).
    ffd._shGated = gate ~= nil
    if not Secured(frame) then
        frame:SetMovable(true)
        if not gate then
            -- The clamp the window had before us, handed back while Shifter is off
            -- (_ShutdownShifter). No clamp on a parked window: it would pull it
            -- back into view.
            ffd._shClampWas = frame:IsClampedToScreen() and true or false
            frame:SetClampedToScreen(not ffd._shParked)
        end
    end

    local dragging  -- non-protected only: "save" | "temp" | nil
    local downL, downB, downAnchors, downSlack  -- where it stood at the press; the move that counts

    local function AttachDrag(dragTarget)
        if not dragTarget or not dragTarget.HookScript then return end
        dragTarget:HookScript("OnMouseDown", function(_, button)
            if not IsEnabled() then return end
            if button ~= "LeftButton" then return end
            if Off() then return end
            if InCombatLockdown() and Secured(frame) then return end
            local noShift = EllesmereUIDB and EllesmereUIDB.shifterNoShift
            local mode
            if IsShiftKeyDown() or (noShift and not IsControlKeyDown()) then
                mode = "save"
            elseif IsControlKeyDown() then
                mode = "temp"
            else
                return
            end
            -- A press that moves nothing is a click. With a modifier every move
            -- counts; without one a hand that shakes a little still clicks.
            local slack = (IsShiftKeyDown() or IsControlKeyDown()) and 0.5 or 3
            if mode == "temp" then NoteHome(frame, name) end
            if Secured(frame) then
                StartSecureDrag(frame, name, mode, slack)
            else
                dragging = mode
                downL, downB = Corner(frame)
                downAnchors, downSlack = ReadAnchors(frame), slack
                frame:StartMoving()
            end
        end)

        dragTarget:HookScript("OnMouseUp", function(_, button)
            if button ~= "LeftButton" then return end
            if Secured(frame) then
                if secureDrag.frame == frame then StopSecureDrag() end
                return
            end
            if not dragging then return end
            frame:StopMovingOrSizing()
            frame:SetUserPlaced(false)
            local p, _, rp, x, y = frame:GetPoint(1)
            local l, b = Corner(frame)
            if p and l and downL and math.abs(l - downL) <= downSlack
                and math.abs(b - downB) <= downSlack then
                -- A click: back on its own anchors, which StartMoving replaced.
                if downAnchors then StandOn(frame, downAnchors) end
            elseif p then
                if dragging == "save" then
                    SaveDrop(frame, name, p, rp, x, y)
                else
                    tempPos[frame] = {
                        point = p, relPoint = rp, x = x, y = y,
                    }
                end
            end
            -- A drag ends with no SetPoint call, and a secured companion docks
            -- by an absolute position: dock the open ones beside it again.
            if name == "CharacterFrame" then RedockCompanions() end
            dragging = nil
        end)
    end

    -- Primary drag target (header child or the frame itself)
    local headerName = DRAG_HEADERS[name]
    AttachDrag((headerName and _G[headerName]) or frame)

    -- Extra handles layered on top of the frame body
    local extra = EXTRA_DRAG_TARGETS[name]
    if type(extra) == "table" then
        for _, child in ipairs(extra) do AttachDrag(_G[child]) end
    elseif extra then
        AttachDrag(type(extra) == "function" and extra(frame) or _G[extra])
    end

    frame:HookScript("OnShow", function()
        if not IsEnabled() then return end
        if Off() then return end
        -- A window parked or brought back by anything but a SetPoint (all
        -- points, a size, a new UI scale) reads right from here on.
        SyncParkState(frame)
        if InCombatLockdown() and Secured(frame) then Later(); return end
        -- Scale first: stored position offsets are frame-local units, so the
        -- pin only lands right once the final scale is in effect.
        ApplyScale(frame, name)
        ApplyPosition(frame, name)
    end)

    frame:HookScript("OnHide", function()
        if not IsEnabled() then return end
        if secureDrag.frame == frame then StopSecureDrag() end
        ffd._shMoved = tempPos[frame] or ffd._shMoved
        tempPos[frame] = nil
        tempScale[frame] = nil
        -- The whole UI going out of sight (Alt+Z, a cinematic) closes no window.
        if UIParent:IsVisible() then GoHome(frame, name) end
    end)

    -- Item Upgrade / Transmog / Item Socketing / Merchant (covers vendors like the
    -- Crest Exchange) dock beside CharacterFrame. Blizzard's own docking math assumes
    -- CharacterFrame sits at its default screen position; once Shifter has
    -- CharacterFrame pinned somewhere else that math falls apart and the companion
    -- ends up wherever Blizzard's now- wrong calculation put it -- frequently right on
    -- top of CharacterFrame's pinned spot, and since CharacterFrame's skin forces it
    -- to "HIGH" strata while these default to "MEDIUM", it then renders buried
    -- underneath. Docks left by default (matching Blizzard's normal layout), falling
    -- back to whichever side actually has room -- otherwise SetClampedToScreen just
    -- snaps it back onto CharacterFrame regardless of which side we pick. A companion
    -- with its own pin keeps it unless that spot would overlap the moved CharacterFrame
    -- (whichever window moved last); then it docks beside it instead.
    if DOCKING_COMPANIONS[name] then
        local defaultStrata = frame:GetFrameStrata()
        ShouldDock = function()
            -- Protected frames (PVEFrame) still dock -- but position-only,
            -- through the SecureSetPoint branch below; their strata/Raise
            -- touches are skipped in the OnShow/OnHide hooks (insecure writes
            -- taint a protected tree -- the PVEFrame SetMovable incident).
            if ffd._shParked then return false end
            local cf = _G.CharacterFrame
            if not (cf and cf:IsShown() and (tempPos[cf] or GetSavedPos("CharacterFrame"))) then return false end
            local own = tempPos[frame] or GetSavedPos(name)
            return not own or SavedPosOverlaps(frame, own, cf)
        end
        DockToCharacterFrame = function()
            local cf = _G.CharacterFrame
            local margin = 4
            -- Compare available room in SCREEN-ABSOLUTE units. cf's edges are in CF's
            -- effective-scale space and this frame's width is in its own; raw mixing
            -- picks the wrong side (and mis-places the protected dock below) the moment
            -- either frame is Shifter-scaled -- which is the headline scenario here.
            local cs = cf:GetEffectiveScale() or 1
            local es = frame:GetEffectiveScale() or 1
            local ues = UIParent:GetEffectiveScale() or 1
            local wAbs = (frame:GetWidth() or 0) * es
            local leftRoom = (cf:GetLeft() or 0) * cs
            local rightRoom = (GetScreenWidth() or 0) * ues - (cf:GetRight() or 0) * cs
            local dockLeft = leftRoom >= wAbs + margin * es or leftRoom >= rightRoom
            if Secured(frame) then
                -- Plain SetPoint on a protected frame (e.g. PVEFrame) taints it -- same
                -- reason SecureSetPoint exists for saved/dragged positions above.
                -- SecureSetPoint only anchors relative to UIParent, so convert the dock
                -- target into a UIParent-CENTER offset, with every coordinate
                -- normalized through its own frame's effective scale (screen-absolute
                -- space) before dividing back into this frame's units.
                if InCombatLockdown() then return end
                local hAbs = (frame:GetHeight() or 0) * es
                local absCenterX
                if dockLeft then
                    absCenterX = leftRoom - margin * es - wAbs / 2
                else
                    absCenterX = (cf:GetRight() or 0) * cs + margin * es + wAbs / 2
                end
                local absCenterY = (cf:GetTop() or 0) * cs - hAbs / 2
                local ucx, ucy = UIParent:GetCenter()
                if ucx and es > 0 then
                    SecureSetPoint(frame, "CENTER", "CENTER",
                        (absCenterX - ucx * ues) / es,
                        (absCenterY - ucy * ues) / es)
                end
            else
                ffd._shIgnoreSP = true
                frame:ClearAllPoints()
                if dockLeft then
                    frame:SetPoint("TOPRIGHT", cf, "TOPLEFT", -margin, 0)
                else
                    frame:SetPoint("TOPLEFT", cf, "TOPRIGHT", margin, 0)
                end
                ffd._shIgnoreSP = false
            end
        end
        frame:HookScript("OnHide", function()
            -- Strata writes are INSECURE: on a protected frame (PVEFrame)
            -- they taint its whole tree, exactly like the SetMovable call
            -- that caused the original secret-value incident. Skip them.
            if liftStrata and not Secured(frame) then frame:SetFrameStrata(defaultStrata) end
        end)
        frame:HookScript("OnShow", function()
            if not IsEnabled() then return end
            if ShouldDock() then
                -- The strata raise only matters when the companion OVERLAPS
                -- CharacterFrame -- a docked frame no longer does. Protected
                -- frames therefore get position-only docking; strata and
                -- Raise are insecure writes that would taint their tree.
                if liftStrata and not Secured(frame) then frame:SetFrameStrata("DIALOG") end
                DockToCharacterFrame()
                if not Secured(frame) then frame:Raise() end
            end
        end)
        dockedCompanions[#dockedCompanions + 1] = { frame = frame, shouldDock = ShouldDock,
            dock = DockToCharacterFrame, liftStrata = liftStrata }
    elseif name == "CharacterFrame" then
        -- CharacterFrame itself isn't a companion, but every companion's dock
        -- is relative to IT -- so a scale or position change here is exactly
        -- what leaves already-open companions stale (see RedockCompanions).
        hooksecurefunc(frame, "SetPoint", function()
            if IsEnabled() then RedockCompanions() end
        end)
        hooksecurefunc(frame, "SetScale", function()
            if IsEnabled() then RedockCompanions() end
        end)
    else
        -- Any other Shifter-managed window can end up rendered underneath a
        -- Shifter-pinned CharacterFrame purely because CharacterFrame's skin forces it
        -- to "HIGH" strata -- not because it's meant to dock beside CharacterFrame
        -- (unlike DOCKING_COMPANIONS, this never touches position, just strata).
        -- Applies generically to every other Shifter-hooked frame so newly discovered
        -- cases don't need a hardcoded entry. Protected frames are skipped:
        -- SetFrameStrata and Raise are still INSECURE writes, and on a protected frame
        -- they taint its whole tree (the PVEFrame SetMovable incident) -- those stay at
        -- Blizzard strata, possibly buried but never tainted.
        local defaultStrata = frame:GetFrameStrata()
        frame:HookScript("OnHide", function()
            -- A gated window is handed back only after a lift of ours, so an
            -- ordinary bag's close writes nothing.
            if gate and not ffd._shLifted then return end
            ffd._shLifted = nil
            if liftStrata and not Secured(frame) then frame:SetFrameStrata(defaultStrata) end
        end)
        frame:HookScript("OnShow", function()
            if not IsEnabled() then return end
            if Secured(frame) or ffd._shParked or Off() then return end
            local cf = _G.CharacterFrame
            if cf and cf:IsShown() and (tempPos[cf] or GetSavedPos("CharacterFrame")) then
                if liftStrata then
                    frame:SetFrameStrata("DIALOG")
                    ffd._shLifted = true
                end
                frame:Raise()
            end
        end)
    end

    if Secured(frame) then
        resumeKey = "ShifterResume" .. name
        Resume = function()
            if not (IsEnabled() and frame:IsShown()) or Off() then return end
            if secureDrag.frame == frame then return end
            if SyncParkState(frame) then return end
            ApplyScale(frame, name)
            if DockToCharacterFrame and ShouldDock() then
                DockToCharacterFrame()
            else
                ApplyPosition(frame, name)
            end
        end
    end

    hooksecurefunc(frame, "SetPoint", function()
        if not IsEnabled() then return end
        if ffd._shIgnoreSP then return end
        if Off() then return end
        if Count then Count() end
        local parked, returned = SyncParkState(frame)
        if parked then return end
        if secureDrag.frame == frame then return end  -- don't fight an active drag
        if InCombatLockdown() and Secured(frame) then Later(); return end
        -- Back on screen: scale was left alone while parked, restore it first.
        if returned then ApplyScale(frame, name) end
        if DockToCharacterFrame and ShouldDock() then
            DockToCharacterFrame()
            return
        end
        if tempPos[frame] or GetSavedPos(name) then
            ApplyPosition(frame, name)
        end
    end)

    -- Re-assert the user's scale whenever Blizzard (or anything) changes it in place.
    -- Some windows rescale themselves on a state change with no hide/show to fire the
    -- OnShow restore -- e.g. the crafting order window resets its scale when you submit
    -- an order, so a scaled window snapped back. Only re-assert for frames the user has
    -- actually scaled; guarded so our own re-scale can't recurse.
    hooksecurefunc(frame, "SetScale", function()
        if not IsEnabled() then return end
        if ffd._shIgnoreSS then return end
        if Off() then return end
        if InCombatLockdown() and Secured(frame) then Later(); return end
        if tempScale[frame] or GetSavedScale(name) then
            ApplyScale(frame, name)
        end
    end)

    -- If the frame is already visible, apply saved scale + position now
    if frame:IsVisible() and not Off() then
        ApplyScale(frame, name)
        ApplyPosition(frame, name)
    end
end

local function TryHook(name)
    -- WoW Forever's Gamepad interface style: no panel hooks (see InitShifter).
    if EllesmereUI.PadGamepadUI() then return end
    local frame = _G[name]
    if frame and frame.HookScript then HookFrame(frame, name) end
end

-- Windows of our own modules that are built after login (Forever Essentials'
-- classic spellbook and talent window): each module hands its window over by
-- name as it builds it, and an enable later in the session hooks the ones
-- already handed over. Placed at once, since such a window can first open in
-- combat, when a protected one cannot be moved.
local adopted = {}

local function HookAdopted(name)
    if EllesmereUI.PadGamepadUI() then return end
    local frame = _G[name]
    if not (frame and frame.HookScript) then return end
    HookFrame(frame, name)
    if not InCombatLockdown() then
        ApplyScale(frame, name)
        ApplyPosition(frame, name)
    end
end

function EllesmereUI._ShifterAdopt(name)
    if adopted[name] then return end
    adopted[name] = true
    if IsEnabled() then HookAdopted(name) end
end

-------------------------------------------------------------------------------
--  Loot windows via Unlock Mode movers
--
--  The Bonus Roll window and the group loot roll container cannot be made
--  drag-movable: their top-level frames take no mouse input, and Blizzard
--  re-anchors them through SetPoint on every show and re-layout
--  (GroupLootContainer_Update anchors each roll frame, the bottom managed
--  column's Layout anchors the container). Instead each gets a mover in
--  Unlock Mode. The mover drags a proxy frame we own; the saved position
--  reaches the Blizzard window through the shared frame placer
--  (EllesmereUI.SetFramePlacer), which puts it back after every Blizzard
--  SetPoint (the container as the column's layout returns, before it is
--  drawn) and writes nothing on the Blizzard frame. No script hook either:
--  the windows show inside
--  GroupLootContainer_Update, and code run from their OnShow would leave the
--  rest of that update, the managed column layout, under our taint.
--  Protected or forbidden frames are skipped entirely, and no mouse state is
--  ever touched. A window is claimed only while the feature is on and it has
--  a saved position.
--
--  AlertFrame is the anchor every toast banner stacks up from (loot and
--  currency toasts, achievements, gold, recipes, Trading Post activities).
--  Blizzard anchors it once in XML and never again, so the placement made
--  when it is claimed is what moves it. Its own rect is a bare anchor rather
--  than a toast-sized box, so its mover uses a fixed size (fixedSize).
--
--  The capture bars ride the same recipe under the battleground switch and
--  overlay toggle they share with the flag carriers below (switch, hideKey):
--  UIWidgetBelowMinimapContainerFrame, the
--  first frame of the right managed column, holds the bars Blizzard shows
--  under the minimap (battleground capture bars, other objective bars). The
--  column grows as bars come and go, so it hangs from its mover's top edge
--  (anchor), with a fixed mover box to measure from.
-------------------------------------------------------------------------------
local LOOT_WINDOWS = {
    { name = "BonusRollFrame",     key = "EUI_BonusRoll",   label = "Bonus Roll",   order = 640, defW = 330, defH = 120, defY = 240 },
    -- The Loot Rolls list replaces Blizzard's roll popups, so its own mover
    -- stands in for this one while it is in use (replaced). The saved spot stays
    -- and is back in use once Loot Rolls is turned off.
    { name = "GroupLootContainer", key = "EUI_GroupLoot",   label = "Group Loot",   order = 641, defW = 300, defH = 80,  defY = 340,
      replaced = function()
          local LR = EllesmereUI._LootRolls
          return LR and LR.InUse() or false
      end },
    { name = "AlertFrame",         key = "EUI_AlertToasts", label = "Alert Toasts", order = 642, defW = 300, defH = 100, defY = 160, fixedSize = true },
    { name = "UIWidgetBelowMinimapContainerFrame", key = "EUI_CaptureBars", label = "Capture Bars", order = 644,
      defW = 230, defH = 60, defPos = { "TOPRIGHT", "TOPRIGHT", -20, -260 }, fixedSize = true, anchor = "TOP",
      switch = "shifterBattlegroundUnlock", hideKey = "shifterBattlegroundHideOverlays",
      subtitle = "Disable the Battleground Frames overlays in Shifter once done positioning" },
}

local lootProxies = {}
local lootPlacers = {}  -- name -> placement callback, built once per window
local lootClaimed = {}  -- name -> true while our placement claim is registered

local function LootEnabled(info)
    local db = EllesmereUIDB
    return db and db[info.switch or "shifterLootUnlock"] or false
end

local function GetLootPos(name)
    local db = EllesmereUIDB
    return db and db.shifterLootPositions and db.shifterLootPositions[name]
end

local function SaveLootPos(name, point, relPoint, x, y)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not EllesmereUIDB.shifterLootPositions then
        EllesmereUIDB.shifterLootPositions = {}
    end
    EllesmereUIDB.shifterLootPositions[name] = {
        point = point, relPoint = relPoint, x = x, y = y,
    }
end

-- The live Blizzard frame, once loaded. The placer refuses protected,
-- forbidden and anchor-restricted frames itself (secret-safe), so such a
-- window is never claimed.
local function LootFrame(name)
    local frame = _G[name]
    if type(frame) == "table" then return frame end
end

-- The saved spot while the feature is on; nil leaves the window to the next
-- placement owner, or to Blizzard's own anchor.
local function LootPlacer(info)
    local name = info.name
    local fn = lootPlacers[name]
    if not fn then
        fn = function()
            if not LootEnabled(info) then return nil end
            local pos = GetLootPos(name)
            if not pos then return nil end
            local anchor = info.anchor
            if anchor then
                local dx, dy = AnchorShift(pos.point, anchor, info.defW, info.defH)
                return anchor, UIParent, pos.relPoint, pos.x + dx, pos.y + dy
            end
            return pos.point, UIParent, pos.relPoint, pos.x, pos.y
        end
        lootPlacers[name] = fn
    end
    return fn
end

-- Drops our claim: the placer hands the window to the next owner, or back to
-- Blizzard's last anchor.
local function ReleaseLootWindow(name)
    if not lootClaimed[name] then return end
    lootClaimed[name] = nil
    local frame = LootFrame(name)
    if frame then EllesmereUI.SetFramePlacer(frame, "shifter", nil) end
end

-- Claims the window while the feature is on and a position is saved, and
-- places it this frame; releases it otherwise.
local function SyncLootWindow(info)
    local name = info.name
    if not (LootEnabled(info) and GetLootPos(name)) then
        ReleaseLootWindow(name)
        return
    end
    local frame = LootFrame(name)
    if not frame then return end
    if not lootClaimed[name] then
        if not EllesmereUI.SetFramePlacer(frame, "shifter", LootPlacer(info)) then return end
        lootClaimed[name] = true
    end
    EllesmereUI.RequestFramePlacement(frame)
end

-- The proxy sits at the saved position, or at the window's default spot.
local function PlaceLootProxy(proxy, info)
    local pos = GetLootPos(info.name)
    proxy:ClearAllPoints()
    if pos then
        proxy:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    elseif info.defPos then
        local d = info.defPos
        proxy:SetPoint(d[1], UIParent, d[2], d[3], d[4])
    else
        proxy:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, info.defY)
    end
end

-- Hidden rect-only ghost the unlock mover attaches to; never visible.
local function EnsureLootProxy(info)
    local proxy = lootProxies[info.name]
    if proxy then return proxy end
    proxy = CreateFrame("Frame", nil, UIParent)
    proxy:Hide()
    proxy:SetSize(info.defW, info.defH)
    PlaceLootProxy(proxy, info)
    lootProxies[info.name] = proxy
    return proxy
end

-- Each window by its own switch: claimed while it is on with a saved spot,
-- released otherwise.
local function InitLootWindows()
    for i = 1, #LOOT_WINDOWS do
        SyncLootWindow(LOOT_WINDOWS[i])
    end
end

local function RegisterLootUnlockElements()
    local MK = EllesmereUI.MakeUnlockElement
    if not MK or not EllesmereUI.RegisterUnlockElements then return end
    local elements = {}
    for i = 1, #LOOT_WINDOWS do
        local info = LOOT_WINDOWS[i]
        elements[#elements + 1] = MK({
            key   = info.key,
            label = info.label,
            group = "Quality of Life",
            order = info.order,
            noResize          = true,
            noAnchorTarget    = true,
            noAnchorTo        = true,
            noSizeMatchTarget = true,
            -- Loot movers position hidden proxies, so their overlays linger
            -- until the user turns them off: brown tint + reminder subtitle
            -- to tell them apart from live-frame movers.
            moverBg  = { r = 0.165, g = 0.11, b = 0.055 },
            subtitle = info.subtitle or "Disable Loot unlock mode overlays in Shifter once done positioning",
            isHidden = function()
                if not LootEnabled(info) or not _G[info.name] then return true end
                if info.replaced and info.replaced() then return true end
                -- "Hide Unlock Mode Overlays": the movers stay out of unlock
                -- mode but saved positions keep applying (the placer claim
                -- never depends on the movers existing).
                return EllesmereUIDB and EllesmereUIDB[info.hideKey or "shifterLootHideOverlays"] or false
            end,
            getFrame = function()
                return EnsureLootProxy(info)
            end,
            getSize = function()
                if info.fixedSize then return info.defW, info.defH end
                local frame = _G[info.name]
                local w = frame and frame.GetWidth and frame:GetWidth() or 0
                local h = frame and frame.GetHeight and frame:GetHeight() or 0
                if not w or w < 20 then w = info.defW end
                if not h or h < 20 then h = info.defH end
                return w, h
            end,
            savePos = function(_, point, relPoint, x, y)
                SaveLootPos(info.name, point, relPoint, x, y)
                PlaceLootProxy(EnsureLootProxy(info), info)
                SyncLootWindow(info)
            end,
            loadPos = function()
                local pos = GetLootPos(info.name)
                if pos then
                    return { point = pos.point, relPoint = pos.relPoint, x = pos.x, y = pos.y }
                end
                return nil
            end,
            clearPos = function()
                if EllesmereUIDB and EllesmereUIDB.shifterLootPositions then
                    EllesmereUIDB.shifterLootPositions[info.name] = nil
                end
                local proxy = lootProxies[info.name]
                if proxy then PlaceLootProxy(proxy, info) end
                ReleaseLootWindow(info.name)
            end,
            applyPos = function()
                PlaceLootProxy(EnsureLootProxy(info), info)
                SyncLootWindow(info)
            end,
        })
    end
    EllesmereUI:RegisterUnlockElements(elements, "EllesmereUIQoL")
end

-------------------------------------------------------------------------------
--  Blizzard Top Bar Event Text (UIWidgetTopCenterContainerFrame) via an
--  Unlock Mode mover -- the loot-window recipe (hidden proxy + mover, no
--  script hook, no mouse state ever touched) with ONE substitution: every
--  position write on the live frame runs through SecureSetPoint, never the
--  shared frame placer. The container hosts encounter and scenario
--  status-bar widgets whose Blizzard code compares SECRET values in
--  instanced combat; an insecure ClearAllPoints/SetPoint would taint that
--  tree and throw "attempt to compare a secret number" (see Secure
--  repositioning above). The plain SetPoint writes the loot windows take are
--  safe only because their subtrees never touch secrets.
--
--  Blizzard anchors the container once in XML (TOP of UIParent, 0, -15, on
--  both clients) and never again in normal play, and it keeps that anchor
--  through hide and show. So the saved spot is written once, shown or not,
--  and again only when something else calls the container's SetPoint (a
--  secure post-hook; the restricted environment's SetPoint never reaches
--  it). SecureSetPoint bails in combat: a missed write waits for the
--  module's combat queue, which decides again what to write.
-------------------------------------------------------------------------------
local TOPBAR_NAME = "UIWidgetTopCenterContainerFrame"
local TOPBAR_KEY, TOPBAR_LABEL = "EUI_TopBarEventText", "Top Bar Event Text"
local TOPBAR_DEFW, TOPBAR_DEFH, TOPBAR_DEFY = 400, 60, -120
local TOPBAR_HOMEY = -15  -- Blizzard's own anchor: TOP of UIParent at this y

local topBarProxy
local topBarHooked = false
local topBarMoved = false  -- our anchor is on the container
local topBarWriting = false  -- our own secure write is running

local function TopBarEnabled()
    return EllesmereUIDB and EllesmereUIDB.shifterTopBarUnlock or false
end

local function GetTopBarPos()
    return EllesmereUIDB and EllesmereUIDB.shifterTopBarPos
end

local function SaveTopBarPos(point, relPoint, x, y)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    EllesmereUIDB.shifterTopBarPos = { point = point, relPoint = relPoint, x = x, y = y }
end

-- Returns the live Blizzard frame only when it is safe to reposition. A
-- secret answer (ObjectSecurity aspect) counts as unsafe.
local function TopBarFrame()
    local frame = _G[TOPBAR_NAME]
    if type(frame) ~= "table" or not frame.IsForbidden then return nil end
    local v = frame:IsForbidden()
    if issecretvalue(v) or v then return nil end
    v = frame:IsProtected()
    if issecretvalue(v) or v then return nil end
    return frame
end

-- Our saved spot while the feature is on; otherwise Blizzard's own anchor,
-- and only while ours is still on the container. SECURE writes only (see
-- block comment); false = in combat, so the queue decides again later.
local function SyncTopBar()
    local frame = TopBarFrame()
    if not frame then return end
    local pos = TopBarEnabled() and GetTopBarPos()
    if not pos and not topBarMoved then return end
    local ok
    topBarWriting = true
    if pos then
        ok = SecureSetPoint(frame, pos.point, pos.relPoint, pos.x, pos.y)
    else
        ok = SecureSetPoint(frame, "TOP", "TOP", 0, TOPBAR_HOMEY)
    end
    topBarWriting = false
    if ok then
        topBarMoved = pos and true or false
    else
        ns.CombatQueue.Defer("ShifterTopBar", SyncTopBar)
    end
end

local function HookTopBar()
    if topBarHooked then return end
    local frame = TopBarFrame()
    if not frame then return end
    topBarHooked = true
    -- Something else anchored the container: our spot goes back on while the
    -- feature is on; otherwise that anchor stands and ours is gone. The
    -- restricted environment's SetPoint is the C method, so our own write
    -- does not reach this hook; the guard stops a loop should it ever do so.
    hooksecurefunc(frame, "SetPoint", function()
        if topBarWriting then return end
        if TopBarEnabled() and GetTopBarPos() then
            SyncTopBar()
        else
            topBarMoved = false
        end
    end)
end

-- Hidden rect-only ghost the unlock mover attaches to; never visible.
local function EnsureTopBarProxy()
    if topBarProxy then return topBarProxy end
    topBarProxy = CreateFrame("Frame", nil, UIParent)
    topBarProxy:Hide()
    topBarProxy:SetSize(TOPBAR_DEFW, TOPBAR_DEFH)
    local pos = GetTopBarPos()
    if pos then
        topBarProxy:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    else
        topBarProxy:SetPoint("TOP", UIParent, "TOP", 0, TOPBAR_DEFY)
    end
    return topBarProxy
end

local function RegisterTopBarUnlockElement()
    local MK = EllesmereUI.MakeUnlockElement
    if not MK or not EllesmereUI.RegisterUnlockElements then return end
    EllesmereUI:RegisterUnlockElements({
        MK({
            key   = TOPBAR_KEY,
            label = TOPBAR_LABEL,
            group = "Quality of Life",
            order = 643,
            noResize          = true,
            noAnchorTarget    = true,
            noAnchorTo        = true,
            noSizeMatchTarget = true,
            moverBg  = { r = 0.165, g = 0.11, b = 0.055 },
            subtitle = "Disable the Top Bar Event Text overlay in Shifter once done positioning",
            isHidden = function()
                if not TopBarEnabled() or not _G[TOPBAR_NAME] then return true end
                -- "Hide Unlock Mode Overlay": mover stays out of unlock mode
                -- but the saved position keeps applying (the secure write and
                -- its SetPoint post-hook never depend on the mover existing).
                return EllesmereUIDB and EllesmereUIDB.shifterTopBarHideOverlay or false
            end,
            getFrame = EnsureTopBarProxy,
            -- Bare/dynamic rect (empty without widgets): fixed mover box.
            getSize = function()
                return TOPBAR_DEFW, TOPBAR_DEFH
            end,
            savePos = function(_, point, relPoint, x, y)
                SaveTopBarPos(point, relPoint, x, y)
                local proxy = EnsureTopBarProxy()
                proxy:ClearAllPoints()
                proxy:SetPoint(point, UIParent, relPoint, x, y)
                HookTopBar()
                SyncTopBar()
            end,
            loadPos = function()
                local pos = GetTopBarPos()
                if pos then
                    return { point = pos.point, relPoint = pos.relPoint, x = pos.x, y = pos.y }
                end
                return nil
            end,
            clearPos = function()
                if EllesmereUIDB then EllesmereUIDB.shifterTopBarPos = nil end
                local proxy = topBarProxy
                if proxy then
                    proxy:ClearAllPoints()
                    proxy:SetPoint("TOP", UIParent, "TOP", 0, TOPBAR_DEFY)
                end
                SyncTopBar()
            end,
            applyPos = function()
                local pos = GetTopBarPos()
                local proxy = EnsureTopBarProxy()
                proxy:ClearAllPoints()
                if pos then
                    proxy:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
                else
                    proxy:SetPoint("TOP", UIParent, "TOP", 0, TOPBAR_DEFY)
                end
                SyncTopBar()
            end,
        }),
    }, "EllesmereUIQoL")
end

-- Exposed for the options toggle (mid-session enable without /reload)
function EllesmereUI._InitShifterTopBar()
    HookTopBar()
    SyncTopBar()
end

-- Exposed for the options toggle, which turns the setting off first: the
-- container gets Blizzard's own anchor back (after combat if need be) and the
-- post-hook goes dormant through the TopBarEnabled gate.
function EllesmereUI._DisableShifterTopBar()
    SyncTopBar()
end

-------------------------------------------------------------------------------
--  Battleground flag carriers (ArenaEnemyMatchFramesContainer, the column of
--  Blizzard's carrier frames) via an Unlock Mode mover. The carriers are
--  SECURE unit buttons, so the column is protected and the frame placer
--  refuses it: every write on it runs through the restricted environment, out
--  of combat (one asked for in combat waits for the module's combat queue).
--  That is enough, because Blizzard anchors the column once in XML (TOPRIGHT
--  of its parent, -10, 0) and never again: the right managed column lays out
--  that parent, not the column. The parent keeps the column's height, so the
--  managed column still leaves the room the carriers took. The column hangs
--  from its mover's top-right corner, as from Blizzard's own anchor, so a
--  carrier who comes or goes never moves the others. Hidden proxy + mover, no
--  script hook, no mouse state ever touched.
-------------------------------------------------------------------------------
local CARRIER = {
    name = "ArenaEnemyMatchFramesContainer",
    w = 150, h = 160,                              -- the mover box, about four carriers
    defPos = { "TOPRIGHT", "TOPRIGHT", -40, -320 }, -- the mover before a first save
    moved = false,                                 -- our anchor is on the column
}

-- The battleground switch, shared with the capture bars.
function CARRIER.On()
    return EllesmereUIDB and EllesmereUIDB.shifterBattlegroundUnlock or false
end

function CARRIER.Pos()
    return EllesmereUIDB and EllesmereUIDB.shifterCarrierPos
end

-- The live column, unless forbidden (a secret answer counts as forbidden).
function CARRIER.Frame()
    local frame = _G[CARRIER.name]
    if type(frame) ~= "table" or not frame.IsForbidden then return nil end
    local v = frame:IsForbidden()
    if issecretvalue(v) or v then return nil end
    return frame
end

-- Our spot while the feature is on; otherwise Blizzard's own anchor, and only
-- while ours is still on the column.
function CARRIER.Sync()
    local frame = CARRIER.Frame()
    if not frame then return end
    local pos = CARRIER.On() and CARRIER.Pos()
    if not pos and not CARRIER.moved then return end
    local ok
    if pos then
        local dx, dy = AnchorShift(pos.point, "TOPRIGHT", CARRIER.w, CARRIER.h)
        ok = SecureSetPoint(frame, "TOPRIGHT", pos.relPoint, pos.x + dx, pos.y + dy)
    else
        ok = SecureSetPointParent(frame, "TOPRIGHT", "TOPRIGHT", -10, 0)
    end
    if ok then
        CARRIER.moved = pos and true or false
    else
        ns.CombatQueue.Defer("ShifterCarriers", CARRIER.Sync)
    end
end

-- Hidden rect-only ghost the unlock mover attaches to; never visible. It sits
-- at the saved spot, or at the default one.
function CARRIER.PlaceProxy()
    local proxy = CARRIER.proxy
    if not proxy then
        proxy = CreateFrame("Frame", nil, UIParent)
        proxy:Hide()
        proxy:SetSize(CARRIER.w, CARRIER.h)
        CARRIER.proxy = proxy
    end
    local pos = CARRIER.Pos()
    local d = CARRIER.defPos
    proxy:ClearAllPoints()
    if pos then
        proxy:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    else
        proxy:SetPoint(d[1], UIParent, d[2], d[3], d[4])
    end
    return proxy
end

function CARRIER.Register()
    local MK = EllesmereUI.MakeUnlockElement
    if not MK or not EllesmereUI.RegisterUnlockElements then return end
    EllesmereUI:RegisterUnlockElements({
        MK({
            key   = "EUI_FlagCarriers",
            label = "Flag Carriers",
            group = "Quality of Life",
            order = 645,
            noResize          = true,
            noAnchorTarget    = true,
            noAnchorTo        = true,
            noSizeMatchTarget = true,
            moverBg  = { r = 0.165, g = 0.11, b = 0.055 },
            subtitle = "Disable the Battleground Frames overlays in Shifter once done positioning",
            isHidden = function()
                if not CARRIER.On() or not _G[CARRIER.name] then return true end
                return EllesmereUIDB and EllesmereUIDB.shifterBattlegroundHideOverlays or false
            end,
            getFrame = function()
                return CARRIER.proxy or CARRIER.PlaceProxy()
            end,
            -- The column's own rect changes with every carrier: fixed box.
            getSize = function()
                return CARRIER.w, CARRIER.h
            end,
            savePos = function(_, point, relPoint, x, y)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.shifterCarrierPos = { point = point, relPoint = relPoint, x = x, y = y }
                CARRIER.PlaceProxy()
                CARRIER.Sync()
            end,
            loadPos = function()
                local pos = CARRIER.Pos()
                if pos then
                    return { point = pos.point, relPoint = pos.relPoint, x = pos.x, y = pos.y }
                end
                return nil
            end,
            clearPos = function()
                if EllesmereUIDB then EllesmereUIDB.shifterCarrierPos = nil end
                CARRIER.PlaceProxy()
                CARRIER.Sync()
            end,
            applyPos = function()
                CARRIER.PlaceProxy()
                CARRIER.Sync()
            end,
        }),
    }, "EllesmereUIQoL")
end

-- Exposed for the options toggle: on, the column takes the saved spot; off,
-- Blizzard's own anchor comes back (after combat if need be).
function EllesmereUI._SyncShifterCarriers()
    CARRIER.Sync()
end

-------------------------------------------------------------------------------
--  Event-driven initialization
-------------------------------------------------------------------------------
local pendingAddons = {}
eventFrame = CreateFrame("Frame")

local function InitShifter()
    -- WoW Forever's Gamepad interface style drives Blizzard panels through its
    -- own D-pad focus and binding stack. Our hooks run inside a panel's show
    -- chain, so a panel opened from the radial menu leaves that stack tainted
    -- and the next gamepad Back gets a protected call blocked (Blizzard's
    -- forbidden popup then freezes the client). Dragging needs a mouse anyway,
    -- so nothing is hooked while that style is on (false on retail).
    if EllesmereUI.PadGamepadUI() then return end
    -- A re-enable: windows hooked before (HookFrame skips them) read their park
    -- state again and take Shifter's clamp back.
    for i = 1, #hookedFrames do
        local frame = hookedFrames[i].frame
        local ffd = GetFFD(frame)
        ffd._shParked = IsParked(frame)
        if not Secured(frame) and not ffd._shGated then frame:SetClampedToScreen(not ffd._shParked) end
    end
    for i = 1, #PRELOADED do
        TryHook(PRELOADED[i])
    end
    if KEYRING then
        for i = 1, NUM_CONTAINER_FRAMES or 0 do
            local frame = _G["ContainerFrame" .. i]
            if frame and frame.HookScript then HookFrame(frame, KEYRING_NAME) end
        end
    end
    for addon, frames in pairs(ADDON_FRAMES) do
        if C_AddOns.IsAddOnLoaded(addon) then
            for i = 1, #frames do TryHook(frames[i]) end
        else
            pendingAddons[addon] = frames
        end
    end
    if next(pendingAddons) then
        eventFrame:RegisterEvent("ADDON_LOADED")
    end
    for name in pairs(adopted) do HookAdopted(name) end
    -- Scroll-wheel scaling: the modifier listener is owned by WheelArm.Sync
    -- and registered ONLY while a registered panel is open -- with everything
    -- closed a modifier press never enters Lua. Called here (not just on
    -- count edges) so a mid-session enable with a panel already open arms.
    WheelArm.Sync()
end

eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        if IsEnabled() then InitShifter() end
        RegisterLootUnlockElements()
        InitLootWindows()
        RegisterTopBarUnlockElement()
        if TopBarEnabled() then EllesmereUI._InitShifterTopBar() end
        CARRIER.Register()
        if CARRIER.On() then CARRIER.Sync() end
    elseif event == "ADDON_LOADED" then
        local frames = pendingAddons[arg1]
        if frames then
            pendingAddons[arg1] = nil
            for i = 1, #frames do TryHook(frames[i]) end
            if not next(pendingAddons) then
                self:UnregisterEvent("ADDON_LOADED")
            end
        end
    elseif event == "MODIFIER_STATE_CHANGED" then
        UpdateWheelOverlay()
    end
end)

-- Exposed for the options toggle (mid-session enable without /reload)
function EllesmereUI._InitShifter()
    InitShifter()
end

-- Exposed for the options toggle (mid-session disable). Stops the modifier
-- key listener, parks the wheel overlay and hands each window back the screen
-- clamp it had before it was hooked; re-enable re-runs InitShifter, which
-- registers the event again and clamps again. Frame hooks are irreversible and
-- stay installed, but every hook body bails first-line while disabled.
function EllesmereUI._ShutdownShifter()
    eventFrame:UnregisterEvent("MODIFIER_STATE_CHANGED")
    UpdateWheelOverlay()
    for i = 1, #hookedFrames do
        local frame = hookedFrames[i].frame
        local was = GetFFD(frame)._shClampWas
        if was ~= nil and not Secured(frame) then frame:SetClampedToScreen(was) end
    end
end

-- Exposed for the options reset button (positions AND zoom)
function EllesmereUI._ResetShifterPositions()
    if EllesmereUIDB then
        EllesmereUIDB.shifterPositions = nil
        EllesmereUIDB.shifterLootPositions = nil
        EllesmereUIDB.shifterTopBarPos = nil
        EllesmereUIDB.shifterCarrierPos = nil
        EllesmereUIDB.shifterScales = nil
    end
    wipe(tempPos)
    wipe(tempScale)
    -- No saved spots remain: the loot windows, the capture bars, the top bar
    -- and the flag carriers take Blizzard's own anchors back.
    for i = 1, #LOOT_WINDOWS do
        ReleaseLootWindow(LOOT_WINDOWS[i].name)
    end
    SyncTopBar()
    CARRIER.Sync()
end

-- Exposed for the options toggle (mid-session enable without /reload)
function EllesmereUI._InitShifterLootWindows()
    InitLootWindows()
end

-- Exposed for the options toggle, which turns its setting off first. The
-- windows it governs go to the next placement owner, or back to Blizzard's
-- own anchors; the capture bars follow the battleground switch.
function EllesmereUI._DisableShifterLootWindows()
    InitLootWindows()
end
