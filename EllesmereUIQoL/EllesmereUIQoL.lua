if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_QoL.lua
--  Runtime logic for all Quality-of-Life features toggled in the QoL Features
--  tab of Global Settings. No UI code here -- only gameplay behaviour.
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
--  Per-profile storage for QoL "extras" (Secondary Stats + FPS counter): reads
--  fall back to the account-wide EllesmereUIDB root when a profile has no
--  value yet (new profile/sync gap); writes always go per-profile. Mirrors the
--  crosshair read/fallback pattern; EllesmereUI_Migration.lua seeds every
--  existing profile from the old account-wide values. EUIQoLDB is
--  shared with Cursor/BattleRes/Bloodlust: each NewDB merges its own defaults
--  into the SAME profile table, repointed by the profile system on swap.
-------------------------------------------------------------------------------
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.NewCombatQueue and EllesmereUI.SetFramePlacer and EllesmereUI.RAID_PREP_IDS and EllesmereUI.SetFontFamily and EllesmereUI.CharData and EllesmereUI.IsZeroValue and EllesmereUI.PlainString and EllesmereUI.IsSecret and EllesmereUI.Gradient and EllesmereUI.GetBorderGradientPainter and EllesmereUI.GradientEndColor and EllesmereUI.CropHeight and EllesmereUI.CropTexCoords and EllesmereUI.RoundAuraCorners and EllesmereUI.TrackRoundedBorderColor and EllesmereUI.RoundCorners and EllesmereUI.RoundedStyleOK and EllesmereUI.MakeTooltipLook and EllesmereUI.ShowTooltipFrame and EllesmereUI.HideTooltipFrame and EllesmereUI.TooltipFontScale and EllesmereUI.Motion and EllesmereUI.Motion.Toast and EllesmereUI.CloseWindow and EllesmereUI._IsItemKnown and EllesmereUI._SetKnownItemsActive and EllesmereUI._RegisterKnownItemsChanged and EllesmereUI._NotifyKnownItemsColorChanged and EllesmereUI._SyncKnownItemsColor and EllesmereUI._KNOWN_ITEM_COLOR and EllesmereUI.UnlockAnchorPlaces and EllesmereUI.CoinString) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard (Tint Known Items asks the parent's known-item lookup, EllesmereUI_KnownItems.lua: _IsItemKnown, its switch, listeners and color; the Raid Tools tip takes the tooltip look and its show and hide through MakeTooltipLook, ShowTooltipFrame, HideTooltipFrame and TooltipFontScale; the Upgrade Calculator's close fades it out through CloseWindow, and its toggle and opens ask Motion whether it is fading out; the level-up toast animates through Motion.Toast):a partially updated install (old parent, new child) goes dormant via the line-1 failsafe instead of erroring (the Shifter's loot windows use the parent's frame placer; Raid Buff Check reads the parent's buff lists; the group death alert, /keys and Raid Buff Check names take the parent's font families; its per-character data is in the parent's roster: CharData; Self Combat Text's power gains read the parent's secret helpers: IsZeroValue, PlainString, IsSecret; the loot roll timer bar's fill and the Battle Res and Bloodlust shape outlines paint their Gradients through the parent's Gradient painter, their edge borders through its GetBorderGradientPainter, their End modes through its GradientEndColor; the Battle Res and Bloodlust icons take their Adjust Crop from its CropHeight and CropTexCoords and their Corner Radius from its RoundAuraCorners and TrackRoundedBorderColor; the loot roll bars round through its RoundCorners and RoundedStyleOK; Raid Tools, the Target Distance text and the detached cursor circles whose Unlock Mode anchor target is away stand at their saved spot through its UnlockAnchorPlaces; the repair and trainer costs read CoinString)
local ns = select(2, ...)
EllesmereUI._ModuleNS["EllesmereUIQoL"] = ns  -- LOD options files read this module ns via the registry
ns.CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))
-- Relaxed Animations: the Loot Roll rows (EllesmereUIQoL_LootRolls.lua) read the
-- engine from ns._motion (nil while off).
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) ns._motion = v end

