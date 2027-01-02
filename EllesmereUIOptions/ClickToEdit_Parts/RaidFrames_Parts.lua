if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/RaidFrames_Parts.lua
--  Click to Edit Anything: the elements and parts of Raid & Party Frames
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  Elements: the unit buttons of the raid, the Extra Frames, the party, the
--  pets and the Friendly Boss group, each linked to its frame size row on its
--  own tab; the party portraits and the party target frames as holders (they
--  sit beside the party frames, so the hover reaches them there); and the
--  links of the four Unlock Mode elements. While the options show a preview of
--  the raid or party (drawn in place of the real frames, which are then at
--  alpha 0, or docked beside the panel), its frames are offered as those
--  elements too, with the parts they draw (not the group numbers and
--  debuff icons).
--  Parts: the texts of the text engine, the indicators, the Top Name Bar and
--  its name, the power bar, the absorb strips and fills on the health bar,
--  the raid's group numbers, the portrait, the party targets and the Player
--  Group Label's text, each opening its own row on the Raid or Party tab.
--  Texts count by their drawn extent, never by a wider anchored box.
--  The debuff icons are offered one by one from the mouse focus (the engine's
--  focus entries, DebuffFocus below; 2026-11-30, tester feedback): the game's
--  aura containers draw them on buttons whose shown state reads secret, around
--  a container frame that stays 1 x 1, so no region is what they draw. The
--  Debuff Manager tiles, the Buff Manager indicators and the dispel overlay
--  are still left out.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIRaidFrames"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local NS = EllesmereUI._ModuleNS[FOLDER]
local IsSecret = EllesmereUI.IsSecret
local type, pcall, rawget = type, pcall, rawget

local PAGE_RAID, PAGE_PARTY = "Frames", "Party"
local EMPTY = {}

-------------------------------------------------------------------------------
--  Settings: the options' SKey / SVal
-------------------------------------------------------------------------------
local function SKey(party, key)
    local sec = party and NS._PARTY_KEY_SECTION and NS._PARTY_KEY_SECTION[key]
    if sec and NS._IsPartySectionCustom and NS._IsPartySectionCustom(sec) then return "party_" .. key end
    return key
end

local function SVal(party, key, def)
    local p = NS.db.profile
    local sk = SKey(party, key)
    if sk ~= key then
        local v = p[sk]
        if v ~= nil then return v end
    end
    local v = p[key]
    if v ~= nil then return v end
    return def
end

-- A party section synced with the raid settings lies under a cover on the Party
-- tab: its rows in use are the Raid tab's.
local function PageOf(party, section)
    return party and not NS._PartySearchExclude(section) and PAGE_PARTY or PAGE_RAID
end

-- A text's drawn extent inside its anchored box (the engine's span helper).
local function TextSpan(fs) return CTE.TextExtent(fs) end

-------------------------------------------------------------------------------
--  A button's state and its settings view
-------------------------------------------------------------------------------
-- Frame data of a raid or party preview frame: it keeps the fields a real
-- button has in its frame data on itself, most with a leading underscore
-- (_power for power). One read-through table per preview frame, made as the
-- frame is first gathered.
local pvData = {}
local function PreviewData(f)
    local d = pvData[f]
    if not d then
        d = setmetatable({}, { __index = function(_, k)
            local v = rawget(f, k)
            if v == nil then v = rawget(f, "_" .. k) end
            return v
        end })
        pvData[f] = d
    end
    return d
end
local function FrameData(f) return pvData[f] or NS.GetFFD(f) end

-- Boss and pet buttons keep their texts in a state of the boss frames file;
-- every other button's state is its frame data.
local FB_KEYS = { ["rf.pet"] = true, ["rf.petOwner"] = true, ["rf.boss"] = true }

-- Whether f is a preview pet (one pool for the raid and the party preview).
local function PreviewPet(f)
    local PF = NS._PF
    local pv = PF and PF.pv
    if pv then
        for i = 1, #pv do
            if pv[i] == f then return true end
        end
    end
    return false
end

