if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_OwnDrawn.lua  (12.2 only)
--
--  Own-drawn cooldown icons. On 12.2 Blizzard's Essential and Utility items
--  refuse every call from addon code while cooldowns are secret, so they can
--  be neither placed nor styled in a key or a raid. Here each of those items
--  gets a twin: a frame of ours with the item's anatomy (Icon, the ring, the
--  OutOfRange shade, the rounded mask, Cooldown, ChargeCount.Current), one
--  per viewer and cooldownID. The collect pass puts the twin on the bar where
--  it put the item until now; the item itself is parked by the pass like any
--  item with no bar, and its viewer is kept at alpha 0.
--
--  A twin is not drawn from rules of ours. Blizzard's item keeps deciding
--  everything (which source the swipe shows, charges, the tint, the art), and
--  every write it makes to its own parts is replayed on the twin's parts by a
--  post-hook, with the item's state fields copied first. So the hooks the rest
--  of the module installs on an icon's Cooldown and icon texture
--  (DecorateFrame) fire on the twin in the order they fire on an item today,
--  and read the fields they read on an item today. Nothing else in the module
--  knows a twin from an item: it carries cooldownID, viewerFrame and
--  layoutIndex, answers the item methods the module calls, and has no
--  injected-frame flag, so per-spell settings resolve as they do for the item.
--
--  The one thing replayed differently is a value addon code may not pass on:
--    - a secret cooldown time: SetCooldown takes no secret from addon code, so
--      the twin takes the game's own timer object for the source Blizzard
--      chose (spell cooldown, charge recharge, totem slot), asked for the
--      spell the item's own record names. An aura's time has no such object
--      while aura data is restricted: the twin's own timer is hidden for that
--      window and a slot the game draws supplies it (the aura timer, below).
--    - a secret desaturation flag: derived by Blizzard's own rule from the
--      source flags and the spell's never-secret cooldown flags.
--    - a secret "count shown" flag: the count is written through
--      TruncateWhenZero (empty at 0).
--
--  Items refuse our calls for a whole key, and from the first frame after a
--  /reload inside one. The collect pass runs then too, and a twin is made,
--  bound, hooked and first painted without one call on its item: a hook is a
--  write on the item's own Lua table, the scale is its viewer's field, and
--  the first paint asks Blizzard's own choices again (Prime).
--
--  Rules for this file:
--    - Never call a method of the engine's on an item or its parts, unless
--      the item answers (EllesmereUI.CanAccessObject) and the call sits in the
--      collect pass. The post-hooks only read the item's Lua fields and call
--      our own frames.
--    - Never write a key on a Blizzard frame: item state lives in the weak
--      tables below.
--    - Never call an item method that writes item fields or Blizzard's own
--      tables (it would taint them). The ones called here only read:
--      GetSpellID, GetAuraSpellID, GetSpellChargeInfo,
--      HasVisualDataSource_Charges, IsActive, GetCooldownSwipeColor. The
--      item's tooltip method is not one of them (it caches into the item's
--      record and into GameTooltip): the twin fills its tooltip itself.
--
--  Blizzard's Tracked Buffs icons get twins of the same making (the "Buff
--  icon twins" section): those stand in from the start of the collect pass
--  (ns.ObTwinForPass), so its whole buff half runs on frames of ours.
--
--  Reached from: EUI_CDM_HookReanchor.lua (ns.OdSwapLists after Phase 1,
--  ns.OdHasTwin in the Phase 4 park, ns.OdSweep at the end of Phase 4),
--  EUI_CDM_HookPresetCooldowns.lua (ns.OdEach), EUI_CDM_Events.lua
--  (ns.OdResetIdentity), EUI_CDM_CdBuffStacks.lua and EUI_CDM_Glows.lua
--  (ns.OdTwinOf), EUI_CDM_HookPresetFrames.lua (ns.OdAuraPoke) and
--  EUI_CDM_Icons.lua (ns.OdAuraRestyle).
-------------------------------------------------------------------------------
local _, ns = ...

-- 12.2 ACCESS [CooldownViewer items]: the whole file. Live 12.1 and WoW
-- Forever stop here: nothing below is defined, registered or hooked there.
if EllesmereUI.IS_122 ~= true then return end

local _ecmeFC = ns._ecmeFC

local IsSecret = EllesmereUI.IsSecret
local CanAccessObject = EllesmereUI.CanAccessObject
local GetTime = GetTime
local hooksecurefunc = hooksecurefunc

-------------------------------------------------------------------------------
--  State
-------------------------------------------------------------------------------
local twinByCd = {}                                   -- viewer -> { cooldownID -> twin }
local twins = {}                                      -- array of every twin
local twinOf = setmetatable({}, { __mode = "k" })     -- item -> twin
local srcOf = setmetatable({}, { __mode = "kv" })     -- twin -> item
local boundCd = setmetatable({}, { __mode = "k" })    -- item -> cooldownID bound (0 = none)
local hooked = setmetatable({}, { __mode = "k" })     -- item -> forwarders installed
local roots = {}                                      -- viewer -> our parent frame

local function FC(f)
    local c = _ecmeFC[f]
    if not c then c = {}; _ecmeFC[f] = c end
    return c
end

-- The aura timer (below): a twin's Cooldown was shown or hidden; every
-- timer follows its twin on the next frame.
local AuraShown, AuraDueAll

-------------------------------------------------------------------------------
--  Roots. Blizzard's items are children of their viewer and take its alpha:
--  the bar visibility vote (CDMApplyVisibility) and Edit Mode's Opacity both
--  write it. A twin is a child of a root of ours that takes every alpha
--  written to the viewer, and the viewer itself is put back to 0 so the items
--  it still lays out never draw. Never Hide the viewer: its items only get
--  their events while it is shown. While Edit Mode is open the viewer keeps
--  the alpha it was given: Edit Mode draws its selection box on it (the items
--  stay parked off screen by the pass, which runs there).
-------------------------------------------------------------------------------
local emOpen = false

local function RootFor(viewer)
    local r = roots[viewer]
    if r then return r end
    r = CreateFrame("Frame", nil, UIParent)
    r:SetSize(1, 1)
    r:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    r:EnableMouse(false)
    roots[viewer] = r
    local a = viewer:GetAlpha()
    if IsSecret(a) or type(a) ~= "number" then a = 1 end
    r._odAlpha = a
    r:SetAlpha(a)
    local busy = false
    -- zero = true: the viewer goes to 0; false: back to the alpha it was given.
    r._odZero = function(zero)
        busy = true
        viewer:SetAlpha(zero and 0 or r._odAlpha)
        busy = false
    end
    hooksecurefunc(viewer, "SetAlpha", function(_, alpha)
        if busy then return end
        if not IsSecret(alpha) and type(alpha) == "number" then r._odAlpha = alpha end
        r:SetAlpha(alpha)
        if not emOpen then r._odZero(true) end
        AuraDueAll()
    end)
    emOpen = (EllesmereUI.EditModeOpen and EllesmereUI.EditModeOpen()) and true or false
    if not emOpen then r._odZero(true) end
    return r
end

if EventRegistry and EventRegistry.RegisterCallback then
    local OWNER = {}
    EventRegistry:RegisterCallback("EditMode.Enter", function()
        emOpen = true
        for _, r in pairs(roots) do r._odZero(false) end
    end, OWNER)
    EventRegistry:RegisterCallback("EditMode.Exit", function()
        emOpen = false
        for _, r in pairs(roots) do r._odZero(true) end
    end, OWNER)
end

-------------------------------------------------------------------------------
--  The spell of the twin's entry as our cache resolved it: the base spell and
--  its live override, both plain (the collect pass copied them onto the twin's
--  cache). The fallback of the record reads below, and the tooltip's spell
--  when the record's own is hidden.
-------------------------------------------------------------------------------
local FindOverride = C_SpellBook and C_SpellBook.FindSpellOverrideByID

local function EffSid(tw)
    local fc = _ecmeFC[tw]
    if not fc then return nil end
    local base = fc.baseSpellID
    if not base then
        local s = fc.spellID
        if type(s) == "number" and s > 0 then base = s end
    end
    if not base then return nil end
    if FindOverride then
        local o = FindOverride(base)
        if o and o ~= 0 then return o end
    end
    return base
end

