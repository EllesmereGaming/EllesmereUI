if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_SetupWizard_Layout.lua
--
--  The setup wizard's fifth step, Pick your layout (the wizard core is
--  EllesmereUI_SetupWizard.lua; the sets and their resolver are
--  EllesmereUI_LayoutSets.lua). Five cards: the four layout sets and "Use my
--  Blizzard Edit Mode layout" ("Keep my current layout" for an install that
--  finished the old module picker); on WoW Forever a sixth, first, Forever
--  Classic (where it fits the screen; preselected under the WoW Forever look;
--  Finish makes Blizzard's Edit Mode Modern preset the active layout with
--  it, which Uninstall undoes). Each card is a small screen at the
--  player's own aspect with the set's elements drawn as soft accent shapes
--  on it, the frames a set never moves (chat, minimap, quest tracker,
--  Blizzard's bottom row) as faint ones; the Edit Mode card draws what the
--  first login captured from Edit Mode, read from the modules' saved data.
--
--  The pick lives in the wizard's state (state.layout) until Finish. Finish
--  runs the apply after the style's, the theme's and the windows' (so the
--  sizes it reads are the picked look's) and before the module sweep: for
--  every module kept on the Modules step it writes the set's arrangement into
--  the module's saved data (bars shown and hidden, rows, growth; the set's
--  sizes on the EllesmereUI look only), each element's own position, the
--  Unlock Mode links (screen edges and the chains between elements, filtered
--  to the kept modules through EllesmereUI.FilterLayoutToFolders) and the
--  first-login capture stamps, so no later capture replaces it; for every
--  set the Battle.net toast above the chat and, on WoW Forever, the world
--  refresh timer above the toast (Layout.WriteChatToasts); for Forever
--  Classic also Blizzard Skins+' tooltip spot, above the meter
--  (Layout.WriteTooltip). The Edit Mode
--  card writes nothing but, on a new install, the end caps' default (WoW
--  Forever: off for every pick but Forever Classic, WriteCapsDefault). Every
--  write is a plain table write; the reload the
--  wizard ends with makes the modules read them. Frames are built once, at
--  the step's first show, the card shapes pooled; nothing is registered,
--  hooked or animated.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local EUI_HOST_ADDON = ...
if type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil then return end
local W = EllesmereUI._SetupWizard
if not W then return end
local LS = EllesmereUI._LayoutSets
if not LS then return end

local floor, max, min = math.floor, math.max, math.min
local pairs, ipairs, type, tonumber = pairs, ipairs, type, tonumber

local IS_FOREVER = EllesmereUI.IS_FOREVER == true
local AB  = "EllesmereUIActionBars"
local UF  = "EllesmereUIUnitFrames"
local CDM = "EllesmereUICooldownManager"
local RB  = "EllesmereUIResourceBars"
local RF  = "EllesmereUIRaidFrames"
local DM  = "EllesmereUIDamageMeters"
local MM  = "EllesmereUIMinimap"
local CH  = "EllesmereUIChat"
local QT  = "EllesmereUIQuestTracker"
local BS  = "EllesmereUIBlizzardSkin"
local KEY_FOLDER = LS.KEY_FOLDER
local PT = LS.PT

local Layout = {}
W._Layout = Layout

local function L(s) return EllesmereUI.L(s) end

-------------------------------------------------------------------------------
--  Saved data
-------------------------------------------------------------------------------
-- The active profile's data for a module (nil unless create, when missing).
local function Prof(folder, create)
    local db = EllesmereUIDB
    if type(db) ~= "table" then
        if not create then return nil end
        EllesmereUIDB = {}
        db = EllesmereUIDB
    end
    local profs = db.profiles
    if type(profs) ~= "table" then
        if not create then return nil end
        profs = {}
        db.profiles = profs
    end
    local name = db.activeProfile or "Default"
    local prof = profs[name]
    if type(prof) ~= "table" then
        if not create then return nil end
        prof = {}
        profs[name] = prof
    end
    local addons = prof.addons
    if type(addons) ~= "table" then
        if not create then return nil end
        addons = {}
        prof.addons = addons
    end
    local p = addons[folder]
    if type(p) ~= "table" then
        if not create then return nil end
        p = {}
        addons[folder] = p
    end
    return p
end
Layout.Prof = Prof

local function Sub(t, key)
    local s = t[key]
    if type(s) ~= "table" then s = {}; t[key] = s end
    return s
end

-- Kept on the Modules step (a module the roster does not list is not).
local function Kept(st, folder)
    return st and st.modules and st.modules[folder] == true or false
end
Layout.Kept = Kept

local function AnyKept(st)
    for _, f in ipairs(LS.FOLDERS) do
        if Kept(st, f) then return true end
    end
    return false
end

-- The look the step draws and Finish sizes for.
local function LookOf(st)
    if st and type(st.style) == "string" then return st.style end
    local r = EllesmereUI.RenderedLook and EllesmereUI.RenderedLook()
    if type(r) == "string" then return r end
    return IS_FOREVER and "forever" or "eui"
end
Layout.LookOf = LookOf

-- The Cooldown Manager's bar data by bar key.
local function CdmBar(p, bk)
    local bars = p and type(p.cdmBars) == "table" and p.cdmBars.bars
    if type(bars) ~= "table" then return nil end
    for _, b in ipairs(bars) do
        if type(b) == "table" and b.key == bk then return b end
    end
    return nil
end