-- Ends the event toast in the top banner slot (TopBannerMgr's current banner),
-- as its own fade-out would, when it is one that hides by itself; eventType
-- limits it to that Enum.EventToastEventType (nil = any). True when it ends
-- one. Shared by Hide Top Screen Banners and the Level Up Toast
-- (EllesmereUIQoL_LevelUp.lua); called only from their post-hooks.
-- No Blizzard code runs from here: the toast's own hide animation starts at its
-- last hundredth of a second (widget calls only), so on the next frame the
-- engine runs that animation's XML OnFinished, Blizzard's OnAnimatedOut, which
-- finishes the banner and moves the toast queue on untainted. Calling Reset and
-- OnAnimatedOut here ran Blizzard's banner queue inside our hook and left
-- TopBannerMgr's state written by us (the 10.0 audit, owner 2026-12-01).
function ns.EndEventToast(eventType)
    local current = TopBannerMgr and TopBannerMgr.currentBanner
    local f = current and current.frame
    if not f or f:GetParent() ~= EventToastManagerFrame or not f.hideAutomatically
        or f:ShouldSuppressAnimOut() then
        return false
    end
    if eventType ~= nil then
        local info = f.toastInfo
        if not (info and info.eventType == eventType) then return false end
    end
    local hide, show = f.hideAnim, f.showAnim
    if not hide then return false end
    if hide:IsPlaying() then return true end   -- already on its way out
    if show then show:Stop() end
    local dur = hide:GetDuration() or 0
    hide:Play(false, dur > 0.02 and (dur - 0.01) or 0)
    return true
end

-- Unlock-mode loadPos/clearPos for a QoL element whose slice (P()) stores pos as a
-- center offset (Battle Res, Bloodlust).
function ns.CenterPosFns(P)
    local function loadPos()
        local p = P()
        if p and p.pos then
            return { point = "CENTER", relPoint = "CENTER", x = p.pos.centerX, y = p.pos.centerY }
        end
        return nil
    end
    local function clearPos()
        local p = P(); if p then p.pos = nil end
    end
    return loadPos, clearPos
end

local _qolExtrasDB
local function QoLExtrasProfile()
    if not _qolExtrasDB and EllesmereUI and EllesmereUI.Lite and EllesmereUI.Lite.NewDB then
        _qolExtrasDB = EllesmereUI.Lite.NewDB("EllesmereUIQoLDB", {
            profile = {
                -- WoW Forever: every stat of its catalog that is not shown
                -- by default (EllesmereUIQoL_ForeverStats.lua).
                secondaryStatsHidden = ns.FvStats and ns.FvStats.hidden or {
                    leech = true,
                    avoidance = true,
                    speed = true,
                },
            },
        })
    end
    return _qolExtrasDB and _qolExtrasDB.profile
end
function EllesmereUI.QoLExtrasGet(k)
    local p = QoLExtrasProfile()
    if p and p[k] ~= nil then return p[k] end
    return EllesmereUIDB and EllesmereUIDB[k]
end
-- A color tried in the picker and cancelled leaves an unset key unset; after
-- (optional) is the repaint that needs, where unset looks unlike its swatch.
function EllesmereUI.QoLExtrasSet(k, v, after)
    local p = QoLExtrasProfile()
    if p then
        if EllesmereUI._PickerKeys then EllesmereUI._PickerKeys(p, after, k) end
        p[k] = v
        return
    end
    if not EllesmereUIDB then EllesmereUIDB = {} end
    EllesmereUIDB[k] = v
end

local qolFrame = CreateFrame("Frame")
qolFrame:RegisterEvent("PLAYER_LOGIN")
qolFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    -- Environment Ping keybind (EllesmereUI._applyEnvPing, further down):
    -- nothing is built unless a key is saved.
    if EllesmereUIDB.envPingKey then EllesmereUI._applyEnvPing() end
    -- Transparent World Map Sidebars (EllesmereUI._applyMapSidebars, further down;
    -- not on WoW Forever): nothing is built while off.
    if EllesmereUIDB.mapSidebarsClear and EllesmereUI._applyMapSidebars then EllesmereUI._applyMapSidebars() end
    -- Self Combat Text (EllesmereUIQoL_SelfCombatText.lua): nothing is built while off.
    ns.SCT_Refresh()
    if EllesmereUI._applyUpgradeTooltips then EllesmereUI._applyUpgradeTooltips() end
    -- Dialog Keys (EllesmereUIQoL_DialogKeys.lua): nothing is built while off.
    if EllesmereUIDB.dialogKeys and EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
    -- Tint Known Items (EllesmereUIQoL_KnownItems.lua): nothing is built while off.
    if EllesmereUIDB.tintKnownItems and EllesmereUI._applyTintKnownItems then EllesmereUI._applyTintKnownItems() end

    ---------------------------------------------------------------------------
    -- Bonus roll confirmation. Addon-owned overlays intercept Roll/Pass clicks;
    -- the journal link and other children retain their original behavior.
    -- (Not on WoW Forever: no bonus rolls there, so the block and its options
    -- row do not exist.)
    ---------------------------------------------------------------------------
    if not EllesmereUI.IS_FOREVER then
        local active, lifecycleHooked, eventFrame
        local rollButton, passButton, rollOverlay, passOverlay
        local pending

        local function Enabled()
            return EllesmereUIDB and EllesmereUIDB.bonusRollConfirmation == true
                and not C_AddOns.IsAddOnLoaded("BonusRollConfirm")
        end

        local function Invalidate()
            local old = pending
            pending = nil
            -- The house popup is shared: the handle closes it only while it
            -- still shows this request, never another feature's dialog.
            if old then EllesmereUI:CloseConfirmPopup(old.handle) end
        end

        local function LootSpec()
            local id = GetLootSpecialization()
            if id == 0 then
                local index = C_SpecializationInfo.GetSpecialization()
                if index then id = C_SpecializationInfo.GetSpecializationInfo(index) end
            end
            local name = id and select(2, GetSpecializationInfoByID(id))
            return id, name or UNKNOWN
        end

        local function IsCurrent(request)
            local frame = BonusRollFrame
            return active and Enabled() and frame and frame:IsShown() and frame.state == "prompt"
                and frame.spellID == request.spellID and frame.endTime == request.endTime
                and (frame.remaining or 0) > 0
                and request.button:IsShown() and request.button:IsEnabled()
                and not request.button:IsProtected()
                and request.button:GetScript("OnClick") == request.handler
                and (not request.isRoll or request.specID == LootSpec())
        end

        -- The confirm's secure click does nothing in combat (Blizzard's
        -- template skips it there): say so instead of opening, or silently
        -- closing, a prompt that cannot act. The roll stays for after combat.
        local function CombatRefused()
            if not InCombatLockdown() then return false end
            EllesmereUI.PrintError(EllesmereUI.L("A bonus roll can only be confirmed out of combat."))
            return true
        end

        local function Click(isRoll, button)
            if not active or not Enabled() then return end
            if CombatRefused() then return end
            Invalidate()
            local frame = BonusRollFrame
            if not frame then return end
            local specID, specName = LootSpec()
            local request = {
                spellID = frame.spellID, endTime = frame.endTime,
                specID = specID, isRoll = isRoll, button = button,
                handler = button:GetScript("OnClick"),
            }
            if not IsCurrent(request) then return end
            request.cancel = function()
                if pending == request then pending = nil end
            end
            pending = request
            request.handle = EllesmereUI:ShowConfirmPopup({
                title = EllesmereUI.L("Bonus Roll Confirmation"),
                message = isRoll and EllesmereUI.L("Use a bonus roll?")
                    or EllesmereUI.L("Pass on this bonus roll?"),
                disclaimer = isRoll and EllesmereUI.Lf("Loot specialization: %s", specName) or nil,
                confirmText = isRoll and ROLL or PASS,
                cancelText = CANCEL,
                outsidePanel = true,
                onCancel = request.cancel,
                -- Blizzard's button is clicked by the popup's secure overlay:
                -- a Click() from here taints AcceptSpellConfirmationPrompt.
                confirmClick = button,
                confirmGate = function()
                    return pending == request and IsCurrent(request)
                end,
                onConfirm = function()
                    Invalidate()
                    CombatRefused()
                end,
            })
        end

        local function SyncOverlays()
            if not rollOverlay then return end
            local frame = BonusRollFrame
            local show = active and Enabled() and frame and frame:IsShown() and frame.state == "prompt"
            rollOverlay:SetShown(show and true or false)
            passOverlay:SetShown(show and EllesmereUIDB.bonusRollOnly == false or false)
        end

        local function MakeOverlay(button, isRoll)
            local overlay = CreateFrame("Button", nil, button)
            overlay:SetAllPoints(button)
            overlay:SetFrameLevel(button:GetFrameLevel() + 1)
            overlay:RegisterForClicks("LeftButtonUp")
            overlay:SetScript("OnClick", function()
                Click(isRoll, button)
            end)
            overlay:SetScript("OnEnter", function(self)
                EllesmereUI.ShowWidgetTooltip(self, isRoll and ROLL or PASS)
            end)
            overlay:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            overlay:Hide()
            return overlay
        end

        local function Install()
            if rollButton then
                SyncOverlays()
                return
            end
            local frame = BonusRollFrame
            local prompt = frame and frame.PromptFrame
            local roll, pass = prompt and prompt.RollButton, prompt and prompt.PassButton
            if not roll or not pass or roll:IsProtected() or pass:IsProtected() then return end
            if not roll:GetScript("OnClick") or not pass:GetScript("OnClick") then return end
            rollButton, passButton = roll, pass
            rollOverlay = MakeOverlay(roll, true)
            passOverlay = MakeOverlay(pass, false)
            if not lifecycleHooked then
                lifecycleHooked = true
                local function Changed()
                    if active then Invalidate(); SyncOverlays() end
                end
                -- Secure post-hooks only: every prompt opens and closes through
                -- these two (plus the events below). A script hook on the frame
                -- would leave the rest of Blizzard's loot-container layout, which
                -- hides it, running under our taint.
                hooksecurefunc("BonusRollFrame_StartBonusRoll", Changed)
                hooksecurefunc("BonusRollFrame_CloseBonusRoll", Changed)
            end
            SyncOverlays()
        end

        local function Apply()
            Invalidate()
            active = Enabled()
            if not active then
                SyncOverlays()
                if eventFrame then eventFrame:UnregisterAllEvents() end
                return
            end
            if not eventFrame then
                eventFrame = CreateFrame("Frame")
                eventFrame:SetScript("OnEvent", function(_, event, addonName)
                    if event == "ADDON_LOADED" then
                        if addonName == "BonusRollConfirm" or not rollButton then
                            EllesmereUI._applyBonusRollConfirmation()
                        end
                    else
                        Invalidate()
                        SyncOverlays()
                    end
                end)
            end
            eventFrame:RegisterEvent("ADDON_LOADED")
            eventFrame:RegisterEvent("BONUS_ROLL_STARTED")
            eventFrame:RegisterEvent("BONUS_ROLL_FAILED")
            eventFrame:RegisterEvent("BONUS_ROLL_RESULT")
            eventFrame:RegisterEvent("BONUS_ROLL_DEACTIVATE")
            eventFrame:RegisterEvent("PLAYER_LOOT_SPEC_UPDATED")
            eventFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
            Install()
        end
        EllesmereUI._applyBonusRollConfirmation = Apply
        Apply()
    end

    ---------------------------------------------------------------------------
    --  Auto Unwrap Collections (Mounts / Pets / Toys)
    ---------------------------------------------------------------------------
    do
        local busy = false

        -- Walks all mount IDs so journal filters cannot hide a pending mount.
        local function AckMountAlerts()
            if not C_MountJournal then return false end
            local pending = C_MountJournal.GetNumMountsNeedingFanfare
                and C_MountJournal.GetNumMountsNeedingFanfare()
            if not pending or pending <= 0 then return false end

            for _, id in ipairs(C_MountJournal.GetMountIDs()) do
                if C_MountJournal.NeedsFanfare(id) then
                    C_MountJournal.ClearFanfare(id)
                    pending = pending - 1
                    if pending == 0 then break end
                end
            end
            return true
        end

        local function AckPetAlerts()
            if not C_PetJournal or not C_PetJournal.GetNumPetsNeedingFanfare then return false end
            if (C_PetJournal.GetNumPetsNeedingFanfare() or 0) == 0 then return false end
            local any = false
            for _, id in ipairs(C_PetJournal.GetOwnedPetIDs and C_PetJournal.GetOwnedPetIDs() or {}) do
                if id and C_PetJournal.PetNeedsFanfare and C_PetJournal.PetNeedsFanfare(id) then
                    if C_PetJournal.ClearFanfare then C_PetJournal.ClearFanfare(id) end
                    any = true
                end
            end
            return any
        end

        local function AckToyAlerts()
            if not C_ToyBoxInfo or not C_ToyBoxInfo.ClearFanfare then return false end
            local any = false
            if ToyBox and ToyBox.fanfareToys then
                for id, needs in pairs(ToyBox.fanfareToys) do
                    if needs and id and C_ToyBoxInfo.NeedsFanfare and C_ToyBoxInfo.NeedsFanfare(id) then
                        C_ToyBoxInfo.ClearFanfare(id)
                        any = true
                    end
                end
                if any then return true end
            end
            if C_ToyBox and C_ToyBox.GetNumToys and C_ToyBox.GetToyFromIndex then
                for i = 1, C_ToyBox.GetNumToys() do
                    local id = C_ToyBox.GetToyFromIndex(i)
                    if id and C_ToyBoxInfo.NeedsFanfare and C_ToyBoxInfo.NeedsFanfare(id) then
                        C_ToyBoxInfo.ClearFanfare(id)
                        any = true
                    end
                end
            end
            return any
        end

        local function DismissCollectionAlerts()
            if not (EllesmereUIDB and EllesmereUIDB.autoUnwrapCollections) then return end
            if busy then return end
            busy = true
            -- Fanfare only: calling the micro button alert functions from here
            -- taints them and blocks SetAvatarTexture in the Communities list.
            C_Timer.After(0.2, function()
                busy = false
                local mounts = AckMountAlerts()
                local pets = AckPetAlerts()
                if not (mounts or pets) then AckToyAlerts() end
            end)
        end

        -- Runs during PLAYER_LOGIN, before Blizzard's PLAYER_ENTERING_WORLD
        -- check, so the Collections button does not raise the unopened alert.
        if EllesmereUIDB and EllesmereUIDB.autoUnwrapCollections then
            AckMountAlerts()
            AckPetAlerts()
        end

        hooksecurefunc("MainMenuMicroButton_ShowAlert", function(_, text)
            if not (EllesmereUIDB and EllesmereUIDB.autoUnwrapCollections) then return end
            if text == COLLECTION_UNOPENED_PLURAL or text == COLLECTION_UNOPENED_SINGULAR then
                DismissCollectionAlerts()
            end
        end)

        -- The collection events are registered only while the option is on.
        local f = CreateFrame("Frame")
        local function SyncUnwrapEvents()
            local on = EllesmereUIDB and EllesmereUIDB.autoUnwrapCollections
            if on then
                f:RegisterEvent("NEW_MOUNT_ADDED")
                f:RegisterEvent("NEW_PET_ADDED")
                f:RegisterEvent("NEW_TOY_ADDED")
            else
                f:UnregisterEvent("NEW_MOUNT_ADDED")
                f:UnregisterEvent("NEW_PET_ADDED")
                f:UnregisterEvent("NEW_TOY_ADDED")
            end
            return on
        end
        -- The options toggle: switching on also unwraps what is already pending.
        EllesmereUI._applyAutoUnwrap = function()
            if SyncUnwrapEvents() then DismissCollectionAlerts() end
        end
        if SyncUnwrapEvents() then f:RegisterEvent("PLAYER_LOGIN") end
        f:SetScript("OnEvent", function(self, event)
            if event == "PLAYER_LOGIN" then
                self:UnregisterEvent("PLAYER_LOGIN")
                -- Defer 3s so ToyBox.fanfareToys exists (avoids a 1000+ toy full scan at login)
                C_Timer.After(3, DismissCollectionAlerts)
                return
            end
            DismissCollectionAlerts()
        end)
    end

    ---------------------------------------------------------------------------
    --  Auto Open Containers (incremental cache -- no login spike)
    ---------------------------------------------------------------------------
    do
        local _openableCache = {}  -- itemID -> true/false
        local _failedItems = {}   -- itemID -> true (failed to open, skip forever)
        local _cacheBuilt = false
        -- In-flight opens keyed by bag/slot, set synchronously in the same tick as
        -- UseContainerItem (Lua is single-threaded, so no other pass can slip in) and
        -- cleared at the 0.5s recheck (Blizzard's isLocked isn't set until the round-trip completes) -- stops a double-use stranding a slot.
        local _openInProgress = {}
        -- Payout containers open a loot window and linger until looted; any open while up strands them. Gate on this; resume on LOOT_CLOSED.
        local _lootOpen = false
        -- Attribution for loot windows our opens spawn: _pendingOpen is stamped
        -- before UseContainerItem, cleared at the 0.5s recheck; LOOT_OPENED captures
        -- it into _lootSource. On close, still sitting with an un-decremented count
        -- means it couldn't be looted (bags full/unique cap), so it's skipped for the session (reload retries once space frees).
        local _pendingOpen, _lootSource
        -- Global single-flight: only one open cycle at a time. Per-slot _openInProgress
        -- isn't enough -- a payout container's lock latency outlasts its 0.5s window, so a second chain could reuse and strand it.
        local _openBusy = false
        local _scanScheduled = false
        -- Cycle generation: bumped on cycle start AND disable. Every deferred closure
        -- captures its own generation and self-aborts when stale -- IsEnabled() alone
        -- isn't enough since a disable->re-enable inside the recheck window would resurrect the old chain alongside the new one.
        local _cycleGen = 0
        -- A scan request arrived while busy; finish() honors it even with no progress.
        local _missedScan = false
        -- Pacing: mail's "Open All" lands many items within one second, exactly
        -- when our action can collide with another still resolving and strand a
        -- slot locked until relog -- the client optimistically locks on any action,
        -- clearing only once the server confirms. _lastBagChurn = GetTime() of the
        -- most recent raw BAG_UPDATE (real-time signal; coalesced BAG_UPDATE_DELAYED is too coarse).
        local _lastBagChurn = 0
        local CHURN_SETTLE_WINDOW = 0.35  -- "recent" churn cutoff, seconds
        local CHURN_SETTLE_DELAY = 0.4    -- extra wait when churn was recent
        local function AODbg(...)
            if EllesmereUI._AODEBUG then print("|cff33ff99[AutoOpen]|r", ...) end
        end
        -- Forward-declared: scanFrame's OnUpdate calls ScanAndOpen once cache is built, so both must be in-scope upvalues (assigned further down).
        local ScanAndOpen, RequestScan
        local function SlotKey(bag, slot) return bag * 1000 + slot end
        local function IsEnabled()
            return EllesmereUIDB and EllesmereUIDB.autoOpenContainers == true
        end
        -- This payout can award this capped currency; hold only the known pair.
        local ARTISAN_PAYOUT_ITEM_ID = 246585
        local SHARD_OF_DUNDUN_CURRENCY_ID = 3376
        local function ShouldHoldCappedArtisanPayout(itemID)
            if itemID ~= ARTISAN_PAYOUT_ITEM_ID
                or not (EllesmereUIDB
                    and EllesmereUIDB.autoOpenContainersHoldCappedArtisanPayouts == true) then
                return false
            end
            return C_CurrencyInfo and C_CurrencyInfo.PlayerHasMaxQuantity
                and C_CurrencyInfo.PlayerHasMaxQuantity(SHARD_OF_DUNDUN_CURRENCY_ID) or false
        end
        -- An open merchant turns UseContainerItem into a SELL, so auto-open pauses
        -- while any merchant frame is shown, or bought containers get vendored /
        -- non-openables throw an error. Re-checked per open; re-runs on MERCHANT_CLOSED.
        local function MerchantOpen()
            return (MerchantFrame and MerchantFrame:IsShown()) and true or false
        end
        -- Same reasoning as MerchantOpen: opening while the mailbox is up compounds
        -- the strand-a-slot race with mail's own item delivery. Interaction state,
        -- not frame visibility: third-party mail/bank UIs hide the stock frames,
        -- but the server-tracked interaction is true at the mailbox/banker
        -- regardless of what draws the window.
        local function MailOpen()
            return (C_PlayerInteractionManager and C_PlayerInteractionManager.IsInteractingWithNpcOfType
                and C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.MailInfo)) and true or false
        end
        local function BankOpen()
            if not (C_PlayerInteractionManager and C_PlayerInteractionManager.IsInteractingWithNpcOfType) then return false end
            -- Both bank types: character banker and the warband (account) bank.
            local PIT, IsAt = Enum.PlayerInteractionType, C_PlayerInteractionManager.IsInteractingWithNpcOfType
            -- some bankers open the character bank as CharacterBanker
            return (IsAt(PIT.Banker) or (PIT.CharacterBanker and IsAt(PIT.CharacterBanker))
                or IsAt(PIT.AccountBanker)) and true or false
        end
        -- "Exclude Warbound Containers": checks the item's own bind type
        -- instead of asking the bank if it would accept a deposit right now --
        -- that answer needs a live bank session and defaults to "no" outdoors,
        -- which let warbound items open anyway. Bind type works anywhere.
        local WARBOUND_BIND_TYPES = {
            [Enum.ItemBind.ToWoWAccount] = true,
            [Enum.ItemBind.ToBnetAccount] = true,
            [Enum.ItemBind.ToBnetAccountUntilEquipped] = true,
        }
        local function IsWarboundExcluded(bag, slot)
            -- Default ON (unset behaves as enabled, matching the options UI's
            -- checked-by-default display); only explicit false disables it -- `not value` would wrongly let nil skip the exclusion.
            if not EllesmereUIDB or EllesmereUIDB.autoOpenContainersExcludeWarbound == false then return false end
            if not (C_Container and C_Container.GetContainerItemInfo and C_Item and C_Item.GetItemInfo) then return false end
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if not (info and info.itemID) then return false end
            local _, _, _, _, _, _, _, _, _, _, _, _, _, bindType = C_Item.GetItemInfo(info.itemID)
            -- Item data not cached yet: fail CLOSED (skip this pass; the scan
            -- re-checks once the data lands) so a warbound container is never
            -- opened just because its bind type was not known yet.
            if not bindType then return true end
            if WARBOUND_BIND_TYPES[bindType] == true then return true end
            -- Some warbound containers report OnAcquire and carry an account-bind flag instead.
            if C_Item.IsItemBindToAccount and C_Item.IsItemBindToAccount(info.hyperlink or info.itemID) then return true end
            -- Warbound Until Equipped containers report bindType == OnEquip, same as
            -- an ordinary BoE item (no dedicated GetItemInfo enum value -- see
            -- EUI_Bags.SetBindTypeText's "WuE items report bindType == OnEquip"), so
            -- ToBnetAccountUntilEquipped above never actually matches one. The item's
            -- own bound-until-equip flag is the only reliable signal.
            if bindType == Enum.ItemBind.OnEquip and ItemLocation and C_Item.IsBoundToAccountUntilEquip then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if loc and C_Item.DoesItemExist(loc) then
                    return C_Item.IsBoundToAccountUntilEquip(loc) == true
                end
            end
            return false
        end
        local SLOTS_PER_FRAME = 3  -- check 3 slots per OnUpdate tick

        local function IsOpenableByID(itemID, bag, slot)
            local cached = _openableCache[itemID]
            if cached ~= nil then return cached end
            local tip = C_TooltipInfo and C_TooltipInfo.GetBagItem and C_TooltipInfo.GetBagItem(bag, slot)
            if tip and tip.lines then
                for _, line in ipairs(tip.lines) do
                    if line and line.leftText and line.leftText == ITEM_OPENABLE then
                        _openableCache[itemID] = true
                        return true
                    end
                end
            end
            -- A brand-new item's data can still be loading server-side when
            -- this first check runs, so an empty tooltip here doesn't mean
            -- "not openable" -- it can just mean "not loaded yet". Only cache
            -- the negative once the item's data is actually in, so a real
            -- negative sticks but an early miss gets rechecked on the next scan.
            if C_Item and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
                return false
            end
            _openableCache[itemID] = false
            return false
        end

        -- Incremental scanner: SLOTS_PER_FRAME slots per tick; hides itself once
        -- all bags are scanned (zero CPU when idle).
        local _scanBag = BACKPACK_CONTAINER
        local _scanSlot = 1

        local scanFrame = CreateFrame("Frame")
        scanFrame:Hide()
        scanFrame:SetScript("OnUpdate", function(self)
            if not IsEnabled() then self:Hide(); return end
            local checked = 0
            while checked < SLOTS_PER_FRAME do
                local numSlots = C_Container.GetContainerNumSlots(_scanBag)
                if _scanSlot > numSlots then
                    _scanBag = _scanBag + 1
                    _scanSlot = 1
                    if _scanBag > NUM_BAG_SLOTS then
                        -- Cache warm: hand off to the open cycle, which re-scans itself.
                        _cacheBuilt = true
                        self:Hide()
                        if ScanAndOpen then ScanAndOpen(false) end
                        return
                    end
                else
                    local info = C_Container.GetContainerItemInfo(_scanBag, _scanSlot)
                    if info and info.itemID then
                        -- Warm here so the open cycle never tooltip-scans on its hot path.
                        IsOpenableByID(info.itemID, _scanBag, _scanSlot)
                    end
                    _scanSlot = _scanSlot + 1
                    checked = checked + 1
                end
            end
        end)

        -- After cache is built, BAG_UPDATE_DELAYED only checks changed slots
        local containerFrame = CreateFrame("Frame")

        -- Live apply: registers bag listeners and (until cache exists) runs the
        -- incremental scan; disable stops it. Called at login and from the toggle.
        EllesmereUI._applyAutoOpenContainers = function()
            if IsEnabled() then
                containerFrame:RegisterEvent("BAG_UPDATE_DELAYED")
                -- Raw per-slot event, far more frequent than the coalesced DELAYED one; used ONLY to timestamp _lastBagChurn, no scan work here.
                containerFrame:RegisterEvent("BAG_UPDATE")
                -- Re-run on vendor close: a purchase's BAG_UPDATE_DELAYED fires
                -- while opens are suppressed, so bought containers would never open.
                containerFrame:RegisterEvent("MERCHANT_CLOSED")
                -- MailOpen() is read at every entry point so the pause needs no event;
                -- MAIL_CLOSED no longer fires on retail (kept for older clients) -- interaction-manager HIDE drives resume.
                containerFrame:RegisterEvent("MAIL_CLOSED")
                containerFrame:RegisterEvent("BANKFRAME_CLOSED")
                if C_PlayerInteractionManager then
                    containerFrame:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
                end
                -- Loot window tracking (see _lootOpen).
                containerFrame:RegisterEvent("LOOT_OPENED")
                containerFrame:RegisterEvent("LOOT_CLOSED")
                if EllesmereUIDB.autoOpenContainersHoldCappedArtisanPayouts == true
                    and C_CurrencyInfo and C_CurrencyInfo.PlayerHasMaxQuantity then
                    containerFrame:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
                else
                    containerFrame:UnregisterEvent("CURRENCY_DISPLAY_UPDATE")
                end
                -- Resume opens deferred while casting, else the deferral stalls until the next bag update.
                containerFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
                containerFrame:RegisterUnitEvent("UNIT_SPELLCAST_STOP", "player")
                containerFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
                if not _cacheBuilt then
                    _scanBag = BACKPACK_CONTAINER
                    _scanSlot = 1
                    scanFrame:Show()
                elseif RequestScan then
                    RequestScan()
                end
            else
                containerFrame:UnregisterEvent("BAG_UPDATE_DELAYED")
                containerFrame:UnregisterEvent("BAG_UPDATE")
                containerFrame:UnregisterEvent("MERCHANT_CLOSED")
                containerFrame:UnregisterEvent("MAIL_CLOSED")
                containerFrame:UnregisterEvent("BANKFRAME_CLOSED")
                if C_PlayerInteractionManager then
                    containerFrame:UnregisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
                end
                containerFrame:UnregisterEvent("LOOT_OPENED")
                containerFrame:UnregisterEvent("LOOT_CLOSED")
                containerFrame:UnregisterEvent("CURRENCY_DISPLAY_UPDATE")
                containerFrame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
                containerFrame:UnregisterEvent("UNIT_SPELLCAST_STOP")
                containerFrame:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
                _lootOpen = false
                _pendingOpen = nil
                _lootSource = nil
                -- Clears single-flight state so a mid-cycle disable can't strand
                -- _openBusy; the generation bump kills in-flight timers so a quick re-enable can't resurrect the old chain.
                _openBusy = false
                _scanScheduled = false
                _missedScan = false
                _cycleGen = _cycleGen + 1
                scanFrame:Hide()
            end
        end

        -- Initial kick 2s after login (bags need a moment to settle)
        C_Timer.After(2, function()
            if IsEnabled() then EllesmereUI._applyAutoOpenContainers() end
        end)
        -- skipMerchantGate: MERCHANT_CLOSED's re-run fires before MerchantFrame
        -- finishes hiding, so its entry check would misread "merchant open" and bail;
        -- that run skips only THIS gate -- safety comes from the 0.15s pre-open delay plus the per-step MerchantOpen() re-check.
        --
        -- Single-flight open cycle: build the candidate list, open one container at a
        -- time, re-scan once IF anything progressed when exhausted (subsumes nested
        -- containers and lingering payout containers, no second concurrent chain).
        -- _openBusy guards the whole cycle. UseContainerItem silently CANCELS the
        -- player's cast (engine treats it as interrupting), eating mounts/ports/hardcasts
        -- with no error -- a cast is transient, so defer rather than blacklist: the spellcast events above resume the cycle.
        local function PlayerIsCasting()
            return (UnitCastingInfo and UnitCastingInfo("player") ~= nil)
                or (UnitChannelInfo and UnitChannelInfo("player") ~= nil)
        end

        -- skipMailGate: MAIL_CLOSED/interaction-manager hide already settle 0.5s
        -- below, so MailOpen() is reliably false by then -- belt and suspenders, not load-bearing like skipMerchantGate.
        ScanAndOpen = function(skipMerchantGate, skipMailGate, skipBankGate)
            if not _cacheBuilt then return end
            if not IsEnabled() then return end
            if InCombatLockdown() then return end
            if not skipMerchantGate and MerchantOpen() then return end
            if not skipMailGate and MailOpen() then return end
            if not skipBankGate and BankOpen() then return end
            if PlayerIsCasting() then _missedScan = true; return end
            -- Loot window up: LOOT_CLOSED restarts once the payout container leaves the bag.
            if _lootOpen then return end
            -- A running cycle's finish() re-scan picks up this trigger.
            if _openBusy then return end

            local toOpen = {}
            for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local info = C_Container.GetContainerItemInfo(bag, slot)
                    if info and info.itemID then
                        -- Only tooltip-check uncached items (new loot)
                        if _openableCache[info.itemID] == nil then
                            IsOpenableByID(info.itemID, bag, slot)
                        end
                        -- An excluded warbound container stays off the list, so one kept in the
                        -- bags starts no cycle on every bag update (step() still re-checks).
                        if _openableCache[info.itemID] and not _failedItems[info.itemID]
                            and not IsWarboundExcluded(bag, slot) then
                            toOpen[#toOpen + 1] = { bag = bag, slot = slot }
                        end
                    end
                end
            end
            if #toOpen == 0 then return end

            _openBusy = true
            _cycleGen = _cycleGen + 1
            local myGen = _cycleGen
            local madeProgress = false
            AODbg(("cycle start: %d candidate(s)"):format(#toOpen))

            -- Only place _openBusy is cleared; every step() exit routes here so it
            -- can't leak (freezes auto-open until reload). A stale generation must NOT clear it -- belongs to the new cycle.
            local function finish()
                if myGen ~= _cycleGen then return end
                _openBusy = false
                if (madeProgress or _missedScan) and IsEnabled()
                    and not InCombatLockdown()
                    and not MerchantOpen() and not MailOpen() and not BankOpen() and not _lootOpen then
                    _missedScan = false
                    C_Timer.After(0.3, function() ScanAndOpen(false, false, false) end)
                end
            end

            local PaceNext  -- forward-declared: assigned after step, below
            local function step(idx)
                if myGen ~= _cycleGen then return end
                if idx > #toOpen then return finish() end
                if not IsEnabled() or InCombatLockdown() or MerchantOpen() or MailOpen() or BankOpen() then return finish() end
                -- Re-checked per step: the cycle paces itself across seconds of timers, so a cast can start long after the entry gate passed.
                if PlayerIsCasting() then _missedScan = true; return finish() end
                -- Loot window opened mid-cycle: stop; LOOT_CLOSED restarts cleanly.
                if _lootOpen then return finish() end
                local item = toOpen[idx]
                local key = SlotKey(item.bag, item.slot)
                local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
                -- Never act on a slot mid-action (_openInProgress, or Blizzard's isLocked): reusing a still-resolving container strands it.
                if info and info.itemID and not info.isLocked and not _openInProgress[key] then
                    if IsWarboundExcluded(item.bag, item.slot)
                        or ShouldHoldCappedArtisanPayout(info.itemID) then
                        return step(idx + 1)
                    end
                    if _openableCache[info.itemID] and not _failedItems[info.itemID] then
                        local prevID = info.itemID
                        local prevCount = info.stackCount or 1
                        _openInProgress[key] = true
                        _pendingOpen = { bag = item.bag, slot = item.slot,
                            itemID = prevID, count = prevCount }
                        AODbg(("open bag=%d slot=%d item=%d"):format(
                            item.bag, item.slot, prevID))
                        C_Container.UseContainerItem(item.bag, item.slot)
                        C_Timer.After(0.5, function()
                            -- Always release the slot flag; a stale-generation chain
                            -- stops here since its verdict would race the cycle that replaced it.
                            _openInProgress[key] = nil
                            -- No loot window claimed this open by now: drop the attribution so an unrelated later window can't inherit it.
                            if _pendingOpen and _pendingOpen.bag == item.bag
                                and _pendingOpen.slot == item.slot then
                                _pendingOpen = nil
                            end
                            if myGen ~= _cycleGen then return end
                            local after = C_Container.GetContainerItemInfo(item.bag, item.slot)
                            local progressed = (not after) or after.itemID ~= prevID
                                or (after.stackCount or 1) < prevCount
                            if progressed then
                                madeProgress = true
                            elseif after and after.itemID == prevID and not after.isLocked
                                and not _lootOpen then
                                -- Unchanged, unlocked, no loot window => genuine failure.
                                -- A still-locked slot is just slow, so it's left uncached for a later retry.
                                _failedItems[prevID] = true
                                AODbg("genuine fail, item=" .. prevID)
                            end
                            -- A real open resolved: pace before advancing. Non-actionable skips above advance unpaced.
                            PaceNext(idx + 1)
                        end)
                        return
                    end
                end
                C_Timer.After(0.1, function() step(idx + 1) end)
            end

            -- Paces the step AFTER a real open resolves: if something else just touched
            -- the bags (e.g. Blizzard's item delivery), let it settle first. Mailbox is covered separately (pause while open, settle after close).
            PaceNext = function(idx)
                if myGen ~= _cycleGen then return end
                local extra, why = 0, nil
                if GetTime() - _lastBagChurn < CHURN_SETTLE_WINDOW then
                    extra, why = CHURN_SETTLE_DELAY, "churn"
                end
                if extra > 0 then
                    AODbg(("pacing +%.1fs (%s)"):format(extra, why))
                    C_Timer.After(extra, function() step(idx) end)
                else
                    step(idx)
                end
            end

            C_Timer.After(0.15, function() step(1) end)
        end

        -- Coalesce a burst of BAG_UPDATE_DELAYED (a single open fires several) into one next-frame scan; skips while a cycle is in flight.
        RequestScan = function()
            -- Dropped mid-cycle: remembered so finish() re-scans even with no progress.
            if _openBusy then _missedScan = true; return end
            if _scanScheduled then return end
            _scanScheduled = true
            C_Timer.After(0, function()
                _scanScheduled = false
                ScanAndOpen(false)
            end)
        end

        containerFrame:SetScript("OnEvent", function(_, event, interactionType)
            if event == "BAG_UPDATE" then
                _lastBagChurn = GetTime()
                return
            end
            if event == "LOOT_OPENED" then
                _lootOpen = true
                -- Claim the window for the container just used, so LOOT_CLOSED knows which slot to re-examine.
                _lootSource = _pendingOpen
                _pendingOpen = nil
                return
            end
            if event == "LOOT_CLOSED" then
                _lootOpen = false
                -- Delay lets the looted container leave the bag before the re-scan.
                C_Timer.After(0.5, function()
                    -- Verdict on the container that spawned this window: still there with
                    -- an un-decremented count means it couldn't be looted (bags full/unique
                    -- cap) -- skip it BEFORE re-scan or it loops forever; a locked slot (in-flight) gets no verdict.
                    local src = _lootSource
                    _lootSource = nil
                    if src then
                        local now = C_Container.GetContainerItemInfo(src.bag, src.slot)
                        if now and now.itemID == src.itemID and not now.isLocked
                            and (now.stackCount or 1) >= src.count then
                            _failedItems[src.itemID] = true
                        end
                    end
                    ScanAndOpen(false)
                end)
                return
            end
            if event == "BAG_UPDATE_DELAYED" then
                RequestScan()
                return
            end
            if event == "CURRENCY_DISPLAY_UPDATE" then
                if not ShouldHoldCappedArtisanPayout(ARTISAN_PAYOUT_ITEM_ID) then
                    RequestScan()
                end
                return
            end
            if event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_STOP"
                or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
                -- Resume only when the casting gate actually deferred work -- these fire on every instant cast too, and walking bags each time would be constant overhead.
                if _missedScan and not _openBusy then
                    _missedScan = false
                    C_Timer.After(0.1, function() ScanAndOpen(false, false) end)
                end
                return
            end
            if event == "BANKFRAME_CLOSED" then
                -- Legacy path like MAIL_CLOSED below; the interaction-manager
                -- HIDE below is the live driver on retail.
                C_Timer.After(0.5, function() ScanAndOpen(false, false, true) end)
                return
            end
            if event == "MAIL_CLOSED" then
                -- Legacy, doesn't fire on retail (kept for older clients).
                C_Timer.After(0.5, function() ScanAndOpen(false, true, false) end)
                return
            end
            if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
                if interactionType == Enum.PlayerInteractionType.MailInfo then
                    -- The event that actually fires on retail; mail's own delivery can still unlock slots just after close, so settle first like LOOT_CLOSED.
                    C_Timer.After(0.5, function() ScanAndOpen(false, true, false) end)
                elseif interactionType == Enum.PlayerInteractionType.Banker
                    or interactionType == Enum.PlayerInteractionType.CharacterBanker
                    or interactionType == Enum.PlayerInteractionType.AccountBanker then
                    -- AccountBanker: the warband bank signals its own type, and
                    -- BankOpen() gates both (same BankFrame).
                    C_Timer.After(0.5, function() ScanAndOpen(false, false, true) end)
                end
                return
            end
            -- MERCHANT_CLOSED: interaction's over but the frame may not have hidden yet, so skip the entry gate instead of a timer.
            ScanAndOpen(event == "MERCHANT_CLOSED")
        end)
    end

    ---------------------------------------------------------------------------
    --  Hide Screenshot Status
    ---------------------------------------------------------------------------
    do
        local hooked = false

        local function HideActionStatus()
            local actionStatus = _G.ActionStatus
            if actionStatus then
                actionStatus:Hide()
            end
        end

        local function ApplyScreenshotStatus()
            -- ActionStatus is lazy-created by Blizzard on the first screenshot
            -- event; ssFrame below hides it right after Blizzard shows it.
        end

        EllesmereUI._applyScreenshotStatus = ApplyScreenshotStatus

        local ssFrame = CreateFrame("Frame")
        ssFrame:RegisterEvent("SCREENSHOT_SUCCEEDED")
        ssFrame:RegisterEvent("SCREENSHOT_FAILED")
        ssFrame:SetScript("OnEvent", function()
            if not EllesmereUIDB or EllesmereUIDB.hideScreenshotStatus ~= false then
                -- Hide on next frame so Blizzard's handler runs first
                C_Timer.After(0, HideActionStatus)
            end
        end)
    end

    ---------------------------------------------------------------------------
    --  Train All Button
    ---------------------------------------------------------------------------
    do
        local trainBtn = nil
        local hooked = false

        local function FreeProfessionSlots()
            if not GetProfessions then return 2 end
            local a, b = GetProfessions()
            return 2 - (a and 1 or 0) - (b and 1 or 0)
        end

        -- Purchasable given current funds/slots? Returns ok, cost, takesProfSlot.
        local function SkillIsAffordable(i, wallet, freeSlots)
            if not GetTrainerServiceInfo or not GetTrainerServiceCost then return false, 0, false end
            local _, kind = GetTrainerServiceInfo(i)
            if kind ~= "available" then return false, 0, false end
            local cost, takesProfSlot = GetTrainerServiceCost(i)
            cost = cost or 0
            if cost > wallet then return false, 0, false end
            if takesProfSlot and freeSlots <= 0 then return false, 0, false end
            return true, cost, takesProfSlot
        end

        local function TrainableSummary()
            if not GetNumTrainerServices then return 0, 0 end
            local n, gold = 0, 0
            local wallet = GetMoney and GetMoney() or 0
            local slots  = FreeProfessionSlots()
            for i = 1, GetNumTrainerServices() do
                local ok, cost = SkillIsAffordable(i, wallet, slots)
                if ok then n = n + 1; gold = gold + cost end
            end
            return n, gold
        end

        -- Forever pet trainer (Beast Training): purchase is protected for addons.
        local function IsPetTrainer()
            return C_Trainer and C_Trainer.GetTrainerType and Enum.TrainerType
                and C_Trainer.GetTrainerType() == Enum.TrainerType.Pet
        end

        local function RefreshButton()
            if not trainBtn then return end
            if not (EllesmereUIDB and EllesmereUIDB.trainAllButton) or IsPetTrainer() then
                trainBtn:Hide(); return
            end
            local n = TrainableSummary()
            trainBtn:SetEnabled(n > 0)
            trainBtn:Show()
        end

        local function SpawnButton()
            if not (EllesmereUIDB and EllesmereUIDB.trainAllButton) then return end
            if not ClassTrainerFrame or not ClassTrainerTrainButton then return end
            if trainBtn then trainBtn:Show(); RefreshButton(); return end

            trainBtn = CreateFrame("Button", "EUI_TrainAllButton", ClassTrainerFrame, "MagicButtonTemplate")
            trainBtn:SetText("Train All")
            trainBtn:SetHeight(ClassTrainerTrainButton:GetHeight() or 22)
            trainBtn:SetWidth(80)
            trainBtn:SetPoint("RIGHT", ClassTrainerTrainButton, "LEFT", -2, 0)

            trainBtn:SetScript("OnClick", function()
                if IsPetTrainer() then return end
                local wallet = GetMoney and GetMoney() or 0
                local slots  = FreeProfessionSlots()
                -- Descending: a purchase reindexes the list, so only already-
                -- visited (higher) indices shift and no skill is skipped.
                for i = GetNumTrainerServices(), 1, -1 do
                    local ok, cost, takesProfSlot = SkillIsAffordable(i, wallet, slots)
                    if ok then
                        BuyTrainerService(i)
                        wallet = wallet - cost
                        if takesProfSlot then slots = slots - 1 end
                    end
                end
            end)

            trainBtn:SetScript("OnEnter", function(self)
                local n, gold = TrainableSummary()
                if n <= 0 then return end
                local goldStr = EllesmereUI.CoinString(gold)
                local msg = (n == 1)
                    and EllesmereUI.Lf("Learn %1$d skill for %2$s", n, goldStr)
                    or  EllesmereUI.Lf("Learn %1$d skills for %2$s", n, goldStr)
                EllesmereUI.ShowWidgetTooltip(self, msg)
            end)
            trainBtn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            if not hooked then
                hooksecurefunc("ClassTrainerFrame_Update", RefreshButton)
                hooked = true
            end
            RefreshButton()
        end

        local function ApplyTrainAllButton()
            if EllesmereUIDB and EllesmereUIDB.trainAllButton then
                EventUtil.ContinueOnAddOnLoaded("Blizzard_TrainerUI", SpawnButton)
            elseif trainBtn then
                trainBtn:Hide()
            end
        end

        EllesmereUI._applyTrainAllButton = ApplyTrainAllButton

        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_LOGIN")
        f:RegisterEvent("ADDON_LOADED")
        f:SetScript("OnEvent", function(self, event, addonName)
            if event == "PLAYER_LOGIN" then
                self:UnregisterEvent("PLAYER_LOGIN")
                ApplyTrainAllButton()
            elseif event == "ADDON_LOADED" and addonName == "Blizzard_TrainerUI" then
                self:UnregisterEvent("ADDON_LOADED")
                ApplyTrainAllButton()
            end
        end)
    end

    ---------------------------------------------------------------------------
    --  AH Current Expansion Only (not on WoW Forever: the block, its event and
    --  its options row do not exist there)
    ---------------------------------------------------------------------------
    if not EllesmereUI.IS_FOREVER then
        local ahFrame = CreateFrame("Frame")
        ahFrame:RegisterEvent("AUCTION_HOUSE_SHOW")
        ahFrame:SetScript("OnEvent", function()
            if not (EllesmereUIDB and EllesmereUIDB.ahCurrentExpansion) then return end
            if not AuctionHouseFrame or not AuctionHouseFrame.SearchBar then return end
            C_Timer.After(0, function()
                local fb = AuctionHouseFrame.SearchBar.FilterButton
                if not fb or not fb.GetFilters or not fb.ToggleFilter then return end
                if not (Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.CurrentExpansionOnly) then return end
                local filterEnum = Enum.AuctionHouseFilter.CurrentExpansionOnly
                local filters = fb:GetFilters()
                -- The filter state is Blizzard's per-character saved table,
                -- reached only through the button's accessors (the button
                -- carries no filters field of its own). ToggleFilter flips the
                -- entry for the next query; toggling an already-set filter
                -- would switch it off, hence the read first.
                if not (filters and filters[filterEnum]) then
                    fb:ToggleFilter(filterEnum)
                end
                if AuctionHouseFrame.SearchBar.UpdateClearFiltersButton then
                    AuctionHouseFrame.SearchBar:UpdateClearFiltersButton()
                end
            end)
        end)
        -- Uninstall EUI: while the option is on, this character's filter is ours, so it
        -- goes back off (Blizzard's default). Its saved table only exists once Blizzard's
        -- Auction House UI has loaded.
        EllesmereUI.OnUninstall(function()
            if not (EllesmereUIDB and EllesmereUIDB.ahCurrentExpansion) then return end
            local filterEnum = Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.CurrentExpansionOnly
            if not filterEnum then return end
            if not C_AddOns.IsAddOnLoaded("Blizzard_AuctionHouseUI") then
                C_AddOns.LoadAddOn("Blizzard_AuctionHouseUI")
            end
            local fb = AuctionHouseFrame and AuctionHouseFrame.SearchBar and AuctionHouseFrame.SearchBar.FilterButton
            local filters = fb and fb.GetFilters and fb:GetFilters()
            if filters and filters[filterEnum] then fb:ToggleFilter(filterEnum) end
        end)
    end

    ---------------------------------------------------------------------------
    --  Auto Sell Junk + Auto Repair
    ---------------------------------------------------------------------------
    -- Coin icons (opt-in via the Auto Repair cog) use the game's localized coin
    -- textures; default short text builds "12o 34a" from localized suffixes
    -- (L translates g/s -> o/a in frFR; copper "c" is untranslated).
    local function RepairCostString(cost)
        if EllesmereUIDB and EllesmereUIDB.repairCoinIcons then
            return EllesmereUI.CoinString(cost)
        end
        local g = floor(cost / 10000)
        local s = floor((cost % 10000) / 100)
        local c = cost % 100
        local out = ""
        if g > 0 then out = g .. EllesmereUI.L("g") end
        if s > 0 then out = out .. (out ~= "" and " " or "") .. s .. EllesmereUI.L("s") end
        if c > 0 then out = out .. (out ~= "" and " " or "") .. c .. EllesmereUI.L("c") end
        if out == "" then out = "0" .. EllesmereUI.L("c") end
        return out
    end

    -- Junk sweep. SellAllJunkItems() is fire-and-forget: the server drops sell
    -- requests past its rate limit, and uncached item data at MERCHANT_SHOW is
    -- skipped, so one call routinely strands grays -- re-count after each pass and
    -- fire again while still falling. Gated on MERCHANT_SHOW/CLOSED, not
    -- MerchantFrame:IsShown(): the interaction (not the frame) allows selling, and the frame may not be shown yet at MERCHANT_SHOW.
    local merchantOpen = false
    local SellJunk, StopJunkSweep
    do
        -- Self-rescheduling timer, not a ticker: a fixed retry cadence against the
        -- same limiter that ate the pass just gets eaten again, so the delay backs off instead.
        local BASE_DELAY  = 0.4
        local MAX_DELAY   = 1.6
        local MAX_PASSES  = 12
        local MAX_STALLS  = 3
        local pending, passes, lastCount, stalls, warned, delay

        -- A bag the player left out of junk selling (Blizzard's bag menu)
        -- keeps its greys: SellAllJunkItems passes it by, so nothing counts there.
        local function SaleOff(bag)
            if bag == BACKPACK_CONTAINER then return C_Container.GetBackpackSellJunkDisabled() end
            return C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.ExcludeJunkSell)
        end

        local function CountJunk()
            local junk, unknown = 0, 0
            for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
                for slot = 1, SaleOff(bag) and 0 or C_Container.GetContainerNumSlots(bag) do
                    local info = C_Container.GetContainerItemInfo(bag, slot)
                    if info and info.itemID then
                        if info.quality == nil then
                            unknown = unknown + 1
                        elseif info.quality == Enum.ItemQuality.Poor and not info.hasNoValue then
                            junk = junk + 1
                        end
                    end
                end
            end
            return junk, unknown
        end

        StopJunkSweep = function()
            if pending then pending:Cancel(); pending = nil end
        end

        local Pass
        local function Schedule()
            pending = C_Timer.NewTimer(delay, Pass)
        end

        -- Verify-and-report, no selling: the pass-cap exit's sell is still in flight, so only a re-count after the server answers says what stranded.
        local function Report()
            pending = nil
            if not merchantOpen then return end
            local left = CountJunk()
            if left > 0 and not warned then
                warned = true
                EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " ..
                    EllesmereUI.Lf("%d junk item(s) could not be sold.", left))
            end
        end

        Pass = function()
            pending = nil
            if not merchantOpen then return end
            if EllesmereUIDB and EllesmereUIDB.autoSellJunk == false then return end

            local junk, unknown = CountJunk()
            if junk == 0 and unknown == 0 then return end

            passes = passes + 1
            if junk > lastCount then
                -- Count ROSE: uncached slots resolved into newly visible junk --
                -- discovery, not a stall (the case this sweep exists for).
                stalls, delay = 0, BASE_DELAY
            elseif junk == lastCount then
                -- Nothing shifted: either unsellable (refundable purchases open a
                -- confirm popup) or the limiter dropped the request -- indistinguishable, so back off before giving up.
                stalls = stalls + 1
                delay = math.min(delay * 2, MAX_DELAY)
                if stalls >= MAX_STALLS then
                    if junk > 0 and not warned then
                        warned = true
                        EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " ..
                            EllesmereUI.Lf("%d junk item(s) could not be sold.", junk))
                    end
                    return
                end
            else
                stalls, delay = 0, BASE_DELAY
            end

            lastCount = junk
            -- Only round-trip when there's something to sell; junk-free is just waiting on item data to cache.
            if junk > 0 then C_MerchantFrame.SellAllJunkItems() end
            if passes >= MAX_PASSES then
                -- Cap hit while still moving; bailing silently is the exact failure this sweep fixes, so hand off one verification pass.
                pending = C_Timer.NewTimer(delay, Report)
                return
            end
            Schedule()
        end

        SellJunk = function()
            -- Bags' Junk Marker on: sell what it calls junk (marked items, and
            -- greys not filed in another category) instead of every grey. The
            -- merchant is vouched for only while it is open: a sweep the repair
            -- watch held back can run after it closed.
            local bags, cats = _G.EUI_Bags, _G.EUI_CategoryManager
            if bags and bags.SellJunk and cats and cats:IsJunkMarkerEnabled() then
                return bags:SellJunk(merchantOpen)
            end
            -- Bags' protected and pinned items: Blizzard's sweep would sell
            -- one that is grey, so Bags sells the other greys one by one.
            if bags and bags.HasProtectedJunk and bags:HasProtectedJunk() then
                return bags:SellJunk(merchantOpen, true)
            end
            if not (C_MerchantFrame and C_MerchantFrame.SellAllJunkItems) then return end
            StopJunkSweep()
            passes, lastCount, stalls, warned = 0, math.huge, 0, false
            delay = BASE_DELAY
            -- Pass reschedules itself only when there's more to do, so a no-gray visit costs one bag scan and arms no timer.
            Pass()
        end
    end

    -- Auto-repair result watcher. RepairAllItems(true) never fails for lack of guild
    -- funds -- the server pays what the allowance covers and silently charges the
    -- player the rest, so success alone doesn't say who paid. GetGuildBankMoney()
    -- (GuildRepairFunds) reads 0 until a guild bank opens this session, so it's a
    -- ceiling only. Share is deduced from the player's ledger (outgoing sums only),
    -- immune to an incoming credit except one sharing the SAME PLAYER_MONEY event (nets off) -- hence the caller holds the junk sweep until the debit lands.
    local repairWatcher, repairWatchLast, repairWatchOut
    local repairWatchGen = 0
    local repairWatchSweep  -- junk sweep on hold; see ReleaseJunkSweep

    -- Mirrors Blizzard's guild-repair tooltip: today's remaining allowance, bounded by balance; -1 means an unlimited rank.
    local function GuildRepairFunds()
        local allowance = GetGuildBankWithdrawMoney()
        local balance = GetGuildBankMoney()
        if allowance < 0 or allowance > balance then return balance end
        return allowance
    end

    -- Total, then guild's share; spelled out only on a split bill since a wholly guild-funded one is unambiguous from the suffix alone.
    local function ReportRepairOutcome(guildPart, ownPart)
        local line = EllesmereUI.Lf("Repaired all items for %s", RepairCostString(guildPart + ownPart))
        if guildPart > 0 then
            line = line .. EllesmereUI.L(" (guild bank)")
            if ownPart > 0 then line = line .. " " .. RepairCostString(guildPart) end
        end
        EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " .. line)
    end

    local function ReportRepairBroke()
        local cc = EllesmereUI.COLOR_CODES
        EllesmereUI.Print(cc.BRAND .. "EllesmereUI:|r " .. cc.ERROR .. EllesmereUI.L("Not enough gold to repair.") .. "|r")
    end

    -- Releases the held-back junk sweep. Idempotent: debit or settle timer, whichever arrives first, starts it.
    local function ReleaseJunkSweep()
        local sweep = repairWatchSweep
        repairWatchSweep = nil
        if sweep then sweep() end
    end

    -- A remainder can outlive the watch, so it gets its own waiter instead of a
    -- verdict at the half-second mark: the held-back junk sweep often pays the rest,
    -- its first sale barely landed by then. Ends on enough gold, merchant close, or deadline (only then is broke declared).
    local TOPUP_WINDOW = 8  -- outlasts a full junk sweep (12 passes backing off to 1.6s)
    local repairTopUp, repairTopUpGen = nil, 0

    local function CancelRepairTopUp()
        repairTopUpGen = repairTopUpGen + 1
        if repairTopUp then
            repairTopUp:UnregisterAllEvents()
            repairTopUp:SetScript("OnEvent", nil)
        end
    end

    local function StartRepairTopUp(remainCost)
        CancelRepairTopUp()
        if not repairTopUp then
            repairTopUp = CreateFrame("Frame", "EUI_RepairTopUp", UIParent)
        end
        local gen = repairTopUpGen
        local settled = false

        local function Finish(afford)
            settled = true
            CancelRepairTopUp()
            -- Giving up isn't the same as being broke: gold still in pocket is nobody's fault.
            if not afford then
                if GetMoney() < remainCost then ReportRepairBroke() end
                return
            end
            -- Re-read: seconds have passed, player may have repaired by hand, so the armed figure can't be trusted.
            local nowCost, stillNeed = GetRepairAllCost()
            if not (stillNeed and nowCost > 0) then return end
            RepairAllItems(false)
            ReportRepairOutcome(0, nowCost)
        end

        local function Poll(_, event)
            if settled or gen ~= repairTopUpGen then return end
            -- MERCHANT_CLOSED rather than merchantOpen: two frames listening for
            -- the same event have no defined order, so the flag may not be down yet
            if event == "MERCHANT_CLOSED" or not CanMerchantRepair() then return Finish(false) end
            if GetMoney() >= remainCost then return Finish(true) end
        end

        Poll()
        if settled then return end
        repairTopUp:SetScript("OnEvent", Poll)
        repairTopUp:RegisterEvent("PLAYER_MONEY")
        repairTopUp:RegisterEvent("MERCHANT_CLOSED")
        C_Timer.After(TOPUP_WINDOW, function()
            if settled or gen ~= repairTopUpGen then return end
            Finish(false)
        end)
    end

    local function OnRepairWatchEvent()  -- PLAYER_MONEY: accumulate only, never decide
        local now = GetMoney()
        local spent = repairWatchLast - now
        if spent > 0 then
            repairWatchOut = repairWatchOut + spent
            -- The debit is booked, so nothing later can net against it; holding
            -- the sweep longer only risks losing the sale on a visit that ends within the window.
            ReleaseJunkSweep()
        end
        repairWatchLast = now
    end

    -- One timer settles everything: resolving early on a big-enough deduction would
    -- misread an unrelated purchase as paying the whole bill, and MERCHANT_CLOSED
    -- could fire before an in-flight deduction lands. sweep is the junk sweep this
    -- watch holds back, released on the debit or here at the latest; a watch
    -- superseded by a new merchant never gets this far, which is correct (that merchant holds its own).
    local function StartRepairWatch(cost, moneyBefore, guildFunds, sweep)
        if not repairWatcher then
            repairWatcher = CreateFrame("Frame", "EUI_RepairWatcher", UIParent)
            repairWatcher:SetScript("OnEvent", OnRepairWatchEvent)
        end

        -- The bump IS the cancellation: a timeout still pending from a previous merchant sees a stale gen and dies.
        repairWatchGen = repairWatchGen + 1
        repairWatchLast = moneyBefore
        repairWatchOut = 0
        repairWatchSweep = sweep
        CancelRepairTopUp()  -- a remainder from the last merchant is no longer payable
        repairWatcher:RegisterEvent("PLAYER_MONEY")

        local gen = repairWatchGen
        C_Timer.After(0.5, function()
            if gen ~= repairWatchGen then return end
            repairWatcher:UnregisterAllEvents()
            local remainCost, stillNeed = GetRepairAllCost()
            if not (stillNeed and remainCost > 0) then remainCost = 0 end

            local own = repairWatchOut
            local paid = cost - remainCost
            if own > paid then own = paid end
            local guildPart = paid - own

            -- Backstop for a credit sharing an event with the debit: pre-repair
            -- funds cap the deduced share. Weak alone (unread/empty bank reads 0 --
            -- exactly the guild-is-broke case), so it only ever tightens, never decides.
            if guildFunds > 0 and guildPart > guildFunds then
                guildPart = guildFunds
                own = paid - guildPart
            end

            if paid > 0 then ReportRepairOutcome(guildPart, own) end

            -- Release before handing the remainder over: funds can run dry mid-bill and the sweep's income is what the top-up waits for.
            ReleaseJunkSweep()
            if remainCost > 0 then StartRepairTopUp(remainCost) end
        end)
    end

    local merchantFrame = CreateFrame("Frame", "EUI_MerchantHandler", UIParent)
    merchantFrame:RegisterEvent("MERCHANT_SHOW")
    merchantFrame:RegisterEvent("MERCHANT_CLOSED")
    merchantFrame:SetScript("OnEvent", function(_, event)
        if event == "MERCHANT_CLOSED" then
            merchantOpen = false
            return StopJunkSweep()
        end
        merchantOpen = true
        if not EllesmereUIDB then return end

        local sweep = (EllesmereUIDB.autoSellJunk ~= false) and SellJunk or nil

        -- Auto repair goes first; on the guild path the junk sweep is handed to
        -- the watcher instead of started here, since sale income sharing a
        -- PLAYER_MONEY event with the debit would net against it and credit the
        -- whole bill to the guild bank. Held back only until the debit lands.
        if EllesmereUIDB.autoRepair ~= false and CanMerchantRepair() then
            local cost, canRepair = GetRepairAllCost()
            if canRepair and cost > 0 then
                -- No affordability test on purpose: Blizzard's own button just calls
                -- RepairAllItems(true) and lets the server split the bill -- gating on "guild covers it all" would bill the player the lot.
                local useGuild = (EllesmereUIDB.autoRepairGuild ~= false)
                    and IsInGuild()
                    and CanGuildBankRepair()

                if not useGuild and GetMoney() < cost then
                    ReportRepairBroke()  -- nothing was spent, so nothing to watch
                elseif useGuild then
                    -- Both readings must predate the repair; only matter when the guild bank is in play.
                    local moneyBefore, guildFunds = GetMoney(), GuildRepairFunds()
                    RepairAllItems(true)
                    -- Reports once the real payer is known; the sweep rides along, let go the moment the ledger is safe.
                    StartRepairWatch(cost, moneyBefore, guildFunds, sweep)
                    return
                else
                    RepairAllItems(false)
                    ReportRepairOutcome(0, cost)  -- own gold: no ambiguity, report now
                end
            end
        end

        if sweep then sweep() end
    end)

    ---------------------------------------------------------------------------
    --  Quick Loot -- frame created lazily on first enable; its events
    --  register/unregister with the toggle so it applies live and costs zero when off.
    ---------------------------------------------------------------------------
    do
        local lootFrame
        local window = 0  -- counts loot windows: a slot queued for one is not taken from the next
        EllesmereUI._applyQuickLoot = function()
            if EllesmereUIDB and EllesmereUIDB.quickLoot then
                if not lootFrame then
                    lootFrame = CreateFrame("Frame")
                    lootFrame:SetScript("OnEvent", function(_, event)
                        if event == "LOOT_CLOSED" or IsShiftKeyDown() then
                            window = window + 1
                            return
                        end
                        -- Nothing to take: no slot empties, so the window would never close by itself.
                        if GetNumLootItems() == 0 then CloseLoot() return end
                        local mine = window
                        for i = 1, GetNumLootItems() do
                            local index = i
                            C_Timer.After(0.05 * index, function()
                                if window == mine then LootSlot(index) end
                            end)
                        end
                    end)
                end
                lootFrame:RegisterEvent("LOOT_READY")
                lootFrame:RegisterEvent("LOOT_CLOSED")
            elseif lootFrame then
                lootFrame:UnregisterAllEvents()
            end
        end
        EllesmereUI._applyQuickLoot()
    end

    ---------------------------------------------------------------------------
    --  Auto Select Single Gossip -- picks the only gossip option. Skipped when
    --  the NPC offers a quest or has one ready to turn in. GOSSIP_SHOW and
    --  GOSSIP_CLOSED are registered only while the toggle is on.
    ---------------------------------------------------------------------------
    do
        local gossipFrame
        -- Page and option pairs picked in this conversation (cleared when it
        -- ends): each is picked once, so two single-option pages that lead to
        -- each other cannot flip back and forth.
        local picked = {}

        local function OnGossipShow()
            local db = EllesmereUIDB
            if db.autoGossipShiftSkip ~= false and IsShiftKeyDown() then return end
            if db.autoGossipDisableInstance ~= false and IsInInstance() then return end

            local options = C_GossipInfo.GetOptions()
            if not options or #options ~= 1 then return end
            local option = options[1]
            -- A locked or unavailable option would only fail again.
            if option.status ~= Enum.GossipOptionStatus.Available then return end
            local key = (C_GossipInfo.GetText() or "") .. "\0" .. (option.gossipOptionID or option.name)
            if picked[key] then return end

            -- Trivial quests only stay ignorable if Quest Tracker auto-accept also ignores them.
            local qtDB = _G._EQT_DB
            local qt = qtDB and qtDB.profile and qtDB.profile.questTracker
            local ignoreTrivial = db.autoGossipIgnoreTrivial
                and not (qt and EllesmereUIQuestTracker.Cfg("enabled") ~= false and qt.autoAccept and not qt.autoAcceptIgnoreTrivial)
            for _, quest in ipairs(C_GossipInfo.GetAvailableQuests()) do
                if not (ignoreTrivial and quest.isTrivial) then return end
            end
            local active = C_GossipInfo.GetActiveQuests()
            for _, quest in ipairs(active) do
                if quest.isComplete then return end
            end

            -- Blizzard already auto-selects this case itself.
            if #active == 0 and C_GossipInfo.GetNumAvailableQuests() == 0
                and option.selectOptionWhenOnlyOption then return end

            picked[key] = true
            C_GossipInfo.SelectOptionByIndex(option.orderIndex)
        end

        local function OnGossipEvent(_, event)
            if event == "GOSSIP_CLOSED" then
                wipe(picked)
            else
                OnGossipShow()
            end
        end

        EllesmereUI._applyAutoGossip = function()
            if EllesmereUIDB and EllesmereUIDB.autoGossip then
                if not gossipFrame then
                    gossipFrame = CreateFrame("Frame")
                    gossipFrame:SetScript("OnEvent", OnGossipEvent)
                end
                gossipFrame:RegisterEvent("GOSSIP_SHOW")
                gossipFrame:RegisterEvent("GOSSIP_CLOSED")
            elseif gossipFrame then
                gossipFrame:UnregisterEvent("GOSSIP_SHOW")
                gossipFrame:UnregisterEvent("GOSSIP_CLOSED")
                wipe(picked)
            end
        end
        EllesmereUI._applyAutoGossip()
    end

    ---------------------------------------------------------------------------
    --  Auto-Fill Delete Confirmation
    ---------------------------------------------------------------------------
    do
        for i = 1, 4 do
            local popup = _G["StaticPopup" .. i]
            if popup then
                hooksecurefunc(popup, "Show", function(self)
                    if not self then return end
                    if self.which ~= "DELETE_GOOD_ITEM" and self.which ~= "DELETE_GOOD_QUEST_ITEM" then return end
                    if not (EllesmereUIDB and EllesmereUIDB.autoFillDelete) then return end
                    local editBox = self.editBox or (self.GetEditBox and self:GetEditBox())
                    if not editBox then return end
                    editBox:SetText(DELETE_ITEM_CONFIRM_STRING)
                    editBox:SetFocus()
                end)
            end
        end
    end

    ---------------------------------------------------------------------------
    --  Skip Cinematics
    ---------------------------------------------------------------------------
    do
        local cinHooked = false
        local autoSkipArmed = false

        -- CancelScene() is hardware-gated: blocked from an event handler but
        -- allowed while processing a key press, so auto skip arms a one-shot
        -- cancel the key hooks consume on the cutscene's first keypress.
        local function ConsumeArmedSkip()
            if not autoSkipArmed then return end
            if not (EllesmereUIDB and EllesmereUIDB.skipCinematicsAuto) then return end
            if not (CinematicFrame and CinematicFrame:IsShown()) then return end
            autoSkipArmed = false
            if CinematicFrame.isRealCinematic then
                StopCinematic()
            elseif CanCancelScene and CanCancelScene() then
                CancelScene()
            end
        end

        local function SetupCinematicHooks()
            if cinHooked then return end
            if not CinematicFrame or not CinematicFrame.HookScript then return end
            cinHooked = true

            CinematicFrame:HookScript("OnKeyDown", function(_, key)
                if not (EllesmereUIDB and EllesmereUIDB.skipCinematics) then return end
                if key == "ESCAPE" then
                    if CinematicFrame:IsShown() and CinematicFrame.closeDialog then
                        CinematicFrame.closeDialog:Hide()
                    end
                end
            end)

            CinematicFrame:HookScript("OnKeyUp", function(_, key)
                if not (EllesmereUIDB and EllesmereUIDB.skipCinematics) then return end
                if key == "SPACE" or key == "ESCAPE" or key == "ENTER" then
                    if CinematicFrame:IsShown() and CinematicFrame.closeDialog then
                        local confirmBtn = _G["CinematicFrameCloseDialogConfirmButton"]
                        if confirmBtn then confirmBtn:Click() end
                    end
                end
            end)

            if MovieFrame and MovieFrame.HookScript then
                MovieFrame:HookScript("OnKeyUp", function(_, key)
                    if not (EllesmereUIDB and EllesmereUIDB.skipCinematics) then return end
                    if key == "SPACE" or key == "ESCAPE" or key == "ENTER" then
                        -- Confirming shows UIParent again, which addon code may not do in
                        -- combat: there the dialog stays up for the player's own click.
                        if MovieFrame:IsShown() and MovieFrame.CloseDialog and MovieFrame.CloseDialog.Buttons and not InCombatLockdown() then
                            MovieFrame.CloseDialog.Buttons.ConfirmButton:Click()
                        end
                    end
                end)
            end

            CinematicFrame:HookScript("OnKeyDown", ConsumeArmedSkip)
        end

        local cinEventFrame = CreateFrame("Frame")
        cinEventFrame:RegisterEvent("CINEMATIC_START")
        cinEventFrame:RegisterEvent("CINEMATIC_STOP")
        cinEventFrame:RegisterEvent("PLAY_MOVIE")
        cinEventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        cinEventFrame:SetScript("OnEvent", function(self, event)
            if event == "PLAYER_ENTERING_WORLD" then
                self:UnregisterEvent("PLAYER_ENTERING_WORLD")
                SetupCinematicHooks()
                return
            end
            if event == "CINEMATIC_STOP" then
                autoSkipArmed = false
                return
            end
            if not (EllesmereUIDB and EllesmereUIDB.skipCinematicsAuto) then return end
            if event == "CINEMATIC_START" then
                -- Real cinematics can still be stopped from event context;
                -- scenes are left to the armed key-press cancel.
                autoSkipArmed = true
                if CinematicFrame and CinematicFrame.isRealCinematic then
                    StopCinematic()
                end
            elseif event == "PLAY_MOVIE" then
                if MovieFrame then MovieFrame:Hide() end
            end
        end)
    end

    ---------------------------------------------------------------------------
    --  Auto Insert Keystone (no keystones on WoW Forever: the block, its events
    --  and its options row do not exist there)
    ---------------------------------------------------------------------------
    if not EllesmereUI.IS_FOREVER then
        local function InsertKeystone()
            if EllesmereUIDB and EllesmereUIDB.autoInsertKeystone == false then return end
            if C_ChallengeMode.GetSlottedKeystoneInfo() then return end
            for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
                local slots = C_Container.GetContainerNumSlots(bag)
                for slot = 1, slots do
                    local link = C_Container.GetContainerItemLink(bag, slot)
                    if link and link:find("|Hkeystone:") then
                        C_Container.PickupContainerItem(bag, slot)
                        if CursorHasItem() then
                            C_ChallengeMode.SlotKeystone()
                        end
                        return
                    end
                end
            end
        end

        local ksFrame = CreateFrame("Frame")
        ksFrame:RegisterEvent("CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN")
        ksFrame:RegisterEvent("ADDON_LOADED")
        ksFrame:SetScript("OnEvent", function(self, event, arg1)
            if event == "CHALLENGE_MODE_KEYSTONE_RECEPTABLE_OPEN" then
                InsertKeystone()
            elseif event == "ADDON_LOADED" and arg1 == "Blizzard_ChallengesUI" then
                self:UnregisterEvent("ADDON_LOADED")
                if ChallengesKeystoneFrame then
                    ChallengesKeystoneFrame:HookScript("OnShow", InsertKeystone)
                end
            end
        end)

        if C_AddOns.IsAddOnLoaded("Blizzard_ChallengesUI") then
            if ChallengesKeystoneFrame then
                ChallengesKeystoneFrame:HookScript("OnShow", InsertKeystone)
            end
        end
    end

    ---------------------------------------------------------------------------
    --  Keystone Window Buttons: Ready Check and 10s Countdown (not on WoW Forever)
    ---------------------------------------------------------------------------
    if not EllesmereUI.IS_FOREVER then
        local KEYSTONE_COUNTDOWN = 10
        local holder
        local ksWaiter

        local function Wanted()
            return EllesmereUIDB and EllesmereUIDB.keystoneGroupButtons
        end

        -- Both actions need the group's leader or an assistant (the server
        -- refuses them otherwise, as Blizzard's raid manager gates them).
        local function RefreshButtons()
            local on = IsInGroup() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) or false
            holder.ready:SetEnabled(on)
            holder.countdown:SetEnabled(on)
        end

        local function WatchGroup(self, on)
            if on then
                self:RegisterEvent("GROUP_ROSTER_UPDATE")
                self:RegisterEvent("PARTY_LEADER_CHANGED")
            else
                self:UnregisterEvent("GROUP_ROSTER_UPDATE")
                self:UnregisterEvent("PARTY_LEADER_CHANGED")
            end
        end

        local function MakeButton(kf, text, onClick)
            local b = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
            b:SetHeight(kf.StartButton:GetHeight())
            b:SetText(text)
            b:SetScript("OnClick", onClick)
            if EllesmereUI._SkinKeystoneButton then EllesmereUI._SkinKeystoneButton(b) end
            return b
        end

        local function Build(kf)
            if holder or not (kf and kf.StartButton) then return end
            holder = CreateFrame("Frame", nil, kf)
            holder:SetAllPoints(kf)
            holder.ready = MakeButton(kf, EllesmereUI.L("Ready Check"), function() C_PartyInfo.DoReadyCheck() end)
            -- Raid Tools' pull: the boss mod's pull timer too, and in combat
            -- (no chat countdown then) a line saying so.
            holder.countdown = MakeButton(kf, EllesmereUI.L("Countdown"), function()
                ns.RT.StartPull(KEYSTONE_COUNTDOWN)
            end)
            -- One width for both, wide enough for the longer label; stacked in
            -- the window's bottom right corner, level with Activate.
            local w = math.max(100, math.ceil(math.max(holder.ready:GetTextWidth(), holder.countdown:GetTextWidth())) + 24)
            holder.ready:SetWidth(w)
            holder.countdown:SetWidth(w)
            holder.countdown:SetPoint("BOTTOMRIGHT", kf, "BOTTOMRIGHT", -16, 20)
            holder.ready:SetPoint("BOTTOM", holder.countdown, "TOP", 0, 4)
            holder:SetScript("OnShow", function(self)
                WatchGroup(self, true)
                RefreshButtons()
            end)
            holder:SetScript("OnHide", function(self) WatchGroup(self, false) end)
            holder:SetScript("OnEvent", RefreshButtons)
            if holder:IsVisible() then WatchGroup(holder, true) end
            RefreshButtons()
        end

        EllesmereUI._applyKeystoneGroupButtons = function()
            if not Wanted() then
                if holder then holder:Hide() end
                return
            end
            local kf = _G.ChallengesKeystoneFrame
            if kf then
                Build(kf)
                if holder then holder:Show() end
                return
            end
            if ksWaiter then return end
            ksWaiter = CreateFrame("Frame")
            ksWaiter:RegisterEvent("ADDON_LOADED")
            ksWaiter:SetScript("OnEvent", function(self, _, name)
                if name ~= "Blizzard_ChallengesUI" then return end
                self:UnregisterAllEvents()
                if Wanted() then EllesmereUI._applyKeystoneGroupButtons() end
            end)
        end

        if Wanted() then EllesmereUI._applyKeystoneGroupButtons() end
    end

    ---------------------------------------------------------------------------
    --  Quick Signup and Persistent Signup Note -- implemented in the parent
    --  (EllesmereUI_SignupHelpers.lua) so Group Finder shares them; the QoL
    --  toggles drive them via EllesmereUI._applyQuickSignup / _applyPersistSignupNote.
    ---------------------------------------------------------------------------

    ---------------------------------------------------------------------------
    --  Hide Blizzard Party / Raid Manager frame -- implemented in the parent
    --  (EllesmereUI_BlizzardParty.lua) so Raid Frames shares the same logic +
    --  saved setting; QoL toggle drives it via EllesmereUI._applyHideBlizzardPartyFrame.
    ---------------------------------------------------------------------------

    ---------------------------------------------------------------------------
    --  Hide Talking Head Frame (the NPC dialogue rectangle during quests/dungeons)
    --  and Talking Head Audio (its voice lines), each on its own; not on WoW
    --  Forever: the block, its hooks and its options rows do not exist there.
    --
    --  The frame stays shown but invisible: alpha 0 and no mouse on the frame
    --  itself and on its close button, its one mouse-enabled child. A Hide()
    --  from here would run the bottom managed column's layout under our taint,
    --  and would leave the line half-closed (the close fade never runs on a
    --  hidden frame), so Blizzard showed it again on its next pass. Shown, the
    --  line closes through Blizzard's own fade. Edit Mode still shows the frame.
    --  The 3D portrait model draws past its parents' alpha, so it is hidden
    --  itself while suppressed (Blizzard never shows or hides it) and shown
    --  again only if this block hid it.
    ---------------------------------------------------------------------------
    if not EllesmereUI.IS_FOREVER then
        local hooked, suppressed = false, false
        local frameMouse, closeMouse  -- mouse states found when suppression began
        local modelHidden = false     -- the portrait model was hidden here

        local function Wanted()
            local db = EllesmereUIDB
            return db and (db.hideTalkingHead or db.muteTalkingHead)
        end

        local function ApplyTalkingHead(thf)
            local close, model = thf.MainFrame.CloseButton, thf.MainFrame.Model
            if EllesmereUIDB and EllesmereUIDB.hideTalkingHead and not thf.isInEditMode then
                if not suppressed then
                    suppressed = true
                    frameMouse, closeMouse = thf:IsMouseEnabled(), close:IsMouseEnabled()
                    thf:EnableMouse(false)
                    close:EnableMouse(false)
                end
                if thf:GetAlpha() ~= 0 then thf:SetAlpha(0) end
                if model:IsShown() then
                    model:Hide()
                    modelHidden = true
                end
            elseif suppressed then
                suppressed = false
                thf:SetAlpha(1)
                thf:EnableMouse(frameMouse)
                close:EnableMouse(closeMouse)
                if modelHidden then
                    modelHidden = false
                    model:Show()
                end
            end
        end

        local function Install(thf)
            if hooked then return end
            hooked = true
            -- Every show and hide runs through UpdateShownState: each line, its
            -- close, a loading screen, Edit Mode coming and going.
            hooksecurefunc(thf, "UpdateShownState", ApplyTalkingHead)
            -- The bottom managed column sets the frame's alpha back to 1 when
            -- the UI returns from Alt-Z.
            hooksecurefunc(thf, "SetAlpha", function(self, alpha)
                if suppressed and alpha ~= 0 then ApplyTalkingHead(self) end
            end)
            -- Audio: PlayCurrent keeps the line's sound handle in voHandle.
            hooksecurefunc(thf, "PlayCurrent", function(self)
                if EllesmereUIDB and EllesmereUIDB.muteTalkingHead and self.voHandle then
                    StopSound(self.voHandle)
                end
            end)
        end

        -- Install now, or arm ONE waiter for the frame's addon (shared by the
        -- login install and a mid-session enable).
        local waiterArmed = false
        local function EnsureInstalled()
            local thf = _G.TalkingHeadFrame
            if thf then
                Install(thf)
                ApplyTalkingHead(thf)
                return
            end
            if waiterArmed then return end
            waiterArmed = true
            local waiter = CreateFrame("Frame")
            waiter:RegisterEvent("ADDON_LOADED")
            waiter:SetScript("OnEvent", function(self)
                if _G.TalkingHeadFrame then
                    self:UnregisterAllEvents()
                    EnsureInstalled()
                end
            end)
        end

        -- Options-side apply (both options): a change bites at once, mid-line
        -- included.
        EllesmereUI._applyHideTalkingHead = function()
            if Wanted() then
                EnsureInstalled()
                local thf = _G.TalkingHeadFrame
                if EllesmereUIDB.muteTalkingHead and thf and thf.voHandle then
                    StopSound(thf.voHandle)
                end
            elseif hooked then
                ApplyTalkingHead(_G.TalkingHeadFrame)
            end
        end

        -- Login install only with an option on (nothing is hooked otherwise;
        -- a later enable installs through _applyHideTalkingHead above).
        if Wanted() then
            EnsureInstalled()
        end
    end

    ---------------------------------------------------------------------------
    --  Hide Loot Rolls Window (GroupLootHistoryFrame) -- the running list of
    --  what dropped, who rolled what, and who won. Two modes off one toggle:
    --  hide it outright, or let it appear and close itself after a delay.
    --
    --  Blizzard re-shows the window on every drop and roll result, so a single
    --  Hide() never sticks -- enforcement has to ride the show path. BOTH the
    --  OnShow script and the Show method are hooked: a drop landing while the
    --  window is already up re-calls Show() without firing OnShow, and that is
    --  exactly when the auto-close delay has to restart.
    --
    --  The window is unprotected and purely informational (no secure state, no
    --  managed-position involvement), so a plain Hide() is safe. Nothing is
    --  unregistered or reparented either, so turning the toggle back off hands
    --  the window straight back to Blizzard without a reload.
    ---------------------------------------------------------------------------
    do
        local DEFAULT_DELAY = 5
        local closeGen = 0  -- bumped on every show; invalidates older timers

        local function HistoryFrame()
            local f = _G.GroupLootHistoryFrame
            if not f or not f.HookScript then return nil end
            if f.IsForbidden and f:IsForbidden() then return nil end
            return f
        end

        local function CloseDelay()
            local d = EllesmereUIDB and EllesmereUIDB.lootHistoryDelay
            if type(d) ~= "number" or d <= 0 then return DEFAULT_DELAY end
            return d
        end

        local function Enforce()
            if not (EllesmereUIDB and EllesmereUIDB.hideLootHistory) then return end
            local f = HistoryFrame()
            if not f then return end
            closeGen = closeGen + 1
            if EllesmereUIDB.lootHistoryMode ~= "autoclose" then
                f:Hide()
                return
            end
            local gen = closeGen
            C_Timer.After(CloseDelay(), function()
                -- A newer show (or a settings change) armed its own timer.
                if gen ~= closeGen then return end
                if not (EllesmereUIDB and EllesmereUIDB.hideLootHistory) then return end
                local live = HistoryFrame()
                if live and live:IsShown() then live:Hide() end
            end)
        end

        local function HookHistory()
            local f = HistoryFrame()
            if not f or EllesmereUI._GetFFD(f).lootHistHooked then return end
            EllesmereUI._GetFFD(f).lootHistHooked = true
            f:HookScript("OnShow", Enforce)
            hooksecurefunc(f, "Show", Enforce)
        end

        -- Hook now, or arm ONE waiter for the frame's Blizzard_ addon (it is
        -- created on first use, not necessarily at login). Shared by the
        -- load-time install and a mid-session enable that beats the frame's
        -- creation -- without the waiter half, that enable would silently
        -- never hook.
        local waiterArmed = false
        local function EnsureInstalled()
            if _G.GroupLootHistoryFrame then
                HookHistory()
                return
            end
            if waiterArmed then return end
            waiterArmed = true
            local waiter = CreateFrame("Frame")
            waiter:RegisterEvent("ADDON_LOADED")
            waiter:SetScript("OnEvent", function(self)
                if _G.GroupLootHistoryFrame then
                    HookHistory()
                    self:UnregisterAllEvents()
                end
            end)
        end

        -- Options-side apply: a toggle must bite now, not on the next drop.
        -- The closeGen bump also cancels a pending auto-close when the mode
        -- changes or the feature is switched off mid-countdown.
        EllesmereUI._applyHideLootHistory = function()
            if EllesmereUIDB and EllesmereUIDB.hideLootHistory then
                EnsureInstalled()
            end
            closeGen = closeGen + 1
            local f = HistoryFrame()
            if f and f:IsShown() then Enforce() end
        end

        -- Load-time install ONLY for users with the feature already on
        -- (zero cost disabled: no waiter frame, no ADDON_LOADED listener,
        -- no hooks -- a later enable installs through _applyHideLootHistory
        -- above).
        if EllesmereUIDB and EllesmereUIDB.hideLootHistory then
            EnsureInstalled()
        end
    end

    if not EllesmereUI.IS_FOREVER then
        local function EndHiddenBanner()
            if not (EllesmereUIDB and EllesmereUIDB.hideBanners) then return end
            local current = TopBannerMgr.currentBanner
            local f = current and current.frame
            if not f then return end
            if f == BossBanner then
                -- The banner's own right-click dismiss: its state stays mid-show, so
                -- no loot banner (or its sound) starts for this encounter; the next
                -- boss kill starts it fresh.
                BossBanner_Stop(f)
                TopBannerManager_BannerFinished()
            else
                ns.EndEventToast()
            end
        end

        local bannerHooks = false
        EllesmereUI._applyHideBanners = function()
            if not (EllesmereUIDB and EllesmereUIDB.hideBanners) then return end
            if not bannerHooks then
                bannerHooks = true
                hooksecurefunc("TopBannerManager_Show", EndHiddenBanner)
                hooksecurefunc("TopBannerManager_BannerFinished", EndHiddenBanner)
            end
            EndHiddenBanner()
        end

        local TOAST_KINDS = {
            { key = "hideAlertToastsLoot", default = true, systems = {
                LootAlertSystem, LootUpgradeAlertSystem, MoneyWonAlertSystem,
                HonorAwardedAlertSystem, LegendaryItemAlertSystem,
            } },
            { key = "hideAlertToastsAchievements", systems = {
                AchievementAlertSystem, CriteriaAlertSystem,
            } },
            { key = "hideAlertToastsHousing", systems = {
                HousingItemEarnedAlertFrameSystem, InitiativeTaskCompleteAlertFrameSystem,
            } },
        }
        local kindOf = {}
        for i = 1, #TOAST_KINDS do
            local kind = TOAST_KINDS[i]
            for j = 1, #kind.systems do kindOf[kind.systems[j]] = kind end
        end

        local function KindHidden(kind)
            local db = EllesmereUIDB
            if not (db and db.hideAlertToasts) then return false end
            local v = db[kind.key]
            if v == nil then return kind.default or false end
            return v
        end

        local hidingToasts = false

        local function FirstShownToast(system)
            for frame in system.alertFramePool:EnumerateActive() do
                if frame:IsShown() then return frame end
            end
        end

        local function HideAlertToasts(system)
            if hidingToasts or not KindHidden(kindOf[system]) then return end
            hidingToasts = true
            local frame = FirstShownToast(system)
            while frame do
                frame:Hide()
                frame = FirstShownToast(system)
            end
            hidingToasts = false
        end

        local hooked = {}
        EllesmereUI._applyHideAlertToasts = function()
            for i = 1, #TOAST_KINDS do
                local kind = TOAST_KINDS[i]
                if KindHidden(kind) then
                    for j = 1, #kind.systems do
                        local system = kind.systems[j]
                        if not hooked[system] then
                            hooked[system] = true
                            hooksecurefunc(system, "ShowAlert", HideAlertToasts)
                        end
                        HideAlertToasts(system)
                    end
                end
            end
        end

        EllesmereUI._applyHideBanners()
        EllesmereUI._applyHideAlertToasts()
    end

    ---------------------------------------------------------------------------
    --  Instance Reset Announce -- after a successful /reset, posts to instance
    --  chat so the group knows it's ready to re-enter.
    ---------------------------------------------------------------------------
    do
        local playerName = UnitName("player") or "Unknown"

        -- Success detected from Blizzard's CHAT_MSG_SYSTEM confirmation; the string varies by locale, so match common substrings across clients.
        local RESET_PATTERNS = {
            "has been reset",           -- enUS / enGB
            "wurde zur",                -- deDE (zurückgesetzt)
            "a été réinitialisé",       -- frFR
            "ha sido reiniciada",       -- esES / esMX
            "è stato resettato",        -- itIT
            "foi reiniciada",           -- ptBR / ptPT
            "сброшен",                  -- ruRU
            "已重置",                    -- zhCN / zhTW
            "초기화되었습니다",           -- koKR
        }

        -- Patterns that indicate a reset FAILED because players are still inside.
        local FAIL_PATTERNS = {
            "players still",            -- enUS / enGB: "There are players still inside..."
            "noch spieler",             -- deDE
            "joueurs sont encore",      -- frFR
            "jugadores todavía",        -- esES / esMX
            "giocatori sono ancora",    -- itIT
            "jogadores ainda",          -- ptBR / ptPT
            "игроки ещё",               -- ruRU
            "还有玩家",                  -- zhCN
            "아직 플레이어",             -- koKR
        }

        local function MatchesAny(msg, patterns)
            if not msg then return false end
            local ok, lower = pcall(string.lower, msg)
            if not ok then return false end
            for _, pat in ipairs(patterns) do
                local ok2, result = pcall(string.find, lower, string.lower(pat), 1, true)
                if ok2 and result then
                    return true
                end
            end
            return false
        end

        local resetAnnouncePending = false -- one announce per /reset batch (multi-dungeon reset = multiple system msgs)
        local resetFailPending = false

        local resetAnnounceFrame = CreateFrame("Frame")
        resetAnnounceFrame:SetScript("OnEvent", function(self, event, msg)
            -- CHAT_MSG_SYSTEM fires for every system message all session (this frame
            -- stays registered while the toggle is on, not just around /reset), and some
            -- carry secret text in protected content. Bail before touching msg at all.
            if issecretvalue and issecretvalue(msg) then return end
            if not (EllesmereUIDB and EllesmereUIDB.instanceResetAnnounce) then return end

            -- Instance group only: LE_PARTY_CATEGORY_INSTANCE covers party/raid; IsInGroup() is the older-API fallback.
            local inInstanceGroup = (IsInGroup and LE_PARTY_CATEGORY_INSTANCE and
                                     IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
                                 or (IsInGroup and IsInGroup())

            if not inInstanceGroup then return end

            -- A reset cannot fail in a party: there a "players still inside" line
            -- still means the instance reset, so it announces success.
            local success = MatchesAny(msg, RESET_PATTERNS)
                or (not IsInRaid() and MatchesAny(msg, FAIL_PATTERNS))

            -- Small delay so Blizzard's own system message renders first.
            if success then
                if resetAnnouncePending then return end
                resetAnnouncePending = true
                C_Timer.After(0.3, function()
                    resetAnnouncePending = false
                    local channel = IsInRaid() and "RAID" or "PARTY"
                    local customMsg = (EllesmereUIDB.instanceResetAnnounceMsg and
                                       EllesmereUIDB.instanceResetAnnounceMsg ~= "")
                                      and EllesmereUIDB.instanceResetAnnounceMsg
                                      or "Instance has been reset - you can re-enter now!"
                    C_ChatInfo.SendChatMessage("[EUI] " .. customMsg, channel)
                end)
            elseif MatchesAny(msg, FAIL_PATTERNS) then
                if resetFailPending then return end
                resetFailPending = true
                C_Timer.After(0.3, function()
                    resetFailPending = false
                    local channel = IsInRaid() and "RAID" or "PARTY"
                    C_ChatInfo.SendChatMessage("[EUI] Reset failed - there are still players inside the instance.", channel)
                end)
            end
        end)

        -- CHAT_MSG_SYSTEM fires for all system chat, so registered only while on (toggle re-applies live).
        EllesmereUI._applyInstanceResetAnnounce = function()
            if EllesmereUIDB and EllesmereUIDB.instanceResetAnnounce then
                resetAnnounceFrame:RegisterEvent("CHAT_MSG_SYSTEM")
            else
                resetAnnounceFrame:UnregisterEvent("CHAT_MSG_SYSTEM")
            end
        end
        EllesmereUI._applyInstanceResetAnnounce()
    end

    ---------------------------------------------------------------------------
    --  24-Hour Clock Fix -- Blizzard's timeMgrUseMilitaryTime CVar resets to 12h
    --  on every login; save the user's choice on toggle, restore it on login.
    ---------------------------------------------------------------------------
    do
        local saved = EllesmereUIDB and EllesmereUIDB.clockFormat24h
        -- Restore: only if user previously chose 24h and the CVar got reset
        if saved and GetCVar("timeMgrUseMilitaryTime") ~= "1" then
            C_Timer.After(0.5, function()
                if not TimeManagerFrame then
                    if TimeManager_LoadUI then TimeManager_LoadUI() end
                end
                local cb = TimeManagerMilitaryTimeCheck
                if cb then
                    cb:SetChecked(true)
                    local fn = cb:GetScript("OnClick")
                    if fn then fn(cb) end
                end
            end)
        end
        -- Track: hook the checkbox to remember user changes
        local function HookClockCheckbox()
            local cb = TimeManagerMilitaryTimeCheck
            if not cb then return end
            cb:HookScript("OnClick", function(self)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.clockFormat24h = self:GetChecked() and true or nil
            end)
        end
        -- The TimeManager may not be loaded yet; hook when it appears
        if TimeManagerMilitaryTimeCheck then
            HookClockCheckbox()
        else
            local hookFrame = CreateFrame("Frame")
            hookFrame:RegisterEvent("ADDON_LOADED")
            hookFrame:SetScript("OnEvent", function(self, _, addon)
                if addon == "Blizzard_TimeManager" then
                    self:UnregisterEvent("ADDON_LOADED")
                    HookClockCheckbox()
                end
            end)
        end
    end

end)

