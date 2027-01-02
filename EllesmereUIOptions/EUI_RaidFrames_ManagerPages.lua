if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_RaidFrames_ManagerPages.lua
-- 12.1 redesigned manager options: the Debuff Manager page (sidebar of
-- tiles with the undeletable Base Icons tile first) plus the Buff Manager v2
-- Filter Editor and Assigned Filters section the Buff Manager page splices in.
--
-- All settings written here are new additive keys (dmDebuff table); the
-- legacy mode/preset keys are never written.

local ns = EllesmereUI._ModuleNS["EllesmereUIRaidFrames"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page
local EllesmereUI = _G.EllesmereUI

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host (the kept Debuff Manager root, the kept Filter Editor and every frame
-- they hand out) are reset and dressed again by the next render instead of
-- made anew; elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame
local PoolKept = EllesmereUI._Pool.Kept
local PoolOwned = EllesmereUI._Pool.Owned

local floor = math.floor
local max = math.max


local POS_VALUES = { topleft = "Top Left", top = "Top", topright = "Top Right", left = "Left",
    center = "Center", right = "Right", bottomleft = "Bottom Left", bottom = "Bottom", bottomright = "Bottom Right" }
local POS_ORDER = EllesmereUI.POSITION_GRID_ORDER
local GROW_VALUES = EllesmereUI.GROW_DIR_VALUES_FULL
local GROW_ORDER = EllesmereUI.GROW_DIR_ORDER_FULL

local CAT_VALUES = { boss = "Boss", role = "Boss Role", priority = "Important",
    cc = "Crowd Control", raid = "Raid", raidcombat = "Raid In Combat", dispel = "Dispellable",
    nonplayer = "Non-Player" }
local CAT_ORDER = { "nonplayer", "priority", "boss", "role", "cc", "raid", "raidcombat", "dispel" }
-- The Less Common Filters, named in indicator subtitles after the main ones.
local LESS_CAT_VALUES = { castbyme = "Cast By You", magic = "Magic", curse = "Curse", poison = "Poison",
    disease = "Disease", bleed = "Bleed", canapply = "Can Apply Aura" }
local LESS_CAT_ORDER = { "castbyme", "magic", "curse", "poison", "disease", "bleed", "canapply" }

local TYPE_NAMES = { icons = "Icon", glow = "Frame Glow", square = "Square",
    healthcolor = "Health Bar Color", bar = "Duration Bar" }
-- Grid types above the divider, frame effects below (BM dropdown parity).
local TYPE_ORDER = { "icons", "square", "---", "glow", "healthcolor", "bar" }

-- 5-state aura tooltip mode stored on the legacy hide-tooltips keys:
-- true/nil = hidden, false = shown, "cursor" = shown at the cursor,
-- "combat" = shown but hidden during combat, "modifier" = shown only while
-- the Use Modifier cog's key is held.
local TIP_VALUES = { hidden = "Hidden", shown = "Shown",
    cursor = "Shown At Cursor", modifier = "Shown on Modifier",
    combat = "Hidden In Combat" }
local TIP_ORDER = { "hidden", "shown", "cursor", "modifier", "combat" }
local function TipModeKey(v)
    if v == false then return "shown" end
    if v == "cursor" or v == "combat" or v == "modifier" then return v end
    return "hidden"
end
local function TipModeStore(k)
    if k == "shown" then return false end
    if k == "hidden" then return true end
    return k
end

-- Page-local selection: "base" or a tile id. Reset when the page rebuilds
-- with a vanished selection.
local dmSel = "base"
-- Add New popup's picked indicator type (session-sticky like the BM's).
local dmSelType = "icons"
-- Editing-spec bucket: "allspecs" (the legacy tile list), a group bucket
-- key, or a concrete "spec<ID>". Session-sticky like dmSel.
local dmSpecSel = "allspecs"
-- Inherited-tile selection ({ group, id }); wins over dmSel while set.
local dmInhSel = nil

