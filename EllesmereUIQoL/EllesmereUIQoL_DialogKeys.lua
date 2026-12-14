if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_DialogKeys.lua
--  Dialog Keys: answer NPC windows from the keyboard. The dialog key (Space
--  unless the player picks another) presses the window's main button --
--  Accept, Continue, Complete Quest, or in a gossip window the top choice: a
--  quest ready to turn in, else a new quest, else the first open option.
--  Number keys 1-9 and 0, on the top row or the numpad, press the numbered
--  choices (gossip rows, greeting quests, quest rewards), and each of those
--  shows its number, in gold on a quest ready to turn in. The number keys
--  can be turned off on their own.
--  Confirm Popups (all entries off by default) lets the dialog key press Yes
--  on selected player-triggered confirmations (POPUP_CATEGORY). Optional
--  toggles (off by default) extend it to Death & Resurrect popups (never
--  releasing spirit; DEATH only binds button2 when a self-resurrect option is
--  usable) and the Craft / Enchant button of ProfessionsFrame.
--  Retail and WoW Forever alike: Forever runs the same gossip, quest, popup
--  and ProfessionsFrame windows. There the quest text can fade in first, with
--  Accept disabled until it has; the dialog key presses Accept as the mouse
--  does, so a press during the fade does nothing.
--
--  Taint (read before editing): every press is a real click on Blizzard's own
--  button, made by the secure "click" action of a SecureActionButtonTemplate
--  proxy that a priority override binding fires. Blizzard's handler runs
--  exactly as it does for the mouse and nothing of ours runs inside it. This
--  file only reads Blizzard's frames: it calls no Blizzard function that
--  changes anything and writes no Blizzard frame, field or button. The button
--  to click reaches the proxy as an attribute, which carries no taint.
--  Blizzard's own confirmations (a PvP quest, a turn-in that costs gold, a
--  gossip choice that asks) come up as they do for a click, and no popup is
--  ever answered except the POPUPS confirmations, through the same click.
--
--  Combat: none. Binding writes and secure attributes are combat-restricted,
--  so keys are laid down only while a supported window is open out of combat
--  and are all lifted at PLAYER_REGEN_DISABLED: InCombatLockdown() already
--  reports true there, but protected writes stay legal until the handler
--  returns (Party Mode and the Fishing helper rely on the same window).
--  Anything that changes in combat waits for combat end on the CombatQueue.
--
--  Cost: nothing is built until the first enable. The events and the gossip
--  list callback are registered only while on; the three secure hooks
--  (installed once) return at once while off, the popup hooks are installed
--  only once a popup option is first turned on, and profession events/hooks
--  are registered only while Profession Crafting is on.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local ns = select(2, ...)

local LOCKOUT    = 0.5  -- seconds the dialog key stays ours after it answers, so a quick extra press never jumps
local HOLD_LIMIT = 3    -- longest a pressed key stays ours after its window closes, waiting for the release
local LABEL_SIZE = 12   -- reward tile numbers: the size of EUI's action bar keybind text
local ROW_LABEL_SIZE = 9  -- dialog row numbers: small enough to clear a 16 px quest icon's ! or ?
local READY = "|cffffd100"  -- number of a quest ready to turn in: Blizzard's gold (NORMAL_FONT_COLOR)
local NUM_KEYS = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }  -- slot n presses choice n
local NUMPAD_KEYS = { "NUMPAD1", "NUMPAD2", "NUMPAD3", "NUMPAD4", "NUMPAD5",
                      "NUMPAD6", "NUMPAD7", "NUMPAD8", "NUMPAD9", "NUMPAD0" }  -- the same choices on the numpad
