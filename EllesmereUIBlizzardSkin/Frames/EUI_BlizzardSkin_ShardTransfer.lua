if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  The world refresh timer on WoW Forever (ShardTransferImminentFrame and its
--  minimize button, from Blizzard_SocialToast)
--
--  WoW Forever warns of a coming shard transfer ("World refresh in 9 Minutes")
--  with a toast of the social toast template, which Blizzard anchors once (its
--  OnLoad) above ChatAlertFrame: it sits over the chat, and leaves the screen
--  when the chat is at the top. Its minimize button hangs off its top left
--  corner. Two parts, both WoW Forever only:
--    The skin: its own card and key ("shardtransfer", enable key
--      reskinShardTransfer), the Friend Notifications toast's treatment (the
--      shell with no top bar, the flair burst cleared, the text in the house
--      font with Blizzard's color kept) and the minimize button as a small
--      shelled box with an icon of ours.
--    The position: a box of ours, an Unlock Mode element, that the toast is
--      anchored to, saved per profile (shardTransferPos); a profile with none
--      gets a one-time seed from Blizzard's own spot, pulled onto the screen,
--      so nothing moves until the box is dragged. Both frames stay on screen
--      (SetClampedToScreen; the toast's clamp rect takes in the button to its
--      left).
--  Taint: the toast's click shows Blizzard's shard transfer dialogs, so
--  nothing here writes a Lua field onto either frame: widget calls, script
--  hooks and frames of our own. Neither frame is protected, and Blizzard never
--  anchors the toast again after its OnLoad, so one anchor holds.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local WSkin = ns.WSkin
if not (WSkin and WSkin.RegisterWindow and WSkin.Shell) then return end

do
local TOAST, BUTTON = "ShardTransferImminentFrame", "ShardTransferImminentMinimizeButton"
-- The toast's own size (its height follows its text), and the room its
-- minimize button takes left of it (24 wide, 5 apart: SocialToast.lua).
local BOX_W, BOX_H = 250, 50
local BUTTON_ROOM = 29
-- Blizzard's spot: the toast's BOTTOMLEFT this far from ChatAlertFrame's TOPLEFT.
local BLIZZ_X, BLIZZ_Y = 30, 55
local ICON = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-resize-5.png"
local ICON_SIZE, ICON_A, ICON_HOVER_A = 14, 0.7, 1

local FD, GetFD = EllesmereUI.NewFrameData()

-- fn(frame) once the named frame exists (Blizzard_SocialToast loads at
-- startup there, so this is at once in practice).
local function WhenExists(name, fn)
    if _G[name] then fn(_G[name]); return end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_LOADED")
    ev:SetScript("OnEvent", function(self)
        local f = _G[name]
        if f then
            self:UnregisterAllEvents()
            fn(f)
        end
    end)
end

-------------------------------------------------------------------------------
--  The skin
-------------------------------------------------------------------------------
-- Blizzard's flair burst carries its own alpha animation, which wins over an
-- alpha write: its texture is cleared instead (as on the Friend Notifications toast).
local function ClearGlow(f)
    -- Its parent key is glow; WoW Forever names it <toast>GlowFrame.
    local glow = f.glow or _G[(f:GetName() or "") .. "GlowFrame"]
    if not glow then return end
    if glow.SetAtlas then glow:SetAtlas("") end
    if glow.SetTexture then glow:SetTexture("") end
    glow:SetAlpha(0)
end

local function SkinToast(f)
    if not f or f:IsForbidden() then return end
    -- The art is a backdrop (BACKDROP_TOAST_12_12) laid out as regions on the
    -- frame, which the shell fades; no top bar, there is no title row.
    WSkin.Shell("shardtransfer", f, { noTopBar = true })
    ClearGlow(f)
    -- The house font only: the color is Blizzard's, set once in its XML.
    if f.Text then
        WSkin.Font(f.Text)
        GetFD(f).font = f.Text:GetFont()
    end
end

-- True when Blizzard has put its look back on the toast: a backdrop piece
-- visible again, or the text off our font.
local function ToastRepainted(f)
    local edge = f.TopEdge or f.Center
    if edge and edge:GetAlpha() > 0 then return true end
    local font = GetFD(f).font
    return f.Text and font and f.Text:GetFont() ~= font or false
end

local function ButtonRepainted(b)
    local nt = b.GetNormalTexture and b:GetNormalTexture()
    return nt and nt:GetAlpha() > 0 or false
