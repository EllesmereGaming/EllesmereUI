if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Fonts_Options.lua
--
--  Appearance > Text, the fonts part: the centralized fonts page (the Text
--  tab adds the Numbers section of EUI_NumberFormat_Options.lua).
--  Top block = the global font settings (Global Font's cog holds Apply to All
--  Game Text, Outline Icon Text and Disable Slug Outline). Below the Numbers
--  section, ONE closed Per module line holds one expandable card per module.
--  Every control on this
--  page is a WRITE-THROUGH MIRROR: it reads and writes the exact same DB key
--  as the module's own options row and calls the same apply path, so editing
--  a value here or in the module page is identical. Settings that live behind
--  a module page's own selection state (per-bar, per-unit, per-icon stores)
--  are link rows that jump to the real setting instead of duplicating it.
--
--  The card header hosts the module's font override dropdown. That dropdown
--  IS the old "PER ADDON FONTS" list: it reads/writes the same
--  EllesmereUIDB.fonts.moduleFonts entries (lazily created on the first
--  non-global pick, pruned when font and outline both return to global), so
--  existing profiles and exports behave identically.
-------------------------------------------------------------------------------

local PAGE_TEXT = "Text"
local GLOBAL_KEY = "_EUIGlobal"
local APPEARANCE_KEY = EllesmereUI.APPEARANCE_KEY

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- Session-only expand state (never saved): each module card, and the Per
-- module line that holds them (closed until clicked; the search prebuild
-- builds it open so the cards' headers are indexed).
local _ftExpanded = {}
local _pmOpen = {}
local PM_KEY = "text"
local ALL_OPEN = setmetatable({}, { __index = function() return true end })

-------------------------------------------------------------------------------
--  Shared helpers
-------------------------------------------------------------------------------

-- Reload popup for font changes; same funnel contract as the module pages:
-- the resolution cache must drop even when the user picks Later, because the
-- new value is already live in the DB.
local function FontReload()
    EllesmereUI.InvalidateFontCache()
    EllesmereUI:ShowConfirmPopup({
        title       = "Reload Required",
        message     = "Font changed. A UI reload is needed to apply the new font.",
        confirmText = "Reload Now",
        cancelText  = "Later",
        reload      = true,
    })
end

-- moduleFonts accessors. No entry and an entry with font/outline "__global"
-- are behaviorally identical (GetModuleFontEntry falls through to the global
-- font either way), so the card rows lazily create entries and prune them
-- back out when both values return to global.
local function FindModuleFontEntry(folder)
    local f = EllesmereUI.GetFontsDB()
    local list = f.moduleFonts
    if not list then return nil end
    for i = 1, #list do
        if list[i].folder == folder then return list[i], i end
    end
    return nil
end

local function EnsureModuleFontEntry(folder, display)
    local f = EllesmereUI.GetFontsDB()
    if not f.moduleFonts then f.moduleFonts = {} end
    local entry = FindModuleFontEntry(folder)
    if not entry then
        entry = { folder = folder, display = display, font = "__global", outline = "__global" }
        f.moduleFonts[#f.moduleFonts + 1] = entry
    end
    return entry
end

local function PruneModuleFontEntry(folder)
    local f = EllesmereUI.GetFontsDB()
    local entry, idx = FindModuleFontEntry(folder)
    if entry and idx and (entry.font or "__global") == "__global"
       and (entry.outline or "__global") == "__global" then
        table.remove(f.moduleFonts, idx)
    end
end

-- Module font and outline picks as undo steps over the fonts DB: undo puts
-- back the very moduleFonts entries (a prune shifts the ones after it) and
-- runs the reload prompt again. The step belongs to the module's card header
-- (set when the card is built); without one the pick runs unrecorded.
local cardHdr = {}
local function ModuleFontStep(folder, label, display, fn)
    local hdr = cardHdr[folder]
    if not hdr then return fn() end
    EllesmereUI._UndoDo(hdr, label, EllesmereUI.L(display), EllesmereUI.GetFontsDB, function()
        FontReload()
        EllesmereUI:RefreshPage()
    end, fn)
end

-- Shared outline dropdown data (safe to share by reference: dropdown menus
-- render only the keys their order lists).
local MODULE_OUTLINE_VALUES = {
    ["__global"] = { text = "EUI Global Outline" },
    ["none"]     = { text = "Drop Shadow" },
    ["outline"]  = { text = "Outline" },
    ["thick"]    = { text = "Thick Outline" },
}
local MODULE_OUTLINE_ORDER = { "__global", "none", "outline", "thick" }

-- Per-module outline row config (left slot of each card's first row).
local function ModuleOutlineCfg(folder, display)
    return { type = "dropdown", text = "Module Outline",
        tooltip = "Overrides the Outline Mode setting above for this module's text.",
        values = MODULE_OUTLINE_VALUES, order = MODULE_OUTLINE_ORDER,
        getValue = function()
            local entry = FindModuleFontEntry(folder)
            return (entry and entry.outline) or "__global"
        end,
        setValue = function(v)
            local entry = FindModuleFontEntry(folder)
            local cur = (entry and entry.outline) or "__global"
            if v == cur then return end
            ModuleFontStep(folder, "Module Outline", display, function()
                if v == "__global" then
                    if entry then
                        entry.outline = "__global"
                        PruneModuleFontEntry(folder)
                    end
                else
                    EnsureModuleFontEntry(folder, display).outline = v
                end
                FontReload()
                -- The Per module line's sentence counts the outlines.
                EllesmereUI:RefreshPage()
            end)
        end }
end

local BLANK, LinkRow, NoteRow = EllesmereUI.BlankRowCfg, EllesmereUI.BuildLinkRow, EllesmereUI.BuildNoteRow

-------------------------------------------------------------------------------
--  Per-module card content builders
--
--  Each builder receives (parent, y, W, tile) and returns the new y. Every
--  row is a write-through mirror of the module's own options row: same DB
--  key, same defaults, same apply call. When the module is disabled its
--  namespace is nil and the card shows only the module font/outline layer.
-------------------------------------------------------------------------------

local NS = EllesmereUI.ModuleNS

local function TileActionBars(parent, y, W, tile)
    local ns = NS(tile.folder)
    local function bars()
        local EAB = ns and ns.EAB
        return EAB and EAB.db and EAB.db.profile and EAB.db.profile.bars
    end
    local function dataBarCfg(label, barKey)
        return { type = "slider", text = label, min = 6, max = 24, step = 1,
            getValue = function()
                local b = bars(); local s = b and b[barKey]
                return (s and s.textSize) or 9
            end,
            setValue = function(v)
                local b = bars(); local s = b and b[barKey]
                if not s then return end
                s.textSize = v
                if ns.ApplyDataBarLayout then ns.ApplyDataBarLayout(barKey) end
            end }
    end
    local _, h
    if ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
            dataBarCfg("XP Bar Text Size", "XPBar"));  y = y - h
        -- WoW Forever has no House Favor bar: its slot is blank there.
        _, h = W:DualRow(parent, y,
            dataBarCfg("Reputation Bar Text Size", "RepBar"),
            EllesmereUI.IS_FOREVER and BLANK()
                or dataBarCfg("House Favor Bar Text Size", "FavorBar"));  y = y - h
        y = LinkRow(parent, y, "Keybind, Macro, Charges & Cooldown Text (per bar)",
            tile.folder, "Bar Display", "TEXT", "Keybind Text Size")
    else
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        y = NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    return y
end

local function TileNameplates(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db() return ns.db and ns.db.profile end
    local DEF = ns.defaults or {}
    -- applyFn: named ns refresher when the module publishes one, otherwise the
    -- module-wide reapply (same repaint the module's own castbar size rows use).
    local function size(label, key, minV, maxV, def, applyName, legacyKey)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = db()
                local v = p and p[key]
                if v == nil and legacyKey and p then v = p[legacyKey] end
                return v or DEF[key] or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                local fn = (applyName and ns[applyName]) or ns.RefreshAllSettings
                if fn then fn() end
            end }
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        size("Friendly Name Size (Bar Mode)", "friendlyNameTextSize", 6, 30, 12, "RefreshFriendlyNameTextSize"));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Friendly Name Size (Name Only)", "friendlyNameSize", 8, 30, 15, "RefreshFriendlyNameSize"),
        size("Friendly NPC Name Size", "friendlyNPCNameSize", 6, 30, 13, "RefreshAllNPCOverlays"));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Top Text Size", "textSlotTopSize", 6, 30, 10),
        size("Center Text Size", "textSlotCenterSize", 6, 30, 10));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Left Text Size", "textSlotLeftSize", 6, 30, 10),
        size("Right Text Size", "textSlotRightSize", 6, 30, 10));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Top Left Text Size", "textSlotTopLeftSize", 6, 30, 10),
        size("Top Right Text Size", "textSlotTopRightSize", 6, 30, 10));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Bottom Left Text Size", "textSlotBottomLeftSize", 6, 30, 10),
        size("Bottom Right Text Size", "textSlotBottomRightSize", 6, 30, 10));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Cast Name Size", "castNameSize", 6, 20, 10),
        size("Cast Timer Size", "castTimerSize", 6, 20, 10));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Cast Target Size", "castTargetSize", 6, 20, 10),
        { type = "slider", text = "Aura Stacks Size", min = 6, max = 20, step = 1,
          getValue = function()
              local p = db()
              return (p and p.auraStackTextSize) or DEF.auraStackTextSize or 11
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.auraStackTextSize = v
              if ns.RefreshAllSettings then ns.RefreshAllSettings() end
              if ns.NPC_ReloadAll then ns.NPC_ReloadAll() end
          end });  y = y - h
    _, h = W:DualRow(parent, y,
        size("Buff Duration Size", "buffDurationTextSize", 6, 20, 11, nil, "auraDurationTextSize"),
        size("Debuff Duration Size", "debuffDurationTextSize", 6, 20, 11, nil, "auraDurationTextSize"));  y = y - h
    _, h = W:DualRow(parent, y,
        size("CC Duration Size", "ccDurationTextSize", 6, 20, 11, nil, "auraDurationTextSize"),
        size("Focus Letter Size", "focusLetterSize", 6, 40, 18));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Distance Text Size", "rangeTextSize", 6, 32, 11, "RangeText_Refresh"),
        size("Quest Objective Text Size", "questObjectiveTextSize", 6, 24, 14, "RefreshQuestObjective"));  y = y - h
    return y
