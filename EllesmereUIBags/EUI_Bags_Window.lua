if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Window.lua: the per-window state object and the current-window switch (ns.InWindow).
local ns = select(2, ...)
local I = ns._bagsInternals
if not I or I.broken then return end
I.broken = true

local BP, SetWindow = I.BP, I.SetWindow
local CreateFrame, pcall, error, type = CreateFrame, pcall, error, type

local W
I.windowSetters[#I.windowSetters + 1] = function(v) W = v end

local Windows = {}
ns.Windows = Windows

local Window = {}
Window.__index = Window

function Window:Cfg(key)
    return BP()[key]
end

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

function ns.NewWindow(spec)
    local win = setmetatable({
        key = spec.key, source = spec.source, spec = spec,
        sel = 0, group = nil, gearCatSet = nil,
        itemPanelOpen = false,
        paintedPanelOpen = false, -- the item-panel state the painted layout was built with
        slotSize = I.SLOT_SIZE, spacing = I.SPACING,
        pools = { slots = {}, rows = {}, headers = {} },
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

function ns.CreateFrame(...)
    local f = CreateFrame(...)
    f._win = W
    return f
end

I.broken = false
