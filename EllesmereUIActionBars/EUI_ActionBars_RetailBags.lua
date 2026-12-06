if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ActionBars_RetailBags.lua -- WoW FOREVER ONLY: Retail Bag Skin.
--
--  With Retail Bag Skin on (profile retailBagSkin, off by default; the setup
--  wizard turns it on for a new install that picks EllesmereUI Style) the bag
--  bar takes retail's look: the backpack as retail's round bag, the bag and
--  reagent bag slots as retail's 30 px rings with round icons, the keyring as
--  one more ring, none of the bar's frame art or dividers, and retail's arrow
--  beside the backpack, which collapses the bar to the backpack and the
--  reagent bag (profile retailBagsCollapsed; an item on the cursor opens it,
--  as on retail).
--
--  Read once, at OnInitialize (ADDON_LOADED), so a change applies at the next
--  reload (the options row asks for one). The slots take retail's size there,
--  before Blizzard lays the bar out; only Blizzard's own layout (at
--  VARIABLES_LOADED, every Edit Mode apply and every expand change) measures
--  them. The rest is Blizzard's texture methods on its own regions, a circle
--  mask of ours per button, post-hooks on each button's UpdateTextures (every
--  repaint Blizzard makes: bag changes, the keyring's art) and on the bar's
--  UpdateDividers (the end of every layout, also the ones Blizzard calls
--  through a captured function), and anchors: after each layout the slots are
--  chained again from our arrow, 1 px closer than the bar's padding. The
--  arrow is a button of ours; a click changes our own setting and chains the
--  slots again, never Blizzard's expand state or its layout (WoW Forever's
--  bar keeps its expand logic off through a field of its own, which addon
--  code must never write). A collapsed slot fades (the frame's own alpha:
--  ItemButtonMixin's SetAlpha fades only the icon) and stops taking the
--  mouse (both put back only on the slots we turned off). No key is written
--  on a Blizzard frame. Blizzard Skins+'s Bag Bar skin stands down while this
--  is on (EllesmereUI._abRetailBags).
--
--  The bar's length is Blizzard's: it leaves out the arrow, which the closer
--  slots and the keyring's own slot (counted while hidden) mostly make up.
--
--  WoW Forever's keyring window opens just above the keyring button: a post-hook
--  on UpdateContainerFrameAnchors re-anchors it after each of Blizzard's passes
--  while it is the last bag window shown and no Shifter spot is saved for it.
--
--  Cost: off, nothing is built, hooked or registered.
-------------------------------------------------------------------------------
local _, ns = ...
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI.IS_FOREVER then return end

local hooksecurefunc, pcall, pairs = hooksecurefunc, pcall, pairs
local PI = math.pi

local SLOT = 30   -- retail's round bag slot (CircularBagSlotButtonTemplate)
-- The icon sits whole inside the ring's hole: 3 px in at the top-left and
-- 5 px at the bottom-right of a slot (22 px; retail's mask, 2 and 4 px in,
-- shows only the middle of a 30 px icon, which the thick ring then covers).
local ICON_TL, ICON_BR = 3, 5
local ICON = SLOT - ICON_TL - ICON_BR
-- The slots sit this much closer than the bar's padding (owner 2026-12-01).
local GAP_LESS = 1
local ARROW_W, ARROW_H, ARROW_ATLAS = 10, 16, "bag-arrow"   -- retail's BagBarExpandToggle
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local DIVIDER_KIT = "ui-hud-actionbar-frame-divider"

-- Each kind's ring (with a bag, empty) and highlight, as retail's
-- GetSlotAtlases names them. The keyring, which retail has none of, takes a
-- bag slot's.
local ATLAS = {
    backpack = { "bag-main", "bag-main", "bag-main-highlight" },
    bag      = { "bag-border", "bag-border-empty", "bag-border-highlight" },
    reagent  = { "bag-reagent-border", "bag-reagent-border-empty", "bag-border-highlight" },
    keyring  = { "bag-border", "bag-border", "bag-border-highlight" },
}
local FALLBACK = { "bag-border", "bag-border-empty", "bag-border-highlight" }
local BUTTONS = {
    { "MainMenuBarBackpackButton", "backpack" },
    { "CharacterBag0Slot", "bag" }, { "CharacterBag1Slot", "bag" },
    { "CharacterBag2Slot", "bag" }, { "CharacterBag3Slot", "bag" },
    { "CharacterReagentBag0Slot", "reagent" },
    { "KeyRingButton", "keyring" },
}

local kindOf = setmetatable({}, { __mode = "k" })     -- [Blizzard button] = kind
local stockMasks = setmetatable({}, { __mode = "k" }) -- [Blizzard button] = its own MaskTextures
local folded = setmetatable({}, { __mode = "k" })     -- [Blizzard bag slot] = true while we faded it
local active = false
local arrow, arrowArt, arrowHl  -- the collapse arrow (ours) and its two textures

local function HasAtlas(name)
    return C_Texture.GetAtlasInfo(name) ~= nil
end

-- An art name this client lacks falls back to the plain bag ring's.
local function ResolveAtlases()
    for _, set in pairs(ATLAS) do
        for i = 1, 3 do
            if not HasAtlas(set[i]) then
                set[i] = HasAtlas(FALLBACK[i]) and FALLBACK[i] or FALLBACK[1]
            end
        end
    end
end

-- A ring texture on the whole button, or (the keyring, 33 x 45) a slot-sized
-- square in its middle.
local function Fit(tex, btn, centered)
    tex:ClearAllPoints()
    if centered then
        tex:SetPoint("CENTER", btn, "CENTER")
        tex:SetSize(SLOT, SLOT)
    else
        tex:SetAllPoints(btn)
    end
end

local function Unmask(tex, list)
    if not (tex and tex.RemoveMaskTexture) then return end
    for i = 1, #list do pcall(tex.RemoveMaskTexture, tex, list[i]) end
end

-- After each of Blizzard's repaints, which sets its square art first: the
-- ring, the highlights, and Blizzard's square masks off the icon and rings.
local function Paint(btn)
    local kind = kindOf[btn]
    if not kind then return end
    local set = ATLAS[kind]
    local filled = true
    if kind == "bag" or kind == "reagent" then
        local numSlots = ContainerFrame_GetContainerNumSlots
        local n = numSlots and numSlots(btn:GetBagID())
        filled = (n ~= nil and n > 0)
    end
    local ring = filled and set[1] or set[2]
    local centered = (kind == "keyring")
    local nt = btn:GetNormalTexture()
    local pt = btn:GetPushedTexture()
    local hl = btn:GetHighlightTexture()
    if nt then Fit(nt, btn, centered); nt:SetAtlas(ring) end
    if pt then Fit(pt, btn, centered); pt:SetAtlas(ring) end
    if hl then Fit(hl, btn, centered); hl:SetAtlas(set[3]) end
    local sh = btn.SlotHighlightTexture
    if sh then Fit(sh, btn, centered); sh:SetAtlas(set[3]) end
    local masks = stockMasks[btn]
    if masks then
        Unmask(btn.icon, masks)
        Unmask(nt, masks)
        Unmask(pt, masks)
    end
    -- Retail's backpack ring is the bag picture itself.
    if kind == "backpack" and btn.icon then btn.icon:SetAlpha(0) end
end

-- The bar's frame art and the dividers each layout places between slots.
local function FadeBarArt(bar)
    if bar.BorderArt then bar.BorderArt:SetAlpha(0) end
    local kids = { bar:GetChildren() }
    for i = 1, #kids do
        local c = kids[i]
        if not c:IsForbidden() and c.layoutTextureKit == DIVIDER_KIT then c:SetAlpha(0) end
    end
end

-- Collapsed: our setting, unless an item is on the cursor (Blizzard's own
-- flag for that, read only), so a bag can be dropped on a slot, as on retail.
local function Collapsed()
    local p = ns.EAB.db and ns.EAB.db.profile
    if not (p and p.retailBagsCollapsed == true) then return false end
    local mgr = _G.MainMenuBarBagManager
    return not (mgr and mgr.expandBarAuto)
end

-- The frame's own alpha: an item button's SetAlpha is ItemButtonMixin's,
-- which fades only the icon, quality border and texts, never the ring.
local function FrameAlpha(btn, a)
    local meta = getmetatable(btn)
    local widget = meta and type(meta.__index) == "table" and meta.__index
    local set = widget and widget.SetAlpha
    if set then set(btn, a) end
end

-- A collapsed slot fades and stops taking the mouse, on every pass (a script
-- hook attached later may turn its mouse back on); only a slot we turned off
-- comes back.
local function Fold(btn, fold)
    if fold then
        if not folded[btn] then
            folded[btn] = true
            FrameAlpha(btn, 0)
        end
        btn:EnableMouse(false)
    elseif folded[btn] then
        folded[btn] = nil
        FrameAlpha(btn, 1)
        btn:EnableMouse(true)
    end
end

-- Retail's arrow turn (BagBarExpandToggleMixin:GetRotation): the art points
-- along the bar's growth while collapsed and back at the backpack while open.
local function ArrowTurn(bar, open)
    if bar:IsHorizontal() then
        if bar:IsDirectionLeft() then return open and PI or 0 end
        return open and 0 or PI
    end
    if bar:IsDirectionUp() then return open and PI / 2 or 3 * PI / 2 end
    return open and 3 * PI / 2 or PI / 2
end

-- The slots chained from the arrow beside the backpack (from the backpack
-- with no arrow), the way Blizzard's layout chains them, 1 px closer; a
-- collapsed bar keeps only the reagent bag (retail's), folding the four bag
-- slots and the keyring. Run after every layout and on an arrow click.
local function Chain(bar)
    local back, mgr = _G.MainMenuBarBackpackButton, _G.MainMenuBarBagManager
    if not (back and mgr and mgr.EnumerateBagButtons) then return end
    local pad = (tonumber(bar.bagPadding) or 0) - GAP_LESS
    if pad < 0 then pad = 0 end
    local horizontal = bar:IsHorizontal()
    local point, rel, dx, dy
    if horizontal then
        if bar:IsDirectionLeft() then point, rel, dx, dy = "RIGHT", "LEFT", -pad, 0
        else point, rel, dx, dy = "LEFT", "RIGHT", pad, 0 end
    else
        if bar:IsDirectionUp() then point, rel, dx, dy = "BOTTOM", "TOP", 0, pad
        else point, rel, dx, dy = "TOP", "BOTTOM", 0, -pad end
    end
    local collapsed = arrow ~= nil and Collapsed()
    local prev = back
    if arrow then
        if horizontal then arrow:SetSize(ARROW_W, ARROW_H) else arrow:SetSize(ARROW_H, ARROW_W) end
        local turn = ArrowTurn(bar, not collapsed)
        arrowArt:SetRotation(turn)
        arrowHl:SetRotation(turn)
        arrow:ClearAllPoints()
        arrow:SetPoint(point, back, rel, 0, 0)
        prev = arrow
    end
    for _, b in mgr:EnumerateBagButtons() do
        local kind = kindOf[b]
        if kind and kind ~= "backpack" then
            local fold = collapsed and kind ~= "reagent"
            Fold(b, fold)
            if not fold and b:IsShown() then
                b:ClearAllPoints()
                b:SetPoint(point, prev, rel, dx, dy)
                prev = b
            end
        end
    end
end

-- WoW Forever's keyring window: Blizzard's pooled bag window showing bag -1,
-- while no visible bag window comes after it (Blizzard hangs each later
-- shown bag from the one before, in window-number order; EllesmereUI Bags'
-- parked windows are shown but not visible, so they never count).
local KEYRING = Enum.BagIndex and Enum.BagIndex.Keyring
local KEY_GAP = 2
local function KeyringWindow()
    local find = ContainerFrameUtil_GetShownFrameForID
    local f = KEYRING and find and find(KEYRING)
    if not f then return nil end
    local n = tonumber((f:GetName() or ""):match("(%d+)$"))
    if not n then return nil end
    for i = n + 1, NUM_CONTAINER_FRAMES or 0 do
        local other = _G["ContainerFrame" .. i]
        if other and other:IsVisible() then return nil end
    end
    return f
end

-- The keyring window opens just above the keyring button, centered on it
-- (owner 2026-12-01), below it when the screen has no room above, kept on
-- screen sideways: re-anchored after each of Blizzard's anchoring passes
-- (UpdateContainerFrameAnchors). A Shifter spot saved for it wins (the
-- Shifter places it inside Blizzard's SetPoint, before this runs); with the
-- button out of sight (the bag bar hidden) Blizzard's spot stays. Plain
-- anchors: Blizzard's bag windows are not protected (EllesmereUI Bags
-- reparents them, combat included).
local function PlaceKeyring()
    local f = KeyringWindow()
    if not f then return end
    local kr = _G.KeyRingButton
    if not (kr and kr:IsVisible()) then return end
    local db = EllesmereUIDB
    if db and db.shifterEnabled and type(db.shifterPositions) == "table" and db.shifterPositions.Keyring then return end
    if f:IsProtected() then return end
    local kx = kr:GetCenter()
    local top = kr:GetTop()
    local ks, es, ues = kr:GetEffectiveScale(), f:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if type(kx) ~= "number" or type(top) ~= "number" or not (es and es > 0) then return end
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    local sw, sh = UIParent:GetWidth() * ues, UIParent:GetHeight() * ues
    local up = top * ks + (KEY_GAP + h) * es <= sh
    -- Sideways, in the window's own units (a SetPoint offset's).
    local left, dx = kx * ks - w * es / 2, 0
    if left < 0 then
        dx = -left / es
    elseif left + w * es > sw then
        dx = (sw - left - w * es) / es
    end
    f:ClearAllPoints()
    if up then
        f:SetPoint("BOTTOM", kr, "TOP", dx, KEY_GAP)
    else
        f:SetPoint("TOP", kr, "BOTTOM", dx, -KEY_GAP)
    end
end

-- After each layout (UpdateDividers ends every one): the art, then the chain.
local function AfterLayout(bar)
    FadeBarArt(bar)
    Chain(bar)
end

-- Retail's arrow, as a button of ours on the bar, above the backpack.
local function BuildArrow(bar)
    local back = _G.MainMenuBarBackpackButton
    if not (back and HasAtlas(ARROW_ATLAS)) then return end
    arrow = CreateFrame("Button", nil, bar)
    arrow:SetFrameLevel(back:GetFrameLevel() + 2)
    arrow:RegisterForClicks("LeftButtonUp")
    arrowArt = arrow:CreateTexture(nil, "ARTWORK")
    arrowHl = arrow:CreateTexture(nil, "HIGHLIGHT")
    for _, t in pairs({ arrowArt, arrowHl }) do
        t:SetAtlas(ARROW_ATLAS)
        t:SetSize(ARROW_W, ARROW_H)
        t:SetPoint("CENTER", arrow, "CENTER")
    end
    arrowHl:SetBlendMode("ADD")
    arrowHl:SetAlpha(0.4)
    arrow:SetScript("OnClick", function()
        local p = ns.EAB.db.profile
        p.retailBagsCollapsed = not (p.retailBagsCollapsed == true)
        Chain(bar)
    end)
end

-- One button: its kind, its size (the slots), the masks it came with, the
-- icon inside the ring's hole with a circle mask of ours over it (on its
-- overlays too), and the repaint hook. The backpack's icon is faded, so its
-- mask keeps retail's inset for the overlays alone.
local function Dress(btn, kind)
    kindOf[btn] = kind
    if kind == "bag" or kind == "reagent" then btn:SetSize(SLOT, SLOT) end
    local masks = {}
    local regions = { btn:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r:GetObjectType() == "MaskTexture" then masks[#masks + 1] = r end
    end
    stockMasks[btn] = masks
    local m = btn:CreateMaskTexture()
    m:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    local icon = btn.icon
    if kind == "backpack" or not icon then
        -- Retail's CircularItemButtonTemplate inset.
        m:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
        m:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -4, 4)
    elseif kind == "keyring" then
        -- Its 33 x 45 glyph scaled as a slot's icon is, the circle on its
        -- middle (the ring there is centered, so the hole is a slot's).
        local k = ICON / SLOT
        icon:ClearAllPoints()
        icon:SetPoint("CENTER", btn, "CENTER", -1, 1)
        icon:SetSize(btn:GetWidth() * k, btn:GetHeight() * k)
        m:SetPoint("CENTER", btn, "CENTER", -1, 1)
        m:SetSize(ICON, ICON)
    else
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", btn, "TOPLEFT", ICON_TL, -ICON_TL)
        icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -ICON_BR, ICON_BR)
        m:SetAllPoints(icon)
    end
    for _, t in pairs({ btn.icon, btn.searchOverlay, btn.ItemContextOverlay }) do
        if t and t.AddMaskTexture then t:AddMaskTexture(m) end
    end
    hooksecurefunc(btn, "UpdateTextures", Paint)
    Paint(btn)
end

-- From EAB:OnInitialize. Runs once, and only with the setting on and the
-- retail bag art on this client (it is: WoW Forever's own gamepad HUD,
-- Blizzard_GamepadInfoHUD, draws bag-main and bag-border; its shared buff
-- frame draws bag-arrow). Without the arrow art the bar keeps every slot.
function ns.AB_RetailBagsInit()
    if active then return end
    local p = ns.EAB.db and ns.EAB.db.profile
    if not (p and p.retailBagSkin == true) then return end
    local bar = _G.BagsBar
    if not (bar and C_Texture and C_Texture.GetAtlasInfo) then return end
    if not (HasAtlas("bag-border") and HasAtlas("bag-main")) then return end
    ResolveAtlases()
    active = true
    EllesmereUI._abRetailBags = true
    for i = 1, #BUTTONS do
        local btn = _G[BUTTONS[i][1]]
        if btn and not btn:IsForbidden() and btn.UpdateTextures then Dress(btn, BUTTONS[i][2]) end
    end
    BuildArrow(bar)
    if bar.UpdateDividers then hooksecurefunc(bar, "UpdateDividers", AfterLayout) end
    AfterLayout(bar)
    if KEYRING and type(_G.UpdateContainerFrameAnchors) == "function" then
        hooksecurefunc("UpdateContainerFrameAnchors", PlaceKeyring)
    end
end