-- Whether an element this set may place exists on this install: its module
-- kept and the element on (Resource Bars' bars, the unit frames, the
-- Cooldown Manager's bars and the meter keep their own switches).
local UF_UNIT_ON = { player = true, target = true, targettarget = true, focus = true, pet = true, boss = true }
local function Present(st, key)
    local folder = KEY_FOLDER[key]
    if not folder or not Kept(st, folder) then return false end
    local p = Prof(folder)
    if folder == RB then
        local function On(sub, default)
            local s = p and p[sub]
            if type(s) ~= "table" or s.enabled == nil then return default end
            return s.enabled == true
        end
        if key == "ERB_Health" then return On("health", false) end
        if key == "ERB_Power" then return On("primary", not IS_FOREVER) end
        if key == "ERB_ClassResource" then return On("secondary", not IS_FOREVER) end
        if key == "ERB_CastBar" then return On("castBar", true) end
        return false
    elseif folder == UF then
        if not UF_UNIT_ON[key] then return false end
        local en = p and p.enabledFrames
        if type(en) == "table" and en[key] == false then return false end
        local src = p and p.frameSource
        local s = type(src) == "table" and src[key]
        return s ~= "blizzard" and s ~= "hidden"
    elseif folder == CDM then
        local b = CdmBar(p, key:sub(5))
        return not (b and b.enabled == false)
    elseif folder == DM then
        local dm = p and p.dm
        local n = type(dm) == "table" and tonumber(dm.windowCount) or 1
        return (n or 1) >= 1
    elseif folder == MM then
        local m = p and p.minimap
        return not (type(m) == "table" and m.enabled == false)
    end
    return true
end
Layout.Present = Present

-- An element's size for a set on a look on a screen H units tall: the set's
-- own on the EllesmereUI look (what Finish writes), the saved ones on a stock
-- look (which keeps every size).
local function SizeOf(key, set, look, H)
    local w, h = LS.NominalSize(key, set, look, IS_FOREVER, H)
    if look == "eui" or not w then return w, h end
    local folder = KEY_FOLDER[key]
    local p = Prof(folder)
    if not p then return w, h end
    if folder == AB then
        local s = type(p.bars) == "table" and p.bars[key]
        local bw = type(s) == "table" and tonumber(s.buttonWidth) or 0
        if bw and bw > 0 then
            local pad = tonumber(s.buttonPadding) or 2
            if key == "StanceBar" then return LS.BarDims(6, 1, bw, pad) end
            if key == "PetBar" then return LS.BarDims(10, 1, bw, pad) end
            local spec = set.ab and set.ab[key]
            local bw2, bh2 = LS.BarDims(12, spec and spec.rows or 1, bw, pad)
            if spec and spec.vertical then bw2, bh2 = bh2, bw2 end
            return bw2, bh2
        end
    elseif folder == CDM then
        local bk = key:sub(5)
        local b = CdmBar(p, bk)
        local size = b and tonumber(b.iconSize)
        if size and size > 0 then
            local spec = set.cdm and set.cdm[bk] or {}
            return LS.BarDims(LS.CdmCount(set, bk), spec.rows or 1, size, tonumber(b.spacing) or 2)
        end
    elseif folder == RB then
        local sub = (key == "ERB_Power" and "primary") or (key == "ERB_ClassResource" and "secondary")
            or (key == "ERB_Health" and "health") or (key == "ERB_CastBar" and "castBar")
        local s = sub and p[sub]
        if type(s) == "table" then
            if key == "ERB_ClassResource" then
                return tonumber(s.pipWidth) or w, tonumber(s.pipHeight) or h
            elseif key == "ERB_CastBar" then
                local ch = tonumber(s.height) or 20
                return (tonumber(s.width) or 220) + ((s.showIcon == false) and 0 or ch), ch
            end
            return tonumber(s.width) or w, tonumber(s.height) or h
        end
    elseif folder == RF then
        local fw, fh = tonumber(p.frameWidth), tonumber(p.frameHeight)
        if fw and fh then
            local rf = set.rf or {}
            if key == "RF_PartyFrames" then
                return LS.PartyFootprint(fw, fh, rf.partyHorizontal, tonumber(p.cellSpacing) or -1)
            end
            return LS.RaidFootprint(fw, fh, rf.unitGrowth or "DOWN", rf.groupGrowth or "RIGHT",
                tonumber(p.cellSpacing) or -1, tonumber(p.groupSpacing) or -1)
        end
    elseif folder == DM then
        local win = type(p.dm) == "table" and type(p.dm.windows) == "table" and p.dm.windows[1]
        if type(win) == "table" and tonumber(win.width) and tonumber(win.height) then
            return tonumber(win.width), tonumber(win.height)
        end
    elseif folder == MM then
        local s = type(p.minimap) == "table" and tonumber(p.minimap.mapSize)
        if s and s > 0 then return s, s end
    end
    return w, h
end
Layout.SizeOf = SizeOf

-------------------------------------------------------------------------------
--  The frames a set never moves, read from the live frames where they can be
--  (the defaults of a new install where they cannot)
-------------------------------------------------------------------------------
local function LiveRect(f)
    if not (f and f.GetRect) then return nil end
    local ok, l, b, w, h = pcall(f.GetRect, f)
    if not ok or not (l and b and w and h) then return nil end
    if issecretvalue and (issecretvalue(l) or issecretvalue(b) or issecretvalue(w) or issecretvalue(h)) then
        return nil
    end
    if w < 1 or h < 1 then return nil end
    local k = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return { l = l * k, b = b * k, r = (l + w) * k, t = (b + h) * k }
end

local function ElementFrame(key)
    local reg = EllesmereUI._unlockRegisteredElements
    local e = reg and reg[key]
    if not (e and e.getFrame) then return nil end
    local ok, f = pcall(e.getFrame, key)
    return ok and f or nil
end

-- modern: the set is placed for Blizzard's Edit Mode Modern preset, which
-- Finish makes the active layout (a set's editMode): Blizzard's bottom row
-- (micro menu, bags, XP bars) is taken where that preset puts it (the
-- defaults), not where the current layout has it. st (optional): the
-- wizard's picks; a new install that picked EllesmereUI Style ends with
-- Action Bars' own XP and reputation bars (a new-user seed, W.PickedEui), so
-- their room at the top center is kept in place of Blizzard's stack.
function Layout.Obstacles(Wd, Hd, modern, st)
    -- Blizzard's XP and reputation bars, while Action Bars keeps them (WoW
    -- Forever's default, an option on retail): the room of both, shown or not
    -- (a bar that shows later must not cover a bar).
    local ab = Prof(AB)
    local blizzBars = IS_FOREVER
    if ab and ab.useBlizzardDataBars ~= nil then blizzBars = ab.useBlizzardDataBars == true end
    if W.PickedEui(st) then blizzBars = false end
    local o = LS.DefaultObstacles(Wd, Hd, IS_FOREVER, not blizzBars)
    local function Take(name, f, bottom)
        local r = LiveRect(f)
        if r then
            r.bottom = bottom or nil
            o[name] = r
        end
    end
    Take("chat", ElementFrame("ECHAT_MainChat") or _G.ChatFrame1)
    Take("minimap", ElementFrame("EBS_Minimap") or _G.MinimapCluster)
    Take("tracker", ElementFrame("EQT_Tracker") or _G.ObjectiveTrackerFrame)
    if not modern then
        local micro = _G.MicroMenuContainer
        if micro and micro:IsShown() then Take("micro", micro, true) end
        local bags = _G.BagsBar
        if bags and bags:IsShown() then Take("bags", bags, true) end
    end
    -- The defaults hold Blizzard's stack only while it stays (ownBars above);
    -- the live frames take its place where they can be read.
    if blizzBars and not modern then
        local a = LiveRect(_G.MainStatusTrackingBarContainer)
        local b = LiveRect(_G.SecondaryStatusTrackingBarContainer)
        if a or b then
            local u = a or b
            if a and b then
                u = { l = min(a.l, b.l), b = min(a.b, b.b), r = max(a.r, b.r), t = a.t + (b.t - b.b) + 4 }
            end
            u.bottom = true
            -- One bar's height (a set that keeps room for one: statusRoom).
            u.one = (a and (a.t - a.b)) or (b.t - b.b)
            o.status = u
        end
    end
    return o
end

-- Whether a set is placed for the Modern preset here: it asks for it, and
-- the preset suits this character (its interface style).
function Layout.ModernFor(set)
    return set ~= nil and set.editMode == "modern" and EllesmereUI.CanUseModernEditMode() == true
end

-------------------------------------------------------------------------------
--  Resolving a set for this screen
-------------------------------------------------------------------------------
-- env for LS.Resolve on this screen, for the state's look and modules.
local function EnvFor(set, st, Wd, Hd, obstacles)
    local look = LookOf(st)
    return {
        W = Wd, H = Hd, look = look,
        eui = (look == "eui") and LS.EuiSizes(set, Hd) or nil,
        obstacles = obstacles,
        size = function(key)
            if not Present(st, key) then return nil end
            -- The main chat window at its own size, read from the frame where
            -- it can be (the obstacle's rect), else the default.
            local o = key == "ECHAT_MainChat" and obstacles and obstacles.chat
            if o then return o.r - o.l, o.t - o.b end
            return SizeOf(key, set, look, Hd)
        end,
    }
end
Layout.EnvFor = EnvFor

function Layout.Resolve(id, st, Wd, Hd, obstacles)
    local set = LS.SETS[id]
    if not set then return nil end
    if not Wd then Wd, Hd = UIParent:GetSize() end
    obstacles = obstacles or Layout.Obstacles(Wd, Hd, Layout.ModernFor(set), st)
    return LS.Resolve(id, EnvFor(set, st, Wd, Hd, obstacles)), Wd, Hd, obstacles
end

-------------------------------------------------------------------------------
--  Finish: the writes
-------------------------------------------------------------------------------
local function Round(v) return floor(v + 0.5) end

-- An element's own position: the center of its rect, from UIParent's center.
local function CenterPos(r, Wd, Hd, h)
    local cx = (r.l + r.r) / 2
    local cy = h and (r.t - h / 2) or (r.b + r.t) / 2
    return { point = "CENTER", relPoint = "CENTER", x = Round(cx - Wd / 2), y = Round(cy - Hd / 2) }
end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = Copy(v) end
    return c
end

-- Action Bars' visibility setter (barVisibility wins over its old switches,
-- so a mode is only ever written through it); the same writes by hand when
-- the module is not loaded this session.
local function ApplyBarMode(s, mode)
    local lite = EllesmereUI.Lite
    local eab = lite and lite.GetAddon and lite.GetAddon(AB, true)
    local vc = eab and eab.VisibilityCompat
    if vc and vc.ApplyMode then
        vc.ApplyMode(s, mode)
        return
    end
    s.barVisibility = mode
    s.alwaysHidden = (mode == "never")
    s.mouseoverEnabled = (mode == "mouseover")
    s.combatHideEnabled = (mode == "out_of_combat")
    s.combatShowEnabled = (mode == "in_combat")
end

local function WriteActionBars(set, eui, res, Wd, Hd)
    local p = Prof(AB, true)
    local bars = Sub(p, "bars")
    for _, key in ipairs(LS.NUMBERED_BARS) do
        local s = Sub(bars, key)
        local spec = set.ab and set.ab[key]
        if spec then
            ApplyBarMode(s, "always")
            s.overrideNumIcons = 12
            s.overrideNumRows = spec.rows or 1
            s.orientation = spec.vertical and "vertical" or "horizontal"
            s.growDirection = spec.grow or "up"
            s._matchExtraPixels, s._matchExtraPixelsH = nil, nil
            if eui then
                s.buttonWidth, s.buttonHeight, s.buttonPadding = eui.ab, eui.ab, 2
            end
        else
            ApplyBarMode(s, "never")
        end
    end
    for _, key in ipairs({ "StanceBar", "PetBar" }) do
        local s = Sub(bars, key)
        ApplyBarMode(s, "always")
        s.orientation = "horizontal"
        s.overrideNumRows = 1
        s._matchExtraPixels, s._matchExtraPixelsH = nil, nil
        if eui then
            s.buttonWidth, s.buttonHeight, s.buttonPadding = eui.small, eui.small, 2
        end
    end
    -- Action Bar 1's end caps: on the set's outer bars, else its own ends.
    local caps = set.caps
    p.endCapSpanLeft = caps and caps[1] or nil
    p.endCapSpanRight = caps and caps[2] or nil
    local pos = Sub(p, "barPositions")
    for key, e in pairs(res.el) do
        if KEY_FOLDER[key] == AB then pos[key] = CenterPos(e.rect, Wd, Hd) end
    end
    -- The stance bar is drawn for six stances. Lined up by an edge (bar 3's
    -- left end), it is written from that edge and grows away from it, as
    -- Action Bars saves a growing bar, so a class with fewer stances keeps
    -- the edge; a centered one stays centered. Forever Classic keeps its own
    -- write.
    local stance = res.el.StanceBar
    local link = stance and not set.pointLinks and stance.link
    local sp = link and link.mode == "POINT" and link.sourcePoint
    local side = sp and ((sp:find("LEFT") and "LEFT") or (sp:find("RIGHT") and "RIGHT")) or nil
    if side then
        local r = stance.rect
        Sub(bars, "StanceBar").growDirection = (side == "LEFT") and "RIGHT" or "LEFT"
        pos.StanceBar = { point = side, relPoint = "CENTER",
            x = Round(((side == "LEFT") and r.l or r.r) - Wd / 2), y = Round((r.b + r.t) / 2 - Hd / 2) }
    end
    EllesmereUIDB._capturedOnce_EAB = true
end

-- WoW Forever's gryphon end caps (owner 2026-11-30): on for Forever Classic,
-- the one set built round them, off for every other pick. Off is the WoW
-- Forever look's default for Action Bar 1's caps (foreverHideEndCaps, read by
-- Action Bars' ns.AB_CapsMainDefault), which a bar carrying one of them reads
-- too (the bag bar and micro menu, through endCapSpanLeft / Right), so the
-- End Caps checklist still turns them on. Nothing else reads the key, so
-- retail profiles never get it.
local function WriteCapsDefault(st, on)
    if not IS_FOREVER or not Kept(st, AB) then return end
    Prof(AB, true).foreverHideEndCaps = (not on) or nil
end

local CDM_SIZE_KEY = { cooldowns = "cd", utility = "ut", buffs = "bf" }
local function WriteCooldowns(set, eui, res, Wd, Hd)
    local p = Prof(CDM, true)
    for bk, spec in pairs(set.cdm or {}) do
        local b = CdmBar(p, bk)
        if b then
            b.verticalOrientation = false
            b.numRows = spec.rows or 1
            b.growDirection = spec.grow or "CENTER"
            if eui and eui[CDM_SIZE_KEY[bk]] then
                b.iconSize = eui[CDM_SIZE_KEY[bk]]
                b.spacing = 2
            end
        end
    end
    local pos = Sub(p, "cdmBarPositions")
    for key, e in pairs(res.el) do
        if KEY_FOLDER[key] == CDM then pos[key:sub(5)] = CenterPos(e.rect, Wd, Hd) end
    end
    EllesmereUIDB._capturedOnce_CDM = true
end

local RB_SUB = { ERB_Health = "health", ERB_Power = "primary", ERB_ClassResource = "secondary",
                 ERB_CastBar = "castBar" }
local function WriteResourceBars(set, eui, res, Wd, Hd)
    local p = Prof(RB, true)
    for key, sub in pairs(RB_SUB) do
        local e = res.el[key]
        if e then
            local s = Sub(p, sub)
            if key == "ERB_ClassResource" then
                s.pipOrientation = "HORIZONTAL"
                if eui then s.pipWidth = eui.rb end
            elseif key == "ERB_CastBar" then
                if eui then s.width = eui.cast end
            else
                s.orientation = "HORIZONTAL"
                if eui then s.width = eui.rb end
            end
            s.unlockPos = CenterPos(e.rect, Wd, Hd)
        end
    end
    -- What stands on the class resource drops into its place for a class
    -- with none (Resource Bars' Shift Elements if No Resource), and what
    -- stands on the power bar into its place for a spec with none (Shift
    -- Elements if No Power: Beast Mastery and Marksmanship Hunters, whose
    -- Focus is the class resource). Each takes the set's Extra Y Offset, the
    -- stack's own step, so a moved bar keeps the step under it.
    if set.shiftNoResource and res.el.ERB_ClassResource then
        local s = Sub(p, "secondary")
        s.shiftElementsIfNoResource = set.shiftNoResource
        s.shiftElementsIfNoResourceExtraY = set.shiftExtraY
    end
    if set.shiftNoPower and res.el.ERB_Power and res.el.ERB_ClassResource then
        local s = Sub(p, "primary")
        s.shiftElementsIfNoPower = set.shiftNoPower
        s.shiftElementsIfNoPowerExtraY = set.shiftExtraY
    end
end

local UF_SETTINGS = { player = "player", target = "target", focus = "focus", boss = "boss" }
local function WriteUnitFrames(set, eui, res, Wd, Hd, look)
    local p = Prof(UF, true)
    local pos = Sub(p, "positions")
    for key, e in pairs(res.el) do
        if KEY_FOLDER[key] == UF then
            if key == "boss" then
                -- The boss rect is the column; the saved spot is the first frame's.
                local fh = (look == "eui") and LS.EUI_UF.bossFrame[2] or LS.STOCK_UF.bossFrame[2]
                pos.boss = CenterPos(e.rect, Wd, Hd, fh)
            else
                pos[key] = CenterPos(e.rect, Wd, Hd)
            end
        end
    end
    -- A short screen narrows the frames' bars and the boss frames' step.
    if eui and eui.uf then
        for unit, bw in pairs(eui.uf) do
            if res.el[unit] then Sub(p, UF_SETTINGS[unit] or unit).frameWidth = bw end
        end
        if res.el.boss and eui.bossStep then p.bossSpacing = eui.bossStep end
    end
end

local function WriteRaidFrames(set, eui, res, Wd, Hd)
    local p = Prof(RF, true)
    local rf = set.rf or {}
    if res.el.RF_RaidFrames then
        p.groupGrowth = rf.groupGrowth or "RIGHT"
        p.unitGrowth = rf.unitGrowth or "DOWN"
        p.groupGrowthCentered = false
        p.unlockPos = CenterPos(res.el.RF_RaidFrames.rect, Wd, Hd)
    end
    local party = res.el.RF_PartyFrames
    if party then
        p.partyHorizontal = rf.partyHorizontal and true or false
        -- The spot's own fill: up from the bottom beside the player, centered
        -- in a centered row, else from the top (the module's default).
        local flip = party.with and party.with.partyFlipGrowth
        if flip == nil then flip = false end
        p.partyFlipGrowth = flip
        p.partyUnlockPos = CenterPos(party.rect, Wd, Hd)
    end
    -- The party frames keep a size of their own (the Party page's Frame Width
    -- and Height): written with the raid's, the one size the set planned both
    -- containers at.
    if eui and eui.rf then
        p.frameWidth, p.frameHeight = eui.rf[1], eui.rf[2]
        p.partyFrameWidth, p.partyFrameHeight = eui.rf[1], eui.rf[2]
    end
    -- A big raid's sizes the set's rows cannot hold (Healer Hub): eight
    -- columns of five centered under the bar, as Raid & Party Frames' size
    -- tiers (LS.BigRaidTiers). A tier table is made in the module's current
    -- offset scheme (both conversion markers stamped, as the module's own
    -- creation point does); one the profile already holds is written only
    -- when it is in that scheme too, so no pending conversion runs on ours.
    local fr = (eui and eui.rf) or LS.RF_DEFAULT
    local big = res.el.RF_RaidFrames and LS.BigRaidTiers(set, res, fr[1], fr[2], Wd)
    if big then
        local ov = p.raidSizeOverrides
        if type(ov) ~= "table" then
            ov = { _topLeftAnchored = true, _cornerAnchored = true }
            p.raidSizeOverrides = ov
        end
        if ov._topLeftAnchored and ov._cornerAnchored then
            for tier in pairs(big.tiers) do
                ov[tier] = { width = big.w, height = big.h, unitGrowth = "DOWN", groupGrowth = "RIGHT",
                             groupGrowthCentered = true, offsetX = 0, offsetY = big.oy }
            end
        end
    end
    EllesmereUIDB._capturedOnce_RF = true
end

local function WriteMeter(set, eui, res, Wd, Hd)
    local e = res.el.EDM_Win1
    if not e then return end
    local p = Prof(DM, true)
    local dm = Sub(p, "dm")
    local wins = Sub(dm, "windows")
    local win = Sub(wins, 1)
    win.position = CenterPos(e.rect, Wd, Hd)
    if eui and eui.dm then
        win.width = e.fitW or eui.dm[1]
        win.height = eui.dm[2]
    end
end

-- The frames a set places by their own saved spots, no link (Forever
-- Classic): the minimap's CENTER (stamped as captured, so no first-login
-- capture replaces it), chat's spot (its own from here on: no genesis shift,
-- no ownership reset), the WoW Forever quest tracker's top-left with the
-- set's width and most height (a spot of its own stops it taking Blizzard's;
-- the height kept to the room under its top).
-- The minimap's size now, measured as the module's first-login capture
-- measures it (nil while the map cannot be read).
local function LiveMapSize()
    local map = _G.Minimap
    if not (map and map.GetWidth and UIParent) then return nil end
    local w, h = map:GetWidth(), map:GetHeight()
    if not (w and h) or w <= 10 then return nil end
    local k = map:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return floor(max(w, h) * k + 0.5)
end

local function WriteFixed(set, res, Wd, Hd, st)
    local e = res.el.EBS_Minimap
    if e and Kept(st, MM) then
        local m = Sub(Prof(MM, true), "minimap")
        m.position = CenterPos(e.rect, Wd, Hd)
        -- The stamp stops that capture, which also takes the map's size: a
        -- profile with none (a new profile made through the wizard) keeps the
        -- size the map has now, the one the layout was planned around.
        if not tonumber(m.mapSize) then m.mapSize = LiveMapSize() end
        m._capturedOnce = true
    end
    e = res.el.ECHAT_MainChat
    if e and Kept(st, CH) then
        local c = Sub(Prof(CH, true), "chat")
        c.chatPosition = CenterPos(e.rect, Wd, Hd)
        c._chatPosOwnership = 1
        c._chatGenesisFP, c._chatGenesisX = nil, nil
    end
    e = res.el.EQT_Tracker
    if e and Kept(st, QT) then
        local q = Sub(Prof(QT, true), "questTracker")
        q.customPos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = Round(e.rect.l), y = Round(e.rect.t) }
        local qs = set.qt
        if qs then
            q.customWidth = qs.width
            q.customMaxHeight = min(qs.maxHeight, max(100, floor(e.rect.t - LS.EDGE)))
        end
    end
end

-- The links: every placed element's record into Unlock Mode's live tables,
-- filtered to the kept modules (an edge to a module turned off is dropped:
-- the element keeps its own position, worked out above). A placed element's
-- old link and size matches go: the set's arrangement replaces them.
local function WriteLinks(res, st)
    local db = EllesmereUIDB
    db.unlockAnchors = type(db.unlockAnchors) == "table" and db.unlockAnchors or {}
    local ul = { anchors = {}, widthMatch = {}, heightMatch = {} }
    local k2f, keep = {}, {}
    for _, f in ipairs(LS.FOLDERS) do
        if Kept(st, f) then keep[f] = true end
    end
    for key, e in pairs(res.el) do
        k2f[key] = KEY_FOLDER[key]
        if e.anchor then
            ul.anchors[key] = Copy(e.anchor)
            if e.anchor.target then k2f[e.anchor.target] = KEY_FOLDER[e.anchor.target] end
        end
    end
    local filtered
    if EllesmereUI.FilterLayoutToFolders then
        filtered = EllesmereUI.FilterLayoutToFolders(ul, keep, k2f)
    end
    local anchors = filtered and filtered.anchors or ul.anchors
    local function Clear(name, key)
        local t = db[name]
        if type(t) == "table" then t[key] = nil end
    end
    for key in pairs(res.el) do
        local a = anchors[key]
        db.unlockAnchors[key] = a and Copy(a) or nil
        Clear("unlockWidthMatch", key)
        Clear("unlockHeightMatch", key)
        Clear("unlockWidthMatchExtra", key)
        Clear("unlockHeightMatchExtra", key)
    end
    EllesmereUI._anchorLinksStamp = (EllesmereUI._anchorLinksStamp or 0) + 1
end

-- Finish: writes the picked set for this screen. For the Edit Mode card only
-- a new install's end caps default (the first login's capture stands; "Keep
-- my current layout", a resume, writes nothing). A set built round the Modern
-- preset (editMode) makes it this character's active Edit Mode layout
-- (EllesmereUI.UseModernEditMode, which Uninstall undoes; the wizard's
-- reload lands it with everything else).
function Layout.Apply(st)
    local id = st and st.layout
    if not id then return false end
    -- A new profile has no Edit Mode card: a set is always written.
    if id == "editmode" and st.newProfile then id = "classic" end
    if id == "editmode" then
        if not st.resume then WriteCapsDefault(st, false) end
        return false
    end
    local look = LookOf(st)
    -- A set the picked look does not offer (the style changed after the pick)
    -- gives way to Classic Center.
    if not LS.Offered(id, look) then id = "classic" end
    local set = LS.SETS[id]
    if not set or not AnyKept(st) then return false end
    if type(EllesmereUIDB) ~= "table" then EllesmereUIDB = {} end
    local Wd, Hd = UIParent:GetSize()
    local eui = (look == "eui") and LS.EuiSizes(set, Hd) or nil
    local obstacles = Layout.Obstacles(Wd, Hd, Layout.ModernFor(set), st)
    -- Where everything goes, from the sizes the writes below give: the set's
    -- own on the EllesmereUI look, the saved ones on a stock look.
    local res = LS.Resolve(id, EnvFor(set, st, Wd, Hd, obstacles))
    -- A fixed arrangement that does not fit this screen: Classic Center.
    if res and not LS.OfferedOn(id, look, res) then
        id = "classic"
        set = LS.SETS[id]
        eui = (look == "eui") and LS.EuiSizes(set, Hd) or nil
        obstacles = Layout.Obstacles(Wd, Hd, Layout.ModernFor(set), st)
        res = LS.Resolve(id, EnvFor(set, st, Wd, Hd, obstacles))
    end
    if not res then return false end
    if Kept(st, AB) then
        WriteActionBars(set, eui, res, Wd, Hd)
        WriteCapsDefault(st, id == "foreverclassic")
    end
    if Kept(st, CDM) then WriteCooldowns(set, eui, res, Wd, Hd) end
    if Kept(st, RB) then WriteResourceBars(set, eui, res, Wd, Hd) end
    if Kept(st, UF) then WriteUnitFrames(set, eui, res, Wd, Hd, look) end
    if Kept(st, RF) then WriteRaidFrames(set, eui, res, Wd, Hd) end
    if Kept(st, DM) then WriteMeter(set, eui, res, Wd, Hd) end
    WriteFixed(set, res, Wd, Hd, st)
    -- After the meter's own write (a set that places it moves it first).
    if set.tooltipAboveMeter then Layout.WriteTooltip(st, Wd, Hd) end
    -- After the chat's own write (Forever Classic places it).
    Layout.WriteChatToasts(res, obstacles, st, Wd, Hd)
    WriteLinks(res, st)
    if set.editMode == "modern" then EllesmereUI.UseModernEditMode() end
    return true
end

-------------------------------------------------------------------------------
--  The Edit Mode card's map: what the first login captured, from the saved
--  positions (CENTER offsets for most; Raid & Party Frames' and the meter's
--  own forms)
-------------------------------------------------------------------------------
local function StoredRect(pos, w, h, Wd, Hd)
    if type(pos) ~= "table" or not w or not h then return nil end
    local x, y = tonumber(pos.x) or 0, tonumber(pos.y) or 0
    if pos.point then
        local rp, pp = PT[pos.relPoint or pos.point], PT[pos.point]
        if not rp or not pp then return nil end
        local ax, ay = Wd * rp[1] + x, Hd * rp[2] + y
        local l, b = ax - w * pp[1], ay - h * pp[2]
        return { l = l, b = b, r = l + w, t = b + h }
    end
    -- The meter's dragged form: its TOPLEFT from UIParent's BOTTOMLEFT.
    return { l = x, b = y - h, r = x + w, t = y }
end
Layout.StoredRect = StoredRect

-- The meter's first window as saved, else the module's default spot, 20 from
-- the bottom right.
local function MeterRect(Wd, Hd)
    local p = Prof(DM)
    local win = p and type(p.dm) == "table" and type(p.dm.windows) == "table" and p.dm.windows[1]
    local w = type(win) == "table" and tonumber(win.width) or LS.DM_DEFAULT[1]
    local h = type(win) == "table" and tonumber(win.height) or LS.DM_DEFAULT[2]
    local r = type(win) == "table" and win.position and StoredRect(win.position, w, h, Wd, Hd)
    return r or { l = Wd - w - 20, b = 20, r = Wd - 20, t = 20 + h }
end

-- A set's tooltipAboveMeter (Forever Classic, owner 2026-11-30): Blizzard
-- Skins+' fixed tooltip box (EUI_BlizzardSkin_TooltipAnchor.lua, 280 x 165)
-- right above the meter where the set leaves it, CLEAR apart, their right
-- edges in line. The tooltip pins the box's corner nearest the screen's (the
-- bottom right here), so it grows up from the meter's top. Written as the
-- box's own saved spot (the active profile's tooltipFixedPos, CENTER offsets,
-- which stops its first-show seed from Blizzard's spot): the tooltip element
-- takes no link to another element, so a meter moved later leaves it there.
-- Only with Blizzard Skins+ and a shown meter kept.
local TOOLTIP_W, TOOLTIP_H = 280, 165
function Layout.WriteTooltip(st, Wd, Hd)
    if not (Kept(st, BS) and Kept(st, DM) and Present(st, "EDM_Win1")) then return false end
    local m = MeterRect(Wd, Hd)
    local db = EllesmereUIDB
    if type(db.profiles) ~= "table" then db.profiles = {} end
    local name = db.activeProfile or "Default"
    if type(db.profiles[name]) ~= "table" then db.profiles[name] = {} end
    db.profiles[name].tooltipFixedPos = {
        centerX = m.r - TOOLTIP_W / 2 - Wd / 2,
        centerY = m.t + LS.CLEAR + TOOLTIP_H / 2 - Hd / 2,
    }
    return true
end

-------------------------------------------------------------------------------
--  The Battle.net toast and WoW Forever's world refresh timer, above the chat
-------------------------------------------------------------------------------
-- The chat panel reaches past its Unlock Mode overlay (ChatFrame1): the tab
-- strip over it, the sidebar beside it, the background's own margin. How far
-- left and up, measured on the live panel (the Chat module's
-- ECHAT.PanelRect), else on Blizzard's own pieces (its tab dock, its button
-- column), else a new install's numbers (CHAT_OVERHANG: the background 10
-- left and 3 up of the frame, the 24 tall tab strip over it, the 40 wide
-- sidebar left of it).
local CHAT_OVERHANG = { l = 50, t = 27 }

