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
local VisualSortCompare, GetItemMergeKey = I.VisualSortCompare, I.GetItemMergeKey

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._bagsInternals, which hands the value to every copy.
local selectedCategoryIndex = I.selectedCategoryIndex
I.categoryIndexSetters[#I.categoryIndexSetters + 1] = function(v) selectedCategoryIndex = v end

-------------------------------------------------------------------------------
--  UI Components -- Header
-------------------------------------------------------------------------------
-- Fits the title and item count between their start and the leftmost header icon
-- (SyncHeaderIcons). the count keeps its width while the title can still show
-- MIN_TITLE of itself (a long "Name's Inventory" truncates instead); past that the
-- count truncates first, then the title, both with "...". In a window too narrow
-- for the icons, the search box (they hang from its left edge) narrows first, so
-- they stay clear of the buttons that end 8 px before the title.
local MIN_TITLE = 60
local SEARCH_W, MIN_SEARCH_W = 160, 60
function EUI_Bags:FitHeaderText()
    local hdr, edge = self.Header, self._hdrEdge
    if not (hdr and edge) then return end
    local title, count = hdr.title, hdr.itemCount
    local tl, el = title:GetLeft(), edge:GetLeft()
    if not (tl and el) then return end
    local search = self._searchBox
    local sw = search:GetWidth()
    local over = tl - 2 - (el - (SEARCH_W - sw))  -- how far they overlap at full width
    local want = math.max(MIN_SEARCH_W, math.min(SEARCH_W, SEARCH_W - over))
    if math.abs(want - sw) > 0.1 then
        search:SetWidth(want)
        el = el + sw - want
    end
    local first, second = (count:GetText() or ""):match("^([^\n]+)\n(.+)$")
    if first and not hdr.slotLines then
        hdr.slotLines = {}
        for i = 1, 2 do
            local line = hdr:CreateFontString(nil, "OVERLAY")
            SetBagFont(line, 11)
            line:SetWordWrap(false)
            line:SetJustifyH("LEFT")
            hdr.slotLines[i] = line
        end
    end
    if hdr.slotLines then
        hdr.slotLines[1]:Hide()
        hdr.slotLines[2]:Hide()
    end
    -- the count's full width (two capacity lines: the wider one)
    local cw
    if first then
        local r, g, b = count:GetTextColor()
        for i = 1, 2 do
            local line = hdr.slotLines[i]
            line:SetFont(count:GetFont())
            line:SetTextColor(r, g, b, 1)
            line:SetText(i == 1 and first or second)
        end
        cw = math.max(hdr.slotLines[1]:GetUnboundedStringWidth(), hdr.slotLines[2]:GetUnboundedStringWidth())
    else
        cw = (count:GetText() or "") ~= "" and count:GetUnboundedStringWidth() or 0
    end
    local room = el - 12 - tl
    local tw = title:GetUnboundedStringWidth()
    local keep = cw > 0 and room - cw - 8 or room
    if tw > keep and keep >= MIN_TITLE then
        tw = keep
    elseif tw > room then
        title:SetWidth(math.max(room, 1))
        count:SetAlpha(0)
        return
    end
    title:SetWidth(tw + 1)
    local countRoom = room - tw - 8
    if first then
        local _, size = count:GetFont()
        for i = 1, 2 do
            local line = hdr.slotLines[i]
            line:SetPoint("LEFT", title, "RIGHT", 8, i == 1 and size / 2 or -size / 2)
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
    search:SetSize(SEARCH_W, 22)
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
    -- keepIgnored (MultiBag while an item is locked): the bags marked Ignore
    -- Clean Up are left whole, as Blizzard's sort leaves them.
    local function DoPhysicalSort(mergeOnly, keepIgnored)
        if InCombatLockdown() or physicalActive then return end  -- confirm popup can outlive the pull
        physicalActive = true
        -- Lock Item Positions (EllesmereUIBags_SortLock.lua): slots the run
        -- never moves an item from or onto (bag * 1000 + slot), or nil.
        local held = ns.SortLockedSlots and ns.SortLockedSlots(true)
        if keepIgnored and ns.SortLockAddIgnoredBags then held = ns.SortLockAddIgnoredBags(held) end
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
        -- Slots this run has moved an item from or onto (bag * 1000 + slot): a
        -- lock on one of them is a move of the run still in flight, any other
        -- lock is not the run's (a trade, a mail attachment).
        local touched = {}
        -- Slots whose item a bag refused this run (a retail profession bag takes
        -- only its trade's items): the item keeps its slot from then on and is
        -- not offered again (each refused place is an error message).
        local refusedAt = {}
        -- Max stack size per itemID, read once per run; uncached item data
        -- reads nil and is asked again.
        local maxStackByID = {}
        local function MaxStackOf(id)
            local maxStack = maxStackByID[id]
            if not maxStack then
                maxStack = select(8, C_Item.GetItemInfo(id))
                if maxStack then maxStackByID[id] = maxStack end
            end
            return maxStack
        end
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

        -- A sort pass that found only moves waiting on this run's own locked
        -- items (their answers came later than the settle): calls go() once
        -- none of those slots (slots: bag, slot pairs) is locked any more. No
        -- event at all: the backstop.
        local function WaitUnlocked(f, token, slots, go)
            local settle = {}
            f._settle = settle
            f:RegisterEvent("ITEM_LOCK_CHANGED")
            f:RegisterEvent("BAG_UPDATE_DELAYED")
            ArmBackstop(f, token)
            f:SetScript("OnEvent", function()
                if f._runToken ~= token or f._settle ~= settle then return end
                for i = 1, #slots, 2 do
                    local info = C_Container.GetContainerItemInfo(slots[i], slots[i + 1])
                    if info and info.isLocked then return end
                end
                f._settle = nil
                f._wait = nil
                f:UnregisterAllEvents()
                go()
            end)
        end

        -----------------------------------------------------------------------
        --  Phase 1: consolidate partial stacks (smallest onto largest of the same itemID; the engine performs the combine).
        -----------------------------------------------------------------------
        local function ConsolidateStacks(onDone)
            local function ByCount(a, b) return a.count < b.count end
            -- Pairs already sent, by their two slots and counts: one item ID in
            -- two links that do not stack only trades places, and the same pair
            -- comes back with the same counts (a merge always changes them), so
            -- it is not sent again and the merge passes end.
            local sentPairs = {}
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
                        if info and info.itemID and info.stackCount and not (held and held[bag * 1000 + slot]) then
                            -- Uncached item data counts as one per stack for now:
                            -- a later pass can still resolve it.
                            local maxStack = MaxStackOf(info.itemID) or 1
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
                            -- the two slots and the two counts, each pair low first
                            -- (a swap trades the counts between the slots)
                            local ks, kt = source.bag * 1000 + source.slot, target.bag * 1000 + target.slot
                            local pairKey = math.min(ks, kt) .. ":" .. math.max(ks, kt) .. ":"
                                .. source.count .. ":" .. target.count  -- ByCount: source.count <= target.count
                            local srcLoc = ItemLocation:CreateFromBagAndSlot(source.bag, source.slot)
                            local dstLoc = ItemLocation:CreateFromBagAndSlot(target.bag, target.slot)
                            if not sentPairs[pairKey] and not C_Item.IsLocked(srcLoc) and not C_Item.IsLocked(dstLoc) then
                                sentPairs[pairKey] = true
                                C_Container.PickupContainerItem(source.bag, source.slot)
                                C_Container.PickupContainerItem(target.bag, target.slot)
                                ClearCursor()
                                touched[source.bag * 1000 + source.slot] = true
                                touched[target.bag * 1000 + target.slot] = true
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
        -- Two ranges, each sorted to its own order and never trading items:
        -- bags 0-4 as one list (a WoW Forever special bag adds no slots: the
        -- passes leave it alone, RouteSpecial fills and packs it before them),
        -- and the reagent bag alone.
        -- The order: the run's categories in section order, then the visual
        -- sort, packed at the top (Sort to Bottom: at the bottom).
        --
        -- A moved item stays locked until the server answers, so a second move
        -- from or onto its slot in the same pass fails: a pass sends only moves
        -- whose slots no other move of it touches. The moves a range needs form
        -- cycles (each item goes where another one leaves), and a cycle of any
        -- length is two rounds of disjoint swaps (two reflections). So a range
        -- is sorted in two passes and the third finds nothing left; both ranges
        -- move in the same passes. (A walk that moved each item to its slot in
        -- turn sent moves from slots locked earlier in the same pass: a shift
        -- of the bags' contents by a new item went one slot per pass and ran
        -- out of passes with gaps left.)
        --
        -- Items that only their bag and slot tell apart (stacks of one item, the
        -- same gear twice) are one bucket, and any of them fits any of the
        -- bucket's slots: they never trade places with each other (two stacks
        -- of one item would merge), and a sorted range stays where it is.
        local MAX_SORT_PASSES = 15
        -- Per slot of a pass, both ranges in one list: bag, slot, the bucket it
        -- holds and the one it wants (an empty slot is bucket -1 in bags 0-4,
        -- -2 in the reagent bag), locked, itemID, merge key (the link less its
        -- crafter: GetItemMergeKey).
        local pBag, pSlot, pCur, pTgt, pLock, pID, pLink = {}, {}, {}, {}, {}, {}, {}
        -- The pass's swaps (slot pairs, flat), and the moves made of them
        local swaps, moveFrom, moveTo = {}, {}, {}
        -- Locked slots of the run's own moves that a pass waited on (bag, slot pairs)
        local blocked = {}
        -- Planning scratch, linked lists in arrays (no table per bucket)
        local waitHead, waitNext, waiting = {}, {}, {}
        local outHead, outNext = {}, {}
        local nodeStack, edgeStack, onPath = {}, {}, {}
        local pair2 = {}
        local oursBlocked = false
        -- Per slot of a pass: bag * 1000 + slot
        local pKey = {}
        -- Slots a move of the run left holding what they do not want (an item
        -- part-way through a reflection, or a gap): while one still does, the
        -- bags are half-way, a shuffle not to be drawn.
        local strayAt = {}

        local function SortCmp(a, b)
            if a._sectionOrder ~= b._sectionOrder then return a._sectionOrder < b._sectionOrder end
            return VisualSortCompare(a, b)
        end

        -- The first reflection of the cycle list[i0..i1] (each slot holds the
        -- bucket the slot before it wants): c_k = list[i1 - k] sends its item
        -- to c_(k+1), so swapping c_k with c_(1-k) now leaves every item one
        -- swap (c_j with c_(2-j), found by the next pass) from its slot. A
        -- two-slot cycle is done in this one swap. A cycle with a locked slot
        -- waits whole, for the run's own lock (noted in blocked).
        local function AddCycle(list, i0, i1)
            for i = i0, i1 do
                local p = list[i]
                if pLock[p] then
                    if touched[pBag[p] * 1000 + pSlot[p]] then
                        oursBlocked = true
                        blocked[#blocked + 1] = pBag[p]
                        blocked[#blocked + 1] = pSlot[p]
                    end
                    return
                end
            end
            local L = i1 - i0 + 1
            for k = 0, L - 1 do
                local m = (1 - k) % L
                if k < m then
                    swaps[#swaps + 1] = list[i1 - k]
                    swaps[#swaps + 1] = list[i1 - m]
                end
            end
        end

        -- The swaps of slots lo..hi: two-slot cycles first (a slot holding x and
        -- wanting y meets one holding y and wanting x), then the rest, read as
        -- an edge per slot from the bucket it holds to the one it wants, split
        -- into cycles that pass each bucket once (no two slots of a cycle hold
        -- one bucket). Every bucket is held by as many slots as want it, so the
        -- walk only ends where it began.
        local function PlanRange(lo, hi)
            wipe(waitHead)
            wipe(waiting)
            wipe(outHead)
            for p = lo, hi do
                local x, y = pCur[p], pTgt[p]
                if x ~= y then
                    local rk = (y + 8) * 65536 + (x + 8)
                    local q = waitHead[rk]
                    if q then
                        waitHead[rk] = waitNext[q]
                        waiting[q] = nil
                        pair2[1], pair2[2] = q, p
                        AddCycle(pair2, 1, 2)
                    else
                        local k = (x + 8) * 65536 + (y + 8)
                        waitNext[p] = waitHead[k]
                        waitHead[k] = p
                        waiting[p] = true
                    end
                end
            end
            for p = lo, hi do
                if waiting[p] then
                    local x = pCur[p]
                    outNext[p] = outHead[x]
                    outHead[x] = p
                end
            end
            for p0 = lo, hi do
                if waiting[p0] then
                    local node = pCur[p0]
                    local ns, es = 1, 0
                    nodeStack[1] = node
                    onPath[node] = 1
                    while true do
                        local e = outHead[node]
                        if not e then break end
                        outHead[node] = outNext[e]
                        waiting[e] = nil
                        es = es + 1
                        edgeStack[es] = e
                        local v = pTgt[e]
                        local j = onPath[v]
                        if j then
                            AddCycle(edgeStack, j, es)
                            for i = j + 1, ns do onPath[nodeStack[i]] = nil end
                            ns, es = j, j - 1
                        else
                            ns = ns + 1
                            nodeStack[ns] = v
                            onPath[v] = ns
                        end
                        node = v
                    end
                    for i = 1, ns do onPath[nodeStack[i]] = nil end
                end
            end
        end

        -- One pass over both ranges. beforeMoves: called once the pass knows it
        -- has moves to send, before they go out. Returns "moved" when it sent
        -- moves, "blocked" when all it found waits on the run's own locked moves
        -- (their slots in blocked), else false: sorted, or only moves that
        -- cannot be made are left.
        local function SortPass(beforeMoves)
            if InCombatLockdown() then return false end  -- combat started: stop moving items
            local special = ns.SpecialBags()
            local items, rangeItems = {}, { {}, {} }
            local lo, hi = {}, {}
            local n = 0
            for r = 1, 2 do
                lo[r] = n + 1
                local bagMin = r == 1 and 0 or 5
                for bag = bagMin, r == 1 and 4 or 5 do
                    local numSlots = (special and special[bag]) and 0 or C_Container.GetContainerNumSlots(bag)
                    for slot = 1, numSlots do
                        local info = C_Container.GetContainerItemInfo(bag, slot)
                        local key = bag * 1000 + slot
                        -- An item locked for another reason (a trade, a mail
                        -- attachment), or one a bag refused, keeps its slot: the
                        -- range sorts around it.
                        if not ((info and ((info.isLocked and not touched[key]) or refusedAt[key]))
                                or (held and held[key])) then
                            n = n + 1
                            pBag[n], pSlot[n], pKey[n] = bag, slot, key
                            pTgt[n] = -r
                            if info then
                                local link = C_Container.GetContainerItemLink(bag, slot)
                                pLock[n] = info.isLocked or false
                                pID[n], pLink[n] = info.itemID, GetItemMergeKey(link)
                                local d = {
                                    pos = n, bag = bag, slot = slot, info = info,
                                    itemLink = link,
                                    -- what an item with no link sorts by
                                    _sortName = "", _sortQuality = 0, _sortIlvl = 0,
                                    _sortType = "", _sortTrackRank = 0, _sortGear = false,
                                }
                                items[#items + 1] = d
                                local ri = rangeItems[r]
                                ri[#ri + 1] = d
                            else
                                pLock[n] = false
                                pID[n], pLink[n] = nil, nil
                                pCur[n] = -r
                            end
                        end
                    end
                end
                hi[r] = n
            end

            if #items == 0 then return false end

            EUI_CategoryManager:ClassifyAll(items, true)
            local cats = EUI_CategoryManager:GetCategories()
            local sectionOrder = {}
            local ord = 0
            local doneGroups = {}
            local dc = BP().bagDisabledCategories
            for ci, cat in ipairs(cats) do
                if cat.groupName then
                    if not doneGroups[cat.groupName] and not EUI_CategoryManager:IsCategoryOff(cat, dc) then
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
                -- The visual sort's last word is the bag and slot: left to the
                -- buckets here (the pass keeps each item's slot in pos).
                d.bag, d.slot = 0, 0
            end

            wipe(swaps)
            wipe(blocked)
            oursBlocked = false
            local bottom = BP().bagSortToBottom
            local bucket = 0
            for r = 1, 2 do
                local ri = rangeItems[r]
                local m = #ri
                if m > 0 then
                    table.sort(ri, SortCmp)
                    local first = lo[r] - 1 + (bottom and (hi[r] - lo[r] + 1 - m) or 0)
                    for k = 1, m do
                        local d = ri[k]
                        if k == 1 or SortCmp(ri[k - 1], d) then bucket = bucket + 1 end
                        pCur[d.pos] = bucket
                        pTgt[first + k] = bucket
                    end
                    PlanRange(lo[r], hi[r])
                end
            end

            -- Never a stack onto another stack of the same item (they would
            -- merge: one merge key, an item that stacks or may); items whose
            -- links differ past the crafter do not stack and trade places. The
            -- slot that holds an item is picked up first.
            local nm = 0
            for i = 1, #swaps, 2 do
                local p, q = swaps[i], swaps[i + 1]
                if not pID[p] then p, q = q, p end
                local id = pID[p]
                if id and not (pID[q] == id and pLink[q] == pLink[p] and MaxStackOf(id) ~= 1) then
                    nm = nm + 1
                    moveFrom[nm], moveTo[nm] = p, q
                end
            end
            local result = oursBlocked and "blocked" or false
            if nm == 0 then return result end
            if beforeMoves then
                -- A stray slot that now holds what it wants is settled; one that
                -- does not keeps the bags half-way, and nothing is drawn.
                local halfway = false
                for p = 1, n do
                    local k = pKey[p]
                    if strayAt[k] then
                        if pCur[p] ~= pTgt[p] then halfway = true else strayAt[k] = nil end
                    end
                end
                if not halfway then beforeMoves() end
            end
            for i = 1, nm do
                local p, q = moveFrom[i], moveTo[i]
                C_Container.PickupContainerItem(pBag[p], pSlot[p])
                C_Container.PickupContainerItem(pBag[q], pSlot[q])
                if CursorHasItem() then
                    -- Still held: the bag refused it. Put back; no answer comes.
                    ClearCursor()
                    refusedAt[pKey[p]] = true
                else
                    touched[pKey[p]] = true
                    touched[pKey[q]] = true
                    -- each slot now holds the other's bucket
                    strayAt[pKey[q]] = pCur[p] ~= pTgt[q] or nil
                    strayAt[pKey[p]] = pCur[q] ~= pTgt[p] or nil
                    result = "moved"
                end
            end
            return result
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

        local function RunSortPasses(onDone)
            local passes = 0
            local runToken = {}
            -- Past the two passes that sort the bags, a pass with moves to send
            -- first draws the moves made so far, so a long run never looks
            -- frozen; never while a slot is half-way through a reflection (a
            -- shuffle, SortPass's strayAt), only the bags as they were with
            -- items placed. refreshEnabled stays false (no event repaint, no
            -- new-item detection). An error in it is reported and the pass goes
            -- on: the run must reach its end, where the bags unfreeze and the
            -- sound effects come back.
            local function DrawRound()
                securecallfunction(EUI_Bags.RefreshInventory, EUI_Bags)
            end
            local function NextPass()
                passes = passes + 1
                local res = passes <= MAX_SORT_PASSES and SortPass(passes > 2 and DrawRound or nil)
                if res then
                    if not retryFrame then retryFrame = CreateFrame("Frame") end
                    retryFrame._runToken = runToken
                    if res == "moved" then
                        WaitSettled(retryFrame, runToken, 0, 5, NextPass)
                    else
                        WaitUnlocked(retryFrame, runToken, blocked, NextPass)
                    end
                else
                    if retryFrame then retryFrame:SetScript("OnEvent", nil) end
                    onDone()
                end
            end
            NextPass()
        end

        -- WoW Forever: the fifth slot's bag family, read once for the run (nil on
        -- retail; ns.FifthSlotFamily is its one reader).
        local fifthFamily = ns.FifthSlotFamily()
        -- catView: the run comes from All Items or a category view, whose routing
        -- leaves an item the player assigned to a category where it is (owner
        -- 2026-12-05); OneBag moves it as before. The category manager, whose
        -- GetAssignment answers this character's filings (Keep Gear per
        -- Character included), or nil.
        local function Assigned(catView)
            return catView and EUI_CategoryManager or nil
        end

        -- Moves crafting reagents from the main bags into the reagent bag's
        -- free slots, as Blizzard's sort does. Special bags are left alone.
        -- refused: itemIDs the reagent bag turned away this run, skipped from then on.
        -- reagent: itemID -> isCraftingReagent, read once per run (uncached data reads
        -- nil and is asked again on the next pass).
        -- assigned: Assigned(catView); an item it names stays put.
        local function RouteReagentsOnce(refused, reagent, assigned)
            if InCombatLockdown() then return false end
            local free = {}
            for slot = 1, C_Container.GetContainerNumSlots(5) do
                if not C_Container.GetContainerItemInfo(5, slot) and not (held and held[5000 + slot]) then
                    free[#free + 1] = slot
                end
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
                        if id and not info.isLocked and not refused[id] and not (assigned and assigned:GetAssignment(id))
                           and not (held and held[bag * 1000 + slot]) then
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
                                touched[bag * 1000 + slot] = true
                                touched[5000 + free[nextFree]] = true
                                nextFree = nextFree + 1
                                moved = true
                            end
                        end
                    end
                end
            end
            return moved
        end

        local function RouteReagents(onDone, catView)
            -- WoW Forever: the fifth slot also takes profession bags, which
            -- report a family and refuse most reagents, so such a bag is
            -- skipped; a reagent bag reports none.
            local family = fifthFamily
            local refused, reagent, assigned = {}, {}, Assigned(catView)
            if C_Container.GetContainerNumSlots(5) == 0 or (family and family ~= 0)
               or not RouteReagentsOnce(refused, reagent, assigned) then
                onDone()
                return
            end
            local passes = 1
            if not routeFrame then routeFrame = CreateFrame("Frame") end
            local runToken = {}
            routeFrame._runToken = runToken
            local function NextPass()
                passes = passes + 1
                if passes <= 3 and RouteReagentsOnce(refused, reagent, assigned) then
                    WaitSettled(routeFrame, runToken, 0, 5, NextPass)
                else
                    routeFrame:SetScript("OnEvent", nil)
                    onDone()
                end
            end
            WaitSettled(routeFrame, runToken, 0, 5, NextPass)
        end

        -- WoW Forever: fills special bags (and a fifth-slot bag with a family) with
        -- items of their family from bags 0-4, as Blizzard's sort does; a bag
        -- nothing went into is packed (to the back under Sort to Bottom). Each
        -- bag's family is ns.SpecialBags()'s value, the fifth's fifthFamily.
        -- packFifth: a OneBag run sorts bag 5 afterwards, so it is not packed then.
        -- inbound: target key -> source key of this routing's moves. A pass can
        -- start before the last one's answers are in (WaitSettled's timer), and
        -- an empty slot a move is still filling must count as taken: the sort
        -- passes never tidy a special bag, so a second item sent there would
        -- leave a gap.
        local function RouteSpecialOnce(special, refused, family, assigned, packFifth, inbound)
            if InCombatLockdown() then return false end
            -- An empty slot is still being filled while its move's source is locked.
            local function Taken(key)
                local src = inbound[key]
                if not src then return false end
                local info = C_Container.GetContainerItemInfo(math.floor(src / 1000), src % 1000)
                if info and info.isLocked then return true end
                inbound[key] = nil
                return false
            end
            local targets = {}
            for b in pairs(special) do targets[#targets + 1] = b end
            if fifthFamily and fifthFamily ~= 0 then targets[#targets + 1] = 5 end
            table.sort(targets)
            local moved = false
            local toBottom = BP().bagSortToBottom and true or false
            for _, tb in ipairs(targets) do
                local bagFamily = tb == 5 and fifthFamily or special[tb]
                local free = {}
                for slot = 1, C_Container.GetContainerNumSlots(tb) do
                    if not C_Container.GetContainerItemInfo(tb, slot) and not Taken(tb * 1000 + slot)
                       and not (held and held[tb * 1000 + slot]) then
                        free[#free + 1] = slot
                    end
                end
                local nextFree = 1
                for bag = 0, 4 do
                    if not special[bag] then
                        for slot = 1, C_Container.GetContainerNumSlots(bag) do
                            if nextFree > #free then break end
                            local info = C_Container.GetContainerItemInfo(bag, slot)
                            local id = info and info.itemID
                            if id and not info.isLocked and not refused[id] and not (assigned and assigned:GetAssignment(id))
                               and not (held and held[bag * 1000 + slot]) then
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
                                        touched[bag * 1000 + slot] = true
                                        touched[tb * 1000 + free[nextFree]] = true
                                        inbound[tb * 1000 + free[nextFree]] = bag * 1000 + slot
                                        nextFree = nextFree + 1
                                        moved = true
                                    end
                                end
                            end
                        end
                    end
                end
                -- Once nothing is filled in, pack the bag's items: no gaps left. e walks
                -- the empties from the packed end, f the items from the other end.
                if nextFree == 1 and (tb ~= 5 or packFifth) then
                    local n = C_Container.GetContainerNumSlots(tb)
                    local step = toBottom and -1 or 1
                    local e, f = toBottom and n or 1, toBottom and 1 or n
                    while true do
                        while (f - e) * step > 0
                              and (C_Container.GetContainerItemInfo(tb, e) or Taken(tb * 1000 + e)
                                   or (held and held[tb * 1000 + e])) do
                            e = e + step
                        end
                        local info = C_Container.GetContainerItemInfo(tb, f)
                        while (f - e) * step > 0 and (not info or info.isLocked or (held and held[tb * 1000 + f])) do
                            f = f - step
                            info = C_Container.GetContainerItemInfo(tb, f)
                        end
                        if (f - e) * step <= 0 then break end
                        C_Container.PickupContainerItem(tb, f)
                        C_Container.PickupContainerItem(tb, e)
                        if CursorHasItem() then ClearCursor(); break end
                        touched[tb * 1000 + f] = true
                        touched[tb * 1000 + e] = true
                        inbound[tb * 1000 + e] = tb * 1000 + f
                        moved = true
                        e, f = e + step, f - step
                    end
                end
            end
            return moved
        end

        local function RouteSpecial(onDone, catView)
            local special = ns.SpecialBags() or {}
            local fifth = fifthFamily
            local refused, family, assigned, inbound = {}, {}, Assigned(catView), {}
            -- A category view's run sorts no bag afterwards: bag 5 is packed then.
            local packFifth = catView and true or false
            if (not next(special) and not (fifth and fifth ~= 0))
               or not RouteSpecialOnce(special, refused, family, assigned, packFifth, inbound) then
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
                if passes <= 3 and RouteSpecialOnce(sp, refused, family, assigned, packFifth, inbound) then
                    WaitSettled(routeFrame, runToken, 0, 5, NextPass)
                else
                    routeFrame:SetScript("OnEvent", nil)
                    onDone()
                end
            end
            WaitSettled(routeFrame, runToken, 0, 5, NextPass)
        end

        local function RunSort()
            RouteSpecial(function() RouteReagents(function() RunSortPasses(FinishSort) end) end)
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
        -- mergeOnly: special and reagent bags still fill (an item assigned to a
        -- category stays put); the display sort saves its order and FinishSort
        -- refreshes the bags.
        local afterMerge = mergeOnly and function()
            RouteSpecial(function() RouteReagents(function() DoVisualSort(true); FinishSort() end, true) end, true)
        end or RunSort
        -- Lock Item Positions: locked gear that a gear swap left in another
        -- slot is sent back to its own first (that slot is in held), and the
        -- run begins once those moves have landed.
        if held and ns.SortLockReturn and ns.SortLockReturn() > 0 then
            if not consolidateFrame then consolidateFrame = CreateFrame("Frame") end
            local runToken = {}
            consolidateFrame._runToken = runToken
            WaitSettled(consolidateFrame, runToken, 0, 5, function() ConsolidateStacks(afterMerge) end)
        else
            ConsolidateStacks(afterMerge)
        end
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
    -- Hold on: a held window repaints without gaps; each click's timer ends its sort (clicks overlap).
    -- The sort's moves skip the new-item pass until its end (EUI_Bags.HoldNewItemPass).
    local function BlizzSortDone()
        UnlockSort()
        ns.Hold.EndSort("bags")
        EUI_Bags.HoldNewItemPass(false)
    end
    local function BlizzSortDoneUnheld()
        UnlockSort()
        EUI_Bags.HoldNewItemPass(false)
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
        -- after the call (its bag updates come later): one that errors leaves no hold behind
        EUI_Bags.HoldNewItemPass(true)
        C_Timer.After(3, hold and BlizzSortDone or BlizzSortDoneUnheld)
    end

    -- MultiBag: Blizzard's sort cannot leave a slot where it is, so while an
    -- item's position is locked (Lock Item Positions) EUI's own sort runs,
    -- leaving the locked slots and the bags marked Ignore Clean Up alone.
    local function DoMultiBagSort()
        if ns.SortLockedSlots and ns.SortLockedSlots() then
            DoPhysicalSort(false, true)
        else
            DoBlizzardSort()
        end
    end

    sort:SetScript("OnClick", function()
        if sortLocked or (InCombatLockdown() and SortMovesItems()) then return end
        -- a sort puts split stacks back together
        if EUI_Bags._unmergedLinks then wipe(EUI_Bags._unmergedLinks) end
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
                    outsidePanel = true,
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
                DoMultiBagSort()
            else
                EUI:ShowConfirmPopup({
                    title       = "MultiBag Sort",
                    message     = "MultiBag uses Blizzard's built-in sorting system, which reorganizes the items in your default Blizzard bags. The changes persist even if you disable EllesmereUI Bags.",
                    confirmText = "Sort",
                    cancelText  = "Cancel",
                    checkbox    = "Don't show me again",
                    outsidePanel = true,
                    onConfirm   = function(dontShowAgain)
                        if dontShowAgain then
                            if not EllesmereUIDB then EllesmereUIDB = {} end
                            EllesmereUIDB.bagMultiSortWarningDismissed = true
                        end
                        DoMultiBagSort()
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