local MAX_SLOT = #NUM_KEYS                                              -- slot 0 is the dialog key
-- Popups the dialog key may press Yes on under Confirm Popups, grouped by
-- dropdown entry key. Never popups another player or the game sends (summons,
-- invites, duels, votes): the dialog key is usually jump.
local POPUP_CATEGORY = {
    ABANDON_QUEST                        = "abandonQuest",
    ABANDON_QUEST_WITH_ITEMS             = "abandonQuest",
    LOOT_BIND                            = "bindOnPickup",
    CONFIRM_LOOT_ROLL                    = "bindOnPickup",
    EQUIP_BIND                           = "bindOnEquip",
    USE_BIND                             = "bindOnEquip",
    EQUIP_BIND_TRADEABLE                 = "boundTradeable",
    END_BOUND_TRADEABLE                  = "boundTradeable",
    CONFIRM_MERCHANT_TRADE_TIMER_REMOVAL = "boundTradeable",
    BIND_ENCHANT                         = "replaceEnchant",
    REPLACE_ENCHANT                      = "replaceEnchant",
    TRADE_REPLACE_ENCHANT                = "replaceEnchant",
}
-- Optional opt-in Death & Resurrect popups (off by default).
local DEATH_POPUPS = {
    DEATH                 = true,
    RESURRECT             = true,
    RESURRECT_NO_SICKNESS = true,
    RESURRECT_NO_TIMER    = true,
    RECOVER_CORPSE        = true,
    AREA_SPIRIT_HEAL      = true,
    XP_LOSS               = true,
}
local EVENTS = {
    "GOSSIP_SHOW", "GOSSIP_CLOSED",
    "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED",
    "PLAYER_REGEN_DISABLED",
}
local CRAFT_EVENTS = {
    "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
}

local enabled, built, craftEventsOn = false, false, false
local owner             -- event frame and override-binding owner
local proxies = {}      -- [slot] secure click proxy, built on first use
local bound = {}        -- [key] = slot whose proxy the key is laid on
local boundTo = {}      -- [slot] Blizzard button the proxy clicks (nil = a press does nothing)
local heldAt = {}       -- [slot] when a press began whose release has not arrived yet
local want = {}         -- Sync scratch: [slot] = button, false (bound, does nothing) or nil (not bound)
local wantKey = {}      -- Sync scratch: [key] = slot the key should be laid on
local keyed = {}        -- Sync scratch: [slot] = true when the slot holds at least one key
local ready = {}        -- Sync scratch: [Blizzard button] = true on a quest ready to turn in
local labels = setmetatable({}, { __mode = "k" })  -- [Blizzard button] = our number FontString on it (weak keys: nothing is written onto the button)
local shown = {}        -- [Blizzard button] = true while its number shows
local pickable = {}     -- [gossip row type] = "active" | "available" | "option"
local popups = {}       -- StaticPopup1-4, hooked once Confirm Popups is first on
local lockUntil = 0
local syncQueued, expiry
local Sync              -- forward

local function QueueSync()
    if syncQueued then return end
    syncQueued = true
    C_Timer.After(0, Sync)
end

-- nil = never set (Space), false = unbound by the player, else a key chord.
local function DialogKey()
    local k = EllesmereUIDB and EllesmereUIDB.dialogKeysKey
    if k == nil then return "SPACE" end
    return k or nil
end

-- The number keys (top row and numpad) are on unless the player turned them off.
local function NumbersOn()
    return not (EllesmereUIDB and EllesmereUIDB.dialogKeysNumbers == false)
end

-- Confirm Popups per category: Abandon Quest keeps reading dialogKeysPopups so
-- existing users keep their exact setting; new categories live under
-- dialogKeysPopupTypes and default off.
local function PopupCategoryOn(cat)
    if not EllesmereUIDB then return false end
    if cat == "abandonQuest" then
        return EllesmereUIDB.dialogKeysPopups == true
    end
    local t = EllesmereUIDB.dialogKeysPopupTypes
    return t ~= nil and t[cat] == true
end

local function AnyConfirmPopupsOn()
    if not EllesmereUIDB then return false end
    if EllesmereUIDB.dialogKeysPopups == true then return true end
    local t = EllesmereUIDB.dialogKeysPopupTypes
    if t then
        for _, v in pairs(t) do
            if v == true then return true end
        end
    end
    return false
end

-- Death & Resurrect popups: off by default.
local function DeathPopupsOn()
    return EllesmereUIDB and EllesmereUIDB.dialogKeysDeathPopups == true
end

local function AnyPopupsOn()
    return AnyConfirmPopupsOn() or DeathPopupsOn()
end

-- Profession Crafting (Craft / Enchant button): off by default.
local function CraftOn()
    return EllesmereUIDB and EllesmereUIDB.dialogKeysCraft == true
end