-- The text state and the settings view the button is drawn from.
local function TextState(ctx)
    local f = ctx.frame
    if FB_KEYS[ctx.key] then
        local FB = NS._FB
        local st = FB and FB.txs and FB.txs[f]
        if st and PreviewPet(f) then
            return st, NS._partyPvActive and NS._scaledPartyProxy or NS._scaledProfile
        end
        return st, st and st._txS
    end
    local d = FrameData(f)
    return d, d._isParty and NS._scaledPartyProxy or (d._isExtra and NS._scaledExtraProxy) or NS._scaledProfile
end

-- The frame data and view of a raid, extra or party button (the indicators' LiveS).
local function UnitState(ctx)
    local d = FrameData(ctx.frame)
    return d, d._isParty and NS._scaledPartyProxy or (d._isExtra and NS._scaledExtraProxy) or NS._scaledProfile
end

-- Whether a view is the party's; nil for a view that is none of the three.
local function Mode(v)
    if v == nil then return nil end
    if v == NS._scaledPartyProxy then return true end
    if v == NS._scaledProfile or v == NS._scaledExtraProxy then return false end
    return nil
end

-- The row of a unit button's part on its own tab.
local function UnitNav(section, row)
    return function(ctx)
        local _, v = UnitState(ctx)
        return FOLDER, PageOf(Mode(v), section), section, row
    end
end

-------------------------------------------------------------------------------
--  Elements and their links: each frame opens its own size row
-------------------------------------------------------------------------------
-- The raid size tier the raid frames take now: its own size row (the options
-- build it as the tier's label and " Frame Width"), else the 20 Man row.
local TIERS = { 10, 15, 25, 30, 40 }
local TIER_ROWS = { [10] = "10 Man Frame Width", [15] = "15 Man Frame Width", [25] = "25 Man Frame Width",
    [30] = "30 Man Frame Width", [40] = "40 Man Frame Width" }
local function RaidSizeRow()
    local ov = NS._activeTierOverride
    local ovs = ov and NS.db.profile.raidSizeOverrides
    if type(ovs) == "table" then
        for i = 1, #TIERS do
            if ovs[TIERS[i]] == ov then return TIER_ROWS[TIERS[i]] end
        end
    end
    return "20 Man Frame Width"
end
-- A preview frame: the row of the size its Preview Size shows. The container's
-- link asks with its own frame, never a preview's.
local function RaidSizeNav(ctx)
    local row
    if ctx and pvData[ctx.frame] then
        row = TIER_ROWS[NS._pvTierKey] or "20 Man Frame Width"
    else
        row = RaidSizeRow()
    end
    return FOLDER, PAGE_RAID, "FRAME SIZES", row
end

-- The party frames' size: Frame Scale under the Party Frames style, else Frame Width.
local function PartySizeNav(kit)
    if kit then return FOLDER, PAGE_PARTY, "FRAME STYLE", "Frame Scale" end
    return FOLDER, PAGE_PARTY, "FRAMES", "Frame Width"
end

-- The frames of a preview that is up, added to out after its n entries.
local function AddPreview(out, n, list, on)
    if on and list then
        for i = 1, #list do
            n = n + 1
            out[n] = list[i]
            PreviewData(list[i])
        end
    end
    return n
end
local function Trim(out, n)
    for i = #out, n + 1, -1 do out[i] = nil end
    return out
end
local function Append(out, n, list)
    if list then
        for i = 1, #list do
            n = n + 1
            out[n] = list[i]
        end
    end
    return n
end

-- The raid's own buttons (the Extra Frames copies are an element of their own),
-- the party buttons, pets, party targets and portraits, each with the preview's
-- while one is up: lists refilled in place on every gather. The preview comes
-- first (the engine reads a capped number of frames per element).
local raidList, partyList, petList, targetList, portraitList = {}, {}, {}, {}, {}
local function RaidButtons()
    local all = NS._allButtons
    local n = AddPreview(raidList, 0, NS.previewFrames, NS.previewActive and NS.previewActive())
    local pv = n > 0
    if all then
        local GetFFD = NS.GetFFD
        for i = 1, #all do
            local b = all[i]
            -- Beside a preview only the buttons on screen: the grouped and the
            -- merged header's together would run past the engine's cap.
            if not GetFFD(b)._isExtra and not (pv and not b:IsVisible()) then
                n = n + 1
                raidList[n] = b
            end
        end
    end
    return Trim(raidList, n)
end
local function PartyButtons()
    local n = AddPreview(partyList, 0, NS._partyPvFrames, NS._partyPvActive)
    return Trim(partyList, Append(partyList, n, NS._partyAllButtons))
end
-- The preview pets and targets are hidden while no preview shows them.
local function PetButtons()
    local PF = NS._PF
    if not PF then return EMPTY end
    return Trim(petList, Append(petList, Append(petList, 0, PF.pv), PF.buttons))
end
local function PartyTargets()
    return Trim(targetList, Append(targetList, Append(targetList, 0, NS._PT_pvFrames), NS._partyTargetFrames))
end
local function Portraits()
    local all, n = NS._partyAllButtons, 0
    local pv = NS._partyPvActive and NS._partyPvFrames
    if pv then
        for i = 1, #pv do
            local bd = pv[i].pt
            if bd then
                n = n + 1
                portraitList[n] = bd
            end
        end
    end
    if all then
        local GetFFD = NS.GetFFD
        for i = 1, #all do
            local bd = GetFFD(all[i]).pt
            if bd then
                n = n + 1
                portraitList[n] = bd
            end
        end
    end
    return Trim(portraitList, n)
end

-- Pets: the pet group shows for the party or the raid on screen; Beside Owner
-- pets are the Party tab's, a preview pet the previewed tab's.
local function PetNav(ctx)
    local PF = NS._PF
    local party
    if PreviewPet(ctx.frame) then
        party = NS._partyPvActive
    else
        party = PF and PF.Ctx and PF.Ctx() == "party"
    end
    return FOLDER, PageOf(party, "PET FRAMES"), "PET FRAMES", "Extra Width"
end

-- secretAlpha: a unit button's range fade is SetAlphaFromBoolean on a range
-- the game keeps secret for units whose identity it withholds (follower
-- dungeon NPCs, story raid allies, often any member inside an instance), and
-- it never reaches 0 (Out of Range Alpha's floor is 10%), so a secret alpha
-- there still draws the frame (the engine's ScreenRect, tester feedback
-- 2026-11-30: NPC party and raid frames were never offered).
local elements = {
    { id = "rf.raid", label = "Raid Frames", frames = RaidButtons, nav = RaidSizeNav, secretAlpha = true },
    { id = "rf.extra", label = "Extra Frames", secretAlpha = true,
      frames = function() local XF = NS._XF; return XF and XF.buttons or EMPTY end,
      nav = { module = FOLDER, page = PAGE_RAID, section = "EXTRA FRAMES", highlight = "Extra Width" } },
    { id = "rf.party", label = "Party Frames", secretAlpha = true,
      frames = PartyButtons,
      nav = function(ctx) return PartySizeNav(FrameData(ctx.frame).kit and true or false) end },
    { id = "rf.pet", label = "Pet Frames", secretAlpha = true,
      frames = PetButtons, nav = PetNav },
    { id = "rf.petOwner", label = "Pet Frames", secretAlpha = true,
      frames = function() local PF = NS._PF; return PF and PF.ownerButtons or EMPTY end,
      nav = { module = FOLDER, page = PAGE_PARTY, section = "PET FRAMES", highlight = "Extra Width" } },
    { id = "rf.boss", label = "Friendly Boss Group", secretAlpha = true,
      frames = function() local FB = NS._FB; return FB and FB.buttons or EMPTY end,
      nav = { module = FOLDER, page = PAGE_RAID, section = "FRIENDLY BOSS FRAMES", highlight = "Extra Width" } },
    -- Holders: offered only through their parts (the frame is the part).
    { id = "rf.portrait", label = "Party Frames", holder = true, frames = Portraits,
      secretAlpha = function(bd) return bd:GetParent() end,  -- the party button fades
      nav = { module = FOLDER, page = PAGE_PARTY, section = "PORTRAIT", highlight = "Size" } },
    { id = "rf.partyTarget", label = "Party Frames", holder = true,
      frames = PartyTargets,
      secretAlpha = function(f) return f:GetParent() end,  -- the party button fades
      nav = { module = FOLDER, page = PAGE_PARTY, section = "PARTY TARGETS", highlight = "Width" } },
}

local links = {
    -- The containers are the movers' footprints (four groups, the party's full
    -- size): holders, so their empty cells are never offered; the buttons carry
    -- the size rows and the group numbers stay parts.
    { key = "RF_RaidFrames", holder = true, nav = RaidSizeNav },
    { key = "RF_PartyFrames", holder = true, nav = function() return PartySizeNav(NS.RF_PartyKit() and true or false) end },
    { key = "RF_HealerMana", nav = { module = FOLDER, page = PAGE_RAID, section = "EXTRAS", highlight = "Healer Mana Display" } },
    { key = "RF_PlayerGroup", nav = { module = FOLDER, page = PAGE_RAID, section = "EXTRAS", highlight = "Player Group Label" } },
}

local TEXT_ELS = { "rf.raid", "rf.extra", "rf.party", "rf.pet", "rf.petOwner", "rf.boss" }
local UNIT_ELS = { "rf.raid", "rf.extra", "rf.party" }

local parts = {}

-------------------------------------------------------------------------------
--  Texts: one part per text of the engine (ns.RF_TEXTS), opening the Text
--  Display tile of its position
-------------------------------------------------------------------------------

local function LevelDefault() return NS.RF_LEVEL_DEFAULT or "none" end

local function PosOf(party, t)
    if t.kind == "level" then return SVal(party, t.pos, LevelDefault()) end
    return SVal(party, t.pos, "center")
end

local function TextPart(i, t)
    return {
        id = "rf.text." .. t.id, label = t.label, element = TEXT_ELS, span = TextSpan,
        find = function(_, ctx)
            local st = TextState(ctx)
            local p = st and st._txL
            if not (p and p.bySlot and p.bySlot[i]) then return nil end
            return st._tx and st._tx[i]
        end,
        -- The tile of the text's position (several texts may share one).
        nav = function(ctx)
            local _, v = TextState(ctx)
            local party = Mode(v)
            if party == nil then return nil end
            local labels = EllesmereUI.POSITION_GRID_VALUES
            return FOLDER, PageOf(party, "TEXT DISPLAY"), "TEXT DISPLAY", labels and labels[PosOf(party, t)]
        end,
    }
end

local texts = NS.RF_TEXTS
if type(texts) == "table" then
    for i = 1, #texts do parts[#parts + 1] = TextPart(i, texts[i]) end
end

-------------------------------------------------------------------------------
--  Indicators (raid, extra and party buttons)
-------------------------------------------------------------------------------
-- The role icon sits on the Top Name Bar while Attach Role Icons holds it
-- there.
local function RoleAttached(v)
    return v.roleIconOnNameBar and v.topNameBarEnabled and true or false
end
local function RoleNav(ctx)
    local _, v = UnitState(ctx)
    local party = Mode(v)
    if v and RoleAttached(v) then return FOLDER, PageOf(party, "TOP NAME BAR"), "TOP NAME BAR", "Attach Role Icons" end
    return FOLDER, PageOf(party, "INDICATORS"), "INDICATORS", "Role Position"
end

-- The role icon, or its text while Role Text shows the role in words.
parts[#parts + 1] = {
    id = "rf.role", label = "Role Icons", element = UNIT_ELS,
    find = function(frame) return FrameData(frame).roleIcon end,
    nav = RoleNav,
}
parts[#parts + 1] = {
    id = "rf.roleText", label = "Role Icons", element = UNIT_ELS, span = TextSpan,
    find = function(frame)
        local icon = FrameData(frame).roleIcon
        return icon and rawget(icon, "_roleText")
    end,
    nav = RoleNav,
}

-- id, label, the frame data field, the row label, a text (drawn extent).
local IND = {
    { "rf.marker", "Marker", "raidMarker", "Marker Position" },
    { "rf.ready", "Status Icon", "readyCheck", "Status Icon" },
    { "rf.status", "Status Text", "statusText", "Status Text", true },
    { "rf.leader", "Leader Icon", "leaderIcon", "Leader Icon" },
    { "rf.combat", "Combat Icon", "combatIcon", "Combat Icon" },
    { "rf.ping", "Ping Marker", "pingFrame", "Ping Marker" },
    -- WoW Forever: the Missing Buffs icons (a frame only there).
    { "rf.missing", "Missing Buffs", "fvMissing", "Missing Buffs" },
}

local function IndicatorPart(e)
    local id, label, field, row, text = e[1], e[2], e[3], e[4], e[5]
    return {
        id = id, label = label, element = UNIT_ELS, span = text and TextSpan or nil,
        find = function(frame) return FrameData(frame)[field] end,
        nav = UnitNav("INDICATORS", row),
    }
end

for i = 1, #IND do parts[#parts + 1] = IndicatorPart(IND[i]) end

-------------------------------------------------------------------------------
--  The Top Name Bar, its name and the power bar (not drawn under the Party
--  Frames style, whose stock frame keeps its own)
-------------------------------------------------------------------------------
local function OwnBar(field)
    return function(frame)
        local d = FrameData(frame)
        if d.kit then return nil end
        return d[field]
    end
end

parts[#parts + 1] = {
    id = "rf.tnb", label = "Top Name Bar", element = UNIT_ELS, find = OwnBar("topNameBar"),
    nav = UnitNav("TOP NAME BAR", "Height"),
}
parts[#parts + 1] = {
    id = "rf.tnbName", label = "Name", element = UNIT_ELS, find = OwnBar("topNameBarText"), span = TextSpan,
    nav = UnitNav("TOP NAME BAR", "Text Size"),
}
parts[#parts + 1] = {
    id = "rf.power", label = "Power Bar", element = UNIT_ELS, find = OwnBar("power"),
    nav = UnitNav("POWER BAR", "Power Height"),
}

-------------------------------------------------------------------------------
--  The absorb strips and the fills on the health bar
-------------------------------------------------------------------------------
-- A fill texture counts only while it lies on its bar: a fill whose amount
-- overruns its room runs past the bar, where its clip draws nothing. A frame
-- that refuses to be measured turns the check off for the session.
local measureOff = false
local function Rect(o) return o:GetRect() end
local function OnBar(fill, bar)
    if measureOff or not (fill and bar) then return nil end
    local ok, l, b, w, h = pcall(Rect, fill)
    local ok2, bl, bb, bw, bh = pcall(Rect, bar)
    if not (ok and ok2) then
        measureOff = true
        return nil
    end
    if IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h)
       or IsSecret(bl) or IsSecret(bb) or IsSecret(bw) or IsSecret(bh) then return nil end
    if type(l) ~= "number" or type(bl) ~= "number" or type(w) ~= "number" or type(bw) ~= "number" then return nil end
    if l < bl - 0.5 or b < bb - 0.5 or l + w > bl + bw + 0.5 or b + h > bb + bh + 0.5 then return nil end
    return fill
end
local function FillOf(bar) return bar and bar:GetStatusBarTexture() end

-- field: the bar's key on the absorb bar's own table; onHealth: the fill must
-- lie on the health bar (a fill in the health bar's clip), else on its strip.
-- pvField: the bar's key on a preview frame, which keeps it on itself.
local function AbsorbFill(field, onHealth, pvField)
    return function(frame)
        local d = FrameData(frame)
        local ab = d.absorbBar
        local bar = ab and (ab[field] or (pvField and d[pvField]))
        if not bar then return nil end
        return OnBar(FillOf(bar), onHealth and d.health or bar)
    end
end

local ABSORBS = {
    { "rf.absorb", "Absorbs", "_forward", true, "ABSORBS", "Absorb Style" },
    { "rf.absorbOver", "Absorbs", nil, true, "ABSORBS", "Absorb Style" },
    { "rf.healAbsorb", "Healing Absorbs", "_healAbsorb", true, "ABSORBS", "Heal Absorb Style", "healAbsorbBar" },
    { "rf.maxHealth", "Reduced Max Health", "_reducedMax", true, "ABSORBS", "Max Health Style", "reducedMaxHealthBar" },
    { "rf.healPred", "Heal Prediction", "_healPred", true, "HEALTH BAR", "Heal Prediction", "healPredBar" },
    { "rf.absorbBar", "Absorb Bar", "_topBar", false, "ABSORBS", "Bar Height" },
    { "rf.healAbsorbBar", "Heal Absorb Bar", "_healTopBar", false, "ABSORBS", "Heal Absorb Bar" },
}
-- The backfill (the absorb bar itself) is the whole shield only while the
-- forward bar is off (the edge and reverse placements); beside the forward
-- bar its box can lie over missing health, where its mask draws nothing.
local function Backfill(frame)
    local d = FrameData(frame)
    local ab = d.absorbBar
    if not ab then return nil end
    local fw = ab._forward
    if fw and fw:IsShown() then return nil end
    return OnBar(FillOf(ab), d.health)
end
for i = 1, #ABSORBS do
    local e = ABSORBS[i]
    local find = e[3] and AbsorbFill(e[3], e[4], e[7]) or Backfill
    parts[#parts + 1] = { id = e[1], label = e[2], element = UNIT_ELS, find = find,
        nav = UnitNav(e[5], e[6]) }
end

-------------------------------------------------------------------------------
--  The raid's group numbers (labels of the raid container, raid settings only)
-------------------------------------------------------------------------------
local GROUP_NAV = { module = FOLDER, page = PAGE_RAID, section = "INDICATORS", highlight = "Show Group Numbers" }
for g = 1, 8 do
    parts[#parts + 1] = {
        id = "rf.groupNumber" .. g, label = "Group Number", element = "RF_RaidFrames", span = TextSpan,
        find = function()
            local labels = NS._groupNumberLabels
            return labels and labels[g]
        end,
        nav = GROUP_NAV,
    }
end

-------------------------------------------------------------------------------
--  The party portrait and the party target frames
-------------------------------------------------------------------------------

local function Self(frame) return frame end

local function PortraitArt(frame)
    if NS.RF_PartyKit() then return nil end
    return frame
end
parts[#parts + 1] = {
    id = "rf.portraitArt", label = "Portrait", element = "rf.portrait", find = PortraitArt,
    nav = { module = FOLDER, page = PAGE_PARTY, section = "PORTRAIT", highlight = "Size" },
}

parts[#parts + 1] = {
    id = "rf.partyTargetFrame", label = "Party Targets", element = "rf.partyTarget", find = Self,
    nav = { module = FOLDER, page = PAGE_PARTY, section = "PARTY TARGETS", highlight = "Width" },
}

-------------------------------------------------------------------------------
--  The Player Group Label's number
-------------------------------------------------------------------------------
parts[#parts + 1] = {
    id = "rf.playerGroupText", label = "Text", element = "RF_PlayerGroup", span = TextSpan,
    find = function(frame) return rawget(frame, "text") end,
    nav = { module = FOLDER, page = PAGE_RAID, section = "EXTRAS", highlight = "Player Group Label" },
}

-------------------------------------------------------------------------------
--  Debuff icons (the engine's focus entries)
-------------------------------------------------------------------------------
-- A debuff icon's button reads secret on every rect, so the engine finds it
-- from the mouse focus and asks here whether its container is a unit button's
-- debuff container (or its dispellable-location split): the Debuff Manager's
-- Base Icons tile opens at its Size. The button is checked against the
-- module's own button lists before its frame data is read, so a frame of
-- another module never gets an entry there. Debuff Manager tiles and Buff
-- Manager indicators are not offered yet (a tile or an indicator needs a
-- selector of its own on its page).
local debuffInfo = {}
local function DebuffInfo(party)
    local info = debuffInfo[party]
    if not info then
        info = { label = party and "Party Frames" or "Raid Frames", part = "Debuffs",
            nav = function() return FOLDER, "Debuff Manager", "CORE", "Size", NS.RFO_DmSelectBase end }
        debuffInfo[party] = info
    end
    return info
end
local function InList(list, b)
    if not list then return false end
    for j = 1, #list do
        if list[j] == b then return true end
    end
    return false
end
local function Listed(b)
    if InList(NS._allButtons, b) or InList(NS._partyAllButtons, b) then return true end
    local PF, FB = NS._PF, NS._FB
    if PF and (InList(PF.buttons, b) or InList(PF.ownerButtons, b)) then return true end
    return (FB and InList(FB.buttons, b)) and true or false
end
local function DebuffFocus(container)
    local b = container:GetParent()
    if not (b and Listed(b)) then return nil end
    local d = NS.GetFFD(b)
    if container == d.rfcDebuffs or container == d.rfcDebuffShell
        or container == d.rfcDispLoc or container == d.rfcDispLocShell then
        return DebuffInfo(d._isParty and true or false)
    end
    return nil
end

CTE.Register(FOLDER, { elements = elements, parts = parts, links = links, focus = { { match = DebuffFocus } } })
