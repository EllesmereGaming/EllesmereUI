if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  Character Sheet Socket Panel
--
--  A bounded row of socket icons in the blank strip along the bottom
--  edge of the EUI-skinned character sheet, right-aligned. Under the stock
--  styles (Blizzard / Classic) it hangs below Blizzard's sheet instead, a
--  plate in the bottom tabs' own art at the bottom-right corner, with
--  Blizzard's item-button, menu and page-arrow art. Each icon is one
--  socket on a currently-equipped item:
--  filled sockets paint the gem, empty sockets paint the empty-socket texture.
--  Clicking a socket opens a flyout of socketable bag gems; clicking a gem
--  socket-sequences it into that exact socket index.
--
--  Zero cost when the sheet is closed: everything is built lazily on first
--  show, and WoW events are registered only while the Character tab is
--  shown (plus one ADDON_LOADED that waits for the socketing UI).
--  Zero taint: all UI frames are ours; Blizzard frames are HookScript-only
--  apart from the sanctioned SetUIPanelAttribute seat on ItemSocketingFrame;
--  no custom keys are written onto Blizzard-owned frames.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

-- Probe-and-fallback API locals. On Midnight/PTR some socket-session calls are
-- namespaced under C_ItemSocketInfo and some remain bare globals; resolve each
-- once here so a missing API simply yields nil (the panel stays empty).
local CIS              = _G.C_ItemSocketInfo
local GetNumSockets    = (CIS and CIS.GetNumSockets)     or _G.GetNumSockets
local ClickSocketBtn   = (CIS and CIS.ClickSocketButton) or _G.ClickSocketButton
local AcceptSocketsFn  = (CIS and CIS.AcceptSockets)   or _G.AcceptSockets
local CloseSocketFn    = (CIS and CIS.CloseSocketInfo) or _G.CloseSocketInfo
local SocketInvItem    = (CIS and CIS.SocketInventoryItem) or _G.SocketInventoryItem
local GetNewSocketInfoFn = (CIS and CIS.GetNewSocketInfo) or _G.GetNewSocketInfo
local GetNewSocketLinkFn = (CIS and CIS.GetNewSocketLink) or _G.GetNewSocketLink
local GetItemNumSockets = C_Item and C_Item.GetItemNumSockets
local GetItemGemFn     = C_Item and C_Item.GetItemGem
local GetItemStatsFn   = C_Item and C_Item.GetItemStats
local GetInfoInstant   = C_Item and C_Item.GetItemInfoInstant
local GetIconByID      = C_Item and C_Item.GetItemIconByID
local GetItemCountFn   = C_Item.GetItemCount
local CClear           = _G.ClearCursor
local CHasItem         = _G.CursorHasItem

-- Constants. SIZE, PAD, PAGE_BUTTON_W, EDGE_X, ICON_Y, FLY_PAD and
-- FLY_BOTTOM hold the EllesmereUI look's layout; the bootstrap swaps in the
-- stock plate's values once, at login, when the latched sheet style is
-- Blizzard or Classic (STOCK), before anything is built.
local SIZE       = 28
local PAD        = 4
local MAX_SOCKET_ICONS = 7
local PAGE_BUTTON_W = 12
local EDGE_X     = 0    -- padding between the panel's edges and its first/last icon
local ICON_Y     = 0    -- vertical offset of the icon row inside the panel
local FLY_PAD    = 4    -- flyout row inset (left, right, top)
local FLY_BOTTOM = 4    -- flyout space below the last row
local MIN_W      = 0    -- narrowest panel (the stock plate's two tab end caps)
local STOCK      = false
local ROW_H      = 20   -- gem flyout row height
local FLYOUT_W   = 240
local MAX_FLYOUT_ROWS = 12   -- flyout caps here; extra gems scroll with the wheel
local GEM_CLASS  = (Enum and Enum.ItemClass and Enum.ItemClass.Gem) or 3
local EMPTY_SOCKET_TEX = "Interface\\ItemSocketingFrame\\UI-EmptySocket-Prismatic"

-- Character-sheet order: left column, right column, then weapons.
-- Skip shirt/tabard; each item's sockets stay in socket-index order.
local SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17 }

-- State (all plain Lua tables / our own frames -- nothing lives on Blizzard frames)
local sockets   = {}      -- ordered list of { slot, socketIndex, gemLink, emptyName }
local iconPool  = {}      -- pooled socket icon buttons
local gemCache  = {}      -- deduped bag gems: { itemID, link, tex }
local relevantItems = {}  -- itemID -> true for equipped socketed items + their gems
local gemRows   = {}      -- pooled flyout rows
local pending   = nil     -- in-flight socket action
local panel               -- the panel frame
local seasonPanel         -- optional vault / Midnight folio shortcuts
local flyout              -- the gem flyout frame
local catcher             -- full-screen click-catcher behind the flyout
local evtFrame            -- our event frame
local built    = false
local shownEvents = false
local gemDirty = true
local pendingGemLoads = {} -- itemID -> true: bag gems whose data load we requested
local socketLoadRequested = {} -- gem itemID -> true: equipped-gem data loads we requested
local activeIcon = nil    -- icon whose flyout is currently open
local socketPage = 0
local prevPage, nextPage
local flyoutScroll = 0    -- top gem index offset when the gem list overflows MAX_FLYOUT_ROWS
local flyoutHoverMode = false -- flyout opened by hovering an empty socket (auto-closes on leave)
local ourSession = false  -- a socketing session WE opened is (or may still be) live

--------------------------------------------------------------------------------
--  Helpers
--------------------------------------------------------------------------------

-- Rarity -> border color (local copy; do not reach into CharacterSheet.lua).
local function GemBorderColor(rarity)
    if (rarity or 0) >= 3 then
        return 1.00, 0.82, 0.00, 1   -- gold
    end
    return 0.75, 0.75, 0.75, 1        -- silver
end

-- Build a short "+16 Versatility & +7 Critical Strike" summary for a gem.
local function GetGemStatText(gemLink)
    if not gemLink then return "" end
    local parts
    if GetItemStatsFn then
        local stats = GetItemStatsFn(gemLink)
        if stats then
            -- Stat keys are global-string tokens ("ITEM_MOD_HASTE_RATING_SHORT",
            -- "ITEM_MOD_VERSATILITY", ...); _G[key] is the localized stat name.
            for key, val in pairs(stats) do
                if type(key) == "string" and type(val) == "number" and val > 0
                    and key:find("^ITEM_MOD_") then
                    local name = _G[key]
                    if type(name) == "string" and name ~= "" then
                        parts = parts or {}
                        parts[#parts + 1] = "+" .. val .. " " .. name
                    end
                end
            end
        end
    end
    if parts and #parts > 0 then
        table.sort(parts)
        return table.concat(parts, " & ")
    end
    -- Fallback: the gem's own name.
    if C_Item and C_Item.GetItemInfo then
        local nm = C_Item.GetItemInfo(gemLink)
        if nm then return nm end
    end
    return "Gem"
end

-- Find the first bag slot currently holding the given gem itemID.
local function FindBagSlotForItem(itemID)
    if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
        return nil
    end
    local maxBag = _G.NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            -- GetContainerItemID reads the slot directly and works before the
            -- item's data is cached; GetContainerItemInfo returns nil for an
            -- item this client has never seen (e.g. fresh from the mailbox).
            local id = C_Container.GetContainerItemID and C_Container.GetContainerItemID(bag, slot)
            if not id then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                id = info and info.itemID
            end
            if id == itemID then
                return bag, slot
            end
        end
    end
    return nil
end

-- Scan bags for socketable gems (lazy; only when a flyout opens with dirty cache).
local function ScanBagGems()
    for i = #gemCache, 1, -1 do gemCache[i] = nil end
    if not (C_Container and C_Container.GetContainerNumSlots
        and C_Container.GetContainerItemInfo and GetInfoInstant) then
        gemDirty = false
        return
    end
    local seen = {}
    local maxBag = _G.NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            -- GetContainerItemID works before the item's data is cached;
            -- GetContainerItemInfo returns nil for an item this client has
            -- never seen (e.g. a gem fresh from the mailbox), which made new
            -- gems invisible until something else forced the cache.
            local itemID = C_Container.GetContainerItemID and C_Container.GetContainerItemID(bag, slot)
            if not itemID then
                local info = C_Container.GetContainerItemInfo(bag, slot)
                itemID = info and info.itemID
            end
            if itemID and not seen[itemID] then
                local _, _, _, _, tex, classID = GetInfoInstant(itemID)
                if classID == GEM_CLASS then
                    seen[itemID] = true
                    local link = (C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)) or nil
                    if not link then
                        -- Data not loaded yet: request it; the row upgrades
                        -- (stat label + tooltip link) when ITEM_DATA_LOAD_RESULT
                        -- lands and the handler repopulates the flyout.
                        pendingGemLoads[itemID] = true
                        if C_Item and C_Item.RequestLoadItemDataByID then
                            C_Item.RequestLoadItemDataByID(itemID)
                        end
                    end
                    gemCache[#gemCache + 1] = {
                        itemID = itemID,
                        link   = link,
                        tex    = tex,
                    }
                end
            end
        end
    end
    gemDirty = false