local function ChatPanelRect(live)
    local mns = EllesmereUI._ModuleNS
    local E = mns and mns[CH] and mns[CH].ECHAT
    if E and type(E.PanelRect) == "function" then
        local ok, r = pcall(E.PanelRect)
        if ok and type(r) == "table" and r.l and r.t then return r end
    end
    local r = { l = live.l, b = live.b, r = live.r, t = live.t }
    for _, f in ipairs({ _G.GeneralDockManager, _G.ChatFrame1ButtonFrame }) do
        local p = f and f.IsShown and f:IsShown() and LiveRect(f)
        if p then
            r.l, r.b, r.r, r.t = min(r.l, p.l), min(r.b, p.b), max(r.r, p.r), max(r.t, p.t)
        end
    end
    return r
end

-- The panel's reach left of and over the chat's overlay (two numbers, >= 0).
local function ChatOverhang()
    local live = LiveRect(ElementFrame("ECHAT_MainChat") or _G.ChatFrame1)
    if not live then return CHAT_OVERHANG.l, CHAT_OVERHANG.t end
    local p = ChatPanelRect(live)
    return max(0, live.l - p.l), max(0, p.t - live.t)
end
Layout.ChatOverhang = ChatOverhang

-- Every set (owner 2026-12-02): the Battle.net toast right above the chat
-- panel, CLEAR apart, left edges in line, saved from its bottom left corner
-- (Chat's toastPosition), so a two-line toast grows up, away from the chat;
-- on WoW Forever the world refresh timer above the toast's tallest form
-- (63), its minimize button (29 left of the 250 x 50 box) in line with the
-- chat's left edge (Blizzard Skins+' shardTransferPos: the box's CENTER
-- offsets on the profile root). Each written only while its module is kept,
-- kept on the screen. The chat where the set leaves it: its new spot when the
-- set places it (Forever Classic), else where it stands.
local TOAST_W, TOAST_H = 250, 63
local TIMER_W, TIMER_H, TIMER_BUTTON = 250, 50, 29
function Layout.WriteChatToasts(res, obstacles, st, Wd, Hd)
    local placed = res and res.el and res.el.ECHAT_MainChat
    local chat = (placed and placed.rect) or (obstacles and obstacles.chat)
    if not chat then return false end
    local ol, ot = ChatOverhang()
    local left = max(0, min(chat.l - ol, Wd - TOAST_W))
    local bottom = max(0, min(chat.t + ot + LS.CLEAR, Hd - TOAST_H))
    local wrote = false
    if Kept(st, CH) then
        Sub(Prof(CH, true), "chat").toastPosition =
            { point = "BOTTOMLEFT", relPoint = "BOTTOMLEFT", x = Round(left), y = Round(bottom) }
        wrote = true
    end
    if IS_FOREVER and Kept(st, BS) then
        local bl = max(TIMER_BUTTON, min(left + TIMER_BUTTON, Wd - TIMER_W))
        local bb = max(0, min(bottom + TOAST_H + LS.CLEAR, Hd - TIMER_H))
        local db = EllesmereUIDB
        if type(db.profiles) ~= "table" then db.profiles = {} end
        local name = db.activeProfile or "Default"
        if type(db.profiles[name]) ~= "table" then db.profiles[name] = {} end
        db.profiles[name].shardTransferPos = {
            centerX = Round(bl + TIMER_W / 2 - Wd / 2),
            centerY = Round(bb + TIMER_H / 2 - Hd / 2),
        }
        wrote = true
    end
    return wrote
