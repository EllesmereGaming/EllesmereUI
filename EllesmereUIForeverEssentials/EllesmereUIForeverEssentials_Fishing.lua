if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_Fishing.lua  (WoW Forever only)
--  Fishing helpers, each its own setting (all off by default):
--  Fishing Mode     the toggle key puts the fishing set or a pole on and
--                   binds the Fishing Keybind; pressed again, it puts back
--                   the gear last worn outside fishing (FishingGear.lua).
--  Fishing Keybind  in the mode, applies the selected lure and eats the
--                   selected food when due, else casts; once soft interact
--                   targets the bobber it reels in (any soft target where
--                   its identity is secret). The Bobber Indicator (cog)
--                   shows whether it reels. A key set before the mode
--                   existed keeps working alone, equipping a pole first
--                   (Equip Pole).
--  Double-Click     a pole in hand: a quick second right-click on the world
--                   does what the key does, short of equipping a pole.
--  Fishing Sounds   sound and effects on and up, music and ambience down,
--                   for the session (the game's sound off before: the
--                   effects alone).
--
--  Every action but the gear swaps is a real key press or click on a secure
--  button, bound out of combat only. A session starts with a cast and ends on moving, combat
--  or a load; the CVars it changes go through EllesmereUI.HoldCVar, their
--  values from before saved and put back at the next login after a reload. One
--  the player changes during the session stays as they set it.
-------------------------------------------------------------------------------
local _, module = ...
local BUTTON_NAME = "EllesmereUIFishingCastButton"
-- Wheel chords have no release event, including modified wheel bindings.
local function IsWheelKey(key)
    local base = key and key:match("[^%-]+$")
    return base == "MOUSEWHEELDOWN" or base == "MOUSEWHEELUP"
end

-- Settings live in EllesmereUIDB.fishing; unset keys read these. key: the
-- mode's toggle key (nil: none); fishingKey: the cast key (in the mode while a
-- toggle key is bound, everywhere while none is);
-- held: [set] = { [cvar] = the value before }; pos: the Bobber Indicator's.
local F = module.Feature("fishing", {
    reel = true, indicator = true, equip = true, combatWeapons = false,
    doubleClick = false, sound = false,
}, { point = "CENTER", relPoint = "CENTER", x = 0, y = -180 })

-- The Fishing ranks, highest first.
local FISHING_SPELLS = { 18248, 7732, 7731, 7620 }

local supplies = module.FishingSupplies

-- The bobber (game object ID).
local BOBBER = 35591

local DOUBLE_CLICK_DELAY = 0.4  -- seconds at most between the two right-clicks
local DISARM_DELAY = 1          -- no release by then: the right-click goes back to the game

-- CVars held for the session: name = its value then, from the value before.
-- Soft interact on, wide and far enough to target the bobber by itself.
local REEL_CVARS = {
    SoftTargetInteract = function() return 3 end,
    SoftTargetInteractRange = function() return 30 end,
    SoftTargetInteractArc = function() return 2 end,
    SoftTargetInteractRangeIsHard = function() return 0 end,
}
-- The splash of the bobber over the music.
local SOUND_CVARS = {
    Sound_EnableSFX = function() return 1 end,
    Sound_MusicVolume = function(before) return before * 0.3 end,
    Sound_AmbienceVolume = function(before) return before * 0.3 end,
    Sound_SFXVolume = function(before) return math.max(before, 0.8) end,
    Sound_EnableSoundWhenGameIsInBG = function() return 1 end,
}
-- The game's sound off as the session starts: it goes on for the effects
-- alone, with music, ambience and speech silent.
local function Silent() return 0 end
local SOUND_OFF_CVARS = {
    Sound_EnableAllSound = function() return 1 end,
    Sound_EnableSFX = SOUND_CVARS.Sound_EnableSFX,
    Sound_MusicVolume = Silent,
    Sound_AmbienceVolume = Silent,
    Sound_DialogVolume = Silent,
    Sound_SFXVolume = SOUND_CVARS.Sound_SFXVolume,
    Sound_EnableSoundWhenGameIsInBG = SOUND_CVARS.Sound_EnableSoundWhenGameIsInBG,
}