-------------------------------------------------------------------------------
--  Guild Chat Privacy
--  Streamer feature: overlay on CommunitiesFrame guild chat, click to reveal.
--  While covered the chat text itself is hidden (the message frame's own
--  alpha at 0) and the cover hangs from the chat panel, so a window fade
--  (Relaxed Animations) never shows the chat through the half-faded cover.
-------------------------------------------------------------------------------
do
    local overlay
    local hiddenMF, hiddenAlpha
    local function Reveal()
        if overlay then overlay:Hide() end
        if hiddenMF then
            hiddenMF:SetAlpha(hiddenAlpha)
            hiddenMF, hiddenAlpha = nil, nil
        end
    end

    local function ShowOverlay()
        if not overlay then return end
        if not (EllesmereUIDB and EllesmereUIDB.guildChatPrivacy) then return end
        local cf = CommunitiesFrame
        if not cf or not cf.Chat or not cf.Chat.MessageFrame then return end
        local mf = cf.Chat.MessageFrame
        overlay:SetParent(cf.Chat)
        overlay:SetAllPoints(mf)
        overlay:SetFrameLevel(mf:GetFrameLevel() + 20)
        overlay:Show()
        if hiddenMF ~= mf then
            hiddenMF, hiddenAlpha = mf, mf:GetAlpha()
            mf:SetAlpha(0)
        end
    end

    local function ApplyGuildChatPrivacy()
        local enabled = EllesmereUIDB and EllesmereUIDB.guildChatPrivacy
        if not enabled then
            Reveal()
            return
        end

        if not overlay then
            overlay = CreateFrame("Button", nil, UIParent)
            overlay:SetFrameStrata("DIALOG")
            local bg = overlay:CreateTexture(nil, "BACKGROUND")
            bg:SetPoint("TOPLEFT", -2, 0)
            bg:SetPoint("BOTTOMRIGHT", 2, -4)
            bg:SetColorTexture(0.133, 0.133, 0.133, 1)
            local txt = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            txt:SetPoint("CENTER")
            txt:SetText("Click to Show")
            txt:SetTextColor(0.7, 0.7, 0.7, 1)
            overlay:SetScript("OnClick", Reveal)
        end

        if CommunitiesFrame then
            ShowOverlay()
            if not overlay._hooked then
                CommunitiesFrame:HookScript("OnShow", ShowOverlay)
                overlay._hooked = true
            end
        else
            local loader = CreateFrame("Frame")
            loader:RegisterEvent("ADDON_LOADED")
            loader:SetScript("OnEvent", function(self, _, addon)
                if addon == "Blizzard_Communities" then
                    self:UnregisterAllEvents()
                    if EllesmereUIDB and EllesmereUIDB.guildChatPrivacy then
                        ShowOverlay()
                        if not overlay._hooked then
                            CommunitiesFrame:HookScript("OnShow", ShowOverlay)
                            overlay._hooked = true
                        end
                    end
                end
            end)
        end
    end
    EllesmereUI._applyGuildChatPrivacy = ApplyGuildChatPrivacy

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        ApplyGuildChatPrivacy()
    end)
