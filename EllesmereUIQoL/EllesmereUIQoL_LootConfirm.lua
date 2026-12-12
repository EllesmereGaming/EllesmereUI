if EUI_CLIENT_BLOCKED then return end
-- Closes Blizzard's CONFIRM_LOOT_ROLL popup route; reopening it would run its popup code tainted, so off needs a reload.

local frame = CreateFrame("Frame")
local active = false

local LR = EllesmereUI._LootRolls
local AUTO_KEY = { [1] = "autoConfirmNeed", [2] = "autoConfirmGreed" }

frame:SetScript("OnEvent", function(_, _, rollID, rollType)
    local key = AUTO_KEY[rollType]
    if key and LR.Get(key) then
        ConfirmLootRoll(rollID, rollType)
        return
    end
    EllesmereUI:ShowConfirmPopup({
        title       = "Bind on Pickup",
        message     = LOOT_NO_DROP:format(GetLootRollItemLink(rollID) or ""),
        confirmText = OKAY,
        cancelText  = CANCEL,
        onConfirm   = function() ConfirmLootRoll(rollID, rollType) end,
    })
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