end

-- Blizzard redraws the toast's look while it stays up (its countdown is
-- updated in place, with no new show), which undoes the skin. A frame of
-- ours parented to it, so it ticks only while the toast is visible, checks a
-- few times a second and runs the skin again once the look is back.
local WATCH_EVERY = 0.25
local function Watch(target, repainted, skin)
    local d = GetFD(target)
    if d.watch then return end
    local w = CreateFrame("Frame", nil, target)
    d.watch = w
    local elapsed = 0
    w:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < WATCH_EVERY then return end
        elapsed = 0
        if repainted(target) then skin() end
    end)
end

local function SkinButton(b)
    if not b or b:IsForbidden() then return end
    WSkin.Shell("shardtransfer", b, { noTopBar = true })
    ClearGlow(b)
    -- Blizzard's red expand art, faded; an icon of ours on a frame of ours.
    local nt = b.GetNormalTexture and b:GetNormalTexture()
    if nt then nt:SetAlpha(0) end
    local d = GetFD(b)
    if d.icon then return end
    local host = CreateFrame("Frame", nil, b)
    host:SetAllPoints(b)
    host:SetFrameLevel(b:GetFrameLevel() + 2)
    local icon = host:CreateTexture(nil, "OVERLAY")
    icon:SetTexture(ICON)
    icon:SetSize(ICON_SIZE, ICON_SIZE)
    icon:SetPoint("CENTER")
    icon:SetAlpha(ICON_A)
    d.icon = icon
    b:HookScript("OnEnter", function() icon:SetAlpha(ICON_HOVER_A) end)
    b:HookScript("OnLeave", function() icon:SetAlpha(ICON_A) end)
end

WSkin.RegisterWindow({
    key = "shardtransfer",
    apply = function()
        -- One debounced pass per show, and the watch for Blizzard's
        -- redraws while it is up (Watch).
        WhenExists(TOAST, function(f)
            local skin = WSkin.Debounce(function() SkinToast(f) end)
            WSkin.HookShow(f, skin)
            Watch(f, ToastRepainted, skin)
            SkinToast(f)
        end)
        WhenExists(BUTTON, function(b)
            local skin = WSkin.Debounce(function() SkinButton(b) end)
            WSkin.HookShow(b, skin)
            Watch(b, ButtonRepainted, skin)
            SkinButton(b)
        end)
    end,
})

-------------------------------------------------------------------------------
--  The position: a box of ours in Unlock Mode, the toast anchored to it
-------------------------------------------------------------------------------
local box

local function Profile()
    return EllesmereUI.GetActiveProfileData()
end

local function EnsureBox()
    if box then return box end
    box = CreateFrame("Frame", "EllesmereUI_ShardTransferAnchor", UIParent)
    box:SetSize(BOX_W, BOX_H)
    box:EnableMouse(false)
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    return box
end

-- A box center (UIParent units, from its center) moved so the box, and the
-- minimize button left of it, are on the screen.
local function OnScreen(cx, cy)
    local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
    local minX, maxX = -uw / 2 + BOX_W / 2 + BUTTON_ROOM, uw / 2 - BOX_W / 2
    local minY, maxY = -uh / 2 + BOX_H / 2, uh / 2 - BOX_H / 2
    if cx < minX then cx = minX elseif cx > maxX then cx = maxX end
    if cy < minY then cy = minY elseif cy > maxY then cy = maxY end
    return cx, cy
end

-- One time per profile: where Blizzard puts the toast (above ChatAlertFrame,
-- read only), pulled onto the screen. Taken at the first toast or the first
-- Unlock Mode open, after the chat has its spot; retried until that frame
-- has a rect. A saved spot (seeded or dragged) is never overwritten.
local function EnsureSeeded()
    local prof = Profile()
    if not prof or prof.shardTransferPos then return end
    local alert = _G.ChatAlertFrame
    if not (alert and alert.GetLeft) then return end
    local l, t = alert:GetLeft(), alert:GetTop()
    if not l or not t then return end
    local us = UIParent:GetEffectiveScale()
    if not us or us <= 0 then return end
    local r = (alert:GetEffectiveScale() or us) / us
    local left, bottom = l * r + BLIZZ_X, t * r + BLIZZ_Y
    local cx = left + BOX_W / 2 - UIParent:GetWidth() / 2
    local cy = bottom + BOX_H / 2 - UIParent:GetHeight() / 2
    cx, cy = OnScreen(cx, cy)
    prof.shardTransferPos = { centerX = cx, centerY = cy }
