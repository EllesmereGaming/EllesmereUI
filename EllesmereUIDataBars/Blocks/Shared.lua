if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Blocks\Shared.lua
-- Shared scaffolding for the DataBars block factories. Loads before every other
-- Blocks\*.lua file; each block file lives in its own file and imports helpers
-- from ns.BlockKit.
--
-- Contract (engine calls, see EllesmereUIDataBars.lua):
--   ns.BlockFactories[typeKey] = function(blockCfg, slot, content, barCtx) -> inst
--   inst:Refresh()        re-read settings+state, repaint, re-measure; re-layouts
--                         when the measured auto extent changed
--   inst:Enable()/Disable()  register/unregister events+heartbeat (idempotent)
--   inst:Rebind(blockCfg) take another settings table for the same block (a
--                         profile switch); the engine calls Refresh after it
--   inst:GetAutoLength()  content extent along the bar axis (px); 0 = COLLAPSED
--                         (solver drops it: content gaps in auto, share in even mode)
--   inst:Destroy()        full teardown; secure frames park OOC
--
-- All frames in Blocks\ are OURS (CreateFrame by these files), so SetScript and custom fields
-- are allowed. Only Blizzard frames touched: micro menu containers (via a
-- SecureHandlerStateTemplate hider) and the MicroButtons/ProfessionMicroButton/QuestLogMicroButton (via secure attributes).

local ADDON_NAME, ns = ...

-- Helpers shared by every block file.
local K = {}
ns.BlockKit = K

-- Max-level check with layered fallbacks, matching the Action Bars XP bar's:
-- the Is* helpers are nil-guarded, so client API churn can silently disable
-- them -- a plain numeric compare against the expansion max level backstops
-- the check.
function K.AtMaxLevel()
    local level = UnitLevel("player") or 0
    if IsPlayerAtEffectiveMaxLevel and IsPlayerAtEffectiveMaxLevel() then return true end
    if IsLevelAtEffectiveMaxLevel and IsLevelAtEffectiveMaxLevel(level) then return true end
    local maxLevel = (GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion())
        or (GetMaxPlayerLevel and GetMaxPlayerLevel())
    return (maxLevel and level >= maxLevel) or false
end

-- One knob: icon -> content spacing for every icon-bearing block.
local ICON_GAP = 8

-- Bar fill textures for block statusbars (XP/Rep, professions): mirrors the
-- Unit Frames Bar Texture set; SharedMedia appended below + at dropdown build.
-- "none" = flat fill.
local barTextures, barTextureNames, barTextureOrder =
    EllesmereUI.BuildBarTextureTables(true)
ns.barTextures = barTextures
ns.barTextureOrder = barTextureOrder
ns.barTextureNames = barTextureNames

-- Seed SharedMedia statusbar textures once at load so a saved LSM key resolves at login; the parent helper also registers for late LSM packs.
EllesmereUI.AppendSharedMediaTextures(barTextureNames, barTextureOrder, nil, barTextures)


-- Upvalues
local CreateFrame       = CreateFrame
local InCombatLockdown  = InCombatLockdown
local type              = type
local pcall             = pcall
local abs               = math.abs

-------------------------------------------------------------------------------
--  Shared per-instance scaffolding
-------------------------------------------------------------------------------
local function InstKey(barCtx, blockCfg)
    return "EDB" .. barCtx.id .. "_" .. blockCfg.id
end

local function MakeEventFrame(inst, handler)
    local f = CreateFrame("Frame")
    f:SetScript("OnEvent", function(_, event, ...) handler(inst, event, ...) end)
    return f
end

local function RegisterInstEvents(inst)
    if not (inst.eventFrame and inst.events) then return end
    for i = 1, #inst.events do
        pcall(inst.eventFrame.RegisterEvent, inst.eventFrame, inst.events[i])
    end
end

local function UnregisterInstEvents(inst)
    if inst.eventFrame then inst.eventFrame:UnregisterAllEvents() end
end

-- Content sizing baseline: fonts/icons derive from this CONSTANT, never the
-- live bar thickness (Height resizes the BAR only; size comes from Text
-- Scale / Content Scale / per-block fonts). 30 = the thickness they were tuned at.
local CONTENT_BASE = 30

-- Content scale of a block: content frames are SetScale'd as a group, so fit budgets must convert slot pixels into content space (slot / scale).
local function ContentScaleOf(inst)
    local s = ((inst.cfg and inst.cfg.scale) or 100) / 100
    if s <= 0 then return 1 end
    return s