local modeActive = false
local paused = false  -- weapons on for a fight; the fishing key comes back after it
local function LegacyKey() return F.Get("key") and not F.Get("fishingKey") and not F.Get("modeConfigured") end
-- The one key that fishes everywhere, with Reel In and Equip Pole of its own:
-- the key set before Fishing Mode, or the Fishing Keybind while no toggle key
-- is bound (the mode is optional). nil while the mode owns the fishing key.
local function SoloKey()
    if LegacyKey() then return F.Get("key") end
    if F.Get("key") == nil then return F.Get("fishingKey") end
    return nil
end
local function CastKey() return SoloKey() or F.Get("fishingKey") end
local function KeyOn() return SoloKey() ~= nil or (modeActive and not paused and F.Get("key") ~= nil and F.Get("fishingKey") ~= nil and F.Get("fishingKey") ~= F.Get("key")) end
local function ReelOn() return KeyOn() and (SoloKey() == nil or F.Get("reel")) end
local function IndicatorOn() return (SoloKey() and F.Get("reel") or (SoloKey() == nil and F.Get("key") ~= nil and F.Get("fishingKey") ~= nil)) and F.Get("indicator") end
local function AnyOn() return F.Get("key") ~= nil or F.Get("fishingKey") ~= nil or F.Get("doubleClick") or F.Get("sound") end

local ev = CreateFrame("Frame")
local clickOwner = CreateFrame("Frame")  -- holds the double-click's binding
local castButton, indicator, restoreButton
local BindCast, EndSession
local gear = module.FishingGear
local function GearState(create) return EllesmereUI.CharData("fishingGear", create) end
local FishError = EllesmereUI.PrintError
-- The game's own status line, in its info yellow.
local function ModeNotice(on)
    if not UIErrorsFrame then return end
    local c = YELLOW_FONT_COLOR
    local text = on and EllesmereUI.L("Fishing Mode on") or EllesmereUI.L("Fishing Mode off")
    UIErrorsFrame:AddMessage(text, c.r, c.g, c.b, 1)
end

local function ReportRestore(report)
    if #report.missing > 0 then
        FishError(EllesmereUI.Lf("Not in your bags, not put back: %s", table.concat(report.missing, " ")))
    end
    if #report.refused > 0 then
        FishError(EllesmereUI.Lf("Could not be put back on, still in your bags: %s", table.concat(report.refused, " ")))
    end
    if #report.noSpace > 0 then
        FishError(EllesmereUI.Lf("No bag space to take off: %s", table.concat(report.noSpace, " ")))
    end
    if #report.kept > 0 then
        FishError(EllesmereUI.Lf("Changed while fishing, left on: %s", table.concat(report.kept, " ")))
    end
end
local fishingID, fishingName  -- the Fishing rank known (nil: none)
local inSession = false
local lineOut = false         -- the Fishing channel runs
local reeling = false         -- the key is bound to Interact With Target
local secretReel = false      -- native Interact fallback for a secret target
local clickArmed = false      -- the right-click is bound to the button
local lastRightClick = 0
local armedAt = 0             -- when the right-click was bound to the button
local worldHooked = false
-- Well Fed from every fishing food in the supplies list; only its Fishing Skill amount differs.
local FISHING_WELL_FED = 1249521
-- Every eating aura a food casts: the press waits while one shows.
local FOOD_AURAS = EllesmereUI.FOREVER_FOOD_AURAS

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
local function ResolveFishing()
    fishingID, fishingName = nil, nil
    for i = 1, #FISHING_SPELLS do
        local id = FISHING_SPELLS[i]
        if C_SpellBook.IsSpellKnown(id) then
            fishingID, fishingName = id, C_Spell.GetSpellName(id)
            return
        end
    end
end

local function IsPole(id)
    local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(id)
    return classID == Enum.ItemClass.Weapon and subClassID == Enum.ItemWeaponSubclass.Fishingpole
