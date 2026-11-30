if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/QoL_Parts.lua
--  Click to Edit Anything: the elements and parts of Quality of Life
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on.
--
--  Every Unlock Mode element of the module gets a link of its own (links):
--  the settings row it is turned on or shaped by. Two never draw anything
--  themselves and so are never offered: the Alerts anchor (its lines hang
--  from UIParent) and the Self Combat Text box (its texts rise by an
--  animation, in combat). The Shifter's movers are hidden proxies of Blizzard
--  windows: linked, never drawn here.
--
--  Lists that grow past their mover (the alert lines, the loot roll rows, the
--  movement alert slots) are registered elements of their own, read through
--  one read-only export each (ns.QoL_AlertLines, ns.LR_Rows / ns.LR_SampleRows,
--  ns.MA_Slots). The part on the first of them is also a detached part of the
--  Unlock element it shares its rect with, so the first row works whichever
--  of the two is on top.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIQoL"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local ns = EUI._ModuleNS[FOLDER]
local select, type, rawget = select, type, rawget

local P_QOL, P_CURSOR, P_LOOT = "QoL", "Cursor", "Loot"
local P_MOVE, P_RAID, P_SHIFT = "MoveAlert", "Raid Tools", "Shifter"

local function Nav(page, section, highlight)
    return { module = FOLDER, page = page, section = section, highlight = highlight }
end

-- The frame's own field (every frame here is ours).
local function Field(name)
    return function(frame) return rawget(frame, name) end
end