end

function Layout.CapturedRects(st, Wd, Hd)
    local out, look = {}, LookOf(st)
    local function Add(key, r, kind) if r then out[#out + 1] = { key = key, rect = r, kind = kind } end end
    if Kept(st, AB) then
        local p = Prof(AB)
        local bars = p and p.bars
        local pos = p and p.barPositions
        if type(bars) == "table" and type(pos) == "table" then
            for _, key in ipairs(LS.NUMBERED_BARS) do
                local s = bars[key]
                if type(s) == "table" and s.barVisibility ~= "never" and s.alwaysHidden ~= true and pos[key] then
                    local n = tonumber(s.overrideNumIcons or s.numIcons) or 12
                    local rows = tonumber(s.overrideNumRows or s.numRows) or 1
                    local bw = tonumber(s.buttonWidth) or 0
                    if bw <= 0 then bw = 45 end
                    local w, h = LS.BarDims(n, rows, bw, tonumber(s.buttonPadding) or 2)
                    if s.orientation == "vertical" then w, h = h, w end
                    Add(key, StoredRect(pos[key], w, h, Wd, Hd), "bars")
                end
            end
        end
    end
    if Kept(st, CDM) then
        local p = Prof(CDM)
        local pos = p and p.cdmBarPositions
        if type(pos) == "table" then
            for bk, n in pairs(LS.CDM_COUNT) do
                local b = CdmBar(p, bk)
                if b and b.enabled ~= false and pos[bk] then
                    local size = tonumber(b.iconSize) or 36
                    local w, h = LS.BarDims(n, tonumber(b.numRows) or 1, size, tonumber(b.spacing) or 2)
                    if b.verticalOrientation then w, h = h, w end
                    Add("CDM_" .. bk, StoredRect(pos[bk], w, h, Wd, Hd), "column")
                end
            end
        end
    end
    if Kept(st, UF) then
        local p = Prof(UF)
        local pos = p and p.positions
        local units = { "player", "target", "targettarget", "focus", "pet", "boss" }
        local set = LS.SETS.classic
        if type(pos) == "table" then
            for _, u in ipairs(units) do
                if pos[u] and Present(st, u) then
                    local w, h = LS.NominalSize(u, set, look, IS_FOREVER, 2000)
                    if u == "boss" then h = (look == "eui") and LS.EUI_UF.bossFrame[2] or LS.STOCK_UF.bossFrame[2] end
                    Add(u, StoredRect(pos[u], w, h, Wd, Hd), "frames")
                end
            end
        end
    end
    if Kept(st, RB) then
        local p = Prof(RB)
        if p then
            for key, sub in pairs(RB_SUB) do
                local s = p[sub]
                if type(s) == "table" and s.unlockPos and Present(st, key) then
                    local w, h = SizeOf(key, LS.SETS.classic, "stock", 2000)
                    Add(key, StoredRect(s.unlockPos, w, h, Wd, Hd), "column")
                end
            end
        end
    end
    if Kept(st, RF) then
        local p = Prof(RF)
        if p then
            local fw, fh = tonumber(p.frameWidth) or LS.RF_DEFAULT[1], tonumber(p.frameHeight) or LS.RF_DEFAULT[2]
            if p.partyUnlockPos then
                local w, h = LS.PartyFootprint(fw, fh, p.partyHorizontal)
                Add("RF_PartyFrames", StoredRect(p.partyUnlockPos, w, h, Wd, Hd), "group")
            end
            if p.unlockPos then
                local w, h = LS.RaidFootprint(fw, fh, p.unitGrowth or "DOWN", p.groupGrowth or "RIGHT")
                Add("RF_RaidFrames", StoredRect(p.unlockPos, w, h, Wd, Hd), "group")
            end
        end
    end
    if Kept(st, DM) and Present(st, "EDM_Win1") then Add("EDM_Win1", MeterRect(Wd, Hd), "meter") end
    return out
end

-------------------------------------------------------------------------------
--  The step
-------------------------------------------------------------------------------
-- Cards: the sets, then the Edit Mode card, in two rows (three, then the
-- rest). Forever Classic comes first, shown only on WoW Forever on a screen
-- it fits (LS.OfferedOn); the others always.
local CARD_KEYS = { "foreverclassic", "classic", "healer", "lowprofile", "wide", "editmode" }
-- Until a card is clicked the pick follows the look (Forever Classic under
-- the WoW Forever look where it is offered, else Classic Center), as the
-- windows step follows the style.
local picked = false
local COLS, GAP, ROW_GAP = 3, 24, 26
-- The DEFAULT badge over the suggested card: a 13 px line 6 above its top
-- edge, as on the other card steps (the room above the first row and the
-- row gap hold it).
local BADGE_H, BADGE_GAP = 14, 6
local STAGE_H, STAGE_PAD = 136, 14
local TITLE_GAP, BLURB_GAP = 12, 6
local CARD_H = STAGE_PAD + STAGE_H + TITLE_GAP + 18 + BLURB_GAP + 32 + 14

-- How strongly a kind of element shows on a card (accent alpha).
local KIND_A = { bars = 0.50, column = 0.80, frames = 0.95, group = 0.30, meter = 0.40, boss = 0.28, fixed = 0.30 }
local KIND_OF = {
    CDM_cooldowns = "column", CDM_utility = "column", CDM_buffs = "column",
    ERB_Health = "column", ERB_Power = "column", ERB_ClassResource = "column", ERB_CastBar = "column",
    player = "frames", target = "frames", targettarget = "frames", focus = "frames", pet = "frames",
    boss = "boss", RF_RaidFrames = "group", RF_PartyFrames = "group", EDM_Win1 = "meter",
    EBS_Minimap = "fixed", ECHAT_MainChat = "fixed", EQT_Tracker = "fixed",
}
local OBST_SHOWN = { chat = true, minimap = true, tracker = true, micro = true, bags = true, status = true }

-- The cards' words, translated here (literal L calls, which the locale key
-- extractor reads); a set's name is also its data's. Each blurb fills about
-- one and a half of its two lines in English (measured), so a longer
-- translation still fits.
local function CardTexts(key, st)
    if key == "foreverclassic" then
        return L("Forever Classic"), L("WoW Forever's bars along the bottom, cooldowns and frames in the middle.")
    elseif key == "classic" then
        return L("Classic Center"), L("Bars at the bottom, cooldowns under your character, frames on each side.")
    elseif key == "healer" then
        return L("Healer Hub"), L("One bar between your frames, cooldowns above it, group frames below.")
    elseif key == "lowprofile" then
        return L("Low Profile"), L("Small and close: two bars under your cooldowns, the bottom left free.")
    elseif key == "wide" then
        return L("Wide Angle"), L("Spread out for big screens: a wall of bars, frames toward the edges.")
    elseif st.resume then
        return L("Keep my current layout"), L("Every bar and frame stays where it is now.")
    end
    return L("Use my Blizzard Edit Mode layout"), L("Your bars and frames where Blizzard's Edit Mode had them.")