end

-- WoW Forever fishes with the pole in the main hand.
local function PoleInHand()
    local id = GetInventoryItemID("player", INVSLOT_MAINHAND)
    return id ~= nil and IsPole(id)
end

-- The best fishing pole in the bags (highest item level), or nil.
local function PoleInBags()
    local best, bestLevel
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and IsPole(id) then
                local level = select(4, C_Item.GetItemInfo(id)) or 0
                if not best or level > bestLevel then best, bestLevel = id, level end
            end
        end
    end
    return best
end

-- modeItems: what the mode put on (the set or the pole), so a set changed or deleted mid-mode still counts.
local function IsFishingItem(slot, id)
    if IsPole(id) then return true end
    local state = GearState()
    if not state then return false end
    if state.modeItems and state.modeItems[slot] == id then return true end
    local items = state.fishingSet and gear.SetItems(state.fishingSet)
    return items ~= nil and items[slot] == id
end

local TRACK_DELAY = 0.5
local trackQueued = false
local function TrackGear()
    trackQueued = false
    if not F.Get("key") or LegacyKey() then return end
    if not gear.Track(GearState(true), IsFishingItem, modeActive or PoleInHand()) then
        trackQueued = true
        C_Timer.After(TRACK_DELAY, TrackGear)
    end
end
-- Waits for a swap to settle, so a set going on is judged once, not slot by slot.
local function TrackSoon()
    if trackQueued then return end
    trackQueued = true
    C_Timer.After(TRACK_DELAY, TrackGear)
end

local function BestLure()
    return supplies.Resolve(F.Get("lureChoice") or "best", supplies.lures)
end

-- The game object ID in a "GameObject-0-...-35591-..." GUID, or nil.
local function ObjectID(guid)
    if issecretvalue(guid) then return nil end
    if not guid then return nil end
    -- Only the object's ID field is read: the server and spawn fields before
    -- and after it may be obfuscated.
    return tonumber(guid:match("^GameObject%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-"))
end

-------------------------------------------------------------------------------
--  Held CVars
-------------------------------------------------------------------------------
local function CVarText(v) return v % 1 == 0 and tostring(v) or ("%.2f"):format(v) end

local function Hold(set, cvars)
    local cfg = F.Cfg()
    cfg.held = cfg.held or {}
    if cfg.held[set] then return end
    local was = {}
    for name, value in pairs(cvars) do
        local cur = C_CVar.GetCVar(name)
        local want = cur and CVarText(value(tonumber(cur) or 0))
        -- Through Sparkles' write (module.OwnCVarWrite): it holds SoftTargetInteract
        -- too, and must not read this session's write as the player's change.
        if cur ~= nil and cur ~= want and module.OwnCVarWrite(EllesmereUI.HoldCVar, name, want, "EllesmereUIForeverEssentials") then
            was[name] = cur
        end
    end
    cfg.held[set] = was
end

local function Held(set)
    local held = F.Read().held
    return held ~= nil and held[set] ~= nil
end

local function Release(set)
    local held = F.Read().held
    local was = held and held[set]
    if not was then return end
    -- Under the Gamepad interface style the reel CVars read the game's own temporary values.
    local readable = set ~= "reel" or not EllesmereUI.PadGamepadUI()
    for name, value in pairs(was) do
        local ours = EllesmereUI.CVarLastSet(name, "EllesmereUIForeverEssentials")
        if readable and ours and C_CVar.GetCVar(name) ~= ours then
            -- Changed by the player since: it stays theirs.
            EllesmereUI.DropHold(name, "EllesmereUIForeverEssentials")
        else
            module.OwnCVarWrite(EllesmereUI.ReleaseCVar, name, value, "EllesmereUIForeverEssentials")
        end
    end
    held[set] = nil
    -- Sparkles leaves the soft interact CVars a session holds alone: its holds
    -- and hand-backs wait for this.
    if set == "reel" then module.SoftHoldsAgain() end
end