end

local function TileUnitFrames(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK())
    y = y - h
    if ns then
        y = LinkRow(parent, y, "Player, Target & Focus Text Sizes (per unit)",
            tile.folder, "Main Frames", "HEALTH BAR")
        y = LinkRow(parent, y, "Pet & Target-of-Target Text Sizes (per unit)",
            tile.folder, "Mini Frames", "HEALTH BAR")
        y = LinkRow(parent, y, "Boss Frames Text Sizes",
            tile.folder, "Boss Frames", "HEALTH BAR")
        y = LinkRow(parent, y, "Player Aura Bars Text (per bar)",
            tile.folder, "Player Aura Bars", nil)
    else
        y = NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    return y
end

local function TileRaidFrames(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db() return ns.db and ns.db.profile end
    local function RFApply()
        if ns.ReloadFrames then ns.ReloadFrames() end
        if ns.ReloadPartyFrames then ns.ReloadPartyFrames() end
    end
    local function size(label, key, minV, maxV, def)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = db()
                return (p and p[key]) or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                RFApply()
            end }
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        size("Name Size", "nameSize", 6, 26, 10));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Health Text Size", "healthTextSize", 6, 26, 9),
        size("Power Text Size", "powerTextSize", 6, 26, 8));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Heal Absorb Text Size", "healAbsorbTextSize", 6, 26, 9),
        size("Status Text Size", "statusTextSize", 6, 30, 14));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Group Number Size", "groupNumberSize", 6, 30, 10),
        size("Top Name Bar Text Size", "topNameBarTextSize", 6, 30, 11));  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "slider", text = "Healer Mana Text Size", min = 8, max = 24, step = 1,
          getValue = function()
              local p = db()
              local hm = p and p.healerMana
              return (hm and hm.textSize) or 12
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              if not p.healerMana then p.healerMana = {} end
              p.healerMana.textSize = v
              if ns.HM_Rebuild then ns.HM_Rebuild() else RFApply() end
          end },
        size("Level Size", "levelTextSize", 6, 26, 10));  y = y - h
    y = LinkRow(parent, y, "Party-Specific Text Sizes",
        tile.folder, "Party", "TEXT DISPLAY")
    y = LinkRow(parent, y, "Buff Manager Text (per indicator)",
        tile.folder, "Buff Manager", nil)
    y = LinkRow(parent, y, "Debuff Manager Text (per tile)",
        tile.folder, "Debuff Manager", nil)
    return y
end

local function TileCooldownManager(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK())
    y = y - h
    if ns then
        y = LinkRow(parent, y, "Icon Duration, Stack & Keybind Text (per bar)",
            tile.folder, "CDM Bars", "ICON DISPLAY", "Duration Size")
        y = LinkRow(parent, y, "Tracking Bar Name, Timer & Stacks Text (per bar)",
            tile.folder, "Tracking Bars", "BAR LAYOUT")
    else
        y = NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    return y
end

local function TileResourceBars(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db() return _G._ERB_AceDB and _G._ERB_AceDB.profile end
    local function RBApply() if _G._ERB_Apply then _G._ERB_Apply() end end
    local function size(label, tableKey, key, minV, maxV, def)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = db()
                local t = p and p[tableKey]
                return (t and t[key]) or def
            end,
            setValue = function(v)
                local p = db()
                local t = p and p[tableKey]
                if not t then return end
                t[key] = v
                RBApply()
            end }
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        size("Health Text Size", "health", "textSize", 8, 24, 11));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Power Text Size", "primary", "textSize", 8, 24, 11),
        size("Class Resource Text Size", "secondary", "textSize", 8, 24, 11));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Cast Bar Text Size", "castBar", "spellTextSize", 8, 24, 11),
        size("Cast Bar Timer Size", "castBar", "timerSize", 8, 24, 11));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Totem Timer Size", "totemBar", "timerSize", 6, 24, 11), BLANK());  y = y - h
    return y
end

local function TileAuraBuffReminders(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db() return _G._EABR_AceDB and _G._EABR_AceDB.profile end
    local nameFontValues, nameFontOrder = EllesmereUI.BuildFontDropdownData()
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Name Font",
          values = nameFontValues, order = nameFontOrder,
          getValue = function()
              local p = db()
              return (p and p.display and p.display.nameFont) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not (p and p.display) then return end
              p.display.nameFont = (v ~= "__global") and v or nil
              if _G._EABR_RequestRefresh then _G._EABR_RequestRefresh() end
          end },
        { type = "slider", text = "Name Text Size", min = 6, max = 30, step = 1,
          getValue = function()
              local p = db()
              return (p and p.display and p.display.textSize) or 11
          end,
          setValue = function(v)
              local p = db(); if not (p and p.display) then return end
              p.display.textSize = v
              if _G._EABR_RequestRefresh then _G._EABR_RequestRefresh() end
          end });  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Item Count Font",
          values = nameFontValues, order = nameFontOrder,
          getValue = function()
              local p = db()
              return (p and p.display and p.display.countFont) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not (p and p.display) then return end
              p.display.countFont = (v ~= "__global") and v or nil
              if _G._EABR_RequestRefresh then _G._EABR_RequestRefresh() end
          end },
        { type = "slider", text = "Item Count Text Size", min = 6, max = 30, step = 1,
          getValue = function()
              local p = db()
              return (p and p.display and p.display.countSize) or 16
          end,
          setValue = function(v)
              local p = db(); if not (p and p.display) then return end
              p.display.countSize = v
              if _G._EABR_RequestRefresh then _G._EABR_RequestRefresh() end
          end });  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Mana Warning Font",
          values = nameFontValues, order = nameFontOrder,
          getValue = function()
              local p = db()
              return (p and p.consumables and p.consumables.rcManaWarnFont) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not (p and p.consumables) then return end
              p.consumables.rcManaWarnFont = (v ~= "__global") and v or nil
              if _G._EABR_RCWarnApply then _G._EABR_RCWarnApply() end
          end },
        { type = "slider", text = "Mana Warning Text Size", min = 10, max = 72, step = 1,
          getValue = function()
              local p = db()
              return (p and p.consumables and p.consumables.rcManaWarnSize) or 48
          end,
          setValue = function(v)
              local p = db(); if not (p and p.consumables) then return end
              p.consumables.rcManaWarnSize = v
              if _G._EABR_RCWarnApply then _G._EABR_RCWarnApply() end
          end });  y = y - h
    return y
end