-------------------------------------------------------------------------------
--  Proxies and bindings
-------------------------------------------------------------------------------
-- Before the secure click. The press is marked held and the lockout started
-- here, ahead of the click: a window or popup the click closes (and the Sync
-- that runs inside it) must still find the key ours.
local function OnPreClick(self, _, down)
    local slot = self.slot
    if down then
        heldAt[slot] = GetTime()
    elseif not heldAt[slot] and boundTo[slot] then
        -- A release whose press began before the key was ours (held as the
        -- window or popup opened). With cast-on-key-up it would click, so this
        -- one goes nowhere and Sync re-aims after. Keys are only ever bound out
        -- of combat, so the attribute write is allowed.
        self:SetAttribute("clickbutton", nil)
        boundTo[slot] = nil
    end
    -- Either phase can click (the one that matches the player's cast-on-key-down
    -- setting), so the lockout runs from whichever came last.
    if slot == 0 and boundTo[0] then lockUntil = GetTime() + LOCKOUT end
end

local function OnPostClick(self, _, down)
    if not down then
        heldAt[self.slot] = nil
        QueueSync()
    end
end

local function Proxy(slot)
    local p = proxies[slot]
    if not p then
        p = CreateFrame("Button", "EUI_DialogKeysBtn" .. slot, UIParent, "SecureActionButtonTemplate")
        p:SetSize(1, 1)
        p:SetAlpha(0)
        p:EnableMouse(false)
        -- Both phases, as on the quest item hotkey: the secure handler acts on
        -- the one that matches the player's cast-on-key-down setting.
        p:RegisterForClicks("AnyDown", "AnyUp")
        p:SetAttribute("type", "click")
        p.slot = slot
        p:SetScript("PreClick", OnPreClick)
        p:SetScript("PostClick", OnPostClick)
        proxies[slot] = p
    end
    return p
end

-- The keys each wanted slot should hold, into wantKey and keyed: the dialog
-- key on slot 0, and both number keys of every wanted choice. A dialog key set
-- to a number key takes that one key from its choice.
local function CollectKeys()
    wipe(wantKey)
    for slot = 0, MAX_SLOT do keyed[slot] = nil end
    local dialogKey = DialogKey()
    if want[0] ~= nil and dialogKey then
        wantKey[dialogKey] = 0
        keyed[0] = true
    end
    if not NumbersOn() then return end
    for slot = 1, MAX_SLOT do
        if want[slot] ~= nil then
            local top, pad = NUM_KEYS[slot], NUMPAD_KEYS[slot]
            if top ~= dialogKey then wantKey[top] = slot; keyed[slot] = true end
            if pad ~= dialogKey then wantKey[pad] = slot; keyed[slot] = true end
        end
    end
end

-------------------------------------------------------------------------------
--  What each window's keys press (reads only)
-------------------------------------------------------------------------------
local function HasUsableSelfRes()
    local opts = C_DeathInfo and C_DeathInfo.GetSelfResurrectOptions and C_DeathInfo.GetSelfResurrectOptions()
    if not opts then return false end
    for i = 1, #opts do
        if opts[i] and opts[i].canUse then return true end
    end
    return false
end

local function PopupButton(d)
    if not d then return nil end
    local which = d.which
    local b1 = d.button1 or (d.GetButton1 and d:GetButton1())
    local b2 = d.button2 or (d.GetButton2 and d:GetButton2())
    -- Never bind Release Spirit on DEATH: only aim at button2 when a usable
    -- self-resurrect option (Soulstone, Reincarnation, etc.) is available.
    if which == "DEATH" then
        if HasUsableSelfRes() and b2 and b2:IsShown() then
            return b2
        end
        return nil
    end
    -- AREA_SPIRIT_HEAL can hide button1; do not take the key when hidden.
    if which == "AREA_SPIRIT_HEAL" then
        if b1 and b1:IsShown() then return b1 end
        return nil
    end
    return b1
end

