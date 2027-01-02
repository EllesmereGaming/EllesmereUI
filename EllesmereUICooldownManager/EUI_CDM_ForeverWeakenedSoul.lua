if EUI_CLIENT_BLOCKED then return end
-- WoW Forever priests: Weakened Soul of the mouseover, target or player as a bar on the Power Word: Shield icon.
local _, ns = ...
if EllesmereUI.IS_FOREVER ~= true then return end
local _, playerClass = UnitClass("player")
if playerClass ~= "PRIEST" then return end

local PWS = { [17] = true, [592] = true, [600] = true, [3747] = true, [6065] = true, [6066] = true,
    [10898] = true, [10899] = true, [10900] = true, [10901] = true }

-- Enemy players have such debuffs too: where they can attack, another priest's needs a shield this recent.
local GATE = 15.5

local IsSecret = EllesmereUI.IsSecret
local GetTime, UnitGUID, UnitClass = GetTime, UnitGUID, UnitClass

local ws = {}
ns._ws = ws

local guidOf, tokenOf, openUntil = {}, {}, {}
local onlyPriest, gated = true, false
local leftUntil -- the last other priest left: their debuff may still run until then

function ns.CDM_IsWeakenedSoulSpell(sid)
    return PWS[sid] == true
end

local function PlainGUID(unit)
    local guid = UnitGUID(unit)
    if IsSecret(guid) then return nil end
    return guid
end

-- missed: absorb changes may have gone unheard until now.
function ws.RebuildRoster(missed)
    local wasGated, hadPriest = gated, not onlyPriest and not gated
    wipe(guidOf)
    wipe(tokenOf)
    onlyPriest = true
    local me = PlainGUID("player")
    if me then guidOf.player, tokenOf[me] = me, "player" end
    local raid = IsInRaid()
    for i = 1, raid and GetNumGroupMembers() or GetNumGroupMembers() - 1 do
        local unit = (raid and "raid" or "party") .. i
        local guid = PlainGUID(unit)
        if not guid then
            onlyPriest = false
        elseif guid ~= me then
            guidOf[unit], tokenOf[guid] = guid, unit
            local _, class = UnitClass(unit)
            if IsSecret(class) or class == nil or class == "PRIEST" then onlyPriest = false end
        end
    end
    local _, zone = IsInInstance()
    local safe = zone == "party" or zone == "raid" or zone == "scenario"
    gated = not onlyPriest and not safe
    if not onlyPriest or not safe then
        leftUntil = nil
    elseif hadPriest then
        leftUntil = GetTime() + GATE
    end
    if not gated then
        wipe(openUntil)
        return
    end
    for guid in pairs(openUntil) do
        if not tokenOf[guid] then openUntil[guid] = nil end
    end
    -- An earlier shield of an unwatched member is unknown, so the gate starts open.
    local reopen, till = missed or not wasGated, GetTime() + GATE
    for guid in pairs(tokenOf) do
        if reopen or openUntil[guid] == nil then openUntil[guid] = till end
    end
end

function ws.PickUnit()
    local guid = PlainGUID("mouseover")
    local unit = guid and tokenOf[guid]
    if unit then return unit end
    guid = PlainGUID("target")
    return guid and tokenOf[guid] or "player"
end

local function OpenUntil(unit)
    local guid = guidOf[unit]
    local till = guid and openUntil[guid]
    return till and GetTime() < till and till or nil
end

-- True: only own casts count. Second return: when that changes by itself.
function ws.UseMine(unit)
    if not gated then
        if leftUntil and GetTime() < leftUntil then return false, leftUntil end
        return onlyPriest
    end
    local till = OpenUntil(unit)
    return till == nil, till
end

-- True when this opened a closed gate.
function ws.OnAbsorb(unit)
    if IsSecret(unit) then return false end
    local guid = guidOf[unit]
    if not guid then return false end
    local wasOpen = OpenUntil(unit) ~= nil
    openUntil[guid] = GetTime() + GATE
    return not wasOpen
end

local AK = EllesmereUI.AuraKit
local worker = AK.NewBuildWorker()
local cdmBarIcons, barDataByKey, _ecmeFC = ns.cdmBarIcons, ns.barDataByKey, ns._ecmeFC
local LEVEL = 19 -- above glows and the raised countdown, below the keybind and stack text
local DIM = 0.5