end

-------------------------------------------------------------------------------
--  Auto-Accept Resurrection
--  Accepts res requests automatically. A res from a caster in combat (a
--  battle res) is left to the player unless the combat option is on.
-------------------------------------------------------------------------------
do
    local IsSecret = EllesmereUI.IsSecret
    local frame

    -- A secret or unreadable answer counts as in combat.
    local function CasterInCombat(caster)
        if not caster then return false end
        local ok, v = pcall(UnitAffectingCombat, caster)
        if not ok or IsSecret(v) then return true end
        return v and true or false
    end

    local function OnEvent(_, _, caster)
        if not EllesmereUIDB.autoAcceptResCombat and CasterInCombat(caster) then return end
        AcceptResurrect()
    end

    local function ApplyAutoAcceptRes()
        local on = EllesmereUIDB and EllesmereUIDB.autoAcceptRes
        if on and not frame then
            frame = CreateFrame("Frame")
            frame:SetScript("OnEvent", OnEvent)
        end
        if not frame then return end
        if on then
            frame:RegisterEvent("RESURRECT_REQUEST")
        else
            frame:UnregisterEvent("RESURRECT_REQUEST")
        end
    end
    EllesmereUI._applyAutoAcceptRes = ApplyAutoAcceptRes

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        if EllesmereUIDB and EllesmereUIDB.autoAcceptRes then ApplyAutoAcceptRes() end
    end)
end