local function PopupAllowed(d)
    local which = d and d.which
    if type(which) ~= "string" or which == "" then return false end
    local cat = POPUP_CATEGORY[which]
    local allowed = (cat and PopupCategoryOn(cat))
        or (DeathPopupsOn() and DEATH_POPUPS[which])
    if not allowed then return false end
    -- Never bind popups carrying an active or configured text input box.
    local eb = d.editBox or d.EditBox or (d.GetEditBox and d:GetEditBox())
    if eb and eb:IsVisible() then return false end
    local info = StaticPopupDialogs and StaticPopupDialogs[which]
    if info and (info.hasEditBox or info.hasConfirmationEditBox) then return false end
    return PopupButton(d) ~= nil
end

local function CraftButton()
    if not CraftOn() then return nil end
    local prof = _G.ProfessionsFrame
    if prof and prof:IsVisible() then
        local page = prof.CraftingPage
        if page and page:IsVisible() then
            local btn = page.CreateButton
            if btn and btn:IsVisible() then return btn end
        end
    end
    return nil
end

-- A listed popup sits on top of everything, so it comes first (topmost when
-- several are visible). Profession crafting comes after NPC quest/gossip.
local function ActiveWindow()
    if AnyPopupsOn() then
        local best, bestTop
        for i = 1, #popups do
            local d = popups[i]
            if d:IsVisible() and PopupAllowed(d) then
                local top = (d.GetTop and d:GetTop()) or 0
                if not best or top > bestTop then
                    best, bestTop = d, top
                end
            end
        end
        if best then return "popup", best end
    end
    if QuestFrame and QuestFrame:IsVisible() then
        if QuestFrameRewardPanel:IsVisible() then return "reward" end
        if QuestFrameProgressPanel:IsVisible() then return "progress" end
        if QuestFrameDetailPanel:IsVisible() then return "detail" end
        if QuestFrameGreetingPanel:IsVisible() then return "greeting" end
    end
    if GossipFrame and GossipFrame:IsVisible() then return "gossip" end
    local craftBtn = CraftButton()
    if craftBtn then return "craft", craftBtn end
end

-- Gossip rows in view, numbered by Blizzard's own row index (quests, then
-- options). The dialog key takes the best rank, the lowest number within it.
local topRank, topN, topBtn
local function ConsiderGossipRow(frame, ed)
    local n = ed and ed.index
    local kind = n and pickable[ed.buttonType]
    if not kind then return end
    if n <= MAX_SLOT then want[n] = frame end
    local info, rank = ed.info, nil
    if kind == "active" then
        if info and info.isComplete then rank = 1; ready[frame] = true end
    elseif kind == "available" then
        rank = 2
    else
        local status = info and info.status
        if status == nil or status == Enum.GossipOptionStatus.Available then rank = 3 end
    end
    if rank and (not topRank or rank < topRank or (rank == topRank and n < topN)) then
        topRank, topN, topBtn = rank, n, frame
    end
end

local function GossipBox()
    local panel = GossipFrame and GossipFrame.GreetingPanel
    return panel and panel.ScrollBox
end

local function GossipTargets()
    local sb = GossipBox()
    if not (sb and sb.ForEachFrame) then return end
    topRank, topN, topBtn = nil, nil, nil
    sb:ForEachFrame(ConsiderGossipRow)
    want[0] = topBtn or false
    topBtn = nil
end

-- Greeting quests in Blizzard's order: current quests first, then available.
local function GreetingTargets()
    local pool = QuestFrameGreetingPanel.titleButtonPool
    if not pool then return end
    local numActive = GetNumActiveQuests()
    local turnIn, turnInN, offer, offerN
    for btn in pool:EnumerateActive() do
        local id = btn:GetID()
        local isActive = btn.isActive == 1
        local n = isActive and id or numActive + id
        if n >= 1 and n <= MAX_SLOT then want[n] = btn end
        if isActive then
            local _, isComplete = GetActiveTitle(id)
            if isComplete then ready[btn] = true end
            if isComplete and (not turnInN or n < turnInN) then turnIn, turnInN = btn, n end
        elseif not offerN or n < offerN then
            offer, offerN = btn, n
        end
    end
    want[0] = turnIn or offer or false
end