end

--------------------------------------------------------------------------------
--  Socket action sequence (event-driven, no timers)
--------------------------------------------------------------------------------

-- Seat the socketing window beside the sheet. It is registered as a "left"
-- panel that outranks the character sheet (pushable 0 against the sheet's 3),
-- so showing it shoves the sheet into the center slot and back again on
-- close: a whole-screen shuffle for every strip action. Ranked equal to the
-- sheet, the panel manager seats it in the center slot next to the sheet
-- instead, for strip actions and manual sessions alike. Panel attributes are
-- the sanctioned insecure-to-secure channel, so this taints nothing.
local socketWindowSeated = false
local function SeatSocketWindow()
    if socketWindowSeated then return true end
    local f = _G.ItemSocketingFrame
    if not (f and _G.SetUIPanelAttribute) then return false end
    socketWindowSeated = true
    _G.SetUIPanelAttribute(f, "pushable", 3)
    return true
end

-- End a socketing session the way the player does: hide the window. Its own
-- OnHide handler closes the session, which is the one and only CloseSocketInfo
-- call and SOCKET_INFO_CLOSE for it; calling CloseSocketInfo here as well ends
-- the session a second time, nested inside that handler. The window is never
-- made invisible: when it cannot be hidden (combat) it stays on screen so the
-- player can close it by hand.
local function SafeCloseSession()
    local f = _G.ItemSocketingFrame
    if f and f:IsShown() then
        if not InCombatLockdown() and HideUIPanel then
            HideUIPanel(f)
        end
    elseif CloseSocketFn then
        -- No window on screen: close the bare session directly.
        CloseSocketFn()
    end
end

local RebuildSockets   -- forward declaration
local LayoutSockets
local CloseFlyout      -- forward declaration
local OpenFlyout       -- forward declaration
local MaybeCloseHoverFlyout -- forward declaration

-- Triggered from a gem-row OnClick (a genuine hardware event).
local function DoSocket(targetSlot, socketIndex, gemItemID)
    if InCombatLockdown() then
        if UIErrorsFrame then
            UIErrorsFrame:AddMessage(_G.ERR_NOT_IN_COMBAT or "Can't do that in combat.", 1, 0.1, 0.1)
        end
        return
    end
    if CHasItem and CHasItem() then return end            -- don't hijack a held item
    if ItemSocketingFrame and ItemSocketingFrame:IsShown() then
        if pending then
            -- Our previous action is still completing (waiting for its result);
            -- it closes the window itself. Ending it now would cut the
            -- socketing short.
            return
        end
        if ourSession then
            -- Leftover window from our own completed action (its result event
            -- never closed it): end it now so socketing is not silently dead
            -- until the user closes it by hand. Never reopen in the same click --
            -- the old session's SOCKET_INFO_CLOSE would wipe the new pending
            -- mid-flight. The flyout stays open; the next gem click goes through.
            SafeCloseSession()
        end
        return   -- manual session: never hijack
    end
    if not SocketInvItem then return end
    pending = { slot = targetSlot, socketIndex = socketIndex, gemItemID = gemItemID, acted = false }
    ourSession = true
    SocketInvItem(targetSlot)   -- opens the LoD session; we act inside SOCKET_INFO_UPDATE
    CloseFlyout()
end

-- Accept exactly once, and only after the session reports the placed gem as
-- the socket's new gem (the same condition that enables the window's own
-- Apply button); an accept issued before that does nothing. Updates after the
-- accept (the refresh that follows the result) change nothing here. Another
-- gem in the socket is the player's own: it ends the pick and waits for Apply.
local function AcceptPlacedGem()
    if not pending or pending.accepted then return end
    local name = GetNewSocketInfoFn and GetNewSocketInfoFn(pending.socketIndex)
    if name then
        local link = GetNewSocketLinkFn and GetNewSocketLinkFn(pending.socketIndex)
        if not link or GetInfoInstant(link) ~= pending.gemItemID then
            pending = nil
            return
        end
        pending.accepted = true
        if AcceptSocketsFn then AcceptSocketsFn() end
    end
end

-- Runs inside SOCKET_INFO_UPDATE: places the gem once the session is ready,
-- then accepts once the placement is reported.
local function OnSocketInfoUpdate()
    if not pending then return end
    if pending.acted then
        AcceptPlacedGem()
        return
    end
    local nSock = GetNumSockets and GetNumSockets()
    if not nSock or pending.socketIndex > nSock then
        -- Session not ready / mismatch: wait for the next update. No timer.
        return
    end
    pending.acted = true

    local bag, slot = FindBagSlotForItem(pending.gemItemID)
    if not bag then
        pending = nil
        SafeCloseSession()
        return
    end

    if C_Container and C_Container.PickupContainerItem then
        C_Container.PickupContainerItem(bag, slot)
    end
    -- Placing takes the gem off the cursor. One that never got there (locked in
    -- the bag) or is still there after the click (refused) was not placed.
    local held = CHasItem and CHasItem()
    if ClickSocketBtn then ClickSocketBtn(pending.socketIndex) end
    local placed = held and not CHasItem()
    if CClear then CClear() end
    -- The placement may already be reported (an update fired inside the
    -- click); otherwise the next SOCKET_INFO_UPDATE accepts it. Confirmation
    -- dialogs (binding, refunds) stay Blizzard's: the window is open for them.
    AcceptPlacedGem()
    -- Not placed: the pick is over. The window stays open for the player; the
    -- next gem click ends it as a leftover (DoSocket).
    if not placed and pending and not pending.accepted then pending = nil end
end

--------------------------------------------------------------------------------
--  Icon painting
--------------------------------------------------------------------------------

local PP = EllesmereUI and EllesmereUI.PanelPP