-------------------------------------------------------------------------------
--  Secondary Stats Display
--  On-screen overlay showing crit/haste/mastery/vers (+ optional tertiaries).
-------------------------------------------------------------------------------
do
    local statsFrame, statsText
    local format = string.format
    local floor = math.floor

    -- Single-string layout: one FontString, "Label:  value" per row. The
    -- two-column split (separate right-justified values FontString) was
    -- reverted -- per-column sizing/anchor interplay caused more issues
    -- than the aligned numbers were worth.
    local ROW_GAP = 3    -- extra pixels between rows (SetSpacing)

    -- Dim span for the attached FPS rows, which build their own bodies. Every
    -- span opens and closes rather than nesting, since |r restores one level
    -- only.
    local DIM = "|cff9d9d9d"

    -- Gap between a label and its figure, and either side of the latency
    -- divider so the whole block keeps one rhythm.
    local LABEL_GAP = " "

    -- Per-stat label colors, used when no custom color is picked in options.
    -- One hue per secondary so the rows scan at a glance; tertiaries share a
    -- single distinct hue so the block reads as its own group.
    local STAT_HEX = {
        crit    = "ffd100",   -- gold
        haste   = "2ecc71",   -- green
        mastery = "55aaff",   -- blue
        vers    = "c77dff",   -- violet
    }
    local DEFAULT_STAT_ORDER = {
        "crit", "haste", "mastery", "vers", "leech", "avoidance", "speed",
    }
    local VALID_STAT = {
        crit = true, haste = true, mastery = true, vers = true,
        leech = true, avoidance = true, speed = true,
    }
    -- WoW Forever has none of these ratings: the block shows the stat catalog
    -- of EllesmereUIQoL_ForeverStats.lua instead (FV is nil on retail).
    local FV = ns.FvStats
    local FV_STAT = FV and FV.byKey
    if FV then
        DEFAULT_STAT_ORDER, VALID_STAT = FV.order, FV_STAT
    end

    local function SecondaryStatsOrder()
        local saved = EllesmereUI.QoLExtrasGet("secondaryStatsOrder")
        if type(saved) ~= "table" then return DEFAULT_STAT_ORDER end

        local order, added = {}, {}
        for _, key in ipairs(saved) do
            if VALID_STAT[key] and not added[key] then
                added[key] = true
                order[#order + 1] = key
            end
        end
        for _, key in ipairs(DEFAULT_STAT_ORDER) do
            if not added[key] then order[#order + 1] = key end
        end
        return order
    end
    EllesmereUI._secondaryStatsOrder = SecondaryStatsOrder
    -- Tertiaries keep the original default: the player's class color.

    -- SECRET STATS. In restricted content the stat getters return secret
    -- numbers. A secret refuses INSPECTION -- compare one, do arithmetic on
    -- one, or format one in Lua, and that errors -- but it renders perfectly
    -- through an engine sink. SetFormattedText is such a sink (see the CDM
    -- timer and the inspect sheet's M+ score), so every figure below is passed
    -- to it as an ARGUMENT against a template built only from clean data.
    -- That is what keeps the block live in combat instead of reading "?".
    --
    -- The one thing a secret still costs is measurement: GetStringWidth errors
    -- on a FontString that was fed one, so the block keeps its last known size
    -- until the values are readable again (see UpdateSecondaryStats).
    --
    -- Labels are interpolated INTO that template, so a "%" in a translation
    -- would become a stray format spec. Escape it.
    local function Esc(s)
        return (tostring(s):gsub("%%", "%%%%"))
    end

    -- Set when a figure is genuinely absent (nil) -- NOT when it is merely
    -- secret, which now renders fine.
    local statUnreadable = false

    -- Load-in settle heal: the login/zone-in window can outlast the first paint
    -- AND every stat event, leaving a nil figure reading "?" until gear swaps.
    -- There is no event for that settle, so a paint that saw one arms ONE
    -- bounded retry chain -- never a loop: the budget stops it, and a clean
    -- paint resets it.
    local _healPending = false
    local UpdateSecondaryStats

    local function ArmSecretHeal()
        if _healPending then return end
        local tries = statsFrame._secretHeals or 0
        if tries >= 5 then return end
        statsFrame._secretHeals = tries + 1
        _healPending = true
        C_Timer.After(2, function()
            _healPending = false
            UpdateSecondaryStats()
        end)
    end

    -- Latency sources for the attached rows. Local MS defaults to ON when the
    -- setting has never been written, matching the standalone counter.
    local function LatencySources()
        local _localMS = EllesmereUI.QoLExtrasGet("fpsShowLocalMS")
        local showLocal = (_localMS == nil) and true or _localMS
        return EllesmereUI.QoLExtrasGet("fpsShowWorldMS"), showLocal
    end

    -- Position authority. A center names a corner only once you know the size,
    -- so a CENTER/CENTER anchor walks a text-sized block sideways by half of
    -- every width change -- a digit on the latency, a row appearing -- and puts
    -- it somewhere new on each reload. This block stores an EDGE anchor
    -- instead, the convention the growth-direction bars already use, after
    -- which nothing about its size can move it.
    --
    -- Whole pixels: a center lands on a half pixel at odd sizes, and text drawn
    -- from a fractional origin is free to round either way.
    local function CornerFromCenter(cx, cy, w, h)
        return floor(UIParent:GetWidth() / 2 + cx - w / 2 + 0.5),
               floor(UIParent:GetHeight() / 2 + cy + h / 2 + 0.5)
    end
    EllesmereUI._secondaryStatsCorner = CornerFromCenter

    local DEFAULT_POS = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 12, y = -12 }

    local function ApplyStatsPosition()
        -- Unlock mode owns positioning while a session is open.
        if not statsFrame or EllesmereUI._unlockActive then return end
        local pos = EllesmereUI.QoLExtrasGet("secondaryStatsPos")
        if not (pos and pos.point) then
            -- An element anchored in unlock mode is placed by its anchor.
            if EllesmereUI.IsUnlockAnchored and EllesmereUI.IsUnlockAnchored("EUI_SecondaryStats") then return end
            pos = DEFAULT_POS
        end
        -- Saved as a center by an earlier build. Resolve it once, at a size we
        -- know is real, and keep the corner from then on -- otherwise it would
        -- go on resolving to a different corner for the life of the profile.
        if pos.point == "CENTER" and statsFrame._measured then
            local copy = {}
            for k, v in pairs(pos) do copy[k] = v end
            copy.point, copy.relPoint = "TOPLEFT", "BOTTOMLEFT"
            copy.x, copy.y = CornerFromCenter(pos.x or 0, pos.y or 0,
                statsFrame:GetWidth(), statsFrame:GetHeight())
            EllesmereUI.QoLExtrasSet("secondaryStatsPos", copy)
            pos = copy
        end
        statsFrame:ClearAllPoints()
        statsFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end
    -- For the unlock element, registered in the FPS block below.
    EllesmereUI._secondaryStatsPin = ApplyStatsPosition

    function UpdateSecondaryStats()
        if not statsFrame or not statsFrame:IsShown() then return end
        statUnreadable = false
        if FV then FV.missing = nil end
        if not statsFrame._classHex then
            -- Cache ONLY a resolved class color: caching the white fallback
            -- here left class-colored labels white for the whole session
            -- when the first paint beat the color system (login timing) --
            -- invisible against bright scenes. Unresolved = retry next
            -- update, white per-use below. issecretvalue FIRST: UnitClass
            -- returns a secret in restricted content and truthiness on it
            -- throws (a /reload inside an instance killed every update).
            local _, cls = UnitClass("player")
            if issecretvalue(cls) then cls = nil end
            local cc = cls and EllesmereUI.GetClassColor(cls)
            if cc then
                statsFrame._classHex = format("%02x%02x%02x",
                    cc.r * 255, cc.g * 255, cc.b * 255)
            end
        end
        -- Label color mode: "palette" (multicolored, one hue per stat),
        -- "class" (default), or "custom". No mode saved: a stored custom
        -- color means the user was using it, so custom wins; otherwise class
        -- color, the pre-mode default look.
        local c = EllesmereUI.QoLExtrasGet("secondaryStatsColor")
        local mode = EllesmereUI.QoLExtrasGet("secondaryStatsColorMode")
            or (c and "custom" or "class")
        local customHex
        if mode == "custom" and c then
            customHex = format("%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
        elseif mode == "class" then
            -- Per-use white fallback while the class color is still
            -- resolving; never cached, so the real color takes over.
            customHex = statsFrame._classHex or "ffffff"
        end

        -- Retail's ratings and their raw figures; WoW Forever has none of
        -- them, so nothing here is read there.
        local crit, critCR, haste, hasteCR
        local mastery, vers
        local showBoth, showRawOnly, showRawValues
        local critRaw, hasteRaw, masteryRaw, versRaw
        if not FV then
            crit, critCR = EllesmereUI.PlayerCritChance()
            haste, hasteCR = UnitSpellHaste("player"), CR_HASTE_MELEE
            mastery = GetMasteryEffect()
            -- Versatility is the only row built by ADDING two getters, and addition
            -- is what a secret refuses -- so under restriction the real total is
            -- not computable here. Blizzard's pane still shows it (its code reads
            -- true values; an addon gets secrets), which is why the two disagreed.
            -- Falling back to the rating alone silently drops the non-rating bonus,
            -- so remember the last clean total and show that instead; "?" is the
            -- floor when there has never been a clean read.
            local versRating = GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE) or 0
            local versBase = GetVersatilityBonus(CR_VERSATILITY_DAMAGE_DONE) or 0
            if issecretvalue(versRating) or issecretvalue(versBase) then
                vers = statsFrame._versLastClean   -- nil until one exists -> "?"
                -- 12.2 CHANGE [Curve:Evaluate takes a Scalar secret]: the rating's
                -- part added to the last readable other part by a straight curve.
                local base = statsFrame._versBase
                if EllesmereUI.IS_122 == true and base and issecretvalue(versRating) then
                    if statsFrame._versCurveBase ~= base then
                        statsFrame._versCurveBase = base
                        local curve = C_CurveUtil.CreateCurve()
                        curve:SetType(Enum.LuaCurveType.Linear)
                        curve:AddPoint(0, base)
                        curve:AddPoint(1000, 1000 + base)
                        statsFrame._versCurve = curve
                    end
                    vers = statsFrame._versCurve:Evaluate(versRating)
                end
            else
                vers = versRating + versBase
                statsFrame._versLastClean, statsFrame._versBase = vers, versBase
            end
            showBoth = EllesmereUI.QoLExtrasGet("showSecondaryStatsBoth")
            showRawOnly = not showBoth and EllesmereUI.QoLExtrasGet("showSecondaryStatsRaw")
            showRawValues = showRawOnly or showBoth
            if showRawValues then
                critRaw = GetCombatRating(critCR)
                hasteRaw = GetCombatRating(hasteCR)
                masteryRaw = GetCombatRating(CR_MASTERY)
                versRaw = GetCombatRating(CR_VERSATILITY_DAMAGE_DONE)
            end
        end

        -- One template line per row, plus the figures to fill it. Nothing here
        -- reads a figure -- see the SECRET STATS note above.
        local rows, vals = {}, {}
        local anySecret = false
        -- Values are white unless Colored Values is on, which colors
        -- each value with its row so the stat reads as one piece.
        local coloredPct = EllesmereUI.QoLExtrasGet("coloredPercentages")
        local abbreviateLabels = EllesmereUI.QoLExtrasGet("secondaryStatsAbbreviateLabels")
        local function Label(long, short)
            return abbreviateLabels and short or EllesmereUI.L(long)
        end
        -- fmt: the figure's format when no raw rating is shown (a percentage
        -- unless given).
        local function Row(hex, label, value, raw, fmt)
            local body, first, second
            if showRawOnly then
                body, first = "%.0f", raw
            elseif showBoth then
                body, first, second = "%.0f (%.2f%%)", raw, value
            else
                body, first = fmt or "%.2f%%", value
            end
            -- The selected figures travel as arguments so secret values are
            -- never inspected. A nil test is safe on a secret.
            if first == nil or (showBoth and second == nil) then
                statUnreadable = true
                body = "?"
            else
                if issecretvalue(first) then anySecret = true end
                vals[#vals + 1] = first
                if showBoth then
                    if issecretvalue(second) then anySecret = true end
                    vals[#vals + 1] = second
                end
            end
            rows[#rows + 1] = format("|cff%s%s:|r%s|cff%s%s|r",
                hex, Esc(label), LABEL_GAP, coloredPct and hex or "ffffff", body)
        end
        -- Sibling for rows whose body is already colored (the FPS pair below):
        -- Row would wrap it in a second span, and |r restores one level only.
        -- Those bodies apply Colored Values themselves, per figure, and are
        -- built from figures that are never secret -- so they carry no
        -- placeholder and must be escaped like any other template text.
        local function RawRow(hex, label, body)
            rows[#rows + 1] = format("|cff%s%s:|r%s%s",
                hex, Esc(label), LABEL_GAP, Esc(body))
        end
        local hiddenStats = EllesmereUI.QoLExtrasGet("secondaryStatsHidden")
        if type(hiddenStats) ~= "table" then hiddenStats = nil end
        -- The tertiaries (leech/avoidance/speed) are retail ratings too.
        local hasVisibleTertiary = false
        local tertHex, leech, avoidance, speed
        local leechRaw, avoidanceRaw, speedRaw
        if not FV then
            hasVisibleTertiary = not (hiddenStats
                and hiddenStats.leech and hiddenStats.avoidance and hiddenStats.speed)
            if hasVisibleTertiary then
                local tc = EllesmereUI.QoLExtrasGet("tertiaryStatsColor")
                local tmode = EllesmereUI.QoLExtrasGet("tertiaryStatsColorMode")
                    or (tc and "custom" or "class")
                tertHex = (tmode == "custom" and tc)
                    and format("%02x%02x%02x", tc.r * 255, tc.g * 255, tc.b * 255)
                    or statsFrame._classHex or "ffffff"

                leech = GetLifesteal()
                avoidance = GetAvoidance()
                speed = GetSpeed()
                if showRawValues then
                    leechRaw = GetCombatRating(CR_LIFESTEAL)
                    avoidanceRaw = GetCombatRating(CR_AVOIDANCE)
                    speedRaw = GetCombatRating(CR_SPEED)
                end
            end
        end

        for _, key in ipairs(SecondaryStatsOrder()) do
            if not (hiddenStats and hiddenStats[key]) then
                local fv = FV_STAT and FV_STAT[key]
                if fv then
                    Row(customHex or fv.hex, Label(fv.label, fv.short), fv.get(), nil, fv.fmt)
                elseif key == "crit" then
                    Row(customHex or STAT_HEX.crit, Label("Crit", "C"), crit, critRaw)
                elseif key == "haste" then
                    Row(customHex or STAT_HEX.haste, Label("Haste", "H"), haste, hasteRaw)
                elseif key == "mastery" then
                    Row(customHex or STAT_HEX.mastery, Label("Mastery", "M"), mastery, masteryRaw)
                elseif key == "vers" then
                    Row(customHex or STAT_HEX.vers, Label("Vers", "V"), vers, versRaw)
                elseif key == "leech" then
                    Row(tertHex, Label("Leech", "L"), leech, leechRaw)
                elseif key == "avoidance" then
                    Row(tertHex, Label("Avoidance", "A"), avoidance, avoidanceRaw)
                elseif key == "speed" then
                    Row(tertHex, Label("Speed", "S"), speed, speedRaw)
                end
            end
        end

        -- FPS and latency, drawn here rather than by the standalone counter
        -- while Attach to Secondary Stats is on. Label color comes from the FPS
        -- swatch, falling back to class color like the other groups.
        if EllesmereUI.QoLExtrasGet("fpsAttachToStats")
           and EllesmereUI.QoLExtrasGet("showFPS") then
            -- Same resolver the standalone counter uses, so the two owners
            -- cannot disagree about the color.
            local fr, fg, fb = EllesmereUI._fpsColorRGB()
            local fpsHex = format("%02x%02x%02x", fr * 255, fg * 255, fb * 255)
            -- The figures follow Colored Values with the rest of the block.
            -- The "(world)"/"(local)" suffixes and the divider stay dim either
            -- way -- they are annotations, not values.
            local VAL = "|cff" .. (coloredPct and fpsHex or "ffffff")

            RawRow(fpsHex, EllesmereUI.L("FPS"),
                VAL .. floor(GetFramerate() + 0.5) .. "|r")

            local showWorld, showLocal = LatencySources()
            if showWorld or showLocal then
                local hideLabel = EllesmereUI.QoLExtrasGet("fpsHideLabel")
                local _, _, latHome, latWorld = GetNetStats()
                local parts = {}
                if showWorld then
                    parts[#parts + 1] = VAL .. latWorld .. " ms|r"
                        .. (hideLabel and "" or (DIM .. " (world)|r"))
                end
                if showLocal then
                    parts[#parts + 1] = VAL .. latHome .. " ms|r"
                        .. (hideLabel and "" or (DIM .. " (local)|r"))
                end
                -- The divider takes LABEL_GAP on both sides. "||" renders one
                -- literal pipe.
                RawRow(fpsHex, EllesmereUI.L("Latency"),
                    table.concat(parts, LABEL_GAP .. DIM .. "||" .. "|r" .. LABEL_GAP))
            end
        end

        -- The engine fills the template. This is the whole point: a secret
        -- figure is never read in Lua, so it draws its true number.
        statsText:SetFormattedText(table.concat(rows, "\n"), unpack(vals))

        -- Measuring is the one thing a secret costs us: GetStringWidth errors
        -- on a FontString that was fed one. Keep the last known size until the
        -- figures are readable again -- only the unlock drag box and the corner
        -- migration below read it, and both can wait for the end of combat
        -- (PLAYER_REGEN_ENABLED is registered, so that repaint comes).
        local staleSize = false
        if not anySecret then
            -- Clean figures do NOT buy a clean measurement: the metrics belong
            -- to the last LAID OUT string, so the first paint AFTER a secret
            -- one still hands back a secret width -- which is what errored
            -- here. Test what the arithmetic is about to touch, not what was
            -- fed in.
            local w, h = statsText:GetStringWidth(), statsText:GetStringHeight()
            if issecretvalue(w) or issecretvalue(h) then
                -- Nothing left to wait on but the next layout, and there is no
                -- event for that -- so borrow the bounded retry chain below.
                staleSize = true
            else
                statsFrame:SetSize(w + 2, h + 2)
                -- The block has now been measured at a real size, which is what
                -- a stored center needs before it can be resolved to a corner.
                -- Only worth a call while one is still stored; the migration
                -- runs once.
                statsFrame._measured = true
                local savedPos = EllesmereUI.QoLExtrasGet("secondaryStatsPos")
                if savedPos and savedPos.point == "CENTER" then ApplyStatsPosition() end
            end
        end

        -- A missing figure and a not-yet-relaid-out measurement both heal on
        -- their own clock rather than an event, so they share the one chain.
        -- anySecret deliberately does NOT arm it: that clears on
        -- PLAYER_REGEN_ENABLED, and spending the budget on a whole fight would
        -- leave none for the settle that actually needs it.
        if statUnreadable or staleSize or (FV and FV.missing) then
            ArmSecretHeal()
        else
            statsFrame._secretHeals = nil
        end
    end

    -- The stat rows redraw on events; FPS and latency need their own clock.
    -- Rebuilt on every apply so the interval takes effect and never doubles up.
    local function RefreshFPSTicker()
        if not statsFrame then return end
        if statsFrame._fpsTicker then
            statsFrame._fpsTicker:Cancel()
            statsFrame._fpsTicker = nil
        end
        if not (EllesmereUI.QoLExtrasGet("fpsAttachToStats")
                and EllesmereUI.QoLExtrasGet("showFPS")) then
            return
        end
        statsFrame._fpsTicker = C_Timer.NewTicker(
            EllesmereUI.QoLExtrasGet("fpsUpdateInterval") or 3, UpdateSecondaryStats)
    end

    local function ApplySecondaryStats()
        local enabled = EllesmereUI.QoLExtrasGet("showSecondaryStats")
        if not enabled then
            if statsFrame then
                statsFrame:Hide()
                statsFrame:UnregisterAllEvents()
                if statsFrame._fpsTicker then
                    statsFrame._fpsTicker:Cancel()
                    statsFrame._fpsTicker = nil
                end
            end
            return
        end
        if not statsFrame then
            statsFrame = CreateFrame("Frame", "EUI_SecondaryStats", UIParent)
            statsFrame:SetPoint(DEFAULT_POS.point, UIParent, DEFAULT_POS.relPoint, DEFAULT_POS.x, DEFAULT_POS.y)
            statsFrame:SetSize(160, 60)
            statsFrame:SetFrameStrata("LOW")
            statsText = statsFrame:CreateFontString(nil, "OVERLAY")
            statsText:SetPoint("TOPLEFT")
            statsText:SetJustifyH("LEFT")
        end
        if statsText then
            local font = EllesmereUI.ResolveFontName(EllesmereUI.GetFontsDB().global)
            EllesmereUI.PrimeFontShadow(statsText, EllesmereUI.GetFontUseShadow("extras"))
            statsText:SetFont(font, 12, EllesmereUI.GetFontOutlineFlag("extras"))
            statsText:SetSpacing(ROW_GAP)
        end
        ApplyStatsPosition()
        local pos = EllesmereUI.QoLExtrasGet("secondaryStatsPos")
        local scale = (pos and pos.scale) or 1.0
        if statsText then
            local font = EllesmereUI.ResolveFontName(EllesmereUI.GetFontsDB().global)
            local fontSize = math.floor(12 * scale + 0.5)
            EllesmereUI.PrimeFontShadow(statsText, EllesmereUI.GetFontUseShadow("extras"))
            statsText:SetFont(font, fontSize, EllesmereUI.GetFontOutlineFlag("extras"))
            -- Row gap scales with the font so the block keeps its rhythm.
            statsText:SetSpacing(math.floor(ROW_GAP * scale + 0.5))
        end
        -- Unit-scoped events filter at the engine (player only); a plain RegisterEvent would deliver every raid member's stat changes.
        for _, ev in ipairs({
            "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER",
            "UNIT_SPELL_HASTE",
        }) do
            statsFrame:RegisterUnitEvent(ev, "player")
        end
        -- WoW Forever: melee and ranged haste change without UNIT_SPELL_HASTE,
        -- and auras move regen, armor, resistances and run speed with no stat
        -- event of their own; the character pane listens to the same pair.
        if FV then
            statsFrame:RegisterUnitEvent("UNIT_ATTACK_SPEED", "player")
            statsFrame:RegisterUnitEvent("UNIT_RANGEDDAMAGE", "player")
            statsFrame:RegisterUnitEvent("UNIT_AURA", "player")
            statsFrame:RegisterUnitEvent("UNIT_RESISTANCES", "player")
        end
        for _, ev in ipairs({
            "COMBAT_RATING_UPDATE", "PLAYER_EQUIPMENT_CHANGED",
            "MASTERY_UPDATE", "SPELL_POWER_CHANGED", "PLAYER_DAMAGE_DONE_MODS",
            "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_ENTERING_WORLD",
            -- Combat-scoped stat secrecy lifts here. The figures themselves
            -- stay live through a fight (they render as arguments), but the
            -- block cannot be MEASURED while any of them is secret -- so this
            -- is the edge that catches its footprint back up.
            "PLAYER_REGEN_ENABLED",
        }) do
            statsFrame:RegisterEvent(ev)
        end
        local _statsPending = false
        -- No runtime unit filter: unit events are engine-filtered to player above;
        -- a `unit ~= "player"` check would wrongly swallow PLAYER_EQUIPMENT_CHANGED, whose first arg is a slot id.
        --
        -- Leading edge, then a trailing pass. COMBAT_RATING_UPDATE fires many
        -- times a second in combat, so the window has to stay -- but spending it
        -- BEFORE the first redraw is what put the block half a second behind the
        -- character sheet. Redraw at once instead, and again once the burst has
        -- settled, for the same two updates per window.
        statsFrame:SetScript("OnEvent", function()
            if _statsPending then return end
            _statsPending = true
            UpdateSecondaryStats()
            C_Timer.After(0.5, function()
                _statsPending = false
                UpdateSecondaryStats()
            end)
        end)
        statsFrame:Show()
        RefreshFPSTicker()
        UpdateSecondaryStats()
    end
    EllesmereUI._applySecondaryStats = ApplySecondaryStats

    -- The frame is sized from the text on every update, but only while it is
    -- shown. Catch it up when unlock mode opens so the mover box matches.
    EllesmereUI:RegisterUnlockModeListener("EUI_SecondaryStats", function(opening)
        if opening then UpdateSecondaryStats() end
    end)

    EllesmereUI._getSecondaryStatsFrame = function()
        if not statsFrame then
            ApplySecondaryStats()
        end
        return statsFrame
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        ApplySecondaryStats()
    end)
end

-------------------------------------------------------------------------------
--  FPS Counter
-------------------------------------------------------------------------------
do
    local fpsFrame
    local floor = math.floor
    local DEFAULT_POS = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 10, y = -10 }

    -- Resolved readout color, shared by this frame and the attached rows so
    -- the two owners can never disagree. No mode saved means "custom", which
    -- with no stored color is white -- the look before the mode existed, so
    -- an existing profile is unchanged.
    local function FPSColorRGB()
        if EllesmereUI.QoLExtrasGet("fpsColorMode") == "class" then
            -- issecretvalue FIRST: UnitClass returns a secret in restricted
            -- content and truthiness on one throws.
            local _, cls = UnitClass("player")
            if issecretvalue(cls) then cls = nil end
            local cc = cls and EllesmereUI.GetClassColor(cls)
            if cc then return cc.r, cc.g, cc.b, 1 end
            return 1, 1, 1, 1   -- class color not resolved yet; retry next update
        end
        local c = EllesmereUI.QoLExtrasGet("fpsColor")
        if c then return c.r or 1, c.g or 1, c.b or 1, c.a or 1 end
        return 1, 1, 1, 1
    end
    EllesmereUI._fpsColorRGB = FPSColorRGB

    local function CreateFPSCounter()
        if fpsFrame then return end
        local FONT = EllesmereUI.GetFontPath("extras")
        local FONT_SIZE = EllesmereUI.QoLExtrasGet("fpsTextSize") or 12
        local LABEL_SIZE = FONT_SIZE - 2
        fpsFrame = CreateFrame("Frame", "EUI_FPSCounter", UIParent)
        fpsFrame:SetSize(60, 20)
        fpsFrame:SetPoint(DEFAULT_POS.point, UIParent, DEFAULT_POS.relPoint, DEFAULT_POS.x, DEFAULT_POS.y)
        fpsFrame:SetFrameStrata("MEDIUM")
        fpsFrame:SetFrameLevel(10)
        fpsFrame:EnableMouse(false)

        local function MakeFS(size)
            local f = fpsFrame:CreateFontString(nil, "OVERLAY")
            EllesmereUI.PrimeFontShadow(f, EllesmereUI.GetFontUseShadow("extras"))
            f:SetFont(FONT, size, EllesmereUI.GetFontOutlineFlag("extras"))
            f:SetTextColor(1, 1, 1, 1)
            return f
        end

        local fsFps = MakeFS(FONT_SIZE)
        fsFps:SetPoint("LEFT")
        fpsFrame._text = fsFps

        local DIV_W, DIV_H = 1, 10
        local DIV_PAD = 6

        local function MakeDivider()
            local d = fpsFrame:CreateTexture(nil, "OVERLAY")
            d:SetColorTexture(1, 1, 1, 0.25)
            d:SetSize(DIV_W, DIV_H)
            return d
        end

        local divWorld = MakeDivider()
        local fsWorldVal = MakeFS(FONT_SIZE)
        local fsWorldLbl = MakeFS(LABEL_SIZE)
        fpsFrame._divWorld = divWorld
        fpsFrame._textWorld = fsWorldVal
        fpsFrame._lblWorld = fsWorldLbl

        local divLocal = MakeDivider()
        local fsLocalVal = MakeFS(FONT_SIZE)
        local fsLocalLbl = MakeFS(LABEL_SIZE)
        fpsFrame._divLocal = divLocal
        fpsFrame._textLocal = fsLocalVal
        fpsFrame._lblLocal = fsLocalLbl

        local function UpdateFPS(self)
            local cr, cg, cb, ca = EllesmereUI._fpsColorRGB()
            fsFps:SetTextColor(cr, cg, cb, ca)
            fsWorldVal:SetTextColor(cr, cg, cb, ca)
            fsWorldLbl:SetTextColor(cr, cg, cb, ca * 0.6)
            fsLocalVal:SetTextColor(cr, cg, cb, ca)
            fsLocalLbl:SetTextColor(cr, cg, cb, ca * 0.6)
            divWorld:SetColorTexture(cr, cg, cb, ca * 0.35)
            divLocal:SetColorTexture(cr, cg, cb, ca * 0.35)

            local fps = floor(GetFramerate() + 0.5)
            fsFps:SetText(fps .. " fps")

            local showWorld = EllesmereUI.QoLExtrasGet("fpsShowWorldMS")
            local _localMS = EllesmereUI.QoLExtrasGet("fpsShowLocalMS")
            local showLocal = (_localMS == nil) and true or _localMS
            local hideLabel = EllesmereUI.QoLExtrasGet("fpsHideLabel")
            local _, _, latHome, latWorld = GetNetStats()

            fsFps:ClearAllPoints()
            fsFps:SetPoint("LEFT", fpsFrame, "LEFT", 0, 0)
            local anchor = fsFps

            if showWorld then
                fsWorldVal:SetText(latWorld .. " ms")
                divWorld:ClearAllPoints()
                divWorld:SetPoint("LEFT", anchor, "RIGHT", DIV_PAD, 0)
                divWorld:Show()
                fsWorldVal:ClearAllPoints()
                fsWorldVal:SetPoint("LEFT", divWorld, "RIGHT", DIV_PAD, 0)
                fsWorldVal:Show()
                if hideLabel then
                    fsWorldLbl:Hide()
                    anchor = fsWorldVal
                else
                    fsWorldLbl:SetText("(world)")
                    fsWorldLbl:ClearAllPoints()
                    fsWorldLbl:SetPoint("LEFT", fsWorldVal, "RIGHT", 3, 0)
                    fsWorldLbl:Show()
                    anchor = fsWorldLbl
                end
            else
                divWorld:Hide(); fsWorldVal:Hide(); fsWorldLbl:Hide()
            end

            if showLocal then
                fsLocalVal:SetText(latHome .. " ms")
                divLocal:ClearAllPoints()
                divLocal:SetPoint("LEFT", anchor, "RIGHT", DIV_PAD, 0)
                divLocal:Show()
                fsLocalVal:ClearAllPoints()
                fsLocalVal:SetPoint("LEFT", divLocal, "RIGHT", DIV_PAD, 0)
                fsLocalVal:Show()
                if hideLabel then
                    fsLocalLbl:Hide()
                    anchor = fsLocalVal
                else
                    fsLocalLbl:SetText("(local)")
                    fsLocalLbl:ClearAllPoints()
                    fsLocalLbl:SetPoint("LEFT", fsLocalVal, "RIGHT", 3, 0)
                    fsLocalLbl:Show()
                    anchor = fsLocalLbl
                end
            else
                divLocal:Hide(); fsLocalVal:Hide(); fsLocalLbl:Hide()
            end

            local totalW = fsFps:GetStringWidth()
            if showWorld then
                totalW = totalW + DIV_PAD + DIV_W + DIV_PAD + fsWorldVal:GetStringWidth()
                if not hideLabel then totalW = totalW + 3 + fsWorldLbl:GetStringWidth() end
            end
            if showLocal then
                totalW = totalW + DIV_PAD + DIV_W + DIV_PAD + fsLocalVal:GetStringWidth()
                if not hideLabel then totalW = totalW + 3 + fsLocalLbl:GetStringWidth() end
            end
            self:SetSize(totalW + 4, 20)
        end

        local elapsed = 0
        fpsFrame:SetScript("OnUpdate", function(self, dt)
            elapsed = elapsed + dt
            if elapsed < (self._interval or 3) then return end
            elapsed = 0
            UpdateFPS(self)
        end)
        fpsFrame._updateNow = function() elapsed = 0; UpdateFPS(fpsFrame) end
        fpsFrame:Hide()
    end

    -- Attached = drawn as extra rows in the Secondary Stats block rather than by
    -- this frame. Requires that block to be on, so turning it off pops the
    -- counter back to standalone instead of making it disappear.
    local function IsAttached()
        return (EllesmereUI.QoLExtrasGet("fpsAttachToStats")
            and EllesmereUI.QoLExtrasGet("showSecondaryStats")) and true or false
    end
    EllesmereUI._fpsAttachedToStats = IsAttached

    EllesmereUI._applyFPSCounter = function()
        local shouldShow = EllesmereUI.QoLExtrasGet("showFPS") and not IsAttached()
        if shouldShow then
            CreateFPSCounter()
            fpsFrame._interval = EllesmereUI.QoLExtrasGet("fpsUpdateInterval") or 3
            local sz = EllesmereUI.QoLExtrasGet("fpsTextSize") or 12
            local lblSz = sz - 2
            local fp = EllesmereUI.GetFontPath("extras")
            local outF = EllesmereUI.GetFontOutlineFlag("extras")
            if fpsFrame._text then fpsFrame._text:SetFont(fp, sz, outF) end
            if fpsFrame._textWorld then fpsFrame._textWorld:SetFont(fp, sz, outF) end
            if fpsFrame._textLocal then fpsFrame._textLocal:SetFont(fp, sz, outF) end
            if fpsFrame._lblWorld then fpsFrame._lblWorld:SetFont(fp, lblSz, outF) end
            if fpsFrame._lblLocal then fpsFrame._lblLocal:SetFont(fp, lblSz, outF) end
            local pos = EllesmereUI.QoLExtrasGet("fpsPos")
            pcall(function() fpsFrame:SetScale((pos and pos.scale) or 1) end)
            if pos and pos.point then
                fpsFrame:ClearAllPoints()
                fpsFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
            elseif not EllesmereUI._unlockActive
                and not (EllesmereUI.IsUnlockAnchored and EllesmereUI.IsUnlockAnchored("EUI_FPS")) then
                -- Never moved. An open unlock session or an unlock mode anchor places it instead.
                fpsFrame:ClearAllPoints()
                fpsFrame:SetPoint(DEFAULT_POS.point, UIParent, DEFAULT_POS.relPoint, DEFAULT_POS.x, DEFAULT_POS.y)
            end
            fpsFrame._updateNow()
            fpsFrame:Show()
        elseif fpsFrame then
            fpsFrame:Hide()
        end
    end

    local RegisterFPSUnlockElement  -- forward: defined below

    -- A settings change can move the readout between its two owners, so every
    -- FPS option writes through here rather than calling one side directly.
    EllesmereUI._applyFPSDisplay = function()
        if EllesmereUI._applyFPSCounter then EllesmereUI._applyFPSCounter() end
        if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
        -- Re-registering is how an open unlock session gains or loses a mover,
        -- so a showFPS flip (options toggle or the keybind, both of which land
        -- here) takes effect without leaving and re-entering.
        if EllesmereUI._unlockActive then RegisterFPSUnlockElement() end
    end

    RegisterFPSUnlockElement = function()
        local MK = EllesmereUI.MakeUnlockElement
        if not MK then return end
        EllesmereUI:RegisterUnlockElements({
            MK({
                key = "EUI_FPS",
                label = "FPS Counter",
                group = "General",
                order = 700,
                -- Off, or dragged by the Secondary Stats element while
                -- attached. Read live, so detaching restores the mover without
                -- re-registering.
                isHidden = function()
                    return not EllesmereUI.QoLExtrasGet("showFPS") or IsAttached()
                end,
                getFrame = function()
                    if not fpsFrame then CreateFPSCounter() end
                    return fpsFrame
                end,
                getSize = function()
                    if fpsFrame then return fpsFrame:GetWidth(), fpsFrame:GetHeight() end
                    return 80, 20
                end,
                noResize = true,
                savePos = function(key, point, relPoint, x, y)
                    if not point then return end
                    EllesmereUI.QoLExtrasSet("fpsPos", { point = point, relPoint = relPoint, x = x, y = y })
                    if fpsFrame and not EllesmereUI._unlockActive then
                        fpsFrame:ClearAllPoints()
                        fpsFrame:SetPoint(point, UIParent, relPoint or point, x or 0, y or 0)
                    end
                end,
                loadPos = function()
                    return EllesmereUI.QoLExtrasGet("fpsPos")
                end,
                clearPos = function()
                    EllesmereUI.QoLExtrasSet("fpsPos", nil)
                end,
                applyPos = function()
                    if not fpsFrame then return end
                    local pos = EllesmereUI.QoLExtrasGet("fpsPos")
                    if pos and pos.point then
                        fpsFrame:ClearAllPoints()
                        fpsFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
                    end
                end,
            }),
        })
    end
    C_Timer.After(2, RegisterFPSUnlockElement)

    C_Timer.After(2.5, function()
        local MK = EllesmereUI.MakeUnlockElement
        EllesmereUI:RegisterUnlockElements({
            MK({
                key = "EUI_SecondaryStats",
                label = "Secondary Stats",
                group = "General",
                order = 710,
                getFrame = function()
                    local f = EllesmereUI._getSecondaryStatsFrame and EllesmereUI._getSecondaryStatsFrame()
                    return f
                end,
                getSize = function()
                    local f = EllesmereUI._getSecondaryStatsFrame and EllesmereUI._getSecondaryStatsFrame()
                    if f then return f:GetWidth(), f:GetHeight() end
                    return 160, 60
                end,
                noResize = true,
                -- Self-positioning: makes NotifyElementResized call applyPos
                -- below rather than re-applying a stored center over the top.
                noInitHook = true,
                savePos = function(key, point, relPoint, x, y)
                    if not point then return end
                    -- Scale lives in this same table; carry it over so a drag doesn't wipe it.
                    local prev = EllesmereUI.QoLExtrasGet("secondaryStatsPos")
                    local newPos = { point = point, relPoint = relPoint, x = x, y = y, scale = prev and prev.scale }
                    -- Rebase the center unlock mode hands back onto the corner
                    -- it currently resolves to, and store THAT -- a center would
                    -- name a different corner the moment a figure gains a digit.
                    -- Resolved against the handed-over center, not the frame's
                    -- own point, which on Save & Exit may not have moved yet.
                    local f = EllesmereUI._getSecondaryStatsFrame and EllesmereUI._getSecondaryStatsFrame()
                    if f and point == "CENTER" and (relPoint or "CENTER") == "CENTER"
                       and EllesmereUI._secondaryStatsCorner then
                        newPos.point, newPos.relPoint = "TOPLEFT", "BOTTOMLEFT"
                        newPos.x, newPos.y = EllesmereUI._secondaryStatsCorner(
                            x or 0, y or 0, f:GetWidth(), f:GetHeight())
                    end
                    EllesmereUI.QoLExtrasSet("secondaryStatsPos", newPos)
                    if not EllesmereUI._unlockActive and EllesmereUI._secondaryStatsPin then
                        EllesmereUI._secondaryStatsPin()
                    end
                end,
                loadPos = function()
                    return EllesmereUI.QoLExtrasGet("secondaryStatsPos")
                end,
                clearPos = function()
                    EllesmereUI.QoLExtrasSet("secondaryStatsPos", nil)
                end,
                -- NotifyElementResized calls this after every resize. Re-applying
                -- an edge anchor at a new size is a no-op, which is the point.
                applyPos = function()
                    if EllesmereUI._secondaryStatsPin then EllesmereUI._secondaryStatsPin() end
                end,
            }),
        })
    end)

    local fpsBind = CreateFrame("Button", "EUI_FPSBindBtn", UIParent)
    fpsBind:Hide()
    fpsBind:SetScript("OnClick", function()
        EllesmereUI.QoLExtrasSet("showFPS", not EllesmereUI.QoLExtrasGet("showFPS"))
        -- The keybind has to toggle whichever owner is drawing the readout.
        EllesmereUI._applyFPSDisplay()
    end)

    C_Timer.After(1, function()
        if EllesmereUI.QoLExtrasGet("showFPS") then
            EllesmereUI._applyFPSDisplay()
        end
        local function ApplyFPSBind()
            if EllesmereUIDB and EllesmereUIDB.fpsToggleKey then
                SetOverrideBindingClick(fpsBind, true, EllesmereUIDB.fpsToggleKey, "EUI_FPSBindBtn")
            end
        end
        if InCombatLockdown() then
            ns.CombatQueue.Defer("FPSBind", ApplyFPSBind)
        else
            ApplyFPSBind()
        end
    end)
end

-------------------------------------------------------------------------------
--  Environment Ping keybind: while the key is held, a left click in the world
--  sends "/ping [@cursor]" (SendMacroPing's point branch: the spot under the
--  cursor, never a unit, whatever the Ping Target setting; no CVar is written).
--  The hold button owns the BUTTON1 claim and must stay a separate frame from
--  the ping button: a click routed to the frame the held key is bound to
--  swallows that key's up edge, and the claim would never be released.
--  Nothing is built until a key is bound (applied at login by qolFrame).
-------------------------------------------------------------------------------
do
    local holdBtn, pingBtn, bindOwner, holdBase

    local function Release() ClearOverrideBindings(holdBtn) end

    local function Build()
        pingBtn = CreateFrame("Button", "EUI_EnvPingButton", UIParent, "SecureActionButtonTemplate")
        pingBtn:RegisterForClicks("AnyDown")
        pingBtn:SetAttribute("useOnKeyDown", true)
        pingBtn:SetAttribute("type", "macro")
        pingBtn:SetAttribute("macrotext", (SLASH_PING1 or "/ping") .. " [@cursor]")
        -- A key-up lost to alt-tab or a loading screen would leave every left
        -- click pinging: once the key is up, a ping releases the claim.
        pingBtn:SetScript("PostClick", function()
            if holdBase and IsKeyDown(holdBase) then return end
            if InCombatLockdown() then ns.CombatQueue.Defer("EnvPingRelease", Release) else Release() end
        end)
        holdBtn = CreateFrame("Button", "EUI_EnvPingHoldButton", UIParent, "SecureHandlerClickTemplate")
        holdBtn:RegisterForClicks("AnyDown", "AnyUp")
        holdBtn:SetFrameRef("ping", pingBtn)
        holdBtn:SetAttribute("_onclick", [[
            if down then
                self:SetBindingClick(true, "BUTTON1", self:GetFrameRef("ping"))
            else
                self:ClearBindings()
            end
        ]])
        bindOwner = CreateFrame("Frame")
    end

    function EllesmereUI._applyEnvPing()
        if InCombatLockdown() then
            ns.CombatQueue.Defer("EnvPing", EllesmereUI._applyEnvPing)
            return
        end
        local key = EllesmereUIDB.envPingKey
        if not (key or bindOwner) then return end
        if not bindOwner then Build() end
        ClearOverrideBindings(bindOwner)
        Release()
        holdBase = key and key:match("[^%-]+$")
        if key then SetOverrideBindingClick(bindOwner, true, key, "EUI_EnvPingHoldButton") end
    end
end

-------------------------------------------------------------------------------
--  Durability Warning
--  Its settings are per profile (EllesmereUI.QoLExtrasGet / QoLExtrasSet).
-------------------------------------------------------------------------------
do
    local durWarnOverlay
    local function CreateDurabilityWarning()
        if durWarnOverlay then return end

        durWarnOverlay = CreateFrame("Frame", nil, UIParent)
        durWarnOverlay:SetSize(400, 40)
        durWarnOverlay:SetFrameStrata("HIGH")
        durWarnOverlay:SetFrameLevel(50)
        durWarnOverlay:EnableMouse(false)
        durWarnOverlay:SetMouseClickEnabled(false)

        local fs = durWarnOverlay:CreateFontString(nil, "OVERLAY")
        fs:SetFont(EllesmereUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 18, EllesmereUI.GetFontOutlineFlag("extras"))
        fs:SetPoint("CENTER")
        fs:SetText(EllesmereUI.L("Low Durability"))
        durWarnOverlay._text = fs

        local function ApplySettings()
            durWarnOverlay:ClearAllPoints()
            local pos = EllesmereUI.QoLExtrasGet("durWarnPos")
            if pos and pos.point then
                durWarnOverlay:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 250)
            else
                local yOff = EllesmereUI.QoLExtrasGet("durWarnYOffset") or 250
                durWarnOverlay:SetPoint("CENTER", UIParent, "CENTER", 0, yOff)
            end
            durWarnOverlay:SetScale(1)

            local fontPath = EllesmereUI.GetFontPath("extras")
            local durSz = EllesmereUI.QoLExtrasGet("durWarnTextSize") or 30
            fs:SetFont(fontPath, durSz, EllesmereUI.GetFontOutlineFlag("extras"))

            local c = EllesmereUI.QoLExtrasGet("durWarnColor")
            if c then
                fs:SetTextColor(c.r, c.g, c.b, 1)
            else
                fs:SetTextColor(1, 0.27, 0.27, 1)
            end
        end
        durWarnOverlay._applySettings = ApplySettings

        local ag = fs:CreateAnimationGroup()
        local fadeOut = ag:CreateAnimation("Alpha")
        fadeOut:SetFromAlpha(1)
        fadeOut:SetToAlpha(0.3)
        fadeOut:SetDuration(0.4)
        fadeOut:SetOrder(1)
        local fadeIn = ag:CreateAnimation("Alpha")
        fadeIn:SetFromAlpha(0.3)
        fadeIn:SetToAlpha(1)
        fadeIn:SetDuration(0.4)
        fadeIn:SetOrder(2)
        ag:SetLooping("REPEAT")

        durWarnOverlay._show = function(pct)
            durWarnOverlay._preview = false
            ApplySettings()
            durWarnOverlay._text:SetText(EllesmereUI.Lf("Low Durability (%d%%)", math.floor(pct)))
            durWarnOverlay:Show()
            ag:Play()
        end

        durWarnOverlay:SetScript("OnHide", function()
            ag:Stop()
        end)

        durWarnOverlay:Hide()
    end

    EllesmereUI._applyDurWarn = function()
        CreateDurabilityWarning()
        durWarnOverlay._applySettings()
    end
    EllesmereUI._durWarnApplySettings = EllesmereUI._applyDurWarn

    EllesmereUI._durWarnPreview = function()
        CreateDurabilityWarning()
        durWarnOverlay._show(25)
        durWarnOverlay._text:SetText(EllesmereUI.L("Low Durability (Preview)"))
        durWarnOverlay._preview = true
    end

    -- False once a real warning has taken the frame over.
    EllesmereUI._durWarnPreviewShown = function()
        return durWarnOverlay ~= nil and durWarnOverlay:IsShown() and durWarnOverlay._preview
    end

    local repairWarnFrame = CreateFrame("Frame", nil, UIParent)

    local function CheckDurabilityAndShow()
        if not EllesmereUIDB then return end
        if EllesmereUI.QoLExtrasGet("repairWarning") == false then
            if durWarnOverlay then durWarnOverlay:Hide() end
            return
        end
        if InCombatLockdown() then return end

        -- WoW Forever: each throw spends one point of a thrown weapon's
        -- durability, so it counts remaining throws rather than wear.
        -- Skipped unless the player turned Ignore Thrown Weapons off.
        local thrownSlot
        if EllesmereUI.IS_FOREVER and EllesmereUI.QoLExtrasGet("durWarnIgnoreThrown") ~= false then
            local rangedSlot = C_PaperDollInfo.GetInventorySlotInfo("RangedSlot")
            local itemID = rangedSlot and GetInventoryItemID("player", rangedSlot)
            if itemID then
                local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
                if classID == Enum.ItemClass.Weapon and subclassID == Enum.ItemWeaponSubclass.Thrown then
                    thrownSlot = rangedSlot
                end
            end
        end

        local lowestDur = 100
        for slot = 1, 18 do
            local cur, mx = GetInventoryItemDurability(slot)
            if cur and mx and mx > 0 and slot ~= thrownSlot then
                local pct = (cur / mx) * 100
                if pct < lowestDur then lowestDur = pct end
            end
        end

        if lowestDur < (EllesmereUI.QoLExtrasGet("durWarnThreshold") or 40) then
            CreateDurabilityWarning()
            durWarnOverlay._show(lowestDur)
        elseif durWarnOverlay then
            durWarnOverlay:Hide()
        end
    end

    -- Ends the preview only: a real warning stays, or comes back from under it.
    EllesmereUI._durWarnHidePreview = function()
        if not EllesmereUI._durWarnPreviewShown() then return end
        durWarnOverlay:Hide()
        CheckDurabilityAndShow()
    end

    -- Durability + alert events land together per damaged slot; one check
    -- after the frame settles (the check itself returns in combat, so a flush
    -- landing after PLAYER_REGEN_DISABLED cannot re-show the warning).
    local durCheckPending = false
    local function FlushDurabilityCheck()
        durCheckPending = false
        CheckDurabilityAndShow()
    end
    repairWarnFrame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            if durWarnOverlay then durWarnOverlay:Hide() end
            return
        end
        if durCheckPending then return end
        durCheckPending = true
        C_Timer.After(0, FlushDurabilityCheck)
    end)

    -- Events registered only while enabled; toggle re-syncs live, and one immediate check on enable surfaces an already-low item.
    EllesmereUI._syncDurWarnEvents = function()
        if EllesmereUI.QoLExtrasGet("repairWarning") == false then
            repairWarnFrame:UnregisterAllEvents()
            if durWarnOverlay then durWarnOverlay:Hide() end
        else
            repairWarnFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
            repairWarnFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
            repairWarnFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
            repairWarnFrame:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
            -- Self-repair items recalculate alerts without the durability event.
            repairWarnFrame:RegisterEvent("UPDATE_INVENTORY_ALERTS")
            CheckDurabilityAndShow()
        end
    end
    -- At login, once the profile is readable: the switch follows profiles.
    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        self:SetScript("OnEvent", nil)
        EllesmereUI._syncDurWarnEvents()
    end)
end

-------------------------------------------------------------------------------
--  Pixel-Perfect UI Scale
-------------------------------------------------------------------------------
do
    local function ApplyPPUIScale()
        local scale = EllesmereUIDB and EllesmereUIDB.ppUIScale
        if not scale then return end
        local mf = EllesmereUI._mainFrame
        local panelScaleBefore
        if mf then panelScaleBefore = mf:GetEffectiveScale() end
        EllesmereUI.PP.SetUIScale(scale)
        if mf and panelScaleBefore then
            local newEff = UIParent:GetEffectiveScale()
            if newEff > 0 then mf:SetScale(panelScaleBefore / newEff) end
        end
    end

    EllesmereUI._applyPPUIScale = ApplyPPUIScale

    local ppScaleFrame = CreateFrame("Frame")
    ppScaleFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    ppScaleFrame:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        ApplyPPUIScale()
    end)
end