-------------------------------------------------------------------------------
--  Bobber Indicator: while the line is in the water, an icon with a green
--  border when the key reels in, red when the bobber is not targeted; the key
--  sits on it and the full sentence is its tooltip. Placed in Unlock Mode.
-------------------------------------------------------------------------------
local INDICATOR_SIZE = 40
local ICON = "Interface\\Icons\\Trade_Fishing"  -- the Fishing profession

local function IndicatorTip()
    if secretReel then return EllesmereUI.Lf("Line out: %s uses Interact to reel in", GetBindingText(CastKey())) end
    if reeling then return EllesmereUI.Lf("Bobber found: %s reels in", GetBindingText(CastKey())) end
    return EllesmereUI.L("Bobber not found: keep it on screen, cast again, or right-click it to reel in.")
end

local function BuildIndicator()
    if indicator then return end
    local PP = EllesmereUI.PP
    indicator = CreateFrame("Frame", nil, UIParent)
    indicator:SetSize(INDICATOR_SIZE, INDICATOR_SIZE)
    indicator:SetFrameStrata("HIGH")
    -- Hover for the sentence; clicks go through to the world.
    indicator:SetMouseMotionEnabled(true)
    indicator:SetMouseClickEnabled(false)
    indicator:Hide()
    local icon = indicator:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    indicator.icon = icon
    PP.CreateBorder(indicator, 1, 0.2, 0.2, 1, 2, "OVERLAY", 2)
    -- The key, clipped to the icon's width.
    local key = indicator:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    key:SetPoint("BOTTOM", 0, 3)
    key:SetWidth(INDICATOR_SIZE - 4)
    key:SetWordWrap(false)
    indicator.key = key
    indicator:SetScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, IndicatorTip()) end)
    indicator:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    F.Place(indicator)
end

local function UpdateIndicator()
    if not (lineOut and IndicatorOn() and KeyOn()) then
        if indicator then indicator:Hide() end
        return
    end
    BuildIndicator()
    local r, g, b = 1, 0.2, 0.2
    if reeling then r, g, b = 0.2, 1, 0.3 end
    EllesmereUI.PP.SetBorderColor(indicator, r, g, b, 1)
    indicator.icon:SetDesaturated(not reeling)
    indicator.key:SetText(GetBindingText(CastKey(), true))
    indicator:Show()
    if indicator:IsMouseOver() then EllesmereUI.ShowWidgetTooltip(indicator, IndicatorTip()) end
end

-------------------------------------------------------------------------------
--  The key and the double-click
-------------------------------------------------------------------------------
-- What the next press does (viaClick: the double-click, which never equips a pole). Out of combat only.
local function UpdateCastButton(viaClick)
    if not castButton then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("FishingButton", UpdateCastButton)
        return
    end
    if SoloKey() and not viaClick and not PoleInHand() then
        local pole = F.Get("equip") and PoleInBags()
        if pole then
            castButton:SetAttribute("type", "item")
            castButton:SetAttribute("item", "item:" .. pole)
            return
        end
    end
    if PoleInHand() and not C_PaperDollInfo.GetTemporaryEnchantmentInfo(INVSLOT_MAINHAND) and F.Get("noLure") ~= (viaClick and "click" or "key") then
        local lure = BestLure()
        if lure then
            castButton:SetAttribute("type", "macro")
            castButton:SetAttribute("macrotext", "/use item:" .. lure .. "\n/use " .. INVSLOT_MAINHAND)
            return
        end
    end
    local food = supplies.Resolve(F.Get("foodChoice"), supplies.foods, UnitLevel("player"))
    if food and not EllesmereUI.AuraKit.AurasRestricted() then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, FISHING_WELL_FED)
        if ok and aura == nil then
            -- Still eating toward Well Fed: the press waits rather than eating again.
            for i = 1, #FOOD_AURAS do
                local found, active = pcall(C_UnitAuras.GetPlayerAuraBySpellID, FOOD_AURAS[i])
                if found and active then
                    castButton:SetAttribute("type", nil)
                    return
                end
            end
            castButton:SetAttribute("type", "item")
            castButton:SetAttribute("item", "item:" .. food)
            return
        end
    end
    castButton:SetAttribute("type", "spell")
    castButton:SetAttribute("spell", fishingID)
