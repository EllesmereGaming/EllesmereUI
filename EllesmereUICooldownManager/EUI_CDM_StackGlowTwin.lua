if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_StackGlowTwin.lua
--
--  Glow at Stacks drawn by the game (a GLOW TWIN). The icon's own glow
--  (StackGlow_Configure / StackGlow_Feed in EllesmereUICdmHooks.lua) compares
--  the count Lua reads off Blizzard's buff item, which in restricted content is
--  stale (the item's copy of the aura is written when the aura is gained),
--  secret or missing. Where a count can hide (an instance, or /euidev:
--  ns.CdmCountsMayHide), an icon whose Glow at Stacks watches an aura on the
--  player gets a twin instead: a one-slot aura container of its own, whose
--  button the game shows while the aura is up and whose count text the game
--  writes through a rule formatter (ns.CdmGateFormatter: a long string while
--  the count meets the comparison, one narrow character otherwise). A mask to
--  that text's right edge (ns.CdmBuildGate) bounds the glow, so the glow shows
--  exactly while the comparison holds and no Lua runs for it in combat. The
--  glow is the shared engine glow (C-side animations), bound to the button
--  where the client lets the button run them (Glows.BindEngineHost; WoW
--  Forever plays it unbound).
--
--  The container sits on a proxy of ours, parented and anchored to UIParent,
--  placed by number over the icon and taking the icon's scale: an engine
--  subtree never joins Blizzard's item or our bar in a frame tree or anchor
--  family. It follows the icon one coalesced frame after the icon's bar lays
--  out (ns._AuraCustomPoke), moves, resizes, shows or hides, and takes the
--  bar's opacity (0 out of combat under Show Glows Only in Combat). The proxy
--  never shows or hides in combat: alpha does it. Nothing is read from the slot.
--
--  Contract: StackGlow_Configure calls ns.StackGlowTwin_Configure(icon, st,
--  changed) with the icon's resolved settings (st nil retires the twin). While
--  a twin draws, the icon's hook record carries fd.sgTwin and StackGlow_Feed
--  stands down. A twin is built only out of combat (the plain read keeps the
--  glow until then); an aura on another unit (the entry's selfAura false) and
--  a client that refuses the gate keep the plain read.
--
--  Cost: nothing is built until an icon has Glow at Stacks inside an instance
--  or under /euidev; then one container per such icon, released when the
--  answer turns (a loading screen, /euidev off).
-------------------------------------------------------------------------------
local _, ns = ...

local IsSecret = EllesmereUI.IsSecret
local ceil, max = math.ceil, math.max
-- 12.2 ACCESS [CooldownViewer items]: Place leaves an item that refuses our
-- calls where its twin last stood (ns.CdmSkip).
local IS_122 = EllesmereUI.IS_122 == true

local STYLE = "cdmStackGlowTwin"
-- The proxy's level over the icon: the container one above, the button and the
-- glow above that, so the glow sits where the icon's own glows do (+16), over
-- its border and swipe and under its text (+23).
local PROXY_LEVEL = 13
-- The gate oversizes the icon by this share of its larger side (at least
-- MIN_PAD) on every side, so an open mask covers the glow's overhang.
local PAD_SHARE, MIN_PAD = 0.4, 12

local AK                     -- EllesmereUI.AuraKit, resolved at first build
local recs = {}              -- icon -> its twin record (kept: the proxy is reused)
local nWanted, nBuilt = 0, 0 -- records with settings; records with a container
local due = {}               -- records to place on the next frame
local barKeyOf = setmetatable({}, { __mode = "k" })  -- bar frame we follow -> its key
local idsGen = 0             -- bumped when spells change (overrides, ranks)
local spellsOwed             -- a judge pass waits for the next layout
local waitLift               -- a paint waits for the restriction lift
local liftHooked
local inCombat = false

local function Report(err)
    if ns.CdmReportTwinError then ns.CdmReportTwinError(err) end
end

-- The comparison as the gate's open range [lo, hi) (hi nil: no upper bound).
local function Range(op, n)
    if op == "gt" then return n + 1 end
    if op == "lt" then return 0, n end
    if op == "lte" then return 0, n + 1 end
    if op == "eq" then return n, n + 1 end
    return n
end
ns.CdmGateRange = Range  -- the Bar Glows At Stacks gates (EUI_CDM_BarGlowStackGate.lua)

-- The aura ids the icon's entry tracks, from Blizzard's copy of the entry (never
-- secret), with their override and base forms, and whether that aura is on the
-- player. Kept per cooldown ID until spells change (an appearance pass asks on
-- every call). nil: no twin can draw it.
local function IdsOf(rec)
    local icon = rec.icon
    local cdID = icon.cooldownID
    if IsSecret(cdID) or type(cdID) ~= "number" then return nil end
    if rec.idsCd == cdID and rec.idsGen == idsGen then return rec.ids, rec.include end
    rec.idsCd, rec.idsGen, rec.ids, rec.include = cdID, idsGen, nil, nil
    local gci = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo
    local info = gci and gci(cdID)
    if type(info) ~= "table" then return nil end
    local selfAura = info.selfAura
    if IsSecret(selfAura) or selfAura ~= true then return nil end
    -- WoW Forever's linked debuff on the caster: no helpful aura on the player.
    if ns.CDM_LinkedAuraBarFull and ns.CDM_LinkedAuraBarFull(icon) then return nil end
    local add = ns.CdmAddAuraID
    if not add then return nil end
    local include = {}
    add(include, info.spellID)
    add(include, info.overrideSpellID)
    add(include, info.overrideTooltipSpellID)
    local linked = info.linkedSpellIDs
    if type(linked) == "table" then
        for k = 1, #linked do add(include, linked[k]) end
    end
    -- The aura variant the item names (secret-probed inside).
    if ns.GetCanonicalSpellIDForFrame then add(include, ns.GetCanonicalSpellIDForFrame(icon)) end
    local list = {}
    for id in pairs(include) do list[#list + 1] = id end
    if #list == 0 then return nil end
    table.sort(list)
    rec.ids, rec.include = table.concat(list, ","), include
    return rec.ids, include
end

-- What the icon wants now: its ids, include set and gate (nil = no twin).
local function Want(rec)
    local st = rec.st
    if not (st and st.threshold and rec.barKey) then return nil end
    if not (ns.CdmCountsMayHide and ns.CdmCountsMayHide()) then return nil end
    local ids, include = IdsOf(rec)
    if not ids then return nil end
    local lo, hi = Range(st.operator, st.threshold)
    local fmt = ns.CdmGateFormatter and ns.CdmGateFormatter(lo, hi)
    if not fmt then return nil end
    return ids, include, lo, hi, fmt
end

local function SetAlpha(rec, a)
    if rec.a == a then return end
    rec.a = a
    rec.proxy:SetAlpha(a)
end

-- The glow is the twin's while bound: the plain feed stands down
-- (StackGlow_Feed), and the buff tick hands it over at its next pass.
local function SetBound(rec, on)
    on = (on and rec.container) and true or nil
    if rec.bound == on then return end
    rec.bound = on
    local fd = ns._hookFrameData and ns._hookFrameData[rec.icon]
    if fd then fd.sgTwin = on end
    if not on and rec.proxy then SetAlpha(rec, 0) end
    ns._btDirty = true
    if ns.ArmBuffTicker then ns.ArmBuffTicker() end
end

local follow = CreateFrame("Frame")
follow:Hide()

local function Due(rec)
    due[rec] = true
    follow:Show()
end

local function DueAll()
    for _, rec in pairs(recs) do
        if rec.container then Due(rec) end
    end
end

-- Size the glow and its gate for the icon's laid-out size and (re)start the glow
-- in the icon's resolved Buff Glow look. Only inside the button's creation window
-- or while auras are not restricted (the button's subtree refuses our calls).
local function Paint(rec)
    local root, st = rec.root, rec.st
    if not (root and st) then return end
    rec.needPaint = nil
    local w, h = rec.pw or 36, rec.ph or 36
    local pad = ceil(max(w, h) * PAD_SHARE)
    if pad < MIN_PAD then pad = MIN_PAD end
    root:SetSize(w, h)
    ns.CdmPlaceGate(rec.gate, rec.mask, root, pad)
    local spec, extra = rec.spec, rec.extra
    if not spec then
        spec, extra = {}, {}
        rec.spec, rec.extra = spec, extra
    end
    -- The CDM's style numbering is a view over the shared one.
    local view = ns.GLOW_VIEW
    spec.style = (view and view.toShared[st.style]) or st.style
    spec.r, spec.g, spec.b = st.r, st.g, st.b
    spec.lines, spec.thickness, spec.speed = st.lines, st.thickness, st.speed
    spec.bg = st.background or nil
    spec.bgR, spec.bgG, spec.bgB = st.bgR, st.bgG, st.bgB
    extra.maskWith = rec.mask
    EllesmereUI.Glows.StartSpecGlow(root, spec, w, h, "engine", extra)
    -- The gate bounds every texture the glow draws, the animated ants and their
    -- backgrounds too (the engine start binds a mask on its flipbook styles only).
    -- Textures alone: the ants' own edge masks answer as textures otherwise.
    local mask = rec.mask
    for _, r in ipairs({ root:GetRegions() }) do
        if r:GetObjectType() == "Texture" and r._euiTGMask ~= mask then
            r._euiTGMask = mask
            r:AddMaskTexture(mask)
        end
    end
end

-- The slot's creation window: the button fills the proxy; the glow's host (root,
-- one explicit size centered on the button, its only anchor to it) and the gate
-- on a frame of its own (the mask pass above binds every texture of root); then
-- the first paint and the gate's binding. A refused binding leaves the twin
-- unbound, so the plain read keeps the glow. Armored by its caller.
local function InitSlot(rec, button, d, fmt)
    if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
    if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
    button:SetAllPoints(rec.proxy)
    local root = CreateFrame("Frame", nil, button)
    root:SetPoint("CENTER", button, "CENTER", 0, 0)
    root:SetSize(36, 36)
    root:EnableMouse(false)
    local gf = CreateFrame("Frame", nil, root)
    gf:SetAllPoints(root)
    local gate, mask = ns.CdmBuildGate(gf, root, MIN_PAD)
    rec.button, rec.root, rec.gate, rec.mask = button, root, gate, mask
    -- A slot button always shows, so an unbound host (no shown-animation hook on
    -- the client) still draws: its animation plays while the button hides too.
    local Glows = EllesmereUI.Glows
    Glows.BindEngineHost(root, button, d)
    Glows.PrewarmEngineHost(root, 36, 36)
    Paint(rec)
    local ok, err = pcall(button.SetApplicationCount, button, gate, { formatter = fmt })
    if not ok then
        Report(err)
        return
    end
    rec.gateOK = true
end

local function Release(rec)
    if not rec.container then return end
    AK.ReleaseContainer(rec.container)
    rec.container, rec.button, rec.root, rec.gate, rec.mask = nil, nil, nil, nil, nil
    rec.bIds, rec.bLo, rec.bHi, rec.gateOK, rec.bCd = nil, nil, nil, nil, nil
    nBuilt = nBuilt - 1
    due[rec] = nil
    SetAlpha(rec, 0)
    if not InCombatLockdown() then rec.proxy:Hide() end
end

local function Build(rec, ids, include, lo, hi, fmt)
    local proxy = rec.proxy
    if not proxy then
        proxy = CreateFrame("Frame", nil, UIParent)
        proxy:SetSize(1, 1)
        proxy:EnableMouse(false)
        rec.proxy = proxy
    end
    rec.a = nil
    SetAlpha(rec, 0)
    proxy:Show()
    rec.pl, rec.pb, rec.pw, rec.ph, rec.strata, rec.level = nil, nil, nil, nil, nil, nil
    -- The icon's laid-out size before the slot exists: its creation window paints
    -- the glow, and while auras are restricted a repaint waits for the lift, so
    -- the first paint is cut for the icon (Place keeps it, in the icon's units).
    local iw, ih = rec.icon:GetSize()
    if not (IsSecret(iw) or IsSecret(ih)) and type(iw) == "number" and type(ih) == "number"
       and iw >= 5 and ih >= 5 then
        rec.pw, rec.ph = iw, ih
    end
    rec.bIds, rec.bLo, rec.bHi = ids, lo, hi
    -- The entry the twin was built for (IdsOf just read it off the item).
    rec.bCd = rec.idsCd
    rec.gateOK, rec.needPaint = nil, true
    AK.styles[STYLE] = AK.styles[STYLE] or { width = 1, height = 1, noRegions = true }
    -- Display only, never a click or tooltip target. An uncaught error in the
    -- creation window aborts the engine's frame batch: caught and reported.
    rec.container = AK.CreateContainer(proxy, "player", {
        point = { "CENTER", proxy, "CENTER", 0, 0 },
        slots = { {
            key = "glow",
            filter = ns.CdmPlayerAuraFilter,
            candidateFilters = { includeSpellIDs = include },
            style = STYLE,
            extraInit = function(button, d)
                local ok, err = pcall(InitSlot, rec, button, d, fmt)
                if not ok then Report(err) end
            end,
        } },
    })
    nBuilt = nBuilt + 1
end

local JudgeAll  -- below (Judge defers to it)

-- Build, keep or release an icon's twin for what it wants now. Built only out of
-- combat: a twin that no longer matches is released at once (the plain read
-- takes the glow) and the new one waits for combat's end.
local function Judge(rec)
    local ids, include, lo, hi, fmt = Want(rec)
    if rec.container and ids == rec.bIds and lo == rec.bLo and hi == rec.bHi then
        SetBound(rec, rec.gateOK)
        if rec.bound and rec.needPaint then Due(rec) end
        return
    end
    SetBound(rec, false)
    Release(rec)
    if not ids then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("CDMStackGlowTwins", JudgeAll)
        return
    end
    AK = AK or EllesmereUI.AuraKit
    if not liftHooked and AK.OnRestrictionLift then
        liftHooked = true
        AK.OnRestrictionLift(function()
            if not waitLift then return end
            waitLift = nil
            for _, r in pairs(recs) do
                if r.needPaint and r.container then Due(r) end
            end
        end)
    end
    Build(rec, ids, include, lo, hi, fmt)
    SetBound(rec, rec.gateOK)
    Due(rec)
end

JudgeAll = function()
    for _, rec in pairs(recs) do Judge(rec) end
end

-- A twin no item of its bar needs any more: its settings and container go.
local function Retire(rec)
    if rec.st then
        rec.st = nil
        nWanted = nWanted - 1
    end
    SetBound(rec, false)
    Release(rec)
    if nWanted == 0 and ns.CdmHideWatch then ns.CdmHideWatch("stackGlowTwin", nil) end
end

-- Blizzard pools its buff items, so the item a twin follows can be handed
-- another entry (another item takes the aura's entry, as when Blizzard lays its
-- buff icons out again). An item holding an entry no bar places gets no
-- appearance pass, so nothing retires its twin: it stayed bound to that item in
-- Blizzard's own grid and drew the glow there (web bug #777). The twin's
-- container watches the aura, not the item, so it moves to the item of its bar
-- that holds the entry now (also in combat, where a new twin cannot be built);
-- one that item already has a twin of its own (or no longer wants) retires.
-- With no such item on the bar the twin stays dark until one shows. Called from
-- Place, inside the follow pass (it never adds to `due`): true when the twin
-- moved and Place goes on with the new item.
local function Rehome(rec)
    local list = ns.cdmBarIcons and ns.cdmBarIcons[rec.barKey]
    local to
    if list then
        for i = 1, #list do
            local f = list[i]
            local cd = f and f.cooldownID
            -- A placeholder carries the entry's id but never its aura.
            if f ~= rec.icon and not f._isPlaceholderFrame
               and not IsSecret(cd) and cd == rec.bCd then
                to = f
                break
            end
        end
    end
    if not to then return false end
    local other = recs[to]
    if other and (other.container or not other.st) then
        Retire(rec)
        return false
    end
    local fds = ns._hookFrameData
    local fd = fds and fds[rec.icon]
    if fd then fd.sgTwin = nil end
    recs[rec.icon] = nil
    recs[to] = rec
    rec.icon = to
    if other then
        -- The item's own record (built in combat, waiting) gives way: one record
        -- stands for the entry, under the item's own settings.
        rec.st = other.st
        nWanted = nWanted - 1
    end
    rec.pl, rec.strata, rec.level = nil, nil, nil
    fd = fds and fds[to]
    if fd then fd.sgTwin = rec.bound end
    ns._btDirty = true
    if ns.ArmBuffTicker then ns.ArmBuffTicker() end
    return true
end

-- Whether the twin's bar claimed the icon on its last pass. An unclaimed buff
-- item stays in Blizzard's viewer at full alpha, so alpha alone cannot tell.
local function OnBar(rec, icon)
    local list = ns.cdmBarIcons and ns.cdmBarIcons[rec.barKey]
    if not list then return false end
    for i = 1, #list do
        if list[i] == icon then return true end
    end
    return false
end

-- Whether the icon stands on its bar's anchor. A Blizzard layout moves it back
-- to the viewer's grid until RestoreViewerAnchors returns it.
local function AtClaim(icon)
    local fd = ns._hookFrameData and ns._hookFrameData[icon]
    local a = fd and fd._cdmAnchor
    if not a then return true end
    for i = 1, icon:GetNumPoints() do
        local ok, _, rel = pcall(icon.GetPoint, icon, i)
        if not ok or IsSecret(rel) or rel ~= a[2] then return false end
    end
    return true
end

-- Place the twin over its icon (by number, in the icon's units), level it, paint
-- it when due, and give it the bar's opacity while the bar shows the icon.
local function Place(rec)
    local proxy, container = rec.proxy, rec.container
    if not (proxy and container) then return end
    if not rec.bound then
        SetAlpha(rec, 0)
        return
    end
    local icon = rec.icon
    -- 12.2 ACCESS [CooldownViewer items]: nothing moves while the items refuse
    -- (CollectAndReanchor waits for the lift, whose layout places the twin again).
    if IS_122 and ns.CdmSkip(icon) then return end
    -- The item holds another entry now, or its bar no longer claims it: the twin
    -- follows the entry, or goes dark.
    local cd = icon.cooldownID
    local moved = rec.bCd and not IsSecret(cd) and cd ~= rec.bCd
    if moved or not OnBar(rec, icon) then
        if not Rehome(rec) then
            if rec.proxy then SetAlpha(rec, 0) end
            return
        end
        icon = rec.icon
        -- 12.2 ACCESS [CooldownViewer items]: the item the twin moved to may refuse too.
        if IS_122 and ns.CdmSkip(icon) then return end
    end
    -- Off its anchor the icon stands in Blizzard's grid: keep the last spot, the
    -- restore calls the twin again (ns.StackGlowTwin_Follow).
    if not AtClaim(icon) then return end
    local frames = ns.cdmBarFrames
    local barFrame = frames and frames[rec.barKey]
    local a = 0
    if barFrame and barFrame:IsVisible() and not barFrame._visHidden and icon:GetAlpha() > 0 then
        local ok, l, b, w, h = pcall(icon.GetRect, icon)
        if ok and not (IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h))
           and type(l) == "number" and type(b) == "number"
           and type(w) == "number" and type(h) == "number" and w > 0 then
            -- The proxy takes the icon's scale, so the glow is cut in the icon's own
            -- units. It changes only out of combat (the proxy parents an engine
            -- container); until then the placement converts for the scale it has.
            local s = icon:GetEffectiveScale() / UIParent:GetEffectiveScale()
            if proxy._k ~= s and not InCombatLockdown() then
                proxy._k = s
                proxy:SetScale(s)
                rec.pl = nil
            end
            local f = s / (proxy._k or 1)
            l, b, w, h = l * f, b * f, w * f, h * f
            if rec.pw ~= w or rec.ph ~= h then rec.needPaint = true end
            if rec.pl ~= l or rec.pb ~= b or rec.pw ~= w or rec.ph ~= h then
                rec.pl, rec.pb, rec.pw, rec.ph = l, b, w, h
                proxy:ClearAllPoints()
                proxy:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
                proxy:SetSize(w, h)
            end
        end
        -- An icon whose rect cannot be read (hidden since its aura went) keeps
        -- the last spot: its slot shows nothing until the aura is back.
        if rec.pl then
            local strata = icon:GetFrameStrata()
            if rec.strata ~= strata then
                rec.strata = strata
                proxy:SetFrameStrata(strata)
                rec.level = nil
            end
            local lvl = icon:GetFrameLevel() + PROXY_LEVEL
            if rec.level ~= lvl then
                rec.level = lvl
                proxy:SetFrameLevel(lvl)
                pcall(container.SetFrameLevel, container, lvl + 1)
            end
            local bd = ns.barDataByKey and ns.barDataByKey[rec.barKey]
            a = (ns.EffectiveBarAlpha and bd and ns.EffectiveBarAlpha(bd)) or 1
            if ns._cdmGlowOOCGate and not inCombat then a = 0 end
        end
    end
    if rec.needPaint then
        if AK.CanTouchButton(rec.button) then
            local ok, err = pcall(Paint, rec)
            if not ok then Report(err) end
        else
            waitLift = true
        end
    end
    SetAlpha(rec, a)
end

follow:SetScript("OnUpdate", function(self)
    self:Hide()
    for rec in pairs(due) do
        due[rec] = nil
        Place(rec)
    end
end)

-- Our own bar frames: a twin follows its bar's moves, size and visibility one
-- coalesced frame later (hooked once per frame).
local function OnBarMoved(self)
    local key = barKeyOf[self]
    if not key then return end
    for _, rec in pairs(recs) do
        if rec.barKey == key and rec.container then Due(rec) end
    end
end

local function FollowBar(barKey)
    local frames = ns.cdmBarFrames
    local f = barKey and frames and frames[barKey]
    if not f or barKeyOf[f] then return end
    barKeyOf[f] = barKey
    hooksecurefunc(f, "SetPoint", OnBarMoved)
    f:HookScript("OnSizeChanged", OnBarMoved)
    f:HookScript("OnShow", OnBarMoved)
    f:HookScript("OnHide", OnBarMoved)
end

-- A loading screen or /euidev changed whether a count can hide.
local function OnHideEdge()
    JudgeAll()
end

-- StackGlow_Configure (every appearance pass of an icon with Glow at Stacks,
-- and its retirement): st holds the resolved settings (threshold, operator,
-- style, color, lines, thickness, speed, background); changed when they did.
function ns.StackGlowTwin_Configure(icon, st, changed)
    local rec = recs[icon]
    -- Our own stand-ins (placeholders, presets, custom frames) never show the
    -- aura: only Blizzard's item gets a twin.
    if st and (icon._isPlaceholderFrame or icon._isPresetFrame or icon._isCustomBuffFrame) then
        st = nil
    end
    if not st then
        if rec and rec.st then
            rec.st = nil
            nWanted = nWanted - 1
            Judge(rec)
            if nWanted == 0 and ns.CdmHideWatch then ns.CdmHideWatch("stackGlowTwin", nil) end
        end
        return
    end
    if not rec then
        rec = { icon = icon }
        recs[icon] = rec
    end
    if not rec.st then
        nWanted = nWanted + 1
        if nWanted == 1 and ns.CdmHideWatch then ns.CdmHideWatch("stackGlowTwin", OnHideEdge) end
    end
    rec.st = st
    local fc = ns._ecmeFC and ns._ecmeFC[icon]
    -- An icon past Max Icons is laid out on the overflow bar: follow that one.
    local barKey = fc and (fc._overflowLayoutBar or fc.barKey)
    if rec.barKey ~= barKey then
        rec.barKey = barKey
        FollowBar(barKey)
        if rec.container then Due(rec) end
    end
    if changed then rec.needPaint = true end
    Judge(rec)
end

-- ns._AuraCustomPoke: a bar laid out (every pass), or its opacity or visibility
-- changed. One test while no twin is built.
function ns.StackGlowTwin_Poke(barKey)
    if spellsOwed and not InCombatLockdown() then
        spellsOwed = nil
        JudgeAll()
    end
    if nBuilt == 0 then return end
    for _, rec in pairs(recs) do
        if rec.barKey == barKey and rec.container then Due(rec) end
    end
end

-- RestoreViewerAnchors put a claimed icon back on its bar: its twin follows.
function ns.StackGlowTwin_Follow(icon)
    local rec = recs[icon]
    if rec and rec.container then
        Due(rec)
    end
end

-- ns.MarkCDMSpellCacheDirty (talents, spec, a learned spell): every entry's ids
-- are read again; the next layout judges them.
function ns.StackGlowTwin_SpellsChanged()
    if nWanted == 0 then return end
    idsGen = idsGen + 1
    spellsOwed = true
end

-- Combat edges: under Show Glows Only in Combat the twins' opacity follows.
ns._internals.inCombatSetters[#ns._internals.inCombatSetters + 1] = function(v)
    inCombat = v and true or false
    if nBuilt > 0 and ns._cdmGlowGateEverOn then DueAll() end
end
