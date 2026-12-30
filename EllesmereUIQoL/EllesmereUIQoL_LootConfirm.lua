if EUI_CLIENT_BLOCKED then return end
-- Closes Blizzard's CONFIRM_LOOT_ROLL popup route; reopening it would run its popup code tainted, so off needs a reload.

local frame = CreateFrame("Frame")
local active = false
-- The popup asking for a roll, and that roll: it closes when the roll ends, as
-- Blizzard's does. The two cancel events are held only while it is open.
local asked, askedRoll

local LR = EllesmereUI._LootRolls
local AUTO_KEY = { [1] = "autoConfirmNeed", [2] = "autoConfirmGreed" }

local function Forget()
    asked, askedRoll = nil, nil
    frame:UnregisterEvent("CANCEL_LOOT_ROLL")
    frame:UnregisterEvent("CANCEL_ALL_LOOT_ROLLS")
end

frame:SetScript("OnEvent", function(_, event, rollID, rollType)
    if event ~= "CONFIRM_LOOT_ROLL" then
        if event == "CANCEL_ALL_LOOT_ROLLS" or rollID == askedRoll then
            EllesmereUI:CloseConfirmPopup(asked)
            Forget()
        end
        return
    end
    local key = AUTO_KEY[rollType]
    if key and LR.Get(key) then
        ConfirmLootRoll(rollID, rollType)
        return
    end
    local handle
    handle = EllesmereUI:ShowConfirmPopup({
        title       = "Bind on Pickup",
        message     = LOOT_NO_DROP:format(GetLootRollItemLink(rollID) or ""),
        confirmText = OKAY,
        cancelText  = CANCEL,
        outsidePanel = true,
        onConfirm   = function()
            if asked == handle then Forget() end
            ConfirmLootRoll(rollID, rollType)
        end,
        onCancel    = function() if asked == handle then Forget() end end,
    })
    asked, askedRoll = handle, rollID
    frame:RegisterEvent("CANCEL_LOOT_ROLL")
    frame:RegisterEvent("CANCEL_ALL_LOOT_ROLLS")
end)

function LR.ApplyAutoConfirm()
    if active or not LR.Get("autoConfirmBoP") then return end
    local ge = _G.GameEvent
    if not (ge and ge.UnregisterInternalEvent and type(ConfirmLootRoll) == "function") then return end
    frame:RegisterEvent("CONFIRM_LOOT_ROLL")
    ge.UnregisterInternalEvent("CONFIRM_LOOT_ROLL")
    active = true
end

function LR.AutoConfirmActive()
    return active
end
