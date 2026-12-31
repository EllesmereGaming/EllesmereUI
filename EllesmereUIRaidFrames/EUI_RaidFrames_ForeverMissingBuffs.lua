if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_ForeverMissingBuffs.lua  (WoW Forever only)
--
--  Missing Buffs indicator: on each raid, party and Extra Frames button, the
--  icon of every buff the member lacks that the PLAYER can cast --
--  Fortitude and Spirit (priest; Spirit needs the Divine Spirit talent and
--  shows on mana users only), Mark of the Wild and Thorns (druid), Arcane
--  Intellect (mage; on mana users only), Salvation and a paladin blessing --
--  i.e. a trained rank or the group version is in the player's spellbook. On
--  the member every rank and the group version count, another caster's
--  included, and so does a stronger buff of the same stat that the game
--  will not let the player's rank replace (EllesmereUI.ForeverFamilyAura). A
--  member gets at most one blessing: the first of the priority list their
--  assigned role takes (Tank / Healer / DPS Blessing; empty = no reminder; no
--  role assigned = the DPS list) that the player can cast and the member
--  lacks. Solo, only Kings is reminded, on the player, whatever the role.
--  Salvation stacks with a blessing since build 70425, so it has a switch of
--  its own and shows on every group member but a tank (never solo). Thorns
--  Only on Tank keeps Thorns to the group's tanks, and to the player while
--  solo or in a group without one.
--  Settings (Indicators section, same shape as the raid marker):
--  showMissingBuffs, missingBuffsPosition, missingBuffsSize,
--  missingBuffsOffsetX/Y, one switch per buff (missingBuffsFort/Mark/Intellect/
--  Spirit/Thorns/Salvation, the cog's checkbox list, nil = on), missingBuffsThornsTank
--  (nil = off), missingBuffsBlessingTank/Healer/DPS (a list of blessing keys in
--  priority order, or the older single key / "none"; unset = Might / Wisdom /
--  Might, or none for all three while the retired single switch
--  missingBuffsBlessing reads false; a saved "salvation" is skipped),
--  missingBuffsBlessingExTank/Healer/DPS
--  (class token -> blessing list, replacing the role's list for members of
--  that class; no entry = the role's list), and the icons' glow on the
--  shared prefix schema (missingBuffsGlow*, EllesmereUI.Glows.PrefixKeys);
--  Forever-only defaults in the main file.
--
--  A member reads as unknown (no icon) while offline or out of sight (the
--  client has no aura data then), and under the game's aura restriction a
--  buff counts only if every rank of it is non-secret at that moment
--  (C_Secrets, asked again each frame: outside a restriction nothing is
--  secret); a secret one would read absent while up, so it shows nothing
--  rather than a false alarm. A dead member or a ghost shows no icon either.
--
--  Cost: off everywhere, every buff of the player's class switched off, or
--  a class that can cast none of these buffs = no events, no overlays.
--  On: UNIT_AURA and
--  UNIT_CONNECTION for the group tokens only, each aura event probing its
--  own added and removed auras against these buffs before a member is
--  looked up again (coalesced to one pass per frame), and UNIT_HEALTH and
--  PLAYER_FLAGS_CHANGED for the same tokens, which act only when a member dies
--  or returns to life; the roster, the roles,
--  the world and each aura restriction edge re-read everyone once. While
--  auras are restricted the payload is secret, so an event re-reads its
--  member only while a buff the player provides stays readable. A secret
--  role reads as unknown: no blessing and no tank-only Thorns for it.
--
--  The main file calls ns.RF_FvMissingAnchor from each reload path and
--  ns.RF_FvMissingPreview from the preview pass, the containers file
--  ns.RF_FvMissingUnit from the secure header's unit assignment; on every
--  other client all three stay nil.
-------------------------------------------------------------------------------
local _, ns = ...
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end

-- One entry per buff, shown in this order. class: the one class that casts
-- it; setting: its own switch (the cog's checkbox list; nil = on); from: the
-- shared buff families it is made of (EllesmereUI.FOREVER_BUFF_FAMILIES),
-- merged below into names (spells whose localized names cover every rank and
-- the group version), ranks (the player ranks and the group version: the
-- "player can cast it" and restriction tests) and ids (every spell that
-- applies the buff, and the family's stronger buffs, for the aura-event
-- probe).
local FAMILIES = {
    { key = "fort",   class = "PRIEST", setting = "missingBuffsFort",   icon = 1243,  from = { "fort" } },
    { key = "mark",   class = "DRUID",  setting = "missingBuffsMark",   icon = 1126,  from = { "mark" } },
    -- Arcane Intellect and Arcane Brilliance, Divine Spirit and Prayer of
    -- Spirit: mana users only (each family's beneficiaries).
    { key = "intellect", class = "MAGE", setting = "missingBuffsIntellect", icon = 1459, from = { "ai" } },
    { key = "spirit", class = "PRIEST", setting = "missingBuffsSpirit", icon = 14752, from = { "spirit" } },
    -- Thorns: six druid ranks (Balance), no group version.
    { key = "thorns", class = "DRUID",  setting = "missingBuffsThorns", icon = 467,   from = { "thorns" },
      tankOnly = true },
    -- Salvation and Mass Salvation: no longer a blessing (it stacks with one),
    -- never wanted on a tank.
    { key = "salvation", class = "PALADIN", setting = "missingBuffsSalvation", icon = 1038, from = { "salvation" },
      notTank = true },
    -- The paladin blessings, normal and Greater: a member shows at most one,
    -- by role (the role settings, not a switch, pick it). The keys are the
    -- role settings' values (a saved "light", a blessing the game removed, is
    -- skipped).
    { key = "might",     class = "PALADIN", blessing = true, icon = 19740, from = { "might" } },
    { key = "wisdom",    class = "PALADIN", blessing = true, icon = 19742, from = { "wisdom" } },
    { key = "kings",     class = "PALADIN", blessing = true, icon = 20217, from = { "kings" } },
}
local NUM_FAMILIES = #FAMILIES
for i = 1, NUM_FAMILIES do
    local fam = FAMILIES[i]
    local names, ranks, ids = {}, {}, {}
    for _, key in ipairs(fam.from) do
        local shared = EllesmereUI.FOREVER_BUFF_FAMILIES[key]
        for _, id in ipairs(shared.names) do names[#names + 1] = id end
        for _, id in ipairs(shared.single) do ranks[#ranks + 1] = id end
        for _, id in ipairs(shared.group) do ranks[#ranks + 1] = id end
        for _, id in ipairs(shared.ids) do ids[#ids + 1] = id end
        -- The shared read's stronger buffs: gaining one re-reads the member.
        fam.amounts, fam.stronger = shared.amounts, shared.stronger
        if shared.stronger then
            for id in pairs(shared.stronger) do ids[#ids + 1] = id end
        end
        -- Only these classes need it (nil = everyone).
        fam.only = shared.beneficiaries
    end
    fam.names, fam.ranks, fam.ids = names, ranks, ids
end
local FAMILY_BY_ID = {}  -- spell id -> family index
local BLESS_INDEX = {}  -- blessing key -> family index
for i = 1, NUM_FAMILIES do
    for _, id in ipairs(FAMILIES[i].ids) do FAMILY_BY_ID[id] = i end
    if FAMILIES[i].blessing then BLESS_INDEX[FAMILIES[i].key] = i end
end

-- The blessings a role (TANK, HEALER or DAMAGER) takes in a settings table
-- (raw reads, nil = unset): a priority list of blessing keys, first = most
-- wanted (empty = none). A saved value is a list, or the older single key /
-- "none". Unset takes the role's default, or none while the retired single
-- Paladin Blessings switch reads false (its users had turned blessings off).
-- The options page reads through the same function.
local BLESS_KEY = { TANK = "missingBuffsBlessingTank", HEALER = "missingBuffsBlessingHealer",
    DAMAGER = "missingBuffsBlessingDPS" }
local BLESS_DEFAULT = { TANK = "might", HEALER = "wisdom", DAMAGER = "might" }
-- Class exceptions: per role, a table of class token -> blessing list that
-- replaces the role's list for members of that class (an empty list = no
-- blessing for them; no entry = the role's list).
local EX_KEY = { TANK = "missingBuffsBlessingExTank", HEALER = "missingBuffsBlessingExHealer",
    DAMAGER = "missingBuffsBlessingExDPS" }
local NO_BLESSINGS = {}
local OLD_SINGLE = {}  -- the older single-key form, one cached list per key
local function Choice(s, role, class)
    local key = BLESS_KEY[role]
    if class then
        local ex = s[EX_KEY[role]]
        local own = type(ex) == "table" and ex[class]
        if type(own) == "table" then return own end
    end
    local v = s[key]
    if v == nil then
        v = (s.missingBuffsBlessing == false) and "none" or BLESS_DEFAULT[role]
    end
    if type(v) == "table" then return v end
    if not BLESS_INDEX[v] then return NO_BLESSINGS end
    local one = OLD_SINGLE[v]
    if not one then one = { v }; OLD_SINGLE[v] = one end
    return one
end
ns.RF_FvBlessingChoice, ns.RF_FvBlessingKey, ns.RF_FvBlessingExKey = Choice, BLESS_KEY, EX_KEY

-- A list takes a blessing when it holds a key the indicator knows: a saved key
-- it skips (a blessing the game removed) does not count.
local function TakesOne(list)
    for i = 1, #list do
        if BLESS_INDEX[list[i]] then return true end
    end
    return false
end

-- Blessings are on in a settings table while any role takes one, or any
-- class exception does.
local function BlessingsOn(s)
    if TakesOne(Choice(s, "TANK")) or TakesOne(Choice(s, "HEALER")) or TakesOne(Choice(s, "DAMAGER")) then
        return true
    end
    for _, key in pairs(EX_KEY) do
        local ex = s[key]
        if type(ex) == "table" then
            for _, list in pairs(ex) do
                if type(list) == "table" and TakesOne(list) then return true end
            end
        end
    end
    return false
end

-- Only a priest, a druid, a mage or a paladin can ever cast one of these: every
-- other class keeps the whole indicator off (no events, no overlays).
local PLAYER_CLASS = select(2, UnitClass("player"))
local CAN_EVER = false
for i = 1, NUM_FAMILIES do
    if FAMILIES[i].class == PLAYER_CLASS then CAN_EVER = true end
end

-- Per group token: state[unit][key] = true (has it), false (lacks it) or nil
-- (unknown); inst[unit] = the aura instances found, for the removed-aura probe.
local state, inst = {}, {}
local provider = {}      -- key -> the player can cast it (a rank in the spellbook)
local blessCaster = false  -- the player can cast any blessing (the role lists then apply)
local groupTank = false  -- a group member has the tank role (full passes)
local solo = true        -- not in a group (full passes)
local wantFam = {}       -- key -> switched on where the indicator shows (raid, party or Extra Frames)
local enabled = false
local trusted = {}       -- key -> readable right now (Trusted rebuilds it once per frame)
local icons = {}         -- family index -> texture
local FamilyAura = EllesmereUI.ForeverFamilyAura

local function SettingsFor(d)
    return d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
end

local function FamilyIcon(i)
    local tex = icons[i]
    if not tex then
        tex = C_Spell.GetSpellTexture(FAMILIES[i].icon)
        icons[i] = tex
    end
    return tex or 134400
end

-- Whether every player rank of a buff reads non-secret right now. The
-- answer follows the current restriction (outside one no aura is secret),
-- so it is rebuilt once per frame and never kept across a restriction edge:
-- a lookup can only find a non-secret aura, so a stale "readable" turns a
-- secret buff into a false "missing".
local trustedAt
local function Trusted(i)
    local now = GetTime()
    if trustedAt ~= now then
        trustedAt = now
        local S = C_Secrets
        for fi = 1, NUM_FAMILIES do
            local ok = true
            if S and S.ShouldSpellAuraBeSecret then
                for _, id in ipairs(FAMILIES[fi].ranks) do
                    local good, secret = pcall(S.ShouldSpellAuraBeSecret, id)
                    if not good or issecretvalue(secret) or secret ~= false then ok = false; break end
                end
            end
            trusted[FAMILIES[fi].key] = ok
        end
    end
    return trusted[FAMILIES[i].key]
end

-- A buff's own switch in one settings table (nil = on); the blessings follow
-- the role settings as one.
local function FamOn(s, fam)
    if fam.blessing then return BlessingsOn(s) end
    return s[fam.setting] ~= false
end

-- Worth reading: the player can cast it and it is switched on somewhere. A
-- blessing the player cannot cast never shows and can never be theirs.
local function Tracked(i)
    local key = FAMILIES[i].key
    return provider[key] and wantFam[key]
end

-- The member's assigned role ("TANK", "HEALER", "DAMAGER", "NONE"), or nil
-- while it reads secret.
local function RoleOf(unit)
    local role = UnitGroupRolesAssigned(unit)
    if issecretvalue(role) then return nil end
    return role
end

-- Thorns Only on Tank: the group's tanks, or the player while solo or in a
-- group without one.
local function ThornsHere(s, unit)
    if not s.missingBuffsThornsTank then return true end
    if groupTank then return RoleOf(unit) == "TANK" end
    return UnitIsUnit(unit, "player")
end

-- Salvation: every group member but a tank (no role assigned counts as not a
-- tank, as for the blessings; a secret role reads unknown: no icon). Never
-- solo, where threat is no one else's.
local function SalvationHere(unit)
    if solo then return false end
    local role = RoleOf(unit)
    return role ~= nil and role ~= "TANK"
end

-- Solo or not, and whether a group member has the tank role (one roster
-- walk per full pass).
local TOKENS
local function ScanTank()
    groupTank = false
    solo = not IsInGroup()
    if solo then return end
    for t = 1, #TOKENS do
        local u = TOKENS[t]
        if UnitExists(u) and RoleOf(u) == "TANK" then groupTank = true; return end
    end
end

-- The blessing icon a member shows (a family index) or nil. None once the
-- member has a blessing of the player's (a paladin keeps one per target) or
-- while that is unknown. Otherwise: solo, Kings on the player whatever the
-- role (one reminder, no role picks); in a group, the first blessing of their
-- role's priority list (no role assigned: the DPS list, since many groups
-- never assign roles) that the player can cast and the member lacks, so one
-- another paladin gave moves the pick down the list (one the player cannot
-- cast is skipped; one the member reads unknown for stops the walk).
local function MissingBlessing(s, st, unit)
    if st.mine ~= false then return nil end
    if solo then
        if provider.kings and st.kings == false and UnitIsUnit(unit, "player") then return BLESS_INDEX.kings end
        return nil
    end
    local role = RoleOf(unit)
    if not role then return nil end
    if not BLESS_KEY[role] then role = "DAMAGER" end
    local _, class = UnitClass(unit)
    if issecretvalue(class) then class = nil end
    local want = Choice(s, role, class)
    for w = 1, #want do
        local key = want[w]
        local i = BLESS_INDEX[key]
        if i and provider[key] then
            local has = st[key]
            if has == nil then return nil end
            if has == false then return i end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
--  Reading a member
-------------------------------------------------------------------------------
-- Whether the buff serves the member's class (no list = everyone); a class
-- the game keeps secret reads as unknown, so no icon.
local function Serves(fam, unit)
    local only = fam.only
    if not only then return true end
    local _, class = UnitClass(unit)
    if issecretvalue(class) then return false end
    return only[class] == true
end

local function Evaluate(unit, restricted)
    local st = state[unit]
    if not st then st = {}; state[unit] = st end
    local found = inst[unit]
    if found then wipe(found) else found = {}; inst[unit] = found end
    local known = UnitExists(unit) and UnitIsConnected(unit) and UnitIsVisible(unit)
    -- st.mine: the member has a blessing the player cast (a paladin keeps one
    -- blessing per target, so theirs is then done); nil while unknown.
    local mine = false
    for i = 1, NUM_FAMILIES do
        local key = FAMILIES[i].key
        local value
        -- A buff the player cannot cast, switched off everywhere, or one the
        -- member's class does not need, is never looked up (it never shows).
        if known and Tracked(i) and not (restricted and not Trusted(i)) and Serves(FAMILIES[i], unit) then
            local aura = FamilyAura(unit, FAMILIES[i])
            if aura then
                value = true
                -- The caster, not isFromPlayerOrPlayerPet: that is
                -- true for any player's aura, another paladin's too.
                if FAMILIES[i].blessing and mine ~= true then
                    local src = aura.sourceUnit
                    if issecretvalue(src) then mine = nil elseif src == "player" then mine = true end
                end
                local iid = aura.auraInstanceID
                if iid and not issecretvalue(iid) then found[iid] = true end
            elseif aura == false then
                value = false
            end
        end
        st[key] = value
        if value == nil and mine == false and FAMILIES[i].blessing and Tracked(i) then mine = nil end
    end
    st.mine = mine
end

-- A member's buffs, and whether they are dead or a ghost (no icon then). A
-- feigning hunter is alive, whatever UnitIsDeadOrGhost answers for them.
local function LookUp(unit, restricted)
    Evaluate(unit, restricted)
    state[unit].dead = UnitIsDeadOrGhost(unit) and not UnitIsFeignDeath(unit)
end

-- A buff counts only while the player can cast it: their class casts it and
-- a trained rank (or the group version) is in their spellbook. Divine Spirit
-- is a talent, so a priest without it gets no Spirit icons.
local function Knows(fam)
    if fam.class ~= PLAYER_CLASS then return false end
    local ranks = fam.ranks
    for r = 1, #ranks do
        if C_SpellBook.IsSpellKnown(ranks[r]) then return true end
    end
    return false
end

-- Re-reads what the player can cast; true when any buff changed.
local function ScanProviders()
    local changed, anyBless = false, false
    for i = 1, NUM_FAMILIES do
        local fam = FAMILIES[i]
        local can = Knows(fam)
        if (provider[fam.key] == true) ~= can then
            provider[fam.key] = can
            changed = true
        end
        if can and fam.blessing then anyBless = true end
    end
    blessCaster = anyBless
    return changed
end

-------------------------------------------------------------------------------
--  Overlay
-------------------------------------------------------------------------------
local function Overlay(host, level)
    local o = CreateFrame("Frame", nil, host)
    o:SetFrameLevel(level)
    o:EnableMouse(false)
    o.slots = {}
    for i = 1, NUM_FAMILIES do
        local bg = o:CreateTexture(nil, "ARTWORK", nil, 0)
        bg:SetColorTexture(0, 0, 0, 1)
        local tex = o:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        bg:Hide(); tex:Hide()
        o.slots[i] = { bg = bg, tex = tex }
    end
    o:Hide()
    return o
end

-- The icons' glow (prefix keys missingBuffsGlow*, style 0 = none): one host
-- per shown icon. Every icon that goes, and every overlay that hides, stops
-- its glow, so nothing hidden stays in the shared glow driver.
local glowSpec = {}
local NO_SHAPE = { [4] = true } -- Shape Glow follows an icon shape; these cells have none

local function StopGlows(o, from)
    for i = from, NUM_FAMILIES do
        local g = o.slots[i].glow
        if g and g.fvOn then
            EllesmereUI.Glows.StopGlow(g)
            g.fvOn = nil
        end
    end
end

local function HideOverlay(o)
    StopGlows(o, 1)
    o:Hide()
end

local function ApplyGlows(o, s, n, size)
    local G = EllesmereUI.Glows
    local spec = G.SpecFromPrefix(glowSpec, s, "missingBuffsGlow")
    if not spec then
        StopGlows(o, 1)
        return
    end
    spec.excludes = NO_SHAPE
    for i = 1, n do
        local slot = o.slots[i]
        local g = slot.glow
        if not g then
            g = CreateFrame("Frame", nil, o)
            g:SetAllPoints(slot.bg)
            g:SetFrameLevel(o:GetFrameLevel() + 2)
            g:EnableMouse(false)
            slot.glow = g
        end
        G.StartSpecGlow(g, spec, size, size, "icon")
        g.fvOn = true
    end
    StopGlows(o, n + 1)
end

-- Lays out n icons (the family indices in list) at the configured position:
-- the overlay is exactly as wide as its icons, so a right-side position grows
-- leftward and a centred one stays centred. Same 9-point spots and edge inset
-- as the raid marker.
local function Layout(o, s, health, list, n)
    local snap = ns.PixelSnap or function(v) return v end
    local size = snap(s.missingBuffsSize or 22)
    -- One physical pixel: the icon edge and the gap between icons.
    local edge = snap(1)
    if edge <= 0 then edge = 1 end
    for i = 1, NUM_FAMILIES do
        local slot = o.slots[i]
        if i <= n then
            local x = (i - 1) * (size + edge)
            slot.bg:ClearAllPoints()
            slot.bg:SetPoint("TOPLEFT", o, "TOPLEFT", x, 0)
            slot.bg:SetSize(size, size)
            slot.tex:ClearAllPoints()
            slot.tex:SetPoint("TOPLEFT", slot.bg, "TOPLEFT", edge, -edge)
            slot.tex:SetPoint("BOTTOMRIGHT", slot.bg, "BOTTOMRIGHT", -edge, edge)
            slot.tex:SetTexture(FamilyIcon(list[i]))
            slot.bg:Show(); slot.tex:Show()
        else
            slot.bg:Hide(); slot.tex:Hide()
        end
    end
    if n == 0 then HideOverlay(o) return end
    o:SetSize(n * size + (n - 1) * edge, size)
    local host = ns.RF_AnchorHost(health, s)
    local pos = s.missingBuffsPosition or "top"
    local ox, oy = s.missingBuffsOffsetX or 0, s.missingBuffsOffsetY or 0
    o:ClearAllPoints()
    if pos == "topleft" then
        o:SetPoint("TOPLEFT", host, "TOPLEFT", 2 + ox, -2 + oy)
    elseif pos == "top" then
        o:SetPoint("TOP", host, "TOP", ox, -2 + oy)
    elseif pos == "topright" then
        o:SetPoint("TOPRIGHT", host, "TOPRIGHT", -2 + ox, -2 + oy)
    elseif pos == "left" then
        o:SetPoint("LEFT", host, "LEFT", 2 + ox, oy)
    elseif pos == "right" then
        o:SetPoint("RIGHT", host, "RIGHT", -2 + ox, oy)
    elseif pos == "bottomleft" then
        o:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 2 + ox, 2 + oy)
    elseif pos == "bottom" then
        o:SetPoint("BOTTOM", host, "BOTTOM", ox, 2 + oy)
    elseif pos == "bottomright" then
        o:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -2 + ox, 2 + oy)
    else
        o:SetPoint("CENTER", host, "CENTER", ox, oy)
    end
    ApplyGlows(o, s, n, size)
    o:Show()
end

local paintList = {}
local function PaintButton(btn, d)
    if not d.health then return end
    local s = SettingsFor(d)
    local on = enabled and s and s.showMissingBuffs ~= false
    local o = d.fvMissing
    if not on then
        if o then HideOverlay(o) end
        return
    end
    local unit = btn:GetAttribute("unit")
    local st = unit and state[unit]
    local n = 0
    if st and not st.dead then
        for i = 1, NUM_FAMILIES do
            local fam = FAMILIES[i]
            local key = fam.key
            -- This frame kind's own switch decides, so a buff turned off for
            -- party but on for raid shows on raid frames only.
            if not fam.blessing and st[key] == false and provider[key] and FamOn(s, fam)
               and (not fam.tankOnly or ThornsHere(s, unit))
               and (not fam.notTank or SalvationHere(unit)) then
                n = n + 1
                paintList[n] = i
            end
        end
        -- One blessing at most, last: the member's role picks it.
        if blessCaster and BlessingsOn(s) then
            local bi = MissingBlessing(s, st, unit)
            if bi then
                n = n + 1
                paintList[n] = bi
            end
        end
    end
    if n == 0 and not o then return end
    if not o then
        o = Overlay(btn, btn:GetFrameLevel() + ns.LVL_MARKER)
        d.fvMissing = o
    end
    Layout(o, s, d.health, paintList, n)
end

local function PaintUnit(unit)
    local GetFFD = ns.GetFFD
    local b = ns._raidUnitToButton and ns._raidUnitToButton[unit]
    if b then PaintButton(b, GetFFD(b)) end
    b = ns._partyUnitToButton and ns._partyUnitToButton[unit]
    if b then PaintButton(b, GetFFD(b)) end
    b = ns._xfUnitToButton and ns._xfUnitToButton[unit]
    if b then PaintButton(b, GetFFD(b)) end
end

local function PaintList(list)
    if not list then return end
    local GetFFD = ns.GetFFD
    for i = 1, #list do
        local b = list[i]
        PaintButton(b, GetFFD(b))
    end
end

local function PaintAll()
    PaintList(ns._allButtons)          -- raid + Extra Frames
    PaintList(ns._partyAllButtons)
end

local function Mapped(unit)
    return (ns._raidUnitToButton and ns._raidUnitToButton[unit])
        or (ns._partyUnitToButton and ns._partyUnitToButton[unit])
        or (ns._xfUnitToButton and ns._xfUnitToButton[unit])
end

-------------------------------------------------------------------------------
--  Passes (one per frame)
-------------------------------------------------------------------------------
-- dirty: members to look up again; pendingBtns: buttons that took a new unit
-- (painted directly: the unit maps may not have caught up with them yet).
local dirty, pendingBtns, flushArmed, fullArmed = {}, {}, false, false

-- Full pass: every button's own unit, read off the button itself.
local function EvaluateList(list, restricted)
    if not list then return end
    for i = 1, #list do
        local unit = list[i]:GetAttribute("unit")
        if unit and not state[unit] then LookUp(unit, restricted) end
    end
end

local function Flush()
    flushArmed = false
    if not enabled then wipe(dirty); wipe(pendingBtns); fullArmed = false; return end
    local restricted = EllesmereUI.AuraKit.AurasRestricted()
    local full = fullArmed
    fullArmed = false
    if full then
        wipe(dirty); wipe(pendingBtns)
        ScanProviders()
        ScanTank()
        wipe(state); wipe(inst)
        EvaluateList(ns._allButtons, restricted)
        EvaluateList(ns._partyAllButtons, restricted)
        PaintAll()
        return
    end
    for unit in pairs(dirty) do LookUp(unit, restricted) end
    for unit in pairs(dirty) do PaintUnit(unit) end
    local GetFFD = ns.GetFFD
    for b in pairs(pendingBtns) do PaintButton(b, GetFFD(b)) end
    wipe(dirty); wipe(pendingBtns)
end

local function Arm()
    if flushArmed then return end
    flushArmed = true
    C_Timer.After(0, Flush)
end

local function MarkDirty(unit)
    dirty[unit] = true
    Arm()
end

local function MarkAll()
    fullArmed = true
    Arm()
end

-------------------------------------------------------------------------------
--  Events (registered only while the indicator is on somewhere)
-------------------------------------------------------------------------------
-- The payload is secret while auras are restricted (UNIT_AURA is
-- SecretWhenAurasRestricted): nothing in it can be read, so the member is
-- looked up again, but only while a buff the player provides stays readable
-- under the restriction. The rest read unknown until it lifts, and the
-- restriction edge re-reads everyone then.
local function Unprobeable(unit)
    for i = 1, NUM_FAMILIES do
        if Tracked(i) and Trusted(i) then MarkDirty(unit) return end
    end
end

-- Probe the payload first: only an added or removed Missing Buffs aura
-- sends the member back for a look-up; a full update always does.
local function OnUnitAura(unit, info)
    if not Mapped(unit) then return end
    if not info then MarkDirty(unit) return end
    if issecretvalue(info) then Unprobeable(unit) return end
    local full = info.isFullUpdate
    if issecretvalue(full) then Unprobeable(unit) return end
    if full then MarkDirty(unit) return end
    local added = info.addedAuras
    if added then
        if issecretvalue(added) then Unprobeable(unit) return end
        for i = 1, #added do
            local aura = added[i]
            if issecretvalue(aura) then Unprobeable(unit) return end
            local sid = aura.spellId
            if issecretvalue(sid) then Unprobeable(unit) return end
            local fi = sid and FAMILY_BY_ID[sid]
            if fi and Tracked(fi) then MarkDirty(unit) return end
        end
    end
    local removed, found = info.removedAuraInstanceIDs, inst[unit]
    if removed and found and next(found) then
        if issecretvalue(removed) then Unprobeable(unit) return end
        for i = 1, #removed do
            local iid = removed[i]
            if issecretvalue(iid) then Unprobeable(unit) return end
            if found[iid] then MarkDirty(unit) return end
        end
    end
end

-- A member's death or return to life. Back in sight they are looked up again
-- (a ghost may have read unknown); out of sight that would only read unknown,
-- so the last look-up stands.
local function OnLifeEvent(unit)
    local st = state[unit]
    if not st then return end
    local dead = UnitIsDeadOrGhost(unit) and not UnitIsFeignDeath(unit)
    if st.dead == dead then return end
    st.dead = dead
    if dead or not UnitIsVisible(unit) then PaintUnit(unit) else MarkDirty(unit) end
end

local function OnTrackerEvent(_, event, unit, info)
    if event == "UNIT_AURA" then
        OnUnitAura(unit, info)
    elseif event == "UNIT_HEALTH" or event == "PLAYER_FLAGS_CHANGED" then
        OnLifeEvent(unit)
    elseif Mapped(unit) then
        MarkDirty(unit)
    end
end

-- RegisterUnitEvent takes two units: the 45 group tokens ride 23 frames
-- (built here, so their events bill this module; registered only while on).
-- ScanTank walks the same list (declared above it).
TOKENS = { "player" }
for i = 1, 4 do TOKENS[#TOKENS + 1] = "party" .. i end
for i = 1, 40 do TOKENS[#TOKENS + 1] = "raid" .. i end
local trackers = {}
for i = 1, #TOKENS, 2 do
    local f = CreateFrame("Frame")
    f._u1, f._u2 = TOKENS[i], TOKENS[i + 1]
    f:SetScript("OnEvent", OnTrackerEvent)
    trackers[#trackers + 1] = f
end

local CHAT_RESTRICTION = Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Chat

local world = CreateFrame("Frame")
world:SetScript("OnEvent", function(_, event, rtype)
    if event == "SPELLS_CHANGED" then
        -- A buff learned or lost (a rank trained, the Divine Spirit talent
        -- taken or dropped) re-reads everyone; anything else costs one scan.
        if ScanProviders() then MarkAll() end
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        -- A restriction starting or lifting changes which buffs can be read.
        -- The pass runs next frame, after the activation dispatch, so it reads
        -- the settled state; addon chat restrictions never touch auras.
        if rtype ~= CHAT_RESTRICTION then MarkAll() end
    else
        MarkAll()
    end
end)

local function SetEvents(on)
    for i = 1, #trackers do
        local f = trackers[i]
        if on then
            f:RegisterUnitEvent("UNIT_AURA", f._u1, f._u2)
            f:RegisterUnitEvent("UNIT_CONNECTION", f._u1, f._u2)
            -- Death, release and resurrection (the frames' DEAD text follows
            -- the same two).
            f:RegisterUnitEvent("UNIT_HEALTH", f._u1, f._u2)
            f:RegisterUnitEvent("PLAYER_FLAGS_CHANGED", f._u1, f._u2)
        else
            f:UnregisterAllEvents()
        end
    end
    if on then
        world:RegisterEvent("GROUP_ROSTER_UPDATE")
        -- Roles pick the blessing and the tank-only Thorns.
        world:RegisterEvent("PLAYER_ROLES_ASSIGNED")
        world:RegisterEvent("PLAYER_ENTERING_WORLD")
        -- Every aura restriction edge (combat, encounters, instances).
        world:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
        -- What the player can cast (only a priest, druid or paladin gets here).
        world:RegisterEvent("SPELLS_CHANGED")
    else
        world:UnregisterAllEvents()
    end
end

-- Settles which buffs matter: a buff counts while its switch is on in a
-- raid, party or Extra Frames settings table whose indicator is on. Returns
-- whether any buff of the player's class counts (the indicator is on at
-- all), and whether any buff's answer changed.
local SETTINGS = {}      -- scratch: this pass's three settings tables
local function ScanWanted()
    SETTINGS[1], SETTINGS[2], SETTINGS[3] = ns._scaledProfile, ns._scaledPartyProxy, ns._scaledExtraProxy
    local any, changed = false, false
    for i = 1, NUM_FAMILIES do
        local fam = FAMILIES[i]
        local on = false
        for t = 1, 3 do
            local s = SETTINGS[t]
            if s and s.showMissingBuffs ~= false and FamOn(s, fam) then on = true; break end
        end
        if on and fam.class == PLAYER_CLASS then any = true end
        if (wantFam[fam.key] == true) ~= on then
            wantFam[fam.key] = on
            changed = true
        end
    end
    return any, changed
end

-- On (for a class that casts one of the buffs at all): events and a full
-- look-up; a buff switched on or off while on re-reads everyone for it.
local syncArmed = false
local function Sync()
    syncArmed = false
    local want, changed = false, false
    if CAN_EVER then want, changed = ScanWanted() end
    if want ~= enabled then
        enabled = want
        SetEvents(want)
        if want then
            MarkAll()
        else
            wipe(state); wipe(inst); wipe(dirty); wipe(pendingBtns)
            PaintAll()
        end
    elseif want and changed then
        MarkAll()
    end
end

-------------------------------------------------------------------------------
--  Main-file hooks
-------------------------------------------------------------------------------
-- Each reload path, per button: re-lay the icons from what is known (no
-- look-ups), then settle the on/off state once for the whole pass.
function ns.RF_FvMissingAnchor(btn, d)
    PaintButton(btn, d)
    if not syncArmed then
        syncArmed = true
        C_Timer.After(0, Sync)
    end
end

-- The secure header's unit assignment (every roster re-process, same unit
-- included): only a button whose unit really changed looks its member up.
-- Boss and pet buttons have no health field and show no missing buffs.
function ns.RF_FvMissingUnit(btn, d, unit)
    if not enabled or not d.health or d._fvUnit == unit then return end
    d._fvUnit = unit
    if not unit then
        -- An emptied button hides: its glows leave the driver with it.
        if d.fvMissing then HideOverlay(d.fvMissing) end
        return
    end
    pendingBtns[btn] = true
    MarkDirty(unit)
end

-- Options preview: a fixed spread of missing buffs while the indicators
-- preview (the Indicators eye) is on, minus the buffs switched off. "B" is
-- the blessing slot: the top pick of the first role with any (DPS first).
local PREVIEW = {
    [2] = { 1 }, [4] = { 1, 2 }, [7] = { 3, "B" }, [9] = { 1, 2, 3, 4, 5, "B" },
    [12] = { 2, 4 }, [15] = { 1, 3, 5 }, [18] = { 4, "B" },
}
local PREVIEW_ROLES = { "DAMAGER", "HEALER", "TANK" }
local function PreviewBlessing(s)
    for r = 1, #PREVIEW_ROLES do
        local c = Choice(s, PREVIEW_ROLES[r])
        for w = 1, #c do
            local i = BLESS_INDEX[c[w]]
            if i then return i end
        end
    end
end
local previewList = {}
function ns.RF_FvMissingPreview(f, index, s, indVis)
    local spread = indVis and s.showMissingBuffs ~= false and f._health and PREVIEW[index]
    local n = 0
    if spread then
        for k = 1, #spread do
            local i = spread[k]
            if i == "B" then i = PreviewBlessing(s) end
            if i and (FAMILIES[i].blessing or FamOn(s, FAMILIES[i])) then
                n = n + 1
                previewList[n] = i
            end
        end
    end
    local o = f._fvMissing
    if n == 0 then
        if o then HideOverlay(o) end
        return
    end
    if not o then
        o = Overlay(f, f:GetFrameLevel() + ns.LVL_MARKER)
        f._fvMissing = o
    end
    Layout(o, s, f._health, previewList, n)
end

-- First look once the world is up (the reload paths may not run at login).
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    Sync()
end)