-- Stat letters on a socket icon ("VC" for a Versatility/Critical Strike gem,
-- largest first), centred along its bottom edge. Opt-in
-- (charSheetSocketPanelStats); "" for an empty socket, a gem with no
-- secondary stat, or a gem whose data has not loaded yet (the load result
-- repaints the strip).
local function PaintStatLetters(btn, gemLink)
    local text = ""
    if gemLink and EllesmereUIDB and EllesmereUIDB.charSheetSocketPanelStats == true then
        text = EllesmereUI.GetItemStatLetters(gemLink)
    end
    local fs = btn.statLetters
    if text == "" then
        if fs then fs:SetText("") end
        return
    end
    if not fs then
        local font = EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
        fs = btn:CreateFontString(nil, "OVERLAY", nil, 7)
        fs:SetFont(font, 10, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
        fs:SetPoint("BOTTOM", btn, "BOTTOM", 0, 1)
        fs:SetTextColor(1, 1, 1, 1)
        btn.statLetters = fs
    end
    fs:SetText(text)
end

local function PaintFilledIcon(btn, gemLink)
    local icon = btn.icon
    -- Clear atlas / color-texture mode before applying a fileID.
    if icon.SetAtlas then icon:SetAtlas(nil) end
    icon:SetColorTexture(0, 0, 0, 0)
    icon:SetTexture(nil)
    if icon.SetVertexColor then icon:SetVertexColor(1, 1, 1, 1) end

    local tex
    if GetInfoInstant then tex = select(5, GetInfoInstant(gemLink)) end
    if (not tex) and GetIconByID then
        -- GetItemIconByID wants a numeric itemID, not a link.
        local iid = tonumber(gemLink:match("item:(%d+)"))
        if iid then tex = GetIconByID(iid) end
    end
    icon:SetTexture(tex)
    btn:SetAlpha(1)

    -- Rarity border (default silver; upgrades async once item data loads).
    local rarity = 2
    local known = false
    if C_Item and C_Item.GetItemInfo then
        local _, _, r = C_Item.GetItemInfo(gemLink)
        if r then rarity = r; known = true end
    end
    if STOCK then
        -- Blizzard's item-button rule: a quality-tinted frame, none for a
        -- quality the color manager has no color for, and none until the
        -- gem's data has loaded (the load result repaints it).
        local qb = btn.qualityBorder
        local c = known and ColorManager and ColorManager.GetColorDataForBagItemQuality
            and ColorManager.GetColorDataForBagItemQuality(rarity)
        if qb then
            if c then
                qb:SetVertexColor(c.r, c.g, c.b, 1)
                qb:Show()
            else
                qb:Hide()
            end
        end
    elseif PP and PP.SetBorderColor then
        PP.SetBorderColor(btn, GemBorderColor(rarity))
    end
end

local function PaintEmptyIcon(btn)
    local icon = btn.icon
    if icon.SetAtlas then icon:SetAtlas(nil) end
    icon:SetColorTexture(0, 0, 0, 0)
    icon:SetTexture(nil)
    if icon.SetVertexColor then icon:SetVertexColor(1, 1, 1, 1) end
    icon:SetTexture(EMPTY_SOCKET_TEX)
    if STOCK then
        btn:SetAlpha(1)
        if btn.qualityBorder then btn.qualityBorder:Hide() end
        return
    end
    btn:SetAlpha(0.85)
    if PP and PP.SetBorderColor then
        PP.SetBorderColor(btn, 1, 1, 1, 0.4)
    end
end

--------------------------------------------------------------------------------
--  Hovered-gem slot glow
--  Hovering a socket icon plays the standard proc glow over the equipment
--  slot button holding that gem. Modern WoW Glow is a FlipBook style: the
--  animation is a C-side AnimationGroup, so no Lua runs while it plays, and
--  the wrapper is created lazily on first hover and fully stopped + hidden
--  on leave / sheet close -- zero cost while not hovering. Taint-safe: the
--  wrapper is OUR frame (parented to CharacterFrame, like the panel); the
--  Blizzard slot button is only ever read (GetID, size, level) and used as
--  an anchor target -- never written to, reparented, or hooked.
--------------------------------------------------------------------------------
local slotGlow          -- our lazy wrapper frame
local slotButtons       -- lazy [invSlotID] = Blizzard slot button

local SLOT_BUTTON_NAMES = {
    "Head", "Neck", "Shoulder", "Chest", "Waist", "Legs", "Feet", "Wrist",
    "Hands", "Finger0", "Finger1", "Trinket0", "Trinket1", "Back",
    "MainHand", "SecondaryHand",
}

local function SlotButtonFor(slotID)
    if not slotButtons then
        slotButtons = {}
        for _, n in ipairs(SLOT_BUTTON_NAMES) do
            local b = _G["Character" .. n .. "Slot"]
            -- Keyed by the button's own inventory ID, never a hardcoded pairing.
            if b and b.GetID then slotButtons[b:GetID()] = b end
        end
    end
    return slotButtons[slotID]
end

local function StopSlotGlow()
    if not slotGlow then return end
    local G = EllesmereUI and EllesmereUI.Glows
    if G and G.StopGlow then G.StopGlow(slotGlow) end
    slotGlow:Hide()
end

local function StartSlotGlow(slotID)
    local G = EllesmereUI and EllesmereUI.Glows
    if not (G and G.StartGlow) then return end
    local slotBtn = SlotButtonFor(slotID)
    if not slotBtn then return end
    if not slotGlow then
        slotGlow = CreateFrame("Frame", nil, CharacterFrame)
    end
    slotGlow:ClearAllPoints()
    slotGlow:SetAllPoints(slotBtn)
    slotGlow:SetFrameStrata(slotBtn:GetFrameStrata())
    slotGlow:SetFrameLevel(slotBtn:GetFrameLevel() + 5)
    slotGlow:Show()
    local w, h = slotBtn:GetWidth(), slotBtn:GetHeight()
    if not w or w < 1 then w = 37 end
    if not h or h < 1 then h = w end
    -- Style 6 = Modern WoW Glow (proc-loop FlipBook).
    G.StartGlow(slotGlow, 6, w, 1, 1, 1, nil, h)
end

-- Both bottom strips share the socket icon's size, border and hover treatment.
local function CreatePanelIcon(parent)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(SIZE, SIZE)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(btn)
    btn.icon = icon

    if STOCK then
        -- Blizzard's item-button look: the icon uncropped, a quality-tinted
        -- WhiteIconFrame (painted per socket) and the square ADD highlight.
        local qb = btn:CreateTexture(nil, "OVERLAY")
        qb:SetAllPoints(btn)
        qb:SetTexture("Interface\\Common\\WhiteIconFrame")
        qb:Hide()
        btn.qualityBorder = qb
        local hov = btn:CreateTexture(nil, "HIGHLIGHT")
        hov:SetAllPoints(btn)
        hov:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hov:SetBlendMode("ADD")
    else
        -- Standard icon zoom: crop the baked-in dark edge ring off icon art.
        icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

        if PP and PP.CreateBorder then
            PP.CreateBorder(btn, 1, 1, 1, 0.4, 1, "OVERLAY", 7)
        end

        -- Hover wash
        local hov = btn:CreateTexture(nil, "HIGHLIGHT")
        hov:SetAllPoints(btn)
        hov:SetColorTexture(1, 1, 1, 0.1)
    end

    return btn
end

local function AcquireIcon(i)
    local btn = iconPool[i]
    if btn then return btn end
    btn = CreatePanelIcon(panel)

    btn:SetScript("OnEnter", function(self)
        local rec = self.euiSock
        if not rec then return end
        -- Slot locator glow first: independent of tooltip suppression.
        StartSlotGlow(rec.slot)
        -- Hover-to-suggest: an EMPTY socket opens the gem flyout on hover so a
        -- single click on a gem sockets it (click-socket-then-click-gem doubles
        -- the clicks across a many-socket session). Filled sockets keep the
        -- explicit click -- replacing destroys the old gem. Never hijack a
        -- sticky (click-opened) flyout; re-hovering the open icon is a no-op.
        if not rec.gemLink and not InCombatLockdown() then
            local open = flyout and flyout:IsShown()
            if not (open and (activeIcon == self or not flyoutHoverMode)) then
                OpenFlyout(self, rec.slot, rec.socketIndex, true)
            end
        end
        if EllesmereUI and EllesmereUI._tooltipSuppressedByMode
            and EllesmereUI._tooltipSuppressedByMode(GameTooltip) then
            return
        end
        if rec.gemLink then
            -- Filled socket: real item tooltip (sanctioned item-tooltip surface).
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(rec.gemLink)
            GameTooltip:Show()
        else
            -- Empty socket: plain-text hint uses the EUI widget tooltip.
            EllesmereUI.ShowWidgetTooltip(self,
                EllesmereUI.L(rec.emptyName or "Empty Socket")
                    .. EllesmereUI.L("\nPick a gem from the list to socket it."),
                { anchor = "right" })
        end
    end)
    btn:SetScript("OnLeave", function()
        StopSlotGlow()
        MaybeCloseHoverFlyout()
        GameTooltip:Hide()
        EllesmereUI.HideWidgetTooltip()
    end)
    btn:SetScript("OnClick", function(self)
        local rec = self.euiSock
        if not rec then return end
        if InCombatLockdown() then
            if UIErrorsFrame then
                UIErrorsFrame:AddMessage(_G.ERR_NOT_IN_COMBAT or "Can't do that in combat.", 1, 0.1, 0.1)
            end
            return
        end
        -- Toggle: clicking the open icon again closes its flyout. A
        -- hover-opened flyout is pinned sticky instead (the natural read of
        -- clicking the socket whose suggestions are already showing).
        if activeIcon == self and flyout and flyout:IsShown() then
            if flyoutHoverMode then
                flyoutHoverMode = false
                if catcher then catcher:Show() end
                return
            end
            CloseFlyout()
            return
        end
        OpenFlyout(self, rec.slot, rec.socketIndex)
    end)

    iconPool[i] = btn
    return btn
end

--------------------------------------------------------------------------------
--  Rebuild + layout
--------------------------------------------------------------------------------

-- Best-effort empty-socket type name for an equipped item (cosmetic tooltip line).
local function ItemEmptySocketName(link)
    if not GetItemStatsFn then return nil end
    local stats = GetItemStatsFn(link)
    if not stats then return nil end
    local found
    for key in pairs(stats) do
        if type(key) == "string" and key:find("EMPTY_SOCKET") then
            if found then return nil end   -- more than one type -> ambiguous
            found = key
        end
    end
    if found then
        return _G[found] or "Empty Socket"
    end
    return nil
end

-- Read the gem itemID for a socket index straight out of the equipped item's
-- link (gem IDs are fields 3-6 of the item string). This needs no item-data
-- cache, unlike C_Item.GetItemGem, which returns nil until the GEM's own item
-- is cached and so painted filled sockets as empty on the first open after
-- login. The extra parens around select() are required: it returns every field
-- from that position onward, and a second value would become tonumber's base.
local function GemIDFromLink(link, idx)
    local itemString = link:match("item:([%-%d:]+)")
    if not itemString then return nil end
    local gid = tonumber((select(idx + 2, strsplit(":", itemString))))
    if gid and gid > 0 then return gid end
    return nil
end

RebuildSockets = function()
    for i = #sockets, 1, -1 do sockets[i] = nil end
    for k in pairs(relevantItems) do relevantItems[k] = nil end

    if GetItemNumSockets and GetItemGemFn then
        for _, slot in ipairs(SLOTS) do
            local link = GetInventoryItemLink("player", slot)
            if link then
                local num = GetItemNumSockets(link) or 0
                if num > 0 then
                    local emptyName = ItemEmptySocketName(link)
                    -- Track the equipped item's itemID so a late data-load for it
                    -- (rarity/stats) can trigger a targeted refresh.
                    if GetInfoInstant then
                        local iid = GetInfoInstant(link)
                        if iid then relevantItems[iid] = true end
                    end
                    for idx = 1, num do
                        local _, gemLink = GetItemGemFn(link, idx)
                        if not gemLink then
                            -- Uncached gem: build a bare link from the ID in the
                            -- equipped link (the icon still resolves instantly
                            -- via GetItemInfoInstant) and request the real data;
                            -- the ITEM_DATA_LOAD_RESULT rebuild then upgrades
                            -- the rarity border and tooltip. Requested at most
                            -- once per sheet-open so a failed load cannot chain
                            -- request -> result -> rebuild -> request forever.
                            local gid = GemIDFromLink(link, idx)
                            if gid then
                                gemLink = "item:" .. gid
                                if not socketLoadRequested[gid]
                                    and C_Item and C_Item.RequestLoadItemDataByID then
                                    socketLoadRequested[gid] = true
                                    C_Item.RequestLoadItemDataByID(gid)
                                end
                            end
                        end
                        if gemLink and GetInfoInstant then
                            local giid = GetInfoInstant(gemLink)
                            if giid then relevantItems[giid] = true end
                        end
                        sockets[#sockets + 1] = {
                            slot = slot,
                            socketIndex = idx,
                            gemLink = gemLink,
                            emptyName = emptyName or "Empty Socket",
                        }
                    end
                end
            end
        end
    end

    LayoutSockets()
end

local function ChangeSocketPage(delta)
    local last = math.max(0, math.ceil(#sockets / (MAX_SOCKET_ICONS - 1)) - 1)
    local page = math.max(0, math.min(last, socketPage + delta))
    if page == socketPage then return end
    CloseFlyout()
    StopSlotGlow()
    GameTooltip:Hide()
    EllesmereUI.HideWidgetTooltip()
    socketPage = page
    LayoutSockets()
end

local function BuildPageButton(text, delta, tip)
    local btn = CreateFrame("Button", nil, panel)
    if STOCK then
        -- The gear flyout's own page arrows; their disabled art shows the ends.
        local art = (delta < 0) and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage"
            or "Interface\\Buttons\\UI-SpellbookIcon-NextPage"
        btn:SetSize(PAGE_BUTTON_W, PAGE_BUTTON_W)
        btn:SetNormalTexture(art .. "-Up")
        btn:SetPushedTexture(art .. "-Down")
        btn:SetDisabledTexture(art .. "-Disabled")
        btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    else
        btn:SetSize(PAGE_BUTTON_W, SIZE)
        local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetAllPoints(btn)
        label:SetText(text)
    end
    btn:SetScript("OnClick", function() ChangeSocketPage(delta) end)
    btn:SetScript("OnEnter", function(self)
        EllesmereUI.ShowWidgetTooltip(self, tip)
    end)
    btn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    return btn
end

LayoutSockets = function()
    if not panel then return end

    panel:ClearAllPoints()
    if seasonPanel and seasonPanel:IsShown() then
        local gap = STOCK and 12 or PAD -- stock tab art overhangs both plates
        panel:SetPoint(STOCK and "TOPRIGHT" or "BOTTOMRIGHT", seasonPanel,
            STOCK and "TOPLEFT" or "BOTTOMLEFT", -gap, 0)
    elseif STOCK then
        panel:SetPoint("TOPRIGHT", CharacterFrame, "BOTTOMRIGHT", -15, 2)
    else
        panel:SetPoint("BOTTOMRIGHT", CharacterFrame, "BOTTOMRIGHT", -10, 6)
    end

    -- Season shortcuts only move the strip; its original capacity is unchanged.
    local count = #sockets
    local paged = count > MAX_SOCKET_ICONS
    -- Reserve one icon's width for the arrows. On the EllesmereUI look that
    -- keeps the strip no wider than the seven-socket layout, including on the
    -- last page; the stock plate's larger arrows make its paged plate wider.
    local perPage = paged and (MAX_SOCKET_ICONS - 1) or MAX_SOCKET_ICONS
    local last = math.max(0, math.ceil(count / perPage) - 1)
    socketPage = math.min(socketPage, last)
    local first = socketPage * perPage
    local visible = math.min(perPage, count - first)
    if activeIcon then
        local old = activeIcon.euiSock
        local keep = false
        for i = 1, visible do
            local rec = sockets[first + i]
            if activeIcon == iconPool[i] and old and old.slot == rec.slot
                and old.socketIndex == rec.socketIndex then keep = true; break end
        end
        if not keep then CloseFlyout(); StopSlotGlow() end
    end
    if paged and not prevPage then
        prevPage = BuildPageButton("<", -1, EllesmereUI.L("Previous sockets"))
        nextPage = BuildPageButton(">", 1, EllesmereUI.L("Next sockets"))
        prevPage:SetPoint("LEFT", panel, "LEFT", EDGE_X, ICON_Y)
        nextPage:SetPoint("RIGHT", panel, "RIGHT", -EDGE_X, ICON_Y)
    end
    if prevPage then
        prevPage:SetShown(paged)
        nextPage:SetShown(paged)
        prevPage:SetEnabled(socketPage > 0)
        nextPage:SetEnabled(socketPage < last)
        prevPage:SetAlpha((STOCK or socketPage > 0) and 1 or 0.3)
        nextPage:SetAlpha((STOCK or socketPage < last) and 1 or 0.3)
    end

    -- Hide all pooled icons first.
    for _, btn in ipairs(iconPool) do
        btn:Hide()
        btn.euiSock = nil
    end

    -- The durability footer label sits beside this strip on the EllesmereUI
    -- sheet only (the stock styles move that label to the stats header).
    if count == 0 then
        panel:Hide()
        if not STOCK and EllesmereUI and EllesmereUI._updateCharSheetDurability then
            EllesmereUI._updateCharSheetDurability()
        end
        return
    end

    -- Arrows (one each side when paged) + icons + edge padding. On the
    -- EllesmereUI look the two arrows fill exactly one icon slot, so this is
    -- the seven-slot width. A plate kept wider by MIN_W centres the row.
    local contentW = 2 * EDGE_X + (paged and 2 * (PAGE_BUTTON_W + PAD) or 0)
        + (paged and perPage or visible) * (SIZE + PAD) - PAD
    local panelW = math.max(MIN_W, contentW)
    local shift = (panelW - contentW) / 2

    for i = 1, visible do
        local rec = sockets[first + i]
        local btn = AcquireIcon(i)
        btn.euiSock = rec
        if rec.gemLink then
            PaintFilledIcon(btn, rec.gemLink)
        else
            PaintEmptyIcon(btn)
        end
        PaintStatLetters(btn, rec.gemLink)
        btn:ClearAllPoints()
        btn:SetPoint("LEFT", panel, "LEFT",
            shift + EDGE_X + (paged and (PAGE_BUTTON_W + PAD) or 0) + (i - 1) * (SIZE + PAD), ICON_Y)
        btn:Show()
    end

    panel:SetWidth(panelW)
    panel:Show()
    if not STOCK and EllesmereUI and EllesmereUI._updateCharSheetDurability then
        EllesmereUI._updateCharSheetDurability()
    end
end

--------------------------------------------------------------------------------
--  Flyout
--------------------------------------------------------------------------------

local function AcquireGemRow(i)
    local row = gemRows[i]
    if row then return row end

    row = CreateFrame("Button", nil, flyout)
    row:SetHeight(ROW_H)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(ROW_H - 2, ROW_H - 2)
    icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.icon = icon

    local fontPath = (EllesmereUI.GetFontPath("blizzardSkin")) or STANDARD_TEXT_FONT
    local label = row:CreateFontString(nil, "OVERLAY")
    label:SetFont(fontPath, 11, "")
    label:SetPoint("LEFT", icon, "RIGHT", 5, 0)
    label:SetJustifyH("LEFT")
    row.label = label

    local count = row:CreateFontString(nil, "OVERLAY")
    count:SetFont(fontPath, 11, "")
    count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    count:SetJustifyH("RIGHT")
    count:SetTextColor(0.7, 0.7, 0.7)
    row.count = count

    local hov = row:CreateTexture(nil, "HIGHLIGHT")
    hov:SetAllPoints(row)
    if STOCK then
        -- Blizzard's menu row highlight.
        hov:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        hov:SetBlendMode("ADD")
    else
        hov:SetColorTexture(1, 1, 1, 0.1)
    end

    row:SetScript("OnEnter", function(self)
        if not self.gemLink then return end
        if EllesmereUI and EllesmereUI._tooltipSuppressedByMode
            and EllesmereUI._tooltipSuppressedByMode(GameTooltip) then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.gemLink)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
        MaybeCloseHoverFlyout()
    end)
    row:SetScript("OnClick", function(self)
        if not self.gemItemID then return end
        DoSocket(flyout.targetSlot, flyout.targetSocketIndex, self.gemItemID)
    end)

    gemRows[i] = row
    return row
end

local function PopulateFlyout()
    if gemDirty then ScanBagGems() end

    for _, row in ipairs(gemRows) do
        row:Hide()
        row.gemItemID = nil
        row.gemLink = nil
    end

    local n = #gemCache
    local shown = 0
    if n == 0 then
        -- Single greyed "no gems" row.
        local row = AcquireGemRow(1)
        row.icon:SetTexture(nil)
        row.icon:SetColorTexture(0, 0, 0, 0)
        row.label:SetText(EllesmereUI.L("No gems in bags."))
        row.label:SetTextColor(0.5, 0.5, 0.5)
        row.count:SetText("")
        row.gemItemID = nil
        row.gemLink = nil
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", flyout, "TOPLEFT", FLY_PAD, -FLY_PAD)
        row:SetPoint("TOPRIGHT", flyout, "TOPRIGHT", -FLY_PAD, -FLY_PAD)
        row:Show()
        shown = 1
    else
        -- Render at most MAX_FLYOUT_ROWS at a time; the wheel scrolls the window
        -- so a large gem inventory never produces an off-screen, unreachable list.
        local visible = n
        if visible > MAX_FLYOUT_ROWS then visible = MAX_FLYOUT_ROWS end
        local maxScroll = n - visible
        if flyoutScroll < 0 then flyoutScroll = 0 end
        if flyoutScroll > maxScroll then flyoutScroll = maxScroll end
        for vis = 1, visible do
            local g = gemCache[flyoutScroll + vis]
            local row = AcquireGemRow(vis)
            row.icon:SetTexture(g.tex)
            row.icon:SetColorTexture(0, 0, 0, 0)
            row.icon:SetTexture(g.tex)
            row.label:SetTextColor(1, 1, 1)
            row.label:SetText(g.link and GetGemStatText(g.link) or "Loading...")
            local c = (GetItemCountFn and GetItemCountFn(g.itemID)) or 1
            row.count:SetText(c .. "x")
            row.gemItemID = g.itemID
            row.gemLink = g.link
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", flyout, "TOPLEFT", FLY_PAD, -FLY_PAD - (vis - 1) * ROW_H)
            row:SetPoint("TOPRIGHT", flyout, "TOPRIGHT", -FLY_PAD, -FLY_PAD - (vis - 1) * ROW_H)
            row:Show()
            shown = vis
        end
    end

    flyout:SetHeight(FLY_PAD + FLY_BOTTOM + shown * ROW_H)
end

local function BuildFlyout()
    if flyout then return end

    -- Full-screen click-catcher (our frame), just below the flyout strata.
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN")
    catcher:EnableMouse(true)
    catcher:RegisterForClicks("AnyUp")
    catcher:Hide()
    catcher:SetScript("OnClick", function() CloseFlyout() end)

    flyout = CreateFrame("Frame", "EUI_CharSheet_SocketFlyout", UIParent)
    flyout:SetWidth(FLYOUT_W)
    flyout:SetHeight(ROW_H + 8)
    flyout:SetFrameStrata("FULLSCREEN_DIALOG")
    flyout:Hide()

    local bg = flyout:CreateTexture(nil, "BACKGROUND")
    if STOCK then
        -- Blizzard's dropdown menu background, placed as its menus place it.
        bg:SetAtlas("common-dropdown-bg")
        bg:SetPoint("TOPLEFT", flyout, "TOPLEFT", -10, 3)
        bg:SetPoint("BOTTOMRIGHT", flyout, "BOTTOMRIGHT", 10, -3)
        bg:SetAlpha(0.925)
    else
        bg:SetAllPoints(flyout)
        bg:SetColorTexture(0.06, 0.06, 0.06, 0.95)
        if PP and PP.CreateBorder then
            PP.CreateBorder(flyout, 0.2, 0.2, 0.2, 1, 1, "OVERLAY", 1)
        end
    end

    -- Mouse-enabled so the hover-opened flyout can watch its own OnLeave; also
    -- keeps clicks on the menu background from falling through to the sheet.
    flyout:EnableMouse(true)
    flyout:SetScript("OnLeave", function() MaybeCloseHoverFlyout() end)

    flyout:EnableMouseWheel(true)
    flyout:SetScript("OnMouseWheel", function(self, delta)
        if #gemCache <= MAX_FLYOUT_ROWS then return end
        flyoutScroll = flyoutScroll - delta   -- wheel down (-1) advances the window
        PopulateFlyout()
    end)

    flyout:EnableKeyboard(true)
    flyout:SetPropagateKeyboardInput(true)
    flyout:SetScript("OnKeyDown", function(self, key)
        -- SetPropagateKeyboardInput is protected in combat; the flyout is
        -- already being closed by PLAYER_REGEN_DISABLED at that point.
        if InCombatLockdown() then return end
        if key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            CloseFlyout()
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
end

OpenFlyout = function(iconBtn, targetSlot, targetSocketIndex, hoverMode)
    BuildFlyout()
    -- Close any existing flyout first.
    CloseFlyout()

    flyoutHoverMode = hoverMode and true or false
    flyout.targetSlot = targetSlot
    flyout.targetSocketIndex = targetSocketIndex
    activeIcon = iconBtn
    flyoutScroll = 0

    PopulateFlyout()

    -- Anchor below the icon, flip upward if it would clip the screen bottom.
    -- The stock plate extends below its icons: drop past its bottom edge so
    -- the menu does not cover the tab art.
    flyout:ClearAllPoints()
    local h = flyout:GetHeight()
    local btnBottom = iconBtn:GetBottom() or 0
    local drop = 0
    if STOCK and panel then
        drop = btnBottom - (panel:GetBottom() or btnBottom)
    end
    if (btnBottom - drop - h - 6) < 0 then
        flyout:SetPoint("BOTTOMLEFT", iconBtn, "TOPLEFT", 0, 4)
    else
        flyout:SetPoint("TOPLEFT", iconBtn, "BOTTOMLEFT", 0, -4 - drop)
    end

    -- Always start in pass-through state: an ESCAPE-close leaves propagate
    -- false on the hidden frame, which would swallow the first key next open.
    flyout:SetPropagateKeyboardInput(true)

    -- Hover mode has no click-catcher: the flyout dismisses itself when the
    -- cursor leaves it, and a stray hover must never eat an unrelated click.
    -- A click on the socket icon pins it sticky, which shows the catcher.
    if not flyoutHoverMode then catcher:Show() end
    flyout:Show()

    -- Watch for combat while the flyout is open.
    if evtFrame then evtFrame:RegisterEvent("PLAYER_REGEN_DISABLED") end
end

CloseFlyout = function()
    if flyout then flyout:Hide() end
    if catcher then catcher:Hide() end
    activeIcon = nil
    flyoutHoverMode = false
    if evtFrame then evtFrame:UnregisterEvent("PLAYER_REGEN_DISABLED") end
end

-- Hover-opened flyouts dismiss when the cursor is over neither the flyout nor
-- the socket icon that opened it. Called from the OnLeave of every surface
-- involved (icon, flyout body, gem rows) -- purely event-driven, no polling.
MaybeCloseHoverFlyout = function()
    if not flyoutHoverMode then return end
    if not (flyout and flyout:IsShown()) then return end
    -- The margin bridges the 4px anchor gap between icon and flyout so the
    -- cursor can travel across it without this check closing the menu.
    if flyout:IsMouseOver(8, -8, -8, 8) then return end
    if activeIcon and activeIcon:IsMouseOver() then return end
    CloseFlyout()
end

--------------------------------------------------------------------------------
--  Events (registered only while the panel is shown)
--------------------------------------------------------------------------------

local function EventValid(event)
    if C_EventUtils and C_EventUtils.IsEventValid then
        return C_EventUtils.IsEventValid(event)
    end
    return true
end

local SHOWN_EVENTS = {
    "PLAYER_EQUIPMENT_CHANGED",
    "ITEM_CHANGED",
    "SOCKET_INFO_UPDATE",
    "SOCKET_INFO_ACCEPT",
    "SOCKET_INFO_CLOSE",
    "SOCKET_INFO_SUCCESS",
    "SOCKET_INFO_FAILURE",
    "BAG_UPDATE_DELAYED",
    "ITEM_DATA_LOAD_RESULT",
}

local function RegisterShownEvents()
    if shownEvents or not evtFrame then return end
    shownEvents = true
    -- A session of ours that ended while the sheet was hidden was not heard.
    if not (ItemSocketingFrame and ItemSocketingFrame:IsShown()) then ourSession = false end
    for _, ev in ipairs(SHOWN_EVENTS) do
        if EventValid(ev) then
            pcall(evtFrame.RegisterEvent, evtFrame, ev)
        end
    end
end

local function UnregisterShownEvents()
    if not (shownEvents and evtFrame) then return end
    shownEvents = false
    pending = nil  -- nothing hears its result from here on
    for _, ev in ipairs(SHOWN_EVENTS) do
        pcall(evtFrame.UnregisterEvent, evtFrame, ev)
    end
    evtFrame:UnregisterEvent("PLAYER_REGEN_DISABLED")
end

local function OnEvent(self, event, arg1)
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        RebuildSockets()
    elseif event == "ITEM_CHANGED" then
        -- Socketing modifies the equipped item's link IN PLACE (no re-equip),
        -- so PLAYER_EQUIPMENT_CHANGED stays silent and the accept-time rebuild
        -- still reads the old link; this fires once the link actually changed.
        RebuildSockets()
    elseif event == "SOCKET_INFO_UPDATE" then
        OnSocketInfoUpdate()
    elseif event == "SOCKET_INFO_ACCEPT" then
        -- The accept is in flight: the window disables its sockets and the
        -- result follows as SOCKET_INFO_SUCCESS or SOCKET_INFO_FAILURE. The
        -- session stays open until then.
    elseif event == "SOCKET_INFO_SUCCESS" or event == "SOCKET_INFO_FAILURE" then
        -- Our action is complete either way: close the window the way the
        -- player would (its OnHide ends the session). A manual session is never
        -- touched. The strip repaints on ITEM_CHANGED / BAG_UPDATE_DELAYED.
        local ours = pending ~= nil
        pending = nil
        gemDirty = true
        if ours then SafeCloseSession() end
    elseif event == "SOCKET_INFO_CLOSE" then
        pending = nil
        ourSession = false
        gemDirty = true
        RebuildSockets()
    elseif event == "BAG_UPDATE_DELAYED" then
        gemDirty = true
        -- The socketed gem just left the bags; refresh the equipped row too,
        -- as the guaranteed fallback if ITEM_CHANGED is ever unavailable.
        RebuildSockets()
        if flyout and flyout:IsShown() then PopulateFlyout() end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        -- A bag gem we listed before its data was cached: rescan so its link
        -- and stat label fill in (kept separate from relevantItems, which
        -- RebuildSockets wipes and refills on every pass).
        if arg1 and pendingGemLoads[arg1] then
            pendingGemLoads[arg1] = nil
            gemDirty = true
            if flyout and flyout:IsShown() then PopulateFlyout() end
        end
        -- This event is a global broadcast that fires for EVERY item whose data
        -- finishes loading anywhere in the UI. Only refresh when the loaded item
        -- is one of our tracked equipped/socketed items or their gems, so we do
        -- not run a full 16-slot rebuild on every unrelated bag/tooltip load.
        if panel and panel:IsShown() and (arg1 == nil or relevantItems[arg1]) then
            RebuildSockets()
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        CloseFlyout()
    elseif event == "ADDON_LOADED" then
        -- The socketing UI just loaded: seat its window before its first show.
        if arg1 == "Blizzard_ItemSocketingUI" then
            SeatSocketWindow()
            self:UnregisterEvent("ADDON_LOADED")
        end
    end
end

--------------------------------------------------------------------------------
--  Build + lifecycle
--------------------------------------------------------------------------------

local function CreatePanelFrame(name)
    -- EllesmereUI look: a bare row of icons in the blank strip along the
    -- sheet's bottom edge, right-aligned, no header or backdrop. Anchoring to
    -- CharacterFrame directly (not a skin frame) means the panel builds fine
    -- on the very first open after login, before the skin's lazy layout runs.
    local panel = CreateFrame("Frame", name, CharacterFrame)
    panel:ClearAllPoints()
    if STOCK then
        -- Stock styles: hung below the sheet's bottom-right corner, mirroring
        -- the bottom tabs at the bottom-left (TOPLEFT +11, +2), in their
        -- inactive tab art placed exactly as PanelTabButtonTemplate places it.
        -- The top 2px tuck under the sheet's metal edge, which draws above.
        panel:SetPoint("TOPRIGHT", CharacterFrame, "BOTTOMRIGHT", -15, 2)
        -- The plate is the tab art stretched 6px taller than its atlas so the
        -- icons get breathing room; the side pieces keep their atlas width, the
        -- centre band stretches (it is uniform across). The row (ICON_Y)
        -- centres on the part below the tuck.
        local lInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("uiframe-tab-left")
        local rInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("uiframe-tab-right")
        local artH = (lInfo and lInfo.height and lInfo.height > 0) and lInfo.height or 32
        panel:SetSize(SIZE, artH + 6)
        panel:SetFrameLevel(CharacterFrame:GetFrameLevel() + 4)
        -- The plate hangs outside the sheet, where nothing below catches the
        -- mouse: it takes clicks across its whole painted tab (the art overhangs
        -- 3px left, 7px right) so a near-miss on a socket never reaches the world.
        panel:EnableMouse(true)
        panel:SetHitRectInsets(-3, -7, 0, 0)
        local lW = (lInfo and lInfo.width) or 12
        local rW = (rInfo and rInfo.width) or 12
        -- Narrower than this and the end caps overlap (the centre band inverts).
        MIN_W = lW + rW - 10
        local left = panel:CreateTexture(nil, "BACKGROUND")
        left:SetAtlas("uiframe-tab-left")
        left:SetWidth(lW)
        left:SetPoint("TOPLEFT", panel, "TOPLEFT", -3, 0)
        left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", -3, 0)
        local right = panel:CreateTexture(nil, "BACKGROUND")
        right:SetAtlas("uiframe-tab-right")
        right:SetWidth(rW)
        right:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 7, 0)
        right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 7, 0)
        local mid = panel:CreateTexture(nil, "BACKGROUND")
        mid:SetAtlas("_uiframe-tab-center")
        mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
        mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    else
        panel:SetPoint("BOTTOMRIGHT", CharacterFrame, "BOTTOMRIGHT", -10, 6)
        panel:SetSize(SIZE, SIZE)
        panel:SetFrameLevel(55)
    end

    return panel
end

--------------------------------------------------------------------------------
--  Optional season shortcuts (no frames or events until first enabled show)
--------------------------------------------------------------------------------

local function IsMidnightSeason()
    -- The display season can belong to a different expansion than the client
    -- or the player's account. Unknown season data must not expose the folio.
    return C_SeasonInfo and C_SeasonInfo.GetCurrentDisplaySeasonExpansion
        and LE_EXPANSION_MIDNIGHT ~= nil
        and C_SeasonInfo.GetCurrentDisplaySeasonExpansion() == LE_EXPANSION_MIDNIGHT
end

local function FolioUnlocked()
    return C_PlayerInfo and C_PlayerInfo.IsExpansionLandingPageUnlockedForPlayer
        and C_PlayerInfo.IsExpansionLandingPageUnlockedForPlayer(LE_EXPANSION_MIDNIGHT)
end

local function OpenSeasonShortcut(self)
    if InCombatLockdown() then
        if UIErrorsFrame then
            UIErrorsFrame:AddMessage(_G.ERR_NOT_IN_COMBAT or "Can't do that in combat.", 1, 0.1, 0.1)
        end
        return
    end
    if self.isFolio then
        if not IsMidnightSeason() or not FolioUnlocked() then return end
        -- Blizzard's own landing button toggles only once the overlay is applied.
        local page = _G.ExpansionLandingPage
        if page and ToggleExpansionLandingPage and page:IsOverlayApplied() then
            ToggleExpansionLandingPage()
        end
    else
        EllesmereUI.ToggleGreatVault()
    end
end

local function CreateSeasonIcon(isFolio)
    local btn = CreatePanelIcon(seasonPanel)
    btn.isFolio = isFolio
    if isFolio then
        btn.icon:SetAtlas("midnight-landingbutton-up")
    else
        -- Thalassian Token of Merit, shared by Midnight seasons 1 and 2.
        btn.icon:SetTexture("Interface\\Icons\\INV_Misc_AzsharaCoin2")
    end
    if STOCK then
        btn.qualityBorder:SetVertexColor(0.75, 0.75, 0.75, 1)
        btn.qualityBorder:Show()
    elseif PP and PP.SetBorderColor then
        PP.SetBorderColor(btn, GemBorderColor(2))
    end
    btn:RegisterForClicks("LeftButtonUp")
    btn:SetScript("OnClick", OpenSeasonShortcut)
    btn:SetScript("OnEnter", function(self)
        self.tooltipShown = true
        local text = self.isFolio and EllesmereUI.L("Omnium Folio") or EllesmereUI.L("Great Vault")
        EllesmereUI.ShowWidgetTooltip(self, text, { anchor = "right" })
    end)
    local function HideTooltip(self)
        if self.tooltipShown then
            self.tooltipShown = nil
            EllesmereUI.HideWidgetTooltip()
        end
    end
    btn:SetScript("OnLeave", HideTooltip)
    btn:SetScript("OnHide", HideTooltip)
    return btn
end

local RefreshSeasonPanel
-- Event frame of the season plate: registered only while the sheet is open with
-- Season Panel on (late season data, and the folio's unlock while it is locked).
local seasonWatch

local function OnSeasonEvent()
    local wasShown = seasonPanel and seasonPanel:IsShown() or false
    local oldWidth = wasShown and seasonPanel:GetWidth()
    RefreshSeasonPanel()
    local shown = seasonPanel and seasonPanel:IsShown() or false
    if shown ~= wasShown or (shown and seasonPanel:GetWidth() ~= oldWidth) then
        if panel and panel:IsShown() then LayoutSockets() end
        if not STOCK and EllesmereUI._updateCharSheetDurability then
            EllesmereUI._updateCharSheetDurability()
        end
    end
end

local function SeasonWatch(on)
    if on == (seasonWatch and seasonWatch.on or false) then return end
    if not seasonWatch then
        seasonWatch = CreateFrame("Frame")
        seasonWatch:SetScript("OnEvent", OnSeasonEvent)
    end
    seasonWatch.on = on
    if on then
        seasonWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
        seasonWatch:RegisterEvent("MYTHIC_PLUS_CURRENT_AFFIX_UPDATE")
    else
        seasonWatch:UnregisterAllEvents()
    end
end

RefreshSeasonPanel = function()
    local db = EllesmereUIDB
    local on = (db and db.charSheetSeasonPanel ~= false
        and db.themedCharacterSheet ~= false
        and not EllesmereUI.BlizzWindowSkinsKilled()
        and PaperDollFrame and PaperDollFrame:IsVisible()) and true or false
    SeasonWatch(on)
    -- The vault is its own opt-in (Great Vault Shortcut, in the Season Panel
    -- cog); the folio shows in a Midnight season once the player has unlocked
    -- it (a locked folio is not shown at all). Nothing to offer = no plate.
    local vault = on and db.charSheetSeasonVault == true
    local season = on and IsMidnightSeason() and true or false
    local folio = season and FolioUnlocked() and true or false
    -- The unlock quest is the one live change left once season data is in, and
    -- it never reverts: watch the quest log only while the folio is still locked.
    if seasonWatch then
        if season and not folio then
            seasonWatch:RegisterEvent("QUEST_LOG_UPDATE")
        else
            seasonWatch:UnregisterEvent("QUEST_LOG_UPDATE")
        end
    end
    if not (vault or folio) then
        if seasonPanel then seasonPanel:Hide() end
        return
    end
    if not seasonPanel then seasonPanel = CreatePanelFrame("EUI_CharSheet_SeasonPanel") end
    if vault and not seasonPanel.vault then seasonPanel.vault = CreateSeasonIcon(false) end
    if folio and not seasonPanel.folio then seasonPanel.folio = CreateSeasonIcon(true) end
    if vault ~= seasonPanel.lastVault or folio ~= seasonPanel.lastFolio then
        seasonPanel.lastVault, seasonPanel.lastFolio = vault, folio
        local n = (vault and 1 or 0) + (folio and 1 or 0)
        local contentW = 2 * EDGE_X + n * SIZE + (n - 1) * PAD
        local panelW = math.max(MIN_W, contentW)
        -- A plate kept wider by MIN_W centres the row, as the socket strip does.
        local x = (panelW - contentW) / 2 + EDGE_X
        if seasonPanel.vault then
            seasonPanel.vault:SetShown(vault)
            if vault then
                seasonPanel.vault:ClearAllPoints()
                seasonPanel.vault:SetPoint("LEFT", seasonPanel, "LEFT", x, ICON_Y)
                x = x + SIZE + PAD
            end
        end
        if seasonPanel.folio then
            seasonPanel.folio:SetShown(folio)
            if folio then
                seasonPanel.folio:ClearAllPoints()
                seasonPanel.folio:SetPoint("LEFT", seasonPanel, "LEFT", x, ICON_Y)
            end
        end
        seasonPanel:SetWidth(panelW)
    end
    seasonPanel:Show()
end

local function BuildPanel()
    if built then return end
    panel = CreatePanelFrame("EUI_CharSheet_SocketPanel")

    if not evtFrame then
        evtFrame = CreateFrame("Frame")
        evtFrame:SetScript("OnEvent", OnEvent)
    end

    -- The socketing UI loads on demand: seat its window now if it is already
    -- here, otherwise the moment it loads (one event, dropped once it fires).
    if _G.SetUIPanelAttribute and not SeatSocketWindow() then
        evtFrame:RegisterEvent("ADDON_LOADED")
    end

    built = true
end

local function OnPaperDollShow()
    RefreshSeasonPanel()
    if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
    if EllesmereUIDB and EllesmereUIDB.charSheetSocketPanel == false then
        if panel then panel:Hide() end
        if not STOCK and EllesmereUI._updateCharSheetDurability then
            EllesmereUI._updateCharSheetDurability()
        end
        return
    end
    if not built then BuildPanel() end
    if not panel then return end
    RegisterShownEvents()
    -- Events were unregistered while the sheet was closed, so any bag change
    -- in between (mail, loot, trade) never marked the gem list dirty.
    gemDirty = true
    -- Fresh open: allow one new data-load request per equipped gem, so a
    -- load that failed last time gets retried.
    for k in pairs(socketLoadRequested) do socketLoadRequested[k] = nil end
    RebuildSockets()
end

local function OnHideAll()
    -- OnLeave never fires when the sheet hides under the cursor; stop the
    -- slot glow explicitly so its FlipBook anim is not left running hidden.
    StopSlotGlow()
    CloseFlyout()
    UnregisterShownEvents()
    if panel then panel:Hide() end
    if seasonPanel then seasonPanel:Hide() end
    SeasonWatch(false)
end

-- Live apply from the options toggle (no reload).
local function RefreshFromOptions()
    RefreshSeasonPanel()
    if not (PaperDollFrame and PaperDollFrame:IsVisible()) then return end
    if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
    if EllesmereUIDB and EllesmereUIDB.charSheetSocketPanel == false then
        CloseFlyout()
        UnregisterShownEvents()
        if panel then panel:Hide() end
        if not STOCK and EllesmereUI._updateCharSheetDurability then
            EllesmereUI._updateCharSheetDurability()
        end
    else
        if not built then BuildPanel() end
        if panel then
            RegisterShownEvents()
            RebuildSockets()
        end
    end
end

--------------------------------------------------------------------------------
--  Bootstrap
--------------------------------------------------------------------------------

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function()
    -- WoW Forever: part of the character sheet makeover, which stands down
    -- there (EllesmereUIBlizzardSkin_CharacterSheetForever.lua owns the sheet).
    if EllesmereUI and EllesmereUI.IS_FOREVER then return end
    -- The character sheet's Blizz Default (latched for the session): the
    -- strip hangs below Blizzard's sheet as a tab-art plate. Layout values
    -- switch here, before the lazy build reads them.
    STOCK = (ns.CharSheetStock and ns.CharSheetStock()) and true or false
    if STOCK then
        SIZE, PAD, PAGE_BUTTON_W, EDGE_X, ICON_Y = 26, 4, 20, 10, 4
        FLY_PAD, FLY_BOTTOM = 8, 15
    end
    if EllesmereUI then
        EllesmereUI._refreshCharSheetSocketPanel = RefreshFromOptions
    end
    if PaperDollFrame then
        PaperDollFrame:HookScript("OnShow", OnPaperDollShow)
        PaperDollFrame:HookScript("OnHide", OnHideAll)
    end
    if CharacterFrame then
        CharacterFrame:HookScript("OnHide", OnHideAll)
    end
end)