local function QuestTargets(win)
    if win == "detail" then
        want[0] = QuestFrameAcceptButton
    elseif win == "progress" then
        want[0] = QuestFrameCompleteButton
    else
        want[0] = QuestFrameCompleteQuestButton
        -- With several rewards a number key picks one (Blizzard's own pick and
        -- highlight); the dialog key then completes with it.
        local n = GetNumQuestChoices()
        local rb = n > 1 and QuestInfoRewardsFrame and QuestInfoRewardsFrame.RewardButtons
        if rb then
            for i = 1, #rb do
                local b = rb[i]
                if b.type == "choice" and b:IsVisible() then
                    local id = b:GetID()
                    if id >= 1 and id <= n and id <= MAX_SLOT then want[id] = b end
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Number labels: our own FontStrings, parented to the buttons they number so
--  they scroll, clip and hide with them. Blizzard's text and icons are
--  untouched. A reward tile's number sits inside its item icon's corner; a
--  dialog row's, smaller, on the top-left corner of its 16 px bullet icon,
--  hanging into the row's margin, clear of the icon's ! or ?. On a quest
--  ready to turn in the number is gold.
-------------------------------------------------------------------------------
local function Label(btn, size)
    local fs = labels[btn]
    if not fs then
        fs = btn:CreateFontString(nil, "OVERLAY")
        fs:SetDrawLayer("OVERLAY", 7)  -- above a reward tile's quality ring and overlays
        labels[btn] = fs
    end
    local path = EUI.GetFontPath("extras") or STANDARD_TEXT_FONT
    local flags = EUI.GetFontOutlineFlag("extras") or ""
    if fs.euiPath ~= path or fs.euiFlags ~= flags or fs.euiSize ~= size then
        EUI.PrimeFontShadow(fs, flags == "")
        fs:SetFont(path, size, flags)
        fs:SetTextColor(1, 1, 1)
        fs.euiPath, fs.euiFlags, fs.euiSize = path, flags, size
    end
    return fs
end

local function HideLabels()
    for btn in pairs(shown) do
        labels[btn]:Hide()
        shown[btn] = nil
    end
end

-- A number shows exactly on the buttons a number key is bound to right now.
local function UpdateLabels()
    for btn in pairs(shown) do shown[btn] = false end
    for _, slot in pairs(bound) do
        local btn = slot > 0 and boundTo[slot]
        if btn and not shown[btn] then
            local choice = btn.type == "choice"
            local fs = Label(btn, choice and LABEL_SIZE or ROW_LABEL_SIZE)
            local icon = btn.Icon or btn
            fs:ClearAllPoints()
            if choice then
                fs:SetPoint("TOPLEFT", icon, "TOPLEFT", 2, -2)   -- reward tile: inside the item icon's corner
            else
                fs:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 1)   -- dialog row: the bullet icon's corner, into the margin
            end
            -- Gold goes in the text, not SetTextColor: EUI's gossip skin sets
            -- every FontString in a row white, and leaves a gold code alone.
            fs:SetText(ready[btn] and READY .. NUM_KEYS[slot] .. "|r" or NUM_KEYS[slot])
            fs:Show()
            shown[btn] = true
        end
    end
    for btn, on in pairs(shown) do
        if not on then
            labels[btn]:Hide()
            shown[btn] = nil
        end
    end
end

-------------------------------------------------------------------------------
--  Sync: the one place keys are laid down, re-aimed and lifted
-------------------------------------------------------------------------------
local function ScheduleExpiry()
    if expiry then expiry:Cancel(); expiry = nil end
    local now, at = GetTime(), nil
    if lockUntil > now then at = lockUntil end
    for slot = 0, MAX_SLOT do
        local t = heldAt[slot]
        if t then
            t = t + HOLD_LIMIT
            if not at or t < at then at = t end
        end
    end
    if at then
        expiry = C_Timer.NewTimer(at - now + 0.02, function()
            expiry = nil
            Sync()
        end)
    end
end