local function TileQoL(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    -- Flat EllesmereUIDB keys with a parent-published apply fn.
    local function gsize(label, key, minV, maxV, def, applyName)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                return (EllesmereUIDB and EllesmereUIDB[key]) or def
            end,
            setValue = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB[key] = v
                local fn = EllesmereUI[applyName]
                if fn then fn() end
            end }
    end
    -- Quality of Life keys that follow profiles (EllesmereUI.QoLExtrasGet / QoLExtrasSet,
    -- defined by that module, which is loaded here: the tile is a note while it is off).
    local function psize(label, key, minV, maxV, def, applyName)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function() return EllesmereUI.QoLExtrasGet(key) or def end,
            setValue = function(v)
                EllesmereUI.QoLExtrasSet(key, v)
                local fn = EllesmereUI[applyName]
                if fn then fn() end
            end }
    end
    local function brDB()
        local d = _G._EUI_BattleRes_DB and _G._EUI_BattleRes_DB()
        return d and d.profile and d.profile.battleRes
    end
    local function brSize(label, key, minV, maxV, def)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = brDB()
                return (p and p[key]) or def
            end,
            setValue = function(v)
                local p = brDB(); if not p then return end
                p[key] = v
                if _G._EUI_BattleRes_Apply then _G._EUI_BattleRes_Apply() end
            end }
    end
    local function blDB()
        local d = _G._EUI_BattleRes_DB and _G._EUI_BattleRes_DB()
        return d and d.profile and d.profile.bloodlust
    end
    -- Bloodlust writes its own key but reads through the Battle Res value,
    -- exactly like the module's own sliders.
    local function blSize(label, key, minV, maxV, def)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local bl, br = blDB(), brDB()
                return (bl and bl[key]) or (br and br[key]) or def
            end,
            setValue = function(v)
                local bl = blDB(); if not bl then return end
                bl[key] = v
                if _G._EUI_Bloodlust_Apply then _G._EUI_Bloodlust_Apply() end
            end }
    end
    -- Slots fill left to right, top to bottom. WoW Forever has no keystone
    -- popup, no Battle Res indicator and no Bloodlust Tracker, so their slots
    -- are left out there and the rest close up, with a blank only in an odd
    -- last slot.
    local FOREVER = EllesmereUI.IS_FOREVER
    local slots = {}
    local function add(cfg) slots[#slots + 1] = cfg end
    add(ModuleOutlineCfg(tile.folder, tile.display))
    add(gsize("Map Coordinates Text Size", "mapCoordsTextSize", 8, 24, 12, "_applyMapCoords"))
    add(psize("Group Death Alert Text Size", "groupDeathTextSize", 14, 64, 34, "_applyGroupDeathAlert"))
    add(psize("Combat Alert Text Size", "combatAlertTextSize", 14, 64, 22, "_applyCombatAlertFrame"))
    add({ type = "slider", text = "FPS Counter Text Size", min = 8, max = 30, step = 1,
          getValue = function()
              if EllesmereUI.QoLExtrasGet then
                  return EllesmereUI.QoLExtrasGet("fpsTextSize") or 12
              end
              return (EllesmereUIDB and EllesmereUIDB.fpsTextSize) or 12
          end,
          setValue = function(v)
              if EllesmereUI.QoLExtrasSet then EllesmereUI.QoLExtrasSet("fpsTextSize", v) end
              if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
          end })
    add(psize("Durability Warning Text Size", "durWarnTextSize", 10, 50, 30, "_durWarnApplySettings"))
    add(psize("Target Distance Text Size", "targetDistanceTextSize", 10, 48, 18, "_applyTargetDistanceFrame"))
    if not FOREVER then
        add({ type = "slider", text = "Keystone Popup Text Size", min = 8, max = 16, step = 1,
              getValue = function()
                  local t = EllesmereUIDB and EllesmereUIDB.keystonePopup
                  return (t and t.textSize) or 11
              end,
              setValue = function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  if not EllesmereUIDB.keystonePopup then EllesmereUIDB.keystonePopup = {} end
                  EllesmereUIDB.keystonePopup.textSize = v
                  if _G._EUI_RefreshKeystonePopup then _G._EUI_RefreshKeystonePopup() end
              end })
    end
    if not FOREVER then
        add(brSize("Battle Res Duration Size", "durationSize", 8, 30, 12))
        add(brSize("Battle Res Count Size", "countSize", 8, 20, 11))
        add(brSize("Battle Res Text Size", "textSize", 8, 40, 14))
        local brFontValues, brFontOrder = EllesmereUI.BuildFontDropdownData()
        add({ type = "dropdown", text = "Battle Res Font",
              values = brFontValues, order = brFontOrder,
              getValue = function()
                  local p = brDB()
                  return (p and p.font) or "__global"
              end,
              setValue = function(v)
                  local p = brDB(); if not p then return end
                  p.font = v
                  if _G._EUI_BattleRes_Apply then _G._EUI_BattleRes_Apply() end
              end })
        add({ type = "dropdown", text = "Battle Res Outline",
              values = { ["__global"] = { text = "EUI Global Default" },
                         ["none"]     = { text = "Drop Shadow" },
                         ["outline"]  = { text = "Outline" },
                         ["thick"]    = { text = "Thick Outline" } },
              order = { "__global", "none", "outline", "thick" },
              getValue = function()
                  local p = brDB()
                  return (p and p.outlineMode) or "__global"
              end,
              setValue = function(v)
                  local p = brDB(); if not p then return end
                  p.outlineMode = v
                  if _G._EUI_BattleRes_Apply then _G._EUI_BattleRes_Apply() end
              end })
        add(blSize("Bloodlust Duration Size", "durationSize", 8, 30, 12))
        add(blSize("Bloodlust Count Size", "countSize", 8, 20, 11))
    end
    add({ type = "slider", text = "Movement Alert Text Size", min = 8, max = 72, step = 1,
          tooltip = "Changing the alert's Display Mode resets this size.",
          getValue = function()
              local d = _G._EUI_MovementAlert_DB and _G._EUI_MovementAlert_DB()
              local ma = d and d.profile and d.profile.movementAlert
              return (ma and ma.textSize) or 24
          end,
          setValue = function(v)
              local d = _G._EUI_MovementAlert_DB and _G._EUI_MovementAlert_DB()
              local ma = d and d.profile and d.profile.movementAlert
              if not ma then return end
              ma.textSize = v
              if EllesmereUI._applyMovementAlert then EllesmereUI._applyMovementAlert() end
              if EllesmereUI._applyTimeSpiral then EllesmereUI._applyTimeSpiral() end
              if EllesmereUI._applyGateway then EllesmereUI._applyGateway() end
          end })
    for i = 1, #slots, 2 do
        _, h = W:DualRow(parent, y, slots[i], slots[i + 1] or BLANK());  y = y - h
    end
    return y
end

local function TileChat(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local ECHAT = ns.ECHAT
    local function db()
        return _G._ECHAT_DB and _G._ECHAT_DB.profile and _G._ECHAT_DB.profile.chat
    end
    local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
    -- Edit box picker: same faces plus a "Chat Font" inherit entry first,
    -- mirroring the module's own dropdown.
    local ebValues, ebOrder = EllesmereUI.BuildFontDropdownData()
    ebValues["__chat"] = { text = "Chat Font" }
    table.insert(ebOrder, 1, "__chat")
    local function ChatReload(msg)
        EllesmereUI:ShowConfirmPopup({
            title       = "Reload Required",
            message     = msg,
            confirmText = "Reload Now",
            cancelText  = "Later",
            reload      = true,
        })
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        { type = "dropdown", text = "Chat Font", undoReload = true,
          values = fontValues, order = fontOrder,
          getValue = function()
              local p = db()
              return (p and p.font) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.font = v
              ChatReload("Font changed. A UI reload is needed to apply the new font.")
          end });  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Chat Outline Mode", undoReload = true,
          values = { ["__global"] = { text = "EUI Global Default" },
                     ["none"]     = { text = "Drop Shadow" },
                     ["outline"]  = { text = "Outline" },
                     ["thick"]    = { text = "Thick Outline" } },
          order = { "__global", "none", "outline", "thick" },
          getValue = function()
              local p = db()
              return (p and p.outlineMode) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.outlineMode = v
              ChatReload("Outline mode changed. A UI reload is needed to apply.")
          end },
        { type = "slider", text = "Chat Font Size", min = 8, max = 27, step = 1,
          getValue = function()
              local p = db()
              if p and p.chatFontSize then return p.chatFontSize end
              local cf = _G.ChatFrame1
              if cf and cf.GetFont then
                  local _, fh = cf:GetFont()
                  if fh and fh > 0 then return math.floor(fh + 0.5) end
              end
              return 14
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.chatFontSize = v
              if ECHAT and ECHAT.ApplyChatFontSize then ECHAT.ApplyChatFontSize(v) end
          end });  y = y - h
    -- Blizzard Style shows Blizzard's own chat tabs (their stock font), so the
    -- tab font row hides there; Classic's painted tabs still use it.
    local BS = EllesmereUI.BlizzStyle
    local function TabFontGate(cfg)
        if BS and BS.Active("chat") == "blizzard" then BS.Gate("chat", cfg) end
        return cfg
    end
    _, h = W:DualRow(parent, y,
        TabFontGate({ type = "dropdown", text = "Tab Font",
          values = fontValues, order = fontOrder,
          getValue = function()
              local p = db()
              return (p and p.tabFont) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.tabFont = v
              if ECHAT and ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
              if ECHAT and ECHAT.ApplyTabLayout then ECHAT.ApplyTabLayout() end
          end }),
        TabFontGate({ type = "slider", text = "Tab Font Size", min = 8, max = 24, step = 1,
          getValue = function()
              local p = db()
              return (p and p.tabFontSize) or 11
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.tabFontSize = v
              if ECHAT and ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
              if ECHAT and ECHAT.ApplyTabLayout then ECHAT.ApplyTabLayout() end
          end }));  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Edit Box Font",
          values = ebValues, order = ebOrder,
          getValue = function()
              local p = db()
              return (p and p.editBoxFont) or "__chat"
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.editBoxFont = v
              if ECHAT and ECHAT.ApplyFonts then ECHAT.ApplyFonts() end
          end },
        { type = "slider", text = "Edit Box Font Size", min = 8, max = 24, step = 1,
          getValue = function()
              local p = db()
              if p and p.editBoxFontSize then return p.editBoxFontSize end
              if FCF_GetChatWindowInfo then
                  local _, sz = FCF_GetChatWindowInfo(1)
                  if sz and sz > 0 then return math.floor(sz + 0.5) end
              end
              return 12
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.editBoxFontSize = v
              if ECHAT and ECHAT.ApplyFonts then ECHAT.ApplyFonts() end
          end });  y = y - h
    return y
end

local function TileMythicTimer(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db() return _G._EMT_AceDB and _G._EMT_AceDB.profile end
    local function MTApply() if _G._EMT_ApplyTimer then _G._EMT_ApplyTimer() end end
    local function size(label, key, minV, maxV, def, fallbackKey)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = db()
                if not p then return def end
                return p[key] or (fallbackKey and p[fallbackKey]) or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                MTApply()
            end }
    end
    local function subSize(label, getT, minV, maxV, def, key, applyName)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local t = getT()
                return (t and t[key]) or def
            end,
            setValue = function(v)
                local t = getT(); if not t then return end
                t[key] = v
                local fn = ns[applyName]
                if fn then fn() else MTApply() end
            end }
    end
    local function tsb() local p = db(); return p and p.tsb end
    local function tfbT() local p = db(); return p and p.tfb and p.tfb.target end
    local function tfbF() local p = db(); return p and p.tfb and p.tfb.focus end
    local function kt() local p = db(); return p and p.kickTracker end
    local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        { type = "dropdown", text = "Timer Font",
          tooltip = "Timer clock only. Other Mythic+ text uses the module font.",
          values = fontValues, order = fontOrder,
          getValue = function()
              local p = db()
              return (p and p.timerFont) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.timerFont = v
              MTApply()
          end });  y = y - h
    _, h = W:DualRow(parent, y,
        size("Title Size", "titleSize", 8, 24, 16),
        size("Affix Size", "affixSize", 6, 20, 12));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Timer Size", "timerTextSize", 10, 32, 20),
        size("Objectives Size", "objectivesSize", 8, 20, 12));  y = y - h
    _, h = W:DualRow(parent, y,
        size("+3 Threshold Text Size", "thresholdPlusThreeSize", 6, 20, 12, "thresholdSize"),
        size("+2 Threshold Text Size", "thresholdPlusTwoSize", 6, 20, 12, "thresholdSize"));  y = y - h
    _, h = W:DualRow(parent, y,
        size("+1 Threshold Text Size", "thresholdPlusOneSize", 6, 20, 12, "thresholdSize"),
        size("Enemy Forces Text Size", "enemyForcesTextSize", 8, 24, 12, "objectivesSize"));  y = y - h
    _, h = W:DualRow(parent, y,
        subSize("Cast Bars Name Size", tsb, 6, 20, 10, "nameSize", "TSB_Refresh"),
        subSize("Cast Bars Timer Size", tsb, 6, 20, 10, "timerSize", "TSB_Refresh"));  y = y - h
    _, h = W:DualRow(parent, y,
        subSize("Cast Bars Target Size", tsb, 6, 20, 10, "targetSize", "TSB_Refresh"),
        subSize("Target Cast Bar Name Size", tfbT, 6, 22, 11, "nameSize", "TFB_Refresh"));  y = y - h
    _, h = W:DualRow(parent, y,
        subSize("Target Cast Bar Timer Size", tfbT, 6, 22, 11, "timerSize", "TFB_Refresh"),
        subSize("Target Cast Bar Target Size", tfbT, 6, 20, 10, "targetSize", "TFB_Refresh"));  y = y - h
    _, h = W:DualRow(parent, y,
        subSize("Focus Cast Bar Name Size", tfbF, 6, 22, 11, "nameSize", "TFB_Refresh"),
        subSize("Focus Cast Bar Timer Size", tfbF, 6, 22, 11, "timerSize", "TFB_Refresh"));  y = y - h
    _, h = W:DualRow(parent, y,
        subSize("Focus Cast Bar Target Size", tfbF, 6, 20, 10, "targetSize", "TFB_Refresh"),
        subSize("Kick Tracker Timer Size", kt, 6, 24, 11, "timerSize", "KT_Refresh"));  y = y - h
    _, h = W:DualRow(parent, y,
        subSize("Kick Tracker Bar Name Size", kt, 6, 24, 11, "barNameSize", "KT_Refresh"),
        subSize("Kick Tracker Bar Timer Size", kt, 6, 24, 11, "barTimerSize", "KT_Refresh"));  y = y - h
    return y