local KINDS = { "mine", "any" }
-- No spell ID match on friendly units: shorter debuffs move the line FAR left, all up to 15 s move it back, so only 9 to 15 s ones stay.
local FILTERS = {
    mine = { "HARMFUL", "PLAYER", "!DISPELLABLE" },
    any = { "HARMFUL", "!DISPELLABLE", "!CROWD_CONTROL" },
}
local DURATION, SHORTER = 15, 9 -- a heal with Renewed Hope takes up to 5 s off; lookalikes in a group last 8 s at most
local FAR = 20000
local WEAKENED_SOUL = 6788
-- Reckless Swings, Mind Vision, Prototype Nitro Boosts, Dazed: the shorter debuffs of group members.
local LOOKALIKES = { 1329555, 1221421, 1231091, 15571 }
local MAX = 20 -- the same for both groups, else more debuffs than that could leave a wrong button on the icon
AK.styles["cdm:weakenedsoul"] = { noRegions = true, width = 1, height = 1 }

-- [icon] = { sig, want, set, sets = { [sig] = { mine, any } } }: one pair of containers per look
-- (size, color, mask), kept, so a look that comes back (a Width Match bar losing and gaining an
-- icon in combat) builds nothing.
local states = setmetatable({}, { __mode = "k" })
local REST = 0.3 -- a new look is built once it rests this long (a slider drag); the last one stays up
local active, seen = {}, {}
local listening, absorbOn, watching, wantWatch = false, false, false, false
local closeTimer, closeAt
local ef = ns.TakeShell()
local hover = ns.TakeShell()

local function BarColor(ss)
    if ss.wsBarColor then
        return ss.wsBarR or 0.7, ss.wsBarG or 0.4, ss.wsBarB or 1, ss.wsBarA or 1
    end
    return 0.7, 0.4, 1, 1
end

local function IconSize(icon)
    local w, h = icon:GetSize()
    if IsSecret(w) or IsSecret(h) or not w or not h or w <= 0 or h <= 0 then return 40, 40 end
    return math.floor(w + 0.5), math.floor(h + 0.5)
end

-- Bar height, and its lift above the bottom edge.
local function Layout(icon)
    local _, h = IconSize(icon)
    local fc = _ecmeFC[icon]
    local shape = fc.shapeApplied and fc.shapeName
    -- Round and pointed shapes have almost no width at the bottom edge.
    local shaped = shape and shape ~= "none" and shape ~= "cropped" and shape ~= "square" and shape ~= "csquare"
    return math.max(3, math.floor(h * 0.125 + 0.5)), shaped and math.floor(h * 0.2 + 0.5) or 0
end

local function IconMask(icon)
    local fc = _ecmeFC[icon]
    local round = fc.auraRound
    if round and round.on then return round.mask end
    local shape = fc.shapeApplied and fc.shapeName
    if shape and shape ~= "none" and shape ~= "cropped" then return fc.shapeMask end
    if ns.CdmBlizzIcons and ns.CdmBlizzIcons() then return ns.CdmBlizzIconMask(icon) end
    return nil
end

-- The game locks a button's regions once they are built, so everything baked in is part of the signature.
local function Signature(icon, ss)
    local r, g, b, a = BarColor(ss)
    local height, lift = Layout(icon)
    local w, h = IconSize(icon)
    return table.concat({ r, g, b, a, height, lift, w, h, tostring(IconMask(icon)) }, ";")
end

local function Mask(tex, mask)
    -- An error in here would take the whole slot down.
    if mask then pcall(tex.AddMaskTexture, tex, mask) end
end

local function NoMouse(button)
    button:SetMouseMotionEnabled(false)
    -- The game can refuse this in combat, and an error here would lose the drawing.
    pcall(button.SetMouseClickEnabled, button, false)
end

local function InitButton(button, icon, ss)
    NoMouse(button)
    -- The layout places the button, so the drawing takes its size from the icon.
    local host = CreateFrame("Frame", nil, button)
    host:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    host:SetSize(IconSize(icon))
    local r, g, b, a = BarColor(ss)
    local height, lift = Layout(icon)
    local mask = IconMask(icon)
    local dim = host:CreateTexture(nil, "ARTWORK")
    dim:SetAllPoints(host)
    dim:SetColorTexture(0, 0, 0, DIM)
    Mask(dim, mask)
    local bar = CreateFrame("StatusBar", nil, host)
    bar:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", 0, lift)
    bar:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, lift)
    bar:SetHeight(height)
    bar:SetStatusBarTexture("Interface\\AddOns\\EllesmereUI\\media\\white-square.png")
    bar:SetStatusBarColor(r, g, b)
    bar:SetAlpha(a)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetColorTexture(0, 0, 0, 0.7)
    Mask(bg, mask)
    Mask(bar:GetStatusBarTexture(), mask)
    button:SetDurationBar(bar, {
        interpolation = Enum.StatusBarInterpolation.Immediate,
        direction = Enum.StatusBarTimerDirection.RemainingTime,
    })