end

-- The key on the button (casts). Out of combat only.
BindCast = function()
    if not castButton then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("FishingBind", BindCast)
        return
    end
    ClearOverrideBindings(castButton)
    local key = KeyOn() and CastKey() or nil
    -- A wheel notch has no release, so a wheel key acts on its press; an armed
    -- double-click keeps the release until Disarm puts the key's phase back.
    castButton:SetAttribute("useOnKeyDown", not clickArmed and IsWheelKey(key))
    if key then SetOverrideBindingClick(castButton, true, key, BUTTON_NAME) end
end

local function StopReel()
    secretReel = false
    if not reeling then return end
    reeling = false
    BindCast()
    UpdateIndicator()
end

-- Readable targets retain bobber detection; secret targets use native Interact.
local function UpdateReel(newTarget)
    if InCombatLockdown() then return end
    local secret = issecretvalue(newTarget)
    if ReelOn() and lineOut and (secret or ObjectID(newTarget) == BOBBER) then
        secretReel = secret
        if not reeling then
            reeling = true
            ClearOverrideBindings(castButton)
            SetOverrideBinding(castButton, true, CastKey(), "INTERACTTARGET")
        end
        UpdateIndicator()
    else
        StopReel()
    end
end

-- The right-click back to the game. Out of combat only.
local function Disarm()
    if clickArmed and not InCombatLockdown() then
        ClearOverrideBindings(clickOwner)
        clickArmed = false
        castButton:SetAttribute("useOnKeyDown", IsWheelKey(CastKey()))
        UpdateCastButton()  -- back to what the key does
    end
end

-------------------------------------------------------------------------------
--  Session
-------------------------------------------------------------------------------
local function StartSession()
    -- Before the running-session return: the mode can go on mid-session.
    if ReelOn() then
        Hold("reel", REEL_CVARS)
        ev:RegisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
    end
    if F.Get("sound") and not Held("sound") then
        -- Asked only as the hold is taken: once held, the game's sound reads on.
        local off = C_CVar.GetCVar("Sound_EnableAllSound") == "0"
        Hold("sound", off and SOUND_OFF_CVARS or SOUND_CVARS)
        if F.Get("soundMaster") then Hold("master", { Sound_MasterVolume = function() return 1 end }) end
    end
    if inSession then return end
    inSession = true
    ev:RegisterEvent("PLAYER_STARTED_MOVING")
end

EndSession = function()
    StopReel()
    Release("reel")
    Release("sound")
    Release("master")
    if not inSession then return end
    inSession = false
    ev:UnregisterEvent("PLAYER_STARTED_MOVING")
    ev:UnregisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
end

local function Resume()
    local state = GearState()
    local weapons = state and state.paused
    if not weapons then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("FishingResume", Resume)
        return
    end
    paused = false
    if modeActive then
        gear.SwapWeapons(weapons, state.modeItems, function(report)
            -- Kept until the swap has run: a dead player's waits, and a reload drops what waits.
            if not paused then state.paused = nil end
            ReportRestore(report)
        end)
    else
        state.paused = nil
    end
    BindCast()
end

-- Swap Weapons in Combat: real weapons on while still unlocked, the fishing ones back after.
local function PauseForCombat(state)
    if not (F.Get("combatWeapons") and modeActive and state and state.normal) then return end
    if not paused then
        -- Still there while the last fight's swap back runs: that is what goes back on.
        state.paused = state.paused or gear.Weapons(state.modeItems)
        gear.SwapWeapons(state.normal, state.modeItems, ReportRestore)
    end
    paused = true
    BindCast()
    EllesmereUI.CombatQueue.Defer("FishingResume", Resume)
end