-------------------------------------------------------------------------------
--  Text finders for the Battle Res and Bloodlust icons: the texts are told
--  apart by their anchor on the icon frame, which their style pass sets
--  (CENTER duration and ready, a BOTTOMRIGHT count), found in build order on
--  the frame's children two levels down. The frame's own regions are left
--  out: Battle Res's text display ("2 | 4:14") is one of them.
-------------------------------------------------------------------------------
local function TextIn(frame, point, n, ...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and r:GetObjectType() == "FontString" and r:GetNumPoints() > 0 then
            local p, rel = r:GetPoint(1)
            if p == point and rel == frame then
                n = n - 1
                if n == 0 then return r, 0 end
            end
        end
    end
    return nil, n
end
local function AnchoredText(frame, point, n, deeper, ...)
    local fs
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" then
            fs, n = TextIn(frame, point, n, k:GetRegions())
            if fs then return fs, 0 end
            if deeper then
                fs, n = AnchoredText(frame, point, n, false, k:GetChildren())
                if fs then return fs, 0 end
            end
        end
    end
    return nil, n
end
local function Anchored(frame, point, n) return (AnchoredText(frame, point, n, true, frame:GetChildren())) end

-- The first region of an object type (and draw layer) of frame itself.
local function RegionIn(otype, layer, ...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and r:GetObjectType() == otype
           and (not layer or r:GetDrawLayer() == layer) then
            return r
        end
    end
    return nil
end
local function OwnRegion(frame, otype, layer) return RegionIn(otype, layer, frame:GetRegions()) end

-------------------------------------------------------------------------------
--  Battle Res: profile.battleRes of its own DB (EllesmereUIQoL_BattleRes.lua)
-------------------------------------------------------------------------------
local function BR()
    local fn = rawget(_G, "_EUI_BattleRes_DB")
    local d = fn and fn()
    return d and d.profile and d.profile.battleRes
end
local function BRTextMode()
    local p = BR()
    return p ~= nil and p.displayMode == "text"
end

-------------------------------------------------------------------------------
--  Bloodlust
-------------------------------------------------------------------------------

-- The 40 s buff overlay (lust up): its duration text is the third CENTER
-- text, on its own text layer above the overlay; it shows over the debuff.
local function LustBuffText(frame)
    local fs = Anchored(frame, "CENTER", 3)
    if fs and fs:IsVisible() then return fs end
    return nil
end
local function LustIcon(frame)
    local bfs = LustBuffText(frame)
    if bfs then
        local layer = bfs:GetParent()
        local overlay = layer and layer:GetParent()
        local tex = overlay and OwnRegion(overlay, "Texture", "ARTWORK")
        if tex then return tex end
    end
    return OwnRegion(frame, "Texture", "ARTWORK")
end

-------------------------------------------------------------------------------
--  FPS counter (EllesmereUIQoL.lua: the frame's _text / _textWorld / ...)
-------------------------------------------------------------------------------
local FPS_NAV = Nav(P_QOL, "EXTRAS", "Show FPS Counter")

-------------------------------------------------------------------------------
--  Alerts: the stacked lines of the shared alerts anchor (EllesmereUIQoL_Alerts)
-------------------------------------------------------------------------------
local ALERT_IDS = { "talent", "legacy", "combat", "potion" }
local ALERT_LABEL = {
    combat = "Combat Alert", potion = "Potion Ready Alert", talent = "Unspent Talents Alert",
    legacy = "Unspent Legacy Points Alert",
}
local function AlertLines()
    local t = ns.QoL_AlertLines
    return type(t) == "table" and t or nil
end
local alertFrames = {}
local function AlertFrames()
    local n = 0
    local lines = AlertLines()
    if lines then
        for i = 1, #ALERT_IDS do
            local line = lines[ALERT_IDS[i]]
            local f = line and line.frame
            if f and f:IsShown() then
                n = n + 1
                alertFrames[n] = f
            end
        end
    end
    for i = #alertFrames, n + 1, -1 do alertFrames[i] = nil end
    return alertFrames
end
-- One part per alert: its line's text, on the anchor (any line) or on the
-- line's own element (that line).
local function AlertPart(id)
    local label = ALERT_LABEL[id]
    return {
        id = "qol.alert." .. id, label = label, element = { "EUI_CombatAlert", "qol.alertLine" },
        detached = true,
        find = function(frame, ctx)
            local lines = AlertLines()
            local line = lines and lines[id]
            if not line or not line.frame:IsShown() then return nil end
            if ctx.key == "qol.alertLine" and line.frame ~= frame then return nil end
            return line.text
        end,
        nav = Nav(P_QOL, "ALERTS", label),
    }
end

-------------------------------------------------------------------------------
--  Loot Rolls (EllesmereUIQoL_LootRolls.lua): the row at the mover is the
--  first live row, else the first sample; every row is an element too.
-------------------------------------------------------------------------------
local rollFrames = {}
local function AddShown(out, n, list)
    if type(list) ~= "table" then return n end
    for i = 1, #list do
        local r = list[i]
        if r and r:IsShown() then
            n = n + 1
            out[n] = r
        end
    end
    return n
end
local function RollRows()
    local n = AddShown(rollFrames, 0, ns.LR_Rows)
    n = AddShown(rollFrames, n, ns.LR_SampleRows)
    for i = #rollFrames, n + 1, -1 do rollFrames[i] = nil end
    return rollFrames
end
-- The row a part reads: the element's own row, or for the mover the row at it.
local function RollRow(frame, ctx)
    if ctx.key ~= "EUI_LootRolls" then return frame end
    local list = ns.LR_Rows
    local r = type(list) == "table" and list[1]
    if not r then
        list = ns.LR_SampleRows
        r = type(list) == "table" and list[1]
    end
    return r
end
local function RollPart(id, label, nav, get)
    return {
        id = "qol.roll." .. id, label = label, element = { "EUI_LootRolls", "qol.lootRow" },
        detached = true,
        find = function(frame, ctx)
            local r = RollRow(frame, ctx)
            if not r or not r:IsShown() then return nil end
            return get(r)
        end,
        nav = nav,
    }
end
local function RowField(name) return function(r) return rawget(r, name) end end
local function BindOf(bop)
    return function(r)
        local d = rawget(r, "data")
        if not d or (d.bop and true or false) ~= bop then return nil end
        return rawget(r, "bind")
    end
end
local function CountOf(key)
    return function(r)
        local b = rawget(r, "buttons")
        b = type(b) == "table" and b[key]
        return b and rawget(b, "count")
    end
end
local COUNTS_NAV = Nav(P_LOOT, "ROLL RESULTS", "Show Roll Counts")

-------------------------------------------------------------------------------
--  Movement Alerts (EllesmereUIQoL_MovementAlert.lua): slots stack up from
--  the mover; slot 1 is the mover's rect, the rest are elements of their own.
-------------------------------------------------------------------------------
local function MA()
    local fn = rawget(_G, "_EUI_MovementAlert_DB")
    local d = fn and fn()
    return d and d.profile and d.profile.movementAlert
end
local function MAMode()
    local m = MA()
    local v = m and m.displayMode
    if v == "icon" or v == "bar" then return v end
    return "text"
end
local slotFrames = {}
local function MASlots()
    local n = 0
    local pool = ns.MA_Slots
    if type(pool) == "table" then
        for i = 2, #pool do
            local s = pool[i]
            if s and s:IsShown() then
                n = n + 1
                slotFrames[n] = s
            end
        end
    end
    for i = #slotFrames, n + 1, -1 do slotFrames[i] = nil end
    return slotFrames
end
local function MASlot(frame, ctx)
    if ctx.key ~= "EUI_MovementAlert" then return frame end
    local pool = ns.MA_Slots
    return type(pool) == "table" and pool[1] or nil
end
local MA_NAV = Nav(P_MOVE, "MOVEMENT COOLDOWN ALERT", "Display Mode")
local MA_BAR_NAV = Nav(P_MOVE, "MOVEMENT COOLDOWN ALERT", "Bar Texture")
local function MAPart(id, label, mode, get, nav)
    return {
        id = "qol.move." .. id, label = label, element = { "EUI_MovementAlert", "qol.moveSlot" },
        detached = true,
        find = function(frame, ctx)
            if MAMode() ~= mode then return nil end
            local s = MASlot(frame, ctx)
            if not s or not s:IsShown() then return nil end
            return get(s)
        end,
        nav = nav or MA_NAV,
    }
end
local function Sub(a, b)
    return function(s)
        local t = rawget(s, a)
        return type(t) == "table" and rawget(t, b) or nil
    end
end

-------------------------------------------------------------------------------
--  The rest of the extras
-------------------------------------------------------------------------------

-- Time Spiral / Gateway Shard: each frame's one text.
local function OwnText(frame) return OwnRegion(frame, "FontString") end

local LOOT_WINDOWS = Nav(P_SHIFT, "LOOT WINDOWS", "Move Loot Windows in Unlock Mode")
local BG_FRAMES = Nav(P_SHIFT, "BATTLEGROUND FRAMES", "Move Battleground Frames in Unlock Mode")

CTE.Register(FOLDER, {
    links = {
        { key = "EUI_FPS", nav = FPS_NAV },
        { key = "EUI_SecondaryStats", nav = Nav(P_QOL, "EXTRAS", "Secondary Stat Display") },
        { key = "EUI_TargetDistance", nav = Nav(P_QOL, "EXTRAS", "Target Distance (Range) Text") },
        -- The shared anchor draws nothing: its lines are the items.
        { key = "EUI_CombatAlert", nav = Nav(P_QOL) },
        { key = "EUI_GroupDeathAlert", nav = Nav(P_QOL, "ALERTS", "Announce Group Deaths") },
        { key = "EUI_BattleRes", nav = Nav(P_QOL, "BATTLE RES", "Enable BattleRes Icon") },
        { key = "EUI_Bloodlust", nav = Nav(P_QOL, "BLOODLUST TRACKER", "Enable Bloodlust Icon") },
        -- An empty box the rising texts start from: never offered.
        { key = "EUI_SelfCombatText", nav = Nav(P_QOL) },
        { key = "ECL_GCD", nav = Nav(P_CURSOR, "GLOBAL COOLDOWN", "Enable GCD Circle") },
        { key = "ECL_Cast", nav = Nav(P_CURSOR, "CAST BAR", "Enable Cast Bar Circle") },
        { key = "EUI_LootRolls", nav = Nav(P_LOOT, "LOOT ROLLS", "Enable Loot Roll Frame") },
        { key = "EUI_WaypointArrow", nav = Nav(P_QOL, "WAYPOINTS", "Waypoint Arrow") },
        { key = "EUI_MovementAlert", nav = MA_NAV },
        { key = "EUI_TimeSpiralAlert", nav = Nav(P_MOVE, "EXTRA TRACKING", "Enable Time Spiral Tracker") },
        { key = "EUI_GatewayShardAlert", nav = Nav(P_MOVE, "EXTRA TRACKING", "Enable Gateway Shard Alert") },
        { prefix = "EUI_RaidTools_", nav = Nav(P_RAID, "GENERAL", "Show as") },
        { key = "EUI_BonusRoll", nav = LOOT_WINDOWS },
        { key = "EUI_GroupLoot", nav = LOOT_WINDOWS },
        { key = "EUI_AlertToasts", nav = LOOT_WINDOWS },
        { key = "EUI_CaptureBars", nav = BG_FRAMES },
        { key = "EUI_FlagCarriers", nav = BG_FRAMES },
        { key = "EUI_TopBarEventText", nav = Nav(P_SHIFT, "BLIZZARD TOP BAR EVENT TEXT", "Move Top Bar Event Text in Unlock Mode") },
    },
    elements = {
        -- The alert lines: a box around each text, a holder (the text is the item).
        { id = "qol.alertLine", label = "Alerts", frames = AlertFrames, holder = true,
          nav = Nav(P_QOL, "ALERTS", "Combat Alert") },
        { id = "qol.lootRow", label = "Loot Rolls", frames = RollRows,
          nav = Nav(P_LOOT, "LOOT ROLLS", "Enable Loot Roll Frame") },
        { id = "qol.moveSlot", label = "Movement Alerts", frames = MASlots, nav = MA_NAV },
    },
    parts = {
        -- FPS Counter
        { id = "qol.fps", label = "FPS Counter", element = "EUI_FPS", find = Field("_text"),
          nav = FPS_NAV },
        { id = "qol.fpsWorld", label = "Show World MS", element = "EUI_FPS", find = Field("_textWorld"),
          nav = FPS_NAV },
        { id = "qol.fpsLocal", label = "Show Local MS", element = "EUI_FPS", find = Field("_textLocal"),
          nav = FPS_NAV },
        { id = "qol.fpsWorldLabel", label = "Hide Local/World Label", element = "EUI_FPS", find = Field("_lblWorld"),
          nav = FPS_NAV },
        { id = "qol.fpsLocalLabel", label = "Hide Local/World Label", element = "EUI_FPS", find = Field("_lblLocal"),
          nav = FPS_NAV },
        { id = "qol.fpsDivWorld", label = "Divider", element = "EUI_FPS", find = Field("_divWorld"), nav = FPS_NAV },
        { id = "qol.fpsDivLocal", label = "Divider", element = "EUI_FPS", find = Field("_divLocal"), nav = FPS_NAV },

        -- Alerts, the group death alert, the target distance text
        AlertPart("talent"), AlertPart("legacy"), AlertPart("combat"), AlertPart("potion"),
        { id = "qol.groupDeath", label = "Announce Group Deaths", element = "EUI_GroupDeathAlert",
          find = Field("_text"), nav = Nav(P_QOL, "ALERTS", "Announce Group Deaths") },
        { id = "qol.targetDistance", label = "Target Distance (Range) Text", element = "EUI_TargetDistance",
          find = Field("_text"), nav = Nav(P_QOL, "EXTRAS", "Target Distance (Range) Text") },

        -- Battle Res: the icon, its duration and count, or the one text line
        -- of the Text display style.
        { id = "qol.brezIcon", label = "Icon Size", element = "EUI_BattleRes",
          find = function(frame)
              if BRTextMode() then return nil end
              return OwnRegion(frame, "Texture", "ARTWORK")
          end,
          nav = Nav(P_QOL, "BATTLE RES", "Icon Size") },
        { id = "qol.brezDuration", label = "Duration Size", element = "EUI_BattleRes",
          find = function(frame) return Anchored(frame, "CENTER", 1) end,
          nav = Nav(P_QOL, "BATTLE RES", "Duration Size") },
        { id = "qol.brezCount", label = "Count Size", element = "EUI_BattleRes",
          find = function(frame) return Anchored(frame, "BOTTOMRIGHT", 1) end,
          nav = Nav(P_QOL, "BATTLE RES", "Count Size") },
        { id = "qol.brezText", label = "Display Style", element = "EUI_BattleRes",
          find = function(frame)
              if not BRTextMode() then return nil end
              return OwnRegion(frame, "FontString")
          end,
          nav = Nav(P_QOL, "BATTLE RES", "Display Style") },

        -- Bloodlust: the icon (the 40 s buff over the debuff while it runs),
        -- the duration (the buff's while it runs) and the Ready text.
        { id = "qol.lustIcon", label = "Icon Size", element = "EUI_Bloodlust", find = LustIcon,
          nav = Nav(P_QOL, "BLOODLUST TRACKER", "Icon Size") },
        { id = "qol.lustDuration", label = "Duration Size", element = "EUI_Bloodlust",
          find = function(frame) return LustBuffText(frame) or Anchored(frame, "CENTER", 1) end,
          nav = Nav(P_QOL, "BLOODLUST TRACKER", "Duration Size") },
        { id = "qol.lustReady", label = "Ready Size", element = "EUI_Bloodlust",
          find = function(frame) return Anchored(frame, "CENTER", 2) end,
          nav = Nav(P_QOL, "BLOODLUST TRACKER", "Show Icon with Ready Text") },

        -- Loot Rolls, per row
        RollPart("icon", "Icon Size", Nav(P_LOOT, "LAYOUT", "Icon Size"), RowField("iconTex")),
        RollPart("ilvl", "Show Item Level", Nav(P_LOOT, "LAYOUT", "Icon Size"), RowField("ilvl")),
        RollPart("name", "Text Size", Nav(P_LOOT, "LAYOUT", "Text Size"), RowField("name")),
        RollPart("bop", "Show BoP", Nav(P_LOOT, "DISPLAY", "Show BoP"), BindOf(true)),
        RollPart("boe", "Show BoE", Nav(P_LOOT, "DISPLAY", "Show BoE"), BindOf(false)),
        RollPart("bar", "Bar Texture", Nav(P_LOOT, "DISPLAY", "Bar Texture"), RowField("bar")),
        RollPart("timer", "Timer Position", Nav(P_LOOT, "DISPLAY", "Timer Position"), RowField("timer")),
        RollPart("result", "Show Winner", Nav(P_LOOT, "ROLL RESULTS", "Show Winner"), RowField("result")),
        RollPart("countNeed", "Show Roll Counts", COUNTS_NAV, CountOf("need")),
        RollPart("countGreed", "Show Roll Counts", COUNTS_NAV, CountOf("greed")),
        RollPart("countTransmog", "Show Roll Counts", COUNTS_NAV, CountOf("transmog")),
        RollPart("countPass", "Show Roll Counts", COUNTS_NAV, CountOf("pass")),

        -- Movement Alerts, per slot and display mode
        MAPart("text", "Display Mode", "text", RowField("text")),
        MAPart("textTime", "Display Mode", "text", RowField("cdNumText")),
        MAPart("icon", "Icon Size", "icon", RowField("icon")),
        MAPart("iconTime", "Text Size", "icon", Sub("icon", "timeText")),
        MAPart("bar", "Bar Texture", "bar", RowField("bar"), MA_BAR_NAV),
        MAPart("barIcon", "Show Icon on Bar", "bar", Sub("bar", "icon"), MA_BAR_NAV),
        MAPart("barText", "Show Duration Text", "bar", Sub("bar", "text"), MA_BAR_NAV),
        { id = "qol.timeSpiral", label = "Enable Time Spiral Tracker", element = "EUI_TimeSpiralAlert", find = OwnText,
          nav = Nav(P_MOVE, "EXTRA TRACKING", "Enable Time Spiral Tracker") },
        { id = "qol.gateway", label = "Enable Gateway Shard Alert", element = "EUI_GatewayShardAlert", find = OwnText,
          nav = Nav(P_MOVE, "EXTRA TRACKING", "Enable Gateway Shard Alert") },
    },
})