Sync = function()
    syncQueued = false
    if not owner then return end
    if InCombatLockdown() then
        -- Nothing is bound in combat (all lifted at PLAYER_REGEN_DISABLED); catch up after.
        if enabled then ns.CombatQueue.Defer("DialogKeys", Sync) end
        return
    end
    for slot = 0, MAX_SLOT do want[slot] = nil end
    wipe(ready)
    if enabled then
        local win, target = ActiveWindow()
        if win == "popup" then
            want[0] = PopupButton(target) or false  -- Yes (or Soulstone/Reincarnation on death); number keys stay the game's
        elseif win == "craft" then
            want[0] = target or false
        elseif win == "gossip" then
            GossipTargets()
        elseif win == "greeting" then
            GreetingTargets()
        elseif win then
            QuestTargets(win)
        end
        local now = GetTime()
        -- Lockout: right after an answer the dialog key stays ours, doing
        -- nothing, so a quick extra press cannot jump.
        if want[0] == nil and lockUntil > now then want[0] = false end
        -- A pressed key stays ours (doing nothing) until it is released: a lifted
        -- override would hand the release to the game's own binding, and an
        -- action button set to cast on key up would fire. Once its window is
        -- gone it waits at most HOLD_LIMIT for that release.
        for slot = 0, MAX_SLOT do
            local t = heldAt[slot]
            if t and want[slot] == nil then
                if now - t > HOLD_LIMIT then
                    heldAt[slot] = nil
                else
                    want[slot] = false
                end
            end
        end
    end
    CollectKeys()
    -- Lift first: a key can move between slots (a number key becoming the
    -- dialog key), and a lift after the lay-down would clear its new owner.
    for key, slot in pairs(bound) do
        if wantKey[key] ~= slot then
            SetOverrideBinding(owner, true, key, nil)
            bound[key] = nil
        end
    end
    -- Aim each proxy before its keys go down. Every write is a change.
    for slot = 0, MAX_SLOT do
        if keyed[slot] then
            local to = want[slot] or nil
            if boundTo[slot] ~= to then
                Proxy(slot):SetAttribute("clickbutton", to)
                boundTo[slot] = to
            end
        end
    end
    for key, slot in pairs(wantKey) do
        if bound[key] ~= slot then
            SetOverrideBindingClick(owner, true, key, Proxy(slot):GetName(), "LeftButton")
            bound[key] = slot
        end
    end
    UpdateLabels()
    ScheduleExpiry()
end

-- Combat start. InCombatLockdown() already reports true at PLAYER_REGEN_DISABLED,
-- but protected writes stay legal until this handler returns: lift every key now.
local function ReleaseForCombat()
    local had = next(bound) ~= nil
    wipe(bound)
    for slot = 0, MAX_SLOT do heldAt[slot] = nil end
    if had then ClearOverrideBindings(owner) end
    lockUntil = 0
    if expiry then expiry:Cancel(); expiry = nil end
    HideLabels()
    if had then ns.CombatQueue.Defer("DialogKeys", Sync) end
end

