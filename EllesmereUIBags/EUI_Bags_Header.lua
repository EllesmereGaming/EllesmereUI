if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Header.lua
--
--  The header bar: title, search, sort and the header buttons.
--  Reads the earlier Bags files through ns and ns._bagsInternals.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local I = ns._bagsInternals
-- EllesmereUIBags.lua or an earlier EUI_Bags_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI

local BP, GetFont, SetBagFont, HEADER_H = I.BP, I.GetFont, I.SetBagFont, I.HEADER_H
local PreCacheSortFields, SaveCategoryOrder = I.PreCacheSortFields, I.SaveCategoryOrder
local VisualSortCompare = I.VisualSortCompare

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._bagsInternals, which hands the value to every copy.
local selectedCategoryIndex = I.selectedCategoryIndex
I.categoryIndexSetters[#I.categoryIndexSetters + 1] = function(v) selectedCategoryIndex = v end

-------------------------------------------------------------------------------
--  UI Components -- Header
-------------------------------------------------------------------------------
-- Fits the title and item count between their start and the leftmost header icon
-- (SyncHeaderIcons): the count truncates first, then the title, both with "...".
function EUI_Bags:FitHeaderText()
    local hdr, edge = self.Header, self._hdrEdge
    if not (hdr and edge) then return end
    local title, count = hdr.title, hdr.itemCount
    local tl, el = title:GetLeft(), edge:GetLeft()
    if not (tl and el) then return end
    if hdr.slotLines then
        hdr.slotLines[1]:Hide()
        hdr.slotLines[2]:Hide()
    end
    local room = el - 12 - tl
    local tw = title:GetUnboundedStringWidth()
    if tw > room then
        title:SetWidth(math.max(room, 1))
        count:SetAlpha(0)
        return
    end
    title:SetWidth(tw + 1)
    local countRoom = room - tw - 8
    local first, second = (count:GetText() or ""):match("^([^\n]+)\n(.+)$")
    if first then
        -- Each capacity line truncates independently instead of wrapping into the other.
        if not hdr.slotLines then
            hdr.slotLines = {}
            for i = 1, 2 do
                local line = hdr:CreateFontString(nil, "OVERLAY")
                SetBagFont(line, 11)
                line:SetWordWrap(false)
                line:SetJustifyH("LEFT")
                hdr.slotLines[i] = line
            end
        end
        local _, size = count:GetFont()
        local r, g, b = count:GetTextColor()
        for i = 1, 2 do
            local line = hdr.slotLines[i]
            line:SetFont(count:GetFont())
            line:SetTextColor(r, g, b, 1)
            line:SetPoint("LEFT", title, "RIGHT", 8, i == 1 and size / 2 or -size / 2)
            line:SetText(i == 1 and first or second)
            line:SetWidth(math.max(math.min(line:GetUnboundedStringWidth() + 1, countRoom), 1))
            line:SetShown(countRoom >= 16)
        end
        count:SetAlpha(0)
        return
    end
    count:SetWidth(math.max(math.min(count:GetUnboundedStringWidth() + 1, countRoom), 1))
    count:SetAlpha(countRoom >= 16 and 1 or 0)
end

local function CreateHeader()
    if EUI_Bags.Header then return end
    local forever = ns.BagsForever()
    local header = CreateFrame("Frame", nil, EUI_Bags)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    if forever then
        ns.LayoutForeverBagHeader(header)
    else
        header:SetHeight(HEADER_H)
    end
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints()
    header.bg:SetColorTexture(0, 0, 0, 0.5)

    header.title = header:CreateFontString(nil, "OVERLAY")
    SetBagFont(header.title, 13)
    header.title:SetPoint("LEFT", header, "LEFT", 8, 0)
    header.title:SetText(EllesmereUI.L("Inventory"))
    header.title:SetTextColor(1, 1, 1)

    -- Item count (updated by RefreshInventory)
    header.itemCount = header:CreateFontString(nil, "OVERLAY")
    SetBagFont(header.itemCount, 11)
    header.itemCount:SetPoint("LEFT", header.title, "RIGHT", 8, 0)
    header.itemCount:SetTextColor(0.6, 0.6, 0.6)

    -- Title and count stop short of the header icons (EUI_Bags:FitHeaderText),
    -- refitted whenever either text, the title's spot or the header width changes.
    header.title:SetWordWrap(false)
    header.title:SetJustifyH("LEFT")
    header.itemCount:SetWordWrap(false)
    header.itemCount:SetJustifyH("LEFT")
    if not forever then
        local function Fit() EUI_Bags:FitHeaderText() end
        hooksecurefunc(header.title, "SetText", Fit)
        hooksecurefunc(header.title, "SetPoint", Fit)
        hooksecurefunc(header.itemCount, "SetText", Fit)
        header:HookScript("OnSizeChanged", Fit)
        header:HookScript("OnShow", Fit)
    end

    local search = CreateFrame("EditBox", "EUI_BagSearchBox", header)
    search:SetSize(160, 22)
    search:SetPoint("RIGHT", -35, 0)
    search:SetFont(GetFont(), 12, EUI.GetFontOutlineFlag("bags"))
    search:SetAutoFocus(false)
    search:SetTextInsets(5, 26, 0, 0)
    search.bg = search:CreateTexture(nil, "BACKGROUND")
    search.bg:SetAllPoints()
    search.bg:SetColorTexture(0.02, 0.02, 0.02, 1)
    if not forever and EUI.PanelPP then EUI.PanelPP.CreateBorder(search, 0.25, 0.25, 0.25, 1, 1, "OVERLAY", 7) end

    local placeholder = search:CreateFontString(nil, "OVERLAY")
    SetBagFont(placeholder, 11)
    placeholder:SetPoint("LEFT", search, "LEFT", 5, 0)
    placeholder:SetText(EllesmereUI.L("Search..."))
    placeholder:SetTextColor(0.4, 0.4, 0.4)
    EUI_Bags._searchBox = search

    local sort = CreateFrame("Button", nil, header)
    sort:SetSize(24, 24)
    sort:SetPoint("RIGHT", search, "LEFT", -13, 0)
    sort.icon = sort:CreateTexture(nil, "OVERLAY")
    sort.icon:SetAllPoints()
    sort.icon:SetTexture("Interface\\AddOns\\EllesmereUIBags\\Media\\clean-up.png")
    sort.icon:SetAlpha(0.9)

    if forever then
        header.bg:Hide()
        ns.AddForeverBagPortrait(header, "Interface\\Icons\\Inv_misc_bag_08")
        ns.SkinForeverBagTitle(header.title, header.itemCount)
        sort:ClearAllPoints()
        sort:SetPoint("RIGHT", header, "TOPRIGHT", -9, header._foreverToolsY)
    end

    sort:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        EUI.ShowWidgetTooltip(self, "Sort Items")
    end)
    sort:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end)

    local sortLocked = false
    -- Sorts that move items (OneBag, MultiBag) wait out combat; the other
    -- views' sort only reorders the display.
    local function SortMovesItems()
        return selectedCategoryIndex == -1 or selectedCategoryIndex == -2
    end
    -- The sort button is clickable only while no sort runs, and where it
    -- moves items only out of combat.
    local function ApplySortEnabled()
        local on = not sortLocked and not (InCombatLockdown() and SortMovesItems())
        sort:EnableMouse(on)
        sort.icon:SetAlpha(on and 0.9 or 0.2)
    end
    -- A view switch in combat re-runs it from the refresh (FinishRefresh).
    EUI_Bags._applySortEnabled = ApplySortEnabled
    -- Combat edges only matter while the bags are open; the show edge catches
    -- up on any change while they were closed.
    local combatWatch = CreateFrame("Frame")
    combatWatch:SetScript("OnEvent", ApplySortEnabled)
    EUI_Bags:HookScript("OnShow", function()
        combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
        combatWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
        ApplySortEnabled()
    end)
    EUI_Bags:HookScript("OnHide", function()
        combatWatch:UnregisterEvent("PLAYER_REGEN_DISABLED")
        combatWatch:UnregisterEvent("PLAYER_REGEN_ENABLED")
    end)
    -- One reusable BAG_UPDATE listener per role. Both phases are strictly
    -- sequential, and a fresh CreateFrame per round leaked frames per click
    -- (frames are never collected). The run token keeps a second sort from
    -- inheriting the first one's callbacks: EndDragDrop can unlock the button
    -- mid-run, and a stale callback clearing the live chain's OnEvent would
    -- strand it with refreshEnabled false (bags frozen until reload).
    local consolidateFrame, retryFrame, routeFrame
    local function LockSort()
        sortLocked = true
        ApplySortEnabled()
    end
    local function UnlockSort()
        if not sortLocked then return end
        sortLocked = false
        ApplySortEnabled()
    end
    EUI_Bags._unlockSort = UnlockSort

    local DoVisualSort  -- forward declaration

    -- One physical sort at a time: a sidebar drag can unlock the button
    -- mid-run, and a second run would take the muted sound effects for the
    -- player's own and give them back muted.
    local physicalActive = false
    -- Combat ends a physical sort at its edge: PLAYER_REGEN_DISABLED comes
    -- before the lockdown, so no item moves in combat, and the cleanup (the
    -- sound effects back, the bags refreshed) runs while it is still allowed.
    -- Registered only while a physical sort runs, with CVAR_UPDATE (the player
    -- taking the muted sound effects over).
    local sortCombatStop = CreateFrame("Frame")
    -- Seconds a pass's item moves may take to show in a bag update before the
    -- run counts as stuck (ArmBackstop).
    local SORT_STUCK_AFTER = 5
    -- A round's wait ends when BAG_UPDATE_DELAYED says the batch of server
    -- answers is over and no item is locked any more. This many seconds after
    -- the first bag update it ends anyway (BAG_UPDATE_DELAYED can be missing, or
    -- an item can stay locked for another reason): the wait a round always had.
    local SORT_SETTLE_AFTER = 0.15
    -- The end of a run: repaint and new-item detection come back once nothing is
    -- locked, at the latest this many seconds on (an item locked for another
    -- reason: a trade, a mail attachment).
    local SORT_TAIL_CAP = 0.3
    -- The frame that waits for those last locks, made on first use and
    -- registered only during that wait.
    local sortTail

    -- mergeOnly (category views): consolidate partial stacks, fill special and
    -- reagent bags, then the visual sort.
    local function DoPhysicalSort(mergeOnly)
        if InCombatLockdown() or physicalActive then return end  -- confirm popup can outlive the pull
        physicalActive = true
        -- An item held on the cursor would be swapped into the first slot the run
        -- picks up from: put it back where it came from first.
        if CursorHasItem() then ClearCursor() end
        LockSort()
        EUI_Bags.refreshEnabled = false

        local sfxWas = GetCVar("Sound_EnableSFX")
        -- Blizzard's clean-up sound. Sound effects stay muted for the whole
        -- run (item moves), which would cut it short, so it goes out on the
        -- Master channel, and only while the player's sound effects are on
        -- and their volume is above zero.
        if sfxWas == "1" and (tonumber(GetCVar("Sound_SFXVolume")) or 0) > 0 then
            PlaySound(SOUNDKIT.UI_BAG_SORTING_01, "Master")
        end
        EllesmereUI.HoldCVar("Sound_EnableSFX", "0", "EllesmereUIBags")
        -- The player changed the sound effects while they were muted: the
        -- mute ends where it stands, and the run gives nothing back.
        local tookOver = false

        local FinishSort  -- the run's end, below
        -- The run's waiting callbacks check their frame's token: cleared, they
        -- drop out. Either frame is made on first use.
        local function StopWaiting(f)
            if not f then return end
            f._runToken = nil
            f._wait = nil
            f:UnregisterAllEvents()
            f:SetScript("OnEvent", nil)
        end
        -- Fail-open backstop: a pass whose moves all fail (an item locked
        -- elsewhere: a mail attachment, the auction house, a trade) brings no
        -- bag update, and the run would wait for good, the bags frozen and the
        -- sound effects muted. A wait with no update SORT_STUCK_AFTER seconds
        -- on ends the run as finished; a sort cut short can simply run again.
        local function ArmBackstop(f, token)
            local wait = {}
            f._wait = wait
            C_Timer.After(SORT_STUCK_AFTER, function()
                if f._runToken ~= token or f._wait ~= wait then return end
                StopWaiting(consolidateFrame)
                StopWaiting(routeFrame)
                StopWaiting(retryFrame)
                FinishSort()
            end)
        end

        -- True while an item of bags bagMin..bagMax is locked: a move still in
        -- flight (the server has not answered it yet).
        local function AnyLocked(bagMin, bagMax)
            for bag = bagMin, bagMax do
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local info = C_Container.GetContainerItemInfo(bag, slot)
                    if info and info.isLocked then return true end
                end
            end
            return false
        end

        -- After a pass sent item moves: waits until they are settled, then calls
        -- go() once. Settled = BAG_UPDATE_DELAYED (the batch of answers is over)
        -- with no locked item left in bags bagMin..bagMax. Else SORT_SETTLE_AFTER
        -- seconds after the first bag update: only a bag update starts that
        -- clock, since a BAG_UPDATE_DELAYED that comes while the moves are still
        -- locked (one left over from the round before) says nothing about them.
        -- No update at all: the backstop.
        -- f is the phase's own frame; its run token drops a stale wait.
        local function WaitSettled(f, token, bagMin, bagMax, go)
            local settle = {}
            f._settle = settle
            local timer = false
            local function Go()
                if f._runToken ~= token or f._settle ~= settle then return end
                f._settle = nil
                f._wait = nil
                f:UnregisterAllEvents()
                go()
            end
            f:RegisterEvent("BAG_UPDATE")
            f:RegisterEvent("BAG_UPDATE_DELAYED")
            ArmBackstop(f, token)
            f:SetScript("OnEvent", function(_, event)
                if f._runToken ~= token or f._settle ~= settle then return end
                if event == "BAG_UPDATE_DELAYED" and not AnyLocked(bagMin, bagMax) then
                    Go()
                elseif event == "BAG_UPDATE" and not timer then
                    timer = true
                    C_Timer.After(SORT_SETTLE_AFTER, Go)
                end
            end)
        end

        -----------------------------------------------------------------------
        --  Phase 1: consolidate partial stacks (smallest onto largest of the same itemID; the engine performs the combine).
        -----------------------------------------------------------------------
        local function ConsolidateStacks(onDone)
            -- Max stack size is a static per-itemID fact, but it was re-read
            -- through GetItemInfo for every occupied slot on every pass (up to
            -- 30 passes over six bags). Memo it for the run instead; the
            -- ItemLocation + DoesItemExist guard it used to sit behind is
            -- redundant, GetContainerItemInfo just returned the item.
            local maxStackByID = {}
            local function ByCount(a, b) return a.count < b.count end
            local function DoOnePass()
                if InCombatLockdown() then return false end  -- combat started: stop moving items
                local stacks = {}  -- itemID -> { {bag,slot,count}, ... }
                -- A WoW Forever special bag's stacks merge only with each other
                -- (a key of their own), so nothing leaves or enters the bag.
                local special = ns.SpecialBags()
                for bag = 0, 5 do
                    local numSlots = C_Container.GetContainerNumSlots(bag)
                    for slot = 1, numSlots do
                        local info = C_Container.GetContainerItemInfo(bag, slot)
                        if info and info.itemID and info.stackCount then
                            local maxStack = maxStackByID[info.itemID]
                            if not maxStack then
                                maxStack = select(8, C_Item.GetItemInfo(info.itemID))
                                -- Uncached item data: don't memo the fallback,
                                -- a later pass can still resolve it.
                                if maxStack then maxStackByID[info.itemID] = maxStack
                                else maxStack = 1 end
                            end
                            if maxStack > 1 and info.stackCount < maxStack then
                                local key = info.itemID
                                if special and special[bag] then key = bag .. ":" .. key end
                                if not stacks[key] then stacks[key] = {} end
                                stacks[key][#stacks[key] + 1] = {
                                    bag = bag, slot = slot, count = info.stackCount,
                                }
                            end
                        end
                    end
                end
                -- Emptiest partial merges into fullest, second-emptiest into
                -- second-fullest, and so on: every slot is touched at most
                -- once, so all pairs of this pass still fire same-frame -- but
                -- an item with 2n partial stacks now converges in log rounds
                -- instead of n BAG_UPDATE round trips. Overflow waits for a
                -- later pass, same as before.
                local merged = false
                for _, partials in pairs(stacks) do
                    local n = #partials
                    if n >= 2 then
                        table.sort(partials, ByCount)
                        local lo, hi = 1, n
                        while lo < hi do
                            local source, target = partials[lo], partials[hi]
                            local srcLoc = ItemLocation:CreateFromBagAndSlot(source.bag, source.slot)
                            local dstLoc = ItemLocation:CreateFromBagAndSlot(target.bag, target.slot)
                            if not C_Item.IsLocked(srcLoc) and not C_Item.IsLocked(dstLoc) then
                                C_Container.PickupContainerItem(source.bag, source.slot)
                                C_Container.PickupContainerItem(target.bag, target.slot)
                                ClearCursor()
                                merged = true
                            end
                            lo = lo + 1
                            hi = hi - 1
                        end
                    end
                end
                return merged
            end

            if not DoOnePass() then
                onDone()
                return
            end

            local consolidateRetry = 0
            if not consolidateFrame then consolidateFrame = CreateFrame("Frame") end
            local runToken = {}
            consolidateFrame._runToken = runToken
            local function NextPass()
                consolidateRetry = consolidateRetry + 1
                if consolidateRetry < 30 and DoOnePass() then
                    WaitSettled(consolidateFrame, runToken, 0, 5, NextPass)
                else
                    consolidateFrame:SetScript("OnEvent", nil)
                    onDone()
                end
            end
            WaitSettled(consolidateFrame, runToken, 0, 5, NextPass)
        end

        -----------------------------------------------------------------------
        --  Phase 2: Sort
        -----------------------------------------------------------------------

        -- Scan, compute sorted order and execute all moves in one pass; re-scans every call so retries work from fresh state.
        -- beforeMoves: called once the pass knows it has moves to send, before they go out.
        local function ComputeAndExecute(bagMin, bagMax, beforeMoves)
            if InCombatLockdown() then return false end  -- combat started: stop moving items
            bagMin = bagMin or 0
            bagMax = bagMax or 4
            local total = 0
            local sBag, sSlot, sKey, sID = {}, {}, {}, {}

            local items = {}
            -- A WoW Forever special bag adds no slots: its items stay put and
            -- nothing is moved into it.
            local special = ns.SpecialBags()
            for bag = bagMin, bagMax do
                local numSlots = (special and special[bag]) and 0 or C_Container.GetContainerNumSlots(bag)
                for slot = 1, numSlots do
                    total = total + 1
                    sBag[total] = bag
                    sSlot[total] = slot
                    local info = C_Container.GetContainerItemInfo(bag, slot)
                    if info then
                        local link = C_Container.GetContainerItemLink(bag, slot)
                        local key = link .. "\0" .. (info.stackCount or 0)
                        sKey[total] = key
                        sID[total] = info.itemID
                        items[#items + 1] = {
                            pos = total, bag = bag, slot = slot,
                            info = info, itemLink = link, key = key,
                        }
                    end
                end
            end

            if #items == 0 then return false end

            EUI_CategoryManager:ClassifyAll(items, true)
            local cats = EUI_CategoryManager:GetCategories()
            local sectionOrder = {}
            local ord = 0
            local doneGroups = {}
            for ci, cat in ipairs(cats) do
                if cat.groupName then
                    if not doneGroups[cat.groupName] then
                        doneGroups[cat.groupName] = true
                        ord = ord + 1
                        local members = EUI_CategoryManager:GetGroupMembers(cat.groupName)
                        if members then
                            for _, mi in ipairs(members) do sectionOrder[mi] = ord end
                        end
                    end
                else
                    ord = ord + 1
                    sectionOrder[ci] = ord
                end
            end

            PreCacheSortFields(items)
            for _, d in ipairs(items) do
                d._sectionOrder = sectionOrder[d.categoryIndex] or 9999
            end
            table.sort(items, function(a, b)
                if a._sectionOrder ~= b._sectionOrder then return a._sectionOrder < b._sectionOrder end
                return VisualSortCompare(a, b)
            end)

            -- Compute moves via selection sort on pre-computed data (zero API calls)
            local atPos = {}
            local whereIs = {}
            for idx, d in ipairs(items) do
                atPos[d.pos] = idx
                whereIs[idx] = d.pos
            end

            -- Sorted item i targets slot i; Sort to Bottom offsets so the block lands in the LAST
            -- #items slots (free slots float up either way). The walk must move toward the free slots
            -- (forward for top, backward for bottom), or a displaced item lands in an already-visited slot -- costing a retry per move, risking the 15-retry cap.
            local offset, first, last, step = 0, 1, #items, 1
            if BP().bagSortToBottom then
                offset = total - #items
                first, last, step = #items, 1, -1
            end

            local moves = {}
            for i = first, last, step do
                local t = i + offset
                local s = whereIs[i]
                if s ~= t then
                    local displaced = atPos[t]
                    if displaced and sID[s] and sID[t] and sID[s] == sID[t] then
                        -- Same itemID: skip to avoid merge, retry will resolve
                    else
                        moves[#moves + 1] = { sBag[s], sSlot[s], sBag[t], sSlot[t] }
                        whereIs[i] = t
                        if displaced then whereIs[displaced] = s end
                        atPos[t] = i
                        atPos[s] = displaced
                        sID[s], sID[t] = sID[t], sID[s]
                        sKey[s], sKey[t] = sKey[t], sKey[s]
                    end
                end
            end

            if #moves == 0 then return false end
            if beforeMoves then beforeMoves() end
            for _, m in ipairs(moves) do
                C_Container.PickupContainerItem(m[1], m[2])
                C_Container.PickupContainerItem(m[3], m[4])
                ClearCursor()
            end

            return true
        end

        -- combat: ended at the combat edge, so the bags refresh at once, still
        -- outside the lockdown; the button waits out combat (ApplySortEnabled).
        FinishSort = function(combat)
            physicalActive = false
            sortCombatStop:UnregisterAllEvents()
            if not tookOver then
                EllesmereUI.ReleaseCVar("Sound_EnableSFX", sfxWas, "EllesmereUIBags")
            end
            if combat then
                EUI_Bags.refreshEnabled = true
                EUI_Bags:RefreshInventory()
                C_Timer.After(3, UnlockSort)
                return
            end
            -- Repaint and new-item detection come back once nothing is locked: a
            -- move still in flight looks like a lost item to DetectNewItems, which
            -- would flag it new later. Nothing locked: at once. Else at the lock or
            -- bag event that finds nothing locked, at the latest SORT_TAIL_CAP
            -- seconds on.
            local function Done()
                EUI_Bags.refreshEnabled = true
                EUI_Bags:RefreshInventory()
                C_Timer.After(3, UnlockSort)
            end
            if not AnyLocked(0, 5) then Done(); return end
            if not sortTail then sortTail = CreateFrame("Frame") end
            -- a later run's end takes the frame over: this one's cap then drops out
            local wait = {}
            sortTail._wait = wait
            local function End()
                if sortTail._wait ~= wait then return end
                sortTail._wait = nil
                sortTail:UnregisterAllEvents()
                sortTail:SetScript("OnEvent", nil)
                Done()
            end
            sortTail:SetScript("OnEvent", function()
                if not AnyLocked(0, 5) then End() end
            end)
            sortTail:RegisterEvent("ITEM_LOCK_CHANGED")
            sortTail:RegisterEvent("BAG_UPDATE_DELAYED")
            C_Timer.After(SORT_TAIL_CAP, End)
        end

        local function RunRetryLoop(bagMin, bagMax, onDone)
            local moved = ComputeAndExecute(bagMin, bagMax)
            if not moved then onDone(); return end

            local retryCount = 0
            if not retryFrame then retryFrame = CreateFrame("Frame") end
            local runToken = {}
            retryFrame._runToken = runToken
            -- Once per round that has moves to send, before they go out: draw
            -- the moves made so far. refreshEnabled stays false (no event
            -- repaint, no new-item detection). An error in it is reported and
            -- the round goes on: the run must reach its end, where the bags
            -- unfreeze and the sound effects come back.
            local function DrawRound()
                securecallfunction(EUI_Bags.RefreshInventory, EUI_Bags)
            end
            local function NextRound()
                retryCount = retryCount + 1
                local moved = ComputeAndExecute(bagMin, bagMax, DrawRound)
                if moved and retryCount < 15 then
                    WaitSettled(retryFrame, runToken, bagMin, bagMax, NextRound)
                else
                    retryFrame:SetScript("OnEvent", nil)
                    onDone()
                end
            end
            WaitSettled(retryFrame, runToken, bagMin, bagMax, NextRound)
        end

        -- Moves crafting reagents from the main bags into the reagent bag's
        -- free slots, as Blizzard's sort does. Special bags are left alone.
        -- refused: itemIDs the reagent bag turned away this run, skipped from then on.
        -- reagent: itemID -> isCraftingReagent, read once per run (uncached data reads
        -- nil and is asked again on the next pass).
        local function RouteReagentsOnce(refused, reagent)
            if InCombatLockdown() then return false end
            local free = {}
            for slot = 1, C_Container.GetContainerNumSlots(5) do
                if not C_Container.GetContainerItemInfo(5, slot) then free[#free + 1] = slot end
            end
            if #free == 0 then return false end
            local special = ns.SpecialBags()
            local nextFree, moved = 1, false
            for bag = 0, 4 do
                if not (special and special[bag]) then
                    for slot = 1, C_Container.GetContainerNumSlots(bag) do
                        if nextFree > #free then return moved end
                        local info = C_Container.GetContainerItemInfo(bag, slot)
                        local id = info and info.itemID
                        local isReagent
                        if id and not info.isLocked and not refused[id] then
                            isReagent = reagent[id]
                            if isReagent == nil then
                                -- Uncached item data reads nil: the item stays put this pass.
                                isReagent = select(17, C_Item.GetItemInfo(id))
                                if isReagent ~= nil then reagent[id] = isReagent end
                            end
                        end
                        if isReagent then
                            C_Container.PickupContainerItem(bag, slot)
                            C_Container.PickupContainerItem(5, free[nextFree])
                            -- Still on the cursor: refused, so no bag update will come for it.
                            if CursorHasItem() then
                                ClearCursor()
                                refused[info.itemID] = true
                            else
                                nextFree = nextFree + 1
                                moved = true
                            end
                        end
                    end
                end
            end
            return moved
        end

        local function RouteReagents(onDone)
            -- WoW Forever: the fifth slot also takes profession bags, which
            -- report a family and refuse most reagents, so such a bag is
            -- skipped; a reagent bag reports none.
            local family = ns.FifthSlotFamily()
            local refused, reagent = {}, {}
            if C_Container.GetContainerNumSlots(5) == 0 or (family and family ~= 0)
               or not RouteReagentsOnce(refused, reagent) then
                onDone()
                return
            end
            local passes = 1
            if not routeFrame then routeFrame = CreateFrame("Frame") end
            local runToken = {}
            routeFrame._runToken = runToken
            local function NextPass()
                passes = passes + 1
                if passes <= 3 and RouteReagentsOnce(refused, reagent) then
                    WaitSettled(routeFrame, runToken, 0, 5, NextPass)
                else
                    routeFrame:SetScript("OnEvent", nil)
                    onDone()
                end
            end
            WaitSettled(routeFrame, runToken, 0, 5, NextPass)
        end

        -- WoW Forever: fills special bags (and a fifth-slot bag with a family) with
        -- items of their family from bags 0-4, as Blizzard's sort does.
        local function RouteSpecialOnce(special, refused, family)
            if InCombatLockdown() then return false end
            local targets = {}
            for b in pairs(special) do targets[#targets + 1] = b end
            local fifth = ns.FifthSlotFamily()
            if fifth and fifth ~= 0 then targets[#targets + 1] = 5 end
            table.sort(targets)
            local moved = false
            for _, tb in ipairs(targets) do
                local _, bagFamily = C_Container.GetContainerNumFreeSlots(tb)
                local free = {}
                for slot = 1, C_Container.GetContainerNumSlots(tb) do
                    if not C_Container.GetContainerItemInfo(tb, slot) then free[#free + 1] = slot end
                end
                local nextFree = 1
                for bag = 0, 4 do
                    if not special[bag] then
                        for slot = 1, C_Container.GetContainerNumSlots(bag) do
                            if nextFree > #free then break end
                            local info = C_Container.GetContainerItemInfo(bag, slot)
                            local id = info and info.itemID
                            if id and not info.isLocked and not refused[id] then
                                local f = family[id]
                                if f == nil then
                                    -- A bag (quivers and ammo pouches too) reports the family it holds: never moved in.
                                    local classID = select(6, C_Item.GetItemInfoInstant(id))
                                    if classID == Enum.ItemClass.Container or classID == Enum.ItemClass.Quiver then f = 0
                                    else f = C_Item.GetItemFamily(id) end
                                    if f ~= nil then family[id] = f end
                                end
                                if f and f ~= 0 and bagFamily and bit.band(f, bagFamily) ~= 0 then
                                    C_Container.PickupContainerItem(bag, slot)
                                    C_Container.PickupContainerItem(tb, free[nextFree])
                                    -- Still on the cursor: refused, so no bag update will come for it.
                                    if CursorHasItem() then
                                        ClearCursor()
                                        refused[id] = true
                                    else
                                        nextFree = nextFree + 1
                                        moved = true
                                    end
                                end
                            end
                        end
                    end
                end
                -- Once nothing is filled in, pack the bag's items to the front: no gaps left.
                if nextFree == 1 then
                    local lo, hi = 1, C_Container.GetContainerNumSlots(tb)
                    while true do
                        while lo < hi and C_Container.GetContainerItemInfo(tb, lo) do lo = lo + 1 end
                        local info = C_Container.GetContainerItemInfo(tb, hi)
                        while lo < hi and (not info or info.isLocked) do
                            hi = hi - 1
                            info = C_Container.GetContainerItemInfo(tb, hi)
                        end
                        if lo >= hi then break end
                        C_Container.PickupContainerItem(tb, hi)
                        C_Container.PickupContainerItem(tb, lo)
                        if CursorHasItem() then ClearCursor(); break end
                        moved = true
                        lo, hi = lo + 1, hi - 1
                    end
                end
            end
            return moved
        end

        local function RouteSpecial(onDone)
            local special = ns.SpecialBags() or {}
            local fifth = ns.FifthSlotFamily()
            local refused, family = {}, {}
            if (not next(special) and not (fifth and fifth ~= 0))
               or not RouteSpecialOnce(special, refused, family) then
                onDone()
                return
            end
            local passes = 1
            if not routeFrame then routeFrame = CreateFrame("Frame") end
            local runToken = {}
            routeFrame._runToken = runToken
            local function NextPass()
                passes = passes + 1
                local sp = ns.SpecialBags() or {}
                if passes <= 3 and RouteSpecialOnce(sp, refused, family) then
                    WaitSettled(routeFrame, runToken, 0, 5, NextPass)
                else
                    routeFrame:SetScript("OnEvent", nil)
                    onDone()
                end
            end
            WaitSettled(routeFrame, runToken, 0, 5, NextPass)
        end

        local function RunSort()
            RouteSpecial(function() RouteReagents(function()
                RunRetryLoop(0, 4, function()
                    if C_Container.GetContainerNumSlots(5) > 0 then
                        RunRetryLoop(5, 5, FinishSort)
                    else
                        FinishSort()
                    end
                end)
            end) end)
        end

        -- Registered after the mute (CVAR_UPDATE is synchronous: the mute's own
        -- write is never heard, nor, past FinishSort's unregister, the
        -- release's) and before the first pass, which can finish the whole run
        -- at once.
        sortCombatStop:SetScript("OnEvent", function(_, event, cvar)
            if event == "CVAR_UPDATE" then
                if type(cvar) == "string" and cvar:lower() == "sound_enablesfx" then
                    tookOver = true
                    sortCombatStop:UnregisterEvent("CVAR_UPDATE")
                    EllesmereUI.DropHold("Sound_EnableSFX", "EllesmereUIBags")
                end
                return
            end
            StopWaiting(consolidateFrame)
            StopWaiting(routeFrame)
            StopWaiting(retryFrame)
            FinishSort(true)
        end)
        sortCombatStop:RegisterEvent("PLAYER_REGEN_DISABLED")
        sortCombatStop:RegisterEvent("CVAR_UPDATE")
        -- mergeOnly: special and reagent bags still fill; the display sort saves its
        -- order and FinishSort refreshes the bags.
        ConsolidateStacks(mergeOnly and function()
            RouteSpecial(function() RouteReagents(function() DoVisualSort(true); FinishSort() end) end)
        end or RunSort)
    end

    -- skipRefresh: the caller refreshes the bags (a category sort's merge run).
    DoVisualSort = function(skipRefresh)
        -- Sort items per category and save the order
        local cats = EUI_CategoryManager:GetCategories()
        local tempItems = {}
        for bag = 0, 5 do
            local numSlots = C_Container.GetContainerNumSlots(bag)
            for slot = 1, numSlots do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info then
                    local itemLink = C_Container.GetContainerItemLink(bag, slot)
                    tempItems[#tempItems + 1] = { bag = bag, slot = slot, info = info, itemLink = itemLink }
                end
            end
        end
        EUI_CategoryManager:ClassifyAll(tempItems)

        local itemsByCat = {}
        for i = 1, #cats do itemsByCat[i] = {} end
        for _, data in ipairs(tempItems) do
            local ci = data.categoryIndex
            if ci and itemsByCat[ci] then
                itemsByCat[ci][#itemsByCat[ci] + 1] = data
            end
        end

        local sortedGroups = {}
        for ci = 1, #cats do
            local cat = cats[ci]
            if cat.groupName then
                if not sortedGroups[cat.groupName] then
                    sortedGroups[cat.groupName] = true
                    -- Merge all members, sort as one, save under group name
                    local members = EUI_CategoryManager:GetGroupMembers(cat.groupName)
                    local merged = {}
                    for _, mi in ipairs(members) do
                        for _, data in ipairs(itemsByCat[mi] or {}) do
                            merged[#merged + 1] = data
                        end
                    end
                    if #merged > 1 then PreCacheSortFields(merged); table.sort(merged, VisualSortCompare) end
                    SaveCategoryOrder(cat.groupName, merged)
                    -- Also save per-member order for individual category views
                    for _, mi in ipairs(members) do
                        local memberItems = itemsByCat[mi]
                        if memberItems and #memberItems > 1 then
                            PreCacheSortFields(memberItems); table.sort(memberItems, VisualSortCompare)
                        end
                        SaveCategoryOrder(mi, memberItems or {})
                    end
                end
            elseif not cat.isRecent and not cat.isPinned then
                local catItems = itemsByCat[ci]
                if #catItems > 1 then
                    PreCacheSortFields(catItems); table.sort(catItems, VisualSortCompare)
                end
                SaveCategoryOrder(ci, catItems)
            end
        end

        if not skipRefresh then EUI_Bags:RefreshInventory() end
        LockSort()
        C_Timer.After(3, UnlockSort)
    end

    -- MultiBag sort defers to Blizzard's native sort (insecure-callable, no taint; BAG_UPDATE
    -- storm drives our refresh). Sort to Bottom rides their fill direction (right-to-left = start
    -- at backpack = our top), floating free slots to our top. Real Blizzard CVar (also drives their Clean Up); set only while the option is on, re-asserted each sort.
    -- Hold on: a held window repaints without gaps; each click's timer ends its sort (clicks overlap)
    local function BlizzSortDone()
        UnlockSort()
        ns.Hold.EndSort("bags")
    end
    local function DoBlizzardSort()
        if InCombatLockdown() then return end
        PlaySound(SOUNDKIT.UI_BAG_SORTING_01)
        LockSort()
        local hold = ns.Hold.On("bags")
        if hold and ns.Hold.BeginSort("bags") then EUI_Bags:RefreshInventory() end
        if BP().bagSortToBottom and C_Container.SetSortBagsRightToLeft then
            C_Container.SetSortBagsRightToLeft(false)
        end
        C_Container.SortBags()
        C_Timer.After(3, hold and BlizzSortDone or UnlockSort)
    end

    sort:SetScript("OnClick", function()
        if sortLocked or (InCombatLockdown() and SortMovesItems()) then return end
        if selectedCategoryIndex == -1 then
            if EllesmereUIDB and EllesmereUIDB.bagSortWarningDismissed then
                DoPhysicalSort()
            else
                EUI:ShowConfirmPopup({
                    title       = "OneBag Sort",
                    message     = "OneBag sorting will physically reorganize items in your bags. The changes persist even if you disable EllesmereUI Bags.",
                    confirmText = "Sort",
                    cancelText  = "Cancel",
                    checkbox    = "Don't show me again",
                    onConfirm   = function(dontShowAgain)
                        if dontShowAgain then
                            if not EllesmereUIDB then EllesmereUIDB = {} end
                            EllesmereUIDB.bagSortWarningDismissed = true
                        end
                        DoPhysicalSort()
                    end,
                })
            end
        elseif selectedCategoryIndex == -2 then
            if EllesmereUIDB and EllesmereUIDB.bagMultiSortWarningDismissed then
                DoBlizzardSort()
            else
                EUI:ShowConfirmPopup({
                    title       = "MultiBag Sort",
                    message     = "MultiBag uses Blizzard's built-in sorting system, which reorganizes the items in your default Blizzard bags. The changes persist even if you disable EllesmereUI Bags.",
                    confirmText = "Sort",
                    cancelText  = "Cancel",
                    checkbox    = "Don't show me again",
                    onConfirm   = function(dontShowAgain)
                        if dontShowAgain then
                            if not EllesmereUIDB then EllesmereUIDB = {} end
                            EllesmereUIDB.bagMultiSortWarningDismissed = true
                        end
                        DoBlizzardSort()
                    end,
                })
            end
        elseif InCombatLockdown() then
            -- Merging moves items, so in combat only the display sort runs. Sound
            -- here, not in DoVisualSort: the first-open auto sort stays silent.
            PlaySound(SOUNDKIT.UI_BAG_SORTING_01)
            DoVisualSort()
        else
            -- Partial stacks merge first, then the display sort. The run plays the
            -- sort sound itself, on Master: its sound effects mute would cut a
            -- sound played here short.
            DoPhysicalSort(true)
        end
    end)
    EUI_Bags._doVisualSort = DoVisualSort
    EUI_Bags._sortBtn = sort
    ApplySortEnabled()  -- a /reload mid-combat builds the button locked

    local bagsBtn = CreateFrame("Button", nil, header)
    bagsBtn:SetSize(24, 24)
    bagsBtn.icon = bagsBtn:CreateTexture(nil, "ARTWORK")
    bagsBtn.icon:SetAllPoints()
    bagsBtn.icon:SetAtlas("bag-main")
    bagsBtn.icon:SetAlpha(0.9)

    bagsBtn:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        if not EUI_BagsWindow:IsVisible() and EUI.ShowWidgetTooltip then
            EUI.ShowWidgetTooltip(self, "Show Bags")
        end
    end)
    bagsBtn:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        EUI.HideWidgetTooltip()
    end)
    bagsBtn:SetScript("OnClick", function()
        if EUI_BagsWindow:IsVisible() then
            EUI_BagsWindow:Hide()
        else
            EUI.HideWidgetTooltip()
            EUI_BagsWindow:Show()
            EUI_BagsWindow:RefreshBags()
        end
    end)
    EUI_Bags._bagsBtn = bagsBtn
    EUI_Bags:SyncHeaderIcons()  -- places Sort / Show Bags / the coin (built only while on)

    local clear = CreateFrame("Button", nil, search)
    clear:SetSize(22, 22)
    clear:SetPoint("RIGHT", search, "RIGHT", 0, 0)
    clear.tex = clear:CreateFontString(nil, "OVERLAY")
    SetBagFont(clear.tex, 14)
    clear.tex:SetText("x")
    clear.tex:SetPoint("CENTER", 0, 1)
    clear.tex:SetTextColor(0.8, 0.8, 0.8)
    if forever then ns.SkinForeverBagSearch(search, search.bg, placeholder, clear) end
    clear:Hide()
    clear:SetScript("OnClick", function() search:SetText(""); search:ClearFocus(); EUI_Bags.ClearSearch() end)

    search:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
        EUI_Bags.ClearSearch()
    end)
    -- SetItemSearch is client-global and the bank reads isFiltered too: the
    -- bags, the reagent bag and an open bank all repaint when the game reports
    -- the search (EUI_Bags.SetSearchText), so both windows show the same filter.
    local searchChanged = EUI_Bags.WatchSearchBox(search, EUI_Bags.SetSearchText)
    search:SetScript("OnTextChanged", function(self, userInput)
        local text = self:GetText()
        placeholder:SetShown(text == "")
        clear:SetShown(text ~= "")
        searchChanged(userInput)
    end)

    local close = CreateFrame("Button", nil, header)
    close:SetSize(12, 12)
    close:SetPoint("RIGHT", -9, 0)
    close.icon = close:CreateTexture(nil, "OVERLAY")
    close.icon:SetAllPoints()
    close.icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
    close.icon:SetAlpha(0.7)
    close:SetScript("OnEnter", function() close.icon:SetAlpha(0.9) end)
    close:SetScript("OnLeave", function() close.icon:SetAlpha(0.7) end)
    if forever then
        ns.PositionForeverBagClose(close)
    end
    close:SetScript("OnClick", function()
        EUI_Bags:Hide()
        EUI_BagsReagent:Hide()
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUIDB.bagsVisible = false
        -- Controller cursor: keep Blizzard's hidden bag frames closed too.
        if EUI.PadInUse() then ns.PadReleaseBlizzBags() end
    end)
    EUI_Bags._closeBtn = close  -- Junk Marker mode lets a click on it through
    -- Controller cursor: Cancel finds each window's close control.
    if EUI.PadCP() then
        EUI_Bags.CloseButton = close
        EUI_BagsWindow.CloseButton = bagsBtn
    end

    -- Bottom-edge separator (1px physical pixel)
    if not forever then
        local PP = EUI and EUI.PP
        local px = (PP and PP.mult) or 1
        local hdrSep = header:CreateTexture(nil, "ARTWORK")
        hdrSep:SetHeight(px)
        hdrSep:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
        hdrSep:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 0)
        hdrSep:SetColorTexture(0.15, 0.15, 0.15, 1)
    end

    EUI_Bags.Header = header
    EUI_Bags._bagsBtn = bagsBtn
end

I.CreateHeader = CreateHeader
I.broken = false
