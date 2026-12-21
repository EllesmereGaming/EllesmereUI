if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Window.lua: the per-window state object and the current-window switch (ns.InWindow).
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local BP, SetWindow = I.BP, I.SetWindow
local CreateFrame, pcall, error, type, pairs = CreateFrame, pcall, error, type, pairs
local InCombatLockdown = InCombatLockdown

local W
I.OnSetWindow(function(v) W = v end)

local Windows = {}
ns.Windows = Windows

local Window = {}
Window.__index = Window

function Window:Cfg(key)
    local cfg = self.spec.cfg
    if cfg then return cfg(key) end
    return BP()[key]
end

function Window:SetCfg(key, v)
    local set = self.spec.setCfg
    if set then set(key, v) else BP()[key] = v end
end

function ns.AnyWindowCfg(key)
    for _, win in pairs(Windows) do
        local v = win:Cfg(key)
        if v then return v end
    end
end

local function NewPool(t, k)
    local v = {}
    rawset(t, k, v)
    return v
end
local POOLS_MT = { __index = NewPool }

local function StateKey(win, name)
    local key = win.spec.stateKeys[name]
    if not key then error("window " .. tostring(win.key) .. " has no state " .. tostring(name), 3) end
    return key
end
function Window:State(name)
    return BP()[StateKey(self, name)]
end
function Window:SetState(name, v)
    BP()[StateKey(self, name)] = v
end
-- spec.columnsFrom (the bank follows the bags) until resized; under Auto-Size a resize lasts until the window closes
function Window:Columns()
    local from = self.spec.columnsFrom
    if from and self:FollowsAutoColumns() then return self.autoColumns or from() or self.defaultColumns end
    return self:State("columns") or (from and from()) or self.defaultColumns
end
function Window:FollowsAutoColumns()
    return self.spec.columnsFrom ~= nil and self:Cfg("bagAutoSize") == true and self:Cfg("bagDisplayMode") ~= "list"
end
-- The grip-set height, else spec.heightFrom's (the bank follows the bags); nil keeps the normal height
function Window:Height()
    local from = self.spec.heightFrom
    return self:State("height") or (from and from())
end
-- The frame at its saved spot, or the window's default spot
function Window:ApplySpot()
    local f, pos, d = self.frame, self:State("position"), self.spec.defaultPoint
    f:ClearAllPoints()
    if pos then f:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
    else f:SetPoint(d[1], UIParent, d[2], d[3], d[4]) end
end

function ns.NewWindow(spec)
    local win = setmetatable({
        key = spec.key, source = spec.source, spec = spec,
        sel = 0, group = nil, gearCatSet = nil,
        itemPanelOpen = false,
        paintedPanelOpen = false, -- the item-panel state the painted layout was built with
        slotSize = I.SLOT_SIZE, spacing = I.SPACING,
        defaultColumns = spec.defaultColumns or 12, fixedHeight = spec.fixedHeight or 650,
        pools = setmetatable({}, POOLS_MT),
    }, Window)
    local frame = spec.frameName and _G[spec.frameName]
    if type(frame) == "table" then
        win.frame = frame
        frame._win = win
    end
    Windows[spec.key] = win
    return win
end

-- Appends the failing code's stack once; a nested InWindow rethrows the message it already traced
local traced
local function Trace(e)
    if e == traced or type(e) ~= "string" or not debugstack then return e end
    traced = e .. "\n" .. debugstack(2)
    return traced
end
local function Restore(prev, ok, ...)
    SetWindow(prev)
    if not ok then error((...), 0) end
    return ...
end
function ns.InWindow(win, fn, ...)
    if win == W then return fn(...) end
    local prev = W
    SetWindow(win)
    return Restore(prev, xpcall(fn, Trace, ...))
end
local InWindow = ns.InWindow

-- frame:method(...) on each window that has it, the bags first
local ORDER = { "bags", "bank" }
function ns.EachWindowFrame(method, ...)
    for _, key in ipairs(ORDER) do
        local f = Windows[key] and Windows[key].frame
        if f and f[method] then f[method](f, ...) end
    end
end

local function WinOf(obj)
    while type(obj) == "table" do
        local win = obj._win
        if win then return win end
        obj = obj.GetParent and obj:GetParent()
    end
    return Windows.bags
end

local scriptCache = setmetatable({}, { __mode = "kv" })
function ns.WinScript(fn)
    if not fn then return nil end
    local h = scriptCache[fn]
    if h then return h end
    h = function(self, ...)
        local win = WinOf(self)
        if win == W then return fn(self, ...) end
        return InWindow(win, fn, self, ...)
    end
    scriptCache[fn] = h
    return h
end

function ns.WinLater(fn)
    if not fn then return nil end
    local win = W
    return function(...) return InWindow(win, fn, ...) end
end

local function HidePool(pool)
    for _, b in pairs(pool) do b:GetParent():Hide() end
end

-- An offline source lays out plain display buttons: pools.slots and pools.rows switch to the display set.
local function UsePools(win, live)
    local pools = win.pools
    local secure, display = pools.secure, pools.display
    if not secure.slots then secure.slots, secure.rows = pools.slots, pools.rows end
    if not display.slots then display.slots, display.rows = {}, {} end
    HidePool(pools.slots)
    HidePool(pools.rows)
    local set = live and secure or display
    pools.slots, pools.rows = set.slots, set.rows
    if win.frame then win.frame._slotPinLevel = nil end
    if win == W then SetWindow(win) end
end

function Window:SetSource(source)
    if source:Live() and not self.source:Live() and InCombatLockdown() then
        self.pendingSource = source
        ns.CombatQueue.Defer("bags_" .. self.key .. "_live", function()
            local s = self.pendingSource
            if s then self:SetSource(s) end
        end)
        return
    end
    self.pendingSource = nil
    local wasLive = self.source:Live()
    if self.spec.setSource then self.spec.setSource(self, source) else self.source = source end
    local live = self.source:Live()
    if live ~= wasLive then UsePools(self, live) end
    if ns.Hold then ns.Hold.Release(self.key) end
    local f = self.frame
    if f and f._bagsBtn then f:SyncHeaderIcons() end
    if f and f:IsVisible() then
        if f._scrollFrame then f._scrollFrame:SetVerticalScroll(0) end
        f:RefreshInventory()
    end
end

-- Every function field the bags frame holds now becomes a method of both frames, each run in its own window.
function ns.ShareWindowMethods(bags, other)
    local bf, of = bags.frame, other.frame
    for k, fn in pairs(bf) do
        if type(fn) == "function" then
            bf[k] = function(...) return InWindow(bags, fn, ...) end
            of[k] = function(...) return InWindow(other, fn, ...) end
        end
    end
end

function ns.CreateFrame(...)
    local f = CreateFrame(...)
    f._win = W
    return f
end

I.broken = false