-- Built out of combat (the caller checks).
local function BuildButton()
    if castButton then return end
    castButton = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
    -- Acts on the release of a keyboard key and on the press of a wheel key (a
    -- notch has no release; useOnKeyDown follows the key), and the double-click's
    -- second right-click casts as it comes up (arming holds useOnKeyDown false).
    castButton:RegisterForClicks("AnyUp", "AnyDown")
    castButton:SetAttribute("useOnKeyDown", IsWheelKey(CastKey()))
    castButton:Hide()
    restoreButton = CreateFrame("Button", "EllesmereUIFishingRestoreButton", UIParent, "SecureActionButtonTemplate")
    restoreButton:RegisterForClicks("AnyUp", "AnyDown")
    restoreButton:Hide()
    local toggling
    restoreButton:SetScript("PreClick", function(self, _, down)
        if not down then return end
        if InCombatLockdown() then
            -- The weapons macro set as combat started runs; armor follows once combat ends.
            toggling = nil
            if modeActive then
                toggling = false
                local state = GearState(true)
                state.paused, paused = nil, false
                gear.Restore(state, IsFishingItem, ReportRestore)
            end
            return
        end
        toggling = nil
        self:SetAttribute("type", nil)
        if gear.Restoring() then
            FishError(EllesmereUI.L("Still putting your gear back."))
            return
        end
        local state = GearState(true)
        if modeActive then
            state.paused, paused = nil, false
            if not gear.Restore(state, IsFishingItem, ReportRestore) then
                FishError(EllesmereUI.L("No gear saved to put back."))
            elseif type((UnitChannelInfo("player"))) ~= "nil" then
                -- The gear waits for the line: this press takes it in. A cast with
                -- a cast time (a mount, a Hearthstone) goes on, the gear after it.
                self:SetAttribute("type", "macro")
                self:SetAttribute("macrotext", "/stopcasting")
            end
            toggling = false
        else
            if not gear.KeysValid(F.Get("key"), F.Get("fishingKey")) then
                FishError(EllesmereUI.L("Fishing and toggle keys must be different and set."))
                return
            end
            local setID = state.fishingSet
            local setName, equipped
            if setID then setName, _, _, equipped = C_EquipmentSet.GetEquipmentSetInfo(setID) end
            if setID and not gear.SetValid(setID, state.fishingSetName) then
                FishError(EllesmereUI.L("Fishing equipment set not found."))
                return
            end
            local pole = not setID and not PoleInHand() and PoleInBags()
            -- What is worn now and the set doesn't replace stays on when the mode ends.
            if not gear.Track(state, IsFishingItem, PoleInHand()) then
                FishError(EllesmereUI.L("Your gear is still moving: press again in a moment."))
                return
            end
            state.modeItems = setName and gear.SetItems(setID) or pole and { [INVSLOT_MAINHAND] = pole } or nil
            if (setName and not equipped) or pole then
                if setName then
                    self:SetAttribute("type", "equipmentset")
                    self:SetAttribute("equipmentset", setName)
                else
                    self:SetAttribute("type", "item")
                    self:SetAttribute("item", "item:" .. pole)
                end
            end
            toggling = true
        end
    end)
    restoreButton:SetScript("PostClick", function(self, _, down)
        if toggling == nil then return end
        local onDown = self:GetAttribute("useOnKeyDown")
        if (onDown and down) or (not onDown and not down) then
            if not InCombatLockdown() then self:SetAttribute("type", nil) end
            modeActive = toggling
            ModeNotice(modeActive)
            GearState(true).active = modeActive
            toggling = nil
            if not modeActive then EndSession() end
            BindCast()
            UpdateIndicator()
        end
    end)
    -- The press sets what the click does (pole, lure or cast), out of combat; in
    -- combat it does what was set last. The session starts in the phase the
    -- click acts on.
    castButton:SetScript("PreClick", function(self, _, down)
        if InCombatLockdown() then return end
        if down or (clickArmed and not down) then
            UpdateCastButton(clickArmed)
        end
        local onDown = self:GetAttribute("useOnKeyDown")
        -- No pole in hand (Equip Pole off): the cast fails, so no session.
        if ((onDown and down) or (not onDown and not down))
           and self:GetAttribute("type") == "spell" and PoleInHand() then
            StartSession()
        end
    end)
    castButton:SetScript("PostClick", function(self, _, down)
        if not down then Disarm() end
    end)