end

local function HideSet(set)
    for _, kind in ipairs(KINDS) do
        if set and set[kind] then set[kind].proxy:Hide() end
    end
end

-- With one shorter debuff up, the last button by name lands on the icon: this order makes it Weakened Soul.
local function SortDirection()
    local name = C_Spell.GetSpellName(WEAKENED_SOUL)
    local before, after = 0, 0
    for _, id in ipairs(LOOKALIKES) do
        local other = C_Spell.GetSpellName(id)
        if name and other then
            if other < name then before = before + 1 else after = after + 1 end
        end
    end
    return after > before and AuraContainerSortDirection.Reverse or AuraContainerSortDirection.Normal
end

local function AddGroup(container, kind, key, maxDuration, spacing, init)
    AK.AddGroupToContainer(container, {
        key = key, style = "cdm:weakenedsoul", filter = FILTERS[kind], maxFrameCount = MAX,
        candidateFilters = { maxDuration = maxDuration, isFromPlayerOrPlayerPet = kind == "any" or nil },
        sortMethod = AuraContainerSortMethod.NameOnly, sortDirection = SortDirection(),
        layout = { elementSpacing = spacing, elementWidth = 0, elementHeight = 0 },
        extraInit = init,
    })
end

local function Build(icon, set, ss, kind)
    local proxy = CreateFrame("Frame", nil, icon)
    proxy:SetAllPoints(icon)
    proxy:Hide()
    local container = AK.CreateContainerShell(proxy, { point = { "TOPLEFT" } })
    AddGroup(container, kind, "shorter", SHORTER, -FAR, NoMouse)
    AddGroup(container, kind, "ws", DURATION, FAR, function(button) InitButton(button, icon, ss) end)
    set[kind] = { proxy = proxy, container = container }
end

local Update

local function StopTimer()
    if closeTimer then closeTimer:Cancel() end
    closeTimer, closeAt = nil, nil
end

local function OnGateEnd()
    closeTimer, closeAt = nil, nil
    Update()
end

-- One timer for the shown person; a later end is picked up when it fires.
local function ArmTimer(till)
    if not till then return StopTimer() end
    if closeAt and closeAt <= till then return end
    StopTimer()
    closeAt = till
    closeTimer = C_Timer.NewTimer(till - GetTime(), OnGateEnd)
end

-- reparse: a token may now be another person, so the auras are read again.
function Update(reparse)
    if not next(active) then return StopTimer() end
    local unit = ws.PickUnit()
    local mine, till = ws.UseMine(unit)
    ArmTimer(till)
    for icon in pairs(active) do
        local st = states[icon]
        for _, kind in ipairs(KINDS) do
            local e = st.set and st.set[kind]
            if e then
                if (kind == "mine") == mine then
                    local rebound = e.unit ~= unit
                    if rebound then
                        e.unit = unit
                        e.container:SetUnit(unit)
                    end
                    if not e.proxy:IsShown() then
                        e.proxy:Show()
                        rebound = true
                    end
                    if rebound or reparse then e.container:UpdateAllAuras() end
                else
                    e.proxy:Hide()
                end
            end
        end
    end
end

-- A mouseover clears without an event, so Blizzard's shared state driver reports it.
local function WatchMouseover()
    if watching == wantWatch then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("CDMWeakenedSoulMouseover", WatchMouseover)
        return
    end
    watching = wantWatch
    if watching then
        RegisterStateDriver(hover, "mouseover", "[@mouseover,exists]1;0")
    else
        UnregisterStateDriver(hover, "mouseover")
    end
end

hover:SetScript("OnAttributeChanged", function(_, name)
    if name == "state-mouseover" and listening then Update() end
end)