end

local function TileDamageMeters(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db()
        return _G._EDM_DB and _G._EDM_DB.profile and _G._EDM_DB.profile.dm
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        { type = "slider", text = "Header Text Size", min = 8, max = 18, step = 1,
          getValue = function()
              local p = db()
              return (p and p.hdrFontSize) or 11
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.hdrFontSize = v
              if ns.ApplyHeader then ns.ApplyHeader() end
          end });  y = y - h
    local function barSize(label, key)
        return { type = "slider", text = label, min = 8, max = 18, step = 1,
            getValue = function()
                local p = db()
                return (p and (p[key] or p.fontSize)) or 11
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                if ns.RefreshMeter then ns.RefreshMeter() end
            end }
    end
    _, h = W:DualRow(parent, y,
        barSize("Bar Left Text Size", "leftFontSize"),
        barSize("Bar Right Text Size", "rightFontSize"));  y = y - h
    _, h = W:DualRow(parent, y,
        { type = "slider", text = "Standalone Timer Size", min = 10, max = 40, step = 1,
          getValue = function()
              local p = db()
              return (p and p.standaloneTimerSize) or 26
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.standaloneTimerSize = v
              if ns.ApplySATimer then ns.ApplySATimer() end
          end },
        { type = "slider", text = "Spell History Text Size", min = 8, max = 16, step = 1,
          getValue = function()
              local p = db()
              local sh = p and p.spellHistory
              return (sh and sh.textSize) or 11
          end,
          setValue = function(v)
              local p = db(); if not (p and p.spellHistory) then return end
              p.spellHistory.textSize = v
              if ns.ApplySpellHistory then ns.ApplySpellHistory() end
          end });  y = y - h
    return y
end

local function TileBags(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db()
        return EllesmereUI._bagsDB and EllesmereUI._bagsDB.profile
    end
    local function TextSizes()
        if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
        if _G.EUI_BankFrame and _G.EUI_BankFrame.RefreshTextSizes then _G.EUI_BankFrame:RefreshTextSizes() end
    end
    local function size(label, key, minV, maxV, def, applyFn)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = db()
                return (p and p[key]) or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                applyFn()
            end }
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        size("Category Title Size", "bagCatTitleSize", 8, 16, 11, function()
            if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
        end));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Item Count Text Size", "bagCountFontSize", 8, 16, 11, TextSizes),
        size("Item Level Text Size", "itemlevelFontSize", 8, 16, 12, TextSizes));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Set Name Text Size", "bagSetNameFontSize", 7, 14, 9, TextSizes),
        size("BoE / Warbound Text Size", "bagBindTypeFontSize", 8, 16, 11, TextSizes));  y = y - h
    _, h = W:DualRow(parent, y,
        size("List Text Size", "bagListFontSize", 8, 16, 11, function()
            if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
            if _G.EUI_BankFrame and _G.EUI_BankFrame.RefreshBank then _G.EUI_BankFrame:RefreshBank() end
        end),
        BLANK());  y = y - h
    return y
end

local function TileMinimap(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    local function db()
        return _G._EMM_DB and _G._EMM_DB.profile and _G._EMM_DB.profile.minimap
    end
    local function size(label, key, minV, maxV, def)
        return { type = "slider", text = label, min = minV, max = maxV, step = 1,
            getValue = function()
                local p = db()
                return (p and p[key]) or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                if _G._EMM_ApplyMinimap then _G._EMM_ApplyMinimap() end
            end }
    end
    -- Scale rows apply exactly like the module's own cogs: SetScale on the
    -- text block's host frame, no full minimap reapply.
    local function scale(label, key, def, frameName)
        return { type = "slider", text = label, min = 0.5, max = 2.0, step = 0.01,
            getValue = function()
                local p = db()
                return (p and p[key]) or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                local f = _G[frameName]
                if f and f.SetScale then f:SetScale(v) end
            end }
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        size("FPS Text Size", "fpsTextSize", 8, 30, 12));  y = y - h
    _, h = W:DualRow(parent, y,
        size("Difficulty Text Size", "diffTextSize", 8, 24, 12),
        scale("Clock Scale", "clockScale", 1.15, "_EBS_ClockBg"));  y = y - h
    _, h = W:DualRow(parent, y,
        scale("Zone Text Scale", "locationScale", 1.15, "_EBS_LocationBg"),
        scale("Coordinates Scale", "coordsScale", 1.0, "_EBS_CoordFrame"));  y = y - h
    _, h = W:DualRow(parent, y,
        scale("FPS/MS Scale", "fpsScale", 1.0, "_EBS_FpsBg"), BLANK());  y = y - h
    return y
end

local function TileQuestTracker(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    -- Stock styles keep Blizzard's own tracker text (sized by Edit Mode's
    -- Text Size), so none of these settings apply there.
    local BS = EllesmereUI.BlizzStyle
    if BS and BS.Get("questtracker") then
        return NoteRow(parent, y, EllesmereUI.Lf("%1$s is active: the tracker keeps Blizzard's own text.", EllesmereUI.L(BS.Label("questtracker"))))
    end
    local function db()
        return _G._EQT_DB and _G._EQT_DB.profile and _G._EQT_DB.profile.questTracker
    end
    local function QTApply()
        local EQT = ns.EQT
        if not EQT then return end
        if EQT.RestyleAll then EQT.RestyleAll() end
        if EQT.UpdateVisibility then EQT.UpdateVisibility() end
        if EQT.ApplyBackground then EQT.ApplyBackground() end
        if EQT.RefreshStateDriver then EQT.RefreshStateDriver() end
    end
    local function size(label, key, def)
        return { type = "slider", text = label, min = 8, max = 24, step = 1,
            getValue = function()
                local p = db()
                return (p and p[key]) or def
            end,
            setValue = function(v)
                local p = db(); if not p then return end
                p[key] = v
                QTApply()
            end }
    end
    local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        { type = "dropdown", text = "Quest Tracker Font", undoReload = true,
          tooltip = "Overrides the module font above.",
          values = fontValues, order = fontOrder,
          getValue = function()
              local p = db()
              return (p and p.font) or "__global"
          end,
          setValue = function(v)
              local p = db(); if not p then return end
              p.font = v
              -- The custom tracker (WoW Forever) restyles live.
              if ns.UseCustomTracker and ns.UseCustomTracker() then
                  EllesmereUI.InvalidateFontCache()
                  QTApply()
                  return
              end
              FontReload()
          end });  y = y - h
    _, h = W:DualRow(parent, y,
        size("Header Font Size", "headerFontSize", 13),
        size("Title Font Size", "titleFontSize", 12));  y = y - h
    if ns.UseCustomTracker and ns.UseCustomTracker() then
        _, h = W:DualRow(parent, y,
            size("Objective Font Size", "objectiveFontSize", 10),
            size("Zone Text Size", "customZoneFontSize", 13));  y = y - h
    else
        _, h = W:DualRow(parent, y,
            size("Objective Font Size", "objectiveFontSize", 10), BLANK());  y = y - h
    end
    return y
end

local function TileBlizzardSkin(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h
    if not ns then
        _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK());  y = y - h
        return NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display),
        { type = "slider", text = "Tooltip Font Size Scale", min = 0.7, max = 1.5, step = 0.05,
          format = "%.0f%%", displayMul = 100,
          getValue = function()
              return (EllesmereUIDB and EllesmereUIDB.tooltipFontScale) or 1.0
          end,
          setValue = function(v)
              if not EllesmereUIDB then EllesmereUIDB = {} end
              EllesmereUIDB.tooltipFontScale = v
          end });  y = y - h
    local enchSizeCfg = { type = "slider", text = "Enchant Text Size", min = 6, max = 20, step = 1,
          getValue = function()
              return (EllesmereUIDB and EllesmereUIDB.charSheetEnchantSize) or 9
          end,
          setValue = function(v)
              if not EllesmereUIDB then EllesmereUIDB = {} end
              EllesmereUIDB.charSheetEnchantSize = v
              if EllesmereUI._refreshCharSheetSlotLabels then EllesmereUI._refreshCharSheetSlotLabels() end
          end }
    -- WoW Forever has no skyriding (the Dragon Riding HUD never loads there),
    -- so the enchant size sits alone in the last row.
    _, h = W:DualRow(parent, y,
        enchSizeCfg,
        EllesmereUI.IS_FOREVER and BLANK() or
        { type = "slider", text = "Dragonriding Speed Text Size", min = 6, max = 32, step = 1,
          getValue = function()
              local p = ns.edrDB and ns.edrDB.profile and ns.edrDB.profile.speedText
              return (p and p.size) or 12
          end,
          setValue = function(v)
              local p = ns.edrDB and ns.edrDB.profile and ns.edrDB.profile.speedText
              if not p then return end
              p.size = v
              if ns.edrRedraw then ns.edrRedraw() end
          end });  y = y - h
    return y
