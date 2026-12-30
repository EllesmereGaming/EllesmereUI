if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_ReleaseKey.lua
--  Release Spirit Key: Release Spirit takes a click only while the chosen key
--  is held, so nobody releases by accident while a resurrection is coming.
--
--  A plate of our own lies on the button and takes the clicks; with the key
--  held it lets the mouse through to Blizzard's button. That button is never
--  disabled, written or clicked by us, so releasing runs exactly as it does
--  without this. The popup's other buttons (Soulstone, Ankh, the recap) are
--  left alone. The plate wears the popup buttons' look: their border, corners,
--  font and colors.
--
--  Cost: nothing is built until the first enable. The hook (installed once)
--  returns at once while off, and the key is watched only while the death
--  popup is open.
--
--  Auto Release in Battlegrounds, at the end of the file: its event is
--  registered only while it is on.
-------------------------------------------------------------------------------
local _, ns = ...

local HELD = { SHIFT = IsShiftKeyDown, CTRL = IsControlKeyDown, ALT = IsAltKeyDown }

local BUTTON_RADIUS = 4  -- the popup skin's own (POPUP_BUTTON_RADIUS)
local DEFAULT_FILL = { r = 0.1, g = 0.1, b = 0.1, a = 0.8 }

local plate, hints

local function AppliesHere()
    local _, where = IsInInstance()
    if where == "raid" then return EllesmereUIDB.releaseKeyRaid ~= false end
    if where == "party" then return EllesmereUIDB.releaseKeyDungeon ~= false end
    -- Never in arenas and battlegrounds: nobody waits for a resurrection there.
    if where == "arena" or where == "pvp" then return false end
    return EllesmereUIDB.releaseKeyElsewhere == true
end

-- The plate's color: the player's, else the popup buttons'.
function EllesmereUI._releaseKeyColor()
    local c = EllesmereUIDB.releaseKeyColor
    if c then return c.r, c.g, c.b, 1 end
    c = EllesmereUIDB.popupMenuButtonBackgroundColor or DEFAULT_FILL
    return c.r, c.g, c.b, c.a or 0.8
end

local function Dress(button)
    -- The popup's own background lies under the fill, so Blizzard's label never
    -- shows through and a see-through color looks as it does on the other buttons.
    local under, RS = EllesmereUIDB.popupMenuBackgroundColor, EllesmereUI.RESKIN
    if under then
        plate.under:SetColorTexture(under.r, under.g, under.b, 1)
    else
        plate.under:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, 1)
    end
    plate.fill:SetColorTexture(EllesmereUI._releaseKeyColor())
    local applyBorder = EllesmereUI._applyBlizzardConfiguredBorder  -- nil without Blizzard Skins
    if applyBorder and EllesmereUIDB.reskinPopupsMenus ~= false then
        applyBorder(plate, "popupMenuButton", 1)
        EllesmereUI._roundBlizzardConfiguredBorder(plate, "popupMenuButton", plate.body,
            EllesmereUIDB.roundedButtons == false and 0 or BUTTON_RADIUS, true)
    end
    local label = button:GetFontString()
    plate.text:SetFont(label:GetFont())
    plate.text:SetTextColor(label:GetTextColor())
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
    plate.under = plate:CreateTexture(nil, "BACKGROUND", nil, -7)
    plate.under:SetAllPoints()
    plate.fill = plate:CreateTexture(nil, "BACKGROUND", nil, -6)
    plate.fill:SetAllPoints()
    plate.body = { plate.under, plate.fill }
    plate.text = plate:CreateFontString(nil, "OVERLAY")
    plate.text:SetPoint("CENTER")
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
    Dress(button)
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

-------------------------------------------------------------------------------
--  Auto Release in Battlegrounds: releases on death, except while the player
--  can resurrect themselves (Soulstone, Reincarnation).
-------------------------------------------------------------------------------
local deathWatch

function EllesmereUI._applyAutoRelease()
    local on = EllesmereUIDB.autoReleaseBG
    if on and not deathWatch then
        deathWatch = CreateFrame("Frame")
        deathWatch:SetScript("OnEvent", function()
            local _, where = IsInInstance()
            if where == "pvp" and not ns.HasUsableSelfRes() then RepopMe() end
        end)
    end
    if not deathWatch then return end
    if on then
        deathWatch:RegisterEvent("PLAYER_DEAD")
    else
        deathWatch:UnregisterEvent("PLAYER_DEAD")
    end
end