local function WatchAbsorb()
    local want = listening and gated
    if want == absorbOn then return end
    absorbOn = want
    if want then
        ef:RegisterEvent("UNIT_ABSORB_AMOUNT_CHANGED")
    else
        ef:UnregisterEvent("UNIT_ABSORB_AMOUNT_CHANGED")
    end
end

local function Listen(on)
    if on ~= listening then
        listening = on
        for _, event in ipairs({ "UPDATE_MOUSEOVER_UNIT", "PLAYER_TARGET_CHANGED",
            "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do
            if on then ef:RegisterEvent(event) else ef:UnregisterEvent(event) end
        end
        if on then ws.RebuildRoster(true) end
        WatchAbsorb()
        wantWatch = on
        WatchMouseover()
    end
end

ef:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_ABSORB_AMOUNT_CHANGED" then
        if ws.OnAbsorb(unit) then Update() end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        ws.RebuildRoster(event == "PLAYER_ENTERING_WORLD")
        WatchAbsorb()
        Update(true)
    elseif event == "UPDATE_MOUSEOVER_UNIT" and hover:GetAttribute("state-mouseover") ~= 1 then
        -- Set here so the driver also sees the end of a hover shorter than its interval.
        hover:SetAttribute("state-mouseover", 1)
    else
        Update()
    end
end)

local function Use(icon, st, ss, sig)
    HideSet(st.set)
    local set = st.sets[sig]
    if not set then
        set = {}
        st.sets[sig] = set
    end
    st.sig, st.want, st.set = sig, nil, set
    for _, kind in ipairs(KINDS) do
        if not set[kind] then
            worker:Queue(function()
                if set[kind] then return end
                if not active[icon] or st.set ~= set then
                    -- Built when this look is asked for again.
                    if st.set == set then st.sig = nil end
                    return
                end
                Build(icon, set, ss, kind)
                ns.CDM_WeakenedSoulSync()
            end, "cdm:weakenedsoul")
        end
    end
end

local function Track(icon, ss)
    seen[icon] = true
    active[icon] = true
    local st = states[icon]
    if not st then
        st = { sets = {} }
        states[icon] = st
    end
    local sig = Signature(icon, ss)
    if st.sig == sig then
        st.want = nil
    elseif not st.sig or st.sets[sig] then
        Use(icon, st, ss, sig)
    elseif st.want ~= sig then
        st.want = sig
        C_Timer.NewTimer(REST, function()
            if st.want ~= sig or not active[icon] then return end
            Use(icon, st, ss, sig)
            ns.CDM_WeakenedSoulSync()
        end)
    end
    for _, kind in ipairs(KINDS) do
        local e = st.set and st.set[kind]
        if e then e.container:SetFrameLevel(icon:GetFrameLevel() + LEVEL) end
    end
end

-- After every reanchor and every settings refresh.
function ns.CDM_WeakenedSoulSync()
    if not ns._cdmAnyWeakenedSoul then return end
    wipe(seen)
    for barKey, list in pairs(cdmBarIcons) do
        local bd = barDataByKey[barKey]
        if bd and not bd.isGhostBar and not ns.IsBarBuffFamily(bd) then
            for i = 1, #list do
                local icon = list[i]
                local fc = icon and _ecmeFC[icon]
                local sid = fc and fc.spellID
                if sid and (PWS[sid] or PWS[fc.baseSpellID]) and not fc.isHostedBuff
                   and not ns.CdmIsInjectedFrame(icon) then
                    local ss = ns.ResolveSpellSettings(icon, sid, false, ns.CdmSettingsBar(icon, barKey))
                    if ss and ss.weakenedSoul then Track(icon, ss) end
                end
            end
        end
    end
    for icon in pairs(active) do
        if not seen[icon] then
            active[icon] = nil
            states[icon].want = nil
            HideSet(states[icon].set)
        end
    end
    Listen(next(active) ~= nil)
    Update()
end

function ns.RescanWeakenedSoulFlag()
    if ns._cdmAnyWeakenedSoul or ns._weakenedSoulFlagScanned or not EllesmereUIDB then return end
    ns._weakenedSoulFlagScanned = true
    ns.ForEachSavedSettingsBlock(function(ss)
        if rawget(ss, "weakenedSoul") then
            ns._cdmAnyWeakenedSoul = true
            -- Login runs this before a reload in combat locks the driver again; the icons come later.
            wantWatch = true
            WatchMouseover()
            return true
        end
    end)
end