end
Layout.CardTexts = CardTexts

local function BuildLayoutStep(host, st, cx)
    local PP, font, EG = cx.PP, cx.font, cx.EG
    local handle = {}
    local cards = {}
    local cardW = floor((cx.W - (COLS - 1) * GAP) / COLS)
    local rows = 2
    local totalH = rows * CARD_H + (rows - 1) * ROW_GAP
    local top = max(0, floor((cx.H - totalH - BADGE_H - BADGE_GAP) / 2)) + BADGE_H + BADGE_GAP
    local stageW = cardW - 2 * STAGE_PAD

    -- The suggested card: Forever Classic under the WoW Forever look where it
    -- is offered, else Classic Center (a resume: its current layout).
    local function DefaultKey()
        if st.resume then return "editmode" end
        if LookOf(st) == "forever" then
            for _, c in ipairs(cards) do
                if c.key == "foreverclassic" and c.offered then return "foreverclassic" end
            end
        end
        return "classic"
    end

    local function PaintCard(c)
        local on = st.layout == c.key
        local a = on and 0.85 or (c.hover and 0.26 or 0.10)
        if on then
            c.brd:SetColor(EG.r, EG.g, EG.b, a)
            c.tint:SetColorTexture(EG.r, EG.g, EG.b, 0.05)
            c.title:SetTextColor(EG.r, EG.g, EG.b, 1)
        else
            c.brd:SetColor(1, 1, 1, a)
            c.tint:SetColorTexture(1, 1, 1, c.hover and 0.025 or 0)
            c.title:SetTextColor(1, 1, 1, c.hover and 1 or 0.9)
        end
        if c.brd.accent then c.brd.accent:SetShown(on) end
        c.blurb:SetTextColor(1, 1, 1, on and 0.6 or 0.45)
        -- DEFAULT in the accent over the picked card, light gray otherwise
        -- (the other card steps' badge).
        if on then
            c.badge:SetTextColor(EG.r, EG.g, EG.b, 1)
        else
            c.badge:SetTextColor(0.78, 0.78, 0.78, 1)
        end
        c.badge:SetShown(c.offered == true and c.key == DefaultKey())
    end

    -- The card's small screen: a box at the player's aspect inside the stage.
    local function FitScreen(c, Wd, Hd)
        local bw, bh = stageW, STAGE_H
        if Wd / Hd > bw / bh then bh = floor(bw * Hd / Wd + 0.5) else bw = floor(bh * Wd / Hd + 0.5) end
        if c.boxW ~= bw or c.boxH ~= bh then
            c.boxW, c.boxH = bw, bh
            PP.Size(c.screen, bw, bh)
        end
        return bw / Wd, bh / Hd
    end

    -- Shapes pooled by index: acquire re-applies and shows, the rest hide.
    local function Shape(c, i, layer)
        local pool = layer == "obst" and c.obst or c.shapes
        local t = pool[i]
        if not t then
            t = c.screen:CreateTexture(nil, layer == "obst" and "BORDER" or "ARTWORK")
            pool[i] = t
        end
        return t
    end
    local function PlaceShape(c, t, r, s, r2, g2, b2, a)
        local l, b = r.l * s, r.b * s
        local w, h = max(2, (r.r - r.l) * s), max(2, (r.t - r.b) * s)
        if l < 0 then w, l = w + l, 0 end
        if b < 0 then h, b = h + b, 0 end
        if l + w > c.boxW then w = c.boxW - l end
        if b + h > c.boxH then h = c.boxH - b end
        if w < 1 or h < 1 then t:Hide(); return end
        t:ClearAllPoints()
        t:SetPoint("BOTTOMLEFT", c.screen, "BOTTOMLEFT", floor(l + 0.5), floor(b + 0.5))
        t:SetSize(max(1, floor(w + 0.5)), max(1, floor(h + 0.5)))
        t:SetColorTexture(r2, g2, b2, a)
        t:Show()
    end

    local function DrawCard(c, Wd, Hd, obstacles)
        local s = FitScreen(c, Wd, Hd)
        local n, m = 0, 0
        local list, moved
        local shown = obstacles
        if c.key == "editmode" then
            -- Not for a new profile (owner 2026-11-30): it has no captures.
            c.offered = not st.newProfile
            list = c.offered and Layout.CapturedRects(st, Wd, Hd) or {}
        else
            local res = Layout.Resolve(c.key, st, Wd, Hd, obstacles)
            c.offered = LS.OfferedOn(c.key, LookOf(st), res)
            list = {}
            if res and c.offered then
                -- A frame the set places is drawn where it goes, not where it is;
                -- the rest as the set was placed round them.
                moved = res.moved
                shown = res.obstacles or obstacles
                for _, key in ipairs(res.order) do
                    list[#list + 1] = { key = key, rect = res.el[key].rect, kind = KIND_OF[key] or "bars" }
                end
            end
        end
        for name, o in pairs(shown) do
            if OBST_SHOWN[name] and not (moved and moved[name]) then
                m = m + 1
                PlaceShape(c, Shape(c, m, "obst"), o, s, 1, 1, 1, 0.07)
            end
        end
        for i = m + 1, #c.obst do c.obst[i]:Hide() end
        for _, item in ipairs(list) do
            n = n + 1
            PlaceShape(c, Shape(c, n), item.rect, s, EG.r, EG.g, EG.b, KIND_A[item.kind] or 0.5)
        end
        for i = n + 1, #c.shapes do c.shapes[i]:Hide() end
        c.empty:SetShown(n == 0)
    end

    for _, key in ipairs(CARD_KEYS) do
        -- Placed by Flow, among the cards shown.
        local b = CreateFrame("Button", nil, host)
        b:SetFrameLevel(host:GetFrameLevel() + 1)
        PP.Size(b, cardW, CARD_H)
        b:Hide()
        local brd = EllesmereUI.MakeRoundedCard(b, 0.10, 1, 2, 0.098, 0.090, 0.084)
        if brd.accent then brd.accent:SetColorTexture(EG.r, EG.g, EG.b, 0.9) end
        local tint = b:CreateTexture(nil, "BORDER")
        tint:SetAllPoints()
        tint:SetColorTexture(1, 1, 1, 0)
        if brd.Clip then brd:Clip(tint) end

        -- The stage and its small screen.
        local stage = CreateFrame("Frame", nil, b)
        stage:SetFrameLevel(b:GetFrameLevel() + 1)
        PP.Size(stage, stageW, STAGE_H)
        PP.Point(stage, "TOP", b, "TOP", 0, -STAGE_PAD)
        local screen = CreateFrame("Frame", nil, stage)
        screen:SetFrameLevel(stage:GetFrameLevel() + 1)
        screen:SetPoint("CENTER", stage, "CENTER", 0, 0)
        PP.Size(screen, stageW, STAGE_H)
        local sbg = screen:CreateTexture(nil, "BACKGROUND")
        sbg:SetAllPoints()
        sbg:SetColorTexture(0.035, 0.035, 0.04, 1)
        -- The outline rounds its body (the screen's background) too.
        EllesmereUI.MakeRoundedBorder(screen, 1, 1, 1, 0.08, sbg)
        local empty = screen:CreateFontString(nil, "OVERLAY")
        empty:SetFont(font, 12, "")
        empty:SetTextColor(1, 1, 1, 0.3)
        empty:SetPoint("CENTER")
        empty:SetText(L("Nothing captured yet"))
        empty:Hide()

        local title = b:CreateFontString(nil, "OVERLAY")
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        PP.Point(title, "TOPLEFT", stage, "BOTTOMLEFT", 0, -TITLE_GAP)
        local blurb = b:CreateFontString(nil, "OVERLAY")
        blurb:SetFont(font, 12, "")
        blurb:SetJustifyH("LEFT")
        blurb:SetJustifyV("TOP")
        blurb:SetWordWrap(true)
        if blurb.SetMaxLines then blurb:SetMaxLines(2) end
        PP.Width(blurb, stageW)
        PP.Point(blurb, "TOPLEFT", title, "BOTTOMLEFT", 0, -BLURB_GAP)

        -- On the host, above the card, as the card shell draws its badge
        -- on the cards' parent; PaintCard shows it on the suggested card.
        local badge = host:CreateFontString(nil, "OVERLAY")
        badge:SetFont(font, 13, "")
        PP.Point(badge, "BOTTOM", b, "TOP", 0, BADGE_GAP)
        badge:SetText(L("DEFAULT"))
        badge:Hide()

        local c = { key = key, button = b, brd = brd, tint = tint, screen = screen, empty = empty,
                    title = title, blurb = blurb, badge = badge, shapes = {}, obst = {} }
        cards[#cards + 1] = c
        -- A click picks and moves on (the core's Advance; not on the last step).
        b:SetScript("OnClick", function()
            picked = true
            st.layout = key
            for _, o in ipairs(cards) do PaintCard(o) end
            cx.Changed()
            if cx.Advance then cx.Advance() end
        end)
        b:SetScript("OnEnter", function() c.hover = true; PaintCard(c) end)
        b:SetScript("OnLeave", function() c.hover = nil; PaintCard(c) end)
    end

    local function PaintTexts()
        for _, c in ipairs(cards) do
            local t1, t2 = CardTexts(c.key, st)
            -- 17 px, as every other card title in the wizard.
            W.FitText(c.title, font, t1, 17, 12, stageW)
            c.blurb:SetText(t2)
        end
    end

    -- Every card's map, for the screen, the look and the modules picked.
    local lastSig
    local function DrawAll(force)
        local Wd, Hd = UIParent:GetSize()
        local sig = string.format("%d:%d:%s", floor(Wd + 0.5), floor(Hd + 0.5), LookOf(st))
        for _, f in ipairs(LS.FOLDERS) do sig = sig .. (Kept(st, f) and "1" or "0") end
        if not force and sig == lastSig then return end
        lastSig = sig
        local obstacles = Layout.Obstacles(Wd, Hd, nil, st)
        local modernObst
        for _, c in ipairs(cards) do
            local o = obstacles
            -- A set built round the Modern preset: Blizzard's bottom row there.
            if Layout.ModernFor(LS.SETS[c.key]) then
                modernObst = modernObst or Layout.Obstacles(Wd, Hd, true, st)
                o = modernObst
            end
            DrawCard(c, Wd, Hd, o)
        end
    end
    handle.DrawAll = DrawAll

    -- The shown cards in two rows, three then the rest (four: two and two),
    -- each row centered.
    local function Flow()
        local shown = {}
        for _, c in ipairs(cards) do
            if c.offered then shown[#shown + 1] = c end
            c.button:SetShown(c.offered == true)
        end
        local per = (#shown == 4) and 2 or COLS
        for i, c in ipairs(shown) do
            local row = (i <= per) and 0 or 1
            local inRow = (row == 0) and min(per, #shown) or (#shown - per)
            local col = (row == 0) and (i - 1) or (i - per - 1)
            local rowW = inRow * cardW + (inRow - 1) * GAP
            local x0 = floor((cx.W - rowW) / 2)
            c.button:ClearAllPoints()
            PP.Point(c.button, "TOPLEFT", host, "TOPLEFT", x0 + col * (cardW + GAP), -(top + row * (CARD_H + ROW_GAP)))
        end
    end

    -- The pick before a card is clicked, and after a clicked card goes (the
    -- look changed): Forever Classic under the WoW Forever look where it is
    -- offered, else Classic Center (a resume keeps its current layout). Under
    -- the other looks Forever Classic is offered but not preselected.
    local function Settle()
        local cur
        for _, c in ipairs(cards) do if c.key == st.layout then cur = c end end
        if picked and cur and cur.offered then return end
        picked = false
        st.layout = DefaultKey()
    end

    function handle.refresh()
        PaintTexts()
        DrawAll()
        Flow()
        Settle()
        for _, c in ipairs(cards) do PaintCard(c) end
    end
    -- The captured layout can land after the wizard opened (the Cooldown
    -- Manager waits for the spec): every show draws the maps again (the core
    -- calls refresh as a step shows).
    function handle.onHide() lastSig = nil end
    handle.canNext = function() return st.layout ~= nil end
    handle.cards = cards
    handle.refresh()
    return handle
end

W.Register({
    key = "layout", order = 5,
    title = "Pick your layout",
    subtitle = "Where your bars and frames sit. You can move anything later in Unlock Mode.",
    -- Shown while a module a layout places is kept.
    available = function(st) return AnyKept(st) end,
    init = function(st)
        picked = false
        st.layout = st.resume and "editmode" or "classic"
    end,
    build = BuildLayoutStep,
    apply = function(st) Layout.Apply(st) end,
})
