if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_ReleaseKey.lua
--  Release Spirit Key: Release Spirit takes a click only while the chosen key
--  is held, so nobody releases by accident while a resurrection is coming.
--
--  A plate of our own lies on the button and takes the clicks; with the key
--  held it lets the mouse through to Blizzard's button. That button is never
--  disabled, written or clicked by us, so releasing runs exactly as it does
--  without this. The popup's other buttons are left alone.
--
--  Cost: nothing is built until the first enable. The hook (installed once)
--  returns at once while off, and the key is watched only while the death
--  popup is open.
-------------------------------------------------------------------------------
local HELD = { SHIFT = IsShiftKeyDown, CTRL = IsControlKeyDown, ALT = IsAltKeyDown }

local plate, hints

local function AppliesHere()
    local _, where = IsInInstance()
    if where == "raid" then return EllesmereUIDB.releaseKeyRaid ~= false end
    if where == "party" then return EllesmereUIDB.releaseKeyDungeon ~= false end
    return EllesmereUIDB.releaseKeyElsewhere == true
end

local function OnKey(self)
    local held = HELD[EllesmereUIDB.releaseKey]()
    self:EnableMouse(not held)
    self:SetAlpha(held and 0 or 1)
end

local function BuildPlate()
    hints = {
        SHIFT = EllesmereUI.L("Hold Shift"),
        CTRL = EllesmereUI.L("Hold Ctrl"),
        ALT = EllesmereUI.L("Hold Alt"),
    }
    plate = CreateFrame("Button")
    plate:Hide()
    plate:RegisterForClicks("AnyUp")
    local bg = plate:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.08, 0.10, 0.95)
    plate.text = plate:CreateFontString(nil, "OVERLAY")
    plate.text:SetPoint("CENTER")
    plate.text:SetTextColor(1, 1, 1, 0.8)
    plate:SetScript("OnEvent", OnKey)
    -- The popup closed: Blizzard uses the same frame for its other popups.
    plate:SetScript("OnHide", function(self)
        self:UnregisterEvent("MODIFIER_STATE_CHANGED")
        self:Hide()
    end)
end

local function Sync()
    local key = EllesmereUIDB.releaseKey
    local popup = key and AppliesHere() and StaticPopup_FindVisible("DEATH")
    if not popup then
        if plate then plate:Hide() end
        return
    end
    if not plate then BuildPlate() end
    local button = popup:GetButton1()
    plate:SetParent(button)
    plate:SetAllPoints(button)
    plate:SetFrameLevel(button:GetFrameLevel() + 10)
    plate.text:SetFont(EllesmereUI.GetFontPath("extras"), 12, EllesmereUI.GetFontOutlineFlag("extras"))
    plate.text:SetText(hints[key])
    plate:RegisterEvent("MODIFIER_STATE_CHANGED")
    plate:Show()
    OnKey(plate)
end

local hooked
function EllesmereUI._applyReleaseKey()
    if EllesmereUIDB.releaseKey and not hooked then
        hooked = true
        hooksecurefunc("StaticPopup_Show", function(which)
            if which == "DEATH" and EllesmereUIDB.releaseKey then Sync() end
        end)
    end
    Sync()
end