end

local function TileDataBars(parent, y, W, tile)
    local ns = NS(tile.folder)
    local _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK())
    y = y - h
    if ns then
        y = LinkRow(parent, y, "Text Scale (per data bar)",
            tile.folder, "DataBars", "BAR SETTINGS", "Text Scale")
    else
        y = NoteRow(parent, y, EllesmereUI.Lf("Enable %1$s to edit its text settings.", EllesmereUI.L(tile.display)))
    end
    return y
end

local function TileFontOnly(parent, y, W, tile)
    local _, h = W:DualRow(parent, y, ModuleOutlineCfg(tile.folder, tile.display), BLANK())
    return y - h
end

-- Combat Text Size: Blizzard's floating combat text scale CVar, the row of
-- GLOBAL FONT and of the Combat Text card.
local function CombatTextSizeCfg()
    return { type = "slider", text = "Combat Text Size", min = 0.5, max = 2.5, step = 0.1,
        getValue = function() return tonumber(GetCVar("WorldTextScale_v2")) or 1 end,
        setValue = function(v)
            if InCombatLockdown() then return end
            v = math.floor(v * 10 + 0.5) / 10
            EllesmereUI.SetCVar("WorldTextScale_v2", v)
        end }
end

-- Combat and world text: engine globals that only apply at login, plus the
-- floating combat text scale CVar. The font pickers stay on their original
-- pages (curated list + logout flow); this card mirrors the size and links
-- to the rest.
local function TileCombatText(parent, y, W, tile)
    local _, h = W:DualRow(parent, y, CombatTextSizeCfg(), BLANK());  y = y - h
    y = LinkRow(parent, y, "Combat Text Font (logout required)",
        GLOBAL_KEY, "General", "COMBAT", "Combat Text Font")
    return y
end

-------------------------------------------------------------------------------
--  Card list -- ADDON_ROSTER order (Party Mode is skipped: it has no font
--  consumers and no addon key in the per-module font system), plus the
--  synthetic Combat Text card at the end.
-------------------------------------------------------------------------------

-- Modules whose stock styles (Style page key) keep Blizzard's own text, so the
-- card's module font override is blocked while one of them is active.
local TILE_STYLE_KEYS = {
    EllesmereUIQuestTracker = "questtracker",
    EllesmereUIFriends      = "friends",
}

local TILE_BUILDERS = {
    EllesmereUIActionBars        = { TileActionBars,       "Bar button text, XP/Rep bar text" },
    EllesmereUINameplates        = { TileNameplates,       "Names, cast bar and aura text on nameplates" },
    EllesmereUIUnitFrames        = { TileUnitFrames,       "Health, power, cast bar and aura text (per unit)" },
    EllesmereUIRaidFrames        = { TileRaidFrames,       "Names, health and indicator text on raid and party frames" },
    EllesmereUICooldownManager   = { TileCooldownManager,  "Icon duration, stacks, keybinds and tracking bar text" },
    EllesmereUIResourceBars      = { TileResourceBars,     "Health, power, class resource, cast and totem bar text" },
    EllesmereUIAuraBuffReminders = { TileAuraBuffReminders,"Reminder names, item counts and the mana warning" },
    EllesmereUIQoL               = { TileQoL,              EllesmereUI.IS_FOREVER and "Alert and tracker text"
                                                               or "Alerts, trackers, battle res and popup text" },
    EllesmereUIForeverEssentials = { TileFontOnly,         "Font face and outline only" },
    EllesmereUIBlizzardSkin      = { TileBlizzardSkin,     EllesmereUI.IS_FOREVER and "Tooltip text scale and enchant text"
                                                               or "Tooltip text scale, enchant text and dragonriding speed" },
    EllesmereUIFriends           = { TileFontOnly,         "Font face and outline only" },
    EllesmereUIMythicTimer       = { TileMythicTimer,      "M+ timer, objectives, thresholds and spell bar text" },
    EllesmereUIQuestTracker      = { TileQuestTracker,     "Tracker font and per-line text sizes" },
    EllesmereUIMinimap           = { TileMinimap,          "Clock, zone, coordinates, FPS and difficulty text" },
    EllesmereUIChat              = { TileChat,             "Chat windows, tabs and the input field" },
    EllesmereUIDamageMeters      = { TileDamageMeters,     "Window header, bar and timer text" },
    EllesmereUIBags              = { TileBags,             "Item count, item level, category and label text" },
    EllesmereUIDataBars          = { TileDataBars,         "Per-bar text scale" },
    EllesmereUIQuickdraw         = { TileFontOnly,         "Font face and outline only" },
    EllesmereUISimpleLootCouncil = { TileFontOnly,         "Font face and outline only" },
}

local function BuildTileList()
    local tiles = {}
    local roster = EllesmereUI.ADDON_ROSTER or {}
    for _, entry in ipairs(roster) do
        local def = not entry.comingSoon and TILE_BUILDERS[entry.folder]
        if def then
            tiles[#tiles + 1] = {
                key = entry.folder, folder = entry.folder, display = entry.display,
                desc = def[2], buildContent = def[1], hasFontDD = true,
            }
        end
    end
    tiles[#tiles + 1] = {
        key = "combatText", display = "Combat & World Text",
        desc = "Floating combat text and world name text (engine settings)",
        buildContent = TileCombatText, hasFontDD = false,
    }
    return tiles
end

-------------------------------------------------------------------------------
--  Font card (adapted from the Window Skins card pattern)
-------------------------------------------------------------------------------

local function BuildFontCard(parent, y, W, tile)
    return EllesmereUI.BuildModuleCard(parent, y, W, tile, {
        enabled = (not tile.folder) or NS(tile.folder) ~= nil,
        expanded = _ftExpanded, descW = 440,
        -- "Aa" glyph rendered in the module's currently resolved face, so the
        -- card shows the active font at a glance.
        glyph = function(hdr, enabled)
            if tile.folder then cardHdr[tile.folder] = hdr end
            local PP = EllesmereUI.PanelPP
            local glyph = CreateFrame("Frame", nil, hdr)
            PP.Size(glyph, 26, 20)
            PP.Point(glyph, "LEFT", hdr, "LEFT", 14, 0)
            local glyphText = glyph:CreateFontString(nil, "OVERLAY")
            glyphText:SetPoint("CENTER")
            local addonKey = tile.folder and EllesmereUI._folderToAddonKey and EllesmereUI._folderToAddonKey[tile.folder]
            local glyphPath = (EllesmereUI.GetFontPath(addonKey))
                or "Fonts\\FRIZQT__.TTF"
            glyphText:SetFont(glyphPath, 15, "")
            glyphText:SetTextColor(1, 1, 1, enabled and 0.85 or 0.3)
            glyphText:SetText("Aa")
        end,
        -- Module font dropdown on the header: the per-module override layer
        -- (the old PER ADDON FONTS entry), editable without expanding the card.
        headerDD = tile.hasFontDD and function(hdr)
            local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
            local dd = EllesmereUI.BuildDropdownControl(hdr, 190, hdr:GetFrameLevel() + 2,
                fontValues, fontOrder,
                function()
                    local entry = FindModuleFontEntry(tile.folder)
                    return (entry and entry.font) or "__global"
                end,
                function(v)
                    local entry = FindModuleFontEntry(tile.folder)
                    local cur = (entry and entry.font) or "__global"
                    if v == cur then return end
                    ModuleFontStep(tile.folder, "Module Font", tile.display, function()
                        if v == "__global" then
                            if entry then
                                entry.font = "__global"
                                PruneModuleFontEntry(tile.folder)
                            end
                        else
                            EnsureModuleFontEntry(tile.folder, tile.display).font = v
                        end
                        FontReload()
                        -- The Per module line's sentence names the fonts.
                        EllesmereUI:RefreshPage()
                    end)
                end)
            EllesmereUI.PanelPP.Point(dd, "RIGHT", hdr, "RIGHT", -44, 0)
            -- A module whose stock style keeps Blizzard's own text: the override
            -- has nothing to apply to there.
            local styleKey = TILE_STYLE_KEYS[tile.folder]
            if styleKey and EllesmereUI.BlizzStyle then EllesmereUI.BlizzStyle.BlockInline(styleKey, dd) end
            return dd
        end or nil,
    })
end