end

-- The box at the active profile's spot (read live, so a profile switch
-- lands at the next apply or show). seed: take Blizzard's spot first when
-- the profile has none.
local boxPlaced = false
local function PositionFromSaved(seed)
    local b = EnsureBox()
    if seed then EnsureSeeded() end
    local prof = Profile()
    local pos = prof and prof.shardTransferPos
    if not (pos and pos.centerX and pos.centerY) then return end
    b:ClearAllPoints()
    b:SetPoint("CENTER", UIParent, "CENTER", pos.centerX, pos.centerY)
    boxPlaced = true
end

-- Both frames kept on the screen; the toast's clamp rect reaches over its
-- minimize button.
local function Clamp()
    local f = _G[TOAST]
    if f and not f:IsForbidden() then
        local d = GetFD(f)
        if not d.clamped then
            d.clamped = true
            f:SetClampedToScreen(true)
            f:SetClampRectInsets(-BUTTON_ROOM, 0, 0, 0)
        end
    end
    local btn = _G[BUTTON]
    if btn and not btn:IsForbidden() then
        local d = GetFD(btn)
        if not d.clamped then
            d.clamped = true
            btn:SetClampedToScreen(true)
        end
    end
end

-- The toast onto the box, once there is a spot (one anchor: Blizzard never
-- anchors it again).
local function TakeToast()
    local f = _G[TOAST]
    if not f or f:IsForbidden() or not box then return end
    local prof = Profile()
    if not (prof and prof.shardTransferPos) then return end
    local d = GetFD(f)
    if d.anchored then return end
    d.anchored = true
    f:ClearAllPoints()
    f:SetPoint("CENTER", box, "CENTER", 0, 0)
end

local function Apply()
    PositionFromSaved(true)
    TakeToast()
end

local function RegisterUnlock()
    if not (EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement) then return end
    local MK = EllesmereUI.MakeUnlockElement
    EllesmereUI:RegisterUnlockElements({
        MK({
            key      = "EBS_ShardTransfer",
            label    = "World Refresh Timer",
            group    = "Blizzard Windows",
            order    = 651,
            noResize          = true,  -- its height follows its text
            noAnchorTarget    = true,
            noAnchorTo        = true,
            noSizeMatchTarget = true,
            isHidden = function() return false end,
            -- Side-effect free: Unlock Mode calls it from its drag machinery.
            getFrame = function() return EnsureBox() end,
            getSize  = function() return BOX_W, BOX_H end,
            savePos = function(_, _point, _relPoint, x, y)
                -- CENTER/CENTER coords; on Cancel the box still sits at the
                -- dragged spot, so the live position is never read.
                local prof = Profile()
                if not prof then return end
                prof.shardTransferPos = { centerX = x, centerY = y }
            end,
            loadPos = function()
                EnsureSeeded()
                -- A box never placed (no toast yet this session) parks at the
                -- spot first.
                if not boxPlaced then PositionFromSaved(false) end
                local prof = Profile()
                local pos = prof and prof.shardTransferPos
                if pos and pos.centerX and pos.centerY then
                    return { point = "CENTER", relPoint = "CENTER", x = pos.centerX, y = pos.centerY }
                end
                return nil
            end,
            clearPos = function()
                -- The next apply seeds from Blizzard's spot again.
                local prof = Profile()
                if prof then prof.shardTransferPos = nil end
                Apply()
            end,
            applyPos = Apply,
        })
    })
end

-- Login: the frames clamped, the box and the toast at a saved spot (a
-- profile with none stays on Blizzard's anchor, clamped, until its first
-- toast seeds one), the element registered.
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    EnsureBox()
    RegisterUnlock()
    WhenExists(TOAST, function(f)
        Clamp()
        PositionFromSaved(false)
        TakeToast()
        -- Each toast lands at the active profile's spot (seeded at the first,
        -- moved by a profile switch since), except while an Unlock Mode
        -- session owns the box.
        f:HookScript("OnShow", function()
            if EllesmereUI._unlockActive then return end
            Apply()
        end)
    end)
    WhenExists(BUTTON, Clamp)
end)
end  -- world refresh timer do-block
