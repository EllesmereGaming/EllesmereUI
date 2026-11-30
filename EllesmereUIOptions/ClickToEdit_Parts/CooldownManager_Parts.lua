if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/CooldownManager_Parts.lua
--  Click to Edit Anything: the elements and parts of the Cooldown Manager
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on and reads
--  only.
--
--  CDM bars (CDM_<bar key>) and Tracking Bars (TBB_<index>, TBBG_<group>) are
--  Unlock Mode elements whose map entry names a page alone, so each gets a
--  link of its own here (links): the bar selected, a section and a row. A bar
--  that draws nothing (no icon shown, no background) gets no link, so its
--  empty box is never offered.
--
--  The icons on a CDM bar are mostly Blizzard's viewer items, which stay under
--  Blizzard's viewers and are only placed over our bar: they are detached
--  parts, read only. Per icon slot (ICON_SLOTS): the icon (Icon Scale, or the
--  row size of a two-row bar whose row takes its own size), its textured
--  border (Border Style), its Duration Text, its count (Charges/Stacks) and
--  its keybind (Show Keybind). A text that shows nothing (no cooldown
--  running, no charge, no keybind) is not offered (the engine's text test),
--  nor an Empty Slot, an icon at alpha 0 or a hidden icon art.
--
--  Tracking Bars: the fill (Fill Color), the icon (Show Icon), the Name,
--  Duration and Stacks Texts, the textured border (Border Texture). The
--  members of a group other than its anchor have no Unlock Mode element (the
--  group's mover moves them): one registered element here.
--
--  The Rotation Assist Icon: the icon (Icon Size) and its keybind (Show
--  Keybind).
--
--  Not here: FocusKick and its Focus Text Reminders ride a nameplate, and no
--  parts file touches the nameplate tree.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUICooldownManager"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local ns = EUI._ModuleNS[FOLDER]
local IsSecret = EUI.IsSecret
local type, rawget, tostring, tonumber = type, rawget, tostring, tonumber
local ceil, min = math.ceil, math.min

local PAGE_BARS = "CDM Bars"
local PAGE_TBB  = "Tracking Bars"
local PAGE_RAI  = "Rotation Assist Icon"
local ICON_SLOTS = 30      -- icon slots named per CDM bar
local TBB_MAX = 40         -- Tracking Bars looked through
local TBB_EL = "cdm.trackingBars"
local RAI_KEY = "ECME_RotationAssistIcon"

-------------------------------------------------------------------------------
--  Reads
-------------------------------------------------------------------------------
-- A plain number (never a secret one: tested before any compare).
local function Plain(v)
    return not IsSecret(v) and type(v) == "number"
end

-- A CDM bar's settings (the live table the runtime reads).
local function Bar(key)
    local m = ns.barDataByKey
    return key and m and m[key] or nil
end

-- Shown and not faded out (a secret answer counts as not drawn).
local function Drawn(r)
    local v = r:IsVisible()
    if IsSecret(v) or not v then return false end
    local a = r.GetEffectiveAlpha and r:GetEffectiveAlpha() or r:GetAlpha()
    return Plain(a) and a > 0
end

-- The icon in slot i of the bar a CDM_<key> element shows; never an Empty
-- Slot (a placeholder that draws nothing).
local function IconAt(ctx, i)
    local all = ns.cdmBarIcons
    local list = all and ctx.sub and all[ctx.sub]
    local icon = list and list[i]
    if type(icon) ~= "table" or rawget(icon, "_isEmptySlotFrame") then return nil end
    return icon
end

-- Only Show Numbers / Charges/Stacks Only (No Icon): the icon art is hidden.
local function ArtHidden(bd)
    return bd.onlyShowNumbers == true or bd.chargesOnly == true
end

-- Whether the bar draws anything (its background or an icon): an empty bar
-- keeps its box, which is never offered.
local function BarDrawn(key)
    local fr = ns.cdmBarFrames and ns.cdmBarFrames[key]
    local bg = fr and rawget(fr, "_barBg")
    if bg and Drawn(bg) then return true end
    local list = ns.cdmBarIcons and ns.cdmBarIcons[key]
    if type(list) ~= "table" then return false end
    for i = 1, #list do
        local ic = list[i]
        if type(ic) == "table" and not rawget(ic, "_isEmptySlotFrame") and Drawn(ic) then return true end
    end
    return false
end

-- The row of slot i while one row of a two-row bar takes its own size
-- (LayoutCDMBar's per-row branch): "base" (Base Icon Size), "second" (Second
-- Row Icon Size), or nil while the icon takes Icon Scale.
local function OwnRow(ctx, bd, i)
    if bd.numRows ~= 2 then return nil end
    local topOwn, botOwn = bd.customTopRowSizeEnabled == true, bd.customBottomRowSizeEnabled == true
    if not (topOwn or botOwn) then return nil end
    if EUI.GetWidthMatchTarget and EUI.GetWidthMatchTarget(ctx.key) then return nil end
    if EUI.GetHeightMatchTarget and EUI.GetHeightMatchTarget(ctx.key) then return nil end
    local list = ns.cdmBarIcons[ctx.sub]
    local fcs = ns._ecmeFC
    -- The layout leaves out shift-hidden icons: count the rest.
    local n, at = 0, nil
    for j = 1, #list do
        local s = fcs and fcs[list[j]]
        if not (s and (s._cdStateShiftHidden or s._missingActiveHidden)) then
            n = n + 1
            if j == i then at = n end
        end
    end
    if not at then return nil end
    local top
    local tc, bc = bd.topRowCount, bd.bottomRowCount
    if bd.customTopRowEnabled and type(tc) == "number" and tc > 0 then
        top = min(tc, n)
    elseif bd.customBottomRowEnabled and type(bc) == "number" and bc > 0 then
        top = n - min(bc, n)
    else
        top = n - ceil(n / 2)
    end
    if top <= 0 or n - top <= 0 then return nil end
    if at <= top then return topOwn and "base" or nil end
    return (not topOwn and botOwn) and "second" or nil
end

-- The countdown text of an icon's Cooldown widget.
local function DurationText(icon)
    local fds = ns._hookFrameData
    local fd = fds and fds[icon]
    local cd = (fd and fd.cooldown) or rawget(icon, "Cooldown") or rawget(icon, "_cooldown")
    if type(cd) ~= "table" or not cd.GetCountdownFontString then return nil end
    return cd:GetCountdownFontString()
end

-- The count an icon shows now: Blizzard's charges or applications, the item
-- count or custom spell count of our own frames, or a cooldown's Buff Stacks
-- (all styled by the bar's Charges/Stacks settings).
local function Shown(r)
    if type(r) ~= "table" then return false end
    local v = r:IsVisible()
    return not IsSecret(v) and v == true
end
local function CountText(icon)
    local cc = rawget(icon, "ChargeCount")
    local r = type(cc) == "table" and rawget(cc, "Current") or nil
    if Shown(r) then return r end
    local ap = rawget(icon, "Applications")
    r = type(ap) == "table" and rawget(ap, "Applications") or nil
    if Shown(r) then return r end
    r = rawget(icon, "_itemCountText")
    if Shown(r) then return r end
    r = rawget(icon, "_castCountText")
    if Shown(r) then return r end
    local bs = ns.CDM_BuffStackTexts
    r = bs and bs[icon]
    if Shown(r) then return r end
    return nil
end

local function KeybindText(icon)
    local fds = ns._hookFrameData
    local fd = fds and fds[icon]
    return (fd and fd.keybindText) or rawget(icon, "_keybindText")
end

-- An icon's textured border box (Border Style other than Solid); a solid
-- border is the icon's own box.
local function Textured(tex)
    return type(tex) == "string" and tex ~= "" and tex ~= "solid"
end
local function BorderBox(icon, bd)
    if not (icon and bd) or not Textured(bd.borderTexture) or ArtHidden(bd) then return nil end
    local fds = ns._hookFrameData
    local fd = fds and fds[icon]
    local host = (fd and fd.borderFrame) or icon
    local map = EUI._bdBorderData
    return map and map[host] or nil
end

-- Bars that offer Show Keybind (EXTRAS): not a buff bar, a custom aura bar
-- or FocusKick.
local function KeybindBar(bd)
    if ns.IsBarBuffFamily and ns.IsBarBuffFamily(bd) then return false end
    return bd.barType ~= "custom_buff" and bd.key ~= "focuskick"
end

-------------------------------------------------------------------------------
--  Links
-------------------------------------------------------------------------------
-- The CDM Bars page shows one bar at a time: one selector per bar key.
local SELECT_BAR = {}
local function SelectBar(key)
    if not key then return nil end
    local fn = SELECT_BAR[key]
    if not fn then
        fn = function() if EUI._setCDMBar then EUI._setCDMBar(key) end end
        SELECT_BAR[key] = fn
    end
    return fn
end
local function BarNav(section, highlight)
    return function(ctx)
        return FOLDER, PAGE_BARS, section, highlight, SelectBar(ctx.sub)
    end
end

-------------------------------------------------------------------------------
--  CDM bar parts
-------------------------------------------------------------------------------
local function OnCdmBar(_, ctx) return ctx.prefix == "CDM_" end

local ICON_NAV = BarNav("ICON DISPLAY", "Icon Scale")
local ROW_NAV = BarNav("BAR LAYOUT", "Number of Rows")
local BORDER_NAV = BarNav("ICON DISPLAY", "Border Style")
local DURATION_NAV = BarNav("ICON DISPLAY", "Duration Size")
local STACKS_NAV = BarNav("ICON DISPLAY", "Charge/Stack Size")
local KEYBIND_NAV = BarNav("EXTRAS", "Show Keybind")

local parts = {}
local function Add(p) parts[#parts + 1] = p end

for slot = 1, ICON_SLOTS do
    local i = slot
    -- The icon: Icon Scale, or its row's own size on a two-row bar.
    local function Icon(ctx, row)
        local icon = IconAt(ctx, i)
        local bd = icon and Bar(ctx.sub)
        if not bd or ArtHidden(bd) then return nil end
        if OwnRow(ctx, bd, i) ~= row then return nil end
        return icon
    end
    Add({ id = "cdm.icon" .. i, label = "Icon Scale", element = OnCdmBar, detached = true,
        find = function(_, ctx) return Icon(ctx, nil) end, nav = ICON_NAV })
    Add({ id = "cdm.iconBase" .. i, label = "Base Icon Size", element = OnCdmBar, detached = true,
        find = function(_, ctx) return Icon(ctx, "base") end, nav = ROW_NAV })
    Add({ id = "cdm.iconSecond" .. i, label = "Second Row Icon Size", element = OnCdmBar, detached = true,
        find = function(_, ctx) return Icon(ctx, "second") end, nav = ROW_NAV })
    -- A textured border: Border Style.
    Add({ id = "cdm.border" .. i, label = "Border Style", element = OnCdmBar, detached = true,
        find = function(_, ctx) return BorderBox(IconAt(ctx, i), Bar(ctx.sub)) end,
        nav = BORDER_NAV })
    Add({ id = "cdm.duration" .. i, label = "Duration Text", element = OnCdmBar, detached = true,
        find = function(_, ctx)
            local icon = IconAt(ctx, i)
            return icon and DurationText(icon) or nil
        end,
        nav = DURATION_NAV })
    Add({ id = "cdm.stacks" .. i, label = "Charges/Stacks", element = OnCdmBar, detached = true,
        find = function(_, ctx)
            local icon = IconAt(ctx, i)
            return icon and CountText(icon) or nil
        end,
        nav = STACKS_NAV })
    -- The keybind (bars with Show Keybind).
    Add({ id = "cdm.keybind" .. i, label = "Keybind Text Settings", element = OnCdmBar, detached = true,
        find = function(_, ctx)
            local icon = IconAt(ctx, i)
            local bd = icon and Bar(ctx.sub)
            if not bd or not KeybindBar(bd) then return nil end
            return KeybindText(icon)
        end,
        nav = KEYBIND_NAV })
end

-- A CDM bar itself: BAR LAYOUT, its Visibility row (the bar moves in Unlock
-- Mode), only while it draws something.
local function CdmElemNav(ctx)
    local key = ctx.sub
    if not (key and Bar(key) and BarDrawn(key)) then return nil end
    return FOLDER, PAGE_BARS, "BAR LAYOUT", "Visibility", SelectBar(key)
end

-------------------------------------------------------------------------------
--  Tracking Bars
-------------------------------------------------------------------------------
-- The grouped Tracking Bars that are not their group's anchor: shown, with no
-- element of their own. Worked out at most once a second (a group edit in
-- the panel shows a second later at most); one kept list, and each frame's
-- bar index beside it.
local memberList, memberIdx, memberAt = {}, setmetatable({}, { __mode = "k" }), nil
local function GroupMembers()
    local now = GetTime()
    if memberAt and now - memberAt < 1 then return memberList end
    memberAt = now
    local n = 0
    local t = ns.GetTrackedBuffBars and ns.GetTBBFrame and ns.TBBBarGroupID and ns.TBBGroupAnchorIndex
        and ns.GetTrackedBuffBars()
    local bars = t and t.bars
    if type(bars) == "table" then
        local count = #bars
        if count > TBB_MAX then count = TBB_MAX end
        for i = 1, count do
            local gid = ns.TBBBarGroupID(bars[i])
            if gid ~= 0 and i ~= ns.TBBGroupAnchorIndex(gid) then
                local f = ns.GetTBBFrame(i)
                if f and f:IsShown() then
                    n = n + 1
                    memberList[n] = f
                    memberIdx[f] = i
                end
            end
        end
    end
    for i = #memberList, n + 1, -1 do memberList[i] = nil end
    return memberList
end

-- The bar index a Tracking Bar element shows: TBB_<index>, a group's anchor
-- (TBBG_<group>), or a member; nil for a stand-in of a group with no bar.
local function TbbIndex(ctx)
    local idx
    if ctx.prefix == "TBB_" then
        idx = tonumber(ctx.sub)
    elseif ctx.prefix == "TBBG_" then
        local gid = ns.TBBLocalGidForGlobal and ns.TBBLocalGidForGlobal(ctx.sub)
        idx = gid and ns.TBBGroupAnchorIndex and ns.TBBGroupAnchorIndex(gid) or nil
    elseif ctx.key == TBB_EL then
        idx = memberIdx[ctx.frame]
    end
    if not idx or not ns.GetTBBFrame or ns.GetTBBFrame(idx) ~= ctx.frame then return nil end
    return idx
end
local function TbbCfg(ctx)
    local idx = TbbIndex(ctx)
    local t = idx and ns.GetTrackedBuffBars and ns.GetTrackedBuffBars()
    local c = t and t.bars and t.bars[idx]
    if type(c) ~= "table" then return nil end
    return c
end

local SELECT_TBB = {}
local function SelectTbb(idx)
    local fn = SELECT_TBB[idx]
    if not fn then
        fn = function() if ns._TBBSelectBar then ns._TBBSelectBar(idx) end end
        SELECT_TBB[idx] = fn
    end
    return fn
end
local function TbbNav(section, highlight)
    return function(ctx)
        local idx = TbbIndex(ctx)
        if not idx then return nil end
        return FOLDER, PAGE_TBB, section, highlight, SelectTbb(idx)
    end
end
-- A Tracking Bar itself: BAR LAYOUT, its size (the bar moves in Unlock Mode).
local TbbElemNav = TbbNav("BAR LAYOUT", "Height")

local function OnTrackingBar(key, ctx)
    return ctx.prefix == "TBB_" or ctx.prefix == "TBBG_" or key == TBB_EL
end

Add({ id = "cdm.tbbFill", label = "Fill Color", element = OnTrackingBar,
    find = function(frame) return rawget(frame, "_bar") end,
    nav = TbbNav("DISPLAY", "Fill Color") })
Add({ id = "cdm.tbbIcon", label = "Show Icon", element = OnTrackingBar,
    find = function(frame) return rawget(frame, "_icon") end,
    nav = TbbNav("DISPLAY", "Show Icon") })
Add({ id = "cdm.tbbName", label = "Name Text", element = OnTrackingBar,
    find = function(frame) return rawget(frame, "_nameText") end,
    nav = TbbNav("BAR LAYOUT", "Name Text") })
Add({ id = "cdm.tbbTimer", label = "Duration Text", element = OnTrackingBar,
    find = function(frame) return rawget(frame, "_timerText") end,
    nav = TbbNav("BAR LAYOUT", "Duration Text") })
Add({ id = "cdm.tbbStacks", label = "Stacks Text", element = OnTrackingBar,
    find = function(frame) return rawget(frame, "_stacksText") end,
    nav = TbbNav("BAR LAYOUT", "Stacks Text") })
-- A textured Border Texture's box.
Add({ id = "cdm.tbbBorder", label = "Border Texture", element = OnTrackingBar,
    find = function(frame, ctx)
        local c = TbbCfg(ctx)
        if not c or not Textured(c.borderTexture) then return nil end
        local host = rawget(frame, "_barBorder")
        local map = EUI._bdBorderData
        return host and map and map[host] or nil
    end,
    nav = TbbNav("DISPLAY", "Border Texture") })

-------------------------------------------------------------------------------
--  The Rotation Assist Icon (Retail; its map entry is its own link)
-------------------------------------------------------------------------------
local RAI_NAV = { module = FOLDER, page = PAGE_RAI, section = "ROTATION ASSIST ICON" }

Add({ id = "cdm.raiIcon", label = "Icon Size", element = RAI_KEY,
    find = function(frame) return frame end,
    nav = { module = FOLDER, page = PAGE_RAI, section = "ROTATION ASSIST ICON", highlight = "Icon Size" } })
Add({ id = "cdm.raiKeybind", label = "Keybind Text Settings", element = RAI_KEY,
    find = function()
        local fn = ns.CDM_RotationKeybindText
        return fn and fn() or nil
    end,
    nav = { module = FOLDER, page = PAGE_RAI, section = RAI_NAV.section, highlight = "Show Keybind" } })

CTE.Register(FOLDER, {
    elements = {
        { id = TBB_EL, label = "Tracking Bars", frames = GroupMembers, nav = TbbElemNav },
    },
    parts = parts,
    links = {
        { prefix = "CDM_", nav = CdmElemNav },
        { prefix = "TBB_", nav = TbbElemNav },
        { prefix = "TBBG_", nav = TbbElemNav },
    },
})