end

-- Horizontal text budget: every block fits into its solver-assigned slot width (sizing is share-based for auto and fixed blocks alike).
-- The solver's seg.room (inst._edbRoom) stands in for the slot width where a slot is measured at its scaled size.
-- _edbCut tells it this content is cut to its slot, and is the least GetAutoLength then reports: 24 or CUT_MIN's. Clock and XPRep,
-- which report more than the cut width, set it there with _edbCutAdd, the px they add.
local CUT_MIN = { gold = 40, spec = 40, travel = 40 }
local function HBudget(inst, fallback)
    inst._edbCut = inst._edbCut or CUT_MIN[inst.cfg.type] or 24
    local w = inst._edbRoom or (inst.slot and inst.slot:GetWidth())
    if w and w > 8 then return w / ContentScaleOf(inst) end
    return fallback
end

-- Vertical cross-axis width (bar thickness; falls back before slot layout).
local function VSlotW(inst)
    local w = inst.slot and inst.slot:GetWidth()
    if w and w > 2 then return w / ContentScaleOf(inst) end
    return inst.ctx.GetThickness()
end

-- Re-layout only when the measured auto extent actually changed (breaks the
-- Refresh -> layout -> Refresh loop). Only auto-mode bars size from content --
-- the fill block's px is the remainder, so its content drives layout only while
-- scaled blocks measured at their scaled size share its room (inst._edbRoom).
local function MaybeRelayout(inst)
    local b = inst.cfg
    local barCfg = inst.ctx and inst.ctx.cfg
    if not barCfg then return end
    local w = 0
    if inst.GetAutoLength then w = inst:GetAutoLength() or 0 end
    if ns.BarSizingMode(barCfg) ~= "auto" then
        -- Even mode ignores widths, but flipping to/from collapsed (extent 0)
        -- changes the SHARE COUNT -- re-solve so the freed share redistributes.
        local was = inst._lastAuto
        inst._lastAuto = w
        if was ~= nil and ((was <= 0) ~= (w <= 0)) then
            inst.ctx.RequestLayout()
        end
        return
    end
    if barCfg.fillBlockId == b.id and not inst._edbRoom then return end
    -- Around a Force Centered block, whole px rounding moves a room by 1 px when the content cut to it changes, and back: such
    -- content counts as changed only past what that moves on screen.
    local least = 0.5
    if barCfg.centerBlockId and (inst._edbRoom or (b.slotScale and b.slotScale == b.scale)) then
        least = 1.5 / ContentScaleOf(inst)
    end
    if inst._lastAuto == nil or abs(w - inst._lastAuto) > least then
        inst._lastAuto = w
        inst.ctx.RequestLayout()
    end
end

-- Text-only X/Y offset (b.textXOff/b.textYOff): wraps a PRIMARY text FontString's
-- SetPoint so every anchor carries the live cfg offset. Wrap ONLY texts anchored to
-- non-text targets -- chained texts (bagText->goldText, eventText->clockText,
-- infoText->specText) inherit the shift and would double-shift. Safe to shadow (our own FontStrings); re-renders via ns.ReflowBlocks.
local function AttachTextOffset(inst, fs)
    if not fs or fs._edbTxo then return end
    fs._edbTxo = true
    local orig = fs.SetPoint
    fs.SetPoint = function(self, point, a2, a3, a4, a5)
        local c = inst.cfg
        local dx = (c and c.textXOff) or 0
        local dy = (c and c.textYOff) or 0
        if a2 == nil then
            return orig(self, point, dx, dy)
        end
        if type(a2) == "number" then
            return orig(self, point, a2 + dx, (a3 or 0) + dy)
        end
        return orig(self, point, a2, a3 or point, (a4 or 0) + dx, (a5 or 0) + dy)
    end
end