end

-- The safety net: no release reached the button within DISARM_DELAY of the
-- arming (an older timer finds a newer arming and leaves it).
local function DisarmLate()
    if clickArmed and GetTime() - armedAt >= DISARM_DELAY - 0.05 then Disarm() end
end

-- A second right-click on the world soon after the first: bound to the
-- button just for this click.
local function OnWorldMouseDown(_, button)
    if button ~= "RightButton" or not F.Get("doubleClick") or EllesmereUI.PadGamepadUI() then return end
    local now = GetTime()
    local double = now - lastRightClick < DOUBLE_CLICK_DELAY
    lastRightClick = double and 0 or now
    if not double or not castButton or InCombatLockdown() or UnitChannelInfo("player")
       or UnitExists("mouseover") or not PoleInHand() then
        return
    end
    UpdateCastButton(true)
    castButton:SetAttribute("useOnKeyDown", false)
    SetOverrideBindingClick(clickOwner, true, "BUTTON2", BUTTON_NAME)
    clickArmed = true
    armedAt = GetTime()
    C_Timer.After(DISARM_DELAY, DisarmLate)
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
ev:SetScript("OnEvent", function(_, event, _, arg2, arg3)
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        TrackSoon()
    elseif event == "EQUIPMENT_SETS_CHANGED" then
        gear.FollowSet(GearState())
    elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then
        UpdateReel(arg2)
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        -- arg3: the spell ID
        if not (fishingName and arg3) or issecretvalue(arg3) then return end
        if C_Spell.GetSpellName(arg3) == fishingName then
            lineOut = true
            StartSession()
            UpdateReel(UnitGUID("softinteract"))
            -- A reel just bound has painted it already.
            if not reeling then UpdateIndicator() end
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        lineOut = false
        StopReel()
        UpdateIndicator()
    elseif event == "SPELLS_CHANGED" then
        ResolveFishing()
    else
        -- PLAYER_STARTED_MOVING, PLAYER_REGEN_DISABLED (bindings can still
        -- change), PLAYER_LEAVING_WORLD
        if event == "PLAYER_REGEN_DISABLED" then
            ClearOverrideBindings(clickOwner)
            clickArmed = false
            if not InCombatLockdown() then
                castButton:SetAttribute("useOnKeyDown", IsWheelKey(CastKey()))
                PauseForCombat(GearState())
                -- Set while paused too: the automatic swap waits for the line, the key does not.
                local macro = (modeActive or gear.Restoring()) and gear.CombatMacro(GearState())
                restoreButton:SetAttribute("type", macro and "macro" or nil)
                restoreButton:SetAttribute("macrotext", macro or nil)
            end
        end
        lineOut = false
        EndSession()
        UpdateIndicator()
    end
end)

local FEATURE_EVENTS = { "SPELLS_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_LEAVING_WORLD" }

-- Old Apply Lure toggles: lure (the key's, default on), clickLure (the double-click's, default off).
local function MigrateLure()
    local saved = F.Read()
    if saved.lureChoice ~= nil then return end
    if saved.lure == nil and saved.clickLure == nil and saved.key == nil and not saved.doubleClick then return end
    local keyOn, clickOn = saved.lure ~= false, saved.clickLure == true
    local cfg = F.Cfg()
    if saved.key ~= nil and saved.doubleClick and keyOn ~= clickOn then
        -- noLure: the one of the two that applied none; cleared once a lure is picked.
        cfg.lureChoice, cfg.noLure = "best", keyOn and "click" or "key"
    elseif saved.key ~= nil then
        cfg.lureChoice = keyOn and "best" or "none"
    else
        cfg.lureChoice = clickOn and "best" or "none"
    end
    cfg.lure, cfg.clickLure = nil, nil