-------------------------------------------------------------------------------
--  The spell Blizzard's item itself reads. The timer objects and the derived
--  desaturation must be asked for that spell, which comes from the item's own
--  live record (cooldownInfo), not from our cache: the two can differ (an
--  override the record does not carry, and then the override's charges read
--  idle while the item's recharge runs). The record's IDs can read secret in
--  restricted combat, so each is probed before any test; a secret one is
--  handed back as it is, and the caller passes it on untested (the spell
--  functions take a secret ID from addon code) or drops it.
-------------------------------------------------------------------------------
-- Charges: the override, else the spell (Blizzard's GetSpellChargeInfo).
local function ChargeSid(it, tw)
    local ci = it.cooldownInfo
    if ci then
        local v = ci.overrideSpellID
        if IsSecret(v) or v then return v end
        v = ci.spellID
        if IsSecret(v) or v then return v end
    end
    return EffSid(tw)
end

-- Cooldown and tooltip: the linked spell, the tooltip override, the override,
-- the spell (Blizzard's GetSpellID). For the cooldown, an item row's last
-- used item's spell comes first.
local function RecordSid(it, tw, forCooldown)
    local ci = it.cooldownInfo
    if ci then
        local v
        if forCooldown then
            v = ci.spellIDForCategory
            if IsSecret(v) or v then return v end
            v = ci.overrideSpellIDForCategory
            if IsSecret(v) or v then return v end
        end
        v = ci.linkedSpellID
        if IsSecret(v) or v then return v end
        v = ci.overrideTooltipSpellID
        if IsSecret(v) or v then return v end
        v = ci.overrideSpellID
        if IsSecret(v) or v then return v end
        v = ci.spellID
        if IsSecret(v) or v then return v end
    end
    return EffSid(tw)
end

-------------------------------------------------------------------------------
--  Field copies. The module's hooks and passes read these off the frame they
--  were given, so the twin carries the item's values. Blizzard sets every one
--  of them before the write that the matching forwarder below replays.
-------------------------------------------------------------------------------
local function SyncAura(it, tw)
    tw.auraInstanceID = it.auraInstanceID
    tw.auraSpellID = it.auraSpellID
    tw.auraDataUnit = it.auraDataUnit
    tw.auraDataCached = it.auraDataCached
end

local function SyncCD(it, tw)
    tw.cooldownSwipeColor = it.cooldownSwipeColor
    tw.cooldownUseAuraDisplayTime = it.cooldownUseAuraDisplayTime
    tw.cooldownShowSwipe = it.cooldownShowSwipe
    tw.cooldownShowDrawEdge = it.cooldownShowDrawEdge
    tw.cooldownStartTime = it.cooldownStartTime
    tw.cooldownDuration = it.cooldownDuration
    tw.cooldownModRate = it.cooldownModRate
    tw.cooldownEnabled = it.cooldownEnabled
    tw.cooldownPaused = it.cooldownPaused
    tw.cooldownPlayFlash = it.cooldownPlayFlash
    tw.cooldownDesaturated = it.cooldownDesaturated
    tw.cooldownIsActive = it.cooldownIsActive
    tw.isOnGCD = it.isOnGCD
    tw.isOnActualCooldown = it.isOnActualCooldown
    tw.wasSetFromAura = it.wasSetFromAura
    tw.wasSetFromCharges = it.wasSetFromCharges
    tw.wasSetFromCooldown = it.wasSetFromCooldown
    tw.wasSetFromItem = it.wasSetFromItem
    tw.wasSetFromEditMode = it.wasSetFromEditMode
    tw.cachedChargeSource = it.cachedChargeSource
    tw.totemData = it.totemData
    tw.pandemicStartTime = it.pandemicStartTime
    tw.pandemicEndTime = it.pandemicEndTime
    tw.pandemicAlertTriggerTime = it.pandemicAlertTriggerTime
    SyncAura(it, tw)
end

local function SyncCharge(it, tw)
    tw.cooldownChargesShown = it.cooldownChargesShown
    tw.cooldownChargesCount = it.cooldownChargesCount
    tw.cachedSpellChargeInfo = it.cachedSpellChargeInfo
    tw.cachedSpellCastCount = it.cachedSpellCastCount
    SyncAura(it, tw)
end

local function SyncRange(it, tw)
    tw.spellOutOfRange = it.spellOutOfRange
    tw.rangeCheckSpellID = it.rangeCheckSpellID
    tw.needsRangeCheck = it.needsRangeCheck
end

local function SyncId(it, tw)
    tw.cooldownInfo = it.cooldownInfo
    tw.layoutIndex = it.layoutIndex
    tw.isActive = it.isActive
    tw.isActiveSpell = it.isActiveSpell
    tw.hideWhenInactive = it.hideWhenInactive
end

local function SyncAll(it, tw)
    SyncId(it, tw)
    SyncCD(it, tw)
    SyncCharge(it, tw)
    SyncRange(it, tw)
end

-------------------------------------------------------------------------------
--  Binding. A twin belongs to one viewer's cooldownID for good (a cooldownID
--  that moves to the other viewer gets that viewer's twin, as it gets that
--  viewer's item); which of the viewer's pooled item frames holds the
--  cooldownID can change at any time (the viewer releases and re-acquires its
--  items), also between two passes. So every forwarder asks TwinFor,
--  which follows the item's cooldownID.
-------------------------------------------------------------------------------
local function Rebind(it, cdID)
    local old = twinOf[it]
    if old and srcOf[old] == it then
        srcOf[old] = nil
        local ofc = _ecmeFC[old]
        if ofc and ofc.blizzChild == it then ofc.blizzChild = nil end
    end
    local map = cdID and twinByCd[it.viewerFrame]
    local tw = map and map[cdID] or nil
    twinOf[it] = tw
    boundCd[it] = cdID or 0
    if tw then
        local prev = srcOf[tw]
        if prev and prev ~= it and twinOf[prev] == tw then
            twinOf[prev] = nil
            boundCd[prev] = nil
        end
        srcOf[tw] = it
        -- The proc glow hooks find our icon for a Blizzard item through this.
        FC(tw).blizzChild = it
        SyncAll(it, tw)
    end
    return tw
end

local function TwinFor(it)
    local cdID = it.cooldownID
    if boundCd[it] ~= (cdID or 0) then return Rebind(it, cdID) end
    return twinOf[it]
end

-------------------------------------------------------------------------------
--  The twin's timer. A forwarded write sets tw._odFwd for its duration, so the
--  hooks on the twin's own Cooldown can tell a timer the module's repair
--  hooks armed (ReAssertRealCooldown, the charge re-arms) from one Blizzard
--  asked for. Blizzard's own done handler runs on its own widget, which a
--  repair of ours no longer re-arms, so a timer of ours ending makes the
--  desaturation write Blizzard's done handler made.
-------------------------------------------------------------------------------
local function CdShown(tw, on)
    if tw._odCdShown ~= on then
        tw._odCdShown = on
        tw.Cooldown:SetAlpha(on and 1 or 0)
        AuraShown(tw)
    end
end

local function OnOwnTimer(cd)
    local tw = cd._odTwin
    if tw._odFwd then
        -- The write Blizzard asked for. The flag is taken here, so a timer
        -- the module's hooks arm inside this same write counts as ours.
        tw._odFwd = false
        tw._odOwnArm = false
    else
        tw._odOwnArm = true
    end
end

local function OnTwinDone(cd)
    local tw = cd._odTwin
    if tw._odOwnArm then
        tw._odOwnArm = false
        tw.Icon:SetDesaturated(false)
    end
end

-- The slot of the totem an item holds, or nil (no totem, or its slot is not
-- known). Blizzard's own record while it reads plain. Blizzard can hide the
-- record or its slot while values are hidden: then the slot the player's own
-- cast for the entry filled (EUI_CDM_TotemSlots.lua). A twin whose totem has
-- no known slot waits in totemWait for a pairing (ns.OdTotemPaired).
local totemWait = setmetatable({}, { __mode = "k" })
local function TotemSlot(it, tw)
    local td = it.totemData
    if not IsSecret(td) then
        if type(td) ~= "table" then
            totemWait[tw] = nil
            return nil
        end
        local slot = td.slot
        if not IsSecret(slot) then
            totemWait[tw] = nil
            return slot
        end
    end
    local slot = ns.TotemSlotForEntry(tw.cooldownID)
    totemWait[tw] = (not slot) or nil
    return slot
end

-- The game's timer object for the source Blizzard chose, or nil for an aura
-- (no timer object reaches addon code while aura data is restricted).
local function SecretTimer(it, tw)
    if it.wasSetFromAura then
        local slot = TotemSlot(it, tw)
        if slot and GetTotemDuration then
            return GetTotemDuration(slot)
        end
        return nil
    end
    if it.wasSetFromCharges then
        local sid = ChargeSid(it, tw)
        if not IsSecret(sid) and not sid then return nil end
        return C_Spell.GetSpellChargeDuration and C_Spell.GetSpellChargeDuration(sid) or nil
    end
    local sid = RecordSid(it, tw, true)
    if not IsSecret(sid) and not sid then return nil end
    return C_Spell.GetSpellCooldownDuration and C_Spell.GetSpellCooldownDuration(sid) or nil
end

-- While an aura's secret time cannot be drawn, the twin's Cooldown is hidden,
-- unless the module is showing the real cooldown under the aura (Hide Active
-- State, or the stale-link repair): then its own hooks arm the widget.
local function KeepCdUnderAura(tw)
    local fd = ns._hookFrameData and ns._hookFrameData[tw]
    if fd and fd._hideActiveOverriding then return true end
    local I = ns._hookInternals
    local stale = I and I.CdmStaleLinkedSpell
    if stale and stale(tw) then return true end
    return false
end

-- Blizzard's own rule for the flag (its CacheCooldownValues): never while a
-- charge is in hand, nor while a totem or an aura on the player is on display;
-- otherwise the item's spell is on a real cooldown. isActive and isOnGCD are
-- never secret.
local function DerivedDesat(it, tw)
    if it.wasSetFromCharges then return false end
    if it.wasSetFromAura then
        if it.totemData then return false end
        local unit = it.auraDataUnit
        if IsSecret(unit) or unit == "player" then return false end
    end
    local sid = RecordSid(it, tw, true)
    if not IsSecret(sid) and not sid then return false end
    local info = C_Spell.GetSpellCooldown(sid)
    if not info then return false end
    local active, gcd = info.isActive, info.isOnGCD
    if IsSecret(active) or IsSecret(gcd) then return false end
    return (active and not gcd) and true or false
end

local TruncateWhenZero = C_StringUtil and C_StringUtil.TruncateWhenZero

-- The count while its "shown" flag is hidden from us. Blizzard writes the
-- count only when it shows it, so it is written here, empty at 0.
local function PaintSecretCount(it, tw)
    tw._odCountSecret = true
    local tcc = tw.ChargeCount
    tcc:Show()
    local text = ""
    if TruncateWhenZero then
        local ok, s = pcall(TruncateWhenZero, it.cooldownChargesCount)
        if ok and s ~= nil then text = s end
    end
    tcc.Current:SetText(text)
end

-------------------------------------------------------------------------------
--  Forwarders: one set per item frame, installed in the collect pass. Each
--  replays one write of Blizzard's on the twin bound to the item at that
--  moment. An install calls nothing on the item: hooksecurefunc reads the
--  method through the item's (or its part's) table and stores its wrapper
--  there, so it also goes on an item that refuses our calls.
-------------------------------------------------------------------------------
-- The pandemic window. The module's Pandemic Glow hooks these three item
-- methods on the icon it draws on (ns.HookPandemicState, from the buff
-- ticker), so a twin carries a stub of each, called here after Blizzard's own
-- ran on the item. Blizzard's own indicator stays on its item, unseen.
local function HookPandemic(it)
    if it.ShowPandemicStateFrame then
        hooksecurefunc(it, "ShowPandemicStateFrame", function()
            local tw = TwinFor(it)
            if tw then tw:ShowPandemicStateFrame() end
        end)
    end
    if it.HidePandemicStateFrame then
        hooksecurefunc(it, "HidePandemicStateFrame", function()
            local tw = TwinFor(it)
            if tw then tw:HidePandemicStateFrame() end
        end)
    end
    if it.SetPandemicAlertTriggerTime then
        hooksecurefunc(it, "SetPandemicAlertTriggerTime", function()
            local tw = TwinFor(it)
            if not tw then return end
            tw.pandemicStartTime = it.pandemicStartTime
            tw.pandemicEndTime = it.pandemicEndTime
            tw.pandemicAlertTriggerTime = it.pandemicAlertTriggerTime
            tw:SetPandemicAlertTriggerTime()
        end)
    end
end

local function HookItem(it)
    local cd, tex, cc, oor = it.Cooldown, it.Icon, it.ChargeCount, it.OutOfRange

    hooksecurefunc(cd, "Clear", function()
        local tw = TwinFor(it)
        if not tw then return end
        SyncCD(it, tw)
        CdShown(tw, true)
        tw._odFwd = true
        tw.Cooldown:Clear()
        tw._odFwd = false
    end)
    hooksecurefunc(cd, "SetSwipeColor", function(_, r, g, b, a)
        local tw = TwinFor(it)
        if not tw then return end
        SyncCD(it, tw)
        tw.Cooldown:SetSwipeColor(r, g, b, a)
    end)
    hooksecurefunc(cd, "SetDrawSwipe", function(_, on)
        local tw = TwinFor(it)
        if tw and not IsSecret(on) then tw.Cooldown:SetDrawSwipe(on) end
    end)
    hooksecurefunc(cd, "SetDrawEdge", function(_, on)
        local tw = TwinFor(it)
        if tw and not IsSecret(on) then tw.Cooldown:SetDrawEdge(on) end
    end)
    hooksecurefunc(cd, "SetUseAuraDisplayTime", function(_, on)
        local tw = TwinFor(it)
        if tw and not IsSecret(on) then tw.Cooldown:SetUseAuraDisplayTime(on) end
    end)
    hooksecurefunc(cd, "SetCooldown", function(_, start, duration, modRate)
        local tw = TwinFor(it)
        if not tw then return end
        local tcd = tw.Cooldown
        if not (IsSecret(start) or IsSecret(duration) or IsSecret(modRate)) then
            CdShown(tw, true)
            tw._odFwd = true
            tcd:SetCooldown(start, duration, modRate)
            tw._odFwd = false
            return
        end
        local obj = SecretTimer(it, tw)
        if obj then
            CdShown(tw, true)
            tw._odFwd = true
            tcd:SetCooldownFromDurationObject(obj)
            tw._odFwd = false
        else
            -- An aura's secret time: the aura timer draws it, for the unit
            -- whose aura the item shows now.
            CdShown(tw, KeepCdUnderAura(tw))
            AuraShown(tw)
        end
    end)
    hooksecurefunc(cd, "Pause", function()
        local tw = TwinFor(it)
        if tw then tw.Cooldown:Pause() end
    end)
    hooksecurefunc(cd, "Resume", function()
        local tw = TwinFor(it)
        if tw then tw.Cooldown:Resume() end
    end)

    hooksecurefunc(tex, "SetTexture", function(_, ...)
        local tw = TwinFor(it)
        if not tw then return end
        SyncId(it, tw)
        tw.Icon:SetTexture(...)
    end)
    hooksecurefunc(tex, "SetDesaturated", function(_, on)
        local tw = TwinFor(it)
        if not tw then return end
        if IsSecret(on) then on = DerivedDesat(it, tw) end
        tw.Icon:SetDesaturated(on)
    end)
    hooksecurefunc(tex, "SetVertexColor", function(_, r, g, b, a)
        local tw = TwinFor(it)
        if not tw then return end
        SyncRange(it, tw)
        tw.Icon:SetVertexColor(r, g, b, a)
    end)

    if cc then
        hooksecurefunc(cc, "SetShown", function(_, on)
            local tw = TwinFor(it)
            if not tw then return end
            SyncCharge(it, tw)
            if not IsSecret(on) then
                tw._odCountSecret = false
                tw.ChargeCount:SetShown(on)
                return
            end
            PaintSecretCount(it, tw)
        end)
        if cc.Current then
            hooksecurefunc(cc.Current, "SetText", function(_, text)
                local tw = TwinFor(it)
                -- With the shown flag secret the SetShown forwarder above owns the text.
                if tw and not tw._odCountSecret then tw.ChargeCount.Current:SetText(text) end
            end)
        end
    end
    if oor then
        hooksecurefunc(oor, "SetShown", function(_, on)
            local tw = TwinFor(it)
            if tw and not IsSecret(on) then tw.OutOfRange:SetShown(on) end
        end)
    end

    -- Item methods the module hooks per frame: the twin carries a stub of
    -- each, called here after Blizzard's own ran.
    if it.TriggerAvailableAlert then
        hooksecurefunc(it, "TriggerAvailableAlert", function()
            local tw = TwinFor(it)
            if tw then tw:TriggerAvailableAlert() end
        end)
    end
    if it.RefreshSpellTexture then
        hooksecurefunc(it, "RefreshSpellTexture", function()
            local tw = TwinFor(it)
            if tw then tw:RefreshSpellTexture() end
        end)
    end
    if it.RefreshSpellChargeInfo then
        hooksecurefunc(it, "RefreshSpellChargeInfo", function()
            local tw = TwinFor(it)
            if tw then tw:RefreshSpellChargeInfo() end
        end)
    end
    HookPandemic(it)
end

-- An install is expected to go on a refusing item too (the note above). Should
-- one be refused all the same, no item is asked again before the lift, and the
-- first refusal of a session goes to the error handler a frame later: its twin
-- is painted once from the item's fields and then stands still, which must
-- never pass unseen. True when the item carries its forwarders.
local hookRefused, hookErrShown = false, false
-- 12.2 ACCESS [CooldownViewer items]: the lift lets installs be asked again.
ns.CdmOnLift[#ns.CdmOnLift + 1] = function() hookRefused = false end

local HookBuffItem   -- the buff icon items' set (Buff icon twins, below)

local function InstallForwarders(it)
    if hooked[it] then return true end
    if hookRefused or not (it.Cooldown and it.Icon) then return false end
    local bv = _G.BuffIconCooldownViewer
    local ok, err = pcall((bv and it.viewerFrame == bv) and HookBuffItem or HookItem, it)
    if ok then
        hooked[it] = true
        return true
    end
    hookRefused = true
    -- 12.2 ACCESS [CooldownViewer items]: the lift's refresh installs it.
    ns.CdmLockOwe()
    if not hookErrShown then
        hookErrShown = true
        local msg = "EllesmereUI Cooldown Manager: a Blizzard cooldown icon refused the own-drawn hooks ("
            .. tostring(err) .. ")"
        C_Timer.After(0, function() geterrorhandler()(msg) end)
    end
    return false
end

-------------------------------------------------------------------------------
--  The twin frame: the anatomy of CooldownViewerEssentialItemTemplate /
--  CooldownViewerUtilityItemTemplate, so the style code treats it as a viewer
--  frame (it squares or keeps the mask, hides the ring by its atlas).
-------------------------------------------------------------------------------
local RING_ATLAS = "UI-HUD-CoolDownManager-IconOverlay"
local OOR_ATLAS = "UI-CooldownManager-OORshadow"
local MASK_ATLAS = "UI-HUD-CoolDownManager-Mask"
local SWIPE_FILE = "Interface\\HUD\\UI-HUD-CoolDownManager-Icon-Swipe"
local EDGE_FILE = "Interface\\Cooldown\\UI-HUD-ActionBar-SecondaryCooldown"

local function Stub() end

-- Item methods the module calls on an icon: answered by the bound item (all
-- of them only read the item).
local DELEGATED = { "GetSpellID", "GetAuraSpellID", "GetSpellChargeInfo",
    "HasVisualDataSource_Charges", "IsActive", "GetCooldownSwipeColor" }

local function Delegate(name)
    return function(self, ...)
        local it = srcOf[self]
        local fn = it and it[name]
        if fn then return fn(it, ...) end
        return nil
    end
end

-- The tooltip's content, from reads of our own, in the order Blizzard's item
-- fills its own: an item row's item, the aura on display, the equipped item,
-- the spell. The item's own tooltip method is never called: it caches into
-- the item's record and into GameTooltip (written from our code, those would
-- taint what Blizzard's alert code reads) and can hand the tooltip to the
-- parked item. A hidden aura instance or spell falls through to the next rung.
local function FillTooltip(self)
    local tip = GameTooltip
    local fc = _ecmeFC[self]
    local it = srcOf[self]
    if it and it.cooldownID ~= self.cooldownID then it = nil end
    local ci = it and it.cooldownInfo

    -- Blizzard's potion / healthstone row, drawn under an item preset's key:
    -- the item last used, else the first one owned, else the preset's own.
    local key = fc and fc.spellID
    local preset = key and ns.ItemPresetForKey and ns.ItemPresetForKey(key)
    if preset then
        local id = ci and ci.lastItemIDForCategory
        if IsSecret(id) or type(id) ~= "number" then
            local _, owned = ns._ItemPresetCount(preset, preset.itemID)
            id = owned or preset.itemID
        end
        tip:SetItemByID(id)
        return true
    end

    if it then
        local inst, unit = it.auraInstanceID, it.auraDataUnit
        if not IsSecret(inst) and not IsSecret(unit) and inst and unit then
            tip:SetUnitAuraByAuraInstanceID(unit, inst, "INCLUDE_NAME_PLATE_ONLY")
            return true
        end
    end

    local slot = fc and fc.equipSlot
    if slot then
        if tip:SetInventoryItem("player", slot) then return true end
        -- An empty slot hides the tooltip: take it again and name the slot.
        local name = ItemUtil and ItemUtil.GetEmptyEquipSlotTooltip
            and ItemUtil.GetEmptyEquipSlotTooltip(slot)
        if not name then return false end
        GameTooltip_SetDefaultAnchor(tip, self)
        tip:SetText(name)
        return true
    end

    local sid
    if it then sid = RecordSid(it, self, false) else sid = EffSid(self) end
    if IsSecret(sid) then sid = EffSid(self) end
    if not sid then return false end
    tip:SetSpellByID(sid, false)
    return true
end

local function OnEnter(self)
    local fc = _ecmeFC[self]
    local bd = fc and fc.barKey and ns.barDataByKey and ns.barDataByKey[fc.barKey]
    if not bd or not bd.showTooltip then return end
    if EllesmereUI._tooltipSuppressedByMode
       and EllesmereUI._tooltipSuppressedByMode(GameTooltip) then return end
    GameTooltip_SetDefaultAnchor(GameTooltip, self)
    if not FillTooltip(self) then GameTooltip:Hide(); return end
    if EllesmereUI._repointTooltipAtCursor then
        EllesmereUI._repointTooltipAtCursor(GameTooltip)
    end
    GameTooltip:Show()
end

local function NewTwin(cdID, viewer)
    local ess = (viewer == _G.EssentialCooldownViewer)
    local size = ess and 50 or 30
    local f = CreateFrame("Frame", nil, RootFor(viewer))
    f:SetSize(size, size)
    f:Hide()
    -- Blizzard's item takes no clicks, and motion only for its tooltip; the
    -- bar's tooltip pass (ApplyCDMTooltipState) turns motion on.
    f:EnableMouse(false)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(f)
    f.Icon = icon

    local ring = f:CreateTexture(nil, "OVERLAY")
    ring:SetAtlas(RING_ATLAS)
    local rx, ry = ess and 9 or 6, ess and 8 or 5
    ring:SetPoint("TOPLEFT", f, "TOPLEFT", -rx, ry)
    ring:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", rx, -ry)

    local oor = f:CreateTexture(nil, "OVERLAY")
    oor:SetAllPoints(f)
    oor:SetAtlas(OOR_ATLAS)
    oor:SetVertexColor(1, 1, 1, 0.5)
    oor:Hide()
    f.OutOfRange = oor

    local mask = f:CreateMaskTexture(nil, "OVERLAY")
    mask:SetAtlas(MASK_ATLAS)
    mask:SetAllPoints(f)
    icon:AddMaskTexture(mask)
    oor:AddMaskTexture(mask)

    local cd = CreateFrame("Cooldown", nil, f)
    cd:SetAllPoints(f)
    cd:SetSwipeTexture(SWIPE_FILE, 1, 1, 1, 1)
    cd:SetEdgeTexture(EDGE_FILE)
    cd:SetCountdownFont(ess and "GameFontHighlightHugeOutline" or "GameFontHighlightOutline")
    cd._odTwin = f
    f.Cooldown = cd
    -- First on the widget, so they run before the module's own hooks
    -- (DecorateFrame installs those later).
    hooksecurefunc(cd, "SetCooldown", OnOwnTimer)
    hooksecurefunc(cd, "SetCooldownFromDurationObject", OnOwnTimer)
    hooksecurefunc(cd, "Clear", OnOwnTimer)
    cd:SetScript("OnCooldownDone", OnTwinDone)

    local cc = CreateFrame("Frame", nil, f)
    cc:SetAllPoints(f)
    local cur = cc:CreateFontString(nil, "OVERLAY", ess and "NumberFontNormal" or "NumberFontNormalSmall")
    cur:SetPoint("BOTTOMRIGHT", cc, "BOTTOMRIGHT", -2, 2)
    cc.Current = cur
    cc:Hide()
    f.ChargeCount = cc

    f.cooldownID = cdID
    f.viewerFrame = viewer
    f._isOwnDrawn = true
    f._odCdShown = true
    f._odFwd = false
    f._odOwnArm = false
    f._odCountSecret = false
    f.GetCooldownID = function(self) return self.cooldownID end
    f.GetCooldownInfo = function(self) return self.cooldownInfo end
    f.GetViewerFrame = function(self) return self.viewerFrame end
    for i = 1, #DELEGATED do
        local name = DELEGATED[i]
        f[name] = Delegate(name)
    end
    f.TriggerAvailableAlert = Stub
    f.RefreshSpellTexture = Stub
    f.RefreshSpellChargeInfo = Stub
    f.ShowPandemicStateFrame = Stub
    f.HidePandemicStateFrame = Stub
    f.SetPandemicAlertTriggerTime = Stub

    f:SetScript("OnEnter", OnEnter)
    f:SetScript("OnLeave", GameTooltip_Hide)
    -- A cooldown state effect dims or hides the icon: its aura timer follows.
    hooksecurefunc(f, "SetAlpha", AuraShown)

    local map = twinByCd[viewer]
    if not map then map = {}; twinByCd[viewer] = map end
    map[cdID] = f
    twins[#twins + 1] = f
    return f
end

-------------------------------------------------------------------------------
--  First paint. A twin bound in a pass shows nothing until Blizzard next
--  refreshes its item, so the end of the first pass that places it paints it
--  once from the item's fields (tw._odPrimeOwed until then: a twin bound on a
--  disabled bar, or set aside by Replace with Buff or a Talent Condition, is
--  placed by a later pass with its binding unchanged). Runs after the pass
--  decorated the twin, so the module's hooks see it. True once painted.
--
--  An item that answers us has its art and tint read off its own texture. One
--  that refuses (a pass inside a key, a /reload there) cannot be read that
--  way, and its times and flags can be hidden: its art and tint are Blizzard's
--  own choices asked again (PrimeArt), a running time we may not read is drawn
--  as its forwarder draws it (the game's timer for the source Blizzard chose,
--  or the aura timer), and a hidden count goes through PaintSecretCount.
--  Blizzard's next refresh of the item replays the exact writes over it.
-------------------------------------------------------------------------------
-- The art of a twin by our own reads, when Blizzard's choice cannot be had:
-- an item row's item, the equipped item, the entry's spell.
local function OwnTexture(tw)
    local fc = _ecmeFC[tw]
    local key = fc and fc.spellID
    local preset = key and ns.ItemPresetForKey and ns.ItemPresetForKey(key)
    if preset then
        local _, owned = ns._ItemPresetCount(preset, preset.itemID)
        return C_Item.GetItemIconByID(owned or preset.itemID)
    end
    local slot = fc and fc.equipSlot
    if slot then return GetInventoryItemTexture("player", slot) end
    local sid = EffSid(tw)
    if not sid then return nil end
    return C_Spell.GetSpellTexture(sid)
end

-- Art and tint of a refusing item. The item's texture method only reads (its
-- record and its cached aura); it runs in our context here, where a hidden
-- value in the record raises, so it is called protected and OwnTexture stands
-- in. The tint is Blizzard's RefreshIconColor: out of range, usable, no
-- resource, not usable; an answer hidden from us leaves the tint as it is.
local function PrimeArt(it, tw)
    local set = false
    local fn = it.GetSpellTexture
    if fn then
        local ok, tex = pcall(fn, it)
        if ok and (IsSecret(tex) or tex ~= nil) then
            set = pcall(tw.Icon.SetTexture, tw.Icon, tex)
        end
    end
    if not set then
        local tex = OwnTexture(tw)
        if tex ~= nil then tw.Icon:SetTexture(tex) end
    end
    tw:RefreshSpellTexture()

    local K = CooldownViewerConstants
    if not K then return end
    local col
    local oorOn = it.spellOutOfRange
    if not IsSecret(oorOn) and oorOn then
        col = K.ITEM_NOT_IN_RANGE_COLOR
    else
        local sid = RecordSid(it, tw, false)
        if IsSecret(sid) or sid then
            local ok, usable, noPower = pcall(C_Spell.IsSpellUsable, sid)
            if ok and not IsSecret(usable) and not IsSecret(noPower) then
                if usable then
                    col = K.ITEM_USABLE_COLOR
                elseif noPower then
                    col = K.ITEM_NOT_ENOUGH_MANA_COLOR
                else
                    col = K.ITEM_NOT_USABLE_COLOR
                end
            end
        else
            -- A row with a category and no spell looks usable.
            col = K.ITEM_USABLE_COLOR
        end
    end
    if col then tw.Icon:SetVertexColor(col:GetRGBA()) end
end

local function Prime(tw)
    local it = srcOf[tw]
    if not it or it.cooldownID ~= tw.cooldownID then return false end
    SyncAll(it, tw)
    local itex = it.Icon
    -- 12.2 ACCESS [CooldownViewer items]: read off the item only while it answers.
    if itex and CanAccessObject(it) then
        local t = itex:GetTexture()
        if t ~= nil then tw.Icon:SetTexture(t) end
        tw:RefreshSpellTexture()
        local r, g, b, a = itex:GetVertexColor()
        if not (IsSecret(r) or IsSecret(g) or IsSecret(b) or IsSecret(a)) and r then
            tw.Icon:SetVertexColor(r, g, b, a)
        end
    else
        PrimeArt(it, tw)
    end
    local oorOn = it.spellOutOfRange
    if not IsSecret(oorOn) then tw.OutOfRange:SetShown(oorOn and true or false) end

    local shown, count = it.cooldownChargesShown, it.cooldownChargesCount
    if IsSecret(shown) then
        PaintSecretCount(it, tw)
    else
        tw._odCountSecret = false
        tw.ChargeCount:SetShown(shown and true or false)
        if shown and (IsSecret(count) or count ~= nil) then
            tw.ChargeCount.Current:SetText(count)
        end
    end
    tw:RefreshSpellChargeInfo()

    local tcd = tw.Cooldown
    local s, d, m = it.cooldownStartTime, it.cooldownDuration, it.cooldownModRate
    local en, c = it.cooldownEnabled, it.cooldownSwipeColor
    -- A time or flag hidden from us belongs to a timer that runs: Blizzard
    -- writes plain zeros for an idle one.
    local hidden = IsSecret(s) or IsSecret(d) or IsSecret(m) or IsSecret(en)
    local live = false
    if not hidden and en and type(s) == "number" and type(d) == "number"
       and s > 0 and d > 0 and (s + d) > GetTime() then
        live = true
    end
    CdShown(tw, true)
    tw._odFwd = true
    if live then
        if c then tcd:SetSwipeColor(c.r, c.g, c.b, c.a) end
        tcd:SetDrawSwipe(it.cooldownShowSwipe and true or false)
        tcd:SetUseAuraDisplayTime(it.cooldownUseAuraDisplayTime and true or false)
        tcd:SetDrawEdge(it.cooldownShowDrawEdge and true or false)
        tcd:SetCooldown(s, d, m)
    elseif hidden then
        if c then tcd:SetSwipeColor(c.r, c.g, c.b, c.a) end
        local v = it.cooldownShowSwipe
        if not IsSecret(v) then tcd:SetDrawSwipe(v and true or false) end
        v = it.cooldownUseAuraDisplayTime
        if not IsSecret(v) then tcd:SetUseAuraDisplayTime(v and true or false) end
        v = it.cooldownShowDrawEdge
        if not IsSecret(v) then tcd:SetDrawEdge(v and true or false) end
        local obj = SecretTimer(it, tw)
        if obj then
            tcd:SetCooldownFromDurationObject(obj)
        else
            -- An aura's time: the aura timer draws it.
            tw._odFwd = false
            CdShown(tw, KeepCdUnderAura(tw))
            AuraShown(tw)
        end
    else
        tcd:Clear()
        tcd:SetDrawEdge(false)
    end
    tw._odFwd = false

    local desat = it.cooldownDesaturated
    if IsSecret(desat) then desat = DerivedDesat(it, tw) end
    tw.Icon:SetDesaturated((desat and (live or hidden)) and true or false)
    return true
end

-------------------------------------------------------------------------------
--  The aura timer: the active state while aura data is restricted.
--
--  Blizzard's item still says when an aura is on display (its source flag and
--  swipe color are plain, so the module's active look, glow and border run on
--  the twin as ever). What cannot reach a frame of ours is the aura's time:
--  SetCooldown takes no secret from addon code, and no timer object is given
--  for an aura while its data is restricted. The game can draw it. A twin
--  whose entry tracks an aura gets one-slot aura containers of its own: the
--  game shows a slot's button while a matching aura is up and arms the
--  Cooldown registered with it (SetDurationCooldown) and the countdown text
--  (SetDurationText) with the aura's own time. The slot wears the twin's
--  active look: the per-spell active swipe color, the icon's shape and swipe
--  direction, the bar's Duration Text. Everything in a slot is styled in its
--  creation window, the only moment its subtree takes our calls for good, so
--  a changed look builds the slot again.
--
--  A slot is seen only while the twin's own Cooldown is hidden for a secret
--  aura time (CdShown): Blizzard's item decides that an aura is on display,
--  the slot only supplies its time. Units as Blizzard scans them: the player
--  (helpful), and for an entry whose aura is not the player's own also the
--  target (harmful or helpful, cast by the player).
--
--  Rules for engine subtrees: a container sits on a proxy of ours, parented
--  and anchored to UIParent and placed by number over the twin, never in the
--  twin's or the bar's frame tree or anchor family; once it parents a
--  container the proxy never shows, hides or rescales in combat (alpha does
--  it); nothing is read from a slot. Built only where times can hide
--  (ns.CdmCountsMayHide: anywhere on 12.2, where open-world combat hides
--  them too) and released when that turns.
--  A twin's first build goes on in or out of combat; a later one (a changed
--  look or id set) waits for combat's end.
-------------------------------------------------------------------------------
local AURA_STYLE = "cdmOwnDrawnAura"
-- The proxy's level over the twin: the container one above, the button above
-- that and its swipe one more, so the swipe sits where the twin's own does
-- (+14: over the art and border, under the glows at +16).
local AURA_PROXY_LEVEL = 11
-- The countdown's carrier over the swipe: under the glows, or over them with
-- Duration Above Glows (the twin's own number then sits at +18).
local AURA_TEXT_UNDER, AURA_TEXT_OVER = 1, 4
-- The player part includes the auras the game keeps off the buff frames
-- (INCLUDE_NAME_PLATE_ONLY), as Blizzard's item scans the player: an entry can
-- show such an aura of the player's while its visible buff sits on the pet
-- (Dark Transformation, PTR 2026-12-14: the linked aura 1235391).
local PLAYER_PART = { unit = "player", filters = { { "HELPFUL", "INCLUDE_NAME_PLATE_ONLY" } } }
local TARGET_PART = { unit = "target", filters = { { "HARMFUL", "PLAYER" }, { "HELPFUL", "PLAYER" } } }

local AK                       -- EllesmereUI.AuraKit, at the first build
local auraRecs = {}            -- twin -> its record (kept: the proxies are reused)
local auraDue = {}             -- records to place on the next frame
local nAuraBuilt = 0           -- containers standing
local auraGen = 0              -- bumped when spells change (an entry's aura ids)
local lookGens = {}            -- barKey -> bumped when that bar's look may have changed
local auraWatching = false     -- listening for "times can hide" turning
local judgeOwed = false        -- every record is judged on the next frame
local followed = setmetatable({}, { __mode = "k" })   -- bar frame we follow -> its key
local scratch = {}             -- the look being judged

local function AuraReport(err)
    if ns.CdmReportTwinError then ns.CdmReportTwinError(err) end
end

-- The aura ids the twin's entry tracks, from Blizzard's copy of the entry
-- (never secret), with their override and base forms, and whether the aura is
-- another unit's too. Kept until spells change. nil: the entry shows no aura.
local function AuraIds(rec)
    if rec.idsGen == auraGen then return rec.ids, rec.include, rec.other end
    rec.idsGen, rec.ids, rec.include, rec.other = auraGen, nil, nil, nil
    local gci = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo
    local info = gci and gci(rec.tw.cooldownID)
    if type(info) ~= "table" then return nil end
    local selfAura, hasAura = info.selfAura, info.hasAura
    if IsSecret(selfAura) or IsSecret(hasAura) then return nil end
    -- A cooldown entry shows an aura only where its record says so. A Tracked
    -- Buffs entry is an aura by its kind (a totem's never matches an aura id,
    -- so its slot stays empty): on the player alone when the record says so,
    -- else on the player and the target.
    if selfAura ~= true and hasAura ~= true and not rec.tw._obBuff then return nil end
    local add = ns.CdmAddAuraID
    local include = {}
    add(include, info.spellID)
    add(include, info.overrideSpellID)
    add(include, info.overrideTooltipSpellID)
    local linked = info.linkedSpellIDs
    if type(linked) == "table" then
        for k = 1, #linked do add(include, linked[k]) end
    end
    local list = {}
    for id in pairs(include) do list[#list + 1] = id end
    if #list == 0 then return nil end
    table.sort(list)
    rec.ids, rec.include, rec.other = table.concat(list, ","), include, (selfAura ~= true)
    return rec.ids, include, rec.other
end

-- The twin's active look, into scratch, and its fingerprint. nil: no timer
-- (no bar, or Hide Active State: the twin then keeps its real cooldown on
-- display under the aura).
local function AuraLook(rec)
    local tw = rec.tw
    local fc = _ecmeFC[tw]
    local barKey = fc and fc.barKey
    local bd = barKey and ns.barDataByKey and ns.barDataByKey[barKey]
    if not bd then return nil end
    local sid = fc.spellID
    local ss = sid and ns.ResolveSpellSettings(tw, sid, false, barKey) or nil
    local buff = tw._obBuff
    if not buff and ss and ss.activeSwipeMode == "none" then return nil end
    local fd = ns._hookFrameData and ns._hookFrameData[tw]
    local L = scratch
    local r, g, b
    if buff then
        -- A buff icon's swipe is its duration, in the color the swipe color
        -- hook gives a buff viewer frame (EUI_CDM_HookDecorate.lua): the
        -- per-spell Cooldown Swipe Color over black, at the bar's swipe alpha.
        local mode = ss and ss.cdSwipeColor
        local a = bd.swipeAlpha or 0.7
        if mode == "class" then
            local _, ct = UnitClass("player")
            local cc = ct and RAID_CLASS_COLORS[ct]
            if cc then r, g, b = cc.r, cc.g, cc.b end
        elseif mode == "custom" then
            r, g, b = ss.cdSwipeColorR, ss.cdSwipeColorG, ss.cdSwipeColorB
        elseif mode == "none" then
            a = 0
        end
        L.r, L.g, L.b, L.a = r or 0, g or 0, b or 0, a
    else
        -- The active swipe color, as the swipe color hook resolves it
        -- (EUI_CDM_HookDecorate.lua): class, the viewer's own under Blizzard Style,
        -- the per-spell color, the default.
        if ss and ss.activeSwipeClassColor then
            local _, ct = UnitClass("player")
            local cc = ct and RAID_CLASS_COLORS[ct]
            if cc then r, g, b = cc.r, cc.g, cc.b end
        end
        if fd and fd._blizzArt and not r and not (ss and ss.activeSwipeR) then
            r, g, b = 1, 0.95, 0.57
        end
        L.r = r or (ss and ss.activeSwipeR) or 1
        L.g = g or (ss and ss.activeSwipeG) or 0.776
        L.b = b or (ss and ss.activeSwipeB) or 0.376
        L.a = (ss and ss.activeSwipeA) or 0.7
    end
    local rev = fd and fd._revKind
    if rev == nil then rev = ns.EffectiveReverseSwipe(tw, barKey, buff and true or false) end
    L.reverse = rev and true or false
    L.swipeFile = ns.CdmSwipeFile()
    -- Per-spell Hide CD Swipe keeps the icon's swipe off through its active
    -- state too (the number stays): the timer's swipe follows it. A buff bar
    -- under Only Show Numbers draws none either (the layout pass's rule).
    local hideSw = ss and ss.hideCDSwipe
    if not hideSw and sid and ns.GetEffectiveCustomActiveState then
        local cas = ns.GetEffectiveCustomActiveState(sid)
        hideSw = cas and cas.hideCDSwipe
    end
    if buff and bd.onlyShowNumbers then hideSw = true end
    L.swipe = not hideSw
    L.bd = bd
    -- A buff twin's texts are the buff side's (a Replace with Buff stand-in
    -- reads the buff's own entry there).
    if buff and sid and ns.ResolveBuffSettings then
        ss = ns.ResolveBuffSettings(tw, sid, false, barKey) or ss
    end
    local show = ns.CdmDurationTextOn(bd)
    if ss and ss.showCooldownText ~= nil then show = ss.showCooldownText end
    L.showText = show and true or false
    -- Fonts render at the frame's own scale: compensated as the icon's are.
    local scale = tw:GetScale()
    if type(scale) ~= "number" or scale < 0.01 then scale = 1 end
    L.font = EllesmereUI.GetFontPath("cdm")
    L.size = ((ss and ss.cooldownFontSize) or bd.cooldownFontSize or 12) / scale
    L.tr = (ss and ss.cooldownTextR) or bd.cooldownTextR or 1
    L.tg = (ss and ss.cooldownTextG) or bd.cooldownTextG or 1
    L.tb = (ss and ss.cooldownTextB) or bd.cooldownTextB or 1
    L.pos = (ss and ss.cooldownTextPosition) or bd.cooldownTextPosition or "center"
    L.x = (ss and ss.cooldownTextX) or bd.cooldownTextX or 0
    L.y = (ss and ss.cooldownTextY) or bd.cooldownTextY or 0
    L.over = bd.cooldownTextAboveGlow and true or false
    -- Per-spell Threshold Text (tenths and / or a color under N seconds),
    -- resolved as the appearance pass resolves it for the icon's own Cooldown:
    -- the displayed spell first, the buff's own entry.
    L.fmt, L.fmtFast = nil, false
    local tsig = ""
    if show and ns._cdmAnyThresholdText and ns.ThresholdFormatterFor then
        local ttSid = (ns.GetCanonicalSpellIDForFrame and ns.GetCanonicalSpellIDForFrame(tw)) or sid
        local tt = ttSid and ns.ResolveThresholdTextSettings(tw, ttSid, false, barKey, true)
        if tt then
            local f, fast, fsig = ns.ThresholdFormatterFor(tt)
            if f then L.fmt, L.fmtFast, tsig = f, fast and true or false, fsig end
        end
    end
    local shape = (fc.shapeApplied and fc.shapeName) or ""
    local round = (fc.auraRound and fc.auraRound.on and fc.roundRadius) or 0
    return string.format("%s|%.3f,%.3f,%.3f,%.3f|%s%s|%s|%s|%s|%.3f|%.3f,%.3f,%.3f|%s|%s,%s|%s|%s|%s|%s",
        tostring(barKey), L.r, L.g, L.b, L.a, L.reverse and "r" or "f", L.swipe and "s" or "h",
        tostring(L.swipeFile),
        L.showText and "t" or "n", tostring(L.font), L.size, L.tr, L.tg, L.tb, tostring(L.pos),
        tostring(L.x), tostring(L.y), L.over and "o" or "u", tostring(shape), tostring(round), tsig)
end

local function PartAlpha(p, a)
    if p.a == a then return end
    p.a = a
    p.proxy:SetAlpha(a)
end

-- A timer is seen only while its twin's own Cooldown is hidden for a secret
-- aura time, at the twin's own opacity, and only for the unit whose aura
-- Blizzard's item shows (every unit while that cannot be read).
local function AuraAlpha(rec)
    local tw = rec.tw
    local a, unit = 0, nil
    if tw._odCdShown == false and tw:IsVisible() then
        a = tw:GetEffectiveAlpha()
        local it = srcOf[tw]
        unit = it and it.auraDataUnit
        if IsSecret(unit) then unit = nil end
    end
    local parts = rec.parts
    for i = 1, #parts do
        local p = parts[i]
        if p.container then
            if a > 0 and (unit == nil or unit == p.def.unit) then
                PartAlpha(p, a)
            else
                PartAlpha(p, 0)
            end
        end
    end
end

AuraShown = function(tw)
    local rec = auraRecs[tw]
    if rec and rec.bIds then AuraAlpha(rec) end
end

-- The twin's rect for its timers: left, bottom, width, height, the scale a
-- proxy takes (so its text is cut in the twin's own units), strata and proxy
-- level. Nothing while the twin is not visible (it keeps its last spot).
local function TwinRect(tw)
    if not tw:IsVisible() then return nil end
    local l, b, w, h = tw:GetRect()
    if type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number"
       or type(h) ~= "number" or w <= 0 then
        return nil
    end
    return l, b, w, h, tw:GetEffectiveScale() / UIParent:GetEffectiveScale(),
        tw:GetFrameStrata(), tw:GetFrameLevel() + AURA_PROXY_LEVEL
end

-- One part's proxy at that rect. Its scale changes only while canScale: a
-- proxy that parents an engine container takes none in combat, and until it
-- can the placement converts. A fresh proxy is placed here before its
-- container exists (AuraBuild), when it is still a plain frame of ours.
local function PartPlace(p, l, b, w, h, s, strata, lvl, canScale)
    local proxy = p.proxy
    if p.k ~= s and canScale then
        p.k = s
        proxy:SetScale(s)
        p.pl = nil
    end
    local f = s / (p.k or 1)
    local pl, pb, pw, ph = l * f, b * f, w * f, h * f
    if p.pl ~= pl or p.pb ~= pb or p.pw ~= pw or p.ph ~= ph then
        p.pl, p.pb, p.pw, p.ph = pl, pb, pw, ph
        proxy:ClearAllPoints()
        proxy:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", pl, pb)
        proxy:SetSize(pw, ph)
    end
    if p.strata ~= strata then
        p.strata = strata
        proxy:SetFrameStrata(strata)
        p.level = nil
    end
    if p.level ~= lvl then
        p.level = lvl
        proxy:SetFrameLevel(lvl)
        if p.container then pcall(p.container.SetFrameLevel, p.container, lvl + 1) end
    end
end

-- Place the timers over their twin (by number, in the twin's units) and
-- level them, then give them their opacity. A hidden twin keeps the last spot.
local function AuraPlace(rec)
    local l, b, w, h, s, strata, lvl = TwinRect(rec.tw)
    if l then
        local canScale = not InCombatLockdown()
        local parts = rec.parts
        for i = 1, #parts do
            local p = parts[i]
            if p.container then PartPlace(p, l, b, w, h, s, strata, lvl, canScale) end
        end
    end
    AuraAlpha(rec)
end

local AuraJudgeAll  -- below

local auraFollow = ns.TakeShell()
auraFollow:Hide()
auraFollow:SetScript("OnUpdate", function(self)
    self:Hide()
    if judgeOwed then
        judgeOwed = false
        AuraJudgeAll()
    end
    for rec in pairs(auraDue) do
        auraDue[rec] = nil
        AuraPlace(rec)
    end
end)

-- The target's timers after a target change. An aura container follows
-- UNIT_AURA for its own unit alone, so a new target leaves a target container
-- holding the old target's auras (another target's debuff time on the icon)
-- until a full re-parse. Blizzard's own target frame asks UpdateAllAuras on
-- PLAYER_TARGET_CHANGED, the use the call is exposed for; so does this, on the
-- follow frame (a dirty mark: one parse on the container's next frame).
-- Registered only while a target container stands.
local nTargetBuilt = 0
local targetWatched = false
local function TargetWatch()
    local on = nTargetBuilt > 0
    if on == targetWatched then return end
    targetWatched = on
    if on then
        auraFollow:RegisterEvent("PLAYER_TARGET_CHANGED")
    else
        auraFollow:UnregisterEvent("PLAYER_TARGET_CHANGED")
    end
end
auraFollow:SetScript("OnEvent", function()
    for _, rec in pairs(auraRecs) do
        local p = rec.parts[2]
        local c = p and p.container
        if c then
            local ok, err = pcall(c.UpdateAllAuras, c)
            if not ok then AuraReport(err) end
        end
    end
end)

local function AuraDue(rec)
    auraDue[rec] = true
    auraFollow:Show()
end

AuraDueAll = function()
    if nAuraBuilt == 0 then return end
    for _, rec in pairs(auraRecs) do
        if rec.bIds then AuraDue(rec) end
    end
end

-- Our own bar frames: a timer follows its bar's moves, size and visibility one
-- coalesced frame later (hooked once per bar frame).
local function OnBarMoved(self)
    local key = followed[self]
    if not key or nAuraBuilt == 0 then return end
    for tw, rec in pairs(auraRecs) do
        local fc = rec.bIds and _ecmeFC[tw]
        if fc and fc.barKey == key then AuraDue(rec) end
    end
end

local function FollowBar(barKey)
    local frames = ns.cdmBarFrames
    local f = barKey and frames and frames[barKey]
    if not f or followed[f] then return end
    followed[f] = barKey
    hooksecurefunc(f, "SetPoint", OnBarMoved)
    f:HookScript("OnSizeChanged", OnBarMoved)
    f:HookScript("OnShow", OnBarMoved)
    f:HookScript("OnHide", OnBarMoved)
end

-- The countdown: a text of ours on a carrier over the swipe (a region made on a
-- Cooldown draws under its swipe), in the icon's Duration Text look, written by
-- the game. Fonted before it is registered (the game writes it at once).
local function AuraText(button, cd, look)
    local tc = CreateFrame("Frame", nil, button)
    tc:SetAllPoints(button)
    tc:SetFrameLevel(cd:GetFrameLevel() + (look.over and AURA_TEXT_OVER or AURA_TEXT_UNDER))
    local fs = tc:CreateFontString(nil, "OVERLAY")
    EllesmereUI.ApplyIconTextFont(fs, look.font, look.size, "cdm")
    fs:SetTextColor(look.tr, look.tg, look.tb)
    ns.AnchorCooldownText(fs, cd, look.pos, look.x, look.y)
    -- Threshold Text: the formatter the icon's own Cooldown carries, with the
    -- faster redraw tenths need. SetDurationTextSafe falls back to the plain
    -- text should the game refuse it.
    AK.SetDurationTextSafe(button, fs, AK.BuildDurationTextOpts(
        look.fmt or AK.GetDurationFormatter(), nil,
        look.fmt and look.fmtFast and AK.DECIMAL_UPDATE_INTERVAL or nil))
end

-- A slot's creation window: the button fills the proxy (two-point anchors size
-- it for good); the swipe and the countdown in the twin's active look; then
-- the swipe is handed to the game. Armored by its caller: an error here would
-- abort the game's whole frame batch.
local function InitAuraSlot(p, button, look, tw)
    if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
    if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
    button:SetAllPoints(p.proxy)
    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints(button)
    cd:SetFrameLevel(button:GetFrameLevel() + 1)
    cd:EnableMouse(false)
    cd:SetDrawEdge(false)
    cd:SetDrawBling(false)
    -- The countdown is the text below: a Cooldown the game drives draws none.
    cd:SetHideCountdownNumbers(true)
    cd:SetSwipeTexture(look.swipeFile)
    cd:SetSwipeColor(look.r, look.g, look.b, look.a)
    cd:SetDrawSwipe(look.swipe)
    cd:SetReverse(look.reverse)
    -- The twin's shape: its mask on the swipe, as the fake-active overlay takes it.
    pcall(ns.ApplyShapeToOverlay, tw, nil, cd, look.bd)
    if look.showText then
        local ok, err = pcall(AuraText, button, cd, look)
        if not ok then AuraReport(err) end
    end
    button:SetDurationCooldown(cd)
end

local function AuraRelease(rec)
    local parts = rec.parts
    for i = 1, #parts do
        local p = parts[i]
        if p.container then
            AK.ReleaseContainer(p.container)
            p.container = nil
            nAuraBuilt = nAuraBuilt - 1
            if p.def == TARGET_PART then nTargetBuilt = nTargetBuilt - 1 end
            PartAlpha(p, 0)
            if not InCombatLockdown() then p.proxy:Hide() end
        end
    end
    TargetWatch()
    rec.bIds, rec.bSig = nil, nil
    auraDue[rec] = nil
end

local function AuraBuild(rec, include, other, look)
    AK = AK or EllesmereUI.AuraKit
    AK.styles[AURA_STYLE] = AK.styles[AURA_STYLE] or { width = 1, height = 1, noRegions = true }
    local tw = rec.tw
    local l, b, w, h, s, strata, lvl = TwinRect(tw)
    for i = 1, other and 2 or 1 do
        local p = rec.parts[i]
        local fresh = not p
        if fresh then
            p = { def = (i == 1) and PLAYER_PART or TARGET_PART }
            local proxy = CreateFrame("Frame", nil, UIParent)
            proxy:SetSize(1, 1)
            proxy:EnableMouse(false)
            p.proxy = proxy
            rec.parts[i] = p
        end
        p.a = nil
        PartAlpha(p, 0)
        p.proxy:Show()
        p.pl, p.pb, p.pw, p.ph, p.strata, p.level = nil, nil, nil, nil, nil, nil
        -- A fresh proxy is a plain frame until its container exists: it takes
        -- the twin's scale, spot and level here, in or out of combat, so a
        -- first build in combat (a /reload mid-pull) needs no call a proxy
        -- with a container would refuse. The container, made as its child,
        -- lands one level above it.
        if fresh then
            if l then
                PartPlace(p, l, b, w, h, s, strata, lvl, true)
            else
                local k = tw:GetEffectiveScale() / UIParent:GetEffectiveScale()
                if type(k) == "number" and k > 0 then
                    p.k = k
                    p.proxy:SetScale(k)
                end
            end
        end
        local slots = {}
        for k = 1, #p.def.filters do
            slots[k] = {
                key = "t" .. k,
                filter = p.def.filters[k],
                candidateFilters = { includeSpellIDs = include },
                style = AURA_STYLE,
                extraInit = function(button)
                    local ok, err = pcall(InitAuraSlot, p, button, look, tw)
                    if not ok then AuraReport(err) end
                end,
            }
        end
        p.container = AK.CreateContainer(p.proxy, p.def.unit, {
            point = { "CENTER", p.proxy, "CENTER", 0, 0 },
            slots = slots,
        })
        nAuraBuilt = nAuraBuilt + 1
        if p.def == TARGET_PART then
            nTargetBuilt = nTargetBuilt + 1
            TargetWatch()
        end
    end
end

-- Build, keep or release a twin's timers for what it wants now. may: times
-- can hide here; placed: the pass put the twin on a bar. A twin left out of a
-- pass keeps its timers (unseen); they are built only for a placed one and
-- released when times can no longer hide. A first build goes on in combat too
-- (container creation is legal there, and a /reload mid-pull must have its
-- timers); a build over proxies that already held a container waits for
-- combat's end, since those take no scale and no show or hide in combat.
local function AuraJudge(tw, may, placed)
    local rec = auraRecs[tw]
    if not may then
        if rec and rec.bIds then AuraRelease(rec) end
        return
    end
    if not placed then
        if rec and rec.bIds then AuraDue(rec) end
        return
    end
    if not rec then
        rec = { tw = tw, parts = {} }
        auraRecs[tw] = rec
    end
    local ids, include, other = AuraIds(rec)
    local sig
    if ids then
        local fc = _ecmeFC[tw]
        local barKey = fc and fc.barKey
        local gen = barKey and lookGens[barKey] or 0
        if rec.lookSeen ~= gen or rec.lookBar ~= barKey then
            rec.lookSeen, rec.lookBar = gen, barKey
            rec.sig = AuraLook(rec)
        end
        sig = rec.sig
        FollowBar(barKey)
    end
    if not (ids and sig) then
        if rec.bIds then AuraRelease(rec) end
        return
    end
    if rec.bIds == ids and rec.bSig == sig then
        AuraDue(rec)
        return
    end
    if InCombatLockdown() and (rec.bIds or rec.parts[1]) then
        ns.CombatQueue.Defer("CDMOwnDrawnAura", AuraJudgeAll)
        return
    end
    AuraLook(rec)
    local look = {}
    for k, v in pairs(scratch) do look[k] = v end
    if rec.bIds then AuraRelease(rec) end
    -- Marked first: a build that fails is reported once, not tried every pass.
    rec.bIds, rec.bSig = ids, sig
    local ok, err = pcall(AuraBuild, rec, include, other, look)
    if not ok then AuraReport(err) end
    AuraDue(rec)
end

AuraJudgeAll = function()
    local may = ns.CdmCountsMayHide() and true or false
    ns.TotemSlotsWatch(may and #twins > 0)
    for i = 1, #twins do
        local tw = twins[i]
        AuraJudge(tw, may, tw:IsShown())
    end
end

-- ns._AuraCustomPoke: a bar laid out, or its opacity or visibility changed.
function ns.OdAuraPoke(barKey)
    if nAuraBuilt == 0 then return end
    for tw, rec in pairs(auraRecs) do
        local fc = rec.bIds and _ecmeFC[tw]
        if fc and fc.barKey == barKey then AuraDue(rec) end
    end
end

-- RefreshCDMIconAppearance: a bar's look may have changed. Its twins' looks
-- are read again on the next frame, and a changed one builds its timers again.
function ns.OdAuraRestyle(barKey)
    if barKey == nil then return end
    lookGens[barKey] = (lookGens[barKey] or 0) + 1
    if nAuraBuilt == 0 then return end
    judgeOwed = true
    auraFollow:Show()
end

-------------------------------------------------------------------------------
--  Buff icon twins (owner go-ahead 2026-12-10). Blizzard's Tracked Buffs items
--  refuse our calls while aura data is secret, as its cooldown items do while
--  cooldowns are. Each gets a twin of the same making: Blizzard's item keeps
--  deciding, and post-hooks on it replay what it does to itself.
--
--  Replayed: whether the item shows (its SetShown is handed Blizzard's own
--  true / false, plain also while aura data is secret: measured in game on
--  build 71330), its icon texture and its count text (handed straight on,
--  hidden or not), and its timer. A timer whose times are hidden is drawn by
--  the aura timer above; a totem's by its slot's own timer object.
--
--  A buff twin stands in for its item from the START of the collect pass
--  (ns.ObTwinForPass, called in Phase 1's loop), not after Phase 1 as a
--  cooldown twin does: the pass's whole buff path (routing, Show When Missing,
--  placeholders, Replace with Buff, hosted buffs, the layout) then runs on a
--  frame of ours and calls nothing on the item. Between passes the twin shows
--  only while Blizzard shows the item AND the last pass placed it; a pass
--  shows it for itself from the item's state, and the sweep hides the ones it
--  did not place.
-------------------------------------------------------------------------------
local upOf = setmetatable({}, { __mode = "k" })   -- buff item -> Blizzard shows it (true / false)

-- Blizzard's ShouldBeShown from the item's own fields, for an item not yet
-- seen to show or hide that cannot be asked. A hidden answer counts as shown.
local function ShownByFields(it)
    local cdID = it.cooldownID
    if not IsSecret(cdID) and cdID == nil then return false end
    local allow, hide = it.allowHideWhenInactive, it.hideWhenInactive
    if IsSecret(allow) or IsSecret(hide) or not allow or not hide then return true end
    local active = it.isActive
    if IsSecret(active) then return true end
    return active and true or false
end

local function BuffShown(tw)
    local it = srcOf[tw]
    tw:SetShown((tw._obPlaced and it and upOf[it]) and true or false)
    AuraShown(tw)
end

-- The game's timer object for a totem the item shows, or nil (an aura's time
-- has none while aura data is restricted: the aura timer draws it).
local function BuffSecretTimer(it, tw)
    local slot = TotemSlot(it, tw)
    if slot and GetTotemDuration then
        return GetTotemDuration(slot)
    end
    return nil
end

-- A totem slot gained its pairing (EUI_CDM_TotemSlots.lua): a twin that asked
-- before it was known takes the slot's timer now.
function ns.OdTotemPaired()
    for tw in pairs(totemWait) do
        local it = srcOf[tw]
        local slot = it and TotemSlot(it, tw)
        if not it then
            totemWait[tw] = nil
        elseif slot and GetTotemDuration then
            local obj = GetTotemDuration(slot)
            if obj then
                CdShown(tw, true)
                if tw._obBuff then
                    tw.Cooldown:SetCooldownFromDurationObject(obj)
                else
                    tw._odFwd = true
                    tw.Cooldown:SetCooldownFromDurationObject(obj)
                    tw._odFwd = false
                end
            end
        end
    end
end

local function SyncBuff(it, tw)
    SyncId(it, tw)
    SyncAura(it, tw)
    tw.totemData = it.totemData
end

local BUFF_FORWARDED = { "TriggerAuraAppliedAlert", "TriggerAuraRemovedAlert", "RefreshSpellTexture" }

HookBuffItem = function(it)
    local cd, tex = it.Cooldown, it.Icon
    local apps = it.Applications
    local count = apps and apps.Applications

    local function State(shown)
        upOf[it] = shown
        local tw = TwinFor(it)
        if not tw then return end
        SyncBuff(it, tw)
        BuffShown(tw)
    end
    hooksecurefunc(it, "SetShown", function(_, shown)
        -- Blizzard passes its own true / false. Should a hidden one ever
        -- arrive, the state stands as it was: nothing of ours may test it.
        if IsSecret(shown) then return end
        State(shown and true or false)
    end)
    hooksecurefunc(it, "Show", function() State(true) end)
    hooksecurefunc(it, "Hide", function() State(false) end)
    hooksecurefunc(it, "OnActiveStateChanged", function()
        local tw = TwinFor(it)
        if tw then SyncBuff(it, tw) end
    end)

    hooksecurefunc(cd, "Clear", function()
        local tw = TwinFor(it)
        if not tw then return end
        SyncBuff(it, tw)
        CdShown(tw, true)
        tw.Cooldown:Clear()
    end)
    hooksecurefunc(cd, "SetSwipeColor", function(_, r, g, b, a)
        local tw = TwinFor(it)
        if tw then tw.Cooldown:SetSwipeColor(r, g, b, a) end
    end)
    hooksecurefunc(cd, "SetDrawEdge", function(_, on)
        local tw = TwinFor(it)
        if tw and not IsSecret(on) then tw.Cooldown:SetDrawEdge(on) end
    end)
    hooksecurefunc(cd, "SetCooldown", function(_, start, duration, modRate)
        local tw = TwinFor(it)
        if not tw then return end
        SyncBuff(it, tw)
        local tcd = tw.Cooldown
        if not (IsSecret(start) or IsSecret(duration) or IsSecret(modRate)) then
            CdShown(tw, true)
            tcd:SetCooldown(start, duration, modRate)
            return
        end
        local obj = BuffSecretTimer(it, tw)
        if obj then
            CdShown(tw, true)
            tcd:SetCooldownFromDurationObject(obj)
        else
            -- An aura's hidden time: the aura timer draws it.
            CdShown(tw, false)
        end
    end)
    hooksecurefunc(cd, "Pause", function()
        local tw = TwinFor(it)
        if tw then tw.Cooldown:Pause() end
    end)
    hooksecurefunc(cd, "Resume", function()
        local tw = TwinFor(it)
        if tw then tw.Cooldown:Resume() end
    end)

    hooksecurefunc(tex, "SetTexture", function(_, ...)
        local tw = TwinFor(it)
        if not tw then return end
        SyncBuff(it, tw)
        tw.Icon:SetTexture(...)
    end)
    if count then
        hooksecurefunc(count, "SetText", function(_, text)
            local tw = TwinFor(it)
            if not tw then return end
            SyncBuff(it, tw)
            tw.Applications.Applications:SetText(text)
        end)
    end
    HookPandemic(it)
    -- Item methods the module hooks per frame (the gain / loss sounds hook the
    -- two aura alerts, the icon watch the texture refresh): the twin carries a
    -- stub of each, called here after Blizzard's own ran.
    for i = 1, #BUFF_FORWARDED do
        local name = BUFF_FORWARDED[i]
        if it[name] then
            hooksecurefunc(it, name, function()
                local tw = TwinFor(it)
                if not tw then return end
                SyncBuff(it, tw)
                tw[name](tw)
            end)
        end
    end

    -- The state the hooks start from. 12.2 ACCESS [CooldownViewer items]: an
    -- item that answers is asked; one that refuses is read by its fields.
    if upOf[it] == nil then
        if CanAccessObject(it) then
            upOf[it] = it:IsShown() and true or false
        else
            upOf[it] = ShownByFields(it)
        end
    end
end

-- The anatomy of CooldownViewerBuffIconItemTemplate: Icon under the viewer's
-- mask, the ring by atlas, a reversed Cooldown, the count in its holder.
-- DebuffBorder is an empty frame: the module only writes its alpha.
local function NewBuffTwin(cdID, viewer)
    local f = CreateFrame("Frame", nil, RootFor(viewer))
    f:SetSize(40, 40)
    f:Hide()
    f:EnableMouse(false)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(f)
    f.Icon = icon

    local ring = f:CreateTexture(nil, "OVERLAY")
    ring:SetAtlas(RING_ATLAS)
    ring:SetPoint("TOPLEFT", f, "TOPLEFT", -8, 7)
    ring:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 8, -7)

    local mask = f:CreateMaskTexture(nil, "ARTWORK")
    mask:SetAtlas(MASK_ATLAS)
    mask:SetAllPoints(f)
    icon:AddMaskTexture(mask)

    local cd = CreateFrame("Cooldown", nil, f)
    cd:SetAllPoints(f)
    cd:SetSwipeTexture(SWIPE_FILE, 1, 1, 1, 1)
    cd:SetSwipeColor(0, 0, 0, 0.7)
    cd:SetEdgeTexture(EDGE_FILE)
    cd:SetReverse(true)
    cd:SetUseAuraDisplayTime(true)
    cd._odTwin = f
    f.Cooldown = cd

    f.DebuffBorder = CreateFrame("Frame", nil, f)

    local ap = CreateFrame("Frame", nil, f)
    ap:SetAllPoints(f)
    local fs = ap:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    fs:SetPoint("BOTTOMRIGHT", ap, "BOTTOMRIGHT", -2, 2)
    ap.Applications = fs
    f.Applications = ap

    f.cooldownID = cdID
    f.viewerFrame = viewer
    f.allowHideWhenInactive = true
    f._isOwnDrawn = true
    f._obBuff = true
    f._obPlaced = false
    f._odCdShown = true
    f._odFwd = false
    f._odOwnArm = false
    f.GetCooldownID = function(self) return self.cooldownID end
    f.GetCooldownInfo = function(self) return self.cooldownInfo end
    f.GetViewerFrame = function(self) return self.viewerFrame end
    for i = 1, #DELEGATED do
        local name = DELEGATED[i]
        f[name] = Delegate(name)
    end
    f.ShowPandemicStateFrame = Stub
    f.HidePandemicStateFrame = Stub
    f.SetPandemicAlertTriggerTime = Stub
    for i = 1, #BUFF_FORWARDED do f[BUFF_FORWARDED[i]] = Stub end
    f.TriggerAvailableAlert = Stub
    f.RefreshSpellChargeInfo = Stub

    f:SetScript("OnEnter", OnEnter)
    f:SetScript("OnLeave", GameTooltip_Hide)
    -- The pass or an opacity rule dims or hides the icon: its timer follows.
    hooksecurefunc(f, "SetAlpha", AuraShown)

    local map = twinByCd[viewer]
    if not map then map = {}; twinByCd[viewer] = map end
    map[cdID] = f
    twins[#twins + 1] = f
    return f
end

-- First paint of a buff twin: art and count off the item where it answers,
-- else through Blizzard's own reads; the timer from the item's cached aura or
-- totem times, or the aura timer while those are hidden.
local function PrimeBuff(tw)
    local it = srcOf[tw]
    if not it or it.cooldownID ~= tw.cooldownID then return false end
    SyncBuff(it, tw)
    local itex = it.Icon
    local cfs = tw.Applications.Applications
    -- 12.2 ACCESS [CooldownViewer items]: read off the item only while it answers.
    if itex and CanAccessObject(it) then
        local t = itex:GetTexture()
        if t ~= nil then tw.Icon:SetTexture(t) end
        local ifs = it.Applications and it.Applications.Applications
        if ifs then cfs:SetText(ifs:GetText()) end
    else
        local ok, t = pcall(it.GetSpellTexture, it)
        if not (ok and (IsSecret(t) or t ~= nil) and pcall(tw.Icon.SetTexture, tw.Icon, t)) then
            t = OwnTexture(tw)
            if t then tw.Icon:SetTexture(t) end
        end
        -- The count is Blizzard's to work out (its text compares a hidden
        -- number): where our call may not, the next refresh brings it.
        local okc, txt = pcall(it.GetApplicationsText, it)
        if okc then pcall(cfs.SetText, cfs, txt) else cfs:SetText("") end
    end

    local tcd = tw.Cooldown
    local exp, dur, mod
    local td, ad = it.totemData, it.auraDataCached
    if not IsSecret(td) and type(td) == "table" then
        exp, dur, mod = td.expirationTime, td.duration, td.modRate
    elseif IsSecret(ad) then
        exp = ad
    elseif type(ad) == "table" then
        exp, dur, mod = ad.expirationTime, ad.duration, ad.timeMod
    end
    local hidden = IsSecret(exp) or IsSecret(dur) or IsSecret(mod)
    -- A totem whose whole record is hidden runs hidden (its slot by the
    -- player's own cast: TotemSlot).
    if IsSecret(td) then hidden = true end
    -- An aura on display whose record cannot be read at all runs hidden too.
    if not hidden and exp == nil and upOf[it] and IsSecret(it.auraInstanceID) then hidden = true end
    if hidden then
        local obj = BuffSecretTimer(it, tw)
        if obj then
            CdShown(tw, true)
            tcd:SetCooldownFromDurationObject(obj)
        else
            CdShown(tw, false)
        end
    elseif type(exp) == "number" and type(dur) == "number" and dur > 0 and exp > GetTime() then
        CdShown(tw, true)
        tcd:SetCooldown(exp - dur, dur, mod)
    else
        CdShown(tw, true)
        tcd:Clear()
    end
    return true
end

-------------------------------------------------------------------------------
--  Collect pass entry points
-------------------------------------------------------------------------------
-- What Phase 1 and ResolveFrameSpellID stamped on the item's cache: the twin
-- takes the same identity, so settings, routing, ordering and the claim set
-- resolve exactly as they do for the item.
local function CopyIdentity(it, tw)
    local a = _ecmeFC[it]
    if not a then return end
    local b = FC(tw)
    b.barKey = a.barKey
    b.spellID = a.spellID
    b.isHostedBuff = a.isHostedBuff
    b.baseSpellID = a.baseSpellID
    b.resolvedSid = a.resolvedSid
    b.overrideSid = a.overrideSid
    b.linkedSpellIDs = a.linkedSpellIDs
    b.cachedCdID = a.cachedCdID
    b.cachedAuraInstID = a.cachedAuraInstID
    b.equipSlot = a.equipSlot
end

-- After Phase 1: every Essential / Utility item in the bar lists is replaced
-- by its twin. Hosted buffs (buff viewer items) stay as they are. locked: the
-- cooldown items refuse our calls this pass, so nothing is called on them: the
-- scale comes from the viewer's own field (Edit Mode's Icon Size, which the
-- viewer hands every item it acquires), and an item with no readable
-- cooldownID, which has no twin and cannot be placed itself, is left out of
-- the pass.
-- An item's twin for this pass: made on first sight, hooked, bound, at the
-- item's scale. nil for an item with no readable cooldownID. locked: the
-- viewer's items refuse our calls this pass, so the scale comes from the
-- viewer's own field.
local function TwinForPass(it, vf, locked, buff)
    local cdID = it.cooldownID
    if IsSecret(cdID) or not cdID then return nil end
    local map = twinByCd[vf]
    local tw = map and map[cdID]
    local fresh = false
    if not tw then
        tw = (buff and NewBuffTwin or NewTwin)(cdID, vf)
        fresh = true
    end
    InstallForwarders(it)
    if fresh or srcOf[tw] ~= it or twinOf[it] ~= tw then
        Rebind(it, cdID)
        tw._odPrimeOwed = true
    end
    -- Stamped again on every pass: a bar rebuild clears it on bars that are
    -- not a viewer's own, and the proc glow hooks find the twin of an alerted
    -- item by it.
    FC(tw).blizzChild = it
    -- Edit Mode's Icon Size is the item's scale; the bar layout divides sizes
    -- by it, and the twin's texts scale as the item's.
    local sc
    if locked then sc = vf.iconScale else sc = it:GetScale() end
    if not IsSecret(sc) and type(sc) == "number" and sc > 0 and tw._odScale ~= sc then
        tw._odScale = sc
        tw:SetScale(sc)
    end
    return tw
end

-- Phase 1, for each item of the Tracked Buffs viewer: the twin that stands in
-- for it through the whole pass, shown as Blizzard shows the item right now
-- (the pass asks IsShown for "is this buff up"). nil: the item has no
-- readable cooldownID. locked: buff items refuse our calls this pass.
function ns.ObTwinForPass(it, locked)
    local tw = TwinForPass(it, it.viewerFrame, locked, true)
    if not tw then return nil end
    SyncBuff(it, tw)
    -- 12.2 ACCESS [CooldownViewer items]: the item stays in its viewer's grid,
    -- unseen (the root keeps the viewer at alpha 0); while it answers, its
    -- hover is turned off there, as the pass does for an icon with no tooltip.
    if not locked and it.EnableMouseMotion then it:EnableMouseMotion(false) end
    tw._obPlaced = true
    tw:SetShown(upOf[it] and true or false)
    return tw
end

function ns.OdSwapLists(cdFrames, locked)
    local ev, uv = _G.EssentialCooldownViewer, _G.UtilityCooldownViewer
    for _, list in pairs(cdFrames) do
        local n, w = #list, 0
        for i = 1, n do
            local it = list[i]
            local keep = it
            local vf = it.viewerFrame
            if vf and (vf == ev or vf == uv) and not it._isOwnDrawn then
                local tw = TwinForPass(it, vf, locked, false)
                if tw then
                    CopyIdentity(it, tw)
                    -- Blizzard's own healthstone row: the bag count goes on the twin.
                    if ns._ClaimNativeHealthstone then ns._ClaimNativeHealthstone(tw, it.cooldownID) end
                    keep = tw
                elseif locked then
                    keep = nil
                end
            end
            if keep then
                w = w + 1
                list[w] = keep
            end
        end
        for i = w + 1, n do list[i] = nil end
    end
end

-- The Phase 4 park asks: an item with a twin is parked like any unclaimed
-- item, but the park must not write to its Cooldown (the write would be
-- replayed on the twin).
function ns.OdHasTwin(it)
    return twinOf[it] ~= nil
end

-- The twin bound to an item right now, or nil.
function ns.OdTwinOf(it)
    return twinOf[it]
end

-- End of Phase 4: a twin the pass placed gets its first paint if one is
-- owed; twins the pass did not place are hidden (the pass shows the ones it
-- placed) and keep an owed paint for the pass that places them. An item the
-- pass could not identify keeps its twin as it stands, as the pass keeps such
-- an item.
function ns.OdSweep(usedFrames, unresolvedFrames)
    local n = #twins
    if n == 0 then return end
    -- Times can hide here (an instance, /euidev): the aura timers stand only
    -- then. Asked for the turn of that answer once the first twin exists.
    if not auraWatching then
        auraWatching = true
        ns.CdmHideWatch("ownDrawnAura", AuraJudgeAll)
    end
    local may = ns.CdmCountsMayHide() and true or false
    -- Totem slots are paired with the player's casts only where times can hide.
    ns.TotemSlotsWatch(may)
    for i = 1, n do
        local tw = twins[i]
        if usedFrames[tw] then
            if tw._odPrimeOwed and (tw._obBuff and PrimeBuff or Prime)(tw) then tw._odPrimeOwed = false end
            if may or nAuraBuilt > 0 then AuraJudge(tw, may, true) end
        else
            local it = srcOf[tw]
            -- A buff twin is in the pass's lists itself; a cooldown twin's item is.
            if not (unresolvedFrames and (unresolvedFrames[tw] or (it and unresolvedFrames[it]))) then
                tw._obPlaced = false
                if tw:IsShown() then
                    tw:Hide()
                    tw:ClearAllPoints()
                end
            end
            if nAuraBuilt > 0 then AuraJudge(tw, may, false) end
        end
    end
end

-- Runs fn(twin) for every twin (the native healthstone count refresh).
function ns.OdEach(fn)
    for i = 1, #twins do fn(twins[i]) end
end

-- A talent change can change what an entry resolves to: the same identity
-- reset the module gives the viewers' items, for the twins.
function ns.OdResetIdentity()
    auraGen = auraGen + 1
    ns.TotemSlotsSpellsChanged()
    for i = 1, #twins do
        local fc = _ecmeFC[twins[i]]
        if fc then
            fc.resolvedSid = nil
            fc.baseSpellID = nil
            fc.overrideSid = nil
            fc.cachedCdID = nil
            fc.isChargeSpell = nil
            fc.maxCharges = nil
        end
    end
end