local function OnEvent(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        ReleaseForCombat()
        return
    end
    -- Now, for whatever Blizzard has already shown, and again next frame,
    -- once every handler of this event has run.
    Sync()
    QueueSync()
end

-- Blizzard rebuilt a list (gossip rows, greeting quests, reward tiles): re-aim
-- in the same call, before another key press can arrive.
local function OnListRefresh()
    if enabled then Sync() end
end

-- A popup showed or hid: re-aim in the same call, only while enabled and a popup group is on.
local function OnPopupChange()
    if enabled and AnyPopupsOn() then Sync() end
end

-- A profession window or crafting page showed or hid: re-aim only while Craft is on.
local function OnCraftChange()
    if enabled and CraftOn() then
        Sync()
        QueueSync()
    end
end

-- Installed once, on the first apply with any popup option on, as the skin's
-- resurrection glow does; each returns at once while off. Blizzard never
-- refills a popup that is showing for another popup: it hides it, sets its
-- which and shows it again, so OnShow and OnHide see every change.
local popupsHooked = false
local function InstallPopupHooks()
    if popupsHooked then return end
    popupsHooked = true
    for i = 1, STATICPOPUP_NUMDIALOGS or 4 do
        local d = _G["StaticPopup" .. i]
        if d then
            popups[#popups + 1] = d
            d:HookScript("OnShow", OnPopupChange)
            d:HookScript("OnHide", OnPopupChange)
        end
    end
end

-- Installed once, on the first apply with Profession Crafting on; hooks return
-- immediately while off. Both retail and WoW Forever use ProfessionsFrame.
local craftHooksInstalled = false
local function HookCraftFrame(f)
    if not f then return end
    f:HookScript("OnShow", OnCraftChange)
    f:HookScript("OnHide", OnCraftChange)
    if f.CraftingPage then
        f.CraftingPage:HookScript("OnShow", OnCraftChange)
        f.CraftingPage:HookScript("OnHide", OnCraftChange)
    end
end

local function InstallCraftHooks()
    if craftHooksInstalled then return end
    craftHooksInstalled = true
    if _G.ProfessionsFrame then
        HookCraftFrame(_G.ProfessionsFrame)
    elseif EventUtil and EventUtil.ContinueOnAddOnLoaded then
        EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", function()
            HookCraftFrame(_G.ProfessionsFrame)
            OnCraftChange()
        end)
    end
end

local function SyncCraftEvents(wantCraft)
    if not owner or wantCraft == craftEventsOn then return end
    craftEventsOn = wantCraft
    for i = 1, #CRAFT_EVENTS do
        if wantCraft then
            owner:RegisterEvent(CRAFT_EVENTS[i])
        else
            owner:UnregisterEvent(CRAFT_EVENTS[i])
        end
    end
    if EventRegistry then
        if wantCraft and EventRegistry.RegisterCallback then
            EventRegistry:RegisterCallback("ProfessionsRecipeListMixin.Event.OnRecipeSelected", OnCraftChange, owner)
        elseif not wantCraft and EventRegistry.UnregisterCallback then
            EventRegistry:UnregisterCallback("ProfessionsRecipeListMixin.Event.OnRecipeSelected", owner)
        end
    end
end

local function Build()
    built = true
    owner = CreateFrame("Frame")
    owner:SetScript("OnEvent", OnEvent)
    if GOSSIP_BUTTON_TYPE_ACTIVE_QUEST then pickable[GOSSIP_BUTTON_TYPE_ACTIVE_QUEST] = "active" end
    if GOSSIP_BUTTON_TYPE_AVAILABLE_QUEST then pickable[GOSSIP_BUTTON_TYPE_AVAILABLE_QUEST] = "available" end
    if GOSSIP_BUTTON_TYPE_OPTION then pickable[GOSSIP_BUTTON_TYPE_OPTION] = "option" end
    -- Installed once, never removable; each returns at once while off.
    -- QUEST_LOG_UPDATE rebuilds call the greeting function directly, while the
    -- XML OnShow holds the original function, so both are hooked.
    hooksecurefunc("QuestFrameGreetingPanel_OnShow", OnListRefresh)
    QuestFrameGreetingPanel:HookScript("OnShow", OnListRefresh)
    hooksecurefunc("QuestInfo_Display", OnListRefresh)
end

-- Login, the options toggle and the key picker share this path.
function EUI._applyDialogKeys()
    local on = (EllesmereUIDB and EllesmereUIDB.dialogKeys) == true
    if InCombatLockdown() then
        if enabled and not on then
            -- Nothing is bound in combat, so turning off needs no protected call.
            enabled = false
            for i = 1, #EVENTS do owner:UnregisterEvent(EVENTS[i]) end
            SyncCraftEvents(false)
            local sb = GossipBox()
            if sb and sb.UnregisterCallback then sb:UnregisterCallback(ScrollBoxListMixin.Event.OnUpdate, owner) end
            HideLabels()
        end
        -- Turning on, or a new key, waits for combat end.
        ns.CombatQueue.Defer("DialogKeysApply", EUI._applyDialogKeys)
        return
    end
    if on and not built then Build() end
    if on and AnyPopupsOn() then InstallPopupHooks() end
    if on and CraftOn() then InstallCraftHooks() end
    if on ~= enabled then
        enabled = on
        local sb = GossipBox()
        if on then
            for i = 1, #EVENTS do owner:RegisterEvent(EVENTS[i]) end
            if sb and sb.RegisterCallback then sb:RegisterCallback(ScrollBoxListMixin.Event.OnUpdate, OnListRefresh, owner) end
        else
            for i = 1, #EVENTS do owner:UnregisterEvent(EVENTS[i]) end
            if sb and sb.UnregisterCallback then sb:UnregisterCallback(ScrollBoxListMixin.Event.OnUpdate, owner) end
            lockUntil = 0
            for slot = 0, MAX_SLOT do heldAt[slot] = nil end
        end
    end
    SyncCraftEvents(on and CraftOn())
    if built then Sync() end
end