-- The Per module line's sentence: which modules have a font, or an outline,
-- of their own (an entry set to anything but the global one). FontName(key)
-- names a font. Read only: no entry is made.
local function PerModuleSummary(tiles, FontName)
    local L = EllesmereUI.L
    local fonts, outlines, firstOutline = {}, 0, nil
    for _, tile in ipairs(tiles) do
        local entry = tile.hasFontDD and FindModuleFontEntry(tile.folder)
        if entry then
            if (entry.font or "__global") ~= "__global" then
                fonts[#fonts + 1] = { L(tile.display), FontName(entry.font) }
            end
            if (entry.outline or "__global") ~= "__global" then
                outlines = outlines + 1
                firstOutline = firstOutline or L(tile.display)
            end
        end
    end
    local s
    if #fonts == 0 then
        s = EllesmereUI.L("Every module uses the Global Font.")
    elseif #fonts == 1 then
        s = EllesmereUI.Lf("Every module uses the Global Font, except %1$s, which has %2$s.", fonts[1][1], fonts[1][2])
    elseif #fonts <= 3 then
        local parts = {}
        for i, f in ipairs(fonts) do parts[i] = f[1] .. " (" .. f[2] .. ")" end
        s = EllesmereUI.Lf("Every module uses the Global Font, except %1$s.", table.concat(parts, ", "))
    else
        s = EllesmereUI.Lf("%1$d modules have a font of their own; the rest use the Global Font.", #fonts)
    end
    if outlines == 1 then
        s = s .. " " .. EllesmereUI.Lf("%1$s has its own outline.", firstOutline)
    elseif outlines > 1 then
        s = s .. " " .. EllesmereUI.Lf("%1$d modules have their own outline.", outlines)
    end
    return s
end

-------------------------------------------------------------------------------
--  Deep-link pre-hook: before a jump into the module font cards, open the
--  Per module line and expand the card the section names (a card header), or
--  every card (a row inside one), so section scroll/highlight can land inside
--  card content (same pattern as the Window Skins page). A jump to a section
--  above the line (Global Font, Numbers) leaves both as they are.
-------------------------------------------------------------------------------
local TOP_SECTIONS = { "GLOBAL FONT", "ABBREVIATED NUMBERS", "FULL NUMBERS" }
local function IsTopSection(name)
    if type(name) ~= "string" then return false end
    for i = 1, #TOP_SECTIONS do
        local k = TOP_SECTIONS[i]
        if name == k or name == EllesmereUI.L(k) then return true end
    end
    return false
end

-- The card whose header is the section (its search section: the module
-- name and the card's description), else nil.
local function CardOfSection(name)
    if type(name) ~= "string" then return nil end
    local L = EllesmereUI.L
    for _, tile in ipairs(BuildTileList()) do
        local desc = tile.desc or ""
        if name == tile.display .. " " .. desc or name == L(tile.display) .. " " .. L(desc) then return tile.key end
    end
    return nil
end

do
    local origNav = EllesmereUI.NavigateToElementSettings
    function EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
        -- The original refuses in combat: no page state changes then.
        if InCombatLockdown() then
            return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
        end
        -- An old pair (Global Settings > Fonts) lands here as the Text tab.
        local m, p = EllesmereUI._ResolveMovedPage(moduleName, pageName)
        if m == APPEARANCE_KEY and p == PAGE_TEXT and (sectionName or highlightText)
           and not IsTopSection(sectionName) then
            local changed = false
            if not _pmOpen[PM_KEY] then
                _pmOpen[PM_KEY] = true
                changed = true
            end
            local one = CardOfSection(sectionName)
            for _, tile in ipairs(BuildTileList()) do
                if (not one or tile.key == one) and not _ftExpanded[tile.key] then
                    _ftExpanded[tile.key] = true
                    changed = true
                end
            end
            if changed and EllesmereUI.InvalidatePageCache then
                EllesmereUI:InvalidatePageCache()
            end
        end
        return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
    end
end

-------------------------------------------------------------------------------
--  The Text preview: names and values, icon text, combat text, a tooltip,
--  and Chat while it has a font of its own, each in the font its module draws
--  with now (its per-module font and outline), the values in the Number
--  Format. On the look engine's preview host (registered at the first page
--  build: this file loads before the engine), built once a session and
--  repainted only when what it shows changed. The name and chat lines take a
--  font family (other players' writing).
-------------------------------------------------------------------------------
local TEXT_PV = "text"
local pvText = { groups = {} }

-- A Latin-only sample: its shadow object, then its face (repainted the same way).
local function PlainFace(fs, path, size, flags, shadow)
    EllesmereUI.PrimeFontShadow(fs, shadow)
    fs:SetFont(path, size, flags or "")
end

local function TextGroup(host, text)
    local PK = EllesmereUI._Looks.PreviewKit
    local grp = PK.Group(host, text, {})
    grp.label:SetText(text)
    grp.fs = {}
    pvText.groups[#pvText.groups + 1] = grp
    return grp
end

-- A sample line of a group, top down from under its label.
local function TextLine(grp, y, r, g, b, a)
    local fs = grp.frame:CreateFontString(nil, "OVERLAY")
    fs:SetPoint("TOPLEFT", grp.frame, "TOPLEFT", 0, y)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetTextColor(r, g, b, a or 1)
    grp.fs[#grp.fs + 1] = fs
    return fs
end

local function BuildTextPreview(host)
    local PP = EllesmereUI.PanelPP
    local PK = EllesmereUI._Looks.PreviewKit
    local top = -PK.LABEL_H - 2
    pvText.empty = PK.Host(host)
    local g = TextGroup(host, EllesmereUI.L("Names and values"))
    pvText.name = TextLine(g, top, 1, 1, 1)
    pvText.values = TextLine(g, top - 22, 1, 1, 1, 0.88)
    pvText.names = g
    g = TextGroup(host, EllesmereUI.L("Icon text"))
    local icon = CreateFrame("Frame", nil, g.frame)
    PP.Size(icon, 44, 44)
    PP.Point(icon, "TOPLEFT", g.frame, "TOPLEFT", 0, top)
    local art = icon:CreateTexture(nil, "ARTWORK")
    art:SetAllPoints(icon)
    art:SetTexture("Interface\\Icons\\Spell_Holy_HolyBolt")
    art:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    EllesmereUI.MakeBorder(icon, 0, 0, 0, 1, PP)
    local function IconText(point, x, y)
        local fs = icon:CreateFontString(nil, "OVERLAY")
        fs:SetPoint(point, icon, point, x, y)
        fs:SetTextColor(1, 1, 1, 1)
        return fs
    end
    pvText.keybind, pvText.cd, pvText.count = IconText("TOPRIGHT", -3, -2), IconText("CENTER", 0, 0), IconText("BOTTOMRIGHT", -3, 2)
    g.w, g.h = 44, PK.LABEL_H + 2 + 44
    pvText.icons = g
    g = TextGroup(host, EllesmereUI.L("Combat text"))
    pvText.hit = TextLine(g, top, 1, 0.886, 0.478)
    pvText.hit2 = TextLine(g, top - 30, 1, 1, 1)
    pvText.combat = g
    g = TextGroup(host, EllesmereUI.L("Tooltip"))
    pvText.tipTitle = TextLine(g, top, 1, 1, 1)
    pvText.tipLine = TextLine(g, top - 18, 1, 1, 1, 0.82)
    pvText.tip = g
    -- Only the tag in the (custom) color (PK.TaggedText).
    g = TextGroup(host, PK.TaggedText(PK.CUSTOM_CODE, "%1$s (own font)", EllesmereUI.L("Chat")))
    pvText.chat1 = TextLine(g, top, 0.667, 0.827, 0.447)
    pvText.chat2 = TextLine(g, top - 18, 0.247, 0.78, 0.922)
    pvText.chatGrp = g
end

-- A group's size from its lines (the icon group keeps its own).
local function FitTextGroup(grp, gap)
    if grp == pvText.icons then return end
    local PK = EllesmereUI._Looks.PreviewKit
    local w, h = 10, PK.LABEL_H + 2
    for i, fs in ipairs(grp.fs) do
        w = math.max(w, math.ceil(fs:GetStringWidth() or 0))
        local _, size = fs:GetFont()
        h = h + (size or 12) + (i > 1 and gap or 0)
    end
    grp.w, grp.h = w, h
end

local paintParts = {}
local function PaintTextPreview(host)
    local E = EllesmereUI
    local uf, ab, tt, chat = E.GetFontPath("unitFrames"), E.GetFontPath("actionBars"), E.GetFontPath("blizzardSkin"), E.GetFontPath("chat")
    local global = E.GetFontPath(nil)
    local combat = _G.DAMAGE_TEXT_FONT or global
    local ownChat = E._ModuleNS and E._ModuleNS.EllesmereUIChat ~= nil and E.GetFontName("chat") ~= E.GetFontName(nil)
    local values = E.AbbreviateValue(412345, "health") .. "   82%"
    local EG = E.ELLESMERE_GREEN
    local p = paintParts
    wipe(p)
    p[1], p[2], p[3], p[4], p[5], p[6] = uf, ab, tt, chat, global, combat
    p[7], p[8], p[9] = E.GetFontOutlineFlag("unitFrames"), E.GetFontOutlineFlag("blizzardSkin"), E.GetFontOutlineFlag("chat")
    p[10], p[11], p[12] = tostring(E.GetFontUseShadow("unitFrames")), tostring(E.GetFontUseShadow("blizzardSkin")), tostring(ownChat)
    p[13], p[14] = values, ("%.3f,%.3f,%.3f"):format(EG.r, EG.g, EG.b)
    local key = table.concat(p, "|")
    local w = host:GetWidth()
    if key == pvText.key and w == pvText.laidW then return end
    local ufFlags, ufShadow = E.GetFontOutlineFlag("unitFrames"), E.GetFontUseShadow("unitFrames")
    E.SetFontFamily(pvText.name, uf, 17, ufFlags, ufShadow)
    pvText.name:SetText("Ellesmere")
    PlainFace(pvText.values, uf, 13, ufFlags, ufShadow)
    pvText.values:SetText(values)
    -- The texts after the faces: a string with no font refuses SetText.
    local iconFlags = E.OutlineFlagForMode("outline")
    PlainFace(pvText.keybind, ab, 10, iconFlags, false)
    PlainFace(pvText.cd, ab, 15, iconFlags, false)
    PlainFace(pvText.count, ab, 10, iconFlags, false)
    pvText.keybind:SetText("S1"); pvText.cd:SetText("12"); pvText.count:SetText("3")
    PlainFace(pvText.hit, combat, 26, "OUTLINE", false)
    PlainFace(pvText.hit2, combat, 14, "OUTLINE", false)
    pvText.hit:SetText("4,218"); pvText.hit2:SetText("1,204")
    local ttFlags, ttShadow = E.GetFontOutlineFlag("blizzardSkin"), E.GetFontUseShadow("blizzardSkin")
    PlainFace(pvText.tipTitle, tt, 13, ttFlags, ttShadow)
    pvText.tipTitle:SetTextColor(EG.r, EG.g, EG.b, 1)
    pvText.tipTitle:SetText((C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(20473)) or "Holy Shock")
    PlainFace(pvText.tipLine, tt, 11, ttFlags, ttShadow)
    pvText.tipLine:SetText(SPELL_RANGE and SPELL_RANGE:format("40") or "40 yd range")
    pvText.chatGrp.on = ownChat
    pvText.chatGrp.frame:SetShown(ownChat)
    if ownChat then
        local chFlags, chShadow = E.GetFontOutlineFlag("chat"), E.GetFontUseShadow("chat")
        E.SetFontFamily(pvText.chat1, chat, 13, chFlags, chShadow)
        E.SetFontFamily(pvText.chat2, chat, 13, chFlags, chShadow)
        pvText.chat1:SetText("[Tov]: pull in 5"); pvText.chat2:SetText("[Mira]: ready")
    end
    for _, grp in ipairs(pvText.groups) do
        if grp ~= pvText.chatGrp then
            grp.on = true
            grp.frame:Show()
        end
        FitTextGroup(grp, 6)
    end
    pvText.empty:Hide()
    E._Looks.PreviewKit.Layout(host, pvText.groups, E._Looks.PreviewKit.ROW_PAD)
    -- Kept only once painted on a shown host (a hidden one may measure 0).
    pvText.key = host:IsVisible() and key or nil
    pvText.laidW = w
end

local textPreviewOn
local function BuildTextPreviewRow(parent, y)
    local Looks = EllesmereUI._Looks
    if not textPreviewOn then
        textPreviewOn = true
        Looks.RegisterPreview(TEXT_PV, { height = 110, build = BuildTextPreview, paint = PaintTextPreview })
    end
    return Looks.BuildPreview(parent, y, TEXT_PV)
end

-------------------------------------------------------------------------------
--  Page builder (dispatched from the Appearance module registration in
--  EUI_Appearance_Options.lua): the preview, GLOBAL FONT (Global Font | Name
--  Font, Outline Mode | Game Text Scale), then beforeModuleFonts(parent, y) ->
--  y when given (the Text tab's Numbers), then the Per module line with the
--  font cards.
-------------------------------------------------------------------------------

function _G._EUI_BuildFontsPage(pageName, parent, yOffset, beforeModuleFonts)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    parent._showRowDivider = true

    -- Reverse folder -> addonKey map for the card glyphs (built once).
    if not EllesmereUI._folderToAddonKey then
        local map = {}
        for key, folder in pairs(EllesmereUI._addonKeyToFolder or {}) do
            map[folder] = key
        end
        EllesmereUI._folderToAddonKey = map
    end

    y = BuildTextPreviewRow(parent, y)

    -------------------------------------------------------------------
    --  GLOBAL FONT section (moved from the old Fonts & Colors page)
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "GLOBAL FONT", y);  y = y - h

    -- Glyph-restricted locales (CJK, Cyrillic): most bundled fonts are Latin-only and cannot render the script, so the picker
    -- offers "System Default" plus external SharedMedia fonts (which may carry the right glyphs).
    local localeRestricted = EllesmereUI.LOCALE_FONT_FALLBACK ~= nil
    -- ruRU is only PARTLY restricted: the faces listed in FONT_CYRILLIC carry the full
    -- Cyrillic block (verified cmap), so they are offered as normal entries and
    -- ResolveFontName honours them. CJK keeps the old System-Default-only picker.
    local localeCyrillic = localeRestricted and EllesmereUI.LOCALE_SCRIPT == "cyrillic"

    local fontDropValues = { _menuOpts = EllesmereUI.FONT_MENU_OPTS }
    local fontDropOrder  = {}
    if localeRestricted then
        fontDropValues[EllesmereUI.SYSTEM_FONT_KEY] = { text = "System Default", font = EllesmereUI.LOCALE_FONT_FALLBACK }
        fontDropOrder[#fontDropOrder + 1] = EllesmereUI.SYSTEM_FONT_KEY
        if localeCyrillic then
            -- Cyrillic-capable bundled faces, kept in FONT_ORDER sequence so the
            -- picker matches the Latin-locale ordering. Latin-only bundles stay out.
            local FONT_DIR_CYR = EllesmereUI.MEDIA_PATH .. "fonts\\"
            local sepDone = false
            for _, name in ipairs(EllesmereUI.FONT_ORDER) do
                local cyrFile = name ~= "---" and EllesmereUI.FONT_CYRILLIC[name]
                    and EllesmereUI.FONT_FILES[name]
                if cyrFile then
                    if not sepDone then
                        fontDropOrder[#fontDropOrder + 1] = "---"
                        sepDone = true
                    end
                    fontDropValues[name] = {
                        text = (EllesmereUI.FONT_DISPLAY_NAMES and EllesmereUI.FONT_DISPLAY_NAMES[name]) or name,
                        font = FONT_DIR_CYR .. cyrFile,
                    }
                    fontDropOrder[#fontDropOrder + 1] = name
                end
            end
        else
            -- Expressway is the informed Latin opt-in, using a distinct sentinel key so the untouched default still maps to System Default.
            fontDropValues[EllesmereUI.EXPRESSWAY_FORCED_KEY] = { text = EllesmereUI.LatinOnlyFontLabel(),
                font = EllesmereUI.MEDIA_PATH .. "fonts\\EUI Highway.ttf" }
            fontDropOrder[#fontDropOrder + 1] = EllesmereUI.EXPRESSWAY_FORCED_KEY
        end
        EllesmereUI.AppendExternalSharedMediaFonts(fontDropValues, fontDropOrder)
    else
        -- Blizzard Default first: the client's own standard UI font. The
        -- glyph-restricted branch above skips it (its "System Default" entry
        -- already is the client's own font).
        fontDropValues[EllesmereUI.BLIZZARD_FONT_KEY] = { text = "Blizzard Default",
            font = EllesmereUI.GetBlizzardFontPath() }
        fontDropOrder[#fontDropOrder + 1] = EllesmereUI.BLIZZARD_FONT_KEY
        fontDropValues[EllesmereUI.BLIZZARD_CHAT_FONT_KEY] = { text = "Blizzard Chat",
            font = EllesmereUI.GetBlizzardChatFontPath() }
        fontDropOrder[#fontDropOrder + 1] = EllesmereUI.BLIZZARD_CHAT_FONT_KEY
        fontDropOrder[#fontDropOrder + 1] = "---"
        local FONT_DIR_GLOBAL = EllesmereUI.MEDIA_PATH .. "fonts\\"
        for _, name in ipairs(EllesmereUI.FONT_ORDER) do
            if name == "---" then
                fontDropOrder[#fontDropOrder + 1] = "---"
            else
                local path = EllesmereUI.FONT_BLIZZARD[name]
                    or (FONT_DIR_GLOBAL .. (EllesmereUI.FONT_FILES[name] or "EUI Highway.ttf"))
                local displayName = (EllesmereUI.FONT_DISPLAY_NAMES and EllesmereUI.FONT_DISPLAY_NAMES[name]) or name
                fontDropValues[name] = { text = displayName, font = path }
                fontDropOrder[#fontDropOrder + 1] = name
            end
        end
        EllesmereUI.AppendSharedMediaFonts(fontDropValues, fontDropOrder, { keyByName = true })
    end

    local outlineModeValues = {
        ["none"]    = { text = "Drop Shadow" },
        ["outline"] = { text = "Outline" },
        ["thick"]   = { text = "Thick Outline" },
    }
    local outlineModeOrder = { "none", "outline", "thick" }

    -- Name Font: text floating above characters/NPCs. Independent of
    -- Global Font, modelled on Combat Text Font: both drive a Blizzard global the engine reads once at login (UNIT_NAME_FONT /
    -- DAMAGE_TEXT_FONT), so both need a LOGOUT (not FontReload's reload) and treat "Blizzard Default" as leave-it-alone. Applied in EllesmereUI_Startup.lua.
    local NAME_FONT_DEFAULT = "__default"
    local nameFontValues, nameFontOrder = {}, {}
    do
        -- Same faces as Global Font (SharedMedia included) but a private copy: prepending a default entry to the shared tables would leak into the Global Font list too.
        nameFontValues[NAME_FONT_DEFAULT] = { text = "Blizzard Default", font = "Fonts\\FRIZQT__.TTF" }
        nameFontOrder[1] = NAME_FONT_DEFAULT
        -- Blizzard Chat sits with Blizzard Default above the divider, as in Global Font.
        local chatKey = EllesmereUI.BLIZZARD_CHAT_FONT_KEY
        if fontDropValues[chatKey] then
            nameFontOrder[2] = chatKey
            nameFontValues[chatKey] = fontDropValues[chatKey]
        end
        nameFontOrder[#nameFontOrder + 1] = "---"
        for _, k in ipairs(fontDropOrder) do
            -- Skip the Blizzard Default sentinel: this list's own "__default"
            -- entry means "leave the engine's name font untouched", which is
            -- the same visual result with the correct do-nothing semantics.
            -- Collapse the separator that followed it so no doubled divider.
            if k ~= EllesmereUI.BLIZZARD_FONT_KEY and k ~= chatKey then
                if k ~= "---" or nameFontOrder[#nameFontOrder] ~= "---" then
                    nameFontOrder[#nameFontOrder + 1] = k
                end
                if k ~= "---" then nameFontValues[k] = fontDropValues[k] end
            end
        end
    end

    -- Global Font | Name Font. Global Font's cog holds the settings that
    -- change how it reaches the game: Apply to All Game Text, Outline Icon
    -- Text and Disable Slug Outline.
    local globalFontRow
    globalFontRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Global Font", undoDeep=EllesmereUI.GetFontsDB,
          values=fontDropValues, order=fontDropOrder,
          getValue=function()
              local g = EllesmereUI.GetFontsDB().global or "Expressway"
              -- Cyrillic locales list Expressway as a normal entry, so an older
              -- __expressway opt-in collapses onto it (same file) instead of falling
              -- through to System Default and misreporting the active face.
              if localeCyrillic and g == EllesmereUI.EXPRESSWAY_FORCED_KEY then return "Expressway" end
              -- In glyph-restricted locales a stored Latin-only bundled font maps to the System Default entry; a chosen SM font shows as-is.
              if localeRestricted and not fontDropValues[g] then return EllesmereUI.SYSTEM_FONT_KEY end
              return g
          end,
          setValue=function(v)
              EllesmereUI.GetFontsDB().global = v
              local rl = EllesmereUI._widgetRefreshList
              if rl then for i2 = 1, #rl do rl[i2]() end end
              FontReload()
          end },
        { type="dropdown", text="Name Font", undoDeep=EllesmereUI.GetFontsDB,
          -- Colored inline rather than via tooltipOpts.color, which would tint the explanation red along with the warning.
          tooltip="Separate from Global Font. |cffff4d4dRequires a re-log or restart of WoW.|r",
          values=nameFontValues, order=nameFontOrder,
          getValue=function()
              local n = EllesmereUI.GetFontsDB().unitNameFont
              if not n or not nameFontValues[n] then return NAME_FONT_DEFAULT end
              return n
          end,
          setValue=function(v)
              local fdb = EllesmereUI.GetFontsDB()
              -- nil, not the sentinel, so startup code can tell "leave Blizzard alone" without knowing the key.
              fdb.unitNameFont = (v ~= NAME_FONT_DEFAULT) and v or nil
              fdb.unitNameFontPath = (v ~= NAME_FONT_DEFAULT)
                  and nameFontValues[v].font or nil
              -- No apply call: the engine already cached the global, so the change lands next login (same as Combat Text Font).
              EllesmereUI:ShowConfirmPopup({
                  title       = "Logout Required",
                  message     = "Name font changes require a logout to character select to take effect. This is a WoW engine limitation.",
                  confirmText = "Okay",
                  cancelText  = "Later",
              })
          end });  y = y - h

    -- Outline Icon Text: per-module control over icon-overlay text (stack
    -- counts, durations, keybinds). Checked (default) forces a crisp
    -- outline; unchecked follows Outline Mode. Disable Slug Outline:
    -- per-profile (rides profile export/import), drops the SLUG token from
    -- every outline (body/icon/aura text, Outline Mode itself). Off by
    -- default; both need a reload. Outside the prebuild guard: the search
    -- pass indexes the cog's rows.
    EllesmereUI.BuildInlineCog(globalFontRow._leftRegion, {
        title = "Global Font",
        rows = {
            { type="toggle", label="Apply to All Game Text",
              tooltip="Also changes Blizzard's own game text. Requires a UI reload.",
              get=function() return EllesmereUI.GetFontsDB().applyToAllGameText == true end,
              set=function(v)
                  EllesmereUI.GetFontsDB().applyToAllGameText = v and true or false
                  FontReload()
              end },
            -- Undo over the Fonts store: its reload prompt keeps the step.
            { type="reordercheck", label="Outline Icon Text", ddWidth=190,
              undoDeep=EllesmereUI.GetFontsDB, undoAfter=function() FontReload() end,
              hint=EllesmereUI.L("Unchecked follows Outline Mode"),
              items={
                  { key = "actionBars", label = "Action Bars Icons",         fixed = true },
                  { key = "unitFrames", label = "Unit Frames Icons",         fixed = true },
                  { key = "cdm",        label = "CDM Icons",                 fixed = true },
                  { key = "raidFrames", label = "Raid & Party Frames Icons", fixed = true },
                  { key = "bags",       label = "Bags Icons",                fixed = true },
              },
              get=function(k)
                  local f = EllesmereUI.GetFontsDB()
                  local t = (f and f.outlineIconText) or (EllesmereUIDB and EllesmereUIDB.outlineIconText)
                  return not (t and t[k] == false)
              end,
              set=function(k, v)
                  -- Per-profile (rides profile export); seed from the legacy account-global table on first write so other modules' choices carry over.
                  local f = EllesmereUI.GetFontsDB()
                  if type(f.outlineIconText) ~= "table" then
                      local t = {}
                      local seed = EllesmereUIDB and EllesmereUIDB.outlineIconText
                      if type(seed) == "table" then
                          for kk, vv in pairs(seed) do t[kk] = vv end
                      end
                      f.outlineIconText = t
                  end
                  f.outlineIconText[k] = v and true or false
                  FontReload()
              end },
            { type="toggle", label="Disable Slug Outline",
              tooltip="Slug outlines look sharper but can look slightly thicker.",
              get=function() return EllesmereUI.IsSlugDisabled() end,
              set=function(v)
                  EllesmereUI.GetFontsDB().neverShowSlug = v and true or false
                  FontReload()
              end },
        },
    })

    -- Outline Mode | Game Text Scale. Game Text Scale multiplies Blizzard
    -- font-object sizes in the same login pass as Apply to All Game Text
    -- (EllesmereUI.ApplyGlobalFontToGameText) but works with or without the
    -- face swap. 100 = untouched (stored as nil); the pass runs once from
    -- native sizes, so no compounding. The reload prompt is drag-aware:
    -- mid-drag setValues only mark pending (EllesmereUI._sliderDragging, the
    -- same contract CommitInput reads), and EndDrag's final setValue runs with
    -- the counter already cleared, so one prompt fires per drag -- or
    -- immediately for a typed value.
    do
        local gtsPending
        _, h = W:DualRow(parent, y,
            { type="dropdown", text="Outline Mode", undoDeep=EllesmereUI.GetFontsDB,
              values=outlineModeValues, order=outlineModeOrder,
              getValue=function()
                  local v = EllesmereUI.GetFontsDB().outlineMode or "none"
                  if v == "shadow" then v = "none" end
                  return v
              end,
              setValue=function(v)
                  EllesmereUI.GetFontsDB().outlineMode = v
                  local rl = EllesmereUI._widgetRefreshList
                  if rl then for i2 = 1, #rl do rl[i2]() end end
                  FontReload()
              end },
            { type="slider", text="Game Text Scale", undoReload=true, min=75, max=125, step=5,
              tooltip="Requires a UI reload.",
              getValue=function() return EllesmereUI.GetFontsDB().gameTextScale or 100 end,
              setValue=function(v)
                  local f = EllesmereUI.GetFontsDB()
                  local changed = (f.gameTextScale or 100) ~= v
                  if changed then
                      f.gameTextScale = v ~= 100 and v or nil
                  end
                  if EllesmereUI._sliderDragging then
                      if changed then gtsPending = true end
                      return
                  end
                  if changed or gtsPending then
                      gtsPending = nil
                      FontReload()
                  end
              end });  y = y - h
    end

    -- UI Font Scale | UI Minimum Font Size: scales text sizes across EllesmereUI
    -- modules (unit/raid frames, nameplates, bags, window skins, tooltips, etc.)
    -- without altering Blizzard's native game font objects or the /eui panel.
    -- 100% / 0 store nil (off, zero cost). Drag-aware reload prompt, matching
    -- Game Text Scale above.
    do
        local ufsPending, ufmPending
        _, h = W:DualRow(parent, y,
            { type="slider", text="UI Font Scale", undoReload=true, min=75, max=160, step=5,
              tooltip="Scales text size across EllesmereUI modules without changing Blizzard's own game text or the /eui panel. Requires a UI reload.",
              getValue=function() return EllesmereUI.GetFontsDB().uiFontScale or 100 end,
              setValue=function(v)
                  local f = EllesmereUI.GetFontsDB()
                  local changed = (f.uiFontScale or 100) ~= v
                  if changed then
                      f.uiFontScale = v ~= 100 and v or nil
                  end
                  if EllesmereUI._sliderDragging then
                      if changed then ufsPending = true end
                      return
                  end
                  if changed or ufsPending then
                      ufsPending = nil
                      FontReload()
                  end
              end },
            { type="slider", text="UI Minimum Font Size", undoReload=true, min=0, max=16, step=1,
              tooltip="Raises small EllesmereUI text to at least this size (0 = no minimum). Leaves Blizzard game text and the /eui panel unchanged. Requires a UI reload.",
              getValue=function() return EllesmereUI.GetFontsDB().uiFontMinSize or 0 end,
              setValue=function(v)
                  local f = EllesmereUI.GetFontsDB()
                  local changed = (f.uiFontMinSize or 0) ~= v
                  if changed then
                      f.uiFontMinSize = v > 0 and v or nil
                  end
                  if EllesmereUI._sliderDragging then
                      if changed then ufmPending = true end
                      return
                  end
                  if changed or ufmPending then
                      ufmPending = nil
                      FontReload()
                  end
              end });  y = y - h
    end

    -- Combat Text Font | Combat Text Size (owner 2026-11-30): Blizzard's
    -- floating combat text, the dropdown Global Settings > General > COMBAT
    -- shows and the scale its Combat Text cog sets.
    _, h = W:DualRow(parent, y, EllesmereUI._CombatTextFontCfg(), CombatTextSizeCfg());  y = y - h

    _, h = W:Spacer(parent, y, 20);  y = y - h

    if beforeModuleFonts then y = beforeModuleFonts(parent, y) end

    -------------------------------------------------------------------
    --  Per module: ONE closed line holding the module font cards, its
    --  description the sentence saying which modules have a font or an
    --  outline of their own. Each card's header dropdown is the per-module
    --  font override; expanded content mirrors the module's own text
    --  settings.
    -------------------------------------------------------------------
    -- A module's font by the name its card's header dropdown shows (that
    -- list's keys, which in glyph-restricted locales differ from Global
    -- Font's), else Global Font's. Built on the first name asked for.
    local moduleFontValues
    local function FontName(key)
        moduleFontValues = moduleFontValues or EllesmereUI.BuildFontDropdownData()
        local v = moduleFontValues[key] or fontDropValues[key]
        if type(v) == "table" and v.text then return EllesmereUI.L(v.text) end
        return tostring(key)
    end
    local tiles = BuildTileList()
    local pm = { key = PM_KEY, display = "Per module", desc = PerModuleSummary(tiles, FontName) }
    pm.buildContent = function(par, yy, WW)
        local _, hh = WW:SectionHeader(par, "MODULE FONTS", yy);  yy = yy - hh
        for _, tile in ipairs(tiles) do
            yy = BuildFontCard(par, yy, WW, tile)
        end
        return yy
    end
    y = EllesmereUI.BuildModuleCard(parent, y, W, pm, {
        enabled = true, noSearch = true, descW = 600,
        expanded = EllesmereUI._prebuilding and ALL_OPEN or _pmOpen,
        glyph = EllesmereUI._Looks.PerModuleGlyph,
    })
    if not EllesmereUI._prebuilding and pm._descFS then
        local fs = pm._descFS
        EllesmereUI.RegisterWidgetRefresh(function() fs:SetText(PerModuleSummary(tiles, FontName)) end)
    end

    y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI.L("Fonts are not part of a theme: switching themes leaves them as they are."))

    -- Framework contract: return the positive total content height
    -- (contentFrame:SetHeight consumes it), never the final negative y.
    return math.abs(y)
end
