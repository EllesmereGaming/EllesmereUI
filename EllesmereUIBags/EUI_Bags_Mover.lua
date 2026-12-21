if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Mover.lua: paced item moves between containers (Empty Bag, Unequip, the sort's special-bag fill).
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local C_Container, C_Item = C_Container, C_Item
local ipairs, pairs, math = ipairs, pairs, math

local Mover = {}
ns.Mover = Mover

local PASSES, POLL, STUCK = 20, 0.2, 4

local function IsReagentSlot(bag)
    if bag ~= 5 or C_Container.GetContainerNumSlots(5) == 0 then return false end
    local _, family = C_Container.GetContainerNumFreeSlots(5)
    return (family or 0) == 0
end

local function BagFamily(bag)
    local _, family = C_Container.GetContainerNumFreeSlots(bag)
    return family or 0
end
Mover.BagFamily = BagFamily

-- A bag (quivers and ammo pouches too) reports the family it holds: never moved into a special bag
function Mover.ItemFamily(id)
    local classID = select(6, C_Item.GetItemInfoInstant(id))
    if classID == Enum.ItemClass.Container or classID == Enum.ItemClass.Quiver then return 0 end
    return C_Item.GetItemFamily(id) or 0
end

-- Whether container bag takes item id: a special bag its family, the reagent bag crafting reagents
function Mover.Accepts(bag, id)
    if IsReagentSlot(bag) then return select(17, C_Item.GetItemInfo(id)) == true end
    local family = BagFamily(bag)
    if family == 0 then return true end
    local f = Mover.ItemFamily(id)
    return f ~= 0 and bit.band(f, family) ~= 0
end

function Mover.IsSpecial(bag)
    return IsReagentSlot(bag) or BagFamily(bag) ~= 0
end

local function MaxStack(id, count)
    return C_Item.GetItemMaxStackSizeByID(id) or count
end

local function Key(b, s) return b * 1000 + s end

-- One pass of moves { fromBag, fromSlot, toBag, toSlot, split, itemID }, each slot once; also the stacks left without a place
function Mover.Plan(sources, targets, refused, reserved)
    refused = refused or {}
    local order = {}
    for _, tb in ipairs(targets) do if Mover.IsSpecial(tb) then order[#order + 1] = tb end end
    for _, tb in ipairs(targets) do if not Mover.IsSpecial(tb) then order[#order + 1] = tb end end
    local partial, free = {}, {}
    for _, tb in ipairs(order) do
        for slot = 1, C_Container.GetContainerNumSlots(tb) do
            local info = C_Container.GetContainerItemInfo(tb, slot)
            if not info then
                if not (reserved and reserved[Key(tb, slot)]) then free[#free + 1] = { tb, slot } end
            elseif info.itemID and not info.isLocked then
                local max = MaxStack(info.itemID, info.stackCount)
                if info.stackCount < max then
                    partial[#partial + 1] = { tb, slot, info.itemID, max - info.stackCount }
                end
            end
        end
    end
    local moves, used, left, locked = {}, {}, 0, 0
    for _, src in ipairs(sources) do
        local info = C_Container.GetContainerItemInfo(src[1], src[2])
        local id = info and info.itemID
        if id and not used[Key(src[1], src[2])] then
            local placed = false
            if not refused[id] and not info.isLocked then
                for _, p in ipairs(partial) do
                    local k = Key(p[1], p[2])
                    if p[3] == id and not used[k] and k ~= Key(src[1], src[2]) then
                        local n = math.min(p[4], info.stackCount)
                        moves[#moves + 1] = { src[1], src[2], p[1], p[2], n < info.stackCount and n or nil, id }
                        used[k], placed = true, true
                        break
                    end
                end
                if not placed then
                    for _, f in ipairs(free) do
                        local k = Key(f[1], f[2])
                        if not used[k] and Mover.Accepts(f[1], id) then
                            moves[#moves + 1] = { src[1], src[2], f[1], f[2], nil, id }
                            used[k], placed = true, true
                            break
                        end
                    end
                end
            end
            if placed then
                used[Key(src[1], src[2])] = true
            else
                left = left + 1
                if info.isLocked then locked = locked + 1 end
            end
        end
    end
    return moves, left, locked
end

local function Exec(m)
    if m[5] then C_Container.SplitContainerItem(m[1], m[2], m[5]) else C_Container.PickupContainerItem(m[1], m[2]) end
    C_Container.PickupContainerItem(m[3], m[4])
    if CursorHasItem() then ClearCursor(); return false end
    return true
end

local function AnyLocked(bags)
    for _, bag in ipairs(bags) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.isLocked then return true end
        end
    end
    return false
end

local jobs = {}

function Mover.Busy(key) return jobs[key] ~= nil end

-- job: key, bags, plan(refused) -> moves, left, locked; done(left, locked); the next pass waits until nothing in bags is locked
function Mover.Run(job)
    local token = {}
    jobs[job.key] = token
    job.refused = job.refused or {}
    local passes = 0
    local Pass
    local function Finish(left, locked)
        if jobs[job.key] ~= token then return end
        jobs[job.key] = nil
        if job.done then job.done(left, locked or 0) end
    end
    local function Wait(t0)
        C_Timer.After(POLL, function()
            if jobs[job.key] ~= token then return end
            if AnyLocked(job.bags) and GetTime() - t0 < STUCK then Wait(t0) else Pass() end
        end)
    end
    Pass = function()
        if jobs[job.key] ~= token then return end
        if InCombatLockdown() then
            ns.CombatQueue.Defer("bagsMover_" .. job.key, Pass)
            return
        end
        -- An item the player holds stays theirs: the job waits until it is put down
        if GetCursorInfo() then return Wait(GetTime()) end
        passes = passes + 1
        local moves, left, locked = job.plan(job.refused)
        local sent = 0
        for _, m in ipairs(moves) do
            if Exec(m) then sent = sent + 1 else job.refused[m[6]] = true end
        end
        if passes >= PASSES or #moves == 0 then return Finish(left, locked) end
        if sent == 0 then return Pass() end
        Wait(GetTime())
    end
    Pass()
end

function Mover.Cancel(key) jobs[key] = nil end

-- Every filled slot of bag, as Plan sources
function Mover.SlotsOf(bag)
    local out = {}
    for slot = 1, C_Container.GetContainerNumSlots(bag) do
        if C_Container.GetContainerItemInfo(bag, slot) then out[#out + 1] = { bag, slot } end
    end
    return out
end

function Mover.Without(list, bag)
    local out = {}
    for _, b in ipairs(list) do if b ~= bag then out[#out + 1] = b end end
    return out
end

-- The first free slot of a normal (not special) bag in targets
function Mover.FreeNormalSlot(targets)
    for _, tb in ipairs(targets) do
        if not Mover.IsSpecial(tb) then
            for slot = 1, C_Container.GetContainerNumSlots(tb) do
                if not C_Container.GetContainerItemInfo(tb, slot) then return tb, slot end
            end
        end
    end
end

-- Moves into the special bags in targets the items of the other bags that fit them; false when nothing to do
function Mover.FillSpecial(key, targets, done)
    local special, normal = {}, {}
    for _, b in ipairs(targets) do
        if Mover.IsSpecial(b) then special[#special + 1] = b else normal[#normal + 1] = b end
    end
    if #special == 0 or InCombatLockdown() then return false end
    Mover.Run({
        key = key, bags = targets, done = done,
        plan = function(refused)
            local sources = {}
            for _, b in ipairs(normal) do
                for _, s in ipairs(Mover.SlotsOf(b)) do
                    local id = C_Container.GetContainerItemInfo(s[1], s[2]).itemID
                    for _, sb in ipairs(special) do
                        if id and Mover.Accepts(sb, id) then sources[#sources + 1] = s; break end
                    end
                end
            end
            local moves = Mover.Plan(sources, special, refused)
            return moves, 0
        end,
    })
    return true
end

local SORT_BAGS = { 0, 1, 2, 3, 4, 5 }
-- WoW Forever: after the bags' sort, top up and fill the special bags; then done()
function ns.FillSpecialAfterSort(done)
    if not (EllesmereUI.IS_FOREVER and Mover.FillSpecial("sort_bags", SORT_BAGS, done and function() done() end)) then
        if done then done() end
    end
end

local function Say(msg)
    if UIErrorsFrame then UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1) end
end

local function Reserve(dest) return dest and { [Key(dest[1], dest[2])] = true } end

-- ctx: key, bag (container), targets (the window's containers), unequipTargets, pickupBag(); dest: a slot kept free
function Mover.EmptyBag(ctx, done, dest)
    local others, reserved = Mover.Without(ctx.targets, ctx.bag), Reserve(dest)
    Mover.Run({
        key = "empty_" .. ctx.key, bags = ctx.targets,
        plan = function(refused) return Mover.Plan(Mover.SlotsOf(ctx.bag), others, refused, reserved) end,
        done = function(left, locked)
            if done then return done(left, locked) end
            if locked > 0 then Say(EllesmereUI.Lf("Empty Bag: %1$d stack(s) are locked and stayed in the bag. Try again in a moment.", locked)) end
            if left > locked then Say(EllesmereUI.Lf("Empty Bag: %1$d stack(s) did not fit in the other bags.", left - locked)) end
        end,
    })
end

-- Why ctx's bag cannot be unequipped now (nil: it can): its items or the bag itself have no room; dest: the bag's free slot
function Mover.UnequipBlock(ctx, dest)
    local moves, left, locked = Mover.Plan(Mover.SlotsOf(ctx.bag), Mover.Without(ctx.targets, ctx.bag), nil, Reserve(dest))
    if left > locked then return EllesmereUI.L("Not enough room in the other bags to empty it.") end
    if locked > 0 then return EllesmereUI.L("An item in it is locked. Try again in a moment.") end
    if dest then return nil end
    local taken = {}
    for _, m in ipairs(moves) do taken[Key(m[3], m[4])] = true end
    for _, tb in ipairs(Mover.Without(ctx.unequipTargets, ctx.bag)) do
        if not Mover.IsSpecial(tb) then
            for slot = 1, C_Container.GetContainerNumSlots(tb) do
                if not C_Container.GetContainerItemInfo(tb, slot) and not taken[Key(tb, slot)] then return nil end
            end
        end
    end
    return EllesmereUI.L("No free slot for the bag once it is emptied.")
end

local function PlaceBag(ctx, dest, t0)
    if InCombatLockdown() then
        ns.CombatQueue.Defer("bagsUnequip_" .. ctx.key, function() PlaceBag(ctx, dest) end)
        return
    end
    t0 = t0 or GetTime()
    if GetCursorInfo() or (AnyLocked({ ctx.bag }) and GetTime() - t0 < STUCK) then
        C_Timer.After(POLL, function() PlaceBag(ctx, dest, t0) end)
        return
    end
    local tb, ts
    if dest and not C_Container.GetContainerItemInfo(dest[1], dest[2]) then
        tb, ts = dest[1], dest[2]
    else
        tb, ts = Mover.FreeNormalSlot(Mover.Without(ctx.unequipTargets, ctx.bag))
    end
    if not tb then Say(EllesmereUI.L("No free slot for the bag once it is emptied.")); return end
    ctx.pickupBag()
    C_Container.PickupContainerItem(tb, ts)
    if CursorHasItem() then ClearCursor() end
end

function Mover.Unequip(ctx, dest)
    local why = Mover.UnequipBlock(ctx, dest)
    if why then Say(why); return end
    Mover.EmptyBag(ctx, function(left)
        if left > 0 then Say(EllesmereUI.L("The bag could not be emptied, so it stays equipped.")); return end
        PlaceBag(ctx, dest)
    end, dest)
end

local contexts = {}
-- fn() -> the slot menu context of the bag in container, nil while it cannot move
function Mover.SetBagContext(container, fn) contexts[container] = fn end

-- The context of the bag on the cursor (an equipped bag or a WoW Forever bank bag), else nil
function ns.CursorBagContext()
    local from = ns.CursorBagContainer and ns.CursorBagContainer()
    local fn = from and contexts[from]
    return fn and fn()
end

-- The bag on the cursor into bag/slot when that is a free normal slot, else into the first free normal slot of targets.
-- Returns false when the cursor holds no such bag, else true and whether the move went ahead.
function ns.DropCursorBag(targets, bag, slot)
    local ctx = ns.CursorBagContext()
    if not ctx then return false end
    if InCombatLockdown() then Say(ERR_NOT_IN_COMBAT or ""); return true, false end
    local from = ctx.bag
    if not (bag and slot and bag ~= from and not Mover.IsSpecial(bag) and not C_Container.GetContainerItemInfo(bag, slot)) then
        bag, slot = Mover.FreeNormalSlot(Mover.Without(targets, from))
    end
    if not bag then Say(ERR_INV_FULL or ""); return true, false end
    if not Mover.SlotsOf(from)[1] then
        C_Container.PickupContainerItem(bag, slot)
        return true, true
    end
    local dest = { bag, slot }
    local why = Mover.UnequipBlock(ctx, dest)
    if why then Say(why); return true, false end
    -- The game refuses a bag that holds items: it goes back to its slot and moves once emptied
    ClearCursor()
    Mover.Unequip(ctx, dest)
    return true, true
end

local function Tip(e, text)
    e:SetEnabled(false)
    e:SetTooltip(function(tt) tt:AddLine(text, 1, 1, 1, true) end)
end

function Mover.AddBagMenu(root, ctx)
    local empty = root:CreateButton(EllesmereUI.L("Empty Bag"), function() Mover.EmptyBag(ctx) end)
    local unequip = root:CreateButton(EllesmereUI.L("Unequip"), function() Mover.Unequip(ctx) end)
    if InCombatLockdown() then
        Tip(empty, ERR_NOT_IN_COMBAT or "")
        Tip(unequip, ERR_NOT_IN_COMBAT or "")
        return
    end
    local slots = Mover.SlotsOf(ctx.bag)
    if not slots[1] then
        Tip(empty, EllesmereUI.L("The bag is empty."))
    elseif select(2, Mover.Plan(slots, Mover.Without(ctx.targets, ctx.bag))) == #slots then
        Tip(empty, EllesmereUI.L("Not enough room in the other bags to empty it."))
    end
    local why = Mover.UnequipBlock(ctx)
    if why then Tip(unequip, why) end
end

function ns.OpenBagSlotMenu(owner, ctx)
    MenuUtil.CreateContextMenu(owner, function(_, root) Mover.AddBagMenu(root, ctx) end)
end

I.broken = false
