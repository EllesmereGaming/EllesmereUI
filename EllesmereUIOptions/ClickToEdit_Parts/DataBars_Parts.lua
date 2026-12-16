if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/DataBars_Parts.lua
--  Click to Edit Anything: the parts of Data Bars (the engine:
--  EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is built at
--  load; every function in it runs while the mode is on.
--
--  The UI Builder's close-up of a bar, piece for piece. Every link picks the
--  piece's own bar on the DataBars page (its bar selector) first:
--    the bar (Unlock Mode's EDB_<id>)  BAR SETTINGS, Background Style;
--    a block's content                  Content Position ("Clock: Content
--                                       Position"): its section, Content Scale
--                                       (its element, named after the block
--                                       type, only holds the parts); the
--                                       Micro Menu's: Menu Elements;
--    a block's text                     Text Position (Text Align; the Micro
--                                       Menu's Enable Text);
--    a block's icon                     Icon, its Show Icon toggle; the
--                                       clock's Mail Alert and Resting Icon
--                                       theirs;
--    a block's slot                     an element named after its block type,
--                                       Block Background, only while that
--                                       tint is drawn (a slot with none draws
--                                       nothing).
--  A block's section is named by its type, as the page builds it: two blocks
--  of one type on one bar share the first one's section (known).
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIDataBars"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local ns = EllesmereUI._ModuleNS[FOLDER]
local type, rawget, select, tonumber = type, rawget, select, tonumber
local upper = string.upper

local PAGE = "DataBars"

-- The block types and their labels (the module's BLOCK_TYPES, which names
-- each block's settings section).
local TYPES = {
    { "clock", "Clock" }, { "fps", "FPS" }, { "ms", "Latency" }, { "location", "Location" },
    { "coords", "Coordinates" }, { "gold", "Gold" }, { "bags", "Bags" }, { "durability", "Durability" },
    { "combat", "Combat Status" }, { "xprep", "XP / Reputation Bar" }, { "dualspec", "Dual Spec" }, { "role", "Group Role" },
    { "spec", "Spec & Loot Spec" }, { "profession", "Professions" },
    { "profession2", "Secondary Professions" }, { "travel", "Travel Cooldowns" },
    { "micromenu", "Micro Menu" }, { "currency", "Currency" }, { "crests", "Crests" },
    { "ilvl", "Item Level" }, { "greatvault", "Great Vault" }, { "mplussummary", "M+ Summary" },
    { "timeplayed", "Time Played" }, { "audio", "Audio" }, { "ldb", "Broker Plugin" },
    { "supplies", "Class Resources" }, { "lootmethod", "Loot Method" }, { "spacer", "Spacer" },
}
-- Blocks that paint no text (their Text Position moves nothing).
local NO_TEXT = { audio = true, spacer = true }
-- The icon a Show Icon toggle turns on and off: { key, on while unset, row }.
local ICON_TOGGLE = {
    audio = { "showIcon", true, "Show Icon" }, profession = { "showIcon", true, "Show Icon" },
    profession2 = { "showIcon", true, "Show Icon" }, spec = { "showIcon", true, "Show Icon" },
    supplies = { "showIcon", true, "Show Icon" }, location = { "showIcon", true, "Show Icon" },
    coords = { "showIcon", true, "Show Icon" }, bags = { "showIcon", true, "Show Icon" },
    lootmethod = { "showIcon", true, "Show Icon" },
    durability = { "showIcon", false, "Show Icon" }, ms = { "showIcon", false, "Show Icon" },
    gold = { "showIcons", false, "Show Icon" }, currency = { "showIcon", false, "Show Icon" },
    crests = { "showIcons", true, "Show Icons" }, dualspec = { "showIcon", true, "Show Icon" },
    ldb = { "showIcon", true, "Show Icon" }, role = { "showIcon", true, "Show Icon" },
}

-------------------------------------------------------------------------------
--  The shown blocks, by type (one scan per gather: every frames() of one
--  gather runs in the same frame)
-------------------------------------------------------------------------------
local CONTENT, BG, NC, NB = {}, {}, {}, {}
for i = 1, #TYPES do
    CONTENT[TYPES[i][1]] = {}
    BG[TYPES[i][1]] = {}
end
local scanAt
local function Trim(list, n) for i = #list, n + 1, -1 do list[i] = nil end end
local function Scan()
    local now = GetTime()
    if scanAt == now then return end
    scanAt = now
    local nc, nb = NC, NB
    for i = 1, #TYPES do
        nc[TYPES[i][1]], nb[TYPES[i][1]] = 0, 0
    end
    local live = ns._live
    local p = ns.GetProfile and ns.GetProfile()
    local bars = p and p.bars
    if type(live) == "table" and type(bars) == "table" then
        for bi = 1, #bars do
            local cfg = bars[bi]
            local rec = type(cfg) == "table" and live[cfg.id]
            if rec and rec.enabled and type(rec.slots) == "table" and type(cfg.blocks) == "table" then
                for ki = 1, #cfg.blocks do
                    local b = cfg.blocks[ki]
                    local t = type(b) == "table" and b.type
                    local cl = t and CONTENT[t]
                    local slot = cl and rec.slots[b.id]
                    if slot then
                        -- A spacer's content draws nothing: only its tint.
                        local content = rawget(slot, "_edbContent")
                        if content and t ~= "spacer" then
                            local n = (nc[t] or 0) + 1
                            nc[t] = n
                            cl[n] = content
                        end
                        local bg = rawget(slot, "_edbBg")
                        if b.bg and bg and bg:IsShown() then
                            local n = (nb[t] or 0) + 1
                            nb[t] = n
                            BG[t][n] = slot
                        end
                    end
                end
            end
        end
    end
    for i = 1, #TYPES do
        local t = TYPES[i][1]
        Trim(CONTENT[t], nc[t] or 0)
        Trim(BG[t], nb[t] or 0)
    end
end

-- The block a slot or its content stands for: its settings and its bar's.
local function BlockOf(frame)
    local live = ns._live
    local p = ns.GetProfile and ns.GetProfile()
    local bars = p and p.bars
    if type(live) ~= "table" or type(bars) ~= "table" or type(frame) ~= "table" then return nil end
    for bi = 1, #bars do
        local cfg = bars[bi]
        local rec = type(cfg) == "table" and live[cfg.id]
        if rec and type(rec.slots) == "table" and type(cfg.blocks) == "table" then
            for ki = 1, #cfg.blocks do
                local b = cfg.blocks[ki]
                local slot = type(b) == "table" and rec.slots[b.id]
                if slot and (slot == frame or rawget(slot, "_edbContent") == frame) then
                    return b, cfg
                end
            end
        end
    end
    return nil
end

-- The DataBars page's bar selection: one closure per bar id, made once.
local SELECT_BAR = {}
local function SelectBar(barId)
    local fn = SELECT_BAR[barId]
    if not fn then
        fn = function()
            local p = ns.GetProfile and ns.GetProfile()
            if p then p.selectedBarId = barId end
        end
        SELECT_BAR[barId] = fn
    end
    return fn
end

local LABEL_OF = {}
for i = 1, #TYPES do LABEL_OF[TYPES[i][1]] = TYPES[i][2] end

-- A block's own section (the page names it by its type, translated and in
-- capitals, as it builds it) at one of its rows, its bar selected.
local function BlockNav(row)
    return function(ctx)
        local b, cfg = BlockOf(ctx.frame)
        if not b then return nil end
        local r = type(row) == "function" and row(b) or row
        if not r then return nil end
        local label = LABEL_OF[b.type] or b.type
        return FOLDER, PAGE, upper(EUI.L(label)), r, SelectBar(cfg.id)
    end
end

-- The block's text: the first font string of its content tree that carries
-- the module's text offset (Blocks/Shared.lua, AttachTextOffset).
local function WrappedText(...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and rawget(r, "_edbTxo") and r:GetObjectType() == "FontString" then return r end
    end
    return nil
end
-- The block's icon: the first texture its icon painter (K.SetBlockIcon) dressed.
local function BlockIconTex(...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and rawget(r, "_edbIconTex") ~= nil and r:IsShown() then return r end
    end
    return nil
end
local function AtlasTex(atlas, ...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and r:GetObjectType() == "Texture" and r.GetAtlas and r:GetAtlas() == atlas then return r end
    end
    return nil
end
-- The content's own regions, then each direct child's (one level).
local function InContent(content, pick, a)
    local r = pick(a, content:GetRegions())
    if r then return r end
    for i = 1, select("#", content:GetChildren()) do
        local k = select(i, content:GetChildren())
        if type(k) == "table" then
            r = pick(a, k:GetRegions())
            if r then return r end
        end
    end
    return nil
end
local function PickText(_, ...) return WrappedText(...) end
local function PickIcon(_, ...) return BlockIconTex(...) end
local function FindText(content) return InContent(content, PickText) end
local function FindIcon(content) return InContent(content, PickIcon) end
local function FindAtlas(content, atlas) return InContent(content, AtlasTex, atlas) end

local elements, parts = {}, {}
local function Self(frame) return frame end
-- A block's content opens Content Scale; the Micro Menu's (its buttons) opens
-- Menu Elements, which buttons it shows, and is named after that row.
local CONTENT_ROW = { micromenu = "Menu Elements" }
for i = 1, #TYPES do
    local t, label = TYPES[i][1], TYPES[i][2]
    local cid, bid = "edb.content." .. t, "edb.bg." .. t
    if t ~= "spacer" then
        local row = CONTENT_ROW[t] or "Content Scale"
        elements[#elements + 1] = { id = cid, label = label,
            frames = function() Scan(); return CONTENT[t] end, nav = BlockNav(row),
            holder = true }
        parts[#parts + 1] = { id = cid .. ".position", label = CONTENT_ROW[t] or "Content Position", element = cid,
            find = Self, nav = BlockNav(row) }
        if not NO_TEXT[t] then
            parts[#parts + 1] = { id = cid .. ".text", label = "Text Position", element = cid,
                find = FindText, nav = BlockNav(t == "micromenu" and "Enable Text" or "Text Align") }
        end
        if ICON_TOGGLE[t] then
            parts[#parts + 1] = { id = cid .. ".icon", label = "Icon", element = cid,
                find = FindIcon, nav = BlockNav(ICON_TOGGLE[t][3]) }
        end
        if t == "clock" then
            parts[#parts + 1] = { id = cid .. ".mail", label = "Mail Alert", element = cid,
                find = function(frame) return FindAtlas(frame, "Crosshair_mail_64") end,
                nav = BlockNav("Mail Alert") }
            parts[#parts + 1] = { id = cid .. ".rest", label = "Resting Icon", element = cid,
                find = function(frame) return FindAtlas(frame, "UI-HUD-UnitFrame-Player-Rest-Flipbook") end,
                nav = BlockNav("Resting Icon") }
        end
    end
    elements[#elements + 1] = { id = bid, label = label,
        frames = function() Scan(); return BG[t] end, nav = BlockNav("Block Background") }
end

-- The bar itself (Unlock Mode's EDB_<id>): its bar selected, Background Style.
local function BarNav(ctx)
    local id = type(ctx.key) == "string" and tonumber(ctx.key:sub(5))
    if not id then return nil end
    return FOLDER, PAGE, "BAR SETTINGS", "Background Style", SelectBar(id)
end

CTE.Register(FOLDER, {
    elements = elements,
    parts = parts,
    links = {
        { prefix = "EDB_", nav = BarNav },
    },
})