end

-- The first bag update after login says the bags have loaded: a weapon swap a
-- reload cut off mid-fight resumes, a restore cut off by a reload or logout
-- finishes. Registered only while one waits.
local bagWait
local function AfterBagsLoad()
    if not bagWait then
        bagWait = CreateFrame("Frame")
        bagWait:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            local state = GearState()
            if not state then return end
            if state.paused then
                Resume()
            elseif state.restorePending and not modeActive then
                gear.Restore(state, IsFishingItem, ReportRestore)
            end
        end)
    end
    bagWait:RegisterEvent("BAG_UPDATE_DELAYED")
end

-- Login and the options; takes effect immediately in both directions. The
-- button and the bindings only change out of combat: in combat the apply
-- waits for its end.
local booted = false
local function Apply()
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("Fishing", Apply)
        return
    end
    if not booted then
        -- What a reload or a disconnect mid-session left held goes back.
        booted = true
        MigrateLure()
        local state = GearState()
        if state then
            modeActive = state.active == true
            if state.paused and not modeActive then state.paused = nil end
            paused = state.paused ~= nil
            if paused or (state.restorePending and not modeActive) then AfterBagsLoad() end
        end
        local held = F.Read().held
        if held then
            for set in pairs(held) do Release(set) end
        end
    elseif F.Get("doubleClick") and F.Get("lureChoice") == nil then
        -- Turned on after MigrateLure ran, so no old setup: saved as the lure
        -- in use, or the next login would carry it over as one.
        F.Cfg().lureChoice = "best"
    end
    if modeActive and not (F.Get("key") and not LegacyKey()) then
        -- The toggle key was unbound mid-mode: nothing could end it any more.
        local state = GearState(true)
        modeActive, paused, state.active, state.paused = false, false, false, nil
        ModeNotice(false)
        gear.Restore(state, IsFishingItem, ReportRestore)
    end
    EndSession()
    Disarm()
    if castButton then ClearOverrideBindings(castButton) end
    if restoreButton then ClearOverrideBindings(restoreButton) end
    ev:UnregisterAllEvents()
    UpdateIndicator()
    if not AnyOn() then return end
    BuildButton()
    local toggleKey = F.Get("key")
    if toggleKey and not LegacyKey() then
        restoreButton:SetAttribute("useOnKeyDown", IsWheelKey(toggleKey))
        SetOverrideBindingClick(restoreButton, true, toggleKey, "EllesmereUIFishingRestoreButton")
        ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        TrackSoon()
        local state = GearState()
        if state and state.fishingSet then
            ev:RegisterEvent("EQUIPMENT_SETS_CHANGED")
            gear.FollowSet(state)
        end
    end
    ResolveFishing()
    if IndicatorOn() then BuildIndicator() end  -- placed in Unlock Mode before the first cast
    for i = 1, #FEATURE_EVENTS do ev:RegisterEvent(FEATURE_EVENTS[i]) end
    ev:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
    ev:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
    -- Never under the Gamepad interface style: a hook on a Blizzard frame
    -- there can run inside its secure navigation.
    if F.Get("doubleClick") and not worldHooked and not EllesmereUI.PadGamepadUI() then
        worldHooked = true
        WorldFrame:HookScript("OnMouseDown", OnWorldMouseDown)
    end
    UpdateCastButton()
    BindCast()
end

-- Options-page entry points.
EllesmereUI._Fishing = {
    Get = F.Get,
    Cfg = F.Cfg,
    Legacy = function() return LegacyKey() == true end,
    Solo = function() return SoloKey() ~= nil end,
    IndicatorOn = IndicatorOn,
    GearState = GearState,
    Supplies = supplies,
    Apply = Apply,
}

F.Start(Apply, {
    key = "EUI_FishingBobber", label = "Bobber Indicator", order = 60,
    shown = IndicatorOn,
    frame = function(build)
        if build then BuildIndicator() end
        return indicator
    end,
    size = function() return INDICATOR_SIZE, INDICATOR_SIZE end,
})