-------------------------------------------------------------------------------
--  Disable Right Click Targeting
-------------------------------------------------------------------------------
do
    -- Safety net for a mouselook we started: the BUTTON2 override can vanish
    -- between the down and the up click (combat edge, or the engine dropping
    -- the mouseover while the button is held), and the up would then never
    -- reach this button, leaving mouselook on until a /reload. The registration
    -- itself is the "we own this mouselook" flag, so it can only undo our own
    -- start, never a toggle-mouselook addon's, and costs nothing when idle.
    local mlookGuard = CreateFrame("Frame")
    mlookGuard:SetScript("OnEvent", function(self)
        if IsMouseButtonDown("RightButton") then return end
        self:UnregisterEvent("GLOBAL_MOUSE_UP")
        if IsMouselooking() then MouselookStop() end
    end)

    local mlookBtn = CreateFrame("Button", "EUI_MouseLookBtn", UIParent)
    mlookBtn:RegisterForClicks("AnyDown", "AnyUp")
    mlookBtn:SetScript("OnClick", function(_, _, down)
        if down then
            mlookGuard:RegisterEvent("GLOBAL_MOUSE_UP")
            MouselookStart()
        else
            mlookGuard:UnregisterEvent("GLOBAL_MOUSE_UP")
            MouselookStop()
        end
    end)

    local stateFrame = CreateFrame("Frame", "EUI_NoRightClickState", UIParent, "SecureHandlerStateTemplate")

    -- The binding is the OR of two states with separate writers:
    --   "mov" -- the secure state driver (engine-evaluated), BOTH arms [combat]:
    --            out of combat the driver's cached value sits at 0 and never
    --            re-pushes, so it can't stomp the Lua lane below.
    --   "rc"  -- Lua-pushed OOC enemy arm. [harm] matches capturable wild pets
    --            (no macro token excludes them), so the OOC verdict is computed
    --            in Lua where UnitIsWildBattlePet can veto -- the pet-capture
    --            right-click fix. In combat this lane is suspended; pets are
    --            not capturable there.
    -- Each snippet's clear defers to the other state, so the writers compose.
    -- "combatclear" zeroes rc from a SECURE snippet at combat entry: Lua cannot
    -- SetAttribute on this protected frame in lockdown, and a stale rc=1
    -- (pulled while hovering an enemy) would otherwise pin the bind on allies
    -- for the whole fight.
    -- "rcclear" zeroes rc the same way when the engine reports no harmful
    -- mouseover at all. UPDATE_MOUSEOVER_UNIT fires when a mouseover STARTS but
    -- never when it clears, so the Lua lane alone stays pinned at 1 after the
    -- last enemy hover and keeps BUTTON2 bound over quest objects and terrain
    -- until something else is hovered or the UI is reloaded. This rides
    -- SecureStateDriverManager's existing 0.2s sweep (it re-resolves every
    -- driver on a timer, not only on its registered events), so the clear costs
    -- no Lua per frame and needs no ticker of our own.
    local ONSTATE_MOV = [[
        if newstate == 1 then
            self:SetBindingClick(1, "BUTTON2", "EUI_MouseLookBtn")
        elseif (self:GetAttribute("state-rc") or 0) ~= 1 then
            self:ClearBindings()
        end
    ]]
    local ONSTATE_RC = [[
        if newstate == 1 then
            self:SetBindingClick(1, "BUTTON2", "EUI_MouseLookBtn")
        elseif (self:GetAttribute("state-mov") or 0) ~= 1 then
            self:ClearBindings()
        end
    ]]
    local ONSTATE_COMBATCLEAR = [[
        if newstate == 1 then
            self:SetAttribute("state-rc", 0)
        end
    ]]
    local ONSTATE_RCCLEAR = [[
        if newstate ~= 1 then
            self:SetAttribute("state-rc", 0)
        end
    ]]

    -- OOC enemy-arm verdict, edge-memoed: one attribute push per verdict CHANGE,
    -- not per hover. The memo reads the live attribute rather than a Lua cache,
    -- because the two secure snippets above also write it -- a private cache
    -- would go stale against them and swallow the next arming push. All reads
    -- are clean out of combat.
    local function PushRCState()
        local match = (UnitExists("mouseover")
            and not UnitIsDeadOrGhost("mouseover")
            and UnitCanAttack("player", "mouseover")
            and not UnitIsWildBattlePet("mouseover")
            and not UnitIsBattlePetCompanion("mouseover")) and 1 or 0
        if match == (stateFrame:GetAttribute("state-rc") or 0) then return end
        stateFrame:SetAttribute("state-rc", match)
    end

    -- Registered only while the enemy toggle is on (feature-off users pay
    -- nothing); the mouseover event additionally drops during combat.
    local rcHoverFrame = CreateFrame("Frame")
    rcHoverFrame:SetScript("OnEvent", function(self, event)
        if event == "UPDATE_MOUSEOVER_UNIT" then
            PushRCState()
        elseif event == "PLAYER_REGEN_DISABLED" then
            self:UnregisterEvent("UPDATE_MOUSEOVER_UNIT")
        elseif event == "PLAYER_REGEN_ENABLED" then
            self:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
            PushRCState()
        end
    end)

    local function ApplyRightClickTarget()
        if InCombatLockdown() then
            ns.CombatQueue.Defer("RightClickTarget", ApplyRightClickTarget)
            return
        end
        local db = EllesmereUIDB
        local enemy = db and db.disableRightClickTarget
        local allyCombat = db and db.disableRightClickTargetAllyCombat
        if enemy or allyCombat then
            -- Capturable pets exist only in the outdoor world, so the Lua rc
            -- lane (and its mouseover listener) runs ONLY there. In instanced
            -- content the driver owns the enemy arm unconditionally -- pure
            -- engine evaluation, zero Lua per hover, and the OOC-between-pulls
            -- suppression still works. Re-applied on PLAYER_ENTERING_WORLD so
            -- the mode follows zone transitions.
            local inInstance = IsInInstance()
            local ruleLaneOn = enemy and not inInstance
            local macro = ""
            if enemy then
                macro = macro .. (inInstance and "[@mouseover,harm,nodead]1;"
                    or "[@mouseover,harm,nodead,combat]1;")
            end
            -- Ally arm = party/raid MEMBERS only. Plain [help] also matches any
            -- friendly-classified world object (a Warlock's Demonic Gateway),
            -- which captured the right-click that would have used it. The
            -- UNIT-relative conditionals [party]/[raid] test the @mouseover unit
            -- itself; [group] would test whether the PLAYER is grouped (the
            -- visibility-driver sense) and would neither free the gateway in a
            -- group nor guard anything solo. Both clauses so a 5-man and a raid
            -- read the same. Accepted: non-grouped friendlies are not guarded.
            if allyCombat then
                macro = macro .. "[@mouseover,help,party,nodead,combat]1;[@mouseover,help,raid,nodead,combat]1;"
            end
            macro = macro .. "0"
            SecureStateDriverManager:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
            -- [combat] arms re-evaluate on combat edges even when the mouseover
            -- unit hasn't changed.
            SecureStateDriverManager:RegisterEvent("PLAYER_REGEN_DISABLED")
            SecureStateDriverManager:RegisterEvent("PLAYER_REGEN_ENABLED")
            -- Handlers before drivers so the initial evaluation lands on them.
            stateFrame:SetAttribute("_onstate-mov", ONSTATE_MOV)
            stateFrame:SetAttribute("_onstate-rc", ONSTATE_RC)
            stateFrame:SetAttribute("_onstate-combatclear", ONSTATE_COMBATCLEAR)
            stateFrame:SetAttribute("_onstate-rcclear", ONSTATE_RCCLEAR)
            RegisterStateDriver(stateFrame, "mov", macro)
            RegisterStateDriver(stateFrame, "combatclear", "[combat]1;0")
            if ruleLaneOn then
                rcHoverFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
                rcHoverFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
                rcHoverFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
                -- Registered with the lane it clears, so the extra driver only
                -- exists where the Lua lane does.
                RegisterStateDriver(stateFrame, "rcclear", "[@mouseover,harm,nodead]1;0")
                PushRCState()
            else
                rcHoverFrame:UnregisterAllEvents()
                UnregisterStateDriver(stateFrame, "rcclear")
                stateFrame:SetAttribute("state-rc", 0)
            end
        else
            UnregisterStateDriver(stateFrame, "mov")
            UnregisterStateDriver(stateFrame, "combatclear")
            UnregisterStateDriver(stateFrame, "rcclear")
            rcHoverFrame:UnregisterAllEvents()
            stateFrame:SetAttribute("state-rc", 0)
            ClearOverrideBindings(stateFrame)
        end
    end

    EllesmereUI._applyRightClickTarget = ApplyRightClickTarget

    local rcInitFrame = CreateFrame("Frame")
    -- Persistent (not one-shot): the instanced-vs-outdoor mode split above is
    -- re-derived on every zone transition. Feature off = one cheap idempotent
    -- call per loading screen.
    rcInitFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    rcInitFrame:SetScript("OnEvent", function()
        ApplyRightClickTarget()
    end)
end

-------------------------------------------------------------------------------
--  Character Crosshair
-------------------------------------------------------------------------------
do
    local crosshairFrame

    -- The account-wide EllesmereUIDB root is the inherited global default
    -- (only a reset clears it); QoL per-profile DB holds overrides. Existing
    -- users keep their current crosshair until a profile overrides it.
    -- CrosshairDB() is nil until the Cursor module creates it.
    local function CrosshairDB()
        return _G._ECL_AceDB and _G._ECL_AceDB.profile
    end
    EllesmereUI.GetCrosshairDB = CrosshairDB

    -- Effective read: profile override -> global root -> nil (inline default).
    local function CrosshairGet(k)
        local p = CrosshairDB()
        if p and p[k] ~= nil then return p[k] end
        return EllesmereUIDB and EllesmereUIDB[k]
    end
    EllesmereUI.GetCrosshairValue = CrosshairGet

    -- Holy-Paladin melee opt-in, cached: CrosshairGet is a DB read and the
    -- cutoff getter runs at crosshair tick cadence. The engine caches the
    -- spec-derived cutoff itself (invalidated on spec/talent churn) and keeps
    -- the druid-form check live, so this flag is the only local state left.
    local _chHpalMelee = false

    local function RefreshCrosshairCutoffRange()
        _chHpalMelee = CrosshairGet("crosshairHpalMelee") and true or false
    end
    RefreshCrosshairCutoffRange()
    -- Exposed so the crosshair options toggle can re-resolve the cutoff live.
    EllesmereUI._RefreshCrosshairCutoffRange = RefreshCrosshairCutoffRange

    EllesmereUI._getCrosshairCutoffRange = function()
        return EllesmereUI.Range_GetAttackCutoff(nil, _chHpalMelee)
    end

    -- True only when there is an attackable, living target out of range.
    local function TargetOutOfRange()
        if not (UnitExists("target") and UnitCanAttack("player", "target")
                and not UnitIsDead("target")) then
            return false
        end
        local cutoff = EllesmereUI._getCrosshairCutoffRange()

        local beyond = EllesmereUI.Range_IsBeyondAttackRange("target", cutoff)
        return beyond == nil or beyond
    end

    local function CreateCrosshair()
        if crosshairFrame then return end
        crosshairFrame = CreateFrame("Frame", "EUI_CharacterCrosshair", UIParent)
        -- MEDIUM sits above gameplay HUD but below DIALOG/HIGH panels (talents, character, etc.).
        crosshairFrame:SetFrameStrata("MEDIUM")
        crosshairFrame:SetFrameLevel(100)
        crosshairFrame:EnableMouse(false)
        crosshairFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        crosshairFrame:SetSize(1, 1)

        local function MakeArm(layer)
            local t = crosshairFrame:CreateTexture(nil, layer or "OVERLAY")
            if t.SetSnapToPixelGrid then
                t:SetSnapToPixelGrid(false)
                t:SetTexelSnappingBias(0)
            end
            return t
        end
        -- Borders sit on artwork so the overlay arms render on top of them.
        crosshairFrame._hBorder = MakeArm("ARTWORK")
        crosshairFrame._vBorder = MakeArm("ARTWORK")
        crosshairFrame._hBar = MakeArm("OVERLAY")
        crosshairFrame._vBar = MakeArm("OVERLAY")

        -- Throttled recolor when the target is out of melee range. No-ops unless enabled and the class has a mapped melee spell.
        local meleeAccum = 0
        crosshairFrame:SetScript("OnUpdate", function(self, elapsed)
            meleeAccum = meleeAccum + elapsed
            if meleeAccum < 0.15 then return end
            meleeAccum = 0
            local nc = self._normalColor
            if not nc then return end
            if not CrosshairGet("crosshairMeleeColorEnabled") then
                EllesmereUI.Range_SetActive("crosshair", false)
                if self._meleeActive then
                    self._meleeActive = false
                    self._hBar:SetColorTexture(nc.r, nc.g, nc.b, nc.a)
                    self._vBar:SetColorTexture(nc.r, nc.g, nc.b, nc.a)
                end
                return
            end
            -- Cheap and idempotent: keeps the shared engine's activation in step with this live toggle read.
            EllesmereUI.Range_SetActive("crosshair", true)
            local outOfRange = TargetOutOfRange()
            if outOfRange ~= self._meleeActive then
                self._meleeActive = outOfRange
                local c = outOfRange and (CrosshairGet("crosshairMeleeColor") or { r = 1, g = 0, b = 0, a = 1 }) or nc
                self._hBar:SetColorTexture(c.r or 1, c.g or 0, c.b or 0, c.a or 1)
                self._vBar:SetColorTexture(c.r or 1, c.g or 0, c.b or 0, c.a or 1)
            end
        end)
    end

    -- Presets: thickness + total arm length. Options dropdown stamps these onto
    -- H/V Width/Length and they're the fallback when unset; cog sliders fine-tune.
    EllesmereUI.CROSSHAIR_PRESETS = {
        Thin   = { width = 1, length = 40 },
        Normal = { width = 2, length = 40 },
        Thick  = { width = 3, length = 40 },
    }

    -- Re-evaluates visibility on combat/zone transitions, refreshes cutoff on
    -- spec changes. Registered only while enabled (size "None" fires nothing);
    -- off->on re-reads the cutoff directly to catch changes made while unregistered.
    local visWatch = CreateFrame("Frame")
    local visWatchRegistered = false
    visWatch:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_SPECIALIZATION_CHANGED" or event == "PLAYER_ENTERING_WORLD" or event == "TRAIT_CONFIG_UPDATED" then
            RefreshCrosshairCutoffRange()
        end
        -- _applyCrosshair self-guards: nil DB returns, "None" hides, and it runs
        -- the one-time migration once the profile DB is ready.
        if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
    end)
    local function SyncVisWatch(want)
        if want == visWatchRegistered then return end
        visWatchRegistered = want
        if want then
            visWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
            visWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
            visWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
            visWatch:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
            visWatch:RegisterEvent("TRAIT_CONFIG_UPDATED")
            RefreshCrosshairCutoffRange()
        else
            visWatch:UnregisterAllEvents()
        end
    end

    EllesmereUI._applyCrosshair = function()
        local PP = EllesmereUI.PP
        -- Effective reads (profile override -> global root -> inline default)
        local G = CrosshairGet
        local size = G("crosshairSize") or "None"
        if size == "None" then
            SyncVisWatch(false)
            -- OnUpdate stops with the frame hidden and can't release the shared range engine itself, so release it here.
            EllesmereUI.Range_SetActive("crosshair", false)
            if crosshairFrame then crosshairFrame:Hide() end
            return
        end
        SyncVisWatch(true)
        EllesmereUI.Range_SetActive("crosshair", G("crosshairMeleeColorEnabled") and true or false)

        CreateCrosshair()

        -- Strata (cog dropdown); MEDIUM = the original hardcoded value.
        -- Change-guarded: SetFrameStrata re-sorts the frame tree.
        local strata = G("crosshairStrata") or "MEDIUM"
        if crosshairFrame._strata ~= strata then
            crosshairFrame._strata = strata
            crosshairFrame:SetFrameStrata(strata)
        end

        local c = G("crosshairColor")
        local cr = c and c.r or 1
        local cg = c and c.g or 1
        local cb = c and c.b or 1
        local ca = c and c.a or 0.75

        -- Preset gives the baseline width/length, sliders override per axis.
        local preset = EllesmereUI.CROSSHAIR_PRESETS[size] or EllesmereUI.CROSSHAIR_PRESETS.Normal
        local hWidth = G("crosshairHWidth") or preset.width
        local vWidth = G("crosshairVWidth") or preset.width
        local hLen   = G("crosshairHLength") or preset.length
        local vLen   = G("crosshairVLength") or preset.length
        local xOff   = G("crosshairXOffset") or 0
        local yOff   = G("crosshairYOffset") or 0
        local bSize  = G("crosshairBorderSize") or 0
        local bc     = G("crosshairBorderColor") or { r = 0, g = 0, b = 0, a = 1 }

        -- (0,0) = screen center
        crosshairFrame:ClearAllPoints()
        crosshairFrame:SetPoint("CENTER", UIParent, "CENTER", xOff, yOff)

        local hBar, vBar = crosshairFrame._hBar, crosshairFrame._vBar
        local hBorder, vBorder = crosshairFrame._hBorder, crosshairFrame._vBorder

        hBar:ClearAllPoints()
        hBar:SetSize(PP.Scale(hLen), PP.Scale(hWidth))
        hBar:SetPoint("CENTER", crosshairFrame, "CENTER", 0, 0)
        hBar:SetColorTexture(cr, cg, cb, ca)

        vBar:ClearAllPoints()
        vBar:SetSize(PP.Scale(vWidth), PP.Scale(vLen))
        vBar:SetPoint("CENTER", crosshairFrame, "CENTER", 0, 0)
        vBar:SetColorTexture(cr, cg, cb, ca)

        -- Base color for out-of-range recolor; melee state resets so OnUpdate re-applies the range color next tick if still needed.
        crosshairFrame._normalColor = { r = cr, g = cg, b = cb, a = ca }
        crosshairFrame._meleeActive = false

        -- Pixel border: a slightly larger bar of border color behind each arm.
        if bSize and bSize > 0 then
            local bp = PP.Scale(bSize)
            local br, bg, bb, ba = bc.r or 0, bc.g or 0, bc.b or 0, bc.a or 1
            hBorder:ClearAllPoints()
            hBorder:SetSize(PP.Scale(hLen) + bp * 2, PP.Scale(hWidth) + bp * 2)
            hBorder:SetPoint("CENTER", crosshairFrame, "CENTER", 0, 0)
            hBorder:SetColorTexture(br, bg, bb, ba)
            hBorder:Show()
            vBorder:ClearAllPoints()
            vBorder:SetSize(PP.Scale(vWidth) + bp * 2, PP.Scale(vLen) + bp * 2)
            vBorder:SetPoint("CENTER", crosshairFrame, "CENTER", 0, 0)
            vBorder:SetColorTexture(br, bg, bb, ba)
            vBorder:Show()
        else
            hBorder:Hide()
            vBorder:Hide()
        end

        -- Visibility: always / combat / instances / instances_combat (both).
        local vis = G("crosshairVisibility") or "always"
        local inCombat = InCombatLockdown() or UnitAffectingCombat("player")
        local show = true
        if vis == "combat" then
            show = inCombat
        elseif vis == "instances" then
            show = IsInInstance()
        elseif vis == "instances_combat" then
            show = IsInInstance() and inCombat
        end
        if show then crosshairFrame:Show() else crosshairFrame:Hide() end
    end

    C_Timer.After(1, function()
        if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
    end)

    ---------------------------------------------------------------------------
    --  Map Coordinates
    ---------------------------------------------------------------------------
    do
        local coordFrame
        local coordText

        local function CreateCoordFrame()
            if coordFrame then return end
            local mapLoaded = C_AddOns.IsAddOnLoaded("Blizzard_WorldMap")
            if not mapLoaded or not WorldMapFrame then return end

            coordFrame = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer)
            coordFrame:SetFrameStrata("HIGH")
            coordFrame:SetSize(1, 1)
            coordFrame:SetPoint("BOTTOM", WorldMapFrame.ScrollContainer, "BOTTOM", 0, 10)

            local PP = EllesmereUI.PanelPP
            local fp = EllesmereUI.GetFontPath("extras")
            local outF = EllesmereUI.GetFontOutlineFlag("extras")
            local sz = (EllesmereUIDB and EllesmereUIDB.mapCoordsTextSize) or 12

            local divider = coordFrame:CreateTexture(nil, "OVERLAY")
            divider:SetColorTexture(1, 1, 1, 0.9)
            PP.Size(divider, 2, sz)
            divider:SetPoint("BOTTOM", coordFrame, "BOTTOM", 0, 0)

            local useShadow = EllesmereUI.GetFontUseShadow("extras")

            local cursorFS = coordFrame:CreateFontString(nil, "OVERLAY")
            EllesmereUI.PrimeFontShadow(cursorFS, useShadow)
            cursorFS:SetFont(fp, sz, outF)
            cursorFS:SetTextColor(1, 1, 1, 0.9)
            cursorFS:SetJustifyH("RIGHT")
            cursorFS:SetPoint("RIGHT", divider, "LEFT", -10, 0)

            local playerFS = coordFrame:CreateFontString(nil, "OVERLAY")
            EllesmereUI.PrimeFontShadow(playerFS, useShadow)
            playerFS:SetFont(fp, sz, outF)
            playerFS:SetTextColor(1, 1, 1, 0.9)
            playerFS:SetJustifyH("LEFT")
            playerFS:SetPoint("LEFT", divider, "RIGHT", 10, 0)

            coordText = { cursor = cursorFS, player = playerFS, divider = divider }

            local elapsed = 0
            coordFrame:SetScript("OnUpdate", function(_, dt)
                elapsed = elapsed + dt
                if elapsed < 0.05 then return end
                elapsed = 0
                local mapID = WorldMapFrame:GetMapID()
                if not mapID then
                    cursorFS:SetText("")
                    playerFS:SetText("")
                    divider:Hide()
                    return
                end
                -- Player position (hidden in instances)
                local playerPos = C_Map.GetPlayerMapPosition(mapID, "player")
                local hasPlayer = false
                if playerPos then
                    local px, py = playerPos:GetXY()
                    if px and py and px > 0 and py > 0 then
                        playerFS:SetText("P: " .. format("%.0f, %.0f", px * 100, py * 100))
                        hasPlayer = true
                    end
                end
                if hasPlayer then
                    divider:Show()
                    playerFS:Show()
                else
                    divider:Hide()
                    playerFS:Hide()
                end

                local cText = "0, 0"
                local child = WorldMapFrame.ScrollContainer.Child
                if child and child:IsMouseOver() then
                    local cx, cy = child:GetSize()
                    if cx and cx > 0 and cy and cy > 0 then
                        local scale = child:GetEffectiveScale()
                        local left = child:GetLeft()
                        local top = child:GetTop()
                        if scale and left and top then
                            local curX, curY = GetCursorPosition()
                            local nx = (curX / scale - left) / cx
                            local ny = (top - curY / scale) / cy
                            if nx >= 0 and nx <= 1 and ny >= 0 and ny <= 1 then
                                cText = format("%.0f, %.0f", nx * 100, ny * 100)
                            end
                        end
                    end
                end

                cursorFS:SetText("C: " .. cText)
            end)
        end

        EllesmereUI._applyMapCoords = function()
            local enabled = EllesmereUIDB and EllesmereUIDB.mapCoords
            if enabled then
                CreateCoordFrame()
                if coordFrame then
                    local PP = EllesmereUI.PanelPP
                    local fp = EllesmereUI.GetFontPath("extras")
                    local outF = EllesmereUI.GetFontOutlineFlag("extras")
                    local useShadow = EllesmereUI.GetFontUseShadow("extras")
                    local sz = (EllesmereUIDB and EllesmereUIDB.mapCoordsTextSize) or 12
                    EllesmereUI.PrimeFontShadow(coordText.cursor, useShadow)
                    coordText.cursor:SetFont(fp, sz, outF)
                    EllesmereUI.PrimeFontShadow(coordText.player, useShadow)
                    coordText.player:SetFont(fp, sz, outF)
                    PP.Size(coordText.divider, 2, sz)
                    coordFrame:Show()
                end
            elseif coordFrame then
                coordFrame:Hide()
            end
        end

        -- WorldMapFrame is load-on-demand; hook when it loads
        if C_AddOns.IsAddOnLoaded("Blizzard_WorldMap") then
            EllesmereUI._applyMapCoords()
        else
            local loader = CreateFrame("Frame")
            loader:RegisterEvent("ADDON_LOADED")
            loader:SetScript("OnEvent", function(self, _, addonName)
                if addonName == "Blizzard_WorldMap" then
                    self:UnregisterEvent("ADDON_LOADED")
                    EllesmereUI._applyMapCoords()
                end
            end)
        end
    end
end

-------------------------------------------------------------------------------
--  Transparent World Map Sidebars: the black beside the maximized world map goes
--  to the chosen opacity (clear by default) and, with Click Through on
--  (mapSidebarsClickThrough, on by default), lets the mouse through to the
--  world. Blizzard only shows and hides BlackoutFrame, so the change holds
--  until turned off. Not offered on WoW Forever: Forever Essentials has its
--  own map background option there.
-------------------------------------------------------------------------------
if not EllesmereUI.IS_FOREVER then
    local loader
    local applied = false
    local mouseHeld = false
    local mouseWas

    function EllesmereUI._applyMapSidebars()
        local on = EllesmereUIDB and EllesmereUIDB.mapSidebarsClear == true
        if not (on or applied or mouseHeld or loader) then return end
        -- The world map loads on demand.
        if not C_AddOns.IsAddOnLoaded("Blizzard_WorldMap") then
            if on and not loader then
                loader = CreateFrame("Frame")
                loader:SetScript("OnEvent", function(self, _, name)
                    if name ~= "Blizzard_WorldMap" then return end
                    self:UnregisterEvent("ADDON_LOADED")
                    EllesmereUI._applyMapSidebars()
                end)
            end
            if on then loader:RegisterEvent("ADDON_LOADED") else loader:UnregisterEvent("ADDON_LOADED") end
            return
        end
        if not (on or applied or mouseHeld) then return end
        local b = WorldMapFrame.BlackoutFrame
        if not (b and b.Blackout) then return end
        -- The opacity applies at once, in combat too.
        b.Blackout:SetAlpha(on and (EllesmereUIDB.mapSidebarsOpacity or 0) / 100 or 1)
        applied = on
        local through = (on and EllesmereUIDB.mapSidebarsClickThrough ~= false) or false
        if through == mouseHeld then return end
        -- The frame's mouse changes hands out of combat only. The wheel already
        -- passes through: the frame never takes it.
        if InCombatLockdown() then
            ns.CombatQueue.Defer("MapSidebars", EllesmereUI._applyMapSidebars)
            return
        end
        if through then
            mouseWas = b:IsMouseEnabled()
            b:EnableMouse(false)
        else
            b:EnableMouse(mouseWas)
        end
        mouseHeld = through
    end
end