-- Per-block content color (options Color row: Custom/Class/Accent; default
-- white). Colors TEXT and vertex-tints ICONS, not status-bar fills;
-- state-driven colors (hover accent, travel red) win at their call site.
local function BlockColorOf(b)
    if b.useDynamicColor then
        -- Opt-in state-driven text mode (the Text Color row's 4th swatch).
        return ns.BlockTextDynamic(b.type)
    end
    if b.useClassColor then
        local _, classFile = UnitClass("player")
        local cc = classFile and EllesmereUI.GetOwnClassColor(classFile)
        if cc then return cc.r, cc.g, cc.b end
    elseif b.useAccentColor then
        return ns.GetAccent()
    end
    local c = b.color
    if c then return c.r or 1, c.g or 1, c.b or 1 end
    return 1, 1, 1
end

-- Zone coloring by the current PvP ruleset; identical to the minimap module's GetZoneReactionColor so bar location text and minimap zone text agree.
local function ZoneReactionColor()
    local pvpType = C_PvP and C_PvP.GetZonePVPInfo and C_PvP.GetZonePVPInfo()
    if pvpType == "friendly" then
        return 0.05, 0.85, 0.03
    elseif pvpType == "sanctuary" then
        return 0.035, 0.58, 0.84
    elseif pvpType == "arena" or pvpType == "hostile" or pvpType == "combat" then
        return 0.84, 0.03, 0.03
    end
    return 0.9, 0.85, 0.05
end

-- SEASON UPDATE: replace the ids when the crest set rotates; the tints are the
-- item-quality colors the crest art itself uses and only move if Blizzard
-- restyles them. Keep in sync with EllesmereUIQoL/EUI_UpgradeCalc.lua's
-- Data.tracks, which tracks the same currencies for the upgrade planner (that
-- addon can be disabled, so DataBars carries its own copy rather than reaching
-- across for it). Names and icons come live from C_CurrencyInfo, so only the
-- ids and tints are hardcoded. The keys are TIER slots, not ids: a season swap
-- edits the ids here and every player's crest checklist still applies.
local CRESTS = {
    { key = "t1", id = 3442, hex = "1EFF00", r = 0.118, g = 1,     b = 0     },
    { key = "t2", id = 3443, hex = "0070DD", r = 0,     g = 0.439, b = 0.867 },
    { key = "t3", id = 3444, hex = "A335EE", r = 0.639, g = 0.208, b = 0.933 },
    { key = "t4", id = 3445, hex = "FF8000", r = 1,     g = 0.502, b = 0     },
    { key = "t5", id = 3446, hex = "FFD100", r = 1,     g = 0.820, b = 0     },
}
ns.CRESTS = CRESTS
-- Currency id set: the crest block's CURRENCY_DISPLAY_UPDATE handler drops
-- events that name some other currency (payload currencyType; nil = bulk).
do
    local ids = {}
    for i = 1, #CRESTS do ids[CRESTS[i].id] = true end
    ns.CREST_IDS = ids
end

-- SEASON UPDATE: rank-1 item level of each upgrade track, highest first;
-- mirrors Data.tracks[*].ranks[1] in EllesmereUIQoL/EUI_UpgradeCalc.lua. Feeds
-- the item level block's "Band" text swatch, which tints the number with the
-- crest color of the track its gear sits in.
local ILVL_BANDS = {
    { 318, 5 }, { 305, 4 }, { 292, 3 }, { 279, 2 }, { 266, 1 },
}
-- Equipped item level, written by the ilvl block's Refresh; read by the band
-- tint below (and its swatch preview) exactly like K.lastDurabilityPct.
K.lastAvgIlvl = nil

-- Themed per-block icon defaults (Icon Color row's "Default" swatch): spec ->
-- live class color; professions -> live accent (matches their skill-bar fill,
-- so no separate Default swatch there); durability -> DYNAMIC red->green tint
-- from its sampler (swatch "Dynamic").
local ICON_DEFAULTS = {
    gold        = { 0.886, 0.675, 0.478 },  -- E2AC7A
    bags        = { 0.886, 0.675, 0.478 },  -- E2AC7A, same bag art as gold
    lootmethod  = { 0.886, 0.675, 0.478 },  -- E2AC7A, same bag art as gold
    travel      = { 0.596, 0.804, 0.961 },  -- 98CDF5
    currency    = { 0.886, 0.675, 0.478 },  -- E2AC7A
    greatvault  = { 0.569, 0.502, 1 },  -- 9180FF
    audio       = { 1, 1, 1 },
    -- Map-marker red, not the soft module red (salmon at 65% sat; blooms as pure FF0000 at icon size).
    -- Plain stored default: unlike the text beside it, the pin never follows the zone.
    location    = { 0.918, 0.263, 0.208 },  -- EA4335
    -- Map-marker yellow, distinct from gold's peachy E2AC7A at a glance.
    coords      = { 0.961, 0.784, 0.259 },  -- F5C842
    ilvl        = { 1, 1, 1 },
}
-- NOTE: no `crests` entry, and the block is deliberately absent from the
-- options page's ICON_COLOR_BLOCKS. Its icons are inline |T|t escapes inside
-- one FontString (variable segment count, per-crest tinting), and inline
-- textures cannot be vertex-tinted -- the crest art is meant to read by its own
-- tier color anyway.

-- Block icon art in one place: the EllesmereUI file (full path) and its
-- Blizzard counterpart (a path or a fileID). Entries without
-- `wow` have no stock equivalent and always show the custom art.
local MEDIA, MM = ns.MEDIA, ns.MICROMENU_MEDIA
local ICON_ART = {
    audio      = { custom = MEDIA .. "audio.png",           wow = "Interface\\Common\\VoiceChat-Speaker" },
    bags       = { custom = MM .. "menu-bags.png",          wow = "Interface\\Buttons\\Button-Backpack-Up" },
    gold       = { custom = MM .. "menu-bags.png",          wow = "Interface\\MoneyFrame\\UI-GoldIcon" },
    lootmethod = { custom = MM .. "menu-bags.png",          wow = "Interface\\GroupFrame\\UI-Group-MasterLooter" },
    ilvl       = { custom = MM .. "menu-character.png",     wow = "Interface\\Icons\\INV_Chest_Chain" },
    location   = { custom = MM .. "menu-map.png",           wow = "Interface\\Icons\\INV_Misc_Map09" },
    coords     = { custom = MEDIA .. "coordinates.png",     wow = "Interface\\Icons\\INV_Misc_Spyglass_02" },
    durability = { custom = MM .. "menu-professions.png",   wow = "Interface\\Minimap\\Tracking\\Repair" },
    travel     = { custom = MEDIA .. "hearthstone.png",     wow = 134414 },  -- Hearthstone item icon
    greatvault = { custom = MM .. "menu-vault.png" },
    home       = { custom = MEDIA .. "home_latency.png" },
    world      = { custom = MEDIA .. "world_latency.png" },
}
-- Blocks that resolve their Blizzard art themselves (API icons per spec,
-- profession or micro button); they read settings.iconStyle directly.
local OWN_ICON_STYLE = { spec = true, profession = true, profession2 = true, micromenu = true }

function ns.BlockHasIconStyle(bType)
    if OWN_ICON_STYLE[bType] then return true end
    local art = ICON_ART[bType]
    return art ~= nil and art.wow ~= nil
end

-- Crops a stock item/spell icon (Interface\Icons, fileID) off its baked-in border.
function K.CropStockIcon(icon)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end

-- Paints a block icon in its selected style. key defaults to the block type.
-- Cheap to call from Refresh: the texture is only set when it changes.
function K.SetBlockIcon(icon, blockCfg, key)
    local art = ICON_ART[key or blockCfg.type]
    local s = blockCfg.settings
    local tex = art.wow and s and s.iconStyle == "wow" and art.wow
    local want = tex or art.custom
    if icon._edbIconTex == want then return end
    icon._edbIconTex = want
    if tex then
        icon:SetTexture(tex)
        local crop = type(tex) == "number" or tex:find("^Interface\\Icons\\")
        if crop then K.CropStockIcon(icon) else icon:SetTexCoord(0, 1, 0, 1) end
    else
        icon:SetTexture(art.custom)
        icon:SetTexCoord(0, 1, 0, 1)
    end
end

-- Lowest equipped-durability percent, written by the durability block's sampler; read by the dynamic tint below (and its swatch preview).
K.lastDurabilityPct = nil
function ns.BlockIconDefault(bType, settings)
    -- Stock art carries its own colors; durability keeps its low-durability tint.
    if settings and settings.iconStyle == "wow" and bType ~= "durability" and ns.BlockHasIconStyle(bType) then return 1, 1, 1 end
    if bType == "spec" then
        local _, classFile = UnitClass("player")
        local cc = classFile and EllesmereUI.GetOwnClassColor(classFile)
        if cc then return cc.r, cc.g, cc.b end
        return 1, 1, 1
    end
    if bType == "profession" or bType == "profession2" then
        return ns.GetAccent()
    end
    if bType == "durability" then
        -- White(100%) fades to soft red(1,.35,.35) over 20..100; <=20% is fully red.
        local pct = K.lastDurabilityPct or 100
        local t = (pct - 20) * (100 / 80)
        if t < 0 then t = 0 elseif t > 100 then t = 100 end
        local gb = 0.35 + 0.65 * (t / 100)
        return 1, gb, gb
    end
    local d = ICON_DEFAULTS[bType]
    if d then return d[1], d[2], d[3] end
    return 1, 1, 1
end

-- Per-block STATE-DRIVEN TEXT color (Text Color row's 4th swatch). Fallback is
-- BlockIconDefault (same source as the icon; durability tints both from its
-- red->green gradient). Override: location's zone name follows the PvP
-- ruleset, its map pin stays user-owned.
local TEXT_DYNAMIC = {
    location = ZoneReactionColor,
    coords   = ZoneReactionColor,
    -- Item level "Band": the crest color of the upgrade track the equipped
    -- gear sits in. Below the lowest track it stays white.
    ilvl     = function()
        local lvl = K.lastAvgIlvl
        if not lvl then return 1, 1, 1 end
        for i = 1, #ILVL_BANDS do
            local band = ILVL_BANDS[i]
            if lvl >= band[1] then
                local c = CRESTS[band[2]]
                return c.r, c.g, c.b
            end
        end
        return 1, 1, 1
    end,
}
function ns.BlockTextDynamic(bType)
    local fn = TEXT_DYNAMIC[bType]
    if fn then return fn() end
    return ns.BlockIconDefault(bType)
end

-- Per-block ICON color (Icon Color row: Custom/Class/Accent/Default). Nothing stored = the themed default above; state-driven colors win at their sites.
local function IconColorOf(b)
    if b.useIconDefaultColor then
        -- Explicit Default mode: the stored custom color stays stashed.
        return ns.BlockIconDefault(b.type, b.settings)
    end
    if b.useIconClassColor then
        local _, classFile = UnitClass("player")
        local cc = classFile and EllesmereUI.GetOwnClassColor(classFile)
        if cc then return cc.r, cc.g, cc.b end
    elseif b.useIconAccentColor then
        return ns.GetAccent()
    end
    local c = b.iconColor
    if c then return c.r or 1, c.g or 1, c.b or 1 end
    return ns.BlockIconDefault(b.type, b.settings)
end

-- Retire a secure frame: hide + reparent to the engine park frame, deferred to OOC when needed (alpha-hidden immediately in combat).
local function ParkSecureFrame(f, key)
    if not f then return end
    if InCombatLockdown() then
        f:SetAlpha(0)
        ns.DeferUntilOOC("edbkill:" .. key, function()
            f:Hide()
            f:SetParent(ns._park)
        end)
    else
        f:Hide()
        f:SetParent(ns._park)
    end
end

-- A secure cover over a block's button whose left click toggles Blizzard's bags untainted
-- (EllesmereUI.BagClickMacro). Everything else goes to the button's own OnClick.
local function EnsureBagClick(inst, button)
    if inst._bagClick or inst._dead or InCombatLockdown() or not EllesmereUI.BagClickMacro() then return end
    local cover = CreateFrame("Button", "EWB_BAGS_" .. inst.key, button, "SecureActionButtonTemplate")
    inst._bagClick = cover
    cover:SetAllPoints(button)
    cover:SetAttribute("useOnKeyDown", false)
    cover:EnableMouse(true)
    cover:RegisterForClicks("AnyUp")
    local function Arm(live)
        if InCombatLockdown() then return end
        local text = EllesmereUI.BagClickMacro(live)
        cover:SetAttribute("*type1", text and "macro" or nil)
        cover:SetAttribute("*macrotext1", text)
    end
    Arm()
    local before
    cover:SetScript("PreClick", function(_, mb)
        if mb ~= "LeftButton" then return end
        Arm(true)
        before = EllesmereUI.BagsShown()
    end)
    cover:SetScript("PostClick", function(_, mb)
        if mb ~= "LeftButton" or before == EllesmereUI.BagsShown() then
            button:GetScript("OnClick")(button, mb)
        end
        -- Back to the text that fits any state: combat can start before the next click.
        Arm()
    end)
    cover:SetScript("OnEnter", button:GetScript("OnEnter"))
    cover:SetScript("OnLeave", button:GetScript("OnLeave"))
end

-- True while combat locks the block's geometry (a secure cover protects it); repaints it after the fight.
local function BagClickLocked(inst)
    if not (InCombatLockdown() and inst.content:IsProtected()) then return false end
    ns.DeferUntilOOC("edbbags:" .. inst.key, function()
        if not inst._dead then inst:Refresh() end
    end)
    return true
end

-------------------------------------------------------------------------------
--  Relaxed Animations: count-ups (ns._motion, the engine's table, nil while the
--  feature is off; set by the module's setter in the main file). A block's
--  Refresh writes its text as always; then, only while
--  the feature is on, it fills its count record (K.CountRec: the numbers its
--  text shows in r.v[1 .. r.n], the rest of its format as fields of r) and
--  calls K.CountPaint right before its MaybeRelayout. A change of the same
--  thing (the same key and number count as the last paint of this turn on, one
--  number moved at least, up or down: a gain or a purchase, owner 2026-11-28)
--  counts the text from what showed to the new numbers over the engine's
--  count, and the count's last write is the very text Refresh wrote. A new
--  key, a first paint, a secret, a format that does not give the painted text
--  back, or a refused count (Counting Numbers off) lands at once. While it
--  counts, a repaint of the same numbers (a hover, a layout pass) shows where
--  it stands in the new format, and a further change goes on from there. fmt(r, vals) is the block's text for the numbers in vals: a
--  function of its file, never a closure per instance. inst._mW / inst._mH
--  hold the painted text's string width and height while a count runs, for a
--  GetAutoLength that measures the live string. The record lives on the
--  instance and is built at its first paint while on.
-------------------------------------------------------------------------------
local HUGE = math.huge

-- Steps on every turn on and off: a count never starts from a number painted
-- in an earlier turn.
local countGen = 0
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function() countGen = countGen + 1 end

-- A plain, finite number: never a secret (tested first: comparing one raises).
local function CountPlain(x)
    if type(x) ~= "number" then return false end
    local sv = issecretvalue
    if sv and sv(x) then return false end
    return x == x and x ~= HUGE and x ~= -HUGE
end

-- Writes the block's text for vals when it differs from the one shown. A
-- format that raises is reported once; the painted text then stays until the
-- count ends.
local function CountShow(r, vals)
    if r.broken then return end
    local ok, t = pcall(r.fmt, r, vals)
    if not ok then
        r.broken = true
        geterrorhandler()(t)
        t = r.final
    end
    if t ~= r.shown then
        r.shown = t
        EllesmereUI.WriteCountText(r.fs, t)
    end
end

-- Holds fs for a count from the numbers in vals to the painted text (the
-- Mythic+ timer's width pin, EllesmereUI.HoldCountText: owner 2026-11-29,
-- the text never jitters while it counts). A format that raises holds nothing.
local function CountHold(r, vals)
    local ok, t = pcall(r.fmt, r, vals)
    if ok then EllesmereUI.HoldCountText(r.fs, r.final, t) end
end

-- The engine's write: s runs from r.s0 to r.s1, the numbers from r.ov to r.tv.
local function CountWrite(r, s)
    if s >= r.s1 then
        r.inst._mW, r.inst._mH = nil, nil
        r.shown = r.final
        EllesmereUI.WriteCountText(r.fs, r.final)
        EllesmereUI.ReleaseCountText(r.fs)
        return
    end
    local u = (s - r.s0) / (r.s1 - r.s0)
    local ov, tv, at = r.ov, r.tv, r.at
    for j = 1, r.n do at[j] = ov[j] + (tv[j] - ov[j]) * u end
    r.s = s
    CountShow(r, at)
end

-- The count record of inst's text fs (built once, while on).
function K.CountRec(inst, fs)
    local r = inst._mCount
    if not r then
        r = { inst = inst, fs = fs, n = 0, pn = -1, v = {}, pv = {}, ov = {}, tv = {}, at = {} }
        r.write = function(_, s) CountWrite(r, s) end
        inst._mCount = r
    end
    return r
end

-- After a paint wrote `final` for the numbers in r.v[1 .. r.n] (key: what
-- they are the numbers of). Only while the feature is on.
function K.CountPaint(r, key, final, fmt)
    local M = ns._motion
    if not M then return end
    local fs, inst, n = r.fs, r.inst, r.n
    local v, pv = r.v, r.pv
    local plain = n >= 1
    for j = 1, n do
        if not CountPlain(v[j]) then
            plain = false
            break
        end
    end
    local gen = countGen
    local same = plain and r.gen == gen and r.key == key and r.pn == n
    local up, loss = false, false
    if same then
        for j = 1, n do
            local a, b = pv[j], v[j]
            if b < a then loss = true elseif b > a then up = true end
        end
    end
    local counting = M.Counting(fs)
    r.key, r.gen, r.final, r.fmt = key, gen, final, fmt
    if same and (up or loss) then
        -- A change, up or down (a gain or a purchase): from what shows (the
        -- last paint, or where the count stands).
        local ov, tv, from, s0 = r.ov, r.tv, pv, 0
        if counting then from, s0 = r.at, r.s end
        for j = 1, n do
            ov[j], tv[j] = from[j], v[j]
            pv[j] = v[j]
        end
        r.broken = nil
        -- The format must give back the painted text for the painted numbers,
        -- or the numbers on the way would read in another one.
        local ok, t = pcall(fmt, r, v)
        if ok and t == final then
            if M.Count(fs, s0, s0 + 1, r.write) then
                r.s0, r.s1, r.s = s0, s0 + 1, s0
                local at = r.at
                for j = 1, n do at[j] = ov[j] end
                CountHold(r, at)
                inst._mW, inst._mH = fs:GetStringWidth(), fs:GetStringHeight()
                r.shown = nil
                CountShow(r, at)
                return
            end
            -- Refused: a count running on fs was dropped unwritten, and the
            -- painted text stands, unheld.
            EllesmereUI.ReleaseCountText(fs)
            inst._mW, inst._mH = nil, nil
            r.shown = final
        elseif counting then
            M.Settle(fs)
        end
        return
    end
    -- Not a change. A missing or secret number makes the next paint land too.
    if plain then
        for j = 1, n do pv[j] = v[j] end
        r.pn = n
    else
        r.pn = -1
    end
    if not counting then return end
    if same and not up and not loss then
        -- The same numbers painted again: the count goes on, in the new format,
        -- held again from where the paint placed the text.
        CountHold(r, r.at)
        inst._mW, inst._mH = fs:GetStringWidth(), fs:GetStringHeight()
        r.shown = nil
        CountShow(r, r.at)
    else
        -- Ends on its last write: the text just painted.
        M.Settle(fs)
    end
end

-- The context menu's side for a block on barCtx's bar (ShowContextMenu opts):
-- below a bar in the top half of the screen, above one in the bottom half, at
-- the cursor on a vertical bar.
local MENU_BELOW, MENU_ABOVE = { below = true }, { above = true }
function K.MenuOpts(barCtx)
    if barCtx.IsVertical() then return nil end
    return barCtx.IsBarAtTop() and MENU_BELOW or MENU_ABOVE
end

-- Hide When Solo (settings.hideSolo): outside a group the block's content
-- hides, so GetAutoLength reports 0 and the solver drops the slot. Show and
-- Hide wait out lockdown (refresh runs once combat ends). Returns collapsed
-- (the caller stops painting: here the tooltip hides and the bar relays out)
-- and hid (the content hid just now).
function K.SoloCollapse(inst, s, deferKey, refresh, owner)
    local content = inst.content
    local collapsed = s.hideSolo == true and not IsInGroup()
    local hid = false
    if content:IsShown() == collapsed then
        if InCombatLockdown() then
            ns.DeferUntilOOC(deferKey, refresh)
        elseif collapsed then
            content:Hide()
            hid = true
        else
            content:Show()
        end
    end
    if collapsed then
        ns.Tip_Hide(owner)
        MaybeRelayout(inst)
    end
    return collapsed, hid
end

K.ICON_GAP             = ICON_GAP
K.CONTENT_BASE         = CONTENT_BASE
K.CRESTS               = CRESTS
K.InstKey              = InstKey
K.MakeEventFrame       = MakeEventFrame
K.RegisterInstEvents   = RegisterInstEvents
K.UnregisterInstEvents = UnregisterInstEvents
K.HBudget              = HBudget
K.VSlotW               = VSlotW
K.MaybeRelayout        = MaybeRelayout
K.AttachTextOffset     = AttachTextOffset
K.BlockColorOf         = BlockColorOf
K.ZoneReactionColor    = ZoneReactionColor
K.IconColorOf          = IconColorOf
K.ParkSecureFrame      = ParkSecureFrame
K.EnsureBagClick       = EnsureBagClick
K.BagClickLocked       = BagClickLocked