-- Selects the Base Icons tile, for a link that opens the base debuffs' rows
-- (Click to Edit Anything's debuff icons, RaidFrames_Parts.lua); the spec
-- bucket stays as the player left it.
function ns.RFO_DmSelectBase()
    dmSel, dmInhSel = "base", nil
end

local function L(s) return EllesmereUI.L(s) or s end

-- An aura border's Border Style pick, through the border's suffix writer
-- set(k, v) (k = "Texture", "Color", ...: the base debuffs' debuffBorder<k>,
-- a Debuff Manager tile's border<k>, a Buff Manager indicator's indBorder<k>):
-- the style, its offsets and shifts cleared, the style's color, its default
-- size and the exact size cleared. The Border Style rows below and the
-- Appearance look controls (EUI_Appearance_Adapters_Frames.lua) both call it.
-- Nothing here repaints.
function ns.RFO_PickAuraBorderStyle(set, v)
    local color = EllesmereUI.GetBorderStyleSelectDefaults(v)
    set("Texture", v)
    set("TextureOffset", nil); set("TextureOffsetY", nil)
    set("TextureShiftX", nil); set("TextureShiftY", nil)
    set("Color", color)
    local size = EllesmereUI.GetBorderDefaultSize("unitframes", v)
    if size then set("Size", size) end
    set("SizePx", false)
end

-- The managers share the unit-frame aura border controls and size/offset helpers.
function ns.RFO_AuraBorderSettings(parent, y, W, get, set, apply, disabled, dispel)
    local function Val(k, fallback)
        local v = get(k); if v ~= nil then return v end; return fallback
    end
    local values, order = EllesmereUI.GetBorderTextureDropdown()
    local row, h = W:DualRow(parent, y,
        { type="dropdown", text="Border Style", values=values, order=order, undoAfter=apply,
          disabled=disabled, disabledTooltip="Hide Icons", requireState="disabled",
          getValue=function() return Val("Texture", "solid") end,
          setValue=function(v)
              ns.RFO_PickAuraBorderStyle(set, v)
              apply(); EllesmereUI:RefreshPage(true)
          end },
        EllesmereUI.BorderPxSliderCfg({ trackWidth=120,
          disabled=disabled, disabledTooltip="Hide Icons", requireState="disabled",
          getStep=function() return Val("Size", 1) end,
          setStep=function(v) set("Size", v) end,
          getTex=function() return Val("Texture", "solid") end,
          getPx=function() return get("SizePx") end,
          setPx=function(v) set("SizePx", v) end, apply=apply })); y = y - h
    local tex = Val("Texture", "solid")
    EllesmereUI.BuildInlineCog(row._rightRegion, EllesmereUI.AuraRadiusCogCfg(tex,
        function() return Val("CornerRadius", 0) end,
        function(v) set("CornerRadius", v); apply() end, disabled, "Hide Icons"))
    local colorGet = function()
        local c = Val("Color", {})
        return c.r or 0, c.g or 0, c.b or 0, c.a or 1
    end
    local colorSet = function(r, g, b, a) set("Color", { r=r, g=g, b=b, a=a }); apply() end
    EllesmereUI.PrebuildSwatchCapture(row._rightRegion, colorGet, colorSet, true)
    if not EllesmereUI._prebuilding then
        local rgn = row._rightRegion
        local swatch, refresh = EllesmereUI.BuildColorSwatch(rgn, row:GetFrameLevel() + 3,
            colorGet,
            colorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        EllesmereUI.RegisterWidgetRefresh(refresh)
    end
    -- The search indexes the cog on every style; Compare's pass counts what the page shows.
    if (EllesmereUI._prebuilding and not EllesmereUI._comparePrebuild) or (tex ~= "solid" and tex ~= "") then
        local rows = {}
        for i, axis in ipairs({ "X", "Y" }) do
            rows[#rows + 1] = { type="slider", label="Shift " .. axis, min=-10, max=10, step=1,
                get=function()
                    local v = get("TextureShift" .. axis); if v ~= nil then return v end
                    local _, _, sx, sy = EllesmereUI.GetBorderDefaults("unitframes", Val("Texture", "solid"), Val("Size", 1))
                    return i == 1 and sx or sy
                end,
                set=function(v) set("TextureShift" .. axis, v); apply() end }
        end
        local offX, offY = EllesmereUI.BorderOffsetCogRows({ addonKey="unitframes",
            getTex=function() return Val("Texture", "solid") end,
            getStep=function() return Val("Size", 1) end,
            getSizeKey=function() return Val("Size", 1) end,
            getPx=function() return get("SizePx") end,
            getX=function() return get("TextureOffset") end,
            setX=function(v) set("TextureOffset", v) end,
            getY=function() return get("TextureOffsetY") end,
            setY=function(v) set("TextureOffsetY", v) end, apply=apply })
        rows[#rows + 1] = offX
        rows[#rows + 1] = offY
        if dispel then
            -- Rounded icons (a Corner Radius on a style that rounds) draw the
            -- rounded ring instead, so it greys there.
            rows[#rows + 1] = { type="toggle", label="Textured Dispel Ring",
                disabled=function()
                    return (tonumber(Val("CornerRadius", 0)) or 0) > 0 and EllesmereUI.RoundedStyleOK(Val("Texture", "solid"))
                end,
                disabledTooltip="This option requires a Corner Radius of 0. Rounded icons draw a rounded dispel ring.",
                get=function() return Val("DispelTextured", false) end,
                set=function(v) set("DispelTextured", v); apply() end }
        end
        EllesmereUI.BuildInlineCog(row._leftRegion, { title="Border Options", rows=rows,
            disabled=disabled, disabledTooltip="Hide Icons", requireState="disabled" })
    end
    return y
end

-- Stable random preview swipe seeds (fraction remaining, 0.2-0.9), keyed by preview
-- slot index -- generated once and reused so refreshes never reshuffle the frozen swipe
-- positions (same pattern as the Buff Manager preview's own seeds).
local pvCDSeeds = {}
local function GetPvCDSeed(i)
    local v = pvCDSeeds[i]
    if not v then v = 0.2 + math.random() * 0.7; pvCDSeeds[i] = v end
    return v
end

local function DmReload(done)
    if ns.ReloadFrames and not done then ns.ReloadFrames() end
    -- Live preview parity with the BM page: every setting change re-renders
    -- the page's preview band immediately.
    if ns.DMP_RefreshPreview then ns.DMP_RefreshPreview() end
end
local function DmApply()
    if not (ns.RF_HoldReload and ns.RF_HoldReload(DmReload)) then DmReload() end
end

-- Undo: a Debuff Manager sidebar action (add, delete, copy, toggle, rename)
-- is one step over the Raid Frames profile; undo and redo re-apply. The id
-- counter stays out (ids are never reused). DmStep(label, tag, fn) returns
-- fn wrapped in that step.
local DmStep = EllesmereUI._UndoAction(function() return ns._dmRoot end,
    function() return ns.db and ns.db.profile end, DmApply, { nextTileId = true })

-- Frame Glow tile: the shared glow descriptor over the tile's own keys (always
-- on, no None). The tile editor and the options preview (GO.Spec) share it.
local function TileGlowDesc(t, onChange)
    return {
        host = "engine", noNone = true, excludes = EllesmereUI.Glows.RECT_EXCLUDES,
        -- The half next to Filters is too narrow for the color swatches.
        colorInCog = true,
        caps = { mode = true, params = true, bg = true },
        defaultColor = { r = 1, g = 0.78, b = 0.38 },
        onChange = onChange,
        get = function(f)
            if f == "style" then return t.glowType or 1
            elseif f == "mode" then return t.glowColorMode or "default"
            -- The tile keeps its color under t.color, the rest under glow*.
            elseif f == "color" then local c = t.color; if c then return c.r, c.g, c.b end
            end
            return EllesmereUI.GlowOptions.FlatGet(t, "glow", f)
        end,
        set = function(f, a, b2, c2)
            if f == "style" then t.glowType = a
            elseif f == "mode" then t.glowColorMode = a
            elseif f == "color" then t.color = { r = a, g = b2, b = c2 }
            elseif f == "bg" then t.glowBackground = a and true or nil
            else EllesmereUI.GlowOptions.FlatSet(t, "glow", f, a, b2, c2)
            end
        end,
    }
end

local function DmProfile()
    return ns.db and ns.db.profile
end

local function DmTable()
    local p = DmProfile()
    if not p then return nil end
    local dm = p.dmDebuff
    if not dm then dm = {}; p.dmDebuff = dm end
    return dm
end

-------------------------------------------------------------------------------
-- DEBUFF MANAGER page
-------------------------------------------------------------------------------

local function TileSubtitle(t)
    -- Every tile type routes via the catch-all flavor plus the checked filter set;
    -- Match All joins the filters the way they combine.
    local names = {}
    if t.all == true then names[#names + 1] = L("All Debuffs") end
    if t.hasDuration == true then names[#names + 1] = L("Has Duration") end
    local cats = {}
    if t.claim then
        for _, cat in ipairs(CAT_ORDER) do
            if t.claim[cat] then cats[#cats + 1] = L(CAT_VALUES[cat]) end
        end
        for _, cat in ipairs(LESS_CAT_ORDER) do
            if t.claim[cat] then cats[#cats + 1] = L(LESS_CAT_VALUES[cat]) end
        end
    end
    if #names == 0 and #cats == 0 then return L("No filters routed") end
    if #cats > 0 then
        names[#names + 1] = table.concat(cats, ns.DM_TileMatchOn(t) and " & " or ", ")
    end
    return table.concat(names, ", ")
end

-- An indicator's display name, as its sidebar row titles it.
local function TileName(t)
    return t.name or L(TYPE_NAMES[t.type] or t.type)
end

-- The category a Filters row edits: the two dispel rows and the two
-- Non-Player rows are flavors of one category each.
local function RowCat(k)
    if k == "dispel_you" or k == "dispel_typed" then return "dispel" end
    if k == "anyplayer" then return "nonplayer" end
    return k
end

-- EFFECTS section (base + grid tile panes): each effect is one DualRow --
-- left = the filters it applies to (checkbox dropdown), right = the effect
-- control. First effect: Icon Glow, a 1:1 copy of the BM display-level
-- Icon Glow control (style dropdown + class/custom inline swatches).
-- fxOwner = the PERSISTED table carrying .fxGlow (the dm table for the
-- base pane, the tile table for grid tiles).
local TILE_FILTER_ITEMS = {
    { key = "nonplayer", label = "Non-Player Auras",
      tooltip = "Debuffs not from players or their pets, like most PvE debuffs." },
    { key = "priority", label = "Important",
      tooltip = "Debuffs Blizzard marks as priority." },
    { key = "cc", label = "Crowd Control" },
    { key = "boss", label = "Boss Debuffs" },
    { key = "role", label = "Boss Role Debuffs",
      tooltip = "Debuffs Blizzard marks as relevant to your role." },
    { key = "raid", label = "Raid",
      tooltip = "Blizzard's curated raid-frame debuff set." },
    { key = "raidcombat", label = "Raid In Combat",
      tooltip = "The stricter in-combat subset of the raid set." },
    { key = "dispel_you", label = "Dispellable By You" },
    { key = "dispel_typed", label = "Dispels",
      tooltip = "Any debuff with a dispel type, even if you cannot remove it." },
}
-- Single-lane filter checkbox dropdown for per-filter ICON EFFECTS blocks
-- (`claim` is the effect entry's claim-shaped target set). The two dispel
-- entries are mutually exclusive and steer dm.dispelMode. Tile dropdowns use
-- the full two-lane build below instead.
-- Compare Profiles: claimFn() -> the entry's set in the profile that shows.
local function BuildFilterCBDropdown(rgn, claim, dm, claimFn)
    local PP = EllesmereUI.PP or EllesmereUI.PanelPP
    if rgn._control then rgn._control:Hide() end
    local function On(c, d, k)
        if k == "dispel_you" then
            return (c.dispel and true or false) and d.dispelMode ~= "typed"
        elseif k == "dispel_typed" then
            return (c.dispel and true or false) and d.dispelMode == "typed"
        end
        return c[k] and true or false
    end
    if claimFn and EllesmereUI.CompareCheckItems then
        EllesmereUI.CompareCheckItems(rgn, "Filters", TILE_FILTER_ITEMS, function(k)
            return On(claimFn() or {}, DmTable() or {}, k)
        end)
    end
    local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
        rgn, 190, rgn:GetFrameLevel() + 2,
        TILE_FILTER_ITEMS,
        function(k) return On(claim, dm, k) end,
        function(k, v)
            if k == "dispel_you" or k == "dispel_typed" then
                if v then
                    claim.dispel = true
                    dm.dispelMode = (k == "dispel_typed") and "typed" or "you"
                else
                    claim.dispel = false
                end
                DmApply()
                return
            end
            claim[k] = v and true or false
            DmApply()
        end,
        nil, 12, nil, nil, nil, { undoDeep = true, undoAfter = function() DmApply() end })
    EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
    -- the summary follows a write from outside the menu (undo, a Compare import)
    if type(cbDDRefresh) == "function" then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
    rgn._control = cbDD
    rgn._lastInline = nil
end
-- Tile filter dropdown: full two-lane parity with the base Filters dropdown
-- (user directive 2026-08-16) plus All Debuffs and the Has Duration
-- AND-modifier. Checked claims also steer ROUTING (a claimed category renders
-- in the tile instead of the base grid), so the show lane stays live even
-- while All Debuffs is checked -- no lane locks here.
local TILE_CA_ALL = "__caAll"
local TILE_CA_DUR = "__caDur"
local TILE_LANE_ITEMS = {
    { key = TILE_CA_ALL, label = "All Debuffs",
      tooltip = "Shows every debuff. Use the Hide lane to exclude some." },
    { key = TILE_CA_DUR, label = "Has Duration",
      tooltip = "Skips permanent debuffs that have no duration." },
    { isHeader = true, label = "Show", rightLabel = "Hide" },
    { key = "nonplayer", label = "Non-Player Auras", dual = true,
      tooltip = "Debuffs not from players or their pets, like most PvE debuffs." },
    { key = "priority", label = "Important", dual = true,
      tooltip = "Debuffs Blizzard marks as priority." },
    { key = "cc", label = "Crowd Control", dual = true },
    { key = "boss", label = "Boss Debuffs", dual = true },
    { key = "role", label = "Boss Role Debuffs", dual = true,
      tooltip = "Debuffs Blizzard marks as relevant to your role." },
    { key = "raid", label = "Raid", dual = true,
      tooltip = "Blizzard's curated raid-frame debuff set." },
    { key = "raidcombat", label = "Raid In Combat", dual = true,
      tooltip = "The stricter in-combat subset of the raid set." },
    { key = "dispel_you", label = "Dispellable By You", dual = true },
    { key = "dispel_typed", label = "Dispels", dual = true,
      tooltip = "Any debuff with a dispel type, even if you cannot remove it." },
    { isHeader = true, label = "Less Common Filters" },
    { key = "castbyme", label = "Cast By You", dual = true },
    { key = "anyplayer", label = "From Any Player", dual = true,
      tooltip = "The opposite of Non-Player Auras; checking one clears the other." },
    { key = "magic", label = "Magic", dual = true },
    { key = "curse", label = "Curse", dual = true },
    { key = "poison", label = "Poison", dual = true },
    { key = "disease", label = "Disease", dual = true },
    { key = "bleed", label = "Bleed", dual = true },
    { key = "canapply", label = "Can Apply Aura", dual = true,
      tooltip = "Debuffs your class can apply." },
}
-- Two-lane filter write (base grid and tiles): the show lane lives in
-- `show`, the hide lane in `owner.neg`, and the dispel / nonplayer flavors
-- are global (dm). Checking one lane clears the other.
local function DmSetLane(show, owner, dm, k, v, neg)
    local cat, modeKey, mode = k, nil, nil
    if k == "dispel_you" or k == "dispel_typed" then
        cat, modeKey, mode = "dispel", "dispelMode", (k == "dispel_typed") and "typed" or "you"
    elseif k == "nonplayer" or k == "anyplayer" then
        cat, modeKey, mode = "nonplayer", "nonplayerMode", (k == "anyplayer") and "any" or nil
    end
    if neg and v then
        owner.neg = owner.neg or {}
        owner.neg[cat] = true
        show[cat] = nil
    else
        if not neg then show[cat] = v and true or nil end
        if (neg or v) and owner.neg then
            owner.neg[cat] = nil
            if not next(owner.neg) then owner.neg = nil end
        end
    end
    if v and modeKey then dm[modeKey] = mode end
end
-- Match Mode rows (a radio pair over t.match, nil = Match Any = the union),
-- locked while the tile's All Debuffs shows everything, spliced in after Has
-- Duration like the Base Icons dropdown's.
local TILE_MATCH_ANY = "__tMatchAny"
local TILE_MATCH_ALL = "__tMatchAll"
local function TileLaneItems(t)
    local function Locked() return t.all == true end
    local lockTip = EllesmereUI.L("Uncheck All Debuffs to choose how the Show filters combine.")
    local items = {}
    for i = 1, #TILE_LANE_ITEMS do
        local it = TILE_LANE_ITEMS[i]
        items[#items + 1] = it
        if it.key == TILE_CA_DUR then
            items[#items + 1] = { isHeader = true, label = "Match Mode" }
            items[#items + 1] = { key = TILE_MATCH_ANY, label = EllesmereUI.L("Match Any Filter"), isModifier = true,
                lockedFn = Locked, lockedTooltip = lockTip,
                tooltip = EllesmereUI.L("Shows debuffs matching any checked Show filter.") }
            items[#items + 1] = { key = TILE_MATCH_ALL, label = EllesmereUI.L("Match All Filters"), isModifier = true,
                lockedFn = Locked, lockedTooltip = lockTip,
                tooltip = EllesmereUI.L("Shows only debuffs matching every checked Show filter.") }
        end
    end
    return items
end
-- Owner hints on an indicator's Filters rows: each debuff shows in one place,
-- so a category an indicator before this one already shows renders only
-- there -- its row here dims and names that indicator, and All Debuffs does
-- the same while an earlier indicator hosts the catch-all. Match All
-- indicators and frame effects take no hints (claims never stop them). Read
-- once per page build (an edit elsewhere rebuilds the page); hinted rows are
-- copies, never the shared TILE_LANE_ITEMS rows.
local function WithOwnerHints(items, t)
    if t.type ~= "icons" and t.type ~= "square" then return items end
    local claims, claimsAll, pos = ns.DM_ClaimOwners(dmSpecSel)
    local mine = pos[t]
    if not mine then return items end
    local function Earlier(owner)
        if owner and pos[owner] < mine then return owner end
    end
    local out = {}
    for i = 1, #items do
        local it = items[i]
        local owner
        if it.dual then
            owner = Earlier(claims[RowCat(it.key)])
        elseif it.key == TILE_CA_ALL then
            owner = Earlier(claimsAll)
        end
        if owner then
            local row = CopyTable(it)
            if it.key == TILE_CA_ALL then
                row.dimFn = function() return true end
            else
                row.dimFn = function() return not ns.DM_TileMatchOn(t) end
            end
            row.dimTooltip = EllesmereUI.Lf("Shown by %1$s, which comes first.", TileName(owner))
            out[#out + 1] = row
        else
            out[#out + 1] = it
        end
    end
    return out
end
-- tileFn() -> the same tile in the profile that shows (Compare Profiles).
local function BuildTileFiltersDD(rgn, t, dm, tileFn)
    local PP = EllesmereUI.PP or EllesmereUI.PanelPP
    if rgn._control then rgn._control:Hide() end
    if not t.claim then t.claim = {} end
    local claim = t.claim
    EllesmereUI.CompareRebind(function()
        t = (tileFn and tileFn()) or t; claim = t.claim or {}; dm = DmTable() or dm
    end)
    local function NegHas(cat) return t.neg ~= nil and t.neg[cat] == true end
    local warnClosed
    local items = WithOwnerHints(TileLaneItems(t), t)
    local function FilterGet(k, neg)
        if k == TILE_MATCH_ALL then return t.match == "all" end
        if k == TILE_MATCH_ANY then return t.match ~= "all" end
        if k == TILE_CA_ALL then return t.all == true end
        if k == TILE_CA_DUR then return t.hasDuration == true end
        if k == "dispel_you" then
            if neg then return NegHas("dispel") and dm.dispelMode ~= "typed" end
            return (claim.dispel and true or false) and dm.dispelMode ~= "typed"
        elseif k == "dispel_typed" then
            if neg then return NegHas("dispel") and dm.dispelMode == "typed" end
            return (claim.dispel and true or false) and dm.dispelMode == "typed"
        end
        -- Two flavors of ONE nonplayer category (global dm.nonplayerMode).
        if k == "nonplayer" or k == "anyplayer" then
            if ((dm.nonplayerMode == "any") ~= (k == "anyplayer")) then return false end
            if neg then return NegHas("nonplayer") end
            return claim.nonplayer and true or false
        end
        if neg then return NegHas(k) end
        return claim[k] and true or false
    end
    EllesmereUI.CompareCheckItems(rgn, "Filters", items, FilterGet)
    local cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
        rgn, 190, rgn:GetFrameLevel() + 2,
        items, FilterGet,
        function(k, v, neg)
            if k == TILE_MATCH_ANY or k == TILE_MATCH_ALL then
                -- Radio pair: the clicked row wins whatever its checked state.
                t.match = (k == TILE_MATCH_ALL) and "all" or nil
                DmApply()
                EllesmereUI:RefreshPage()
                return
            end
            if k == TILE_CA_ALL or k == TILE_CA_DUR then
                -- Independent bits: All Debuffs = catch-all, Has Duration =
                -- AND-modifier (combinable with All or any claims).
                if k == TILE_CA_ALL then
                    t.all = v and true or nil
                else
                    t.hasDuration = v and true or nil
                end
                DmApply()
                EllesmereUI:RefreshPage()
                return
            end
            -- The dispel and nonplayer flavors are shared with the base grid.
            DmSetLane(claim, t, dm, k, v, neg)
            DmApply()
            -- Non-force: re-evaluates the base dropdown's empty-selection
            -- warning (tile claims count as grid content) without closing
            -- the menu.
            EllesmereUI:RefreshPage()
        end,
        nil, 12, nil, nil, function()
            if warnClosed then warnClosed() end
        end,
        -- The summary joins picks the way they combine (Base Icons parity).
        { undoDeep = true, undoAfter = function() DmApply() end, separatorFn = function()
            return ns.DM_TileMatchOn(t) and " & " or ", "
        end })
    EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
    rgn._control = cbDD
    rgn._lastInline = nil
    if cbRefresh then EllesmereUI.RegisterWidgetRefresh(cbRefresh) end
    -- Match All picks that can never match together show nothing here (the
    -- runtime's own test); an ordinary empty tile keeps its quiet subtitle.
    warnClosed = EllesmereUI.AttachEmptyFilterWarn(rgn, cbDD,
        EllesmereUI.L("These filters can never match together."),
        function() return not ns.DM_TileMatchEmpty(t) end)
end
-- ownerFn() -> fxOwner in the profile that shows (Compare Profiles).
local function BuildFxEffects(frame, sy, fxOwner, ownerFn)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PP or EllesmereUI.PanelPP
    if not (W and PP) then return sy end
    local hh
    local MEDIA_MP = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"

    -- One-time heal: the first Effects build stored a single fxGlow config.
    if fxOwner.fxGlow then
        local fg = fxOwner.fxGlow
        fxOwner.fxList = fxOwner.fxList or {}
        fxOwner.fxList[#fxOwner.fxList + 1] = {
            filters = fg.filters or {},
            glowType = fg.type, glowClassColor = fg.classColor,
            glowR = fg.r, glowG = fg.g, glowB = fg.b,
        }
        fxOwner.fxGlow = nil
    end
    local list = fxOwner.fxList or {}

    local GO = EllesmereUI.GlowOptions

    -- Compare Profiles: entries bind by index; one the shown profile lacks
    -- reads as unset, and Hold to Peek keeps A's extra ones (struck).
    local function FxAt(i)
        local o = ownerFn and ownerFn()
        return o and o.fxList and o.fxList[i]
    end
    local CIA = EllesmereUI.CompareInA
    local aList = CIA and CIA(function() local o = ownerFn and ownerFn(); return o and o.fxList end)
    local n = math.max(#list, type(aList) == "table" and #aList or 0)
    local inPeek = CIA and CIA(function() return true end)

    -- One "ICON EFFECTS" section block per list entry.
    for bi = 1, n do
        local e = list[bi]
        local kept = not e
        if kept then e = aList[bi] end
        if not e.filters then e.filters = {} end
        local rowFrom = EllesmereUI.CompareRowMark and EllesmereUI.CompareRowMark(frame)
        if ownerFn and EllesmereUI.CompareRebind then
            EllesmereUI.CompareRebind(function() local x = FxAt(bi); if x then e = x end end)
        end

        local hdrRgn
        hdrRgn, hh = W:SectionHeader(frame, "ICON EFFECTS", sy); sy = sy - hh
        -- Remove X right after the section title text (none on a hidden
        -- build's absorber row)
        if hdrRgn and not EllesmereUI._prebuilding and not inPeek then
            local del = CreateFrame("Button", nil, hdrRgn)
            del:SetSize(14, 14)
            if hdrRgn._label then
                del:SetPoint("LEFT", hdrRgn._label, "RIGHT", 8, 0)
            else
                del:SetPoint("BOTTOMRIGHT", hdrRgn, "BOTTOMRIGHT", 0, 6)
            end
            del:SetFrameLevel(hdrRgn:GetFrameLevel() + 2)
            del:SetAlpha(0.5)
            local dx = del:CreateTexture(nil, "OVERLAY")
            dx:SetAllPoints()
            if dx.SetSnapToPixelGrid then dx:SetSnapToPixelGrid(false); dx:SetTexelSnappingBias(0) end
            dx:SetTexture(MEDIA_MP .. "eui-close.png")
            del:SetScript("OnEnter", function(self)
                self:SetAlpha(0.9)
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Delete"))
            end)
            del:SetScript("OnLeave", function(self)
                self:SetAlpha(0.5)
                EllesmereUI.HideWidgetTooltip()
            end)
            local blockIdx = bi
            del:SetScript("OnClick", DmStep("Delete", EllesmereUI.Lf("Icon Effects %1$d", bi), function()
                table.remove(list, blockIdx)
                DmApply()
                EllesmereUI:RefreshPage(true)
            end))
        end

        -- Row 1: Filters | Icon Glow (shared glow controls)
        local glowDesc = GO.PrefixSite(function() return e end, "glow", "engine", DmApply)
        -- The half next to Filters is too narrow for the color swatches.
        glowDesc.colorInCog = true
        local row
        row, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Filters",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end,
              setValue = function() end },
            GO.DropdownSpec(glowDesc, "Icon Glow")); sy = sy - hh
        do
            -- The SAME filter dropdown as Assigned Debuffs / tile panes
            -- (shared items incl. the split dispel entries + tooltips).
            if not e.filters then e.filters = {} end
            BuildFilterCBDropdown(row._leftRegion, e.filters, DmTable() or {},
                ownerFn and function() return e.filters end)
        end
        GO.AttachInline(row._rightRegion, glowDesc)

        -- Row 2: Border (+ swatch, the DISPLAY-section Border style) | Size
        -- (icon size for the matched filters; 0 = the grid's own size).
        local bRow
        bRow, hh = W:DualRow(frame, sy,
            { type = "slider", text = "Border", min = 0, max = 4, step = 1, trackWidth = 120,
              getValue = function() return e.borderSize or 0 end,
              setValue = function(v) e.borderSize = v; DmApply() end },
            { type = "slider", text = "Size", min = 0, max = 80, step = 1, trackWidth = 120,
              getValue = function() return e.size or 0 end,
              setValue = function(v)
                  e.size = (v and v > 0) and v or nil
                  DmApply()
              end }); sy = sy - hh
        do
            local rgn = bRow._leftRegion
            local swatch = EllesmereUI.BuildColorSwatch(rgn, bRow:GetFrameLevel() + 3,
                function()
                    local c = e.borderColor or { r = 0, g = 0, b = 0 }
                    return c.r or 0, c.g or 0, c.b or 0, 1
                end,
                function(r, g, b)
                    e.borderColor = { r = r, g = g, b = b }
                    DmApply()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
        end
        if rowFrom and ownerFn and EllesmereUI.CompareGateRows then
            EllesmereUI.CompareGateRows(frame, rowFrom, function() return FxAt(bi) ~= nil end)
        end
    end

    -- "Add Icon Effects Per-Filter" accent text link (centered); an entry
    -- only the other profile has counts on a slot around it (Compare
    -- Profiles; clear of the override marks at the row's right edge).
    do
        -- A hidden build only counts the slot's entries: no link, a bare table.
        local addBtn
        if not EllesmereUI._prebuilding then
            local ar, ag, ab = 1, 0.82, 0.30
            if EllesmereUI.GetAccentColor then ar, ag, ab = EllesmereUI.GetAccentColor() end
            addBtn = CreateFrame("Button", nil, frame)
            addBtn:SetHeight(22)
            addBtn:SetPoint("TOP", frame, "TOP", 0, sy - 17)
            addBtn:SetFrameLevel(frame:GetFrameLevel() + 2)
            local lbl = addBtn:CreateFontString(nil, "OVERLAY")
            local fp = (EllesmereUI.GetFontPath("options")) or "Fonts\\FRIZQT__.TTF"
            lbl:SetFont(fp, 16, "")
            lbl:SetPoint("CENTER", addBtn, "CENTER", 0, 0)
            lbl:SetText(EllesmereUI.L("Add Icon Effects Per-Filter"))
            lbl:SetTextColor(ar, ag, ab)
            lbl:SetAlpha(0.9)
            addBtn:SetWidth(lbl:GetStringWidth() + 8)
            addBtn:SetScript("OnEnter", function() lbl:SetAlpha(1) end)
            addBtn:SetScript("OnLeave", function() lbl:SetAlpha(0.9) end)
            addBtn:SetScript("OnClick", DmStep("Add Icon Effects Per-Filter", false, function()
                if not fxOwner.fxList then fxOwner.fxList = {} end
                fxOwner.fxList[#fxOwner.fxList + 1] = { filters = {} }
                EllesmereUI:RefreshPage(true)
            end))
        end
        if ownerFn and EllesmereUI.CompareItems then
            local slot = {}
            if addBtn then
                slot = CreateFrame("Frame", nil, frame)
                slot:SetPoint("TOPLEFT", addBtn, "TOPLEFT", -36, 9)
                slot:SetPoint("BOTTOMRIGHT", addBtn, "BOTTOMRIGHT", 36, -9)
            end
            EllesmereUI.CompareItems(slot, "Add Icon Effects Per-Filter", function()
                local o, out = ownerFn(), {}
                local l = o and o.fxList or {}
                for i = n + 1, #l do
                    out[#out + 1] = { key = i, text = EllesmereUI.Lf("Icon Effects %1$d", i), value = l[i] }
                end
                return out
            end, function(i, e)
                -- an import appends the other profile's entry; undo removes it
                local o = ownerFn()
                if not o then return end
                o.fxList = o.fxList or {}
                if e then
                    if i == #o.fxList + 1 then o.fxList[i] = e end
                elseif o.fxList[i] then table.remove(o.fxList, i) end
                if ns.ReloadFrames then ns.ReloadFrames() end
            end, function(i)
                -- entries keep their number: the ones before it come first
                local o = ownerFn()
                if i > #(o and o.fxList or {}) + 1 then return "Import the entries before it first" end
            end)
        end
        sy = sy - 17 - 22 - 8
    end
    return sy
end

-- Shared tile Filters checkbox dropdown (grid AND effect tiles): identical
-- items/behavior to the Base Icons pane's Base Filters dropdown, writing the tile's
-- t.claim set (the dispel flavors also steer the global mode). Auto-default growth for
-- a just-picked anchor (BM parity): icons flow INTO the frame from the anchored edge;
-- the user can still override the growth afterwards.
local function DmDefaultGrow(pos)
    if pos == "right" or pos == "topright" or pos == "bottomright" then return "LEFT" end
    if pos == "left" or pos == "topleft" or pos == "bottomleft" then return "RIGHT" end
    if pos == "top" then return "DOWN" end
    if pos == "bottom" then return "UP" end
    return "CENTER"
end

-- Detail builders (left pane). Each builds W rows on `frame` and manages
-- its own vertical cursor.
local function BuildBaseDetailDM(frame, fontPath)
    local W = EllesmereUI.Widgets
    local p = DmProfile()
    local dm = DmTable()
    if not (W and p and dm) then return 0 end
    -- Compare Profiles: the getters below read the other profile while it shows.
    EllesmereUI.CompareRebind(function() p = DmProfile() or p; dm = DmTable() or dm end)
    frame._showRowDivider = true
    local sy, hh = 0, 0
    -- A local _: the global _ would hold the last row, and through it the page.
    local _

    _, hh = W:SectionHeader(frame, "ASSIGNED DEBUFFS", sy); sy = sy - hh

    -- Unified Filters dropdown (Player Aura Bars parity): pinned "All Debuffs" row
    -- above a Show/Hide caption row, then TWO-LANE category rows -- ONE control,
    -- live in both modes. The left checkbox SHOWS a category (dm[cat], add mode;
    -- dimmed while All Debuffs is on), the right red box HIDES it (dm.neg[cat],
    -- subtracting in both modes -- see BuildRecords). Lanes are mutually exclusive
    -- per category and persist across mode flips.
    local safRow
    safRow, hh = W:DualRow(frame, sy,
        { type = "dropdown", text = "Filters",
          values = { __placeholder = "..." }, order = { "__placeholder" },
          getValue = function() return "__placeholder" end,
          setValue = function() end },
        EllesmereUI.MaxDurationDropdown(
            function() return dm.maxDurSec end,
            function(v) dm.maxDurSec = v end,
            DmApply)); sy = sy - hh
    do
        local PPl = EllesmereUI.PP or EllesmereUI.PanelPP
        local rgn = safRow._leftRegion
        if rgn._control then rgn._control:Hide() end
        local DM_ALL_KEY = "__all"
        local DM_DUR_KEY = "__hasDuration"
        local DM_HIDE_EXH = "__hideExhaustion"
        local DM_MATCH_ANY = "__matchAny"
        local DM_MATCH_ALL = "__matchAll"
        local function AllOn() return dm.all ~= false end
        local matchLockTip = EllesmereUI.L("Uncheck All Debuffs to choose how the Show filters combine.")
        local FILTER_ITEMS = {
            { key = DM_ALL_KEY, label = "All Debuffs",
              tooltip = "Shows every debuff. Use the Hide lane to exclude some." },
            { key = DM_DUR_KEY, label = "Has Duration",
              tooltip = "Skips permanent debuffs that have no duration." },
            -- Hide Exhaustion: a view over the profile's hideLustDebuff (on by
            -- default), which every raid and party debuff display reads. Kept out
            -- of the summary, so the default reads as before.
            { key = DM_HIDE_EXH, label = "Hide Exhaustion",
              tooltip = "Hides Bloodlust lockout debuffs like Sated.",
              excludeFromSummaryFn = function() return true end },
            -- Match Mode: modifier rows (out of the summary and the count), a
            -- radio pair over dm.match (nil = Match Any = the union). Locked
            -- while All Debuffs shows everything; the setting is kept.
            { isHeader = true, label = "Match Mode" },
            { key = DM_MATCH_ANY, label = EllesmereUI.L("Match Any Filter"), isModifier = true,
              lockedFn = AllOn, lockedTooltip = matchLockTip,
              tooltip = EllesmereUI.L("Shows debuffs matching any checked Show filter.") },
            { key = DM_MATCH_ALL, label = EllesmereUI.L("Match All Filters"), isModifier = true,
              lockedFn = AllOn, lockedTooltip = matchLockTip,
              tooltip = EllesmereUI.L("Shows only debuffs matching every checked Show filter.") },
            { isHeader = true, label = "Show", rightLabel = "Hide" },
            { key = "nonplayer", label = "Non-Player Auras", dual = true, showLockedFn = AllOn,
              tooltip = "Debuffs not from players or their pets, like most PvE debuffs." },
            { key = "priority", label = "Important", dual = true, showLockedFn = AllOn,
              tooltip = "Debuffs Blizzard marks as priority." },
            { key = "cc", label = "Crowd Control", dual = true, showLockedFn = AllOn,
              tooltip = "These lead the row and carry the CC glow." },
            { key = "boss", label = "Boss Debuffs", dual = true, showLockedFn = AllOn },
            { key = "role", label = "Boss Role Debuffs", dual = true, showLockedFn = AllOn,
              tooltip = "Debuffs Blizzard marks as relevant to your role." },
            { key = "raid", label = "Raid", dual = true, showLockedFn = AllOn,
              tooltip = "Blizzard's curated raid-frame debuff set." },
            { key = "raidcombat", label = "Raid In Combat", dual = true, showLockedFn = AllOn,
              tooltip = "The stricter in-combat subset of the raid set." },
            -- Two flavors of ONE dispel category (mutually exclusive across rows
            -- AND lanes -- either lane's check flips the mode, the widget
            -- refreshes both rows):
            { key = "dispel_you", label = "Dispellable By You", dual = true, showLockedFn = AllOn },
            { key = "dispel_typed", label = "Dispels", dual = true, showLockedFn = AllOn,
              tooltip = "Any debuff with a dispel type, even if you cannot remove it." },
            -- Less common filters: same two-lane rows, engine-evaluated like the
            -- rest. From Any Player is the other flavor of Non-Player Auras.
            { isHeader = true, label = "Less Common Filters" },
            { key = "castbyme", label = "Cast By You", dual = true, showLockedFn = AllOn },
            { key = "anyplayer", label = "From Any Player", dual = true, showLockedFn = AllOn,
              tooltip = "The opposite of Non-Player Auras; checking one clears the other." },
            { key = "magic", label = "Magic", dual = true, showLockedFn = AllOn },
            { key = "curse", label = "Curse", dual = true, showLockedFn = AllOn },
            { key = "poison", label = "Poison", dual = true, showLockedFn = AllOn },
            { key = "disease", label = "Disease", dual = true, showLockedFn = AllOn },
            { key = "bleed", label = "Bleed", dual = true, showLockedFn = AllOn },
            { key = "canapply", label = "Can Apply Aura", dual = true, showLockedFn = AllOn,
              tooltip = "Debuffs your class can apply." },
        }
        -- Hovering a dimmed Show box explains the dim (the lane is inert
        -- while All Debuffs already shows everything). Has Duration is an
        -- AND-modifier, not a mode: it never locks the lane.
        do
            local lockedTip = L("All Debuffs is selected, so every debuff already shows. Use the red Hide box to exclude these instead.")
            for i = 1, #FILTER_ITEMS do
                if FILTER_ITEMS[i].dual then
                    FILTER_ITEMS[i].showLockedTooltip = lockedTip
                end
            end
        end
        -- Each debuff shows in one place: a category an indicator shows is
        -- never shown here, so its row dims and names that indicator. Read
        -- once per page build (an edit on an indicator rebuilds the page).
        do
            local claims = ns.DM_ClaimOwners(dmSpecSel)
            for i = 1, #FILTER_ITEMS do
                local it = FILTER_ITEMS[i]
                local owner = it.dual and claims[RowCat(it.key)]
                if owner then
                    it.dimFn = function() return true end
                    it.dimTooltip = EllesmereUI.Lf("Shown by %1$s instead.", TileName(owner))
                end
            end
        end
        local function NegHas(cat)
            return dm.neg ~= nil and dm.neg[cat] == true
        end
        -- One of the grid's content sources (with All Debuffs and enabled
        -- claiming tiles -- see DmHasContent).
        local function AnyShowCat()
            return dm.boss == true or dm.role == true or dm.priority == true
                or dm.cc == true or dm.raid == true or dm.raidcombat == true
                or dm.dispel == true or dm.nonplayer == true
                or dm.castbyme == true or dm.magic == true or dm.curse == true
                or dm.poison == true or dm.disease == true or dm.bleed == true
                or dm.canapply == true
        end
        -- Empty selections are LEGAL here (user directive 2026-08-16, the
        -- same reversal PAB got): any content source can be unchecked,
        -- including the last one, and EllesmereUI.AttachEmptyFilterWarn owns
        -- the loud feedback (red dropdown border + persistent bubble +
        -- close-pulse) while the grid displays nothing. Enabled tiles with
        -- claimed categories still render those categories under an empty
        -- base selection (EffectiveState forces eff[cat] on for claims and
        -- fx routing), so a claims-only grid displays debuffs and must not
        -- warn -- the same rule that keeps fx-forced PAB bars silent.
        -- Match All picks that can never match build nothing, so they count
        -- as an empty base (the runtime's own test, ns.DM_MatchEmpty).
        local warnClosed
        local function DmHasContent()
            if AllOn() then return true end
            if AnyShowCat() then
                if not (ns.DM_MatchEmpty and ns.DM_MatchEmpty(dm)) then return true end
            elseif dm.hasDuration == true then
                return true
            end
            local tiles = ns.DM_ActiveTiles and ns.DM_ActiveTiles()
            if tiles then
                for i = 1, #tiles do
                    local t = tiles[i]
                    if t.enabled then
                        if t.all == true then return true end
                        -- A Match All indicator whose picks can never match shows nothing.
                        if not ns.DM_TileMatchEmpty(t) then
                            if t.hasDuration == true then return true end
                            if t.claim then
                                for _, on in pairs(t.claim) do
                                    if on then return true end
                                end
                            end
                        end
                    end
                end
            end
            return false
        end
        local function FilterGet(k, neg)
            if k == DM_ALL_KEY then return AllOn() end
            if k == DM_DUR_KEY then return dm.hasDuration == true end
            if k == DM_HIDE_EXH then return p.hideLustDebuff ~= false end
            if k == DM_MATCH_ALL then return dm.match == "all" end
            if k == DM_MATCH_ANY then return dm.match ~= "all" end
            if k == "dispel_you" then
                if neg then return NegHas("dispel") and dm.dispelMode ~= "typed" end
                return dm.dispel == true and dm.dispelMode ~= "typed"
            elseif k == "dispel_typed" then
                if neg then return NegHas("dispel") and dm.dispelMode == "typed" end
                return dm.dispel == true and dm.dispelMode == "typed"
            end
            -- Two flavors of ONE nonplayer category (dm.nonplayerMode).
            if k == "nonplayer" or k == "anyplayer" then
                if ((dm.nonplayerMode == "any") ~= (k == "anyplayer")) then return false end
                if neg then return NegHas("nonplayer") end
                return dm.nonplayer == true
            end
            if neg then return NegHas(k) end
            return dm[k] == true
        end
        EllesmereUI.CompareCheckItems(rgn, "Filters", FILTER_ITEMS, FilterGet)
        local cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 190, rgn:GetFrameLevel() + 2,
            FILTER_ITEMS, FilterGet,
            function(k, v, neg)
                if k == DM_ALL_KEY then
                    -- Lanes persist across mode flips (the hide lane subtracts in
                    -- both modes; the show lane goes dormant while All is on).
                    dm.all = v and true or false
                    DmApply()
                    EllesmereUI:RefreshPage()
                    return
                end
                if k == DM_DUR_KEY then
                    -- AND-modifier: combines with All Debuffs or any show-lane
                    -- selection; checked alone it acts as the timed catch-all.
                    dm.hasDuration = v or nil
                    DmApply()
                    EllesmereUI:RefreshPage()
                    return
                end
                if k == DM_HIDE_EXH then
                    p.hideLustDebuff = v and true or false
                    DmApply()
                    EllesmereUI:RefreshPage()
                    return
                end
                if k == DM_MATCH_ANY or k == DM_MATCH_ALL then
                    -- Radio pair: the clicked row wins whatever its checked
                    -- state (re-clicking the active row keeps it).
                    dm.match = (k == DM_MATCH_ALL) and "all" or nil
                    DmApply()
                    EllesmereUI:RefreshPage()
                    return
                end
                DmSetLane(dm, dm, dm, k, v, neg)
                DmApply()
                -- Non-force: re-evaluates the empty-selection warning (and
                -- any other widget refreshers) without closing the menu.
                EllesmereUI:RefreshPage()
            end,
            nil, 12, nil, nil, function()
                if warnClosed then warnClosed() end
            end,
            -- The summary joins picks the way they combine; Match Any (and
            -- the locked state under All Debuffs) keeps the plain list.
            { undoDeep = true, undoAfter = function() DmApply() end, separatorFn = function()
                return (dm.match == "all" and not AllOn()) and " & " or ", "
            end })
        EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        if cbRefresh then EllesmereUI.RegisterWidgetRefresh(cbRefresh) end
        warnClosed = EllesmereUI.AttachEmptyFilterWarn(rgn, cbDD,
            L("You are displaying NO debuffs at all."), DmHasContent)
    end

    _, hh = W:SectionHeader(frame, "CORE", sy); sy = sy - hh

    -- Row: Size (+ Icon Zoom cog) | Max Debuffs
    local sizeRow
    sizeRow, hh = W:DualRow(frame, sy,
        { type = "slider", text = "Size", min = 10, max = 80, step = 1, trackWidth = 120,
          getValue = function() return p.debuffSize or 18 end,
          setValue = function(v) p.debuffSize = v; DmApply() end },
        { type = "slider", text = "Max Debuffs", min = 1, max = 10, step = 1, trackWidth = 120,
          getValue = function() return p.debuffCap or 3 end,
          setValue = function(v) p.debuffCap = v; DmApply() end }); sy = sy - hh
    do
        local rgn = sizeRow._leftRegion
        -- Cropped Icons (debuffIconCrop, off) and its Adjust Crop
        -- (debuffIconCropPercent, unset = 10): the icons go shorter than wide,
        -- only their top and bottom cut (ns.RFC_IconH, ns.RFC_IconCropCoords).
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Icon Zoom",
            rows = {
                { type = "slider", label = "Zoom", min = 0, max = 0.20, step = 0.01,
                  get = function() return p.debuffIconZoom or 0.08 end,
                  set = function(v) p.debuffIconZoom = v; DmApply() end },
                { type = "toggle", label = "Cropped Icons",
                  get = function() return p.debuffIconCrop == true end,
                  set = function(v) p.debuffIconCrop = v and true or false; DmApply() end },
                EllesmereUI.CropRow(function() return p.debuffIconCropPercent end,
                    function(v) p.debuffIconCropPercent = v; DmApply() end,
                    function() return p.debuffIconCrop ~= true end, "Cropped Icons"),
            },
        })
    end

    -- Row: Position (+ offsets cog) | Growth Direction
    local posRow2
    posRow2, hh = W:DualRow(frame, sy,
        { type = "dropdown", text = "Position", values = POS_VALUES, order = POS_ORDER,
          -- undoDeep: the setter also writes the growth.
          undoDeep = true, undoAfter = DmApply, undoCogShallow = true,
          getValue = function() return p.debuffPosition or "bottomright" end,
          setValue = function(v)
              p.debuffPosition = v
              p.debuffGrowDirection = DmDefaultGrow(v)
              DmApply()
              EllesmereUI:RefreshPage()
          end },
        { type = "dropdown", text = "Growth Direction", values = GROW_VALUES, order = GROW_ORDER,
          getValue = function() return p.debuffGrowDirection or "LEFT" end,
          setValue = function(v) p.debuffGrowDirection = v; DmApply() end }); sy = sy - hh
    do
        local rgn = posRow2._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Position Offset",
            rows = {
                { type = "slider", label = "Offset X", min = -50, max = 50, step = 1,
                  get = function() return p.debuffOffsetX or 0 end,
                  set = function(v) p.debuffOffsetX = v; DmApply() end },
                { type = "slider", label = "Offset Y", min = -50, max = 50, step = 1,
                  get = function() return p.debuffOffsetY or 0 end,
                  set = function(v) p.debuffOffsetY = v; DmApply() end },
            },
        })
    end

    -- Row: Icons Per Row | Spacing. The key predates this UI (its row
    -- died with the Auras tab): >= 2 wraps -- rows for horizontal growth,
    -- COLUMNS for vertical (12.1 flow axis) -- with the stored
    -- debuffWrapDirection convention deciding the stack side.
    _, hh = W:DualRow(frame, sy,
        { type = "slider", text = "Icons Per Row", min = 0, max = 20, step = 1, trackWidth = 120,
          tooltip = "Icons wrap to a new row after this many. Below 2 means no wrapping.",
          getValue = function() return p.debuffPerRow or 5 end,
          setValue = function(v) p.debuffPerRow = v; DmApply() end },
        { type = "slider", pixel = true, text = "Spacing", min = -1, max = 10, step = 1, trackWidth = 120,
          getValue = function() return p.debuffSpacing or 1 end,
          setValue = function(v) p.debuffSpacing = v; DmApply() end }); sy = sy - hh

    -- Display: the legacy debuff style keys (retired Auras tab), which the
    -- base grid and icon tiles read directly. CC glow settings are
    -- deliberately NOT surfaced here (separate follow-up). Party frames
    -- sync from these keys unless an old party override exists.
    _, hh = W:SectionHeader(frame, "DISPLAY", sy); sy = sy - hh

    sy = ns.RFO_AuraBorderSettings(frame, sy, W,
        function(k) return p["debuffBorder" .. k] end,
        function(k, v) p["debuffBorder" .. k] = v end, DmApply, nil, true)

    -- Row: Show Duration Text (+ cog + swatch) | Show Stacks (+ cog + swatch)
    local dtRow
    dtRow, hh = W:DualRow(frame, sy,
        { type = "toggle", text = "Show Duration Text",
          getValue = function() return p.debuffShowDurText and true or false end,
          setValue = function(v) p.debuffShowDurText = v; DmApply() end },
        { type = "toggle", text = "Show Stacks",
          getValue = function() return p.debuffShowStacks ~= false end,
          setValue = function(v) p.debuffShowStacks = v; DmApply() end }); sy = sy - hh
    do
        local rgn = dtRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Duration Text",
            rows = {
                { type = "slider", label = "Text Size", min = 6, max = 26, step = 1,
                  get = function() return p.debuffDurTextSize or 10 end,
                  set = function(v) p.debuffDurTextSize = v; DmApply() end },
                { type = "slider", label = "Offset X", min = -20, max = 20, step = 1,
                  get = function() return p.debuffDurTextOffsetX or 0 end,
                  set = function(v) p.debuffDurTextOffsetX = v; DmApply() end },
                { type = "slider", label = "Offset Y", min = -20, max = 20, step = 1,
                  get = function() return p.debuffDurTextOffsetY or 0 end,
                  set = function(v) p.debuffDurTextOffsetY = v; DmApply() end },
            },
        })

        local swatch = EllesmereUI.BuildColorSwatch(rgn, dtRow:GetFrameLevel() + 3,
            function()
                local c = p.debuffDurTextColor or { r = 1, g = 1, b = 1 }
                return c.r or 1, c.g or 1, c.b or 1, 1
            end,
            function(r, g, b)
                p.debuffDurTextColor = { r = r, g = g, b = b }
                DmApply()
            end, false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
    end
    do
        local rgn = dtRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Stacks Text",
            rows = {
                { type = "slider", label = "Text Size", min = 6, max = 26, step = 1,
                  get = function() return p.debuffStacksTextSize or 11 end,
                  set = function(v) p.debuffStacksTextSize = v; DmApply() end },
                { type = "slider", label = "Offset X", min = -20, max = 20, step = 1,
                  get = function() return p.debuffStacksOffsetX or 0 end,
                  set = function(v) p.debuffStacksOffsetX = v; DmApply() end },
                { type = "slider", label = "Offset Y", min = -20, max = 20, step = 1,
                  get = function() return p.debuffStacksOffsetY or 0 end,
                  set = function(v) p.debuffStacksOffsetY = v; DmApply() end },
            },
        })

        local swatch = EllesmereUI.BuildColorSwatch(rgn, dtRow:GetFrameLevel() + 3,
            function()
                local c = p.debuffStacksTextColor or { r = 1, g = 1, b = 1 }
                return c.r or 1, c.g or 1, c.b or 1, 1
            end,
            function(r, g, b)
                p.debuffStacksTextColor = { r = r, g = g, b = b }
                DmApply()
            end, false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
    end

    -- Row: Tooltips | Show Duration Swipe. The swipe toggle was not in
    -- the requested layout but silently orphaning a stored setting is
    -- worse -- parked here pending a call on removing it outright.
    local tipRow
    tipRow, hh = W:DualRow(frame, sy,
        { type = "dropdown", text = "Tooltips", values = TIP_VALUES, order = TIP_ORDER,
          getValue = function() return TipModeKey(p.debuffHideTooltips) end,
          setValue = function(k)
              p.debuffHideTooltips = TipModeStore(k); DmApply()
              EllesmereUI:RefreshPage()  -- update the Use Modifier cog disabled state
          end },
        { type = "toggle", text = "Show Duration Swipe",
          getValue = function() return p.debuffShowSwipe ~= false end,
          setValue = function(v) p.debuffShowSwipe = v; DmApply() end }); sy = sy - hh

    -- "Use Modifier" cog on Tooltips (left region): picks the key for the
    -- "Shown on Modifier" mode, so it is only available there. While that
    -- mode is selected with the key still at None, the cog hover warns that
    -- tooltips will always show (the runtime degrades to plain Shown).
    do
        local leftRgn = tipRow._leftRegion
        local function tipOff()
            return TipModeKey(p.debuffHideTooltips) ~= "modifier"
        end
        local tipModBtn = EllesmereUI.BuildInlineCog(leftRgn, {
            gap = 9,
            disabled = tipOff,
            -- Whole sentence: DisabledTooltip passes "This option..." strings through verbatim (still localized).
            disabledTooltip = "This option requires Tooltips to be set to Shown on Modifier",
            title = "Tooltips",
            rows = {
                { type = "dropdown", label = "Use Modifier",
                  values = { none = "None", shift = "Shift", control = "Control", alt = "Alt" },
                  order = { "none", "shift", "control", "alt" },
                  get = function() return p.debuffTooltipModifier or "none" end,
                  set = function(v)
                      p.debuffTooltipModifier = v; DmApply()
                      EllesmereUI:RefreshPage()  -- clear/raise the no-key warning bubble
                  end },
            },
        })
        if tipModBtn then
            tipModBtn:HookScript("OnEnter", function(self)
                if (p.debuffTooltipModifier or "none") == "none" then
                    EllesmereUI.ShowWidgetTooltip(self, "Select a modifier key here, or tooltips will always be shown")
                end
            end)
            tipModBtn:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            -- Persistent red bubble above the cog while Shown on Modifier is
            -- selected with no key picked (the standard empty-selection warning);
            -- the hover tooltip above keeps the explanation.
            EllesmereUI.AttachEmptyFilterWarn(leftRgn, tipModBtn, L("Select a Modifier"),
                function()
                    return tipOff() or (p.debuffTooltipModifier or "none") ~= "none"
                end)
        end
    end

    sy = BuildFxEffects(frame, sy, dm, DmTable)
    return sy
end

local function BuildTileDetail(frame, fontPath, t)
    local W = EllesmereUI.Widgets
    if not W then return 0 end
    -- Compare Profiles: the same tile (by id) in the profile that shows
    -- (in the bucket this build shows: a pass job moves the selection meanwhile)
    local tileId, bucket = t.id, dmInhSel and dmInhSel.group or dmSpecSel
    local function TileNow()
        local list = ns.DM_BucketTiles and ns.DM_BucketTiles(bucket)
        for i = 1, #(list or {}) do
            if list[i].id == tileId then return list[i] end
        end
    end
    EllesmereUI.CompareRebind(function() t = TileNow() or t end)
    frame._showRowDivider = true
    local sy, hh = 0, 0
    -- A local _: the global _ would hold the last row, and through it the page.
    local _

    local function TSet(key, v) t[key] = v; DmApply() end

    if t.type == "icons" or t.type == "square" then
        -- Grid tiles (Icon / Square): the Base Icons pane layout 1:1, with
        -- per-tile style values as VIEWS over the base debuff style keys
        -- (nil = inherit; getters show the effective value).
        local p = DmProfile() or {}
        local dm = DmTable() or {}
        EllesmereUI.CompareRebind(function() p = DmProfile() or p; dm = DmTable() or dm end)
        local function TEff(key, baseKey, default)
            local v = t[key]
            if key == "borderSizePx" and v == nil and (t.borderSize ~= nil or t.borderTexture ~= nil) then return false end
            if v == nil then v = p[baseKey] end
            if v == nil then v = default end
            return v
        end
        local function TBoolOn(key, baseKey) -- base default ON
            if t[key] ~= nil then return t[key] and true or false end
            return p[baseKey] ~= false
        end
        local function TBoolOff(key, baseKey) -- base default OFF
            if t[key] ~= nil then return t[key] and true or false end
            return p[baseKey] and true or false
        end

        _, hh = W:SectionHeader(frame, "ASSIGNED DEBUFFS", sy); sy = sy - hh

        local fRow
        fRow, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Filters",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end,
              setValue = function() end },
            EllesmereUI.MaxDurationDropdown(
                function() return t.maxDurSec end,
                function(v) t.maxDurSec = v end,
                DmApply)); sy = sy - hh
        BuildTileFiltersDD(fRow._leftRegion, t, dm, TileNow)

        _, hh = W:SectionHeader(frame, "CORE", sy); sy = sy - hh

        -- Row: Size (+ Icon Zoom cog) | Max Debuffs
        local sizeRow
        sizeRow, hh = W:DualRow(frame, sy,
            { type = "slider", text = "Size", min = 10, max = 80, step = 1, trackWidth = 120,
              getValue = function() return t.size or 18 end,
              setValue = function(v) TSet("size", v) end },
            { type = "slider", text = "Max Debuffs", min = 1, max = 10, step = 1, trackWidth = 120,
              getValue = function() return t.cap or 3 end,
              setValue = function(v) TSet("cap", v) end }); sy = sy - hh
        do
            local rgn = sizeRow._leftRegion
            -- Cropped Icons and Adjust Crop as views over the base keys (nil =
            -- inherit, ns.DM_TileIconH); a Square tile never crops.
            local function IsSquare() return t.type == "square" end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Icon Zoom",
                rows = {
                    { type = "slider", label = "Zoom", min = 0, max = 0.20, step = 0.01,
                      get = function() return TEff("iconZoom", "debuffIconZoom", 0.08) end,
                      set = function(v) TSet("iconZoom", v) end },
                    { type = "toggle", label = "Cropped Icons", hidden = IsSquare,
                      get = function() return TEff("iconCrop", "debuffIconCrop", false) == true end,
                      set = function(v) TSet("iconCrop", v and true or false) end },
                    (function()
                        local row = EllesmereUI.CropRow(function() return TEff("iconCropPercent", "debuffIconCropPercent") end,
                            function(v) TSet("iconCropPercent", v) end,
                            function() return TEff("iconCrop", "debuffIconCrop", false) ~= true end, "Cropped Icons")
                        row.hidden = IsSquare
                        return row
                    end)(),
                },
            })
        end

        -- Row: Position (+ offsets cog) | Growth Direction
        local posRow2
        posRow2, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Position", values = POS_VALUES, order = POS_ORDER,
              -- undoDeep: the setter also writes the growth.
              undoDeep = function() return t end, undoAfter = DmApply, undoCogShallow = true,
              getValue = function() return t.position or "top" end,
              setValue = function(v)
                  t.growDirection = DmDefaultGrow(v)
                  TSet("position", v)
                  EllesmereUI:RefreshPage()
              end },
            { type = "dropdown", text = "Growth Direction", values = GROW_VALUES, order = GROW_ORDER,
              getValue = function() return t.growDirection or "CENTER" end,
              setValue = function(v) TSet("growDirection", v) end }); sy = sy - hh
        do
            local rgn = posRow2._leftRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Position Offset",
                rows = {
                    { type = "slider", label = "Offset X", min = -50, max = 50, step = 1,
                      get = function() return t.offsetX or 0 end,
                      set = function(v) TSet("offsetX", v) end },
                    { type = "slider", label = "Offset Y", min = -50, max = 50, step = 1,
                      get = function() return t.offsetY or 0 end,
                      set = function(v) TSet("offsetY", v) end },
                },
            })
        end

        -- Row: Icons Per Row | Spacing. Tile-local key, no base
        -- inheritance: >= 2 wraps the tile's run -- rows for horizontal
        -- growth, COLUMNS for vertical -- stacking away from the anchored
        -- edge (position rule).
        _, hh = W:DualRow(frame, sy,
            { type = "slider", text = "Icons Per Row", min = 0, max = 20, step = 1, trackWidth = 120,
              tooltip = "Icons wrap to a new row after this many. Below 2 means no wrapping.",
              getValue = function() return t.iconsPerRow or 0 end,
              setValue = function(v) TSet("iconsPerRow", v) end },
            { type = "slider", pixel = true, text = "Spacing", min = -1, max = 10, step = 1, trackWidth = 120,
              getValue = function() return t.spacing or 1 end,
              setValue = function(v) TSet("spacing", v) end }); sy = sy - hh

        _, hh = W:SectionHeader(frame, "DISPLAY", sy); sy = sy - hh

        sy = ns.RFO_AuraBorderSettings(frame, sy, W,
            function(k) return TEff("border" .. k, "debuffBorder" .. k) end,
            function(k, v) t["border" .. k] = v end, DmApply, nil, true)

        -- Row: Show Duration Text (+ cog + swatch) | Show Stacks (+ cog + swatch)
        local dtRow
        dtRow, hh = W:DualRow(frame, sy,
            { type = "toggle", text = "Show Duration Text",
              getValue = function() return TBoolOff("showDurText", "debuffShowDurText") end,
              setValue = function(v) TSet("showDurText", v and true or false) end },
            { type = "toggle", text = "Show Stacks",
              getValue = function() return TBoolOn("showStacks", "debuffShowStacks") end,
              setValue = function(v) TSet("showStacks", v and true or false) end }); sy = sy - hh
        do
            local rgn = dtRow._leftRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Duration Text",
                rows = {
                    { type = "slider", label = "Text Size", min = 6, max = 26, step = 1,
                      get = function() return TEff("durTextSize", "debuffDurTextSize", 10) end,
                      set = function(v) TSet("durTextSize", v) end },
                    { type = "slider", label = "Offset X", min = -20, max = 20, step = 1,
                      get = function() return TEff("durTextOffsetX", "debuffDurTextOffsetX", 0) end,
                      set = function(v) TSet("durTextOffsetX", v) end },
                    { type = "slider", label = "Offset Y", min = -20, max = 20, step = 1,
                      get = function() return TEff("durTextOffsetY", "debuffDurTextOffsetY", 0) end,
                      set = function(v) TSet("durTextOffsetY", v) end },
                },
            })

            local swatch = EllesmereUI.BuildColorSwatch(rgn, dtRow:GetFrameLevel() + 3,
                function()
                    local c = t.durTextColor or p.debuffDurTextColor or { r = 1, g = 1, b = 1 }
                    return c.r or 1, c.g or 1, c.b or 1, 1
                end,
                function(r, g, b)
                    EllesmereUI._PickerKeys(t, nil, "durTextColor")
                    t.durTextColor = { r = r, g = g, b = b }
                    DmApply()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
        end
        do
            local rgn = dtRow._rightRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Stacks Text",
                rows = {
                    { type = "slider", label = "Text Size", min = 6, max = 26, step = 1,
                      get = function() return TEff("stacksTextSize", "debuffStacksTextSize", 11) end,
                      set = function(v) TSet("stacksTextSize", v) end },
                    { type = "slider", label = "Offset X", min = -20, max = 20, step = 1,
                      get = function() return TEff("stacksOffsetX", "debuffStacksOffsetX", 0) end,
                      set = function(v) TSet("stacksOffsetX", v) end },
                    { type = "slider", label = "Offset Y", min = -20, max = 20, step = 1,
                      get = function() return TEff("stacksOffsetY", "debuffStacksOffsetY", 0) end,
                      set = function(v) TSet("stacksOffsetY", v) end },
                },
            })

            local swatch = EllesmereUI.BuildColorSwatch(rgn, dtRow:GetFrameLevel() + 3,
                function()
                    local c = t.stacksTextColor or p.debuffStacksTextColor or { r = 1, g = 1, b = 1 }
                    return c.r or 1, c.g or 1, c.b or 1, 1
                end,
                function(r, g, b)
                    EllesmereUI._PickerKeys(t, nil, "stacksTextColor")
                    t.stacksTextColor = { r = r, g = g, b = b }
                    DmApply()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
        end

        -- Row: Tooltips | Show Duration Swipe (base pane parity)
        _, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Tooltips", values = TIP_VALUES, order = TIP_ORDER,
              getValue = function()
                  local v = t.hideTooltips
                  if v == nil then v = p.debuffHideTooltips end
                  return TipModeKey(v)
              end,
              setValue = function(k) TSet("hideTooltips", TipModeStore(k)) end },
            { type = "toggle", text = "Show Duration Swipe",
              getValue = function() return TBoolOn("showSwipe", "debuffShowSwipe") end,
              setValue = function(v) TSet("showSwipe", v and true or false) end }); sy = sy - hh

        -- Square only: the block color the flat squares render with.
        if t.type == "square" then
            _, hh = W:DualRow(frame, sy,
                { type = "colorpicker", text = "Color", hasAlpha = true,
                  getValue = function()
                      local c = t.color or { r = 1, g = 0.35, b = 0.35, a = 1 }
                      return c.r or 1, c.g or 0.35, c.b or 0.35, c.a or 1
                  end,
                  setValue = function(r, g, b, a)
                      t.color = { r = r, g = g, b = b, a = a or 1 }
                      DmApply()
                  end },
                { type = "label", text = "" }); sy = sy - hh
        end

        sy = BuildFxEffects(frame, sy, t, TileNow)
        return sy
    end

    -- Effect tiles: checked filter categories + type-specific visuals.
    _, hh = W:SectionHeader(frame, "EFFECT", sy); sy = sy - hh
    -- Frame Glow: shared glow controls over the tile's own keys (always on: no None).
    local GO = EllesmereUI.GlowOptions
    local glowDesc
    if t.type == "glow" then
        glowDesc = TileGlowDesc(t, DmApply)
    end
    local catRow
    catRow, hh = W:DualRow(frame, sy,
        { type = "dropdown", text = "Filters",
          values = { __placeholder = "..." }, order = { "__placeholder" },
          getValue = function() return "__placeholder" end,
          setValue = function() end },
        glowDesc and GO.DropdownSpec(glowDesc, "Glow")
            or { type = "label", text = (t.type == "bar" or t.type == "glow") and "" or "Color" }); sy = sy - hh
    BuildTileFiltersDD(catRow._leftRegion, t, DmTable() or {}, TileNow)
    if glowDesc then
        GO.AttachInline(catRow._rightRegion, glowDesc)
    elseif t.type ~= "bar" then
        -- Health color rides a dedicated Opacity slider (BM parity), so
        -- its swatch has no alpha strip. (The bar's colors live in its
        -- DISPLAY section below, BM parity.)
        local rgn = catRow._rightRegion
        local swatch = EllesmereUI.BuildColorSwatch(rgn, catRow:GetFrameLevel() + 3,
            function()
                local c = t.color or { r = 1, g = 1, b = 1 }
                return c.r or 1, c.g or 1, c.b or 1, 1
            end,
            function(r, g, b)
                local c = t.color or {}
                c.r, c.g, c.b = r, g, b
                t.color = c
                DmApply()
            end, false, EllesmereUI.INLINE_SWATCH_SIZE)
        -- Label slots have no _control: anchor to the region itself.
        swatch:SetPoint("RIGHT", rgn, "RIGHT", -20, 0)
        rgn._lastInline = swatch
    end

    if t.type == "bar" then
        -- BM bar indicator CORE + DISPLAY 1:1 (minus Own Only and the
        -- 12.1-removed Max Duration / Threshold).
        local isVert = (t.orientation or "HORIZONTAL") == "VERTICAL"
        _, hh = W:SectionHeader(frame, "CORE", sy); sy = sy - hh
        local coreRow
        coreRow, hh = W:DualRow(frame, sy,
            { type = "dropdown", text = "Orientation",
              values = { HORIZONTAL = "Horizontal", VERTICAL = "Vertical" },
              order = { "HORIZONTAL", "VERTICAL" },
              getValue = function() return t.orientation or "HORIZONTAL" end,
              -- Full rebuild: the Width/Height + Full toggle labels flip
              -- with the orientation.
              setValue = function(v) TSet("orientation", v); EllesmereUI:RefreshPage(true) end },
            { type = "dropdown", text = "Position", values = POS_VALUES, order = POS_ORDER,
              getValue = function() return t.position or "bottom" end,
              setValue = function(v) TSet("position", v) end }); sy = sy - hh
        do
            local rgn = coreRow._rightRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Position Offset",
                rows = {
                    { type = "slider", label = "Offset X", min = -50, max = 50, step = 1,
                      get = function() return t.offsetX or 0 end,
                      set = function(v) TSet("offsetX", v) end },
                    { type = "slider", label = "Offset Y", min = -50, max = 50, step = 1,
                      get = function() return t.offsetY or 0 end,
                      set = function(v) TSet("offsetY", v) end },
                    { type = "dropdown", label = "Frame Level",
                      values = { behindBorders = "Behind Borders", behindText = "Behind Text",
                                 medium = "Medium", high = "High", highest = "Highest" },
                      order = { "behindBorders", "behindText", "medium", "high", "highest" },
                      get = function() return t.frameLevel or "behindBorders" end,
                      set = function(v) TSet("frameLevel", v) end },
                },
            })
        end
        _, hh = W:DualRow(frame, sy,
            { type = "toggle", text = "Reverse Fill",
              getValue = function() return t.reverseFill or false end,
              setValue = function(v) TSet("reverseFill", v and true or false) end },
            { type = "label", text = "" }); sy = sy - hh

        _, hh = W:SectionHeader(frame, "DISPLAY", sy); sy = sy - hh
        -- Width | Height: labels flip with orientation so each slot names
        -- the on-screen axis; each is disabled while its Full toggle is on.
        _, hh = W:DualRow(frame, sy,
            { type = "slider", text = isVert and "Height" or "Width", min = 5, max = 200, step = 1,
              disabled = function() return t.barFullWidth end,
              disabledTooltip = isVert and "Full Height Bar" or "Full Width Bar",
              requireState = "disabled",
              getValue = function() return t.width or 60 end,
              setValue = function(v) TSet("width", v) end },
            { type = "slider", text = isVert and "Width" or "Height", min = 1, max = 100, step = 1,
              disabled = function() return t.barFullHeight end,
              disabledTooltip = isVert and "Full Width Bar" or "Full Height Bar",
              requireState = "disabled",
              getValue = function() return t.height or 5 end,
              setValue = function(v) TSet("height", v) end }); sy = sy - hh
        _, hh = W:DualRow(frame, sy,
            { type = "toggle", text = isVert and "Full Height Bar" or "Full Width Bar",
              getValue = function() return t.barFullWidth or false end,
              setValue = function(v) TSet("barFullWidth", v and true or false); EllesmereUI:RefreshPage() end },
            { type = "toggle", text = isVert and "Full Width Bar" or "Full Height Bar",
              getValue = function() return t.barFullHeight or false end,
              setValue = function(v) TSet("barFullHeight", v and true or false); EllesmereUI:RefreshPage() end }); sy = sy - hh
        -- Color | Background: opacity sliders + inline swatches.
        local barBgRow
        barBgRow, hh = W:DualRow(frame, sy,
            { type = "slider", text = "Color", min = 0, max = 100, step = 1, trackWidth = 120,
              getValue = function() return t.barColorOpacity or 100 end,
              setValue = function(v) TSet("barColorOpacity", v) end },
            { type = "slider", text = "Background", min = 0, max = 100, step = 1, trackWidth = 120,
              getValue = function() return t.barBgOpacity or 50 end,
              setValue = function(v) TSet("barBgOpacity", v) end }); sy = sy - hh
        do
            local rgn = barBgRow._leftRegion
            local colorSwatch = EllesmereUI.BuildColorSwatch(
                rgn, barBgRow:GetFrameLevel() + 3,
                function()
                    local c = t.color or { r = 0.25, g = 0.8, b = 0.45 }
                    return c.r or 0.25, c.g or 0.8, c.b or 0.45, 1
                end,
                function(r, g, b)
                    t.color = { r = r, g = g, b = b }
                    DmApply()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            colorSwatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = colorSwatch
        end
        do
            local rgn = barBgRow._rightRegion
            local bgSwatch = EllesmereUI.BuildColorSwatch(
                rgn, barBgRow:GetFrameLevel() + 3,
                function()
                    local c = t.barBgColor or { r = 0, g = 0, b = 0 }
                    return c.r or 0, c.g or 0, c.b or 0, 1
                end,
                function(r, g, b)
                    t.barBgColor = { r = r, g = g, b = b }
                    DmApply()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            bgSwatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = bgSwatch
        end
    elseif t.type == "healthcolor" then
        _, hh = W:DualRow(frame, sy,
            { type = "slider", text = "Opacity", min = 5, max = 100, step = 1,
              getValue = function() return t.opacity or 45 end,
              setValue = function(v) TSet("opacity", v) end },
            EllesmereUI.MaxDurationDropdown(
                function() return t.maxDurSec end,
                function(v) t.maxDurSec = v end,
                DmApply)); sy = sy - hh
    elseif t.type == "glow" then
        -- The runtime folds the tile's cap into its effect filter
        -- (EffectFilterForTile), as for the grid tiles.
        _, hh = W:DualRow(frame, sy,
            EllesmereUI.MaxDurationDropdown(
                function() return t.maxDurSec end,
                function(v) t.maxDurSec = v end,
                DmApply),
            EllesmereUI.BlankRowCfg()); sy = sy - hh
    end
    return sy
end

-------------------------------------------------------------------------------
-- DM preview renderer (BM preview parity): the base debuff grid plus every enabled
-- tile's visual, drawn on the replica frame. The selected element renders at full
-- alpha, everything else dims to 0.5 (never hidden); frame-wide effects (glow / health
-- color) show while their tile is selected or when the eyeball forces everything
-- visible. Clicking any element selects its tile for editing.
-------------------------------------------------------------------------------
-- Sample debuff spells for preview icons + tile faces (ancient, stable ids).
local SAMPLE_DEBUFF_SPELLS = { 589, 118, 2818, 702 }
local function SampleDebuffTexture(i)
    local id = SAMPLE_DEBUFF_SPELLS[((i - 1) % #SAMPLE_DEBUFF_SPELLS) + 1]
    local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return tex or 136243
end
local CAT_SAMPLE_SPELL = { cc = 118, dispel = 2818 }
local function TileFaceTexture(t)
    local id
    if t.claim then
        for _, cat in ipairs(CAT_ORDER) do
            if t.claim[cat] then id = CAT_SAMPLE_SPELL[cat] or 589 break end
        end
    end
    id = id or 589
    local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
    return tex or 136243
end

local function DmPvEnter(self)
    if not self._dmSel then return end
    if self._hoverBdr then
        local lPP = EllesmereUI.PanelPP or EllesmereUI.PP
        if lPP then
            local ac = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
            lPP.UpdateBorder(self._hoverBdr, 2, ac.r, ac.g, ac.b, 1)
            self._hoverBdr:Show()
        end
    end
end

local function DmPvLeave(self)
    if self._hoverBdr then self._hoverBdr:Hide() end
end

local function DmPvClick(self)
    if not self._dmSel then return end
    local id = self._dmSel
    -- An id outside the edited bucket belongs to an INHERITED group tile
    -- (concrete spec views union them into the preview): select its
    -- read-only sidebar row instead of the (absent) own tile. The base
    -- grid is an All Specs row, inherited in every concrete spec view.
    if id == "base" then
        if dmSpecSel ~= "allspecs" and ns.BM_InheritedGroupsFor
            and ns.BM_InheritedGroupsFor(dmSpecSel, true) then
            dmInhSel = { group = "allspecs", id = "base" }
            EllesmereUI:RefreshPage(true)
            return
        end
    else
        local own = (ns.DM_BucketTiles and ns.DM_BucketTiles(dmSpecSel)) or {}
        local inOwn = false
        for i = 1, #own do
            if own[i].id == id then inOwn = true break end
        end
        if not inOwn then
            local inhG = ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true)
            if inhG then
                for gi = 1, #inhG do
                    local gl = ns.DM_BucketTiles and ns.DM_BucketTiles(inhG[gi])
                    for i = 1, #(gl or {}) do
                        if gl[i].id == id then
                            dmInhSel = { group = inhG[gi], id = id }
                            EllesmereUI:RefreshPage(true)
                            return
                        end
                    end
                end
            end
        end
    end
    dmSel = id
    dmInhSel = nil
    EllesmereUI:RefreshPage(true)
end

function ns.DMP_RefreshPreview()
    local pv = ns._dmPreviewFrame
    if not (pv and pv._health and pv:IsShown()) then return end
    -- Party style: the replica's party view (scaled base grid, kit keys).
    local p = pv._bmPvS or DmProfile()
    if not p then return end
    -- Tile icon sizes live in dmDebuff, outside the proxy's scaled keys: live
    -- party frames scale them by the party indicator scale, so does this.
    local tileScale = pv._bmPvS and (ns._partyIndicatorScale or 1) or 1
    local PP = EllesmereUI.PanelPP or EllesmereUI.PP
    local fontPath = pv._dmFontPath
        or (EllesmereUI.GetFontPath("raidFrames"))
        or "Fonts\\FRIZQT__.TTF"
    local health = pv._health
    local host = (ns.RF_AnchorHost and ns.RF_AnchorHost(health, p)) or health
    local allVis = ns._dmAllVisible
    -- The EDITED view's tiles: inherited group tiles first (concrete spec
    -- views only, that spec's per-spec disables applied), then the bucket's
    -- own list -- the preview mirrors what that spec renders.
    local tiles = {}
    do
        local inhG = ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true)
        if inhG then
            for gi = 1, #inhG do
                local gl = ns.DM_BucketTiles and ns.DM_BucketTiles(inhG[gi])
                if gl then
                    for i = 1, #gl do
                        local t = gl[i]
                        if not (ns.DM_InhDisabled and ns.DM_InhDisabled(dmSpecSel, t.id)) then
                            tiles[#tiles + 1] = t
                        end
                    end
                end
            end
        end
        local own = (ns.DM_BucketTiles and ns.DM_BucketTiles(dmSpecSel)) or {}
        for i = 1, #own do tiles[#tiles + 1] = own[i] end
    end
    local Glows = EllesmereUI.Glows

    -- Reset pools
    local icons = pv._dmIconPool
    if not icons then icons = {}; pv._dmIconPool = icons end
    local shapes = pv._dmShapePool
    if not shapes then shapes = {}; pv._dmShapePool = shapes end
    for i = 1, #icons do
        local fr = icons[i]
        if fr._cooldown then fr._cooldown:SetCooldown(0, 0); fr._cooldown:Hide() end
        if fr._hoverBdr then fr._hoverBdr:Hide() end
        fr._dmSel = nil
        fr:Hide()
    end
    for i = 1, #shapes do
        local fr = shapes[i]
        if fr._hoverBdr then fr._hoverBdr:Hide() end
        fr._dmSel = nil
        fr:Hide()
    end
    if pv._dmHC then pv._dmHC:Hide() end
    if pv._dmGlow then
        if Glows then
            if Glows.StopAnimatedAnts then Glows.StopAnimatedAnts(pv._dmGlow) end
            if pv._dmGlow._euiGlowActive and Glows.StopGlow then Glows.StopGlow(pv._dmGlow) end
        end
        pv._dmGlow:Hide()
    end

    local iIdx, sIdx = 0, 0
    local function GetIcon()
        iIdx = iIdx + 1
        local fr = icons[iIdx]
        if not fr then
            fr = CreateFrame("Frame", nil, health)
            -- Live parity: aura icons render in the aura band (frame +
            -- LVL_AURA = 13), above the +8 border and the +12 text band
            -- (matches the BM preview pool and live frames).
            fr:SetFrameLevel(pv:GetFrameLevel() + (ns.LVL_AURA or 13))
            local tex = fr:CreateTexture(nil, "ARTWORK")
            tex:SetAllPoints()
            fr._tex = tex
            local cd = CreateFrame("Cooldown", nil, fr, "CooldownFrameTemplate")
            cd:SetAllPoints(); cd:SetDrawEdge(false); cd:SetReverse(true)
            cd:SetSwipeColor(0, 0, 0, 0.6); cd:SetHideCountdownNumbers(true)
            cd:Hide()
            fr._cooldown = cd
            if PP then
                local b = CreateFrame("Frame", nil, fr)
                b:SetAllPoints(); b:SetFrameLevel(fr:GetFrameLevel() + 1)
                PP.CreateBorder(b, 0, 0, 0, 1, 1)
                fr._borderFrame = b
                local hb = CreateFrame("Frame", nil, fr)
                hb:SetAllPoints(); hb:SetFrameLevel(fr:GetFrameLevel() + 8)
                hb:EnableMouse(false)
                PP.CreateBorder(hb, 0, 0, 0, 0, 2)
                hb:Hide()
                fr._hoverBdr = hb
            end
            local tc = CreateFrame("Frame", nil, fr)
            tc:SetAllPoints(); tc:SetFrameLevel(fr:GetFrameLevel() + 5)
            fr._count = tc:CreateFontString(nil, "OVERLAY")
            fr:EnableMouse(true)
            fr:SetScript("OnEnter", DmPvEnter)
            fr:SetScript("OnLeave", DmPvLeave)
            fr:SetScript("OnMouseUp", DmPvClick)
            icons[iIdx] = fr
        end
        return fr
    end
    local function GetShape()
        sIdx = sIdx + 1
        local fr = shapes[sIdx]
        if not fr then
            fr = CreateFrame("Frame", nil, health)
            -- Bars render in the aura band like live (BM bars ride button + LVL_AURA).
            fr:SetFrameLevel(pv:GetFrameLevel() + (ns.LVL_AURA or 13))
            local bgTex = fr:CreateTexture(nil, "BACKGROUND")
            bgTex:SetAllPoints()
            fr._bgTex = bgTex
            local tex = fr:CreateTexture(nil, "ARTWORK")
            fr._tex = tex
            if PP then
                local hb = CreateFrame("Frame", nil, fr)
                hb:SetAllPoints(); hb:SetFrameLevel(fr:GetFrameLevel() + 8)
                hb:EnableMouse(false)
                PP.CreateBorder(hb, 0, 0, 0, 0, 2)
                hb:Hide()
                fr._hoverBdr = hb
            end
            fr:EnableMouse(true)
            fr:SetScript("OnEnter", DmPvEnter)
            fr:SetScript("OnLeave", DmPvLeave)
            fr:SetScript("OnMouseUp", DmPvClick)
            shapes[sIdx] = fr
        end
        return fr
    end

    -- One icon run (the base grid or an icon-container tile). Display keys
    -- (zoom/border/swipe/duration/stacks) resolve through cfg.sv: the base
    -- profile for the base grid, the tile's inherit-until-set view for a
    -- tile -- the same view the live renderer styles that tile with.
    local function RenderRun(cfg)
        if cfg.count <= 0 then return end
        local sv = cfg.sv or p
        local anchor = string.upper(cfg.pos or "center")
        local sz = cfg.size or 18
        -- Cropped Icons: the icons' height, as the live flow lays them out
        -- (ns.RFC_IconH; a square run, cfg.color, never crops).
        local szH = ns.RFC_IconH(sv, sz, cfg.color ~= nil)
        local gap = cfg.spacing or 1
        local dir = cfg.grow or "LEFT"
        local cursor = 0
        local selfPoint = anchor
        -- Grid wrap preview: >= 2 wraps lines exactly like live (base rows
        -- follow debuffWrapDirection, tiles the anchored-edge rule -- both
        -- arrive here as cfg.wrapV/cfg.wrapH from the caller).
        local per = cfg.perRow or 0
        if per < 2 then per = 0 end
        if dir == "CENTER" then
            -- Live parity: CENTER growth centers the run ON the position point (the
            -- base grid pins the container's row-edge midpoint at the corner, tiles pin
            -- the container's center -- both x-centered on it). Anchoring each icon by
            -- the pos corner would skew the run by that corner's own x-alignment (half
            -- an icon for center-x points, a full icon for right-x corners), so CENTER
            -- runs anchor icons by an explicit
            -- self-point instead: x = symmetric icon-center offsets, y =
            -- the caller's vertical seat (cfg.vAlign -- tiles sit flush
            -- with the anchored edge, base rows hang off the point in the
            -- wrap direction).
            selfPoint = cfg.vAlign or "CENTER"
            local lineN = cfg.count
            if per > 0 and per < lineN then lineN = per end
            cursor = -((lineN - 1) * (sz + gap)) / 2
        end
        local lineStart = cursor
        for i = 1, cfg.count do
            local fr = GetIcon()
            fr._dmSel = cfg.selKey
            fr:SetSize(sz, szH)
            fr:ClearAllPoints()
            -- Lines stack across the run: rows by the icons' height, columns
            -- (vertical growth) by their width.
            local vertical = dir == "DOWN" or dir == "UP"
            local lineOff = 0
            if per > 0 then
                if i > 1 and (i - 1) % per == 0 then cursor = lineStart end
                lineOff = math.floor((i - 1) / per) * ((vertical and sz or szH) + gap)
            end
            local gx, gy = 0, 0
            if dir == "RIGHT" or dir == "CENTER" then
                gx = cursor; cursor = cursor + sz + gap
                gy = (cfg.wrapV == "UP") and lineOff or -lineOff
            elseif dir == "LEFT" then
                gx = -cursor; cursor = cursor + sz + gap
                gy = (cfg.wrapV == "UP") and lineOff or -lineOff
            elseif dir == "DOWN" then
                gy = -cursor; cursor = cursor + szH + gap
                gx = (cfg.wrapH == "LEFT") and -lineOff or lineOff
            elseif dir == "UP" then
                gy = cursor; cursor = cursor + szH + gap
                gx = (cfg.wrapH == "LEFT") and -lineOff or lineOff
            end
            fr:SetPoint(selfPoint, host, anchor, (cfg.offX or 0) + gx, (cfg.offY or 0) + gy)
            if cfg.color then
                -- Square grid tiles: flat color blocks instead of icons.
                fr._tex:SetColorTexture(cfg.color.r or 1, cfg.color.g or 0.35,
                    cfg.color.b or 0.35, cfg.color.a or 1)
            else
                fr._tex:SetTexture(SampleDebuffTexture(i))
                local z = sv.debuffIconZoom or 0.08
                local cl, cr, ct, cb = ns.RFC_IconCropCoords(sv, z)
                if cl then
                    fr._tex:SetTexCoord(cl, cr, ct, cb)
                else
                    fr._tex:SetTexCoord(z, 1 - z, z, 1 - z)
                end
            end
            fr:SetAlpha(cfg.alpha)
            ns.RFC_PreviewAuraBorder(fr, fr._borderFrame, sv, "debuffBorder")
            local cd = fr._cooldown
            if cd then
                local wantSwipe = sv.debuffShowSwipe ~= false
                local wantDurText = sv.debuffShowDurText and true or false
                if wantSwipe or wantDurText then
                    -- Randomized FROZEN sweep: stable per-slot fraction on an hour-long
                    -- cooldown, so the preview shows varied mid-flight states without
                    -- visibly animating (same pattern as the Buff Manager preview). The
                    -- native countdown text would read the frozen hour, so it stays
                    -- hidden; duration text is a static seeded number on a manual
                    -- FontString instead, exactly like the BM preview.
                    local seed = GetPvCDSeed(i)
                    local dur = 3600
                    cd:SetCooldown(GetTime() - dur * (1 - seed), dur)
                    cd:SetDrawSwipe(wantSwipe)
                    cd:SetHideCountdownNumbers(true)
                    cd:Show()
                    if not fr._pvDurText then
                        fr._pvDurText = cd:CreateFontString(nil, "OVERLAY")
                    end
                    if wantDurText then
                        local dt = fr._pvDurText
                        local dtc = sv.debuffDurTextColor or { r = 1, g = 1, b = 1 }
                        EllesmereUI.ApplyIconTextFont(dt, fontPath, sv.debuffDurTextSize or 10, "raidFrames")
                        dt:SetTextColor(dtc.r or 1, dtc.g or 1, dtc.b or 1)
                        dt:ClearAllPoints()
                        dt:SetPoint("CENTER", fr, "CENTER",
                            sv.debuffDurTextOffsetX or 0, sv.debuffDurTextOffsetY or 0)
                        dt:SetText(tostring(math.floor(3 + seed * 17)))
                        dt:Show()
                    else
                        fr._pvDurText:Hide()
                    end
                else
                    cd:Hide()
                    if fr._pvDurText then fr._pvDurText:Hide() end
                end
            end
            if fr._count then
                if sv.debuffShowStacks ~= false then
                    local sc = sv.debuffStacksTextColor or { r = 1, g = 1, b = 1 }
                    EllesmereUI.ApplyIconTextFont(fr._count, fontPath, sv.debuffStacksTextSize or 11, "raidFrames")
                    fr._count:SetTextColor(sc.r or 1, sc.g or 1, sc.b or 1)
                    fr._count:ClearAllPoints()
                    fr._count:SetPoint("BOTTOMRIGHT", fr, "BOTTOMRIGHT",
                        sv.debuffStacksOffsetX or -1, sv.debuffStacksOffsetY or 2)
                    fr._count:SetText("3")
                else
                    -- Only the stacks-on branch ever fonts this FontString: a
                    -- bare SetText on a fontless one spams "Font not set"
                    -- (field report 2026-08-16, 122x with stacks disabled).
                    -- Fonted = a previous stacks-on render left text to clear.
                    if fr._count:GetFont() then fr._count:SetText("") end
                end
            end
            fr:Show()
        end
    end

    -- Base grid (BM icon-cap parity: selected 4, unselected 2, dimmed 0.5).
    -- An All Specs indicator: drawn in the All Specs view and in concrete
    -- spec views that have not switched it off; group views omit it like
    -- every other All Specs row.
    local baseShown
    if dmSpecSel == "allspecs" then
        baseShown = true
    elseif ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true) then
        baseShown = not (ns.DM_BaseDisabled and ns.DM_BaseDisabled(dmSpecSel))
    end
    if baseShown then
        local sel = (dmSel == "base" and not dmInhSel)
            or (dmInhSel and dmInhSel.id == "base") or false
        local basePos = p.debuffPosition or "bottomright"
        local baseCenterEdge
        if (p.debuffGrowDirection or "LEFT") == "CENTER" then
            baseCenterEdge = (string.find(basePos, "top", 1, true) and "TOP")
                or (string.find(basePos, "bottom", 1, true) and "BOTTOM")
                or nil
        end
        RenderRun({
            selKey = "base",
            count = math.min(p.debuffCap or 3, (sel or allVis) and 4 or 2),
            size = p.debuffSize or 18,
            spacing = p.debuffSpacing or 1,
            pos = p.debuffPosition or "bottomright",
            grow = p.debuffGrowDirection or "LEFT",
            -- CENTER-growth vertical seat: live seats the edge from POSITION
            -- (ResolveFlowAnchor), falling back to wrap only when the position
            -- names neither side. Other growth modes keep wrap as the cross-axis.
            vAlign = baseCenterEdge or ((p.debuffWrapDirection == "DOWN") and "TOP" or "BOTTOM"),
            -- Base wrap: rows follow the stored debuffWrapDirection (the
            -- runtime's cross-axis source); vertical growth wraps columns
            -- by its LEFT/RIGHT reading.
            perRow = p.debuffPerRow or 5,
            wrapV = (baseCenterEdge and ((baseCenterEdge == "TOP") and "DOWN" or "UP"))
                or ((p.debuffWrapDirection == "DOWN") and "DOWN" or "UP"),
            wrapH = (p.debuffWrapDirection == "LEFT") and "LEFT" or "RIGHT",
            offX = p.debuffOffsetX or 0,
            offY = p.debuffOffsetY or 0,
            alpha = (sel or allVis) and 1 or 0.5,
        })
    end

    -- Tiles (enabled only, mirroring the BM preview's enabled gate)
    for ti = 1, #tiles do
        local t = tiles[ti]
        if t.enabled then
            -- Selected = the edited bucket's selection OR the inherited
            -- selection (ids are globally unique across buckets).
            local sel = (dmSel == t.id and not dmInhSel)
                or (dmInhSel and dmInhSel.id == t.id) or false
            local alpha = (sel or allVis) and 1 or 0.5
            if t.type == "icons" or t.type == "square" then
                RenderRun({
                    selKey = t.id,
                    -- Tile Display values: the tile's own keys over the base (nil = inherit).
                    sv = (ns.DM_TileStyleView and ns.DM_TileStyleView(p, t)) or p,
                    count = math.min(t.cap or 3, (sel or allVis) and 4 or 2),
                    size = (t.size or 18) * tileScale,
                    spacing = t.spacing or 1,
                    pos = t.position or "top",
                    grow = t.growDirection or "CENTER",
                    -- CENTER growth: vertical seat flush with the anchored
                    -- edge (AnchorTileContainer parity -- only the growth
                    -- axis centers on the position point).
                    vAlign = (string.find(t.position or "top", "top", 1, true) and "TOP")
                        or (string.find(t.position or "top", "bottom", 1, true) and "BOTTOM")
                        or "CENTER",
                    -- Tile wrap: away from the anchored edge (position rule,
                    -- matching AnchorTileContainer).
                    perRow = t.iconsPerRow or 0,
                    wrapV = string.find(t.position or "top", "bottom", 1, true) and "UP" or "DOWN",
                    wrapH = string.find(t.position or "top", "right", 1, true) and "LEFT" or "RIGHT",
                    offX = t.offsetX or 0,
                    offY = t.offsetY or 0,
                    alpha = alpha,
                    color = (t.type == "square")
                        and (t.color or { r = 1, g = 0.35, b = 0.35, a = 1 }) or nil,
                })
            elseif t.type == "bar" then
                local fr = GetShape()
                fr._dmSel = t.id
                -- BM_PlaceBar parity: fill-axis sliders + Full pins that
                -- swap screen edges when the bar is vertical.
                local w = t.width or 60
                local hh2 = t.height or 5
                local isVert = (t.orientation or "HORIZONTAL") == "VERTICAL"
                local anchor = string.upper(t.position or "bottom")
                local fullW, fullH
                if isVert then
                    fullW, fullH = t.barFullHeight, t.barFullWidth
                else
                    fullW, fullH = t.barFullWidth, t.barFullHeight
                end
                fr:ClearAllPoints()
                if fullW and fullH then
                    fr:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
                    fr:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
                elseif fullW then
                    local vEdge = (anchor:find("BOTTOM", 1, true) and "BOTTOM")
                        or (anchor:find("TOP", 1, true) and "TOP") or ""
                    local oy = t.offsetY or 0
                    fr:SetPoint(vEdge .. "LEFT", host, vEdge .. "LEFT", 0, oy)
                    fr:SetPoint(vEdge .. "RIGHT", host, vEdge .. "RIGHT", 0, oy)
                    fr:SetHeight(isVert and w or hh2)
                elseif fullH then
                    local hEdge = (anchor:find("RIGHT", 1, true) and "RIGHT")
                        or (anchor:find("LEFT", 1, true) and "LEFT") or ""
                    local ox = t.offsetX or 0
                    fr:SetPoint("TOP" .. hEdge, host, "TOP" .. hEdge, ox, 0)
                    fr:SetPoint("BOTTOM" .. hEdge, host, "BOTTOM" .. hEdge, ox, 0)
                    fr:SetWidth(isVert and hh2 or w)
                else
                    if isVert then fr:SetSize(hh2, w) else fr:SetSize(w, hh2) end
                    fr:SetPoint(anchor, host, anchor, t.offsetX or 0, t.offsetY or 0)
                end
                local c = t.color or { r = 0.25, g = 0.8, b = 0.45 }
                local bgc = t.barBgColor or { r = 0, g = 0, b = 0 }
                fr._bgTex:SetColorTexture(bgc.r or 0, bgc.g or 0, bgc.b or 0,
                    (t.barBgOpacity or 50) / 100)
                fr._bgTex:Show()
                -- 60% sample fill along the fill axis, reverse-aware.
                local sw = (fullW and (host:GetWidth() or w)) or (isVert and hh2 or w)
                local sh = (fullH and (host:GetHeight() or hh2)) or (isVert and w or hh2)
                fr._tex:ClearAllPoints()
                if isVert then
                    local edge = t.reverseFill and "TOP" or "BOTTOM"
                    fr._tex:SetPoint(edge .. "LEFT", fr, edge .. "LEFT", 0, 0)
                    fr._tex:SetPoint(edge .. "RIGHT", fr, edge .. "RIGHT", 0, 0)
                    fr._tex:SetHeight(math.max(1, floor(sh * 0.6)))
                else
                    local edge = t.reverseFill and "RIGHT" or "LEFT"
                    fr._tex:SetPoint("TOP" .. edge, fr, "TOP" .. edge, 0, 0)
                    fr._tex:SetPoint("BOTTOM" .. edge, fr, "BOTTOM" .. edge, 0, 0)
                    fr._tex:SetWidth(math.max(1, floor(sw * 0.6)))
                end
                fr._tex:SetColorTexture(c.r or 1, c.g or 1, c.b or 1,
                    (t.barColorOpacity or 100) / 100)
                fr:SetAlpha(alpha)
                fr:Show()
            elseif t.type == "healthcolor" then
                -- Frame-wide effect: shown while selected / eyeball (BM parity)
                if sel or allVis then
                    local hc = pv._dmHC
                    if not hc then
                        -- BM parity: ARTWORK sublevel 2 over the FILL texture
                        -- only, so it tints just the filled portion.
                        hc = health:CreateTexture(nil, "ARTWORK", nil, 2)
                        local fill = health.GetStatusBarTexture
                            and health:GetStatusBarTexture()
                        hc:SetAllPoints(fill or health)
                        pv._dmHC = hc
                    end
                    local c = t.color or { r = 1, g = 0.25, b = 0.25 }
                    ns.RF_TintOverBarFill(hc, health, c.r or 1, c.g or 0.25,
                        c.b or 0.25, (t.opacity or 45) / 100)
                    hc:Show()
                end
            elseif t.type == "glow" then
                if (sel or allVis) and Glows and not pv._dmGlowUsed then
                    local gov = pv._dmGlow
                    if not gov then
                        gov = CreateFrame("Frame", nil, pv)
                        gov:SetAllPoints(pv)
                        -- Live parity: the frame-glow host sits at +15,
                        -- above the aura and text bands.
                        gov:SetFrameLevel(pv:GetFrameLevel() + 15)
                        gov:EnableMouse(false)
                        pv._dmGlow = gov
                    end
                    -- Live parity: the tile's own descriptor, the same call as the slot renderer.
                    local spec = EllesmereUI.GlowOptions.Spec(TileGlowDesc(t))
                    gov:Show()
                    Glows.StartSpecGlow(gov, spec, pv:GetWidth() or 72, pv:GetHeight() or 72, "engine", Glows.PANEL_EXTRA)
                    -- One overlay: the first qualifying glow tile wins.
                    pv._dmGlowUsed = true
                end
            end
        end
    end
    pv._dmGlowUsed = nil
end

-- Compare Profiles: one variant per Debuff Manager entry ("base", then every
-- tile id of every editing-spec bucket). The setter selects the entry in its
-- own bucket; restore puts the sidebar selection back as it was when read.
function ns.DMP_CompareVariants()
    -- Read only: DmTable() would create the table.
    local p = DmProfile()
    if not p then return nil end
    local dm = p.dmDebuff or {}
    local keys, names, buckets = { "base" }, { base = L("Base Icons") }, { base = "allspecs" }
    local function AddList(list, bucket)
        for i = 1, #(list or {}) do
            local t = list[i]
            if t.id ~= nil and not names[t.id] then
                keys[#keys + 1], names[t.id], buckets[t.id] = t.id, TileName(t), bucket
            end
        end
    end
    AddList(dm.tiles, "allspecs")
    local order = {}
    for bk in pairs(dm.specTiles or {}) do order[#order + 1] = bk end
    table.sort(order)
    for _, bk in ipairs(order) do AddList(dm.specTiles[bk].tiles, bk) end
    -- An inherited row shows its owner entry: that entry's key.
    local cur = dmInhSel and dmInhSel.id or dmSel
    if not names[cur] then cur = nil end
    local spec, sel = dmSpecSel, dmSel
    local inh = dmInhSel and { group = dmInhSel.group, id = dmInhSel.id }
    return {
        keys = keys, currentKey = cur, view = spec,
        label = function(k) return names[k] end,
        -- the Editing Spec entry a tile sits in
        group = function(k) return buckets[k] end,
        -- entries are paired by number: B's copy has A's (DMP_CompareAlign)
        byContent = function() return true end,
        -- No page refresh: Compare calls it inside its profile swap. keep: an
        -- entry the view inherits is selected there, the view stays.
        setter = function(k, keep)
            if keep and k == "base" and dmSpecSel ~= "allspecs" and not (ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true)) then
                -- a group's view holds no Base Icons: its first entry, or none
                dmSel, dmInhSel = "base", nil
                for _, x in ipairs(keys) do
                    if x ~= "base" and buckets[x] == dmSpecSel then dmSel = x; break end
                end
                return
            end
            for _, g in ipairs(keep and ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true) or {}) do
                if g == buckets[k] then
                    dmSel, dmInhSel = "base", { group = g, id = k }
                    return
                end
            end
            dmSel, dmInhSel, dmSpecSel = k, nil, buckets[k] or "allspecs"
        end,
        restore = function()
            dmSpecSel, dmSel = spec, sel
            dmInhSel = inh and { group = inh.group, id = inh.id }
        end,
    }
end

-- Compare Profiles: B's copy takes A's tile numbers (one counter for every
-- bucket); the per-spec disables follow. Writes the copy only.
do
    local function Tiles(p, bk)
        local dm = p and p.dmDebuff
        if type(dm) ~= "table" then return nil end
        if bk == "allspecs" then return dm.tiles end
        local b = type(dm.specTiles) == "table" and dm.specTiles[bk]
        return type(b) == "table" and b.tiles or nil
    end
    function ns.DMP_CompareAlign(copy, live)
        local dm, la = copy.dmDebuff, live and live.dmDebuff or {}
        if type(dm) ~= "table" then return end
        local function Same(a, b) return a.type == b.type and a.name == b.name end
        local groups, dead = {}, {}
        local buckets = { allspecs = true }
        for bk in pairs(dm.specTiles or {}) do buckets[bk] = true end
        for bk, b in pairs(la.specTiles or {}) do
            buckets[bk] = true
            for id in pairs(type(b) == "table" and b.inhDis or {}) do dead[id] = true end
        end
        local order = {}
        for bk in pairs(buckets) do order[#order + 1] = bk end
        table.sort(order)
        for i, bk in ipairs(order) do groups[i] = { a = Tiles(live, bk), b = Tiles(copy, bk), same = Same } end
        local map = EllesmereUI.CompareRenumber(groups, la.nextTileId, dead)
        for _, b in pairs(dm.specTiles or {}) do
            if type(b) == "table" and type(b.inhDis) == "table" then
                local t = {}
                for id, v in pairs(b.inhDis) do
                    if type(id) ~= "number" then t[id] = v elseif map[id] then t[map[id]] = v end
                end
                b.inhDis = t
            end
        end
    end

    -- The tiles only B has (EllesmereUI.CompareGhostTiles).
    local function Find(e)
        for _, t in ipairs(Tiles(DmProfile(), e.bucket) or {}) do if t.id == e.src.id then return t end end
    end
    EllesmereUI._compareTiles = EllesmereUI._compareTiles or {}
    local pages = EllesmereUI._compareTiles.EllesmereUIRaidFrames or {}
    EllesmereUI._compareTiles.EllesmereUIRaidFrames = pages
    -- A custom Debuff Manager (Take.Manager), brought to today's filters as its
    -- first use does.
    local function AsProfile(layer)
        local p = { dmDebuff = CopyTable(layer.dm or {}) }
        local ok, err = EllesmereUI.CompareOnProfile(ns.db, p, ns.DM_Active)
        if not ok then geterrorhandler()(err) end
        return p
    end
    local Manager = { dm = true, spec = "specDmOverrides", cond = "condDmOverrides", name = "Custom Debuff Manager",
        same = function(lb, la)
            local b, a = AsProfile(lb), AsProfile(la)
            ns.DMP_CompareAlign(b, a)
            for _, x in ipairs({ a.dmDebuff, b.dmDebuff }) do
                x.nextTileId, x._fromPreset, x.tiles = nil, nil, x.tiles or {}
                x.specTiles = x.specTiles or {}
                for bk, s in pairs(x.specTiles) do
                    s.tiles, s.inhDis = s.tiles or {}, s.inhDis or {}
                    if #s.tiles == 0 and next(s.inhDis) == nil and not s.baseOff then x.specTiles[bk] = nil end
                end
            end
            return EllesmereUI.CompareSameDeep(a.dmDebuff, b.dmDebuff)
        end,
        filters = function() return {}, {} end,
        put = function(lb) return { dm = AsProfile(lb).dmDebuff } end,
        page = "Base Icons",
        live = function(p) return type(p.dmDebuff) == "table" and { dm = p.dmDebuff } or nil end,
        view = function(l, p, a)
            p.dmDebuff = AsProfile(l).dmDebuff
            if a then ns.DMP_CompareAlign(p, a) end
        end,
        uses = function(specs, key) return ns.BM_BucketReaches(specs, key, true) end,
        -- the entries two views (B's on A's numbers) do not share or differ in
        diff = function(pb, pa)
            local out, b, a = {}, CopyTable(pb.dmDebuff), CopyTable(pa.dmDebuff)
            local names = EllesmereUI.BuildSpecBucketRoster and EllesmereUI.BuildSpecBucketRoster(nil, ns.BM2_ForeverKey) or {}
            local function Add(bk, t, kind)
                local name = TileName(t)
                out[#out + 1] = { key = t.id, bucket = bk, kind = kind,
                    text = names[bk] and EllesmereUI.Lf("%1$s: %2$s", names[bk], name) or name }
            end
            local all = { allspecs = true }
            for _, dm in ipairs({ a, b }) do for bk in pairs(dm.specTiles or {}) do all[bk] = true end end
            local function List(dm, bk)
                if bk == "allspecs" then return dm.tiles or {} end
                local s = dm.specTiles and dm.specTiles[bk]
                return s and s.tiles or {}
            end
            for bk in pairs(all) do
                local mine = {}
                for _, t in ipairs(List(a, bk)) do mine[t.id] = t end
                for _, t in ipairs(List(b, bk)) do
                    local o = mine[t.id]
                    mine[t.id] = nil
                    if not o then Add(bk, t, "b")
                    elseif not EllesmereUI.CompareSameDeep(o, t) then Add(bk, t, "changed") end
                end
                for _, t in pairs(mine) do Add(bk, t, "a") end
                -- an inherited one, or the Base Icons, switched on or off for this spec
                local sa, sb = a.specTiles and a.specTiles[bk] or {}, b.specTiles and b.specTiles[bk] or {}
                local function Switch(key, name)
                    out[#out + 1] = { key = key, bucket = bk, kind = "changed", switch = true,
                        text = EllesmereUI.Lf("%1$s: %2$s", names[bk] or bk, name) .. " (" .. L("Enabled") .. ")" }
                end
                if (sa.baseOff and true or false) ~= (sb.baseOff and true or false) then Switch("base", L("Base Icons")) end
                local da, db, seen = sa.inhDis or {}, sb.inhDis or {}, {}
                for _, dis in ipairs({ da, db }) do
                    for id in pairs(dis) do
                        if not seen[id] and (da[id] and true or false) ~= (db[id] and true or false) then
                            seen[id] = true
                            local name
                            for gk in pairs(all) do
                                for _, dm in ipairs({ a, b }) do
                                    for _, t in ipairs(List(dm, gk)) do if t.id == id then name = name or TileName(t) end end
                                end
                            end
                            if name then Switch(id, name) end
                        end
                    end
                end
            end
            -- the filters of the Base Icons
            for _, dm in ipairs({ a, b }) do dm.tiles, dm.specTiles, dm.nextTileId, dm._fromPreset = nil, nil, nil, nil end
            if not EllesmereUI.CompareSameDeep(a, b) then
                out[#out + 1] = { key = "base", bucket = "allspecs", kind = "changed", text = L("Base Icons") }
            end
            return out
        end,
        changes = function(l, base, _, a)
            local own, def, out, num = AsProfile(l).dmDebuff, AsProfile(base).dmDebuff, {}, {}
            local function Each(dm, fn)
                for _, t in ipairs(dm.tiles or {}) do fn(t) end
                for _, s in pairs(dm.specTiles or {}) do for _, t in ipairs(s.tiles or {}) do fn(t) end end
            end
            -- the default's entries by the numbers A's page knows them under
            local x = a and { dmDebuff = CopyTable(def) } or nil
            if x then
                Each(x.dmDebuff, function(t) t._raw = t.id end)
                ns.DMP_CompareAlign(x, a)
                Each(x.dmDebuff, function(t) num[t._raw] = t.id end)
            end
            local mine, seen = {}, {}
            Each(own, function(t) mine[t.id] = t end)
            Each(def, function(t)
                local o, kind = mine[t.id], nil
                if not (o and o.type == t.type) then kind = "removed"
                else
                    seen[t.id] = true
                    if not EllesmereUI.CompareSameDeep(o, t) then kind = "changed" end
                end
                if kind then out[#out + 1] = { kind = kind, name = TileName(t), key = num[t.id] or t.id } end
            end)
            for id, t in pairs(mine) do if not seen[id] then out[#out + 1] = { kind = "added", name = TileName(t) } end end
            -- the filters of the Base Icons
            for _, dm in ipairs({ own, def }) do dm.tiles, dm.specTiles, dm.nextTileId, dm._fromPreset = nil, nil, nil, nil end
            if not EllesmereUI.CompareSameDeep(own, def) then out[#out + 1] = { kind = "changed", name = L("Base Icons"), key = "base" } end
            return out
        end }
    pages["Debuff Manager"] = {
        title = "New indicators", new = "New indicator", keep = { nextTileId = true }, after = DmApply, manager = Manager,
        entries = function(p)
            local out = {}
            local function Add(bk, group)
                for _, t in ipairs(Tiles(p, bk) or {}) do
                    if t.id ~= nil then out[#out + 1] = { key = t.id, bucket = bk, src = t, name = TileName(t), group = group } end
                end
            end
            Add(dmSpecSel)
            for _, g in ipairs(ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true) or {}) do
                local info = ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO[g]
                Add(g, info and L(info.name) or g)
            end
            return out
        end,
        face = function(t)
            local head = L(TYPE_NAMES[t.type] or t.type)
            if t.type == "icons" or t.type == "square" or t.type == "bar" then
                head = head .. ", " .. L(POS_VALUES[t.position or "top"] or "")
            end
            return TileFaceTexture(t), { head, TileSubtitle(t) }
        end,
        has = function(e) return Find(e) ~= nil end,
        add = function(e)
            local id = e.src.id
            local t = not Find(e) and ns.DM_AddTile(e.src.type, e.bucket)
            if not t then return end
            for k in pairs(t) do t[k] = nil end
            for k, v in pairs(CopyTable(e.src)) do t[k] = v end
            local dm = DmTable()
            dm.nextTileId = max(dm.nextTileId or 1, id + 1)
        end,
    }
end

function ns.DMP_BuildPage(pageName, parent, yOffset)
    -- A Compare hidden build: the selected entry's rows on `parent`, with
    -- none of the page's live parts (root, preview, override prelude, undo view).
    if EllesmereUI._comparePrebuild then
        local fontPath = (EllesmereUI.GetFontPath("raidFrames")) or "Fonts\\FRIZQT__.TTF"
        if dmSel ~= "base" then
            local list = ns.DM_BucketTiles and ns.DM_BucketTiles(dmSpecSel) or {}
            for i = 1, #list do
                if list[i].id == dmSel then return math.abs(BuildTileDetail(parent, fontPath, list[i]) or 0) end
            end
            return 0
        end
        return math.abs(BuildBaseDetailDM(parent, fontPath) or 0)
    end
    local scrollFrame = EllesmereUI._scrollFrame
    if not scrollFrame then return 0 end
    local fontPath = (EllesmereUI.GetFontPath("raidFrames")) or "Fonts\\FRIZQT__.TTF"
    local PP = EllesmereUI.PanelPP

    local parentW = scrollFrame:GetWidth()
    -- Compare Profiles' preview banner covers the page's top
    local cmpTop = EllesmereUI.ComparePreviewTop and EllesmereUI.ComparePreviewTop() or 0
    local fullH = scrollFrame:GetHeight() - cmpTop
    local sidebarW = floor(parentW * 0.28)
    local leftW = parentW - sidebarW

    -- The refreshers this render registers replace the previous render's (it
    -- may run outside a page pass: the deferred renders of a cache restore).
    EllesmereUI._BeginRootRender("rf.dm")
    -- One root for the session (the options page pool): every render dresses
    -- it again; its reset is the previous render's teardown.
    local outerRoot = PoolKept(ns, "dmRoot", "Frame", scrollFrame)
    outerRoot:SetAllPoints(scrollFrame)
    if cmpTop > 0 then outerRoot:SetPoint("TOPLEFT", scrollFrame, "TOPLEFT", 0, -cmpTop) end
    outerRoot:SetFrameLevel(scrollFrame:GetFrameLevel() + 5)
    if ns._dmAddPopup then ns._dmAddPopup:Hide() end
    if EllesmereUI._pickMenu then EllesmereUI._pickMenu:Hide() end
    ns._dmRoot = outerRoot

    -- Override-session gate: heals a stale Debuff Manager layer FIRST (so
    -- the page content below renders the edited group's fork) and reports
    -- the full-page overlay to build at the end. nil = normal page.
    local dmOverlayState = EllesmereUI.SpecOverrides_DmPagePrelude() or nil

    local dm = DmTable()

    -- Editing-spec bucket sanity: stale/unknown keys reset to All Specs.
    if dmSpecSel ~= "allspecs"
        and not (ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO[dmSpecSel])
        and not (type(dmSpecSel) == "string" and dmSpecSel:match("^spec%d")) then
        dmSpecSel = "allspecs"
    end
    -- WoW Forever lists All Specs and one row per class, keyed to the bucket
    -- that class renders now: a group view resets to All Specs and a spec
    -- view follows its class's current bucket (it moves with the profile and
    -- when that bucket loses its last tile, per-spec disable or Base Icons off).
    if EllesmereUI.IS_FOREVER and dmSpecSel ~= "allspecs" then
        local m = type(dmSpecSel) == "string" and dmSpecSel:match("^spec(%d+)$")
        local cls = m and EllesmereUI.SpecClassOf(tonumber(m))
        dmSpecSel = (cls and ns.DM_ForeverKey and ns.DM_ForeverKey(cls)) or "allspecs"
    end
    local tiles = (ns.DM_BucketTiles and ns.DM_BucketTiles(dmSpecSel)) or {}

    -- Group buckets this view inherits from (concrete "spec<ID>" views
    -- only): their tiles lead the sidebar as read-only rows.
    local inhGroups = ns.BM_InheritedGroupsFor and ns.BM_InheritedGroupsFor(dmSpecSel, true) or nil

    -- The Base Icons grid is an All Specs indicator: OWN in the All Specs
    -- view, INHERITED (read-only, per-spec disable pill) in concrete spec
    -- views, absent from the other group views like any All Specs tile.
    local baseOwn = (dmSpecSel == "allspecs")
    local baseInherited = (inhGroups ~= nil)
    local allSpecsName = (ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO.allspecs)
        and L(ns.BM_GROUP_BUCKET_INFO.allspecs.name) or L("All Specs")

    -- Inherited selection: resolve against the owning group's bucket; drop
    -- it when the view no longer inherits that group or the tile is gone.
    -- id "base" = the inherited Base Icons grid (concrete spec views only).
    local inhSelTile = nil
    local inhSelBase = false
    if dmInhSel and inhGroups then
        if dmInhSel.id == "base" then
            inhSelBase = (dmInhSel.group == "allspecs")
        else
            for gi = 1, #inhGroups do
                if inhGroups[gi] == dmInhSel.group then
                    local gl = ns.DM_BucketTiles and ns.DM_BucketTiles(dmInhSel.group)
                    for i = 1, #(gl or {}) do
                        if gl[i].id == dmInhSel.id then inhSelTile = gl[i] break end
                    end
                    break
                end
            end
        end
    end
    if not (inhSelTile or inhSelBase) then dmInhSel = nil end

    -- Validate selection.
    if dmSel ~= "base" then
        local found = false
        for i = 1, #tiles do
            if tiles[i].id == dmSel then found = true break end
        end
        if not found then dmSel = "base" end
    end
    -- "base" in a concrete spec view IS the inherited base grid.
    if dmSel == "base" and not dmInhSel and baseInherited then
        dmInhSel = { group = "allspecs", id = "base" }
        inhSelBase = true
    end
    -- Undo: the detail rows edit the selected tile or the Base Icons grid; a
    -- step keeps this selection and undo selects it again (EllesmereUI._UndoView).
    do
        local spec, sel = dmSpecSel, dmSel
        local inh = dmInhSel and { group = dmInhSel.group, id = dmInhSel.id }
        local tok, name
        if inh then
            tok = "i:" .. tostring(inh.group) .. ":" .. tostring(inh.id)
            name = inhSelTile and TileName(inhSelTile) or L("Base Icons")
        else
            tok = tostring(sel)
            name = L("Base Icons")
            for i = 1, #tiles do
                if tiles[i].id == sel then name = TileName(tiles[i]) break end
            end
        end
        EllesmereUI._UndoView(tostring(spec) .. "|" .. tok, function()
            dmSpecSel, dmSel = spec, sel
            dmInhSel = inh and { group = inh.group, id = inh.id }
        end, name)
    end

    local p = DmProfile()
    if not p then EllesmereUI._EndRootRender("rf.dm"); return 0 end
    -- Compare Profiles: the getters below read the other profile while it shows.
    EllesmereUI.CompareRebind(function() p = DmProfile() or p end)

    -- No header bar (matches the redesigned Buff Manager page): content
    -- starts at the top of the viewport.
    local root = CreateFrame("Frame", nil, outerRoot)
    root:SetPoint("TOPLEFT", outerRoot, "TOPLEFT", 0, 0)
    root:SetPoint("BOTTOMRIGHT", outerRoot, "BOTTOMRIGHT", 0, 0)
    root:SetFrameLevel(outerRoot:GetFrameLevel() + 1)
    local visibleH = fullH

    -------------------------------------------------------------------
    --  RIGHT SIDEBAR (full visible height, own scroll, dark bg)
    -------------------------------------------------------------------
    local sidebarOuter = CreateFrame("Frame", nil, root)
    sidebarOuter:SetSize(sidebarW, visibleH)
    sidebarOuter:SetPoint("TOPRIGHT", root, "TOPRIGHT", 0, -1)
    sidebarOuter:SetFrameLevel(root:GetFrameLevel() + 1)
    local sbBg = sidebarOuter:CreateTexture(nil, "BACKGROUND")
    sbBg:SetAllPoints()
    sbBg:SetColorTexture(0, 0, 0, 0.25)

    local sidebarScroll = CreateFrame("ScrollFrame", nil, sidebarOuter)
    sidebarScroll:SetAllPoints()
    sidebarScroll:SetFrameLevel(sidebarOuter:GetFrameLevel() + 1)
    local sidebarChild = CreateFrame("Frame", nil, sidebarScroll)
    sidebarChild:SetWidth(sidebarW)
    sidebarScroll:SetScrollChild(sidebarChild)
    sidebarScroll:EnableMouseWheel(true)
    sidebarScroll:SetScript("OnMouseWheel", function(self, delta)
        if EllesmereUI._ShiftWheelScale(delta) then return end
        local scroll = self:GetVerticalScroll()
        local maxS = max(0, sidebarChild:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(max(0, math.min(maxS, scroll - delta * 30)))
    end)

    local tileY = 0
    -- A sidebar tile with its Compare Profiles count (opts.cmpKey: the
    -- entry's key, as DMP_CompareVariants names it).
    local function Tile(y, opts)
        local h, tile = EllesmereUI.BuildManagerTile(sidebarChild, y, opts)
        if EllesmereUI.CompareTile then
            EllesmereUI.CompareTile(tile, "EllesmereUIRaidFrames", "Debuff Manager", opts.cmpKey)
        end
        return h
    end

    -- Pinned Base Icons tile (All Specs view): undeletable, no toggle (an
    -- empty grid is expressed through the filters).
    if baseOwn then
        tileY = tileY - Tile(tileY, {
            width = sidebarW, fontPath = fontPath,
            icon = SampleDebuffTexture(1),
            title = L("Base Icons"),
            posText = "(" .. L(POS_VALUES[p.debuffPosition or "bottomright"] or "") .. ")",
            subtitle = L("The standard debuff grid"),
            cmpKey = "base",
            selected = (dmSel == "base" and not dmInhSel),
            enabled = true,
            onSelect = function()
                dmSel = "base"
                dmInhSel = nil
                EllesmereUI:RefreshPage(true)
            end,
        })
    elseif baseInherited then
        -- Concrete spec view: the All Specs base grid as an INHERITED row
        -- (read-only here; the pill is this spec's own on/off).
        local disHere = ns.DM_BaseDisabled and ns.DM_BaseDisabled(dmSpecSel)
        tileY = tileY - Tile(tileY, {
            width = sidebarW, fontPath = fontPath,
            icon = SampleDebuffTexture(1),
            title = L("Base Icons"),
            posText = "(" .. L(POS_VALUES[p.debuffPosition or "bottomright"] or "") .. ")",
            subtitle = allSpecsName,
            cmpKey = "base",
            inheritedTooltip = EllesmereUI.Lf("Inherited from %1$s. Editable only there.", allSpecsName),
            selected = inhSelBase,
            enabled = (not disHere) and true or false,
            showToggle = true,
            onSelect = function()
                dmInhSel = { group = "allspecs", id = "base" }
                EllesmereUI:RefreshPage(true)
            end,
            onToggle = DmStep("Enabled", L("Base Icons"), function()
                ns.DM_SetBaseDisabled(dmSpecSel, not ns.DM_BaseDisabled(dmSpecSel))
                DmApply()
                EllesmereUI:RefreshPage(true)
            end),
        })
    end

    -- INHERITED group tiles lead concrete spec views: read-only here (edit
    -- them in their group); the pill toggles ONLY this spec's enable.
    if inhGroups then
        for gi = 1, #inhGroups do
            local gkey = inhGroups[gi]
            local ginfo = ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO[gkey]
            local gname = ginfo and L(ginfo.name) or gkey
            local gl = (ns.DM_BucketTiles and ns.DM_BucketTiles(gkey)) or {}
            for i = 1, #gl do
                local t = gl[i]
                local posText
                if t.type == "icons" or t.type == "square" or t.type == "bar" then
                    posText = "(" .. L(POS_VALUES[t.position or "top"] or "") .. ")"
                end
                local disHere = ns.DM_InhDisabled and ns.DM_InhDisabled(dmSpecSel, t.id)
                tileY = tileY - Tile(tileY, {
                    width = sidebarW, fontPath = fontPath,
                    icon = TileFaceTexture(t),
                    title = TileName(t),
                    posText = posText,
                    subtitle = gname,
                    cmpKey = t.id,
                    inheritedTooltip = EllesmereUI.Lf("Inherited from %1$s. Editable only there.", gname),
                    selected = (dmInhSel and dmInhSel.group == gkey
                        and dmInhSel.id == t.id) and true or false,
                    -- Pill = the PER-SPEC enable only; a group-level disable
                    -- dims the tile instead (the pill must never look dead).
                    dimmed = not t.enabled or nil,
                    enabled = (not disHere) and true or false,
                    showToggle = true,
                    onSelect = function()
                        dmInhSel = { group = gkey, id = t.id }
                        EllesmereUI:RefreshPage(true)
                    end,
                    onToggle = DmStep("Enabled", TileName(t), function()
                        ns.DM_SetInhDisabled(dmSpecSel, t.id,
                            not ns.DM_InhDisabled(dmSpecSel, t.id))
                        DmApply()
                        EllesmereUI:RefreshPage(true)
                    end),
                })
            end
        end
    end

    -- Tile list (BM tile parity: icon face, type title, gray position
    -- suffix, routed-filters subtitle, pill toggle, atlas delete)
    for i = 1, #tiles do
        local t = tiles[i]
        local posText
        if t.type == "icons" or t.type == "square" or t.type == "bar" then
            posText = "(" .. L(POS_VALUES[t.position or "top"] or "") .. ")"
        end
        tileY = tileY - Tile(tileY, {
            width = sidebarW, fontPath = fontPath,
            icon = TileFaceTexture(t),
            -- User-typed name over the type-name default. Display-only
            -- (additive key; DM_CfgFP serializes explicit fields, so a
            -- rename never re-declares containers).
            title = TileName(t),
            posText = posText,
            -- Live: filter and Match Mode clicks refresh without a rebuild.
            subtitleFn = function() return TileSubtitle(t) end,
            cmpKey = t.id,
            selected = (dmSel == t.id and not dmInhSel),
            enabled = t.enabled and true or false,
            showToggle = true,
            onSelect = function()
                dmSel = t.id
                dmInhSel = nil
                EllesmereUI:RefreshPage(true)
            end,
            -- Right-click: copy this tile into another editing-spec bucket
            -- (full clone, fresh id; the source stays).
            onContext = function(tileFrame)
                if not EllesmereUI.ShowPickMenu then return end
                EllesmereUI.ShowPickMenu(tileFrame, {
                    title = L("Add To"),
                    fontPath = fontPath,
                    items = EllesmereUI.SpecBucketMenuItems(dmSpecSel, nil, ns.DM_ForeverKey),
                    onPick = DmStep("Add To", TileName(t), function(key)
                        if ns.DM_CopyTile and ns.DM_CopyTile(t, key) then
                            DmApply()
                            EllesmereUI:RefreshPage(true)
                        end
                    end),
                })
            end,
            onToggle = DmStep("Enabled", TileName(t), function(v)
                t.enabled = v and true or false
                DmApply()
                EllesmereUI:RefreshPage(true)
            end),
            editTooltip = L("Rename Indicator"),
            onEdit = function()
                local cur = TileName(t)
                EllesmereUI:ShowInputPopup({
                    title = L("Rename Indicator"),
                    message = L("Enter a new name for this indicator:"),
                    placeholder = cur,
                    allowEmpty = true,
                    confirmText = L("Rename"),
                    cancelText = L("Cancel"),
                    onConfirm = DmStep("Rename Indicator", cur, function(text)
                        text = text and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
                        -- Empty reverts to the type-name default.
                        t.name = (text ~= "") and text or nil
                        EllesmereUI:RefreshPage(true)
                    end),
                })
            end,
            onDelete = function()
                EllesmereUI:ShowConfirmPopup({
                    title = L("Delete Indicator"),
                    message = L("Delete this indicator? Its settings are removed from the profile."),
                    confirmText = L("Delete"),
                    cancelText = L("Cancel"),
                    onConfirm = DmStep("Delete Indicator", TileName(t), function()
                        if ns.DM_DeleteTile then ns.DM_DeleteTile(t.id) end
                        if dmSel == t.id then dmSel = "base" end
                        DmApply()
                        EllesmereUI:RefreshPage(true)
                    end),
                })
            end,
        })
    end

    -- Compare Profiles: the tiles only the other profile has
    if EllesmereUI.CompareGhostTiles then
        tileY = EllesmereUI.CompareGhostTiles(sidebarChild, tileY, { width = sidebarW, fontPath = fontPath })
    end

    -------------------------------------------------------------------
    --  "Add New" button at bottom of sidebar tiles (BM parity: green
    --  accent button + dark type-picker popup on the BM popup chrome)
    -------------------------------------------------------------------
    local ADD_BTN_H = 30
    local ADD_BTN_PAD = 10
    do
        local btnW = floor(sidebarW * 0.6)
        local addBtn = CreateFrame("Button", nil, sidebarChild)
        addBtn:SetSize(btnW, ADD_BTN_H)
        addBtn:SetPoint("TOP", sidebarChild, "TOPLEFT", floor(sidebarW / 2), tileY - ADD_BTN_PAD)
        addBtn:SetFrameLevel(sidebarChild:GetFrameLevel() + 1)

        local accentColor = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
        local addBg = addBtn:CreateTexture(nil, "BACKGROUND")
        addBg:SetAllPoints()
        addBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
        EllesmereUI.RoundBody(addBtn, addBg)

        local addLabel = addBtn:CreateFontString(nil, "OVERLAY")
        -- Drop shadow via the shadow FontObject, primed BEFORE SetFont
        -- (SetShadowOffset alone does not render).
        EllesmereUI.PrimeFontShadow(addLabel, true)
        addLabel:SetFont(fontPath, 12, "")
        addLabel:SetPoint("CENTER")
        addLabel:SetText(L("Add New"))
        addLabel:SetTextColor(1, 1, 1)
        EllesmereUI.DimInPreview(addBtn)

        addBtn:SetScript("OnEnter", function()
            addBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1)
        end)
        addBtn:SetScript("OnLeave", function()
            addBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
        end)

        addBtn:SetScript("OnClick", function(self)
            -- Toggle popup (BM Add New popup parity: label + dropdown +
            -- accent Create button on the same chrome and metrics)
            local popup = ns._dmAddPopup
            if popup and popup:IsShown() then popup:Hide(); return end

            if not popup then
                local POPUP_W = 220
                local POPUP_PAD = 10
                local ROW_H2 = 30
                local LABEL_H = 14
                local LBL_GAP = 4   -- label to dropdown
                local DD_GAP = 11   -- dropdown to next label/button

                popup = CreateFrame("Frame", nil, UIParent)
                popup:Hide()  -- start hidden so Show() triggers OnShow
                popup:SetFrameStrata("DIALOG")
                popup:SetFrameLevel(200)
                popup:SetSize(POPUP_W, POPUP_PAD
                    + 2 * (LABEL_H + LBL_GAP + ROW_H2 + DD_GAP)
                    + ROW_H2 + POPUP_PAD)
                popup:EnableMouse(true)
                popup:SetClampedToScreen(true)

                local bg = popup:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
                EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.2, bg)

                -- Pending filter picks for the new tile (wiped on hide)
                popup._dmFilters = {}

                -- Auto-close when clicking outside (but not on a child
                -- dropdown's open menu)
                popup:SetScript("OnShow", function(p2)
                    p2:SetScript("OnUpdate", function(m)
                        if not self:IsMouseOver() and not m:IsMouseOver() then
                            local tDD = m._indDD
                            if tDD and tDD._ddMenu and tDD._ddMenu:IsShown() and tDD._ddMenu:IsMouseOver() then return end
                            local fDD = m._fltDD
                            if fDD and fDD._ddMenu and fDD._ddMenu:IsShown() and fDD._ddMenu:IsMouseOver() then return end
                            if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then
                                m:Hide()
                            end
                        end
                    end)
                end)
                popup:SetScript("OnHide", function(p2)
                    p2:SetScript("OnUpdate", nil)
                    if p2._dmFilters then wipe(p2._dmFilters) end
                    if p2._fltDDRefresh then p2._fltDDRefresh() end
                end)

                local py = -POPUP_PAD
                local ddW = POPUP_W - POPUP_PAD * 2

                -- Filters label + checkbox dropdown (identical items to the
                -- tile Filters dropdown; picks become the new tile's routed
                -- filters at Create)
                local fltLbl = popup:CreateFontString(nil, "OVERLAY")
                fltLbl:SetFont(fontPath, 11, "")
                fltLbl:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
                fltLbl:SetText(L("Filters"))
                fltLbl:SetTextColor(1, 1, 1, 0.6)
                py = py - LABEL_H - LBL_GAP

                -- Same two-lane item list as the tile Filters dropdown; picks
                -- pend in popup._dmFilters (show keys plain, hide keys with a
                -- "neg_" prefix; the pinned All/Has Duration keys ride the
                -- plain lane) and become the new tile's claim/neg/all/
                -- hasDuration at Create.
                local pend = popup._dmFilters
                local fltDD, fltDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    popup, ddW, popup:GetFrameLevel() + 2,
                    TILE_LANE_ITEMS,
                    function(k, neg)
                        if neg then return pend["neg_" .. k] and true or false end
                        return pend[k] and true or false
                    end,
                    function(k, v, neg)
                        if k == TILE_CA_ALL or k == TILE_CA_DUR then
                            -- Independent bits (All Debuffs / Has Duration modifier).
                            pend[k] = v and true or nil
                            return
                        end
                        if k == "dispel_you" or k == "dispel_typed" then
                            -- ONE dispel category (flavors mutually exclusive
                            -- across rows AND lanes, base-dropdown parity).
                            pend.dispel_you, pend.dispel_typed = nil, nil
                            pend.neg_dispel_you, pend.neg_dispel_typed = nil, nil
                            if v then pend[(neg and "neg_" or "") .. k] = true end
                            return
                        end
                        if k == "nonplayer" or k == "anyplayer" then
                            -- ONE nonplayer category, the same way.
                            pend.nonplayer, pend.anyplayer = nil, nil
                            pend.neg_nonplayer, pend.neg_anyplayer = nil, nil
                            if v then pend[(neg and "neg_" or "") .. k] = true end
                            return
                        end
                        -- Two-lane pend write: checking one lane clears the other.
                        if neg then
                            pend["neg_" .. k] = v and true or nil
                            if v then pend[k] = nil end
                        else
                            pend[k] = v and true or nil
                            if v then pend["neg_" .. k] = nil end
                        end
                    end,
                    nil, 12, nil, nil, nil, { undo = false })
                fltDD:SetSize(ddW, ROW_H2)
                fltDD:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
                popup._fltDD = fltDD
                popup._fltDDRefresh = fltDDRefresh
                py = py - ROW_H2 - DD_GAP

                local indLbl = popup:CreateFontString(nil, "OVERLAY")
                indLbl:SetFont(fontPath, 11, "")
                indLbl:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
                indLbl:SetText(L("Indicator"))
                indLbl:SetTextColor(1, 1, 1, 0.6)
                py = py - LABEL_H - LBL_GAP

                local indDD = EllesmereUI.BuildDropdownControl(
                    popup, ddW, popup:GetFrameLevel() + 2,
                    TYPE_NAMES, TYPE_ORDER,
                    function() return dmSelType end,
                    function(v) dmSelType = v end)
                -- The popup's own choice, nothing saved: no undo step.
                indDD._undoView = true
                indDD:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
                popup._indDD = indDD
                py = py - ROW_H2 - DD_GAP

                local accentColor = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
                local cBtn = CreateFrame("Button", nil, popup)
                cBtn:SetSize(ddW, ROW_H2)
                cBtn:SetPoint("TOPLEFT", popup, "TOPLEFT", POPUP_PAD, py)
                cBtn:SetFrameLevel(popup:GetFrameLevel() + 1)
                local cBg = cBtn:CreateTexture(nil, "BACKGROUND")
                cBg:SetAllPoints()
                cBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8)
                EllesmereUI.RoundBody(cBtn, cBg)
                local cTx = cBtn:CreateFontString(nil, "OVERLAY")
                cTx:SetPoint("CENTER")
                cTx:SetFont(fontPath, 12, "")
                cTx:SetText(L("Create"))
                cTx:SetTextColor(1, 1, 1)
                cBtn:SetScript("OnEnter", function() cBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 1) end)
                cBtn:SetScript("OnLeave", function() cBg:SetColorTexture(accentColor.r, accentColor.g, accentColor.b, 0.8) end)
                cBtn:SetScript("OnClick", DmStep("Add New", false, function()
                    -- Snapshot picks BEFORE Hide (hide wipes the pending set)
                    local picked, negPicked = {}, nil
                    local caAll = popup._dmFilters[TILE_CA_ALL] and true or false
                    local caDur = popup._dmFilters[TILE_CA_DUR] and true or false
                    local mode, npPick
                    for k in pairs(popup._dmFilters) do
                        if k ~= TILE_CA_ALL and k ~= TILE_CA_DUR then
                            local cat, isNeg = k, false
                            if cat:sub(1, 4) == "neg_" then
                                cat = cat:sub(5)
                                isNeg = true
                            end
                            if cat == "dispel_you" then cat = "dispel"; mode = "you"
                            elseif cat == "dispel_typed" then cat = "dispel"; mode = "typed"
                            elseif cat == "nonplayer" or cat == "anyplayer" then npPick = cat; cat = "nonplayer" end
                            if isNeg then
                                negPicked = negPicked or {}
                                negPicked[cat] = true
                            else
                                picked[cat] = true
                            end
                        end
                    end
                    local t = ns.DM_AddTile and ns.DM_AddTile(dmSelType, dmSpecSel)
                    popup:Hide()
                    if t then
                        if mode then
                            local dm2 = DmTable()
                            if dm2 then dm2.dispelMode = mode end
                        end
                        if npPick then
                            local dm2 = DmTable()
                            if dm2 then dm2.nonplayerMode = (npPick == "anyplayer") and "any" or nil end
                        end
                        -- Every tile type takes the full picked set now
                        -- (effect tiles run one slot per category).
                        if not t.claim then t.claim = {} end
                        for cat in pairs(picked) do t.claim[cat] = true end
                        if negPicked then t.neg = negPicked end
                        if caAll then t.all = true end
                        if caDur then t.hasDuration = true end
                        dmSel = t.id
                        dmInhSel = nil
                        DmApply()
                        EllesmereUI:RefreshPage(true)
                    end
                end))

                ns._dmAddPopup = popup
            end

            -- Position below the Add New button, centered on sidebar
            popup:ClearAllPoints()
            local sc = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
            popup:SetScale(sc)
            popup:SetPoint("TOP", self, "BOTTOM", 0, -12)
            popup:Show()
        end)
        tileY = tileY - ADD_BTN_PAD - ADD_BTN_H - ADD_BTN_PAD
    end

    -- Override list (BM parity; builder lives in the Buff Manager file).
    tileY = ns.BM_BuildOverrideList(sidebarChild, tileY, sidebarW, fontPath, "dm", visibleH)

    sidebarChild:SetHeight(max(10, math.abs(tileY)))

    -------------------------------------------------------------------
    --  LEFT COLUMN (72%): fixed top (preview band + Editing Spec section
    --  + accent title) + scrollable settings below -- a clone of the BM
    --  page's left column, band split 65/35 like the BM's.
    -------------------------------------------------------------------
    -- (other: a Compare Profiles preview builds it from the other profile, with
    -- the entry only that one has selected)
    local function LeftColumn(other)
    local tiles, inhSelTile, inhSelBase = tiles, inhSelTile, inhSelBase
    if other then
        tiles, inhSelTile, inhSelBase = ns.DM_BucketTiles and ns.DM_BucketTiles(dmSpecSel) or {}, nil, false
    end
    -- a custom manager's preview, read only as a whole: an inherited entry
    -- shows its settings too
    local selTile
    if EllesmereUI.ComparePreviewManager and EllesmereUI.ComparePreviewManager() then
        selTile, inhSelTile, inhSelBase = inhSelTile, nil, false
    end
    local PAD = 20
    local leftFixed = CreateFrame("Frame", nil, root)
    leftFixed:SetSize(leftW, 10) -- height set after content
    leftFixed:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    local ly = 0

    local pvSplitW = floor(leftW * 0.65)
    local specSplitW = leftW - pvSplitW

    -- Preview: the shared health-bar replica in replica-only mode; the DM
    -- renderer draws the base grid + tiles on it. Centered in the LEFT 65%
    -- (the Editing Spec section owns the right 35%).
    local ovRaid, ovParty = ns.BM_PreviewOverrideTips("dm")
    local pvFrame, sectionH, PV_SCALE = ns.BM_BuildSimplePreview(leftFixed, p, fontPath, PP, pvSplitW / 2, -PAD,
        { party = ns.BM_PreviewIsParty(), styleToggle = true, kitAuras = "debuffs",
          overrideTips = { raid = ovRaid, party = ovParty } })
    ns._dmPreviewFrame = pvFrame
    pvFrame._dmFontPath = fontPath
    -- Hold to Peek at an entry the other profile lacks
    local peekGone = EllesmereUI.ComparePeekGone and EllesmereUI.ComparePeekGone()
    if peekGone then pvFrame:SetAlpha(0.35) end

    -- Eyeball toggle: show all tiles at full opacity (BM parity)
    do
        local EYE_VIS = EllesmereUI.EYE_VISIBLE_ICON
        local EYE_INVIS = EllesmereUI.EYE_INVISIBLE_ICON
        ns._dmAllVisible = ns._dmAllVisible or false

        local eyeBtn = CreateFrame("Button", nil, leftFixed)
        eyeBtn:SetSize(26, 26)
        eyeBtn:SetPoint("LEFT", pvFrame, "RIGHT", 18 / PV_SCALE, 0)
        eyeBtn:SetFrameLevel(leftFixed:GetFrameLevel() + 5)

        local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
        eyeTex:SetAllPoints()
        eyeTex:SetTexture(ns._dmAllVisible and EYE_INVIS or EYE_VIS)
        EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)

        eyeBtn:SetScript("OnClick", function()
            ns._dmAllVisible = not ns._dmAllVisible
            eyeTex:SetTexture(ns._dmAllVisible and EYE_INVIS or EYE_VIS)
            if ns.DMP_RefreshPreview then ns.DMP_RefreshPreview() end
        end)
        eyeBtn:SetScript("OnEnter", function(self)
            EllesmereUI.SetGlyphAlpha(self, 0.7)
            EllesmereUI.ShowWidgetTooltip(self, "Toggle All Indicators")
        end)
        eyeBtn:SetScript("OnLeave", function(self)
            EllesmereUI.SetGlyphAlpha(self, 0.4)
            EllesmereUI.HideWidgetTooltip()
        end)
    end

    -------------------------------------------------------------------
    --  EDITING SPEC (right 35% of the band, BM parity): the group
    --  buckets lead, then every spec in the game as its own "spec<ID>"
    --  bucket -- healer specs included (the DM has no healer-key legacy).
    -------------------------------------------------------------------
    do
        local splitDiv = leftFixed:CreateTexture(nil, "ARTWORK")
        splitDiv:SetWidth(1)
        splitDiv:SetPoint("TOP", leftFixed, "TOPLEFT", pvSplitW, ly - 10)
        splitDiv:SetPoint("BOTTOM", leftFixed, "TOPLEFT", pvSplitW, ly - sectionH + 10)
        splitDiv:SetColorTexture(1, 1, 1, 0.08)

        local specCenterX = pvSplitW + specSplitW / 2
        -- Roster shared with the right-click "Add To" menu (the menu
        -- rebuilds it lazily per open).
        local specDDValues, specDDOrder, specDDIcons = EllesmereUI.BuildSpecBucketRoster(nil, ns.DM_ForeverKey)
        specDDValues._menuOpts = {
            maxHeight = 300,
            icon = function(key) return specDDIcons[key] end,
        }

        local groupH = 14 + 7 + 30
        local groupTopY = ly - (sectionH - groupH) / 2
        local specLabel = leftFixed:CreateFontString(nil, "OVERLAY")
        specLabel:SetFont(fontPath, 12, "")
        specLabel:SetPoint("TOP", leftFixed, "TOPLEFT", specCenterX, groupTopY)
        specLabel:SetJustifyH("CENTER")
        specLabel:SetText(L("Editing Spec"))
        specLabel:SetTextColor(1, 1, 1, 0.75)

        local specDDW = specSplitW - PAD - 50
        local specDD = EllesmereUI.BuildDropdownControl(
            leftFixed, specDDW, leftFixed:GetFrameLevel() + 2,
            specDDValues, specDDOrder,
            function() return dmSpecSel or "allspecs" end,
            function(v)
                dmSpecSel = v
                dmSel = "base"
                dmInhSel = nil
                if EllesmereUI.ComparePreviewSpec and EllesmereUI.ComparePreviewSpec() then return end
                EllesmereUI:RefreshPage(true)
            end)
        -- Switches the view only: no undo step (a step keeps its own view).
        specDD._undoView = true
        specDD:SetPoint("TOP", specLabel, "BOTTOM", 0, -7)
        -- Compare Profiles: each spec counts its differing entries
        if EllesmereUI.CompareGroupMenu then
            EllesmereUI.CompareGroupMenu(specDD, "EllesmereUIRaidFrames", "Debuff Manager", specDDValues._menuOpts)
        end
        -- a previewed tile the other profile keeps in another group
        local fromGroup = other and EllesmereUI.ComparePreviewGroup()
        if fromGroup then
            local c = EllesmereUI.COMPARE_RGB
            local fromFS = EllesmereUI.MakeFont(leftFixed, 11, nil, c[1], c[2], c[3], 1)
            fromFS:SetPoint("TOP", specDD, "BOTTOM", 0, -6)
            fromFS:SetText(EllesmereUI.Lf("Preview from %1$s", fromGroup))
        end
        if EllesmereUI.ComparePreviewUnused then EllesmereUI.ComparePreviewUnused(leftFixed, specDD, dmSpecSel) end
    end

    -- No text under the DM preview (user call 2026-07-24): the "Edit
    -- Excluded Debuffs" link is retired (exclude list is internal now) and
    -- the BM-style click-hint was dropped the next day. The band-height
    -- accounting stays so the divider seats where it always did.
    ly = ly - sectionH - 10

    -------------------------------------------------------------------
    --  DIVIDER (below preview, above settings title) -- BM parity
    -------------------------------------------------------------------
    local div1 = leftFixed:CreateTexture(nil, "ARTWORK")
    div1:SetHeight(1)
    div1:SetPoint("TOPLEFT", leftFixed, "TOPLEFT", PAD, ly)
    div1:SetPoint("TOPRIGHT", leftFixed, "TOPRIGHT", -PAD, ly)
    div1:SetColorTexture(1, 1, 1, 0.08)
    if EllesmereUI.ComparePreviewBand then EllesmereUI.ComparePreviewBand(div1) end

    ly = ly - 25

    -- Accent-colored title + gray subtitle (BM parity)
    local settingsTitle = leftFixed:CreateFontString(nil, "OVERLAY")
    settingsTitle:SetFont(fontPath, 18, "")
    settingsTitle:SetPoint("TOPLEFT", leftFixed, "TOPLEFT", PAD, ly)
    settingsTitle:SetJustifyH("LEFT")
    settingsTitle:SetWordWrap(false)
    local ac2 = EllesmereUI.ELLESMERE_GREEN
    if ac2 then settingsTitle:SetTextColor(ac2.r, ac2.g, ac2.b)
    else settingsTitle:SetTextColor(0.05, 0.82, 0.62) end

    local subTitle = leftFixed:CreateFontString(nil, "OVERLAY")
    subTitle:SetFont(fontPath, 13, "")
    subTitle:SetPoint("LEFT", settingsTitle, "RIGHT", 4, 0)
    subTitle:SetPoint("RIGHT", leftFixed, "RIGHT", -PAD, 0)
    subTitle:SetJustifyH("LEFT")
    subTitle:SetWordWrap(false)
    subTitle:SetTextColor(0.75, 0.75, 0.75, 0.65)

    if not dmInhSel and dmSel ~= "base" then
        for i = 1, #tiles do
            if tiles[i].id == dmSel then selTile = tiles[i] break end
        end
    end
    -- Group views (not All Specs, not a concrete spec) list no base grid: a
    -- "base" selection there means nothing is selected.
    local groupEmpty = (dmSel == "base" and not dmInhSel and not baseOwn and not baseInherited)
    if peekGone then
        settingsTitle:SetText("")
        subTitle:SetText("")
    elseif dmInhSel and inhSelTile then
        local ginfo2 = ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO[dmInhSel.group]
        local gname2 = ginfo2 and L(ginfo2.name) or dmInhSel.group
        settingsTitle:SetTextColor(0.55, 0.72, 1)
        settingsTitle:SetText(TileName(inhSelTile))
        subTitle:SetText("(" .. EllesmereUI.Lf("Inherited from %1$s", gname2) .. ")")
    elseif dmInhSel and inhSelBase then
        settingsTitle:SetTextColor(0.55, 0.72, 1)
        settingsTitle:SetText(L("Base Icons"))
        subTitle:SetText("(" .. EllesmereUI.Lf("Inherited from %1$s", allSpecsName) .. ")")
    elseif selTile then
        settingsTitle:SetText(L(TYPE_NAMES[selTile.type] or selTile.type))
        subTitle:SetText("(" .. TileSubtitle(selTile) .. ")")
        EllesmereUI.RegisterWidgetRefresh(function()
            subTitle:SetText("(" .. TileSubtitle(selTile) .. ")")
        end)
    elseif groupEmpty then
        local ginfo3 = ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO[dmSpecSel]
        settingsTitle:SetText(ginfo3 and L(ginfo3.name) or dmSpecSel)
        subTitle:SetText("(" .. L("No indicator selected") .. ")")
    else
        settingsTitle:SetText(L("Base Icons"))
        subTitle:SetText("(" .. L("The standard debuff grid") .. ")")
    end

    ly = ly - 18 - 10

    local fixedH = math.abs(ly)
    leftFixed:SetHeight(fixedH)

    -------------------------------------------------------------------
    --  Settings scroll area (BM parity: smooth scroll + thin thumb;
    --  DualRow width compensated so rows align with the 20px PAD)
    -------------------------------------------------------------------
    local contentPad = EllesmereUI.CONTENT_PAD or 45
    local padDiff = contentPad - PAD
    local viewportH = max(10, visibleH - fixedH)
    local settingsW = leftW + padDiff * 2

    local settingsScroll = CreateFrame("ScrollFrame", nil, root)
    settingsScroll:SetPoint("TOPLEFT", leftFixed, "BOTTOMLEFT", -padDiff, 5)
    settingsScroll:SetSize(settingsW, viewportH)
    settingsScroll:SetFrameLevel(root:GetFrameLevel() + 1)
    settingsScroll:SetClipsChildren(true)

    local settingsChild = CreateFrame("Frame", nil, settingsScroll)
    settingsChild:SetSize(settingsW, viewportH)
    settingsScroll:SetScrollChild(settingsChild)

    local UpdateThumb = EllesmereUI.AttachSmoothScrollbar(settingsScroll, {
        step = 60, width = 5, rightInset = 31, topInset = 12, level = 20,
        trackAlpha = 0.05, thumbAlpha = 0.22, child = settingsChild, panelWheel = true })

    -- Read-only pane for an INHERITED row (group tile or the All Specs base
    -- grid): where it lives, a jump link to the owning group, and a pointer
    -- at the tile toggle for the per-spec enable. No settings render --
    -- edits belong to the group. (Child x = padDiff + PAD aligns with the
    -- PAD margin.) Returns the consumed height.
    local function BuildInheritedPane(gname2, jumpGroup, jumpId)
        local info = settingsChild:CreateFontString(nil, "OVERLAY")
        info:SetFont(fontPath, 12, "")
        info:SetPoint("TOPLEFT", settingsChild, "TOPLEFT", padDiff + PAD, -14)
        info:SetPoint("RIGHT", settingsChild, "RIGHT", -(padDiff + PAD), 0)
        info:SetJustifyH("LEFT")
        info:SetWordWrap(true)
        info:SetText(EllesmereUI.Lf("Inherited from %1$s. Edit it there, or use the tile toggle to enable or disable it for this spec.", gname2))
        info:SetTextColor(0.65, 0.65, 0.65)
        local link = CreateFrame("Button", nil, settingsChild)
        link:SetPoint("TOPLEFT", settingsChild, "TOPLEFT", padDiff + PAD, -78)
        link:SetFrameLevel(settingsChild:GetFrameLevel() + 2)
        local linkFS = link:CreateFontString(nil, "OVERLAY")
        linkFS:SetFont(fontPath, 12, "")
        linkFS:SetPoint("TOPLEFT")
        linkFS:SetText(EllesmereUI.Lf("Edit in %1$s", gname2))
        local lac = EllesmereUI.ELLESMERE_GREEN
        if lac then linkFS:SetTextColor(lac.r, lac.g, lac.b, 0.85)
        else linkFS:SetTextColor(0.05, 0.82, 0.62, 0.85) end
        link:SetSize(linkFS:GetStringWidth() + 4, 18)
        link:SetScript("OnEnter", function() linkFS:SetAlpha(1) end)
        link:SetScript("OnLeave", function() linkFS:SetAlpha(0.85) end)
        link:SetScript("OnClick", function()
            dmSpecSel = jumpGroup
            dmSel = jumpId
            dmInhSel = nil
            EllesmereUI:RefreshPage(true)
        end)
        return -110
    end

    -- Detail rows build inside the scroll child
    local sy
    if peekGone and EllesmereUI.ComparePeekNote(settingsChild, -60) then
        sy = -100
    elseif dmInhSel and inhSelTile then
        local ginfo2 = ns.BM_GROUP_BUCKET_INFO and ns.BM_GROUP_BUCKET_INFO[dmInhSel.group]
        local gname2 = ginfo2 and L(ginfo2.name) or dmInhSel.group
        sy = BuildInheritedPane(gname2, dmInhSel.group, dmInhSel.id)
    elseif dmInhSel and inhSelBase then
        sy = BuildInheritedPane(allSpecsName, "allspecs", "base")
    elseif selTile then
        sy = BuildTileDetail(settingsChild, fontPath, selTile)
    elseif groupEmpty then
        -- Group view with nothing selected: All Specs content (base grid
        -- included) is not listed here, exactly like it is not for tiles.
        local info = settingsChild:CreateFontString(nil, "OVERLAY")
        info:SetFont(fontPath, 12, "")
        info:SetPoint("TOPLEFT", settingsChild, "TOPLEFT", padDiff + PAD, -14)
        info:SetPoint("RIGHT", settingsChild, "RIGHT", -(padDiff + PAD), 0)
        info:SetJustifyH("LEFT")
        info:SetWordWrap(true)
        info:SetText(EllesmereUI.Lf("Indicators added here show on every spec in this group. The Base Icons grid lives in %1$s.", allSpecsName))
        info:SetTextColor(0.65, 0.65, 0.65)
        sy = -60
    else
        sy = BuildBaseDetailDM(settingsChild, fontPath)
    end

    settingsChild:SetHeight(max(viewportH, math.abs(sy or 0) + 12))
    UpdateThumb()

    -- First render of the preview content
    if ns.DMP_RefreshPreview then ns.DMP_RefreshPreview() end
    end
    if EllesmereUI.ComparePreviewPart then EllesmereUI.ComparePreviewPart(LeftColumn) else LeftColumn() end

    -- Override-session overlay (mirror of the Buff Manager page's): built
    -- LAST so it covers the whole page incl. the sidebar. High frame level;
    -- child of outerRoot so every teardown path destroys it.
    if dmOverlayState then
        local st = dmOverlayState
        local _, btn = EllesmereUI.BuildActivationOverlay(outerRoot, {
            fontPath = fontPath, width = parentW,
            title = EllesmereUI.L("Custom Debuff Manager"), text = st.text, sub = st.sub,
            buttonLabel = st.mode == "activate" and EllesmereUI.L("Activate Custom Debuff Manager") or nil,
        })
        if btn then
            btn:SetScript("OnClick", function()
                EllesmereUI.SpecOverrides_ActivateDm(st.kind, st.gid)
            end)
        end
    end

    EllesmereUI._EndRootRender("rf.dm")
    return 0
end

-------------------------------------------------------------------------------
-- BUFF MANAGER v2 page (spell -> filter -> indicator). Replaces the legacy
-- BM page wholesale on 12.1 (the options file redirects BuildBuffManagerPage
-- here when v2 is loaded). Assigns ns._bmRoot so every existing cleanup
-- path (page switch, panel close, module switch) manages this page too;
-- the Filter Editor popup parents into the root and dies with it.
-------------------------------------------------------------------------------

local CLASS_ORDER = EllesmereUI.CLASS_TOKEN_ORDER

-- Filter Editor popup: right sidebar = filter list (presets pinned),
-- left = the selected filter's spells as checkboxes grouped by class
-- (curated data) or under Custom (user-added), plus an Add Spell ID box.
local fdSel = nil -- selected filter id
local fdScrollPos = 0 -- preserved spell-list scroll across editor rebuilds

-- Filter Editor modal, built on the standard popup chrome (mirrors
-- ShowInputPopup: fullscreen dimmer at black 0.25, opaque 0.06/0.08/0.10
-- panel, 0.15 white border, MakeFont title, SolidTex+MakeBorder buttons).
-- Right sidebar = filter list (presets pinned; custom rename via the
-- standard input popup + delete via the standard confirm popup); left =
-- the selected filter's spells as checkbox rows using the checkbox-
-- dropdown widget's exact visuals, grouped by class.
-- show / hide: the opening dropdown's Show and Hide picks (id -> true). The
-- editor opens on the first picked filter in list order; with none picked it
-- keeps the last one viewed.
function ns.BMP_ShowFilterEditor(show, hide)
    local filters = ns.BM2_Filters and ns.BM2_Filters()
    if not filters then
        if ns._bm2FilterEditor then ns._bm2FilterEditor:Hide(); ns._bm2FilterEditor = nil end
        return
    end
    -- An open editor stays shown until the kept frame's reset below (that
    -- reset is the previous dress's teardown), so the frame under the cursor,
    -- dressed again in place, gets its OnEnter back from the pool.
    if show or hide then
        for i = 1, #filters do
            local id = filters[i].id
            if (show and show[id]) or (hide and hide[id]) then fdSel = id; break end
        end
    end
    local fontPath = (EllesmereUI.GetFontPath("options"))
        or (EllesmereUI.GetFontPath("raidFrames"))
        or "Fonts\\FRIZQT__.TTF"
    local ar, ag, ab = 1, 0.82, 0.30
    if EllesmereUI.GetAccentColor then ar, ag, ab = EllesmereUI.GetAccentColor() end
    local eg = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }

    local POPUP_W, POPUP_H = 620, 520
    local SIDE_W = 180

    -- One editor for the session (the options page pool): every open and every
    -- Rebuild below dress it again; its reset is the previous dress's teardown
    -- (a keyboard capture is put back out of combat only, by the pool).
    local dimmer = PoolKept(ns, "bm2FilterEditor", "Frame", UIParent)
    dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
    dimmer:SetAllPoints(UIParent)
    dimmer:EnableMouse(true)
    dimmer:EnableMouseWheel(true)
    dimmer:SetScript("OnMouseWheel", function() end)
    local function CloseEditor()
        dimmer:Hide()
        ns._bm2FilterEditor = nil
        -- Compare Profiles names the filters as the page is built. A build
        -- closes an open Add New popup, so it waits until that hides.
        if not EllesmereUI.ProfileCompareActive() then return end
        local add = ns._addNewPopup
        if not (add and add:IsShown()) then EllesmereUI:RefreshPage(true); return end
        ns._bmFiltersEdited = true
        if add._cmpFilterHook then return end
        add._cmpFilterHook = true
        add:HookScript("OnHide", function()
            if not ns._bmFiltersEdited then return end
            ns._bmFiltersEdited = nil
            C_Timer.After(0, function()
                if EllesmereUI.ProfileCompareActive() and EllesmereUI:GetActiveModule() == "EllesmereUIRaidFrames" then
                    EllesmereUI:RefreshPage(true)
                end
            end)
        end)
    end
    -- Clicking off the popup closes the editor (the popup is mouse-enabled,
    -- so clicks on it never reach the dimmer).
    dimmer:SetScript("OnMouseDown", CloseEditor)
    local dimTex = EllesmereUI.SolidTex(dimmer, "BACKGROUND", 0, 0, 0, 0.25)
    dimTex:SetAllPoints()
    ns._bm2FilterEditor = dimmer
    EllesmereUI._ModalPopup(dimmer)

    local popup = CreateFrame("Frame", nil, dimmer)
    popup:SetSize(POPUP_W, POPUP_H)
    popup:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    popup:EnableMouse(true)
    local popBg = EllesmereUI.SolidTex(popup, "BACKGROUND", 0.077, 0.068, 0.058, 1)
    popBg:SetAllPoints()
    EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.15, popBg)
    local ppScale = EllesmereUI.GetPopupScale() or 1
    popup:SetScale(ppScale)

    local title = EllesmereUI.MakeFont(popup, 16, "", 1, 1, 1)
    title:SetPoint("TOP", popup, "TOP", 0, -18)
    title:SetText(EllesmereUI.L("Edit Filters"))

    -- Close button (top-right): the borderless X (the boxed close-popup
    -- variant reads as a framed button here).
    do
        local close = CreateFrame("Button", nil, popup)
        close:SetSize(19, 19)
        close:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -13, -8)
        close:SetFrameLevel(popup:GetFrameLevel() + 5)
        local closeIcon = close:CreateTexture(nil, "ARTWORK")
        closeIcon:SetAllPoints()
        closeIcon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
        closeIcon:SetAlpha(0.40)
        closeIcon:SetSnapToPixelGrid(false)
        closeIcon:SetTexelSnappingBias(0)
        close:SetScript("OnEnter", function() closeIcon:SetAlpha(0.50) end)
        close:SetScript("OnLeave", function() closeIcon:SetAlpha(0.40) end)
        close:SetScript("OnClick", CloseEditor)
    end

    -- Escape closes the editor alone: the key is swallowed here, so it never
    -- reaches the Escape proxy that would close the options window too.
    -- SetPropagateKeyboardInput is protected in combat, so the editor takes
    -- the keyboard only when built out of combat and stands aside in it. The
    -- capture is a frame of its own, owned by the popup outside its child
    -- list: a dress in combat cannot clear keyboard flags, so it leaves only
    -- that frame for the next dress out of combat, never the popup.
    if not InCombatLockdown() then
        local keys = PoolOwned(popup, "keys", "Frame", popup)
        keys:SetAllPoints(popup)
        keys:EnableKeyboard(true)
        keys:SetPropagateKeyboardInput(true)
        keys:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown() then return end
            self:SetPropagateKeyboardInput(key ~= "ESCAPE")
            if key == "ESCAPE" then CloseEditor() end
        end)
    end

    -- Validate selection
    if fdSel then
        local ok = false
        for i = 1, #filters do if filters[i].id == fdSel then ok = true end end
        if not ok then fdSel = nil end
    end
    if not fdSel and filters[1] then fdSel = filters[1].id end

    -- Compare Profiles counts a filter's name and spells
    local function Rebuild()
        ns.BMP_ShowFilterEditor()
        if EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end
    end
    local function Apply()
        if ns.BM2_Invalidate then ns.BM2_Invalidate() end
        -- As for a filter pick on the page: frames, preview and the selected tile now.
        if ns._bmReloadAndUpdate then
            ns._bmReloadAndUpdate()
        elseif ns.ReloadFrames then
            ns.ReloadFrames()
        end
        EllesmereUI:RefreshPage()
        if EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end
    end
    -- The standard input popup is a lazily-created singleton that predates
    -- this (later-created) editor, so at equal strata it renders BEHIND it.
    -- Raise it above the editor whenever it opens from here.
    local function EditorInput(opts)
        EllesmereUI:ShowInputPopup(opts)
        local d = _G.EUIInputDimmer
        if d and ns._bm2FilterEditor then
            d:SetFrameLevel(popup:GetFrameLevel() + 40)
            local p = _G.EUIInputPopup
            if p then p:SetFrameLevel(d:GetFrameLevel() + 10) end
        end
    end

    local MEDIA_FE = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"

    -- Standard smooth scroll + thin custom scrollbar for an editor scroll
    -- region (the settings-viewport pattern). Track shows only on overflow.
    -- Returns UpdateThumb and a SetScrollTo(v) that syncs bar + target.
    local function AttachEditorScroll(scroll, child, onScroll)
        return EllesmereUI.AttachSmoothScrollbar(scroll, {
            step = 60, thumbMin = 20, topInset = 2, level = 5,
            trackAlpha = 0.05, thumbAlpha = 0.22, child = child, onScroll = onScroll })
    end

    -- RIGHT: filter list (dropdown-item styling: hover wash, accent-washed
    -- selected row)
    local side = CreateFrame("Frame", nil, popup)
    side:SetWidth(SIDE_W)
    -- Flush with the popup's right edge and bottom.
    side:SetPoint("TOPRIGHT", popup, "TOPRIGHT", 0, -44)
    side:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", 0, 0)
    side:SetFrameLevel(popup:GetFrameLevel() + 1)
    local sideBg = EllesmereUI.SolidTex(side, "BACKGROUND", 0, 0, 0, 0.35)
    sideBg:SetAllPoints()
    -- Flush with the popup's bottom-right corner: same shape, rows clipped to it.
    EllesmereUI.MakeRoundedBorder(side, 1, 1, 1, 0.10, sideBg, nil, true)

    -- Sidebar content scrolls when it outgrows the popup (standard smooth
    -- scroll + thin custom bar; bar shows only on overflow).
    local sideScroll = CreateFrame("ScrollFrame", nil, side)
    sideScroll:SetPoint("TOPLEFT", side, "TOPLEFT", 1, -1)
    sideScroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -1, 1)
    sideScroll:SetFrameLevel(side:GetFrameLevel() + 1)
    local sideChild = CreateFrame("Frame", nil, sideScroll)
    sideChild:SetWidth(SIDE_W - 2)
    sideScroll:SetScrollChild(sideChild)

    local fy = -4
    for i = 1, #filters do
        local f = filters[i]
        local isSel = (fdSel == f.id)
        local frow = CreateFrame("Button", nil, sideChild)
        frow:SetHeight(26)
        frow:SetPoint("TOPLEFT", sideChild, "TOPLEFT", 0, fy)
        frow:SetPoint("TOPRIGHT", sideChild, "TOPRIGHT", 0, fy)
        frow:SetFrameLevel(sideChild:GetFrameLevel() + 1)
        local rbg = frow:CreateTexture(nil, "BACKGROUND")
        rbg:SetAllPoints()
        rbg:SetColorTexture(1, 1, 1, isSel and 0.07 or 0)
        local rl = EllesmereUI.MakeFont(frow, 12, nil, 1, 1, 1)
        rl:SetAlpha(isSel and 0.95 or 0.6)
        rl:SetPoint("LEFT", frow, "LEFT", 10, 0)
        rl:SetPoint("RIGHT", frow, "RIGHT", f.preset and -8 or -42, 0)
        rl:SetJustifyH("LEFT")
        rl:SetWordWrap(false)
        rl:SetText(L(f.name))
        if isSel then
            local accent = frow:CreateTexture(nil, "ARTWORK", nil, 2)
            accent:SetSize(2, 26)
            accent:SetPoint("TOPLEFT", frow, "TOPLEFT", 0, 0)
            accent:SetColorTexture(eg.r, eg.g, eg.b, 0.9)
        end
        frow:SetScript("OnEnter", function()
            if not isSel then rbg:SetColorTexture(1, 1, 1, 0.04) end
        end)
        frow:SetScript("OnLeave", function()
            rbg:SetColorTexture(1, 1, 1, isSel and 0.07 or 0)
        end)
        frow:SetScript("OnClick", function()
            fdSel = f.id
            fdScrollPos = 0 -- new filter = new list; start at the top
            Rebuild()
        end)
        if not f.preset then
            -- Inline X (delete) + pencil (rename) -- the CDM preset-menu
            -- inline-button pattern (eui-close / eui-edit at 14px).
            local del = CreateFrame("Button", nil, frow)
            del:SetSize(14, 14)
            del:SetPoint("RIGHT", frow, "RIGHT", -6, 0)
            del:SetFrameLevel(frow:GetFrameLevel() + 1)
            del:SetAlpha(0.5)
            local dx = del:CreateTexture(nil, "OVERLAY")
            dx:SetAllPoints()
            if dx.SetSnapToPixelGrid then dx:SetSnapToPixelGrid(false); dx:SetTexelSnappingBias(0) end
            dx:SetTexture(MEDIA_FE .. "eui-close.png")
            del:SetScript("OnEnter", function(self)
                self:SetAlpha(0.9)
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Delete"))
            end)
            del:SetScript("OnLeave", function(self)
                self:SetAlpha(0.5)
                EllesmereUI.HideWidgetTooltip()
            end)
            del:SetScript("OnClick", function()
                EllesmereUI:ShowConfirmPopup({
                    title = EllesmereUI.L("Delete Filter"),
                    message = EllesmereUI.L("Delete this filter? It is removed from every indicator using it."),
                    confirmText = EllesmereUI.L("Delete"),
                    cancelText = EllesmereUI.L("Cancel"),
                    onConfirm = function()
                        ns.BM2_DeleteFilter(f.id)
                        Apply()
                        Rebuild()
                    end,
                })
            end)

            local edit = CreateFrame("Button", nil, frow)
            edit:SetSize(14, 14)
            edit:SetPoint("RIGHT", del, "LEFT", -4, 0)
            edit:SetFrameLevel(frow:GetFrameLevel() + 1)
            edit:SetAlpha(0.5)
            local ex = edit:CreateTexture(nil, "OVERLAY")
            ex:SetAllPoints()
            if ex.SetSnapToPixelGrid then ex:SetSnapToPixelGrid(false); ex:SetTexelSnappingBias(0) end
            ex:SetTexture(MEDIA_FE .. "eui-edit.png")
            edit:SetScript("OnEnter", function(self)
                self:SetAlpha(0.9)
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Edit"))
            end)
            edit:SetScript("OnLeave", function(self)
                self:SetAlpha(0.5)
                EllesmereUI.HideWidgetTooltip()
            end)
            edit:SetScript("OnClick", function()
                EditorInput({
                    title = EllesmereUI.L("Rename Filter"),
                    placeholder = f.name,
                    confirmText = EllesmereUI.L("Rename"),
                    cancelText = EllesmereUI.L("Cancel"),
                    onConfirm = function(text)
                        ns.BM2_RenameFilter(f.id, text)
                        Rebuild()
                    end,
                })
            end)
        end
        fy = fy - 27
    end
    local addFilterBtn = EllesmereUI.BuildPopupButton(sideChild, SIDE_W - 16, 26, "Add Filter", function()
        EditorInput({
            title = EllesmereUI.L("Add Filter"),
            message = EllesmereUI.L("Name the new filter."),
            confirmText = EllesmereUI.L("Add"),
            cancelText = EllesmereUI.L("Cancel"),
            onConfirm = function(text)
                local f = ns.BM2_AddFilter((text and text ~= "" and text) or EllesmereUI.L("New Filter"))
                if f then fdSel = f.id end
                Rebuild()
            end,
        })
    end)
    addFilterBtn:SetPoint("TOPLEFT", sideChild, "TOPLEFT", 8, fy - 8)
    local sideBottom = fy - 8 - 26
    -- One-time copy of the Player Aura Bars filter setups INTO this library
    -- by name (same-named filters replaced, missing ones created). Ids here
    -- never change, so indicator assignments and banked spec-override forks
    -- stay valid. Hidden while that module is disabled.
    if EllesmereUI._PABFilterBridge then
        local copyBtn = EllesmereUI.BuildPopupButton(sideChild, SIDE_W - 16, 26, EllesmereUI.L("Copy Player Auras Filters"), function()
            EllesmereUI:ShowConfirmPopup({
                title = EllesmereUI.L("Copy Player Auras Filters"),
                message = EllesmereUI.L("One-time copy of your Player Aura Bars filter setups into these filters. Same-named filters are OVERWRITTEN; the two lists stay separate afterwards."),
                confirmText = EllesmereUI.L("Copy"),
                cancelText = EllesmereUI.L("Cancel"),
                typeToConfirm = "Confirm",
                onConfirm = function()
                    local br = EllesmereUI._PABFilterBridge
                    if br and br.CopyIntoBM2() then
                        Apply()
                        Rebuild()
                    end
                end,
            })
        end)
        copyBtn:SetPoint("TOPLEFT", sideChild, "TOPLEFT", 8, sideBottom - 6)
        sideBottom = sideBottom - 6 - 26
    end
    sideChild:SetHeight(math.abs(sideBottom) + 8)
    local updSideThumb = AttachEditorScroll(sideScroll, sideChild)
    updSideThumb()

    -- LEFT: selected filter detail
    local sel
    for i = 1, #filters do if filters[i].id == fdSel then sel = filters[i] end end
    if not sel then return end

    local left = CreateFrame("Frame", nil, popup)
    left:SetPoint("TOPLEFT", popup, "TOPLEFT", 16, -44)
    left:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -(SIDE_W + 12), 12)
    left:SetFrameLevel(popup:GetFrameLevel() + 1)

    local nm = EllesmereUI.MakeFont(left, 13, nil, 1, 1, 1)
    nm:SetAlpha(0.9)
    nm:SetPoint("TOPLEFT", left, "TOPLEFT", 2, -2)
    nm:SetText(L(sel.name))
    if not sel.preset then
        local ren = CreateFrame("Button", nil, left)
        ren:SetSize(54, 16)
        ren:SetPoint("LEFT", nm, "RIGHT", 10, 0)
        ren:SetFrameLevel(left:GetFrameLevel() + 2)
        local rl = EllesmereUI.MakeFont(ren, 11, nil, ar, ag, ab)
        rl:SetAlpha(0.9)
        rl:SetPoint("LEFT")
        rl:SetText(EllesmereUI.L("Rename"))
        ren:SetScript("OnEnter", function() rl:SetAlpha(1) end)
        ren:SetScript("OnLeave", function() rl:SetAlpha(0.9) end)
        ren:SetScript("OnClick", function()
            EditorInput({
                title = EllesmereUI.L("Rename Filter"),
                placeholder = sel.name,
                confirmText = EllesmereUI.L("Rename"),
                cancelText = EllesmereUI.L("Cancel"),
                onConfirm = function(text)
                    ns.BM2_RenameFilter(sel.id, text)
                    Rebuild()
                end,
            })
        end)
    end

    -- Preset-universe spell search (identical list to the Extra Spells
    -- dropdown: curated primaries, name-sorted, spell icons, searchable):
    -- every spell already ON this filter is excluded -- checked or unchecked, curated
    -- or custom alike. Picking one adds it to the filter's Custom group (the same
    -- landing as Add Spell ID) and the editor rebuild re-lists without it.
    local searchDD = EllesmereUI.BuildVisOptsCBDropdown(
        left, 170, left:GetFrameLevel() + 5,
        function()
            local f = (ns.BM2_GetFilter and ns.BM2_GetFilter(sel.id)) or sel
            local universe = (ns.BM2_AllPresetSpells and ns.BM2_AllPresetSpells()) or {}
            -- WoW Forever: a rank alternate on the filter holds its family's
            -- primary too, so the search offers no second row for that buff.
            -- nil on every other client.
            local ap = ns.BM2_ForeverAltPrimary
            local held
            if ap then
                held = {}
                if f.spells then
                    for sid in pairs(f.spells) do
                        if ap[sid] and not ns.BM2_OtherClientSpell(f, sid) then held[ap[sid]] = true end
                    end
                end
                if f.custom then
                    for sid in pairs(f.custom) do
                        if ap[sid] then held[ap[sid]] = true end
                    end
                end
            end
            local out = {}
            for i = 1, #universe do
                local id = universe[i]
                -- An id kept only for the other client is not on the filter here.
                local onFilter = (f.spells and f.spells[id] ~= nil
                        and not ns.BM2_OtherClientSpell(f, id))
                    or (f.custom and f.custom[id])
                    or (held and held[id])
                if not onFilter then
                    local nm = (ns.SPELL_NAME_BY_ID and ns.SPELL_NAME_BY_ID[id])
                        or (C_Spell.GetSpellName and C_Spell.GetSpellName(id))
                    out[#out + 1] = {
                        key = id, label = nm or tostring(id), noCheck = true,
                        icon = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id),
                    }
                end
            end
            table.sort(out, function(a, b)
                return tostring(a.label or a.key) < tostring(b.label or b.key)
            end)
            return out
        end,
        function() return false end, -- nothing listed is ever on the filter
        function(k, v)
            if v and ns.BM2_AddCustomSpell and ns.BM2_AddCustomSpell(sel.id, k) then
                Apply()
                Rebuild()
            end
        end,
        nil, 10, true, nil, nil, { undoDeep = function() return ns.BM2_GetFilter and ns.BM2_GetFilter(sel.id) end, undoAfter = function() Apply() Rebuild() end })
    searchDD:ClearAllPoints()
    searchDD:SetPoint("TOPLEFT", left, "TOPLEFT", 2, -23)
    -- One-shot title: the checked-count summary a checkbox dropdown shows
    -- ("None") reads wrong for an action search, and every add rebuilds
    -- the editor, so the label never needs re-asserting.
    for _, r in ipairs({ searchDD:GetRegions() }) do
        if r.SetText and r.GetText then
            r:SetText(EllesmereUI.L("Search Spells"))
            break
        end
    end

    local addSpellBtn = EllesmereUI.BuildPopupButton(left, 110, 24, "Add Spell ID", function()
        EditorInput({
            title = EllesmereUI.L("Add Spell ID"),
            message = EllesmereUI.L("Enter the spell ID to add to this filter."),
            confirmText = EllesmereUI.L("Add"),
            cancelText = EllesmereUI.L("Cancel"),
            onConfirm = function(text)
                local id = tonumber(text or "")
                -- Typed: the ID tracks that aura alone (a Search Spells
                -- pick above keeps the buff's other versions).
                if id and ns.BM2_AddCustomSpell(sel.id, id, true) then
                    Apply()
                    Rebuild()
                end
            end,
        })
    end)
    addSpellBtn:SetPoint("LEFT", searchDD, "RIGHT", 8, 0)

    -- Spell checkbox list: rows mirror the checkbox-dropdown widget's
    -- visuals exactly (16px box at 0.12/0.12/0.14, gray 0.4 border, accent
    -- fill inset 2, hover wash), grouped All Classes / class-colored / Custom.
    local scroll = CreateFrame("ScrollFrame", nil, left)
    scroll:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -58)
    scroll:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(POPUP_W - SIDE_W - 40)
    scroll:SetScrollChild(child)
    -- Standard smooth scroll + thin bar; every scroll write persists the
    -- position so rebuilds land the user back where they were.
    local _updSpellThumb, setSpellScroll = AttachEditorScroll(scroll, child,
        function(v) fdScrollPos = v end)

    local curated = (ns.BM2_DEFAULT_FILTER_SPELLS and sel.preset)
        and ns.BM2_DEFAULT_FILTER_SPELLS[sel.preset] or nil
    local byClass, customList = {}, {}
    for id in pairs(sel.spells) do
        local info = curated and curated[id]
        if info and info.class then
            byClass[info.class] = byClass[info.class] or {}
            table.insert(byClass[info.class], id)
        elseif not ns.BM2_OtherClientSpell(sel, id) then
            -- Ids kept only for the other client get no row.
            table.insert(customList, id)
        end
    end
    -- Alphabetical by spell name (id tiebreak for identical names).
    local function NameOf(id)
        return (ns.SPELL_NAME_BY_ID and ns.SPELL_NAME_BY_ID[id])
            or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or tostring(id)
    end
    local function ByName(a, b)
        local na, nb = NameOf(a), NameOf(b)
        if na == nb then return a < b end
        return na < nb
    end
    for _, list in pairs(byClass) do table.sort(list, ByName) end
    table.sort(customList, ByName)

    local cy = 0
    local function SpellRow(id, classColor)
        local srow = CreateFrame("Button", nil, child)
        srow:SetHeight(24)
        srow:SetPoint("TOPLEFT", child, "TOPLEFT", 2, cy)
        srow:SetPoint("TOPRIGHT", child, "TOPRIGHT", -2, cy)
        srow:SetFrameLevel(child:GetFrameLevel() + 1)
        local hl = srow:CreateTexture(nil, "ARTWORK")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0)
        local box = CreateFrame("Frame", nil, srow)
        box:SetSize(16, 16)
        box:SetPoint("LEFT", srow, "LEFT", 6, 0)
        local boxBg = box:CreateTexture(nil, "BACKGROUND")
        boxBg:SetAllPoints()
        boxBg:SetColorTexture(0.114, 0.106, 0.099, 1)
        local boxBrd = EllesmereUI.MakeRoundedBorder(box, 0.4, 0.4, 0.4, 0.6, boxBg)
        local chk = box:CreateTexture(nil, "ARTWORK")
        chk:SetPoint("TOPLEFT", box, "TOPLEFT", 2, -2)
        chk:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -2, 2)
        chk:SetColorTexture(eg.r, eg.g, eg.b, 1)
        EllesmereUI.RoundBody(box, chk, 2)
        local on = sel.spells[id] and true or false
        local ico = srow:CreateTexture(nil, "ARTWORK")
        EllesmereUI.SkipListClip(ico)
        ico:SetSize(22, 22)
        ico:SetPoint("LEFT", box, "RIGHT", 6, 0)
        local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
        if tex then ico:SetTexture(tex) end
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local name = (ns.SPELL_NAME_BY_ID and ns.SPELL_NAME_BY_ID[id])
            or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id))
        local lr, lg2, lb2 = 1, 1, 1
        if classColor then lr, lg2, lb2 = classColor.r, classColor.g, classColor.b end
        -- A user-added id the preset has since curated keeps its custom mark
        -- (it stays if the curation is ever dropped) but is a curated row now:
        -- no remove control.
        local removable = sel.custom[id] and not (curated and curated[id])
        local lbl = EllesmereUI.MakeFont(srow, 13, nil, lr, lg2, lb2)
        lbl:SetPoint("LEFT", ico, "RIGHT", 6, 0)
        lbl:SetPoint("RIGHT", srow, "RIGHT", removable and -24 or -6, 0)
        lbl:SetJustifyH("LEFT")
        lbl:SetWordWrap(false)
        name = name or ("Spell " .. tostring(id))
        local function UpdateName()
            local rank = ns.BM2_RanksEnabled() and not sel.preset and sel.foreverRanks and sel.foreverRanks[id]
            if type(rank) == "number" then
                lbl:SetText(name .. " (" .. EllesmereUI.Lf("Rank %d", rank) .. ")")
            elseif type(rank) == "string" and rank ~= "all" then
                lbl:SetText(name .. " (" .. EllesmereUI.Lf("Ranks %s", rank) .. ")")
            else
                lbl:SetText(name)
            end
        end
        UpdateName()
        -- Toggles update IN PLACE -- a rebuild here would reset the list
        -- scroll position out from under the cursor.
        local function UpdateRow()
            on = sel.spells[id] and true or false
            if on then
                chk:Show()
                if boxBrd and boxBrd.SetColor then boxBrd:SetColor(eg.r, eg.g, eg.b, 0.8) end
            else
                chk:Hide()
                if boxBrd and boxBrd.SetColor then boxBrd:SetColor(0.4, 0.4, 0.4, 0.6) end
            end
            lbl:SetAlpha(on and 0.9 or 0.45)
            -- Dim the spell icon with the text (it stayed full-bright).
            ico:SetAlpha(on and 1 or 0.45)
            ico:SetDesaturated(not on)
        end
        UpdateRow()
        local canChooseRank = ns.BM2_RanksEnabled() and not sel.preset
        local GetRank
        if canChooseRank then
            GetRank = function()
                local f = ns.BM2_GetFilter(sel.id)
                if f and not f.preset and f.spells[id] ~= nil then
                    return (f.foreverRanks and f.foreverRanks[id]) or "all"
                end
            end
            srow:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            srow:SetScript("OnHide", function()
                if EllesmereUI.ContextMenuOwner() == srow then EllesmereUI.CloseContextMenu() end
            end)
            srow._undoSlot = { text = name }
            srow._undoOwner = _G.EllesmereUIFrame
            srow._undoResolve = function()
                return GetRank, function(rank)
                    ns.BM2_SetFilterSpellRank(sel.id, id, rank)
                    Apply()
                    if ns._bm2FilterEditor and ns._bm2FilterEditor:IsShown() then Rebuild() end
                end
            end
        end
        srow:SetScript("OnEnter", function()
            hl:SetColorTexture(1, 1, 1, 0.04)
            if canChooseRank then EllesmereUI.ShowWidgetTooltip(srow, EllesmereUI.L("Right-click to choose a spell rank.")) end
        end)
        srow:SetScript("OnLeave", function()
            hl:SetColorTexture(1, 1, 1, 0)
            if canChooseRank then EllesmereUI.HideWidgetTooltip() end
        end)
        srow:SetScript("OnClick", function(_, button)
            if button == "RightButton" and canChooseRank then
                -- A second right-click on this row closes its open menu.
                if EllesmereUI.ContextMenuOwner() == srow then
                    EllesmereUI.CloseContextMenu()
                    return
                end
                local values, allOrder = ns.BM2_ForeverRankChoices({ spells = { id } })
                local ranks, seen = {}, {}
                for _, rank in ipairs(allOrder) do
                    if type(rank) == "number" then ranks[#ranks + 1] = rank; seen[rank] = true end
                end
                local current = GetRank()
                if type(current) == "number" then current = tostring(current) end
                if current and current ~= "all" then
                    for value in current:gmatch("%d+") do
                        local rank = tonumber(value)
                        if not seen[rank] then
                            ranks[#ranks + 1] = rank
                            values[rank] = EllesmereUI.Lf("Rank %d", rank)
                        end
                    end
                end
                table.sort(ranks)
                local order = { "all" }
                for _, rank in ipairs(ranks) do order[#order + 1] = rank end
                local function SetRank(rank)
                    ns.BM2_SetFilterSpellRank(sel.id, id, rank)
                    UpdateName()
                    Apply()
                end
                local function Selected(rank, choice)
                    if choice == "all" then return true end
                    if type(choice) == "number" then return choice == rank end
                    if type(choice) == "string" then
                        for value in choice:gmatch("%d+") do
                            if tonumber(value) == rank then return true end
                        end
                    end
                    return false
                end
                -- One checkbox row per choice: every write repaints all of them,
                -- since All Ranks and the single ranks clear one another.
                local items = {}
                local function UpdateChecks()
                    local choice = GetRank()
                    for _, item in ipairs(items) do
                        local key = item._key
                        item.checked = (key == "all" and choice == "all")
                            or (type(key) == "number" and Selected(key, choice)) or false
                    end
                end
                for _, key in ipairs(order) do
                    local item = { _key = key, text = values[key], noLoc = key ~= "all", checked = false }
                    item.onClick = function()
                        local choice = GetRank()
                        if not choice then return end
                        local nextRank = "all"
                        if key ~= "all" then
                            local selected = {}
                            for _, rank in ipairs(ranks) do
                                if Selected(rank, choice) ~= (rank == key) then
                                    selected[#selected + 1] = rank
                                end
                            end
                            if #selected == 0 then return end
                            if #selected == 1 then nextRank = selected[1]
                            elseif #selected < #ranks then nextRank = table.concat(selected, ",") end
                        end
                        if nextRank == choice then return end
                        local u = EllesmereUI._UndoBegin(srow, GetRank, SetRank, "dropdown", values)
                        local snap = EllesmereUI._SOAttribution(srow)
                        EllesmereUI._SyncPickNotice(srow)
                        SetRank(nextRank)
                        EllesmereUI._settingsChanged = true
                        EllesmereUI._NotifySettingWrite(srow, snap)
                        if u then EllesmereUI._UndoEnd(u) end
                        UpdateChecks()
                    end
                    items[#items + 1] = item
                end
                UpdateChecks()
                EllesmereUI.ShowContextMenu(srow, items, { scaleToAnchor = true })
                return
            end
            ns.BM2_SetSpellState(sel.id, id, not on)
            Apply()
            UpdateRow()
        end)
        if removable then
            local del = CreateFrame("Button", nil, srow)
            del:SetSize(14, 14)
            del:SetPoint("RIGHT", srow, "RIGHT", -6, 0)
            del:SetFrameLevel(srow:GetFrameLevel() + 1)
            del:SetAlpha(0.5)
            local dx = del:CreateTexture(nil, "OVERLAY")
            dx:SetAllPoints()
            if dx.SetSnapToPixelGrid then dx:SetSnapToPixelGrid(false); dx:SetTexelSnappingBias(0) end
            dx:SetTexture(MEDIA_FE .. "eui-close.png")
            del:SetScript("OnEnter", function(self) self:SetAlpha(0.9) end)
            del:SetScript("OnLeave", function(self) self:SetAlpha(0.5) end)
            del:SetScript("OnClick", function()
                ns.BM2_SetSpellState(sel.id, id, nil)
                Apply()
                Rebuild()
            end)
        end
        cy = cy - 29
    end
    local function GroupHeader(text)
        local hdr = EllesmereUI.MakeFont(child, 14, nil, 0.5, 0.5, 0.5)
        hdr:SetPoint("TOPLEFT", child, "TOPLEFT", 2, cy - 10)
        hdr:SetText(text)
        local line = child:CreateTexture(nil, "ARTWORK")
        line:SetHeight(1)
        line:SetPoint("LEFT", hdr, "RIGHT", 6, 0)
        line:SetPoint("RIGHT", child, "RIGHT", -10, 0)
        line:SetColorTexture(0.3, 0.3, 0.3, 0.5)
        cy = cy - 30
    end
    -- Custom leads (the user's own additions), then All Classes, then the class groups.
    if #customList > 0 then
        GroupHeader(EllesmereUI.L("Custom"))
        for i = 1, #customList do SpellRow(customList[i]) end
    end
    if byClass.ALL and #byClass.ALL > 0 then
        GroupHeader(EllesmereUI.L("All Classes"))
        for i = 1, #byClass.ALL do SpellRow(byClass.ALL[i]) end
    end
    for c = 1, #CLASS_ORDER do
        local cls = CLASS_ORDER[c]
        local list = byClass[cls]
        if list and #list > 0 then
            local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
            local cname = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls] or cls
            GroupHeader(cc and ("|c" .. cc.colorStr .. cname .. "|r") or cname)
            for i = 1, #list do SpellRow(list[i], cc) end
        end
    end
    if cy == 0 then
        local empty = EllesmereUI.MakeFont(child, 12, nil, 1, 1, 1)
        empty:SetAlpha(0.4)
        empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -6)
        empty:SetText(EllesmereUI.L("No spells yet. Add spell IDs above."))
        cy = -30
    end
    child:SetHeight(math.abs(cy) + 10)

    -- Restore the preserved scroll position (rebuilds from add/remove/
    -- rename land the user back where they were, clamped to the new range).
    setSpellScroll(fdScrollPos)
end

-- "ASSIGNED BUFFS" section for the legacy BM page's settings scroll: one
-- standard DualRow -- left = "Filters" checkbox dropdown (the shared
-- BuildVisOptsCBDropdown widget) with an inline accent "Edit Filters" link,
-- right = "Extra Spells" searchable checkbox dropdown over the curated
-- spell universe plus the indicator's custom ids, with an inline accent
-- "Custom ID" link that opens the standard input popup. Built on the
-- canonical placeholder-dropdown hosting pattern (hide rgn._control, mount
-- the CB dropdown, re-point, register its refresh).
function ns.BMP_BuildAssignedFilters(parent, sy, ind, fontPath)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PP or EllesmereUI.PanelPP
    if not (W and PP) then return sy end
    -- Compare Profiles: the closures below read the indicator of the profile read
    -- (in the bucket this build shows: a pass job moves the selection meanwhile)
    local bucket = ns._bm2InhSel and ns._bm2InhSel.group or ns._bmSelectedSpecKey
    if EllesmereUI.CompareRebind and ns.BM_RawIndicator then
        EllesmereUI.CompareRebind(function() ind = ns.BM_RawIndicator(bucket, ind.id) or ind end)
    end
    local hh
    local _r
    _r, hh = W:SectionHeader(parent, "ASSIGNED BUFFS", sy); sy = sy - hh

    local row
    row, hh = W:DualRow(parent, sy,
        { type = "dropdown", text = "Filters",
          values = { __placeholder = "..." }, order = { "__placeholder" },
          getValue = function() return "__placeholder" end,
          setValue = function() end },
        { type = "dropdown", text = "Extra Spells",
          values = { __placeholder = "..." }, order = { "__placeholder" },
          getValue = function() return "__placeholder" end,
          setValue = function() end }); sy = sy - hh

    local rankRegion, rankValues, rankOrder
    local function HasRankSources()
        return ns.BM2_RanksEnabled() and not ns.BM2_HasDefaultFilter(ind)
            and ind.spells and #ind.spells > 0 or false
    end
    local function UpdateRankChoices()
        if not rankRegion then return end
        rankRegion:SetShown(HasRankSources())
        local values, order = ns.BM2_ForeverRankChoices(ind)
        wipe(rankValues)
        wipe(rankOrder)
        for k, v in pairs(values) do rankValues[k] = v end
        for i, v in ipairs(order) do rankOrder[i] = v end
        local dd = rankRegion._control
        if dd._ddMenu then dd._ddMenu:Hide() end
        dd._invalidateMenu()
    end
    local function RefreshRankChoices()
        local dd = rankRegion and rankRegion._control
        if dd and not (dd._ddMenu and dd._ddMenu:IsShown()) then UpdateRankChoices() end
    end

    -- LEFT: Filters checkbox dropdown; "Edit Filters" rides the menu as a
    -- pinned top action with a divider (the CDM spell-picker pattern).
    -- TWO-LANE rows: the left checkbox SHOWS a filter's spells (ind.filters,
    -- the classic union), the right red box HIDES them (ind.negFilters --
    -- dropped from the resolved union in BM2_ResolveSpellsOwn; direct Extra
    -- Spells win over the hide lane). Lanes are mutually exclusive per filter.
    do
        local rgn = row._leftRegion
        if rgn._control then rgn._control:Hide() end
        -- Dynamic items (function): the filter list re-evaluates on every
        -- menu open, so filters added/renamed in the editor appear live.
        local function FilterItems()
            local filters = (ns.BM2_Filters and ns.BM2_Filters()) or {}
            local items = {
                { isTopAction = true, label = "Edit Filters", onClick = function()
                    ns.BMP_ShowFilterEditor(ind.filters, ind.negFilters)
                end },
                { isHeader = true, label = "Show", rightLabel = "Hide" },
            }
            for i = 1, #filters do
                items[#items + 1] = { key = filters[i].id, label = filters[i].name, dual = true }
            end
            return items
        end
        local function FilterGet(k, neg)
            if neg then
                return ind.negFilters and ind.negFilters[k] == true
            end
            return ind.filters and ind.filters[k] and true or false
        end
        local function FilterSet(k, v, neg)
            local hadSources = HasRankSources()
            local hadDefault = ns.BM2_RanksEnabled() and ns.BM2_HasDefaultFilter(ind)
            -- Two-lane write: checking one lane clears the other.
            if neg then
                ind.negFilters = ind.negFilters or {}
                ind.negFilters[k] = v and true or nil
                if not next(ind.negFilters) then ind.negFilters = nil end
                if v and ind.filters then ind.filters[k] = nil end
            else
                if not ind.filters then ind.filters = {} end
                ind.filters[k] = v and true or nil
                if v and ind.negFilters then
                    ind.negFilters[k] = nil
                    if not next(ind.negFilters) then ind.negFilters = nil end
                end
            end
            UpdateRankChoices()
            if ns.BM2_Invalidate then ns.BM2_Invalidate() end
            -- Frames and preview now, then the selected tile's icon and
            -- spell list (a widget refresh keeps this menu open).
            if ns._bmReloadAndUpdate then
                ns._bmReloadAndUpdate()
            elseif ns.ReloadFrames then
                ns.ReloadFrames()
            end
            EllesmereUI:RefreshPage()
            if ns.BM2_RanksEnabled()
                and (hadSources ~= HasRankSources() or hadDefault ~= ns.BM2_HasDefaultFilter(ind)) then
                C_Timer.After(0, function() EllesmereUI:RefreshPage(true) end)
            end
        end
        local function FiltersUndone()
            UpdateRankChoices()
            if ns.BM2_Invalidate then ns.BM2_Invalidate() end
            if ns._bmReloadAndUpdate then ns._bmReloadAndUpdate() elseif ns.ReloadFrames then ns.ReloadFrames() end
            if ns.BM2_RanksEnabled() then EllesmereUI:RefreshPage(true) end
        end
        -- Compare Profiles: both lanes of every filter in the saved library (read
        -- as saved: BM2_Filters writes), paired by name, a shipped one by its key:
        -- each profile numbers its filters itself. One only the other profile uses
        -- here is an element of its own; its import creates the filter in A.
        if EllesmereUI.CompareItems then
            local function Lib()
                local p = ns.db and ns.db.profile
                return p and type(p.bm2) == "table" and type(p.bm2.filters) == "table" and p.bm2.filters.list or {}
            end
            local function KeyOf(f) return type(f.preset) == "string" and "p:" .. f.preset or "n:" .. tostring(f.name) end
            -- of several with one name the one used here
            local function Find(key)
                local first
                for _, f in ipairs(Lib()) do
                    if KeyOf(f) == key then
                        if FilterGet(f.id) or FilterGet(f.id, true) then return f end
                        first = first or f
                    end
                end
                return first
            end
            -- Filled when Compare reads the boxes, which it does before the elements.
            local boxed = {}
            local function Items()
                local items = {}
                for _, f in ipairs(Lib()) do
                    local key = KeyOf(f)
                    if not boxed[key] and not ns.BM2_HiddenPresetFilter(f.id) then
                        boxed[key] = true
                        items[#items + 1] = { key = key, label = f.name, dual = true }
                    end
                end
                return items
            end
            EllesmereUI.CompareCheckItems(rgn, "Filters", Items, function(key, neg)
                local f = Find(key)
                return f ~= nil and FilterGet(f.id, neg) or false
            end, nil, function(key, v, neg)
                local f = Find(key)
                if f then FilterSet(f.id, v, neg) end
            end)
            EllesmereUI.CompareItems(rgn, "Filters", function()
                local out, seen = {}, {}
                for _, f in ipairs(Lib()) do
                    local key = KeyOf(f)
                    local lane = not (boxed[key] or seen[key] or ns.BM2_HiddenPresetFilter(f.id))
                        and (FilterGet(f.id, true) and "hide" or FilterGet(f.id) and "show") or nil
                    if lane then
                        seen[key] = true
                        -- without its number: A holds the filter under its own
                        local data = {}
                        for k, v in pairs(f) do if k ~= "id" then data[k] = v end end
                        out[#out + 1] = { key = key, text = f.name, value = lane,
                            chip = EllesmereUI.L(lane == "hide" and "Hide" or "Show"), copy = { lane = lane, filter = data } }
                    end
                end
                -- the spells of a filter both have (as ns.PABMP_CompareFilters): ticked ones count
                wipe(seen)
                for _, any in ipairs(Lib()) do
                    local key = KeyOf(any)
                    if boxed[key] and not seen[key] then
                        local f = Find(key)
                        local on, n = {}, 0
                        for id, v in pairs(f.spells or {}) do if v then on[id], n = true, n + 1 end end
                        out[#out + 1] = { key = "s:" .. key, text = EllesmereUI.Lf("Filter '%1$s': spells", f.name), value = on,
                            chip = n == 1 and EllesmereUI.L("1 spell") or EllesmereUI.Lf("%1$d spells", n),
                            pairOnly = true, diffTip = EllesmereUI.CompareSpellDiff,
                            idle = not (FilterGet(f.id, true) or FilterGet(f.id)),
                            copy = { spells = f.spells or {}, custom = f.custom or {}, exact = f.exact } }
                    end
                    seen[key] = true
                end
                return out
            end, function(key, data)
                local DeepCopy = EllesmereUI.Lite.DeepCopy
                if key:sub(1, 2) == "s:" then
                    local f = Find(key:sub(3))
                    if f and type(data) == "table" then
                        f.spells, f.custom = DeepCopy(data.spells), DeepCopy(data.custom)
                        f.exact = data.exact and DeepCopy(data.exact) or nil
                        if ns.BM2_Invalidate then ns.BM2_Invalidate() end
                    end
                    return
                end
                local f = Find(key)
                if type(data) ~= "table" then
                    -- an undo without the import's step: the lanes go off
                    if f then FilterSet(f.id, false, true); FilterSet(f.id, false) end
                    return
                end
                if not f and type(data.filter) == "table" then
                    f = ns.BM2_AddFilter(data.filter.name)
                    for k, v in pairs(f and data.filter or {}) do
                        f[k] = type(v) == "table" and DeepCopy(v) or v
                    end
                end
                if f then FilterSet(f.id, true, data.lane == "hide" or nil) end
            end, nil, true, FiltersUndone)
        end
        local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 190, rgn:GetFrameLevel() + 2,
            FilterItems,
            FilterGet,
            FilterSet,
            nil, 12, nil, nil, nil, { undoDeep = function() return ind end, undoAfter = FiltersUndone })
        EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
    end

    -- RIGHT: Extra Spells searchable checkbox dropdown; "Custom Spell ID"
    -- rides the menu as a pinned top action above the search bar
    -- (ns.BM2_SpellIdAction).
    do
        local rgn = row._rightRegion
        if rgn._control then rgn._control:Hide() end
        local function HasDirect(id)
            local sp = ind.spells
            if not sp then return false end
            local key = ns.BM2_ForeverPrimary(id)
            for i = 1, #sp do
                if ns.BM2_ForeverPrimary(sp[i]) == key then return true end
            end
            return false
        end
        local idAction = ns.BM2_SpellIdAction(function(id)
            local ex = ns.BM2_DirectExact(ind)
            local was = ex and ex[id]
            local added = true
            for _, sid in ipairs(ind.spells or {}) do
                if sid == id then added = false; break end
            end
            if added then
                ind.spells = ind.spells or {}
                ind.spells[#ind.spells + 1] = id
            end
            ns.BM2_SetSpellExact(ind, id, true)
            ex = ns.BM2_DirectExact(ind)
            if added or (ex and ex[id]) ~= was then
                if ns.ReloadFrames then ns.ReloadFrames() end
                EllesmereUI:RefreshPage(true)
            end
        end)
        -- Universe = curated preset primaries (name-sorted) plus any custom
        -- ids already on the indicator that fall outside it.
        -- Two groups: "Selected" = everything currently assigned (universe
        -- picks AND custom ids alike), "Presets" = the remaining curated
        -- universe. Dynamic items (function): re-evaluated on every menu open, so
        -- grouping and the filter-covered exclusion never go stale. Spells already
        -- provided by the ASSIGNED FILTERS' enabled spells are excluded from Presets
        -- (adding them as extras would be redundant); direct picks always show under
        -- Selected so they can be unchecked.
        local function SpellEntry(id, exact)
            local name = (ns.SPELL_NAME_BY_ID and ns.SPELL_NAME_BY_ID[id])
                or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id))
            local label = name or ("Spell " .. tostring(id))
            if exact and ns.BM2_RankLabel then label = ns.BM2_RankLabel(id, label) end
            -- Truncated rows (long/duplicate names) still need to be told apart on hover.
            return { key = id, label = label, tooltip = label,
                icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) }
        end
        local function ByLabel(a, b) return a.label < b.label end
        -- Compare Profiles: every direct spell, one element each (WoW Forever:
        -- a family's ranks as one, under the menu's key)
        if EllesmereUI.CompareItems then
            EllesmereUI.CompareItems(rgn, "Extra Spells", function()
                local out, seen = {}, {}
                for _, sid in ipairs(ind.spells or {}) do
                    local id = ns.BM2_ForeverPrimary(sid)
                    if not seen[id] then
                        seen[id] = true
                        out[#out + 1] = { key = id, text = SpellEntry(id).label, value = true }
                    end
                end
                return out
            end, true)   -- an import ticks the id in the dropdown below
        end
        local function ExtraItems()
            -- WoW Forever: a rank alternate stands for its family's primary
            -- (BM2_ResolveSpellsOwn), so Presets offers no second row for a
            -- buff already assigned. nil on every other client.
            local ap = ns.BM2_ForeverAltPrimary
            local covered = {}
            if ind.filters and ns.BM2_GetFilter then
                for fid in pairs(ind.filters) do
                    local f = ns.BM2_GetFilter(fid)
                    if f then
                        for id, on in pairs(f.spells) do
                            if on and not ns.BM2_OtherClientSpell(f, id) then
                                covered[id] = true
                                if ap and ap[id] then covered[ap[id]] = true end
                            end
                        end
                    end
                end
            end
            local universe = (ns.BM2_AllPresetSpells and ns.BM2_AllPresetSpells()) or {}
            local selected, rest = {}, {}
            local seen = {}
            local sp = ind.spells or {}
            for i = 1, #sp do
                seen[sp[i]] = true
                if ap and ap[sp[i]] then seen[ap[sp[i]]] = true end
                local ex = ns.BM2_DirectExact(ind)
                local key = ns.BM2_ForeverPrimary(sp[i])
                if not seen["selected:" .. key] then
                    seen["selected:" .. key] = true
                    selected[#selected + 1] = SpellEntry(key, not EllesmereUI.IS_FOREVER and ex and ex[sp[i]])
                end
            end
            for i = 1, #universe do
                local id = universe[i]
                if not seen[id] and not covered[id] then rest[#rest + 1] = SpellEntry(id) end
            end
            table.sort(selected, ByLabel)
            table.sort(rest, ByLabel)
            local items = { idAction }
            if #selected > 0 then
                items[#items + 1] = { isHeader = true, label = "Selected" }
                for i = 1, #selected do items[#items + 1] = selected[i] end
            end
            items[#items + 1] = { isHeader = true, label = "Presets" }
            for i = 1, #rest do items[#items + 1] = rest[i] end
            return items
        end
        local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 190, rgn:GetFrameLevel() + 2,
            ExtraItems,
            HasDirect,
            function(k, v)
                ind.spells = ind.spells or {}
                local hadSources = HasRankSources()
                local wasSelected = HasDirect(k)
                if v then
                    if not HasDirect(k) then ind.spells[#ind.spells + 1] = k end
                else
                    for i = #ind.spells, 1, -1 do
                        local id = ind.spells[i]
                        if ns.BM2_ForeverPrimary(id) == k then
                            table.remove(ind.spells, i)
                            ns.BM2_SetSpellExact(ind, id, false)
                        end
                    end
                end
                UpdateRankChoices()
                -- As for a filter pick: frames, preview and the selected tile now.
                if ns._bmReloadAndUpdate then
                    ns._bmReloadAndUpdate()
                elseif ns.ReloadFrames then
                    ns.ReloadFrames()
                end
                EllesmereUI:RefreshPage()
                if EllesmereUI.IS_FOREVER and wasSelected ~= HasDirect(k) then
                    if hadSources ~= HasRankSources() then
                        C_Timer.After(0, function() EllesmereUI:RefreshPage(true) end)
                    end
                end
            end,
            nil, 10, true, nil, nil, { undoDeep = function() return ind end, undoAfter = function()
                UpdateRankChoices()
                if ns.ReloadFrames then ns.ReloadFrames() end
                if ns.BM2_RanksEnabled() then EllesmereUI:RefreshPage(true) end
            end })
        EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
    end

    local rankCfg
    if EllesmereUI.IS_FOREVER and HasRankSources() then
        rankValues, rankOrder = ns.BM2_ForeverRankChoices(ind)
        rankCfg = { type = "dropdown", text = "Extra Spells Rank", values = rankValues, order = rankOrder,
              tooltip = "Applies to Extra Spells. If a rank is unavailable, the highest available rank is used. With Cast By set to Me, Highest Available uses your highest learned rank.",
              getValue = function() return ind.foreverExtraRank or "all" end,
              setValue = function(v)
                  ind.foreverExtraRank = v
                  if ns._bmReloadAndUpdate then ns._bmReloadAndUpdate()
                  elseif ns.ReloadFrames then ns.ReloadFrames() end
                  if ns._pvBuffTicker then ns.StopPvBuffTicker(); ns.StartPvBuffTicker() end
              end }
    end

    -- SHOW IN (every type): which frames build the indicator. ind.showIn nil =
    -- raid and party frames, "raid" / "party" = only those. The runtime reads
    -- the button's frame kind, so party frames shown in arenas and small raids
    -- count as party. An anchored indicator follows its Anchor To root (one
    -- run), so the dropdown shows the root's value and is locked. With a broken
    -- link it stands alone and its own value counts. The bucket's list is read
    -- here, once: that read can write to the filter library, and the getters below
    -- also run while Spec Overrides traces what they read. Not in a hidden build
    -- (the settings search, Compare Profiles), which writes nothing.
    local siblings = not EllesmereUI._prebuilding and ns._bmSelectedSpecKey and ns.BM2_SpecInds(ns._bmSelectedSpecKey) or nil
    local function EffectiveShowIn()
        -- raw (nothing written): Compare Profiles reads the other profile's list
        return ns.BM2_EffectiveShowIn(ind, ns.BM_RawInds and bucket and ns.BM_RawInds(bucket) or siblings)
    end
    local showInCfg = { type = "dropdown", text = "Show In",
        values = { both = "Raid and Party", raid = "Raid Only", party = "Party Only" },
        order = { "both", "raid", "party" },
        tooltip = "Arena and small-raid party frames count as Party; boss frames as Raid.",
        disabled = function()
            local _, root = EffectiveShowIn()
            return root ~= nil
        end,
        disabledTooltip = "Remove the Anchor To position", rawTooltip = true,
        getValue = function()
            local v = EffectiveShowIn()
            return (v == "raid" or v == "party") and v or "both"
        end,
        setValue = function(v)
            if v == "raid" or v == "party" then ind.showIn = v else ind.showIn = nil end
            if ns.BM2_Invalidate then ns.BM2_Invalidate() end
            -- Frames and preview: the preview shows the indicator only on the
            -- side of its Raid / Party switch that renders it.
            if ns._bmReloadAndUpdate then
                ns._bmReloadAndUpdate()
            elseif ns.ReloadFrames then
                ns.ReloadFrames()
            end
        end }

    -- CUSTOM ORDER (icon/square indicators, beside Show In): opt-in fixed
    -- arrangement. The cog's drag list writes ind.spellOrder; the runtime
    -- renders one engine group per arranged spell in that order (BmSegments
    -- in the containers file) instead of the engine's default in-group sorting.
    if ind.type == "icon" or ind.type == "square" then
        -- Default presentation for anything the user has not arranged yet:
        -- the editing spec's own class spells lead, then class-agnostic
        -- (consumables/no hint), then other classes' (externals etc.). The
        -- STORED arrangement is never re-prioritized -- it is the user's.
        local function EditingClassToken()
            local key = ns._bmSelectedSpecKey
            local specs = ns.BM_HEALER_SPECS
            if key and specs then
                for i = 1, #specs do
                    if specs[i].key == key then return specs[i].classToken end
                end
            end
            local _, cls = UnitClass("player")
            return cls
        end
        local function PrioritizeResolved(list)
            local cls = EditingClassToken()
            local sc = ns.BM2_SpellClass or {}
            local mine, shared, other = {}, {}, {}
            for i = 1, #list do
                local id = list[i]
                local c = sc[id]
                if c == cls then
                    mine[#mine + 1] = id
                elseif c == nil or c == "ALL" then
                    shared[#shared + 1] = id
                else
                    other[#other + 1] = id
                end
            end
            for i = 1, #shared do mine[#mine + 1] = shared[i] end
            for i = 1, #other do mine[#mine + 1] = other[i] end
            return mine
        end
        local orderCfg = { type = "toggle", text = "Custom Order",
              tooltip = "Shows buffs in your arranged order. Only the first 10 are guaranteed.",
              getValue = function() return ind.customOrder == true end,
              setValue = function(v)
                  ind.customOrder = v or nil
                  if v and not ind.spellOrder then
                      -- Seed the arrangement from the current resolved list so
                      -- the ordered groups engage immediately; the cog only
                      -- rearranges from there.
                      local r = (ns.BM2_ResolveSpells and ns.BM2_ResolveSpells(ind)) or ind.spells or {}
                      ind.spellOrder = PrioritizeResolved(r)
                  end
                  if ns.ReloadFrames then ns.ReloadFrames() end
              end }
        local orow
        if rankCfg then
            _r, hh = W:DualRow(parent, sy, showInCfg, rankCfg); sy = sy - hh
            rankRegion = _r._rightRegion
            EllesmereUI.RegisterWidgetRefresh(RefreshRankChoices)
            orow, hh = W:DualRow(parent, sy, orderCfg, EllesmereUI.BlankRowCfg()); sy = sy - hh
        else
            orow, hh = W:DualRow(parent, sy, showInCfg, orderCfg); sy = sy - hh
        end
        do
            local rgn = rankCfg and orow._leftRegion or orow._rightRegion
            -- Effective arrangement: stored order first (stale ids skipped),
            -- then any newly-resolved spells appended in prioritized order.
            -- The cog reads the items again each time its list opens.
            local function OrderItems()
                local resolved = (ns.BM2_ResolveSpells and ns.BM2_ResolveSpells(ind)) or ind.spells or {}
                local present, seen, out = {}, {}, {}
                for i = 1, #resolved do present[resolved[i]] = true end
                local function Add(id)
                    local nm = (ns.SPELL_NAME_BY_ID and ns.SPELL_NAME_BY_ID[id])
                        or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id))
                    out[#out + 1] = { key = id, label = nm or ("Spell " .. tostring(id)) }
                end
                local so = ind.spellOrder
                if so then
                    -- WoW Forever: an entry saved under a rank alternate
                    -- stands for its family's primary. nil elsewhere.
                    local ap = ns.BM2_ForeverAltPrimary
                    for i = 1, #so do
                        local id = so[i]
                        if ap and not present[id] then
                            id = ns.BM2_ForeverOrderSpell(ind, id, resolved)
                        end
                        if present[id] and not seen[id] then
                            seen[id] = true
                            Add(id)
                        end
                    end
                end
                local rest = {}
                for i = 1, #resolved do
                    if not seen[resolved[i]] then rest[#rest + 1] = resolved[i] end
                end
                rest = PrioritizeResolved(rest)
                for i = 1, #rest do Add(rest[i]) end
                return out
            end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Custom Order",
                rows = {
                    { type = "reorder", label = "Buff Order", hint = "Drag to Reorder",
                      maxVisible = 12,
                      items = OrderItems,
                      set = function(keys)
                          ind.spellOrder = keys
                          if ns.ReloadFrames then ns.ReloadFrames() end
                      end,
                      disabled = function() return ind.customOrder ~= true end,
                      disabledTooltip = "Custom Order",
                      -- Compare Profiles: the arrangement in effect
                      cmpOrder = function()
                          local keys = {}
                          for _, it in ipairs(OrderItems()) do keys[#keys + 1] = it.key end
                          return keys
                      end },
                },
            })
        end
    else
        _r, hh = W:DualRow(parent, sy, showInCfg, rankCfg or EllesmereUI.BlankRowCfg()); sy = sy - hh
        if rankCfg then
            rankRegion = _r._rightRegion
            EllesmereUI.RegisterWidgetRefresh(RefreshRankChoices)
        end
    end

    return sy
end

-- Indicator detail pane for the v2 BM page.