-------------------------------------------------------------------------------
--  Hide Error Messages -- hides red error lines ("Not enough rage", etc.)
--  while a keep list of useful errors stays up. Hidden message types go into
--  UIErrorsFrame's own per-type switch (SetMessageTypeEnabled), which Blizzard
--  checks before it adds a line or plays its sound, so a hidden error stays
--  silent. Never switched: the kept types, the voice chat window's types (that
--  window hands its errors to the frame itself, outside the frame's event
--  handler) and every type already hidden (Blizzard's defaults, other addons'
--  picks). The types the game sends as yellow info lines are left on too,
--  until one arrives as a red error while the option is on. While the switch
--  is in place, a listener on our own frame shows what a type switch cannot:
--  a kept error text under a switched-off type, and a yellow line of a
--  switched-off type. The switch entries are never written back during a
--  session (Blizzard's repeat-flash code would then run tainted), so turning
--  the option off takes effect at the next reload, which the options row
--  offers; nothing new is switched while the option is off. With the option
--  off at login nothing is written and nothing stays registered.
-------------------------------------------------------------------------------
do
    -- A text no line on screen can hold: asking Blizzard whether a type shows
    -- with it never flashes or refreshes a line already up.
    local PROBE = "\0"

    local active = false
    local switched = {}     -- [messageType] = true: switched off here
    local roleOf            -- [messageType] = "keep" | "info" | "voice"
    local throttled         -- [messageType] = true: a repeat refreshes the line
    local keepText          -- [message] = true: kept error texts
    local typeCount
    local f = CreateFrame("Frame")

    -- Reads every message type's name once. The client numbers its types
    -- from 1 with no gaps; the scan stops at the first index with no name.
    local function ScanTypes()
        local KEEP = {
            "ERR_INV_FULL", "ERR_QUEST_LOG_FULL", "ERR_RAID_GROUP_ONLY",
            "ERR_PARTY_LFG_BOOT_LIMIT", "ERR_PARTY_LFG_BOOT_NOT_ELIGIBLE_S",
            "ERR_PARTY_LFG_BOOT_DUNGEON_COMPLETE", "ERR_PARTY_LFG_BOOT_IN_PROGRESS",
            "ERR_PARTY_LFG_BOOT_LOOT_ROLLS", "ERR_PARTY_LFG_TELEPORT_IN_COMBAT",
            "ERR_PET_SPELL_DEAD", "ERR_PLAYER_DEAD", "ERR_ALREADY_PICKPOCKETED",
        }
        -- Sent as yellow UI_INFO_MESSAGE lines (quest progress, discoveries,
        -- trades, flight paths and the like). The switch is per type, not per
        -- event, so one of these is switched only once it arrives as a red
        -- error while the option is on.
        local INFO = {
            "ERR_TAXINOSUCHPATH", "ERR_TAXINOTENOUGHMONEY", "ERR_TAXITOOFARAWAY",
            "ERR_TAXINOVENDORNEARBY", "ERR_TAXINOTVISITED", "ERR_TAXIPLAYERMOVING",
            "ERR_TAXINOTSTANDING", "ERR_NEWTAXIPATH", "ERR_TRADE_CANCELLED",
            "ERR_TRADE_COMPLETE", "ERR_USE_SPELL_FOCUS",
            "ERR_QUEST_OBJECTIVE_COMPLETE_S", "ERR_QUEST_UNKNOWN_COMPLETE",
            "ERR_QUEST_ADD_KILL_SII", "ERR_QUEST_ADD_FOUND_SII",
            "ERR_QUEST_ADD_ITEM_SII", "ERR_QUEST_ADD_PLAYER_KILL_SII",
            "ERR_QUEST_PET_BATTLE_VICTORIES_PVP_II", "ERR_ZONE_EXPLORED",
            "ERR_DUEL_CANCELLED", "ERR_FISH_NOT_HOOKED", "ERR_FISH_ESCAPED",
            "ERR_SPELL_FAILED_NOTUNSHEATHED", "ERR_SPELL_FAILED_LEVEL_REQUIREMENT",
            "ERR_MAIL_SENT", "ERR_PVP_KILL_HONORABLE", "ERR_PVP_KILL_DISHONORABLE",
            "ERR_PVP_TOGGLE_ON", "ERR_PVP_TOGGLE_OFF", "ERR_PVP_WARMODE_TOGGLE_ON",
            "ERR_PVP_WARMODE_TOGGLE_OFF", "ERR_GROUP_JOIN_BATTLEGROUND_DESERTERS",
            "ERR_GROUP_JOIN_BATTLEGROUND_DEAD", "ERR_SOLO_JOIN_TRAINING_GROUND",
            "ERR_LFG_JOINED_TRAINING_GROUNDS_QUEUE", "ERR_BN_FRIEND_REQUEST_SENT",
            "ERR_BN_BROADCAST_THROTTLE", "ERR_BATTLETAG_FRIEND_SUCCESS",
            "ERR_REPORT_SUBMITTED_SUCCESSFULLY",
            "ERR_SUGGESTION_SUBMITTED_SUCCESSFULLY", "ERR_BUG_SUBMITTED_SUCCESSFULLY",
        }
        -- The types whose repeat of the same text refreshes the line already
        -- up instead of adding one (UIErrorsFrame's own list).
        local THROTTLED = {
            "ERR_SPELL_FAILED_TOTEMS", "ERR_SPELL_FAILED_EQUIPPED_ITEM",
            "ERR_SPELL_ALREADY_KNOWN_S", "ERR_SPELL_FAILED_SHAPESHIFT_FORM_S",
            "ERR_SPELL_FAILED_ALREADY_AT_FULL_MANA", "ERR_OUT_OF_MANA",
            "ERR_SPELL_OUT_OF_RANGE", "ERR_SPELL_FAILED_S", "ERR_SPELL_FAILED_REAGENTS",
            "ERR_SPELL_FAILED_REAGENTS_GENERIC", "ERR_SPELL_FAILED_NOTUNSHEATHED",
            "ERR_SPELL_UNLEARNED_S", "ERR_SPELL_FAILED_EQUIPPED_SPECIFIC_ITEM",
            "ERR_SPELL_FAILED_ALREADY_AT_FULL_POWER_S",
            "ERR_SPELL_FAILED_EQUIPPED_ITEM_CLASS_S",
            "ERR_SPELL_FAILED_ALREADY_AT_FULL_HEALTH", "ERR_SPELL_FAILED_CANT_FLY_HERE",
            "ERR_GENERIC_NO_VALID_TARGETS", "ERR_ITEM_COOLDOWN", "ERR_CANT_USE_ITEM",
            "ERR_SPELL_FAILED_ANOTHER_IN_PROGRESS",
        }
        local role, repeats = {}, {}
        keepText = {}
        for i = 1, #KEEP do
            local name = KEEP[i]
            role[name] = "keep"
            local text = _G[name]
            if type(text) == "string" then keepText[text] = true end
        end
        -- The pickpocket line arrives as a plain spell failure, so it is kept
        -- by its text alone.
        if type(SPELL_FAILED_TARGET_NO_POCKETS) == "string" then
            keepText[SPELL_FAILED_TARGET_NO_POCKETS] = true
        end
        for i = 1, #INFO do role[INFO[i]] = "info" end
        for i = 1, #THROTTLED do repeats[THROTTLED[i]] = true end
        roleOf, throttled = {}, {}
        local count = 0
        for i = 1, 8191 do
            local ok, name = pcall(GetGameMessageInfo, i)
            if not (ok and name) then break end
            roleOf[i] = role[name]
            throttled[i] = repeats[name]
            count = i
        end
        typeCount = count
        -- The voice chat window's types, from its own status-code map.
        if Voice_GetGameErrorFromStatusCode and Enum.VoiceChatStatusCode then
            for _, code in pairs(Enum.VoiceChatStatusCode) do
                local messageType = Voice_GetGameErrorFromStatusCode(code)
                if type(messageType) == "number" then roleOf[messageType] = "voice" end
            end
        end
    end

    -- Switches one type off when it shows now; a type already hidden keeps
    -- the entry it has.
    local function SwitchOff(frame, messageType)
        local ok, shown = pcall(frame.ShouldDisplayMessageType, frame, messageType, PROBE)
        if ok and shown then
            frame:SetMessageTypeEnabled(messageType, false)
            switched[messageType] = true
        end
    end

    -- Shows a line of a switched-off type as UIErrorsFrame does: a repeat of
    -- a throttled type only restarts the fade of the same line already up;
    -- anything else is added under its type with the type's voice or sound.
    -- Nothing is drawn while Blizzard holds its messages back, or once
    -- another addon has switched the type back on (Blizzard then drew the
    -- line itself).
    local function ShowLine(messageType, message, r, g, b)
        local frame = UIErrorsFrame
        local ok, shown = pcall(frame.ShouldDisplayMessageType, frame, messageType, PROBE)
        if not ok then return end
        if shown then
            switched[messageType] = nil
            return
        end
        if frame:GetMessagesSuppressed() then return end
        if throttled[messageType] then
            local fs = frame:GetFontStringByID(messageType)
            if fs then
                local text = fs:GetText()
                if not issecretvalue(text) and text == message then
                    frame:ResetMessageFadeByID(messageType)
                    return
                end
            end
        end
        frame:AddMessage(message, r, g, b, 1.0, messageType)
        local _, soundKitID, voiceID = GetGameMessageInfo(messageType)
        if voiceID then
            C_Sound.PlayVocalErrorSound(voiceID)
        elseif soundKitID then
            PlaySound(soundKitID)
        end
    end

    local function Enable()
        local frame = UIErrorsFrame
        if not (frame and frame.SetMessageTypeEnabled) then return end
        if not typeCount then ScanTypes() end
        for messageType = 1, typeCount do
            if not roleOf[messageType] then SwitchOff(frame, messageType) end
        end
        f:RegisterEvent("UI_ERROR_MESSAGE")
        f:RegisterEvent("UI_INFO_MESSAGE")
        active = true
    end

    -- Applies the option. Turning it off is left to the next reload: returns
    -- true while the option is off and the switch is still in place.
    local function ApplyHideErrorMessages()
        local on = EllesmereUIDB and EllesmereUIDB.hideErrorMessages
        if on and not active then Enable() end
        return (active and not on) and true or false
    end
    EllesmereUI._applyHideErrorMessages = ApplyHideErrorMessages

    f:SetScript("OnEvent", function(self, event, messageType, message)
        if event == "PLAYER_LOGIN" then
            self:UnregisterEvent("PLAYER_LOGIN")
            ApplyHideErrorMessages()
            return
        end
        if issecretvalue(messageType) or issecretvalue(message) then return end
        if switched[messageType] then
            if event == "UI_INFO_MESSAGE" then
                ShowLine(messageType, message, YELLOW_FONT_COLOR:GetRGB())
            elseif keepText[message] then
                ShowLine(messageType, message, RED_FONT_COLOR:GetRGB())
            end
        elseif event == "UI_ERROR_MESSAGE" and roleOf[messageType] == "info"
            and EllesmereUIDB and EllesmereUIDB.hideErrorMessages then
            -- An info type that came as a red error while the option is on:
            -- switched off too, so its later errors hide and its yellow lines
            -- come through ShowLine.
            SwitchOff(UIErrorsFrame, messageType)
        end
    end)
    f:RegisterEvent("PLAYER_LOGIN")
end

-------------------------------------------------------------------------------
--  Hide Tutorial Pop-ups
-------------------------------------------------------------------------------
do
    local function Enabled()
        return EllesmereUIDB and EllesmereUIDB.hideTutorials
    end

    -- "i" circles are MainHelpPlateButtons, fingerprinted by a mixin method;
    -- Blizzard_HelpPlate is load-on-demand, so resolve lazily and cache.
    local fingerprint
    local function GetFingerprint()
        if not fingerprint and MainHelpPlateButtonMixin then
            fingerprint = MainHelpPlateButtonMixin.ShowTooltip
        end
        return fingerprint
    end

    local hiddenByUs = setmetatable({}, { __mode = "k" })
    local function HideButton(btn)
        btn:SetAlpha(0)
        btn:EnableMouse(false)
        hiddenByUs[btn] = true
    end

    -- Hoisted out of the pcall: one reused function, not a closure per call
    -- (runs on each panel open and each HelpTip show).
    local function DoHideOpenTips()
        for tip in HelpTip.framePool:EnumerateActive() do
            if tip:IsShown() then
                local info = tip.info
                if info and info.cvarBitfield and info.bitfieldFlag then
                    EllesmereUI.SetCVarBitfield(info.cvarBitfield, info.bitfieldFlag, true, "EllesmereUIQoL")
                end
                tip:Hide()
            end
        end
    end
    local function HideOpenTips()
        if not (HelpTip and HelpTip.framePool and HelpTip.framePool.EnumerateActive) then return end
        pcall(DoHideOpenTips)
    end

    local HideButtonsUnder
    local function ScanChildren(depth, ...)
        for i = 1, select("#", ...) do
            HideButtonsUnder((select(i, ...)), depth)
        end
    end
    -- Some Blizzard frame trees refuse GetChildren from insecure code with a usage
    -- error (house editor list rows do). This walk runs inside a ShowUIPanel hooksecurefunc, so an uncaught
    -- error would abort the panel's caller. pcall per node: a refusing frame
    -- skips only its subtree, siblings still get scanned; ScanFrame is hoisted so pcall allocates nothing per node.
    local function ScanFrame(root, depth)
        ScanChildren(depth + 1, root:GetChildren())
    end
    -- scanCap: the deepest level a walk enters below its window (nil: the whole tree).
    local scanCap
    function HideButtonsUnder(root, depth)
        if not root then return end
        local fp = GetFingerprint()
        if not fp then return end
        depth = depth or 0
        if root.ShowTooltip == fp then HideButton(root) end
        if root.GetChildren and not (scanCap and depth >= scanCap) then pcall(ScanFrame, root, depth) end
    end

    -- A window's whole tree is walked on its first open only (the talent tree and
    -- the friends list hold thousands of frames, and the walk ran on every open).
    -- Blizzard declares each "i" button in its window's XML, built with the window,
    -- one or two levels below it; a later open walks those two levels alone.
    local SHALLOW = 2
    local scannedRoots = setmetatable({}, { __mode = "k" })
    local function ScanPanel(frame)
        if scannedRoots[frame] then
            scanCap = SHALLOW
            HideButtonsUnder(frame)
            scanCap = nil
        else
            scannedRoots[frame] = true
            HideButtonsUnder(frame)
        end
    end

    local function RestoreButtons()
        for btn in pairs(hiddenByUs) do
            btn:SetAlpha(1)
            btn:EnableMouse(true)
            hiddenByUs[btn] = nil
        end
        -- Turned on again, every window is walked whole at its next open.
        wipe(scannedRoots)
    end

    -- Core hooks (HelpTip + ShowUIPanel) install once, only via ApplyHideTutorials; each body also gates on Enabled().
    local coreHooked = false
    local function InstallCoreHooks()
        if coreHooked then return end
        coreHooked = true
        if HelpTip and HelpTip.Show then
            hooksecurefunc(HelpTip, "Show", function()
                if Enabled() then HideOpenTips() end
            end)
        end
        if ShowUIPanel then
            hooksecurefunc("ShowUIPanel", function(frame)
                if Enabled() and frame then
                    ScanPanel(frame)
                    HideOpenTips()
                end
            end)
        end
    end

    local tooltipHooked = false
    local function InstallTooltipHook()
        if tooltipHooked or not HelpPlateTooltip then return end
        tooltipHooked = true
        if HelpPlate and HelpPlate.ShowTutorialTooltip then
            hooksecurefunc(HelpPlate, "ShowTutorialTooltip", function()
                if Enabled() and HelpPlateTooltip then HelpPlateTooltip:Hide() end
            end)
        end
        if HelpPlateTooltip.Init then
            hooksecurefunc(HelpPlateTooltip, "Init", function(self)
                if Enabled() then self:Hide() end
            end)
        end
    end

    local weSetCVar = false
    -- fromCVar: the player (or another writer) just set showTutorials through
    -- Blizzard's Tutorials box; it already holds the value, so it is not written
    -- again (written through the recorder it would be filed as EUI's own).
    local function ApplyHideTutorials(fromCVar)
        if Enabled() then
            InstallCoreHooks()
            InstallTooltipHook()
            pcall(EllesmereUI.SetCVar, "hideHelptips", "1", "EllesmereUIQoL")
            if not fromCVar then pcall(EllesmereUI.SetCVar, "showTutorials", "0", "EllesmereUIQoL") end
            weSetCVar = true
            -- No global EnumerateFrames walk here (runs inside PLAYER_LOGIN): already-open
            -- panels pick up their "i" buttons on the next ShowUIPanel.
            HideOpenTips()
        else
            if weSetCVar then
                pcall(EllesmereUI.SetCVar, "hideHelptips", "0", "EllesmereUIQoL")
                if not fromCVar then pcall(EllesmereUI.SetCVar, "showTutorials", "1", "EllesmereUIQoL") end
                weSetCVar = false
            end
            RestoreButtons()
        end
    end
    EllesmereUI._applyHideTutorials = ApplyHideTutorials

    -- Blizzard's Settings > Interface > Tutorials checkbox is the showTutorials
    -- CVar. Following it keeps the two in step: ticking it shows tutorials
    -- (this option off), unticking it hides them (this option on). EUI's own
    -- writes land here too and return at the equality check. CVarCallbackRegistry
    -- calls this for showTutorials alone, through securecallfunction.
    local function OnShowTutorialsChanged(_, value)
        if not EllesmereUIDB then return end
        local hide = not (value == "1" or value == 1 or value == true)
        if (EllesmereUIDB.hideTutorials and true or false) == hide then return end
        EllesmereUIDB.hideTutorials = hide
        ApplyHideTutorials(true)
        EllesmereUI:RefreshPage()
    end
    if CVarCallbackRegistry and CVarCallbackRegistry.RegisterCallback then
        CVarCallbackRegistry:RegisterCallback("showTutorials", OnShowTutorialsChanged, "EllesmereUIQoL_HideTutorials")
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:RegisterEvent("ADDON_LOADED")
    f:SetScript("OnEvent", function(_, event, addon)
        if event == "ADDON_LOADED" then
            -- Gated: nothing is hooked while the feature is off.
            if addon == "Blizzard_HelpPlate" and Enabled() then
                InstallTooltipHook()
            end
            return
        end
        ApplyHideTutorials()  -- PLAYER_LOGIN
    end)
end

-------------------------------------------------------------------------------
--  Group Death Announcer -- shows a center-screen "<name> DIED!" alert on a
--  party/raid death. Midnight has no combat log, so deaths are detected by polling
--  group units for an alive->dead transition (feign/own death excluded). No ticker runs while off or solo.
--  Its settings and spot are per profile (EllesmereUI.QoLExtrasGet / QoLExtrasSet).
-------------------------------------------------------------------------------
do
    local POLL_INTERVAL = 0.35
    local alertOverlay
    local ticker
    local watcher
    local installed = false
    local deadState = {}   -- [guid] = true while dead/ghost, false while alive

    local DEFAULT_TEXT_SIZE = 34

    local ROLE_ICON_ATLAS = {
        TANK    = "UI-LFG-RoleIcon-Tank",
        HEALER  = "UI-LFG-RoleIcon-Healer",
        DAMAGER = "UI-LFG-RoleIcon-DPS",
    }
    local SKULL_ICON_MARKUP = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t"

    local function RoleIconEnabled()
        return EllesmereUI.QoLExtrasGet("groupDeathRoleIcon") and true or false
    end

    -- A missing, unknown or secret role keeps the skull.
    local function RoleIconMarkup(role, size)
        if not RoleIconEnabled() then return SKULL_ICON_MARKUP end
        role = EllesmereUI.PlainString(role)
        local atlas = role and ROLE_ICON_ATLAS[role]
        if not atlas then return SKULL_ICON_MARKUP end
        local px = math.floor(size * 0.5 + 0.5)
        return CreateAtlasMarkup(atlas, px, px)
    end

    -- The player's own role for the options previews: the assigned one, else
    -- (retail) the spec's. WoW Forever has no specs, so there only an
    -- assigned role shows, as in a real alert.
    local function PlayerRole()
        if not RoleIconEnabled() then return nil end
        local role = EllesmereUI.PlainString(UnitGroupRolesAssigned("player"))
        if (not role or role == "NONE") and not EllesmereUI.IS_FOREVER then
            local spec = C_SpecializationInfo.GetSpecialization()
            if spec then
                local _, _, _, _, specRole = C_SpecializationInfo.GetSpecializationInfo(spec)
                role = EllesmereUI.PlainString(specRole) or role
            end
        end
        return role
    end

    -- Configured font size + saved position (default center-top).
    local function ApplyOverlaySettings()
        if not alertOverlay then return end
        local fontPath = (EllesmereUI.GetFontPath("extras"))
            or EllesmereUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF"
        -- Always keep an outline so the alert stays readable over any background.
        local outline = (EllesmereUI.GetFontOutlineFlag("extras")) or ""
        if not outline:find("OUTLINE") then
            outline = (outline == "") and "OUTLINE" or (outline .. ", OUTLINE")
        end
        local size = EllesmereUI.QoLExtrasGet("groupDeathTextSize") or DEFAULT_TEXT_SIZE
        -- A font family: the alert shows a group member's name, in any script
        EllesmereUI.SetFontFamily(alertOverlay._text, fontPath, size, outline, false)
        -- Keep the frame (and unlock-mode mover) sized to the alert text, not a fixed wide box.
        alertOverlay:SetSize(size * 7, size + 14)

        alertOverlay:ClearAllPoints()
        local pos = EllesmereUI.QoLExtrasGet("groupDeathAlertPos")
        if pos and pos.point then
            alertOverlay:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
        else
            alertOverlay:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
        end
    end

    local function CreateAlertOverlay()
        if alertOverlay then return end

        alertOverlay = CreateFrame("Frame", nil, UIParent)
        alertOverlay:SetSize(240, 50)
        alertOverlay:SetFrameStrata("HIGH")
        alertOverlay:SetFrameLevel(60)
        alertOverlay:EnableMouse(false)
        alertOverlay:SetMouseClickEnabled(false)

        local fs = alertOverlay:CreateFontString(nil, "OVERLAY")
        fs:SetPoint("CENTER")
        alertOverlay._text = fs
        ApplyOverlaySettings()

        -- Quick fade-in, brief hold, fade-out; hide when finished.
        local ag = alertOverlay:CreateAnimationGroup()
        local fadeIn = ag:CreateAnimation("Alpha")
        fadeIn:SetFromAlpha(0); fadeIn:SetToAlpha(1); fadeIn:SetDuration(0.15); fadeIn:SetOrder(1)
        local hold = ag:CreateAnimation("Alpha")
        hold:SetFromAlpha(1); hold:SetToAlpha(1); hold:SetDuration(1.6); hold:SetOrder(2)
        local fadeOut = ag:CreateAnimation("Alpha")
        fadeOut:SetFromAlpha(1); fadeOut:SetToAlpha(0); fadeOut:SetDuration(0.6); fadeOut:SetOrder(3)
        ag:SetScript("OnFinished", function() alertOverlay:Hide() end)
        alertOverlay._ag = ag

        alertOverlay:SetScript("OnHide", function() ag:Stop() end)
        alertOverlay:Hide()
    end

    local function ShowAlert(name, classToken, role)
        if not name then return end
        CreateAlertOverlay()
        ApplyOverlaySettings()

        local colored = name
        local c = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
        if c then
            colored = "|c" .. (c.colorStr or "ffffffff") .. name .. "|r"
        end
        local size = EllesmereUI.QoLExtrasGet("groupDeathTextSize") or DEFAULT_TEXT_SIZE
        local icon = RoleIconMarkup(role, size)
        alertOverlay._text:SetText(icon .. " " .. EllesmereUI.Lf("%1$s |cffff2020DIED!|r", colored))

        alertOverlay._ag:Stop()
        alertOverlay:SetAlpha(1)
        alertOverlay:Show()
        alertOverlay._ag:Play()
    end

    -- Configurable death alert sound (default "none"): cog dropdown lists
    -- bundled + SharedMedia sounds. Played on "Master" to stay audible with a
    -- low SFX slider; tables exposed on EllesmereUI for the options dropdown.
    local GROUP_DEATH_SOUND_PATHS, GROUP_DEATH_SOUND_NAMES, GROUP_DEATH_SOUND_ORDER =
        EllesmereUI.BuildAlertSoundTables()
    -- SharedMedia sounds append at PLAYER_LOGIN (boot frame below), not here:
    -- this do-block runs at addon load, before other addons register their
    -- LibSharedMedia sounds. Tables exposed now by reference, so the append fills the same ones options reads.
    EllesmereUI._groupDeathSoundPaths = GROUP_DEATH_SOUND_PATHS
    EllesmereUI._groupDeathSoundNames = GROUP_DEATH_SOUND_NAMES
    EllesmereUI._groupDeathSoundOrder = GROUP_DEATH_SOUND_ORDER

    local function PlayDeathSound()
        local key = EllesmereUI.QoLExtrasGet("groupDeathSoundKey")
        if not key or key == "none" then return end
        local path = GROUP_DEATH_SOUND_PATHS[key]
        if path then PlaySoundFile(path, "Master") end
    end

    local function ForEachGroupUnit(fn)
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do
                local u = "raid" .. i
                if UnitExists(u) and not UnitIsUnit(u, "player") then fn(u) end
            end
        elseif IsInGroup() then
            for i = 1, 4 do
                local u = "party" .. i
                if UnitExists(u) then fn(u) end
            end
        end
    end

    -- Minimum gap between death sounds. On a wipe many die within/across polls,
    -- firing once per corpse; the cooldown collapses the burst into one sound.
    -- Applied only in groups larger than 5 (parties are sparse enough).
    local SOUND_COOLDOWN = 3.0
    local COOLDOWN_MIN_GROUP = 5
    local lastSoundTime = 0

    local function TryPlayDeathSound()
        if GetNumGroupMembers() > COOLDOWN_MIN_GROUP then
            local now = GetTime()
            if now - lastSoundTime < SOUND_COOLDOWN then return end
            lastSoundTime = now
        end
        PlayDeathSound()
    end

    local function Poll()
        if not EllesmereUI.QoLExtrasGet("announceGroupDeaths") then return end
        local seen = {}
        local newlyDeadName, newlyDeadClass, newlyDeadUnit, newlyDeadCount
        ForEachGroupUnit(function(u)
            local guid = UnitGUID(u)
            if not guid then return end
            seen[guid] = true
            if not UnitIsConnected(u) then return end
            local dead = (UnitIsDeadOrGhost(u) and not UnitIsFeignDeath(u)) and true or false
            -- prev == false means we previously saw this unit alive; a nil prev
            -- (first sighting/rejoin) primes state silently so an already-dead member at start is never announced.
            if deadState[guid] == false and dead then
                local _, classToken = UnitClass(u)
                newlyDeadName = UnitName(u)
                newlyDeadClass = classToken
                newlyDeadUnit = u
                newlyDeadCount = (newlyDeadCount or 0) + 1
            end
            deadState[guid] = dead
        end)
        for guid in pairs(deadState) do
            if not seen[guid] then deadState[guid] = nil end
        end
        -- One alert per poll (extra ShowAlert calls would just clobber each other) and at most one throttled sound.
        if newlyDeadCount then
            -- The role is read only for the death that shows, and only with Role Icon on.
            local role = RoleIconEnabled() and UnitGroupRolesAssigned(newlyDeadUnit) or nil
            ShowAlert(newlyDeadName, newlyDeadClass, role)
            TryPlayDeathSound()
        end
    end

    local function StartTicker()
        if ticker then return end
        wipe(deadState)
        Poll()  -- prime alive/dead state without announcing
        ticker = C_Timer.NewTicker(POLL_INTERVAL, Poll)
    end

    local function StopTicker()
        if ticker then ticker:Cancel(); ticker = nil end
        wipe(deadState)
        if alertOverlay then alertOverlay:Hide() end
    end

    local function UpdateActive()
        if EllesmereUI.QoLExtrasGet("announceGroupDeaths") and IsInGroup() then
            StartTicker()
        else
            StopTicker()
        end
    end

    local function ApplyAnnounceGroupDeaths()
        local on = EllesmereUI.QoLExtrasGet("announceGroupDeaths")
        if on and not installed then
            watcher:RegisterEvent("GROUP_ROSTER_UPDATE")
            watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
            installed = true
        elseif not on and installed then
            watcher:UnregisterAllEvents()
            installed = false
        end
        UpdateActive()
    end
    EllesmereUI._applyAnnounceGroupDeaths = ApplyAnnounceGroupDeaths

    -- Fires a sample alert (with sound) so the look/sound can be checked without a real death; uses your own name/class as preview text.
    EllesmereUI._announceGroupDeathsPreview = function()
        local _, classToken = UnitClass("player")
        ShowAlert(UnitName("player"), classToken, PlayerRole())
        PlayDeathSound()
    end

    -- Visual-only preview (used by the Text Size slider so dragging it doesn't repeatedly fire the sound).
    EllesmereUI._groupDeathShowVisual = function()
        local _, classToken = UnitClass("player")
        ShowAlert(UnitName("player"), classToken, PlayerRole())
    end

    EllesmereUI._groupDeathPlaySound = PlayDeathSound

    -- Re-apply font size and position to an alert that has been built (the Text Size sliders, a
    -- profile switch). One never shown is not built here: it takes its settings as it first shows.
    EllesmereUI._applyGroupDeathAlert = ApplyOverlaySettings

    -- Register the alert with Unlock Mode so its position can be dragged.
    C_Timer.After(2, function()
        if not (EllesmereUI and EllesmereUI.RegisterUnlockElements) then return end
        local MK = EllesmereUI.MakeUnlockElement
        if not MK then return end
        EllesmereUI:RegisterUnlockElements({
            MK({
                key      = "EUI_GroupDeathAlert",
                label    = "Group Death Alert",
                group    = "Quality of Life",
                order    = 720,
                noResize = true,
                isHidden = function()
                    return not EllesmereUI.QoLExtrasGet("announceGroupDeaths")
                end,
                getFrame = function()
                    CreateAlertOverlay()
                    return alertOverlay
                end,
                getSize = function()
                    local size = EllesmereUI.QoLExtrasGet("groupDeathTextSize") or DEFAULT_TEXT_SIZE
                    return size * 7, size + 14
                end,
                savePos = function(_, point, relPoint, x, y)
                    if not point then return end
                    EllesmereUI.QoLExtrasSet("groupDeathAlertPos", { point = point, relPoint = relPoint, x = x, y = y })
                    if alertOverlay and not EllesmereUI._unlockActive then
                        ApplyOverlaySettings()
                    end
                end,
                loadPos = function()
                    local pos = EllesmereUI.QoLExtrasGet("groupDeathAlertPos")
                    if pos and pos.point then return pos end
                    return { point = "CENTER", relPoint = "CENTER", x = 0, y = 180 }
                end,
                clearPos = function()
                    EllesmereUI.QoLExtrasSet("groupDeathAlertPos", false)
                    if alertOverlay then ApplyOverlaySettings() end
                end,
                applyPos = function()
                    CreateAlertOverlay()
                    ApplyOverlaySettings()
                end,
            }),
        })
    end)

    watcher = CreateFrame("Frame")
    watcher:SetScript("OnEvent", function() UpdateActive() end)

    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        -- Append now, at login, once other addons have registered theirs (same
        -- timing as Chat's whisper-sound dropdown). Idempotent: skips keys
        -- already present; the tables are the same ones options and PlayDeathSound read.
        EllesmereUI.AppendSharedMediaSounds(
            GROUP_DEATH_SOUND_PATHS, GROUP_DEATH_SOUND_NAMES, GROUP_DEATH_SOUND_ORDER)
        if EllesmereUI.QoLExtrasGet("announceGroupDeaths") then
            ApplyAnnounceGroupDeaths()
        end
    end)
end

-------------------------------------------------------------------------------
--  Combat Alert -- center-screen text on PLAYER_REGEN_DISABLED/ENABLED. Each
--  transition has its own text/color (custom or class color); one Text Size
--  applies to both. "Show On" selects enter/leave/both. The text is drawn by
--  the shared alert anchor (EllesmereUIQoL_Alerts.lua), which also owns the
--  Unlock Mode position. No events registered unless enabled. Its settings are
--  per profile (EllesmereUI.QoLExtrasGet / QoLExtrasSet), as every alert's are.
-------------------------------------------------------------------------------
do
    local watcher
    local installed = false

    local DEFAULTS = {
        enterText  = "+Combat",
        leaveText  = "-Combat",
        enterColor = { r = 1.00, g = 1.00, b = 1.00 },
        leaveColor = { r = 1.00, g = 1.00, b = 1.00 },
    }

    -- Effective color for a transition: player's class color when the class-color toggle is on, else the stored custom color.
    local function ResolveColor(which)
        local Get = EllesmereUI.QoLExtrasGet
        local useClass = Get(which == "leave" and "combatAlertLeaveUseClassColor" or "combatAlertEnterUseClassColor")
        if useClass then
            local _, classToken = UnitClass("player")
            local c = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
            if c then return c.r, c.g, c.b end
        end
        local c = Get(which == "leave" and "combatAlertLeaveColor" or "combatAlertEnterColor")
            or (which == "leave" and DEFAULTS.leaveColor or DEFAULTS.enterColor)
        return c.r, c.g, c.b
    end

    local function AlertText(which)
        if which == "leave" then
            return EllesmereUI.QoLExtrasGet("combatAlertLeaveText") or DEFAULTS.leaveText
        end
        return EllesmereUI.QoLExtrasGet("combatAlertEnterText") or DEFAULTS.enterText
    end

    local function ShowAlert(which, preview)
        local r, g, b = ResolveColor(which)
        EllesmereUI.Alerts.Line("combat").Show(AlertText(which), r, g, b, preview)
    end

    local function OnCombatEvent(_, event)
        if not EllesmereUI.QoLExtrasGet("combatAlertEnabled") then return end
        local mode = EllesmereUI.QoLExtrasGet("combatAlertMode") or "both"
        if event == "PLAYER_REGEN_DISABLED" then
            if mode ~= "leave" then ShowAlert("enter") end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if mode ~= "enter" then ShowAlert("leave") end
        end
    end

    local function ApplyCombatAlert()
        local on = EllesmereUI.QoLExtrasGet("combatAlertEnabled")
        if on and not installed then
            watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
            watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
            installed = true
        elseif not on and installed then
            watcher:UnregisterAllEvents()
            installed = false
            EllesmereUI.Alerts.Hide("combat")
        end
        EllesmereUI.Alerts.Refresh()
    end
    EllesmereUI._applyCombatAlert = ApplyCombatAlert

    -- Fires a sample alert for the given transition so the look can be checked from the options cog without a real combat change.
    EllesmereUI._combatAlertPreview = function(which) ShowAlert(which, true) end

    -- Re-apply size/position (called from the Text Size slider).
    EllesmereUI._applyCombatAlertFrame = function() EllesmereUI.Alerts.Refresh() end

    watcher = CreateFrame("Frame")
    watcher:SetScript("OnEvent", OnCombatEvent)

    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        if EllesmereUI.QoLExtrasGet("combatAlertEnabled") then
            ApplyCombatAlert()
        end
    end)
end

-------------------------------------------------------------------------------
--  Target Distance Text -- floating distance text for the target, movable in
--  Unlock Mode. Default format is the item-ladder bracket ("30-35"); optional
--  "30+" (spell-ladder lower bound) or "30" (minimum yards). Answers come from
--  the shared engine (EllesmereUI_Range.lua), activated only while enabled. Color by yard bracket. Off by default.
--  Its settings (the switch, format, alignment, size, strata and position) are per profile,
--  through the extras store the FPS counter and Secondary Stats use: a profile that never
--  set a key reads the account-wide value saved before the text followed profiles.
-------------------------------------------------------------------------------
do
    local Get, Set = EllesmereUI.QoLExtrasGet, EllesmereUI.QoLExtrasSet
    local distFrame
    local drv
    local evt
    local installed = false
    local acc = 0
    local DEFAULT_TEXT_SIZE = 18
    local DEFAULT_FORMAT = "range" -- "range" (30-35) | "plus" (30+) | "min" (30)
    local DEFAULT_ALIGN = "CENTER" -- "LEFT" | "CENTER" | "RIGHT"
    local DEFAULT_POS = { point = "CENTER", relPoint = "CENTER", x = 0, y = 120 }

    local function GetFormat()
        local f = Get("targetDistanceFormat")
        if f == "plus" or f == "min" or f == "range" then return f end
        return DEFAULT_FORMAT
    end

    local function GetAlign()
        local a = Get("targetDistanceAlign")
        if a == "LEFT" or a == "CENTER" or a == "RIGHT" then return a end
        return DEFAULT_ALIGN
    end

    local function ColorForYards(yards)
        if yards <= 8 then
            return 0.30, 0.95, 0.40
        elseif yards <= 15 then
            return 0.85, 0.95, 0.25
        elseif yards <= 25 then
            return 1.00, 0.85, 0.20
        elseif yards <= 40 then
            return 1.00, 0.55, 0.15
        end
        return 0.95, 0.25, 0.20
    end

    local function FormatDistance(fmt, minY, maxY)
        -- Ladder rungs carry the spell's raw range (a float for some spells); the text shows whole yards.
        if minY then minY = math.floor(minY) end
        if maxY then maxY = math.floor(maxY) end
        if fmt == "plus" then
            if not minY or minY <= 0 then return nil end
            return minY .. "+"
        elseif fmt == "min" then
            if not minY or minY <= 0 then return nil end
            return tostring(minY)
        end
        -- range (default): "30-35", or "80+" beyond the last rung; inside the closest check shows "1-X" (familiar melee band) not "0-X".
        if maxY then
            local lo = (minY and minY > 0) and minY or 1
            return lo .. "-" .. maxY
        end
        if minY and minY >= 80 then
            return "80+"
        end
        if minY and minY > 0 then
            return minY .. "+"
        end
        return nil
    end

    local function ResolveDisplay(unit)
        local fmt = GetFormat()
        if fmt == "plus" then
            local lower = EllesmereUI.Range_LowerBound(unit)
            -- Inside the shortest spell rung the item ladder answers, from 5 yd up: its
            -- 2-4 yd rungs would read inside melee range.
            if not lower or lower <= 0 then
                lower = EllesmereUI.Range_ItemBracket(unit)
                if not lower or lower < 5 then return nil end
            end
            return FormatDistance("plus", lower, nil), lower
        end
        local minY, maxY = EllesmereUI.Range_ItemBracket(unit)
        if minY == nil then return nil end
        local text = FormatDistance(fmt, minY, maxY)
        if not text then return nil end
        local colorY = maxY or minY
        return text, colorY
    end

    local function SampleForFormat()
        local fmt = GetFormat()
        if fmt == "plus" then return "30+", 30 end
        if fmt == "min" then return "30", 30 end
        return "25-30", 25
    end

    local function ApplyFrameSettings()
        if not distFrame then return end
        local fontPath = (EllesmereUI.GetFontPath("extras"))
            or EllesmereUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF"
        local outline = (EllesmereUI.GetFontOutlineFlag("extras")) or ""
        if not outline:find("OUTLINE") then
            outline = (outline == "") and "OUTLINE" or (outline .. ", OUTLINE")
        end
        local size = Get("targetDistanceTextSize") or DEFAULT_TEXT_SIZE
        -- HIGH = the pre-setting strata, so existing installs keep their look; the
        -- setting is the opt-in to sit lower (e.g. under the bank window).
        local strata = Get("targetDistanceStrata") or "HIGH"
        local align = GetAlign()
        distFrame._text:SetFont(fontPath, size, outline)
        distFrame._text:SetJustifyH(align)
        distFrame._text:ClearAllPoints()
        distFrame._text:SetPoint(align, distFrame, align, 0, 0)
        distFrame:SetFrameStrata(strata)
        distFrame:SetSize(size * 5, size + 10)

        -- Unlock Mode owns anchors while dragging, or when Anchor-to places it.
        if EllesmereUI._unlockActive then return end
        if EllesmereUI.UnlockAnchorPlaces("EUI_TargetDistance", distFrame) then return end

        distFrame:ClearAllPoints()
        local pos = Get("targetDistancePos")
        if pos and pos.point then
            distFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
        else
            distFrame:SetPoint(DEFAULT_POS.point, UIParent, DEFAULT_POS.relPoint, DEFAULT_POS.x, DEFAULT_POS.y)
        end
    end

    local function CreateDistFrame()
        if distFrame then return end
        distFrame = CreateFrame("Frame", nil, UIParent)
        distFrame:SetSize(100, 28)
        distFrame:SetFrameLevel(55)
        distFrame:EnableMouse(false)
        distFrame:SetMouseClickEnabled(false)
        local fs = distFrame:CreateFontString(nil, "OVERLAY")
        fs:SetPoint("CENTER", distFrame, "CENTER", 0, 0)
        fs:SetJustifyH("CENTER")
        distFrame._text = fs
        ApplyFrameSettings()
        distFrame:Hide()
    end

    local function ShowSample()
        CreateDistFrame()
        ApplyFrameSettings()
        local text, colorY = SampleForFormat()
        distFrame._text:SetText(text)
        distFrame._text:SetTextColor(ColorForYards(colorY))
        distFrame:SetAlpha(1)
        distFrame:Show()
    end

    -- The switch as last read (ReadEnabled: login, the options, a profile switch, the
    -- module reset), so the driver's per-frame gate never asks the settings store.
    local enabled = false
    local function ReadEnabled()
        enabled = Get("targetDistanceEnabled") and true or false
        return enabled
    end
    local function IsEnabled()
        return enabled
    end

    local Tick -- forward decl for StartDriver closures

    local function StopDriver()
        EllesmereUI.Range_SetActive("qolTargetDistance", false)
        if evt then evt:UnregisterAllEvents() end
        if drv then
            drv:SetScript("OnUpdate", nil)
            drv:Hide()
        end
        installed = false
        acc = 0
        if distFrame then distFrame:Hide() end
    end

    local function StartDriver()
        if not drv then
            drv = CreateFrame("Frame")
            drv:Hide()
        end
        if not evt then
            evt = CreateFrame("Frame")
            evt:SetScript("OnEvent", function()
                if not IsEnabled() then return end
                Tick()
            end)
        end
        drv:SetScript("OnUpdate", function(_, dt)
            if not IsEnabled() then return end
            acc = acc + dt
            if acc < 0.2 then return end
            acc = 0
            Tick()
        end)
        evt:RegisterEvent("PLAYER_TARGET_CHANGED")
        -- Ladder builds and invalidation live in the shared range engine.
        EllesmereUI.Range_SetActive("qolTargetDistance", true)
        drv:Show()
        installed = true
    end

    Tick = function()
        if not IsEnabled() then return end
        if EllesmereUI._unlockActive then
            ShowSample()
            return
        end
        if not UnitExists("target") then
            if distFrame then distFrame:Hide() end
            return
        end
        local text, colorY = ResolveDisplay("target")
        if not text then
            if distFrame then distFrame:Hide() end
            return
        end
        CreateDistFrame()
        ApplyFrameSettings()
        distFrame._text:SetText(text)
        distFrame._text:SetTextColor(ColorForYards(colorY))
        distFrame:Show()
    end

    local function ApplyTargetDistance()
        if ReadEnabled() then
            if not installed then StartDriver() end
            Tick()
            if distFrame then ApplyFrameSettings() end
        else
            StopDriver()
        end
    end
    EllesmereUI._applyTargetDistance = ApplyTargetDistance

    EllesmereUI._applyTargetDistanceFrame = function()
        if not IsEnabled() then return end
        CreateDistFrame()
        ApplyFrameSettings()
        Tick()
    end

    C_Timer.After(2, function()
        if not (EllesmereUI and EllesmereUI.RegisterUnlockElements) then return end
        local MK = EllesmereUI.MakeUnlockElement
        if not MK then return end
        EllesmereUI:RegisterUnlockElements({
            MK({
                key      = "EUI_TargetDistance",
                label    = "Target Distance",
                group    = "Quality of Life",
                order    = 722,
                noResize = true,
                isHidden = function()
                    return not IsEnabled()
                end,
                getFrame = function()
                    if not IsEnabled() then return nil end
                    CreateDistFrame()
                    if EllesmereUI._unlockActive then ShowSample() end
                    return distFrame
                end,
                getSize = function()
                    local size = Get("targetDistanceTextSize") or DEFAULT_TEXT_SIZE
                    return size * 5, size + 10
                end,
                savePos = function(_, point, relPoint, x, y)
                    if not point then return end
                    Set("targetDistancePos", { point = point, relPoint = relPoint, x = x, y = y })
                    if distFrame and not EllesmereUI._unlockActive then
                        ApplyFrameSettings()
                    end
                end,
                loadPos = function()
                    local pos = Get("targetDistancePos")
                    if pos and pos.point then return pos end
                    return { point = DEFAULT_POS.point, relPoint = DEFAULT_POS.relPoint, x = DEFAULT_POS.x, y = DEFAULT_POS.y }
                end,
                clearPos = function()
                    -- false, not nil: an unset key would read the old account-wide spot.
                    Set("targetDistancePos", false)
                    if distFrame then ApplyFrameSettings() end
                end,
                applyPos = function()
                    if not IsEnabled() then return end
                    CreateDistFrame()
                    ApplyFrameSettings()
                    if EllesmereUI._unlockActive then ShowSample() end
                end,
            }),
        })
    end)

    -- One-shot login: only starts the driver when the option is already on.
    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        self:SetScript("OnEvent", nil)
        if ReadEnabled() then ApplyTargetDistance() end
    end)
end

-------------------------------------------------------------------------------
--  Hide Item Transforms -- cancels cosmetic transform auras (profession gear,
--  holiday costumes, toys, consumables) as soon as they land. CancelUnitBuff is
--  blocked in combat, so mid-fight transforms sweep on the next PLAYER_REGEN_ENABLED.
--  The fishing outfit aura persists for the channel's duration, so it's cleared
--  on channel-stop instead. No events registered unless on AND something's included.
-------------------------------------------------------------------------------
do
    local CATEGORY_ORDER = { "professions", "holiday", "toys", "items" }
    local CATEGORY_LABEL = {
        professions = "Profession Gear",
        holiday     = "Holiday Costumes",
        toys        = "Toys",
        items       = "Consumables & Items",
    }

    -- Each entry: stable settings key, category, display label, aura spell IDs.
    -- Fishing lists no aura IDs -- the channel-stop watcher below owns it.
    local TRANSFORMS = {
        -- Profession gear
        { key = "blacksmithing",  cat = "professions", label = "Blacksmithing",  ids = { 388658 } },
        { key = "jewelcrafting",  cat = "professions", label = "Jewelcrafting",  ids = { 394015 } },
        { key = "tailoring",      cat = "professions", label = "Tailoring",      ids = { 391312 } },
        { key = "engineering",    cat = "professions", label = "Engineering",    ids = { 394007 } },
        { key = "enchanting",     cat = "professions", label = "Enchanting",     ids = { 394008 } },
        { key = "alchemy",        cat = "professions", label = "Alchemy",        ids = { 394003 } },
        { key = "inscription",    cat = "professions", label = "Inscription",    ids = { 394016 } },
        { key = "leatherworking", cat = "professions", label = "Leatherworking", ids = { 394001 } },
        { key = "herbalism",      cat = "professions", label = "Herbalism",      ids = { 394005 } },
        { key = "mining",         cat = "professions", label = "Mining",         ids = { 394006 } },
        { key = "skinning",       cat = "professions", label = "Skinning",       ids = { 394011 } },
        { key = "cooking",        cat = "professions", label = "Cooking (Chef's Hat)", ids = { 391775 } },
        { key = "fishing",        cat = "professions", label = "Fishing",        ids = {} },

        -- Holiday costumes
        { key = "lantern",    cat = "holiday", label = "Weighted Jack-o'-Lantern", ids = { 44212 } },
        { key = "hallowed",   cat = "holiday", label = "Hallowed Wand", ids = {
            172010, 218132, 191703, 24732, 191210, 172015, 24735, 24736, 191698, 191700,
            172008, 24712, 24713, 191701, 191211, 24710, 24711, 191686, 191688, 24708,
            24709, 173958, 173959, 191682, 191683, 24723, 191702, 172003, 172020, 191208, 24740,
        } },
        { key = "noblebunny", cat = "holiday", label = "Noblegarden Bunny", ids = { 61734, 61716 } },
        { key = "turkey",     cat = "holiday", label = "Pilgrim's Turkey", ids = { 61781 } },

        -- Toys
        { key = "aqir",       cat = "toys", label = "Aqir Egg Cluster",          ids = { 318452 } },
        { key = "atomic",     cat = "toys", label = "Atomically Recalibrator",   ids = { 399502 },  defaultOff = true },
        { key = "atomgoblin", cat = "toys", label = "Atomically Regoblinator",   ids = { 1215363 }, defaultOff = true },
        { key = "blight",     cat = "toys", label = "Detoxified Blight Grenade", ids = { 290224 } },
        { key = "witch",      cat = "toys", label = "Lucille's Sewing Needle",   ids = { 279509 } },
        { key = "spraybots",  cat = "toys", label = "Spraybots",                 ids = { 301892, 301893, 301894 } },

        -- Consumables & items
        { key = "pickaxe",      cat = "items", label = "Cursed Pickaxe",      ids = { 454405 } },
        { key = "noggenfogger", cat = "items", label = "Noggenfogger Elixir", ids = { 16593, 1223630, 16595, 1223629, 1223631 } },
        { key = "prism",        cat = "items", label = "Reflecting Prism",    ids = { 163267 } },
    }

    -- Runtime lookup: [spellID] = true for every included transform.
    local cTable = {}

    -- Per-key default: included unless defaultOff; picker stores only values that differ from default, so nil = default.
    local ITEM_DEFAULT = {}
    for _, item in ipairs(TRANSFORMS) do
        ITEM_DEFAULT[item.key] = not item.defaultOff
    end

    local function ItemEnabled(key)
        local t = EllesmereUIDB and EllesmereUIDB.hideTransformItems
        local v = t and t[key]
        if v ~= nil then return v end
        return ITEM_DEFAULT[key] ~= false
    end

    local function RebuildList()
        wipe(cTable)
        if not (EllesmereUIDB and EllesmereUIDB.hideTransforms) then return end
        for _, item in ipairs(TRANSFORMS) do
            if ItemEnabled(item.key) then
                for _, id in ipairs(item.ids) do cTable[id] = true end
            end
        end
    end

    local auraFrame = CreateFrame("Frame")

    -- Index scans hard-error while aura restrictions are active (M+/raids, even
    -- out of combat); cosmetic transforms just skip there, re-running on the next event outside.
    local function AurasRestricted()
        local AK = EllesmereUI and EllesmereUI.AuraKit
        if AK and AK.AurasRestricted then return AK.AurasRestricted() end
        return false
    end

    -- Sweep current buffs, canceling any included transform. Descending so a cancel (shifts later indices down) can't skip a match.
    local function CancelMatching(force)
        if not (C_UnitAuras and C_UnitAuras.GetBuffDataByIndex) then return end
        if not force and UnitAffectingCombat("player") then return end
        if AurasRestricted() then return end
        for i = 40, 1, -1 do
            local data = C_UnitAuras.GetBuffDataByIndex("player", i)
            if data then
                local spellID = data.spellId
                if spellID and not (issecretvalue and issecretvalue(spellID)) and cTable[spellID] then
                    CancelUnitBuff("player", i)
                end
            end
        end
    end

    auraFrame:SetScript("OnEvent", function(_, event, _, updateInfo)
        if event == "PLAYER_REGEN_ENABLED" then
            -- Combat just ended: clear anything that landed while locked.
            CancelMatching(true)
            return
        end
        -- UNIT_AURA (player only, via RegisterUnitEvent). The payload (and its fields) can be secret in
        -- restricted content -- boolean use of a secret errors, so bail rather than error the sweep.
        if not updateInfo then return end
        if issecretvalue and issecretvalue(updateInfo) then return end
        local isFull = updateInfo.isFullUpdate
        if isFull ~= nil and issecretvalue and issecretvalue(isFull) then return end
        if isFull then
            CancelMatching(false)
        elseif updateInfo.addedAuras then
            for _, aura in ipairs(updateInfo.addedAuras) do
                local spellID = aura.spellId
                if spellID and not (issecretvalue and issecretvalue(spellID)) and cTable[spellID] then
                    CancelMatching(false)
                    break
                end
            end
        end
    end)

    -- Fishing outfit: aura 394009 sticks while the fishing channel (131476) runs,
    -- so it's cleared on channel-stop. Registered only while on and Fishing is included.
    local fishFrame = CreateFrame("Frame")
    fishFrame:SetScript("OnEvent", function(_, _, _, _, spellID)
        if issecretvalue and issecretvalue(spellID) then return end
        if spellID ~= 131476 then return end
        if UnitAffectingCombat("player") then return end
        if not (C_UnitAuras and C_UnitAuras.GetBuffDataByIndex) then return end
        if AurasRestricted() then return end
        for i = 40, 1, -1 do
            local data = C_UnitAuras.GetBuffDataByIndex("player", i)
            if data then
                local sid = data.spellId
                if sid and not (issecretvalue and issecretvalue(sid)) and sid == 394009 then
                    CancelUnitBuff("player", i)
                end
            end
        end
    end)

    -- (Re)decide which events are hooked. Nothing registers unless on AND
    -- something's included, so a disabled feature costs zero: handlers are never installed.
    local function ApplyHideTransforms()
        RebuildList()
        local on = EllesmereUIDB and EllesmereUIDB.hideTransforms

        if on and next(cTable) ~= nil then
            auraFrame:RegisterUnitEvent("UNIT_AURA", "player")
            auraFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
            CancelMatching(false)  -- immediate sweep of anything already active
        else
            auraFrame:UnregisterEvent("UNIT_AURA")
            auraFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
        end

        if on and ItemEnabled("fishing") then
            fishFrame:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
        else
            fishFrame:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
        end
    end
    EllesmereUI._applyHideTransforms = ApplyHideTransforms

    -- Shared with the options picker popup (EUI_QoL_Options.lua).
    EllesmereUI.HideTransformsData = {
        order  = CATEGORY_ORDER,
        labels = CATEGORY_LABEL,
        items  = TRANSFORMS,
    }
    EllesmereUI.GetHideTransformItem = ItemEnabled
    EllesmereUI.SetHideTransformItem = function(key, enabled)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUIDB.hideTransformItems = EllesmereUIDB.hideTransformItems or {}
        -- Store only values that differ from the per-key default, keeping the table sparse.
        enabled = enabled and true or false
        if enabled == (ITEM_DEFAULT[key] ~= false) then
            EllesmereUIDB.hideTransformItems[key] = nil
        else
            EllesmereUIDB.hideTransformItems[key] = enabled
        end
        ApplyHideTransforms()
    end

    local boot = CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        ApplyHideTransforms()
    end)
