if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local ns = select(2, ...)

-- onCursor: a cursor change, or a lock change with an item held (sorts lock slots constantly)
function ns.WatchDropCursor(frame, onCursor, onEvent)
    local watch = CreateFrame("Frame")
    watch:SetScript("OnEvent", function(_, event)
        if onEvent then onEvent() end
        if event == "CURSOR_CHANGED" or GetCursorInfo() == "item" then onCursor() end
    end)
    frame:HookScript("OnShow", function()
        watch:RegisterEvent("CURSOR_CHANGED")
        watch:RegisterEvent("ITEM_LOCK_CHANGED")
    end)
    frame:HookScript("OnHide", function()
        watch:UnregisterEvent("CURSOR_CHANGED")
        watch:UnregisterEvent("ITEM_LOCK_CHANGED")
    end)
end

-- Empty custom categories appear while an item is carried and go when it is dropped.
function ns.EmptyCatsSync()
    local CM = _G.EUI_CategoryManager
    if not CM then return end
    local carrying = GetCursorInfo() == "item"
    if (CM._carrying == true) == carrying then return end
    CM._carrying = carrying
    for _, cat in ipairs(CM:GetCategories()) do
        if cat.isUserCreated then
            ns.RefreshBagWindows(true)
            return
        end
    end
end

local I = ns._bagsInternals
if not I or I.broken or not ns.CreatePlusButton then return end

local CHIP_W, CHIP_H, CHIP_INSET, CHIP_LEVEL = 76, 18, 4, 20

local sourceOf
local function BuildSourceSets()
    sourceOf = {}
    local BI = Enum and Enum.BagIndex
    if not BI then return end
    for name, id in pairs(BI) do
        if name == "Backpack" or name == "Keyring" or name:match("^Bag_%d+$") or name == "ReagentBag" then
            sourceOf[id] = "bags"
        elseif sourceOf[id] ~= "bags" and (name:match("^CharacterBankTab_%d+$") or name:match("^AccountBankTab_%d+$")
            or name == "Characterbanktab" or name == "Bank" or name == "BankBag" or name:match("^BankBag_%d+$")) then
            sourceOf[id] = "bank"
        end
    end
end

local function SourceFor(cursorType)
    if cursorType ~= "item" then return nil end
    if not sourceOf then BuildSourceSets() end
    local loc = C_Cursor.GetCursorItem()
    if loc and loc:IsBagAndSlot() then
        local src = sourceOf[(loc:GetBagAndSlot())]
        if src then return src end
    end
    return "other"
end

-- owner -> { n, frames, keys }: the headers registered since its last clear
local targets = {}
-- owner -> the chips over them, only while an item is held
local chips, built = {}, {}
local pool = {}
local registered = false
local dirty = true
local syncedID, syncedSrc, syncedBagsOff, syncedBankOff
local hooked = false
local assignTip

local function ChipDrop(self)
    if self._key == "pin" then ns.PinCursorItem() else ns.AssignCursorItem(self._key) end
end

local function NewChip()
    local chip = ns.CreatePlusButton(UIParent, nil)
    chip:SetSize(CHIP_W, CHIP_H)
    chip.plus:SetFont(EllesmereUI.GetFontPath("bags"), 11, EllesmereUI.GetFontOutlineFlag("bags"))
    chip.plus:SetText(EllesmereUI.L("+ Add here"))
    chip:SetScript("OnReceiveDrag", ChipDrop)
    chip:SetScript("OnClick", ChipDrop)
    chip:Hide()
    return chip
end

local function ReleaseChip(chip)
    ns.EndPlusHover(chip)
    chip:Hide()
    chip:ClearAllPoints()
    chip._key, chip._owner = nil, nil
    pool[#pool + 1] = chip
end

local function ReleaseChips(owner)
    local list = chips[owner]
    if list then
        for i = #list, 1, -1 do
            ReleaseChip(list[i])
            list[i] = nil
        end
    end
    built[owner] = false
end

local function ShowChips(owner, t)
    local list = chips[owner]
    if not list then list = {}; chips[owner] = list end
    for i = 1, t.n do
        local frame, key = t.frames[i], t.keys[i]
        local chip = table.remove(pool) or NewChip()
        chip._key, chip._owner = key, owner
        if key == "pin" then
            chip._plusTip = ns.PIN_PLUS_TIP
        else
            assignTip = assignTip or EllesmereUI.L("Assign this item to this category. Applies to every copy of the item. Middle-click an item to return it to automatic.")
            chip._plusTip = assignTip
        end
        chip:SetParent(frame)
        chip:SetFrameLevel(frame:GetFrameLevel() + CHIP_LEVEL)
        chip:ClearAllPoints()
        chip:SetPoint("RIGHT", frame, "RIGHT", -CHIP_INSET, 0)
        chip:Show()
        list[i] = chip
    end
    built[owner] = true
end

function ns.DropTargetsSync()
    if not registered then return end
    local cursorType, itemID = GetCursorInfo()
    if cursorType ~= "item" then itemID = nil end
    local src = SourceFor(cursorType)
    local bagsOff = ns.OfflineUp and ns.OfflineUp() or false
    local bankOff = ns.BankOfflineUp and ns.BankOfflineUp() or false
    if not dirty and itemID == syncedID and src == syncedSrc and bagsOff == syncedBagsOff and bankOff == syncedBankOff then return end
    dirty, syncedID, syncedSrc, syncedBagsOff, syncedBankOff = false, itemID, src, bagsOff, bankOff
    local live = src == "bags" or src == "bank"
    for owner, t in pairs(targets) do
        local show = live and not (owner == "bank" and bankOff or owner ~= "bank" and bagsOff)
        if not show then
            if chips[owner] and #chips[owner] > 0 then ReleaseChips(owner) end
        elseif not built[owner] then
            ReleaseChips(owner)
            ShowChips(owner, t)
        end
    end
end

local function WindowShown()
    dirty = true
    ns.DropTargetsSync()
end

-- frame: the header the chip overlays; catKey: a category's _defaultName or "pin"
function ns.RegisterDropTarget(owner, frame, catKey)
    local t = targets[owner]
    if not t then t = { n = 0, frames = {}, keys = {} }; targets[owner] = t end
    local n = t.n + 1
    t.n, t.frames[n], t.keys[n] = n, frame, catKey
    built[owner] = false
    registered = true
    dirty = true
    if not hooked and EUI_Bags then
        hooked = true
        EUI_Bags:HookScript("OnShow", WindowShown)
    end
end

function ns.ClearDropTargets(owner)
    local t = targets[owner]
    if not t then return end
    ReleaseChips(owner)
    t.n = 0
    dirty = true
end