end

-------------------------------------------------------------------------------
--  Equipment Flyout item levels -- Blizzard's gear flyout (hover a character-
--  sheet slot -> popup of same-slot bag/equipped items) only shows icons; when
--  enabled, overlays each button with the item's level, colored by quality. Hooks
--  EquipmentFlyout_UpdateItems (after every flyout shape is populated) and reads EllesmereUIDB
--  live, so the toggle applies to the next flyout with no reload. Toggle: EllesmereUIDB.flyoutItemLevels (Quality of Life -> UI).
--  EllesmereUIDB.flyoutItemStats adds the stat letters (EllesmereUI.GetItemStatLetters)
--  centred along the bottom edge; flyoutItemStatsTertiary == true adds Leech/Avoidance/Speed.
-------------------------------------------------------------------------------
do
    local function FlyoutEnabled()
        return EllesmereUIDB and EllesmereUIDB.flyoutItemLevels
    end

    -- Item level + quality + link from a decoded bag/slot pair. Prefers the ItemLocation API (exact, no caching); falls back to the item link.
    local function LevelFromSlot(isBags, bag, slot)
        if isBags then
            if ItemLocation then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
                    return C_Item.GetCurrentItemLevel(loc), C_Item.GetItemQuality(loc), C_Item.GetItemLink(loc)
                end
            end
            local link = C_Container and C_Container.GetContainerItemLink(bag, slot)
            if link then
                return C_Item.GetDetailedItemLevelInfo(link), select(3, C_Item.GetItemInfo(link)), link
            end
            return
        end
        -- Equipped inventory slot.
        if ItemLocation then
            local loc = ItemLocation:CreateFromEquipmentSlot(slot)
            if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetCurrentItemLevel(loc), C_Item.GetItemQuality(loc), C_Item.GetItemLink(loc)
            end
        end
        local link = GetInventoryItemLink("player", slot)
        if link then
            local quality = GetInventoryItemQuality and GetInventoryItemQuality("player", slot)
            return C_Item.GetDetailedItemLevelInfo(link), quality or select(3, C_Item.GetItemInfo(link)), link
        end
    end

    -- Item level + quality + link for a flyout button. Handles all three flyout
    -- shapes: modern buttons storing an ItemLocation object; retail packed location
    -- via EquipmentManager_GetLocationData; older clients via EquipmentManager_UnpackLocation.
    local function ButtonItemInfo(button, useItemLocation)
        if useItemLocation and button.GetItemLocation then
            local ok, loc = pcall(button.GetItemLocation, button)
            if ok and loc and loc.IsValid and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetCurrentItemLevel(loc), C_Item.GetItemQuality(loc), C_Item.GetItemLink(loc)
            end
        end

        local location = button.location
        if not location or type(location) ~= "number" then return end
        if EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION
            and location >= EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION then
            return
        end

        if EquipmentManager_GetLocationData then
            local ld = EquipmentManager_GetLocationData(location)
            if not ld or ld.slot == nil then return end
            return LevelFromSlot(ld.isBags, ld.bag, ld.slot)
        elseif EquipmentManager_UnpackLocation then
            local _, _, bags, voidStorage, slot, bag = EquipmentManager_UnpackLocation(location)
            if voidStorage then return end
            return LevelFromSlot(bags, bag, slot)
        end
    end

    -- Item-level FontStrings live in an external weak-keyed table, NOT on the
    -- button: flyout buttons are Blizzard-owned (secure item-equipping path), so a
    -- custom key would taint execution. Creating the FontString as a child is fine; only the reference stays off the frame table.
    local _flyoutFS = setmetatable({}, { __mode = "k" })  -- [button] = fontstring

    -- Lazily attach (and return) the item-level FontString for a flyout button.
    local function EnsureText(button)
        local fs = _flyoutFS[button]
        if not fs then
            local font = EllesmereUI._font
                or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
            local flag = EllesmereUI.SlugFlag("OUTLINE, SLUG")
            fs = button:CreateFontString(nil, "OVERLAY", nil, 7)
            fs:SetFont(font, 12, flag)
            fs:SetPoint("TOP", button, "TOP", 0, -2)
            fs:SetJustifyH("CENTER")
            _flyoutFS[button] = fs
        end
        return fs
    end

    -- Stat letters ("MH", tertiaries smaller behind them: "L") centred along
    -- the button's bottom edge, kept off the button like the item level above.
    local _flyoutStatFS = setmetatable({}, { __mode = "k" })  -- [button] = fontstring
    local _flyoutTerFS  = setmetatable({}, { __mode = "k" })  -- [button] = fontstring

    local function EnsureStatText(button)
        local fs = _flyoutStatFS[button]
        if not fs then
            local font = EllesmereUI._font
                or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
            local flag = EllesmereUI.SlugFlag("OUTLINE, SLUG")
            fs = button:CreateFontString(nil, "OVERLAY", nil, 7)
            fs:SetFont(font, 11, flag)
            fs:SetTextColor(1, 1, 1, 1)
            local ter = button:CreateFontString(nil, "OVERLAY", nil, 7)
            ter:SetFont(font, 8, flag)
            ter:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 1, 0)
            ter:SetTextColor(0.94, 0.66, 0.94, 1)
            _flyoutStatFS[button] = fs
            _flyoutTerFS[button] = ter
        end
        return fs, _flyoutTerFS[button]
    end

    -- Built for a button the first time its item has letters to show. True
    -- while the item's data is still on the way (paint again).
    local function PaintStats(button, link, withTertiary)
        local fs, ter = _flyoutStatFS[button], _flyoutTerFS[button]
        if link and not fs then
            local sec, tert, pending = EllesmereUI.GetItemStatLetters(link)
            if sec == "" and (tert == "" or not withTertiary) then return pending end
            fs, ter = EnsureStatText(button)
        end
        if fs then return EllesmereUI.PaintStatLetters(fs, ter, link, withTertiary, button) end
    end

    -- The item link at a flyout button, read with no tables built: the
    -- button's ItemLocation, else its numeric location decoded with the bit
    -- layout EquipmentManager_GetLocationData uses. Nil for an empty or special
    -- location.
    local band, rshift, lshift = bit.band, bit.rshift, bit.lshift
    local function ButtonLink(button, useItemLocation)
        if useItemLocation and button.GetItemLocation then
            local ok, loc = pcall(button.GetItemLocation, button)
            if ok and loc and loc.IsValid and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetItemLink(loc)
            end
        end
        local location = button.location
        if type(location) ~= "number" or location < 0 then return end
        if EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION
            and location >= EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION then
            return
        end
        local slot = location
        local isBank = band(location, ITEM_INVENTORY_LOCATION_BANK) ~= 0
        if band(location, ITEM_INVENTORY_LOCATION_PLAYER) ~= 0 then
            slot = slot - ITEM_INVENTORY_LOCATION_PLAYER
        elseif isBank then
            slot = slot - ITEM_INVENTORY_LOCATION_BANK
        end
        if band(location, ITEM_INVENTORY_LOCATION_BAGS) ~= 0 then
            slot = slot - ITEM_INVENTORY_LOCATION_BAGS
            local bag = rshift(slot, ITEM_INVENTORY_BAG_BIT_OFFSET)
            slot = slot - lshift(bag, ITEM_INVENTORY_BAG_BIT_OFFSET)
            if isBank then bag = bag + ITEM_INVENTORY_BANK_BAG_OFFSET end
            return C_Container.GetContainerItemLink(bag, slot)
        end
        return GetInventoryItemLink("player", slot)
    end

    -- What each button shows (weak-keyed, off the button like its texts): the
    -- link and the settings it was painted for. Blizzard runs the whole flyout
    -- again every frame while a slot's flyout is pinned open, so a button whose
    -- item and settings are unchanged keeps its paint; a paint still waiting on
    -- item data is redone.
    local _flyoutPaint = setmetatable({}, { __mode = "k" })  -- [button] = state

    local function PaintButton(button, useItemLocation)
        local showIlvl = FlyoutEnabled() and true or false
        -- Stat letters are retail-only (their rows are not built on WoW Forever).
        local showStats = not EllesmereUI.IS_FOREVER and EllesmereUIDB
            and EllesmereUIDB.flyoutItemStats and true or false
        local withTertiary = EllesmereUIDB and EllesmereUIDB.flyoutItemStatsTertiary == true or false
        local link
        if (showIlvl or showStats) and button:IsShown() then
            link = ButtonLink(button, useItemLocation)
        end
        local m = _flyoutPaint[button]
        if m and not m.pending and m.link == link and m.ilvl == showIlvl
            and m.stats == showStats and m.ter == withTertiary then
            return
        end
        if not m then m = {}; _flyoutPaint[button] = m end
        m.link, m.ilvl, m.stats, m.ter, m.pending = link, showIlvl, showStats, withTertiary, false

        local fs = _flyoutFS[button]
        if not link then
            if fs then fs:SetText("") end
            PaintStats(button, nil, withTertiary)
            return
        end

        local ilvl, quality = ButtonItemInfo(button, useItemLocation)
        m.pending = PaintStats(button, showStats and link or nil, withTertiary) and true or false
        if not showIlvl then
            if fs then fs:SetText("") end
            return
        end
        fs = EnsureText(button)
        if ilvl and ilvl > 0 then
            fs:SetText(ilvl)
            -- Match the character sheet: custom color > upgrade/crafted track > rarity.
            local c
            if EllesmereUI.GetItemLevelColor then
                c = EllesmereUI.GetItemLevelColor(link, quality)
            elseif quality and ITEM_QUALITY_COLORS then
                c = ITEM_QUALITY_COLORS[quality]
            end
            if c then
                fs:SetTextColor(c.r, c.g, c.b, 1)
            else
                fs:SetTextColor(1, 1, 1, 1)
            end
        else
            fs:SetText("")
            -- No level yet while the item's data is still on the way.
            if not C_Item.GetItemInfo(link) then m.pending = true end
        end
    end

    local function RefreshFlyoutItemLevels()
        local flyout = EquipmentFlyoutFrame
        if not flyout or not flyout.buttons then return end
        local source = flyout.button
        local parent = source and source:GetParent()
        local settings = parent and parent.flyoutSettings
        local useItemLocation = settings and settings.useItemLocation == true
        for _, button in ipairs(flyout.buttons) do
            PaintButton(button, useItemLocation)
        end
    end

    local function InstallHook()
        if not EquipmentFlyout_UpdateItems then return end
        -- Item-upgrade flyouts use ItemLocation objects and bypass
        -- EquipmentFlyout_DisplayButton entirely. They also leave that ItemLocation
        -- on pooled buttons when an ordinary numeric-location flyout reuses them.
        -- Refresh after the shared update and follow the active flyout's mode, so
        -- both paths repaint instead of inheriting the other's item or overlay.
        hooksecurefunc("EquipmentFlyout_UpdateItems", RefreshFlyoutItemLevels)
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        InstallHook()
    end)
end

