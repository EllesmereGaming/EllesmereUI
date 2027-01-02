if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIDataBars_Options.lua
--  The "DataBars" options page for the multi-bar engine.
--
--  Layout:
--    * Content header: bar selector dropdown (rename/delete inline), "+ New
--      Bar" template card strip, and an interactive preview of the selected
--      bar. Preview segments click-navigate to their block's section.
--    * Body: Bar Settings (topped by the Auto Sized / Even Split mode
--      toggle), then one section per block (in bar order); adding blocks =
--      the preview strip's "+" tile. Zero bars renders a template-card
--      empty state instead. (The old per-block % divider-drag machinery in
--      the strip is dormant: IsPctBlock returns false for every boundary.)
--
--  Everything here talks to the runtime exclusively through the ns.* API
--  listed at the top of EllesmereUIDataBars.lua.
-------------------------------------------------------------------------------

local ADDON_NAME = "EllesmereUIDataBars"
local ns = EllesmereUI._ModuleNS[ADDON_NAME]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page

local PAGE_DATABARS = "DataBars"

-- The bar look picks over a bar cfg (and a block for its background's
-- radius). The BAR SETTINGS and block rows and the Appearance look controls
-- (EUI_Appearance_Adapters_Skins.lua) call these, so a pick from either place
-- writes the same keys.
local Look = {}
ns.EDB_Look = Look
function Look.Radius(cfg, v) cfg.borderCornerRadius = v end
function Look.BlockRadius(b, v) b.bgCornerRadius = v end
function Look.Texture(cfg, v) cfg.barTexture = v end
function Look.BorderColor(cfg, r, g, b, a) cfg.borderColor = { r = r, g = g, b = b, a = a } end
-- A style pick keeps the color's alpha and takes the style's own color and
-- size, and returns the bar to its legacy step (false travels, nil would not).
function Look.BorderStyle(cfg, v)
    cfg.borderTexture = v
    local old = cfg.borderColor
    local a = old and old.a
    if a == nil then a = 0.8 end
    local c = EllesmereUI.GetBorderStyleSelectDefaults(v)
    cfg.borderColor = { r = c.r, g = c.g, b = c.b, a = a }
    local defSize = EllesmereUI.GetBorderDefaultSize("databars", v)
    if defSize then cfg.borderSize = defSize end
    if cfg.borderSizePx then cfg.borderSizePx = false end
end
-- Border Size in exact pixels (EllesmereUI.BorderPxSliderCfg) over borderSize
-- (a numeric step, the "databars" registry's size key) and its borderSizePx
-- companion; cfg: the bar's table, or a function returning it (Compare Profiles
-- reads the other profile's bar); extra: the row's own fields.
function Look.BorderSizeSpec(cfg, extra)
    local spec = extra or {}
    local Bar = type(cfg) == "function" and cfg or function() return cfg end
    spec.getStep = function() return tonumber(Bar().borderSize) or 1 end
    spec.setStep = function(step) Bar().borderSize = step end
    spec.getTex = function() return Bar().borderTexture or "solid" end
    spec.getPx = function() return Bar().borderSizePx end
    spec.setPx = function(v) Bar().borderSizePx = v end
    return spec
end
-- The border style a Corner Radius has to round on: Solid while the outline
-- is hidden, unstyled or at size 0.
function Look.RadiusStyle(cfg)
    if cfg.hideBorder == true or not ns.BarBorderStyled(cfg)
        or (cfg.borderSize or 1) <= 0 then return "solid" end
    return cfg.borderTexture or "solid"
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    if not EllesmereUI or not EllesmereUI.RegisterModule then return end

    local PP     = EllesmereUI.PP
    local L      = EllesmereUI.L
    local Lf     = EllesmereUI.Lf
    local format = string.format
    local floor  = math.floor
    -- Page reuse (EllesmereUI_FramePool.lua): a frame made under a page pool
    -- host comes from the pool and is dressed again by every later build; under
    -- any other parent it is a plain new frame.
    local Pool        = EllesmereUI._Pool
    local CreateFrame = Pool.CreateFrame

    ---------------------------------------------------------------------------
    --  Module upvalues (survive page rebuilds; closures re-target each build)
    ---------------------------------------------------------------------------
    local _edbHeaderBuilder      -- content-header closure (getHeaderBuilder returns it)
    local _edbNavigateFn         -- set per page build: click-to-scroll handler
    local _edbSegHighlightFn     -- set per header build: preview segment wash
    local _edbSegHoverId         -- block id whose SEGMENT hover owns the live
                                 -- bar highlight (the watcher must not clear it)
    local _edbStripRelayout      -- set per header build: re-solves + repositions the preview
    local _edbStripBarId         -- set per header build: the bar that preview shows
    local _edbPreviewHost        -- the preview strip frame (live theme feedback)
    local _edbRoot               -- the page frame of the last build (undo steps of bar actions)
    local _edbHeldGlowKey        -- click-target key whose glow pulses until the
                                 -- setting is filled in; outlives page builds
    local _edbHeldGlowY          -- its section offset when last shown: sections
                                 -- follow bar order, so a change means the row
                                 -- moved and the view has to follow it
    -- Location blocks whose Width was just switched to Manual, keyed by the
    -- block cfg table. Marks a choice the player made SECONDS ago, not a
    -- setting -- so it is transient by design and never saved. Set on the
    -- switch, cleared by the first Max Width drag and by switching back to
    -- Automatic. Keying the pulse off "maxWidth == nil" instead would fire
    -- once per block ever, and never again on a later mode change.
    -- Weak keys: a deleted block must not be held alive by this marker.
    local _edbWidthPulse = setmetatable({}, { __mode = "k" })
    -- The header's menus (bar selector, segment, add block): each built on its
    -- first open and kept across header builds.
    local _edbMenus = {}
    -- Owner of the header's kept frames (Pool.Kept): the vertical preview's
    -- strip and add tile in the docked popout, and the drag ghost.
    local _edbKeep = {}
    local _cardsExpanded = false -- template card strip open/closed
    local _dividerDragging = false

    ---------------------------------------------------------------------------
    --  Block-type registry views
    ---------------------------------------------------------------------------
    local TYPE_LABEL = {}
    for _, t in ipairs(ns.BLOCK_TYPES) do TYPE_LABEL[t.key] = t.label end

    -- A saved block whose type registers no factory on this client (crests,
    -- spec, great vault on WoW Forever; supplies on Midnight) builds no slot
    -- there. The live bar
    -- measures it at zero, so it collapses out of the solve, except in a role:
    -- as the bar's Fill Remaining block it still takes the leftover span, and
    -- as its Force Centered block it still splits the bar at the center (the
    -- toggles on any shown block move either role). The page mirrors the live
    -- bar: no preview segment and no settings section. The entry stays in the
    -- bar's saved list untouched, so the profile still carries it back to
    -- the other client.
    local function BlockHidden(b)
        return not ns.BlockFactories[b.type]
    end

    -- Typical content extents (real-bar px) for auto-fit blocks that have no
    -- live instance yet; the preview scales these into strip space.
    local EST_LEN = {
        clock = 150, fps = 70, ms = 70, gold = 150, xprep = 140, spec = 130,
        profession = 120, travel = 40, micromenu = 340, currency = 90, spacer = 40,
        durability = 70, combat = 105, profession2 = 120, greatvault = 100,
        location = 140, coords = 70, crests = 160, ilvl = 70, supplies = 70,
        bags = 50, mplussummary = 150, timeplayed = 60, role = 80, lootmethod = 120,
    }

    ---------------------------------------------------------------------------
    --  Profile helpers
    ---------------------------------------------------------------------------
    local function Profile()
        return ns.GetProfile()
    end

    -- Selected bar, validated (falls back to the first bar).
    local function SelectedBar()
        local p = Profile()
        if not p then return nil end
        local bars = p.bars
        if #bars == 0 then return nil end
        if p.selectedBarId then
            local b = ns.GetBar(p.selectedBarId)
            if b then return b end
        end
        p.selectedBarId = bars[1].id
        return bars[1]
    end

    -- Compare Profiles: Hold to Peek shows the other profile; a bar only the
    -- active one has shows there with no preview and no settings.
    local function PeekBarGone()
        return EllesmereUI.ComparePeekGone and EllesmereUI.ComparePeekGone() or false
    end

    local function ResolvedBarLength(cfg)
        if cfg.lengthMode == "full" then
            if cfg.orientation == "V" then return UIParent:GetHeight() end
            return UIParent:GetWidth()
        end
        if cfg.length then return cfg.length end
        return 400
    end

    -- Structural change: rebuild the content header AND the page body. The
    -- page build sets the header itself (zero bars = NO content header at
    -- all: the page falls back to the full-body starting screen, template
    -- cards, same as first open), so one forced refresh builds both.
    local function HardRefresh()
        EllesmereUI:RefreshPage(true)
    end

    -- Undo: a bar action (create, delete, rename) or a block action (add,
    -- remove, move, resize) is one step over the profile that puts back the
    -- very bar and block tables; undo and redo re-apply every bar.
    -- The id counters stay out (ids are never reused), and so does the
    -- selection (the step's view selects its bar). fn() writes and
    -- rebuilds the page inside the step, so the step keeps the bar it ends
    -- on and the fill block the rebuild heals; it returns the bar's or the
    -- block's name for the step.
    local BAR_KEEP = { nextBarId = true, selectedBarId = true, nextBlockId = true }
    local function BarAfter()
        _G._EDB_Apply()
        EllesmereUI:InvalidateModulePageCache("EllesmereUIDataBars")
    end
    local function BarStep(action, fn)
        local u = _edbRoot and EllesmereUI._UndoDoBegin(_edbRoot, action, nil, Profile, BarAfter, BAR_KEEP)
        local name = fn()
        if u then
            -- Even Split heals no fill block: a gone one heals here, in the
            -- step, or the switch to Auto Sized would do it outside of any.
            local cfg = SelectedBar()
            if cfg and cfg.fillBlockId then ns.EnsureFillBlock(cfg) end
            u.labelTag = name ~= "" and name or nil
            EllesmereUI._UndoEnd(u)
        end
    end

    -- Header-only change (template card strip open/close): the header is
    -- built again in place (under page reuse, on its kept root).
    local function HeaderOnly()
        if SelectedBar() then
            EllesmereUI:SetContentHeader(_edbHeaderBuilder)
        else
            EllesmereUI:ClearContentHeader()
        end
    end

    -- Live theme feedback for the preview strip (swatch drag / dim slider).
    local function RefreshPreviewTheme()
        local cfg = SelectedBar()
        if _edbPreviewHost and _edbPreviewHost:IsShown() and cfg then
            ns.MakePreviewBackdrop(_edbPreviewHost, cfg.theme, not cfg.hideBorder)
            ns.ApplyBarBorderStyle(_edbPreviewHost, cfg)
            ns.RoundBarHost(_edbPreviewHost, cfg)
        end
    end

    ---------------------------------------------------------------------------
    --  Shared popup flows (header menu + body buttons)
    ---------------------------------------------------------------------------
    local function PromptRenameBar(cfg)
        local oldName = cfg.name
        if oldName == nil then oldName = "" end
        EllesmereUI:ShowInputPopup({
            title = "Rename DataBar",
            message = Lf("Enter a new name for \"%1$s\":", oldName),
            placeholder = oldName,
            confirmText = "Rename",
            cancelText = "Cancel",
            onConfirm = function(newName)
                if newName then newName = strtrim(newName) else newName = "" end
                if newName == "" or newName == oldName then return end
                BarStep("Rename", function()
                    ns.RenameBar(cfg.id, newName)
                    EllesmereUI:InvalidateModulePageCache("EllesmereUIDataBars")
                    HardRefresh()
                    return newName
                end)
            end,
        })
    end

    local function PromptDeleteBar(cfg)
        local delName = cfg.name
        if delName == nil then delName = "" end
        EllesmereUI:ShowConfirmPopup({
            title = "Delete DataBar",
            message = Lf("Are you sure you want to delete \"%1$s\"?", delName),
            confirmText = "Delete",
            cancelText = "Cancel",
            onConfirm = function()
                BarStep("Delete", function()
                    ns.DeleteBar(cfg.id)
                    local p = Profile()
                    local bars = ns.BarsInOrder()
                    if p and bars[1] then p.selectedBarId = bars[1].id end
                    EllesmereUI:InvalidateModulePageCache("EllesmereUIDataBars")
                    HardRefresh()
                    return delName
                end)
                -- The rebuilt page (possibly the zero-bar empty state) can
                -- be shorter than the old scroll offset, which leaves the
                -- viewport past the content = blank page. Always return to
                -- the top after a delete.
                if EllesmereUI.SmoothScrollTo then EllesmereUI.SmoothScrollTo(0) end
            end,
        })
    end

    -- Compare Profiles: the import of B's bar id (a bar A lacks), or nil and
    -- why not. B's bar comes as a copy with its blocks and its place, under
    -- the number it has in B's copy (_compareAlign: free in A).
    local function CompareBarAdd(id)
        local bp, aName
        if EllesmereUI.CompareOtherProfile then bp, aName = EllesmereUI.CompareOtherProfile("EllesmereUIDataBars") end
        local src
        for _, b in ipairs(bp and bp.bars or {}) do
            if b.id == id then src = b; break end
        end
        local p = Profile()
        if not (src and p) or ns.GetBar(id) then return nil end
        if InCombatLockdown() then return nil, L("Not in combat") end
        for _, b in ipairs(p.bars) do
            if b.name == src.name then return nil, Lf("'%1$s' has a bar of this name already", aName or "?") end
        end
        return function()
            if InCombatLockdown() or ns.GetBar(id) then return end
            local cfg = EllesmereUI.Lite.DeepCopy(src)
            p.bars[#p.bars + 1] = cfg
            if (p.nextBarId or 0) < id then p.nextBarId = id end
            p.selectedBarId = id
            ns.ApplyBar(id)
            ns.RegisterAllUnlockElements()
            EllesmereUI:InvalidateModulePageCache("EllesmereUIDataBars")
            return cfg.name or ""
        end
    end
    -- The menu's and the banner's import: one undo step takes the bar back.
    local function CompareBarImport(id)
        local add, why = CompareBarAdd(id)
        return add and function()
            if InCombatLockdown() or ns.GetBar(id) then return end
            BarStep("Import", function()
                local name = add()
                HardRefresh()
                return name or ""
            end)
        end or nil, why
    end
    -- The Import dialog's lines (one undo step of its own).
    EllesmereUI._compareBars = EllesmereUI._compareBars or {}
    EllesmereUI._compareBars.EllesmereUIDataBars = function()
        local out = {}
        for _, e in ipairs(EllesmereUI.CompareMenuExtras and EllesmereUI.CompareMenuExtras("EllesmereUIDataBars", PAGE_DATABARS) or {}) do
            local add, why = CompareBarAdd(e.key)
            -- neither: imported a moment ago, the list is read again soon
            if add or why then
                out[#out + 1] = { key = e.key, text = e.text, add = add, why = why,
                    has = function() return ns.GetBar(e.key) ~= nil end, after = BarAfter, keep = BAR_KEEP }
            end
        end
        return out
    end

    local function CreateBarFromTemplate(key)
        BarStep("Create", function()
            local cfg = ns.CreateBar(key)
            _cardsExpanded = false
            HardRefresh()
            return cfg and cfg.name or ""
        end)
    end

    ---------------------------------------------------------------------------
    --  Template cards (header strip + zero-bars empty state)
    ---------------------------------------------------------------------------
    local TEMPLATE_CARDS = {
        { key = "empty",      icon = "eui-edit.png",    title = "Start Empty",
          desc = "A blank bar to build from scratch." },
        { key = "bottom",     icon = "grid.png",        title = "Top/Bottom Info Bar",
          desc = "Full-width bar with the classic info blocks." },
        { key = "minimapc",   icon = "coordinates.png", title = "Minimap Companion",
          desc = "Compact clock and FPS readout." },
        { key = "microstrip", icon = "cogs.png",        title = "Micro Menu Strip",
          desc = "Just the micro menu buttons." },
    }
    local MEDIA_ICONS = "Interface\\AddOns\\EllesmereUI\\media\\icons\\"

    local function MakeTemplateCard(host, x, y, w, cardH, def)
        local EGc = EllesmereUI.ELLESMERE_GREEN
        local card = CreateFrame("Button", nil, host)
        EllesmereUI.PanelPP.Size(card, w, cardH)
        EllesmereUI.PanelPP.Point(card, "TOPLEFT", host, "TOPLEFT", x, y)
        card:SetFrameLevel(host:GetFrameLevel() + 2)

        local cbrd = EllesmereUI.MakeRoundedCard(card, 0.12, 0.50, 2)
        local cbg, accentLine = cbrd.bg, cbrd.accent

        if def.rgb then EGc = { r = def.rgb[1], g = def.rgb[2], b = def.rgb[3] } end
        accentLine:SetColorTexture(EGc.r, EGc.g, EGc.b, 0.6)

        local cIcon = card:CreateTexture(nil, "ARTWORK")
        cIcon:SetSize(24, 24)
        EllesmereUI.PanelPP.Point(cIcon, "LEFT", card, "LEFT", 14, 0)
        cIcon:SetTexture(MEDIA_ICONS .. def.icon)
        cIcon:SetVertexColor(EGc.r, EGc.g, EGc.b)
        cIcon:SetAlpha(0.6)
        if cIcon.SetSnapToPixelGrid then cIcon:SetSnapToPixelGrid(false); cIcon:SetTexelSnappingBias(0) end

        local titleFs = EllesmereUI.MakeFont(card, 12, nil, 1, 1, 1, 0.9)
        EllesmereUI.PanelPP.Point(titleFs, "TOPLEFT", cIcon, "TOPRIGHT", 12, 1)
        EllesmereUI.PanelPP.Point(titleFs, "RIGHT", card, "RIGHT", -8, 0)
        titleFs:SetJustifyH("LEFT")
        titleFs:SetWordWrap(false)
        titleFs:SetText(L(def.title))

        local descFs = EllesmereUI.MakeFont(card, 10, nil, 1, 1, 1, 0.35)
        EllesmereUI.PanelPP.Point(descFs, "TOPLEFT", titleFs, "BOTTOMLEFT", 0, -4)
        EllesmereUI.PanelPP.Point(descFs, "RIGHT", card, "RIGHT", -8, 0)
        descFs:SetJustifyH("LEFT")
        descFs:SetWordWrap(false)
        descFs:SetText(L(def.desc))

        card:SetScript("OnEnter", function()
            cbg:SetColorTexture(0.119, 0.111, 0.104, 0.50)
            cbrd:SetColor(1, 1, 1, 0.22)
            titleFs:SetAlpha(1)
            cIcon:SetAlpha(0.85)
        end)
        card:SetScript("OnLeave", function()
            cbg:SetColorTexture(0.077, 0.068, 0.058, 0.50)
            cbrd:SetColor(1, 1, 1, 0.12)
            titleFs:SetAlpha(0.9)
            cIcon:SetAlpha(0.6)
        end)
        card:SetScript("OnClick", function() CreateBarFromTemplate(def.key) end)
        return card, titleFs, descFs
    end

    -- Compare Profiles: a bar only the other profile has, on the zero-bars
    -- screen: a click previews it, its button imports it (one undo step).
    EllesmereUI._compareCards = EllesmereUI._compareCards or {}
    EllesmereUI._compareCards.EllesmereUIDataBars = { [PAGE_DATABARS] = true }
    local function MakeCompareCard(host, x, y, w, cardH, e, bName)
        local c = EllesmereUI.COMPARE_RGB
        local card, title, desc = MakeTemplateCard(host, x, y, w, cardH, { key = "", icon = "grid.png", title = "", desc = "", rgb = c })
        title:SetText((tostring(e.text or ""):gsub("|", "||")))
        title:SetTextColor(c[1], c[2], c[3], 1)
        desc:SetText(Lf("Only in '%1$s'", bName))
        desc:SetTextColor(c[1], c[2], c[3], 0.6)
        EllesmereUI.PanelPP.Point(title, "RIGHT", card, "RIGHT", -84, 0)
        local btn = CreateFrame("Button", nil, card)
        EllesmereUI.PanelPP.Size(btn, 64, 22)
        EllesmereUI.PanelPP.Point(btn, "RIGHT", card, "RIGHT", -14, 0)
        btn:SetFrameLevel(card:GetFrameLevel() + 3)
        EllesmereUI.MakeStyledButton(btn, L("Import"), 11, EllesmereUI.COMPARE_BTN, function()
            local imp, why = CompareBarImport(e.key)
            if imp then imp() elseif why then EllesmereUI.ShowWidgetTooltip(btn, why) end
        end)
        btn:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        card:SetScript("OnClick", function()
            EllesmereUI.ComparePreviewEntry(e.key, e.text, (CompareBarImport(e.key)))
        end)
    end


    ---------------------------------------------------------------------------
    --  Content header: selector row + template cards + interactive preview
    ---------------------------------------------------------------------------
    local STRIP_H_THICK = 40   -- horizontal preview strip height
    local STRIP_V_LEN   = 150  -- vertical preview strip length (height)
    local STRIP_V_THICK = 40   -- vertical preview strip width
    local SEDGE = 0            -- strip edge pad (mirrors ns.EDGE_PAD visually)

    ---------------------------------------------------------------------------
    --  Vertical preview popout (TBB pattern): a vertical bar's interactive
    --  strip renders in an overlay docked to the panel's left edge -- a tall
    --  strip cannot live in the content header. Horizontal bars keep the
    --  in-header strip untouched.
    ---------------------------------------------------------------------------
    local _edbPopout
    local function PreviewPopoutAllowed()
        -- Folded to the mini window counts as closed (the page is off screen).
        if not (EllesmereUI:IsShown()) or EllesmereUI._panelCollapsed then return false end
        -- nil = mid-build (page state not stamped yet); only a definite
        -- mismatch blocks, mirroring the TBB popout gate.
        local am = EllesmereUI:GetActiveModule()
        local ap = EllesmereUI:GetActivePage()
        if am and ap and (am ~= "EllesmereUIDataBars" or ap ~= PAGE_DATABARS) then
            return false
        end
        return true
    end

    local function GetPreviewPopout()
        if _edbPopout then return _edbPopout end
        local oc = CreateFrame("Frame", nil, UIParent)
        oc:SetFrameStrata("FULLSCREEN_DIALOG")
        oc:SetFrameLevel(10)
        oc:SetClampedToScreen(true)
        oc:Hide()
        local bg = oc:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.9)
        local title = EllesmereUI.MakeFont(oc, 13, nil, 1, 1, 1, 0.9)
        title:SetPoint("TOP", oc, "TOP", 0, -7)
        title:SetText(L("Preview"))
        oc._title = title
        local hint = EllesmereUI.MakeFont(oc, 10, nil, 1, 1, 1, 0.4)
        -- Edge-anchored so the text wraps inside the narrow popout instead
        -- of spilling past its sides (height grows upward from the bottom).
        hint:SetPoint("BOTTOMLEFT", oc, "BOTTOMLEFT", 8, 7)
        hint:SetPoint("BOTTOMRIGHT", oc, "BOTTOMRIGHT", -8, 7)
        hint:SetJustifyH("CENTER")
        hint:SetText(L("Drag to Reorder. Click to Scroll. Right Click to Remove."))
        oc._hint = hint
        -- takes the mouse while Compare Profiles shows the other profile's bar
        local cover = CreateFrame("Frame", nil, oc)
        cover:SetAllPoints()
        cover:SetFrameLevel(oc:GetFrameLevel() + 60)
        cover:EnableMouse(true)
        cover:EnableMouseWheel(true)
        cover:SetScript("OnMouseWheel", function() end)
        oc._cover = cover
        -- Self-heal (runs ONLY while shown = zero cost hidden): hide when
        -- the panel closes or another page fronts, like the TBB popout.
        -- The first check comes at once: an open that goes on to another page
        -- shows this one's popout before it switches.
        local acc = 0
        oc:SetScript("OnShow", function() acc = 0.25 end)
        oc:SetScript("OnUpdate", function(self, elapsed)
            acc = acc + elapsed
            if acc < 0.25 then return end
            acc = 0
            if not PreviewPopoutAllowed() then self:Hide() end
        end)
        _edbPopout = oc
        return oc
    end

    -- The popout sits on UIParent beside the panel, so a kept header shown again
    -- does not bring it along: it comes back here while a vertical bar is still
    -- the one selected (the header's own condition for showing it). Runs when the
    -- panel opens or unfolds, and when the kept page returns (onPageCacheRestore).
    local function ReassertPreviewPopout()
        if not (_edbPopout and _edbPopout._strip and PreviewPopoutAllowed()) then return end
        local cfg = SelectedBar()
        if cfg and cfg.orientation == "V" then _edbPopout:Show() end
    end
    -- ns.OnBarLaidOut skips a preview that is off screen, so a bar resized while
    -- the panel was closed or folded re-solves it here.
    local function ReassertPreview()
        if _edbStripRelayout and PreviewPopoutAllowed() then _edbStripRelayout() end
        ReassertPreviewPopout()
    end
    EllesmereUI:RegisterOnShow(ReassertPreview)
    EllesmereUI:RegisterOnCollapse(function(on)
        if not on then
            ReassertPreview()
        elseif _edbPopout then
            _edbPopout:Hide()
        end
    end)

    _edbHeaderBuilder = function(hdr, hdrW)
        local PAD = EllesmereUI.CONTENT_PAD
        if not PAD then PAD = 10 end
        local DDS = EllesmereUI.DD_STYLE
        local EGc = EllesmereUI.ELLESMERE_GREEN
        local tDimR = EllesmereUI.TEXT_DIM_R; if tDimR == nil then tDimR = 0.7 end
        local tDimG = EllesmereUI.TEXT_DIM_G; if tDimG == nil then tDimG = 0.7 end
        local tDimB = EllesmereUI.TEXT_DIM_B; if tDimB == nil then tDimB = 0.7 end
        local tDimA = EllesmereUI.TEXT_DIM_A; if tDimA == nil then tDimA = 0.85 end
        local fy = -8

        local peekGone = PeekBarGone()
        local cfg = SelectedBar()
        _edbPreviewHost = nil
        _edbStripRelayout = nil
        _edbStripBarId = nil

        -----------------------------------------------------------------------
        --  Row 1: bar selector dropdown | + New Bar (centered as a pair)
        -----------------------------------------------------------------------
        local DD_H = 30
        local ddW = 280
        local NEWBTN_W = 110
        local ddBtn = CreateFrame("Button", nil, hdr)
        EllesmereUI.PanelPP.Size(ddBtn, ddW, DD_H)
        EllesmereUI.PanelPP.Point(ddBtn, "TOPLEFT", hdr, "TOPLEFT", (hdrW - (ddW + 10 + NEWBTN_W)) / 2, fy)
        ddBtn:SetFrameLevel(hdr:GetFrameLevel() + 5)
        local ddBg = ddBtn:CreateTexture(nil, "BACKGROUND")
        ddBg:SetAllPoints()
        ddBg:SetColorTexture(DDS.BG_R, DDS.BG_G, DDS.BG_B, DDS.BG_A)
        local ddBrd = EllesmereUI.MakeRoundedBorder(ddBtn, 1, 1, 1, DDS.BRD_A, ddBg)
        local ddLbl = EllesmereUI.MakeFont(ddBtn, 13, nil, 1, 1, 1, DDS.TXT_A)
        ddLbl:SetJustifyH("LEFT")
        ddLbl:SetWordWrap(false)
        ddLbl:SetMaxLines(1)
        ddLbl:SetPoint("LEFT", ddBtn, "LEFT", 12, 0)
        local arrow = EllesmereUI.MakeDropdownArrow(ddBtn, 12, EllesmereUI.PanelPP)
        ddLbl:SetPoint("RIGHT", arrow, "LEFT", -5, 0)
        if cfg then
            local nm = cfg.name
            if nm == nil then nm = "" end
            ddLbl:SetText(nm)
        else
            ddLbl:SetText(L("No DataBars"))
        end

        -- The bar menu is built on its first open and kept across header builds
        -- (_edbMenus.bar), its bar rows pooled by index: each open points it at
        -- this header's selector and re-applies every row to the current bars.
        local function BuildBarMenu()
            local ITEM_H = 26
            local ICON_SZ = 14
            local hlA = DDS.ITEM_HL_A
            local selA = DDS.ITEM_SEL_A
            local menu = _edbMenus.bar
            if menu then
                if menu:IsShown() then menu:Hide() end
            else
                menu = CreateFrame("Frame", nil, UIParent)
                menu:SetFrameStrata("FULLSCREEN_DIALOG")
                menu:SetFrameLevel(300)
                menu:SetClampedToScreen(true)
                menu:Hide()
                local bg = menu:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(DDS.BG_R, DDS.BG_G, DDS.BG_B, DDS.BG_HA)
                EllesmereUI.MakeRoundedBorder(menu, 1, 1, 1, DDS.BRD_A, bg, nil, true)
                menu._rows = {}

                -- One bar row; its bar and selected state are set per open
                -- (item._bar, item._isSel), and item._rest puts it in its
                -- resting look.
                menu._makeRow = function()
                    local item = CreateFrame("Button", nil, menu)
                    item:SetHeight(ITEM_H)
                    item:SetFrameLevel(menu:GetFrameLevel() + 2)

                    local iLbl = EllesmereUI.MakeFont(item, 11, nil, tDimR, tDimG, tDimB, tDimA)
                    iLbl:SetJustifyH("LEFT")
                    iLbl:SetWordWrap(false)
                    iLbl:SetMaxLines(1)
                    iLbl:SetPoint("LEFT", item, "LEFT", 10, 0)

                    local iHl = item:CreateTexture(nil, "ARTWORK")
                    iHl:SetAllPoints()
                    iHl:SetColorTexture(1, 1, 1, 1)

                    -- Inline delete + rename (every DataBar is user-created)
                    local delBtn = CreateFrame("Button", nil, item)
                    delBtn:SetSize(ICON_SZ, ICON_SZ)
                    delBtn:SetPoint("RIGHT", item, "RIGHT", -8, 0)
                    delBtn:SetFrameLevel(item:GetFrameLevel() + 2)
                    local delIcon = delBtn:CreateTexture(nil, "OVERLAY")
                    delIcon:SetSize(ICON_SZ, ICON_SZ)
                    delIcon:SetPoint("CENTER", delBtn, "CENTER", 0, 0)
                    if delIcon.SetSnapToPixelGrid then delIcon:SetSnapToPixelGrid(false); delIcon:SetTexelSnappingBias(0) end
                    delIcon:SetTexture(MEDIA_ICONS .. "eui-close.png")

                    local editBtn = CreateFrame("Button", nil, item)
                    editBtn:SetSize(ICON_SZ, ICON_SZ)
                    editBtn:SetPoint("RIGHT", delBtn, "LEFT", -4, 0)
                    editBtn:SetFrameLevel(item:GetFrameLevel() + 2)
                    local edIcon = editBtn:CreateTexture(nil, "OVERLAY")
                    edIcon:SetSize(ICON_SZ, ICON_SZ)
                    edIcon:SetPoint("CENTER", editBtn, "CENTER", 0, 0)
                    if edIcon.SetSnapToPixelGrid then edIcon:SetSnapToPixelGrid(false); edIcon:SetTexelSnappingBias(0) end
                    edIcon:SetTexture(MEDIA_ICONS .. "eui-edit.png")

                    iLbl:SetPoint("RIGHT", editBtn, "LEFT", -4, 0)

                    local function Rest()
                        delBtn:SetAlpha(0.75)
                        editBtn:SetAlpha(0.75)
                        iLbl:SetTextColor(tDimR, tDimG, tDimB, tDimA)
                        if item._cmpStrike then EllesmereUI.SetStrike(iLbl, true) end
                        if item._isSel then iHl:SetAlpha(selA) else iHl:SetAlpha(0) end
                    end
                    item._rest = Rest
                    item._lbl = iLbl
                    item._edit = editBtn

                    local function InlineBtnEnter(btnSelf)
                        btnSelf:SetAlpha(1)
                        iLbl:SetTextColor(1, 1, 1, 1)
                        iHl:SetAlpha(hlA)
                        delBtn:SetAlpha(0.85)
                        editBtn:SetAlpha(0.85)
                    end
                    local function InlineBtnLeave(btnSelf)
                        if item:IsMouseOver() or delBtn:IsMouseOver() or editBtn:IsMouseOver() then
                            btnSelf:SetAlpha(0.85)
                            return
                        end
                        Rest()
                    end

                    delBtn:SetScript("OnEnter", function(btnSelf)
                        InlineBtnEnter(btnSelf)
                        EllesmereUI.ShowWidgetTooltip(btnSelf, EllesmereUI.L("Delete"))
                    end)
                    delBtn:SetScript("OnLeave", function(btnSelf)
                        InlineBtnLeave(btnSelf)
                        EllesmereUI.HideWidgetTooltip()
                    end)
                    editBtn:SetScript("OnEnter", function(btnSelf)
                        InlineBtnEnter(btnSelf)
                        EllesmereUI.ShowWidgetTooltip(btnSelf, EllesmereUI.L("Rename"))
                    end)
                    editBtn:SetScript("OnLeave", function(btnSelf)
                        InlineBtnLeave(btnSelf)
                        EllesmereUI.HideWidgetTooltip()
                    end)
                    delBtn:SetScript("OnClick", function()
                        menu:Hide()
                        PromptDeleteBar(item._bar)
                    end)
                    editBtn:SetScript("OnClick", function()
                        menu:Hide()
                        PromptRenameBar(item._bar)
                    end)

                    item:SetScript("OnEnter", function()
                        iLbl:SetTextColor(1, 1, 1, 1)
                        iHl:SetAlpha(hlA)
                        delBtn:SetAlpha(1)
                        editBtn:SetAlpha(1)
                    end)
                    item:SetScript("OnLeave", function()
                        if delBtn:IsMouseOver() then return end
                        if editBtn:IsMouseOver() then return end
                        Rest()
                    end)
                    item:SetScript("OnClick", function()
                        menu:Hide()
                        local p = Profile()
                        if p then p.selectedBarId = item._bar.id end
                        HardRefresh()
                    end)
                    return item
                end

                local div = menu:CreateTexture(nil, "ARTWORK")
                div:SetHeight(1)
                div:SetColorTexture(1, 1, 1, 0.10)
                menu._div = div

                -- "+ Create New DataBar..." action row (expands the card strip)
                local addItem = CreateFrame("Button", nil, menu)
                addItem:SetHeight(ITEM_H)
                addItem:SetFrameLevel(menu:GetFrameLevel() + 2)
                local addLbl = EllesmereUI.MakeFont(addItem, 11, nil, tDimR, tDimG, tDimB, tDimA)
                addLbl:SetPoint("LEFT", addItem, "LEFT", 10, 0)
                addLbl:SetJustifyH("LEFT")
                addLbl:SetText(L("+ Create New DataBar..."))
                local addHl = addItem:CreateTexture(nil, "ARTWORK")
                addHl:SetAllPoints()
                addHl:SetColorTexture(1, 1, 1, 1)
                addItem:SetScript("OnEnter", function()
                    addLbl:SetTextColor(1, 1, 1, 1)
                    addHl:SetAlpha(hlA)
                end)
                addItem:SetScript("OnLeave", function()
                    addLbl:SetTextColor(tDimR, tDimG, tDimB, tDimA)
                    addHl:SetAlpha(0)
                end)
                addItem:SetScript("OnClick", function()
                    menu:Hide()
                    _cardsExpanded = true
                    HeaderOnly()
                end)
                addItem._lbl, addItem._hl = addLbl, addHl
                menu._addItem = addItem

                -- Close on left-click outside (non-blocking)
                menu._closeOutside = function(m)
                    if not m:IsMouseOver() and not m._anchor:IsMouseOver() and IsMouseButtonDown("LeftButton") then
                        m:Hide()
                    end
                end
                menu:HookScript("OnHide", function(m) m:SetScript("OnUpdate", nil) end)
                _edbMenus.bar = menu
            end

            menu._anchor = ddBtn
            menu:ClearAllPoints()
            menu:SetPoint("TOPLEFT", ddBtn, "BOTTOMLEFT", 0, -2)
            menu:SetPoint("TOPRIGHT", ddBtn, "BOTTOMRIGHT", 0, -2)

            local mH = 4
            local bars = ns.BarsInOrder()
            local rows = menu._rows
            for idx = 1, #bars do
                local b = bars[idx]
                local item = rows[idx]
                if not item then
                    item = menu._makeRow()
                    rows[idx] = item
                end
                item._bar = b
                item._isSel = cfg ~= nil and b.id == cfg.id
                item:ClearAllPoints()
                item:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -mH)
                item:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -mH)
                local nm = b.name
                if nm == nil then nm = "" end
                item._lbl:SetText(nm)
                -- A bar only in the active profile: struck through (red, faded).
                item._cmpStrike = EllesmereUI.CompareMenuStrike
                    and EllesmereUI.CompareMenuStrike("EllesmereUIDataBars", PAGE_DATABARS, b.id) or nil
                if not item._cmpStrike and EllesmereUI.SetStrike then EllesmereUI.SetStrike(item._lbl, false) end
                item._rest()
                -- Compare Profiles: the bar's differing rows (or "only in") as a
                -- pill left of the inline buttons; the row keeps it for later opens.
                local cmpNote = EllesmereUI.CompareMenuNote
                    and EllesmereUI.CompareMenuNote("EllesmereUIDataBars", PAGE_DATABARS, b.id)
                if cmpNote then
                    if not item._cmpPill then
                        item._cmpPill = EllesmereUI.DropdownNotePill(item, cmpNote)
                        item._cmpPill:SetPoint("RIGHT", item._edit, "LEFT", -4, 0)
                    else
                        item._cmpPill:SetCount(cmpNote)
                    end
                    item._cmpPill._tip = EllesmereUI.CompareMenuTip
                        and EllesmereUI.CompareMenuTip("EllesmereUIDataBars", PAGE_DATABARS, b.id)
                    item._cmpPill:Show()
                    item._lbl:SetPoint("RIGHT", item._cmpPill, "LEFT", -4, 0)
                elseif item._cmpPill then
                    item._cmpPill:Hide()
                    item._lbl:SetPoint("RIGHT", item._edit, "LEFT", -4, 0)
                end
                item:Show()
                mH = mH + ITEM_H
            end
            for idx = #bars + 1, #rows do rows[idx]:Hide() end

            -- Compare Profiles: B's bars missing in A (CompareExtraRow): a click
            -- shows B's settings of the bar (read only), Import on hover takes it.
            local cmpExtras = EllesmereUI.CompareMenuExtras
                and EllesmereUI.CompareMenuExtras("EllesmereUIDataBars", PAGE_DATABARS) or {}
            menu._cmpRows = menu._cmpRows or {}
            local cmpRows = menu._cmpRows
            for i, e in ipairs(cmpExtras) do
                local row = cmpRows[i]
                if not row then
                    row = CreateFrame("Frame", nil, menu)
                    row:SetHeight(ITEM_H)
                    row:SetFrameLevel(menu:GetFrameLevel() + 2)
                    local lbl = EllesmereUI.MakeFont(row, 11, nil, tDimR, tDimG, tDimB, tDimA * 0.4)
                    lbl:SetJustifyH("LEFT")
                    lbl:SetWordWrap(false)
                    lbl:SetMaxLines(1)
                    lbl:SetPoint("LEFT", row, "LEFT", 10, 0)
                    row._lbl = lbl
                    row:SetScript("OnMouseUp", function(self, button)
                        if button ~= "LeftButton" or self._cmpKey == nil then return end
                        menu:Hide()
                        EllesmereUI.ComparePreviewEntry(self._cmpKey, self._cmpText, self._cmpImportFn)
                    end)
                    cmpRows[i] = row
                end
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -mH)
                row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -mH)
                row._lbl:SetText(e.text or "")
                row._cmpKey, row._cmpText = e.key, e.text
                if e.style then
                    local imp, why = CompareBarImport(e.key)
                    e.style(row, row._lbl, imp and function()
                        menu:Hide()
                        imp()
                    end or nil, why)
                end
                row:EnableMouse(true)
                row:Show()
                mH = mH + ITEM_H
            end
            for i = #cmpExtras + 1, #cmpRows do cmpRows[i]:Hide() end

            local div = menu._div
            if #bars > 0 then
                div:ClearAllPoints()
                div:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -mH - 4)
                div:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -mH - 4)
                div:Show()
                mH = mH + 9
            else
                div:Hide()
            end

            local addItem = menu._addItem
            addItem:ClearAllPoints()
            addItem:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -mH)
            addItem:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -mH)
            addItem._lbl:SetTextColor(tDimR, tDimG, tDimB, tDimA)
            addItem._hl:SetAlpha(0)
            mH = mH + ITEM_H

            menu:SetHeight(mH + 4)
            menu:SetScript("OnUpdate", menu._closeOutside)
            menu:Show()
        end

        -- The value's alpha lives in its text color alone (built at TXT_A),
        -- so a hover and a leave land back on the resting look.
        ddBtn:SetScript("OnEnter", function()
            ddLbl:SetTextColor(1, 1, 1, 1)
            local brdHA = DDS.BRD_HA; if brdHA == nil then brdHA = 0.30 end
            ddBrd:SetColor(1, 1, 1, brdHA)
            ddBg:SetColorTexture(DDS.BG_R, DDS.BG_G, DDS.BG_B, DDS.BG_HA)
        end)
        ddBtn:SetScript("OnLeave", function()
            local ddMenu = _edbMenus.bar
            if ddMenu and ddMenu:IsShown() then return end
            ddLbl:SetTextColor(1, 1, 1, DDS.TXT_A)
            ddBrd:SetColor(1, 1, 1, DDS.BRD_A)
            ddBg:SetColorTexture(DDS.BG_R, DDS.BG_G, DDS.BG_B, DDS.BG_A)
        end)
        ddBtn:SetScript("OnClick", function()
            local ddMenu = _edbMenus.bar
            if ddMenu and ddMenu:IsShown() then ddMenu:Hide() else BuildBarMenu() end
        end)
        ddBtn:HookScript("OnHide", function() if _edbMenus.bar then _edbMenus.bar:Hide() end end)
        -- Compare Profiles closes the menu when its notes go stale (rows are applied on every open).
        ddBtn._invalidateMenu = function() if _edbMenus.bar then _edbMenus.bar:Hide() end end
        ddBtn._compareMenuOpen = function() return _edbMenus.bar ~= nil and _edbMenus.bar:IsShown() end
        if EllesmereUI.CompareTrackMenu then EllesmereUI.CompareTrackMenu(ddBtn, "EllesmereUIDataBars", PAGE_DATABARS) end

        -- "+ New Bar" (toggles the template card strip)
        local newBtn = CreateFrame("Button", nil, hdr)
        EllesmereUI.PanelPP.Size(newBtn, 110, DD_H)
        EllesmereUI.PanelPP.Point(newBtn, "LEFT", ddBtn, "RIGHT", 10, 0)
        newBtn:SetFrameLevel(hdr:GetFrameLevel() + 5)
        ddBtn._cmpBeside = { newBtn }   -- Compare Profiles' preview hides both
        EllesmereUI.MakeStyledButton(newBtn, "+ New Bar", 12, EllesmereUI.WB_COLOURS, function()
            _cardsExpanded = not _cardsExpanded
            HeaderOnly()
        end)

        -- (Bar enable lives in the BAR SETTINGS section, not the header.)

        fy = fy - DD_H - 10

        -----------------------------------------------------------------------
        --  Template card strip (expanded state)
        -----------------------------------------------------------------------
        if _cardsExpanded then
            local stripW = hdrW - PAD * 2
            local gap = 10
            local cw = floor((stripW - gap * 3) / 4)
            local ch = 64
            local host = CreateFrame("Frame", nil, hdr)
            EllesmereUI.PanelPP.Size(host, stripW, ch)
            EllesmereUI.PanelPP.Point(host, "TOPLEFT", hdr, "TOPLEFT", PAD, fy)
            for i = 1, 4 do
                MakeTemplateCard(host, (i - 1) * (cw + gap), 0, cw, ch, TEMPLATE_CARDS[i])
            end
            fy = fy - ch - 12
        end

        -----------------------------------------------------------------------
        --  Zero bars: hint only, no preview
        -----------------------------------------------------------------------
        if peekGone then return math.abs(fy) + 6 end
        if not cfg then
            local hint = EllesmereUI.MakeFont(hdr, 12, nil, 1, 1, 1, 0.4)
            hint:SetPoint("TOPLEFT", hdr, "TOPLEFT", PAD + 4, fy - 2)
            hint:SetText(L("Create a DataBar to get started."))
            fy = fy - 24
            return math.abs(fy) + 6
        end

        -----------------------------------------------------------------------
        --  Interactive preview strip
        -----------------------------------------------------------------------
        -- Extra breathing room above the preview strip.
        fy = fy - 10

        local vertical = cfg.orientation == "V"
        local stripLen, stripThick
        local stripParent = hdr
        if vertical then
            -- Vertical: the strip lives in the docked overlay popout, which persists
            -- across header rebuilds. The strip and its add tile (parented to the
            -- popout too, not to the strip) are kept frames there (Pool.Kept, below):
            -- every header build dresses the same two again, so a rebuild never
            -- strands an old one beside the new.
            local oc = GetPreviewPopout()
            stripParent = oc
            stripThick = STRIP_V_THICK
            stripLen = STRIP_V_LEN
            local sf = EllesmereUI._scrollFrame
            local sfH = sf and sf:GetHeight()
            if sfH and sfH > 260 then stripLen = math.min(520, sfH - 150) end
        else
            if _edbPopout then _edbPopout:Hide() end
            stripLen = hdrW - PAD * 2 - (STRIP_H_THICK + 8)   -- room for the + tile
            stripThick = STRIP_H_THICK
        end

        local readOnly = EllesmereUI.ComparePreviewShows and EllesmereUI.ComparePreviewShows() or false
        local strip
        if vertical then
            stripParent._cover:SetShown(readOnly)
            stripParent._hint:SetShown(not readOnly)
            strip = Pool.Kept(_edbKeep, "popStrip", "Frame", stripParent)
        else
            strip = CreateFrame("Frame", nil, stripParent)
        end
        if vertical then
            PP.Size(strip, stripThick, stripLen)
        else
            PP.Size(strip, stripLen, stripThick)
        end
        if vertical then
            local oc = stripParent
            oc._strip = strip
            -- Sized around strip + title/hint chrome + the add tile below.
            -- The extra tail room is for the bottom hint, which wraps to
            -- multiple lines inside the narrow popout.
            PP.Size(oc, math.max(stripThick + 90, 150), stripLen + stripThick + 92)
            strip:ClearAllPoints()
            strip:SetPoint("TOP", oc, "TOP", 0, -28)
            strip:SetFrameLevel(oc:GetFrameLevel() + 3)
            oc:ClearAllPoints()
            local sf = EllesmereUI._scrollFrame
            if sf then
                oc:SetPoint("RIGHT", sf, "LEFT", 0, 0)
            else
                oc:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
            end
            oc:Show()
        else
            PP.Point(strip, "TOPLEFT", hdr, "TOPLEFT", PAD, fy)
            strip:SetFrameLevel(hdr:GetFrameLevel() + 3)
        end
        -- Border handle set BEFORE the backdrop so the theme pass can fade
        -- it with Bar Opacity, exactly like the live bar.
        strip._edbBorder = PP.CreateBorder(strip, 0, 0, 0, 0.8, 1, "OVERLAY", 7)
        ns.MakePreviewBackdrop(strip, cfg.theme, not cfg.hideBorder)
        ns.ApplyBarBorderStyle(strip, cfg)
        ns.RoundBarHost(strip, cfg)
        _edbPreviewHost = strip

        local stripUsable = stripLen - SEDGE * 2
        local blocks = cfg.blocks
        local nBlocks = #blocks
        -- Hidden blocks keep their index in every per-segment array below (the
        -- reorder commit works in the bar's own order) but draw nothing.
        local nShown = nBlocks
        for i = 1, nBlocks do
            if BlockHidden(blocks[i]) then nShown = nShown - 1 end
        end

        if nShown == 0 and not readOnly then
            local hintFS = EllesmereUI.MakeFont(strip, 11, nil, 1, 1, 1, 0.4)
            hintFS:SetPoint("CENTER", strip, "CENTER", 0, 0)
            if vertical then
                -- The vertical strip is only a few px wide; cap the hint to
                -- the popout's inner width so it wraps instead of spilling.
                hintFS:SetWidth(130)
                hintFS:SetJustifyH("CENTER")
            end
            hintFS:SetText(L("Click + to add your first block"))
        end

        -- Segment overlays: one invisible button per block, retargeted by
        -- LayoutStrip below (built once per header build). dragIdx is shared
        -- with the reorder machinery below; hover borders are suppressed
        -- while a drag is live (only the insertion line marks placement).
        local dragIdx
        local dragEndTime = 0
        local segBtns, shareFSs = {}, {}
        for i = 1, nBlocks do
            local b = blocks[i]
            local btn = CreateFrame("Button", nil, strip)
            btn:SetFrameLevel(strip:GetFrameLevel() + 5)
            local hb = PP.CreateBorder(btn, EGc.r, EGc.g, EGc.b, 1, 2, "OVERLAY", 7)
            hb:Hide()
            btn._brd = hb
            btn:SetScript("OnEnter", function(s2)
                if dragIdx then return end
                s2._brd:Show()
                -- Hovering a preview segment lights the real bar's block
                -- the same way hovering its Width % setting does.
                _edbSegHoverId = b.id
                if ns.SetBlockEditHighlight then
                    ns.SetBlockEditHighlight(cfg.id, b.id)
                end
            end)
            btn:SetScript("OnLeave", function(s2)
                s2._brd:Hide()
                if _edbSegHoverId == b.id then
                    _edbSegHoverId = nil
                    if ns.SetBlockEditHighlight then
                        ns.SetBlockEditHighlight(nil, nil)
                    end
                end
            end)

            local typeLabel = TYPE_LABEL[b.type]
            if not typeLabel then typeLabel = b.type end
            local nameFS = EllesmereUI.MakeFont(btn, 10, nil, 1, 1, 1, 0.85)
            nameFS:SetPoint("LEFT", btn, "LEFT", 2, 6)
            nameFS:SetPoint("RIGHT", btn, "RIGHT", -2, 6)
            nameFS:SetJustifyH("CENTER")
            nameFS:SetWordWrap(false)
            nameFS:SetMaxLines(1)
            nameFS:SetText(L(typeLabel))

            local shareFS = EllesmereUI.MakeFont(btn, 9, nil, 1, 1, 1, 0.5)
            shareFS:SetPoint("LEFT", btn, "LEFT", 2, -7)
            shareFS:SetPoint("RIGHT", btn, "RIGHT", -2, -7)
            shareFS:SetJustifyH("CENTER")
            shareFS:SetWordWrap(false)
            shareFS:SetMaxLines(1)

            -- Settings-section hover wash (driven by the body watcher).
            local ehl = btn:CreateTexture(nil, "OVERLAY", nil, 5)
            ehl:SetAllPoints()
            ehl:SetColorTexture(1, 1, 1, 0.08)
            ehl:Hide()
            btn._editHL = ehl

            segBtns[i] = btn
            shareFSs[i] = shareFS
            if BlockHidden(b) then btn:Hide() end
        end

        -- Hovering a block's settings section washes its preview segment.
        _edbSegHighlightFn = function(hlBlockId)
            for k = 1, nBlocks do
                local sb = segBtns[k]
                if sb and sb._editHL then
                    sb._editHL:SetShown(hlBlockId ~= nil and blocks[k].id == hlBlockId)
                end
            end
        end

        -- Boundary visuals: a draggable 8px hit strip between adjacent %
        -- segments (accent line on hover), a static 1px line otherwise.
        local function IsPctBlock(bc)
            -- Per-block % sizing is GONE (bar-level Auto Sized / Even Split
            -- modes own all widths now): no boundary is drag-resizable, so
            -- the divider machinery below stays dormant (static lines only).
            return false
        end
        local dividers, lines = {}, {}
        for i = 1, nBlocks - 1 do
            if IsPctBlock(blocks[i]) and IsPctBlock(blocks[i + 1]) then
                local div = CreateFrame("Button", nil, strip)
                div:SetFrameLevel(strip:GetFrameLevel() + 8)
                if vertical then div:SetSize(stripThick, 8) else div:SetSize(8, stripThick) end
                local line = div:CreateTexture(nil, "OVERLAY", nil, 2)
                line:SetColorTexture(1, 1, 1, 0.15)
                local ar, ag, ab2 = ns.GetAccent()
                local accent = div:CreateTexture(nil, "OVERLAY", nil, 3)
                accent:SetColorTexture(ar, ag, ab2, 0.9)
                accent:Hide()
                if vertical then
                    line:SetPoint("LEFT", div, "LEFT", 0, 0)
                    line:SetPoint("RIGHT", div, "RIGHT", 0, 0)
                    line:SetHeight(1)
                    accent:SetPoint("LEFT", div, "LEFT", 0, 0)
                    accent:SetPoint("RIGHT", div, "RIGHT", 0, 0)
                    accent:SetHeight(2)
                else
                    line:SetPoint("TOP", div, "TOP", 0, 0)
                    line:SetPoint("BOTTOM", div, "BOTTOM", 0, 0)
                    line:SetWidth(1)
                    accent:SetPoint("TOP", div, "TOP", 0, 0)
                    accent:SetPoint("BOTTOM", div, "BOTTOM", 0, 0)
                    accent:SetWidth(2)
                end
                div._accent = accent
                div:SetScript("OnEnter", function(s2) s2._accent:Show() end)
                div:SetScript("OnLeave", function(s2)
                    if not _dividerDragging then s2._accent:Hide() end
                end)
                dividers[i] = div
            else
                local line = strip:CreateTexture(nil, "OVERLAY", nil, 2)
                line:SetColorTexture(1, 1, 1, 0.12)
                if vertical then line:SetHeight(1) else line:SetWidth(1) end
                lines[i] = line
            end
        end

        -- Solve + position everything. Also called by the body's Width %
        -- and Length sliders for live feedback (no header rebuild).
        local lastSegs
        local function LayoutStrip()
            local barUsable = ResolvedBarLength(cfg) - 2 * ns.EDGE_PAD
            if barUsable < 1 then barUsable = 1 end
            local scale = stripUsable / barUsable
            local function measure(bc)
                -- Zero, as the live bar measures a block with no instance.
                if BlockHidden(bc) then return 0 end
                local w, cut, cutAdd = ns.GetLiveAutoLength(cfg.id, bc.id)
                if not w or w <= 0 then w = EST_LEN[bc.type] or 80 end
                return w, cut, cutAdd
            end
            -- Solve in REAL bar px (Auto Sized extents and gaps are real pixels), then
            -- map each segment's own edges into strip px. Segments may be
            -- NON-contiguous (a Force Centered block leaves pads beside it); touching
            -- neighbors still telescope because they share the same real edge. _touch
            -- marks real seams -- boundary lines draw only there.
            local segs = ns.SolveLayout(cfg, barUsable, measure)
            for i = 1, #segs do
                local seg = segs[i]
                local rAt = seg.at or 0
                local a = floor(rAt * scale + 0.5)
                local e = floor((rAt + seg.px) * scale + 0.5)
                -- Seam lines run between shown segments only: a hidden one
                -- draws none and is skipped as a neighbor.
                local nxt
                if not BlockHidden(seg.block) then
                    local k = i + 1
                    while segs[k] and BlockHidden(segs[k].block) do k = k + 1 end
                    nxt = segs[k]
                end
                if nxt then
                    local d = (nxt.at or 0) - (rAt + seg.px)
                    seg._touch = d > -0.75 and d < 0.75
                else
                    seg._touch = false
                end
                seg.pos = SEDGE + a
                seg.px = e - a
            end
            lastSegs = segs
            for i = 1, #segs do
                local seg = segs[i]
                local px = seg.px
                if px < 1 then px = 1 end
                local cursor = seg.pos
                local btn = segBtns[i]
                if btn then
                    btn:ClearAllPoints()
                    if vertical then
                        btn:SetSize(stripThick, px)
                        btn:SetPoint("TOP", strip, "TOP", 0, -cursor)
                    else
                        btn:SetSize(px, stripThick)
                        btn:SetPoint("LEFT", strip, "LEFT", cursor, 0)
                    end
                    -- Base position for the drag-reorder nudge animation.
                    btn._basePos = cursor
                    btn._curOff = 0
                    btn._tgtOff = 0
                    if seg.isFill then
                        shareFSs[i]:SetText(L("fill"))
                    else
                        shareFSs[i]:SetText(format("%.1f%%", ns.NormalizedShare(cfg, seg.block.id)))
                    end
                end
                cursor = cursor + px
                local div = dividers[i]
                if div then
                    div:ClearAllPoints()
                    if vertical then
                        div:SetPoint("TOP", strip, "TOP", 0, -(cursor - 4))
                    else
                        div:SetPoint("LEFT", strip, "LEFT", cursor - 4, 0)
                    end
                end
                local lineTex = lines[i]
                if lineTex then
                    lineTex:SetShown(seg._touch and true or false)
                    lineTex:ClearAllPoints()
                    if vertical then
                        lineTex:SetPoint("LEFT", strip, "TOPLEFT", 0, -cursor)
                        lineTex:SetPoint("RIGHT", strip, "TOPRIGHT", 0, -cursor)
                    else
                        lineTex:SetPoint("TOP", strip, "TOPLEFT", cursor, 0)
                        lineTex:SetPoint("BOTTOM", strip, "BOTTOMLEFT", cursor, 0)
                    end
                end
            end
        end
        _edbStripRelayout = LayoutStrip
        _edbStripBarId = cfg.id
        LayoutStrip()

        -- Divider drag: zero-sum weight transfer between the two neighbors.
        -- All geometry is FROZEN at drag start (BeginDrag freeze technique);
        -- only the two segment frames and their readouts update per tick.
        for boundaryIdx, div in pairs(dividers) do
            local idx = boundaryIdx
            div:SetScript("OnMouseDown", function(divSelf)
                if _dividerDragging then return end
                if not lastSegs then return end
                local segA = lastSegs[idx]
                local segB = lastSegs[idx + 1]
                if not segA or not segB then return end
                if segA.isAuto or segB.isAuto then return end
                local blkA, blkB = segA.block, segB.block

                local drag = {}
                drag.scale = strip:GetEffectiveScale()
                if not drag.scale or drag.scale == 0 then drag.scale = 1 end
                local cx, cy = GetCursorPosition()
                if vertical then drag.start = cy else drag.start = cx end
                drag.wA = blkA.widthPct or 10
                drag.wB = blkB.widthPct or 10
                drag.budget = drag.wA + drag.wB
                -- Shares are absolute % of the total bar, so one percentage
                -- point is exactly 1% of the strip's usable length.
                drag.pxPerW = stripUsable / 100
                drag.aPos = segA.pos
                drag.liveA = drag.wA

                _dividerDragging = true
                divSelf._accent:Show()
                local btnA, btnB = segBtns[idx], segBtns[idx + 1]
                local fsA, fsB = shareFSs[idx], shareFSs[idx + 1]

                local function ApplyLive(aW)
                    local pxA = aW * drag.pxPerW
                    local pxB = (drag.budget - aW) * drag.pxPerW
                    if pxA < 1 then pxA = 1 end
                    if pxB < 1 then pxB = 1 end
                    btnA:ClearAllPoints()
                    btnB:ClearAllPoints()
                    divSelf:ClearAllPoints()
                    if vertical then
                        btnA:SetSize(stripThick, pxA)
                        btnA:SetPoint("TOP", strip, "TOP", 0, -drag.aPos)
                        btnB:SetSize(stripThick, pxB)
                        btnB:SetPoint("TOP", strip, "TOP", 0, -(drag.aPos + pxA))
                        divSelf:SetPoint("TOP", strip, "TOP", 0, -(drag.aPos + pxA - 4))
                    else
                        btnA:SetSize(pxA, stripThick)
                        btnA:SetPoint("LEFT", strip, "LEFT", drag.aPos, 0)
                        btnB:SetSize(pxB, stripThick)
                        btnB:SetPoint("LEFT", strip, "LEFT", drag.aPos + pxA, 0)
                        divSelf:SetPoint("LEFT", strip, "LEFT", drag.aPos + pxA - 4, 0)
                    end
                    fsA:SetText(format("%.1f%%", aW))
                    fsB:SetText(format("%.1f%%", drag.budget - aW))
                end

                local function Commit()
                    divSelf:SetScript("OnUpdate", nil)
                    _dividerDragging = false
                    if not divSelf:IsMouseOver() then divSelf._accent:Hide() end
                    -- Snap to 0.5 steps; B = budget - A keeps the pair exact.
                    local a = drag.liveA
                    a = floor(a / 0.5 + 0.5) * 0.5
                    local minW = 0.5
                    if a < minW then a = minW end
                    if a > drag.budget - minW then a = drag.budget - minW end
                    if a < 0 then a = 0 end
                    BarStep("Width", function()
                        ns.TransferPct(cfg.id, blkA.id, blkB.id, a)
                        LayoutStrip()
                        EllesmereUI:RefreshPage()
                        return L(TYPE_LABEL[blkA.type] or blkA.type)
                    end)
                end

                divSelf:SetScript("OnUpdate", function()
                    if not IsMouseButtonDown("LeftButton") then
                        Commit()
                        return
                    end
                    local x, y = GetCursorPosition()
                    local d
                    if vertical then d = y - drag.start else d = x - drag.start end
                    d = d / drag.scale
                    -- Dragging DOWN grows the top segment on vertical bars.
                    if vertical then d = -d end
                    local dW = d / drag.pxPerW
                    local minW = 0.5
                    local a = drag.wA + dW
                    if a < minW then a = minW end
                    if a > drag.budget - minW then a = drag.budget - minW end
                    if a ~= drag.liveA then
                        drag.liveA = a
                        ApplyLive(a)
                    end
                end)
            end)
        end

        -----------------------------------------------------------------------
        -- Drag-to-reorder segments (CDM preview pattern): while dragging, the other
        -- segments ease apart around the hovered boundary via a small animated nudge
        -- and an accent insertion line marks the drop point; release commits the move.
        -----------------------------------------------------------------------
        local reorderLine = strip:CreateTexture(nil, "OVERLAY", nil, 7)
        do
            local ar2, ag2, ab3 = ns.GetAccent()
            reorderLine:SetColorTexture(ar2, ag2, ab3, 0.9)
        end
        if vertical then reorderLine:SetSize(stripThick, 2) else reorderLine:SetSize(2, stripThick) end
        reorderLine:Hide()

        local NUDGE = 6
        local animTicker
        local function EnsureAnimTicker()
            if animTicker then return end
            -- A strip of the page pool that a newer header build dressed again
            -- holds that build's segments: the ticker ends with this build.
            local gen = Pool.Gen(strip)
            animTicker = C_Timer.NewTicker(0.016, function()
                if Pool.Gen(strip) ~= gen or Pool.IsIdle(strip) then
                    animTicker:Cancel()
                    animTicker = nil
                    return
                end
                local moving = false
                for k = 1, #segBtns do
                    local sb = segBtns[k]
                    local cur = sb._curOff or 0
                    local tgt = sb._tgtOff or 0
                    if math.abs(cur - tgt) > 0.4 then
                        cur = cur + (tgt - cur) * 0.35
                        moving = true
                    else
                        cur = tgt
                    end
                    sb._curOff = cur
                    if sb._basePos then
                        sb:ClearAllPoints()
                        if vertical then
                            sb:SetPoint("TOP", strip, "TOP", 0, -(sb._basePos + cur))
                        else
                            sb:SetPoint("LEFT", strip, "LEFT", sb._basePos + cur, 0)
                        end
                    end
                end
                if not moving and not dragIdx then
                    animTicker:Cancel()
                    animTicker = nil
                end
            end)
        end

        local function CursorStripPos()
            local cx, cy = GetCursorPosition()
            local es = strip:GetEffectiveScale()
            if not es or es == 0 then es = 1 end
            if vertical then
                return (strip:GetTop() or 0) - cy / es
            end
            return cx / es - (strip:GetLeft() or 0)
        end

        local function ComputeInsertIdx()
            if not lastSegs then return nil end
            local pos = CursorStripPos()
            local n = #lastSegs
            for k = 1, n do
                local s2 = lastSegs[k]
                if pos < (s2.pos or 0) + (s2.px or 0) / 2 then return k end
            end
            return n + 1
        end

        -- A drop is a no-op when only hidden segments (see BlockHidden) lie
        -- between the target boundary and the dragged segment: the move
        -- would change nothing on screen and only shift a hidden entry.
        local function IsNoopDrop(from, to)
            if to == from or to == from + 1 then return true end
            local lo, hi = to, from - 1
            if to > from then lo, hi = from + 1, to - 1 end
            for k = lo, hi do
                if not BlockHidden(blocks[k]) then return false end
            end
            return true
        end

        local function UpdateDragVisuals()
            if not dragIdx or not lastSegs then return end
            local targetIdx = ComputeInsertIdx()
            -- Boundaries adjoining the dragged segment are a no-op drop.
            local noop = IsNoopDrop(dragIdx, targetIdx)
            for k = 1, #segBtns do
                if k == dragIdx or noop then
                    segBtns[k]._tgtOff = 0
                else
                    -- Virtual-position rule (CDM): with the dragged segment removed
                    -- from the indexing, everything at/after the insertion point eases
                    -- toward the end, everything before it eases back toward the start.
                    local vPos = k
                    if k > dragIdx then vPos = k - 1 end
                    local vIns = targetIdx
                    if targetIdx > dragIdx then vIns = targetIdx - 1 end
                    if vPos >= vIns then
                        segBtns[k]._tgtOff = NUDGE
                    else
                        segBtns[k]._tgtOff = -NUDGE
                    end
                end
            end
            EnsureAnimTicker()
            if noop then
                reorderLine:Hide()
                return
            end
            local n = #lastSegs
            local linePos
            if targetIdx <= n then
                linePos = lastSegs[targetIdx].pos or SEDGE
            else
                local lastSeg = lastSegs[n]
                linePos = (lastSeg.pos or SEDGE) + (lastSeg.px or 0)
            end
            reorderLine:ClearAllPoints()
            if vertical then
                reorderLine:SetPoint("TOP", strip, "TOP", 0, -(linePos - 1))
            else
                reorderLine:SetPoint("LEFT", strip, "LEFT", linePos - 1, 0)
            end
            reorderLine:Show()
        end

        -- Pickup ghost: a floating half-scale copy of the segment that rides
        -- the cursor while dragging (CDM preview pattern); the segment itself
        -- stays in place dimmed to 0.3.
        local dragGhost
        local function EnsureDragGhost()
            if dragGhost then return dragGhost end
            -- One kept ghost for the session (Pool.Kept on UIParent): the first
            -- drag of each header build dresses it again.
            dragGhost = Pool.Kept(_edbKeep, "dragGhost", "Frame", UIParent)
            dragGhost:SetFrameStrata("TOOLTIP")
            dragGhost:SetFrameLevel(500)
            local gBg = dragGhost:CreateTexture(nil, "BACKGROUND")
            gBg:SetAllPoints()
            gBg:SetColorTexture(0.111, 0.103, 0.096, 0.95)
            local ar2, ag2, ab3 = ns.GetAccent()
            EllesmereUI.MakeBorder(dragGhost, ar2, ag2, ab3, 0.9, PP)
            local gl = EllesmereUI.MakeFont(dragGhost, 10, nil, 1, 1, 1, 0.9)
            gl:SetPoint("CENTER")
            dragGhost._lbl = gl
            dragGhost:Hide()
            return dragGhost
        end

        local function FinishDrag()
            strip:SetScript("OnUpdate", nil)
            local from = dragIdx
            dragIdx = nil
            dragEndTime = GetTime()
            if dragGhost then dragGhost:Hide() end
            reorderLine:Hide()
            if from and segBtns[from] then segBtns[from]:SetAlpha(1) end
            for k = 1, #segBtns do segBtns[k]._tgtOff = 0 end
            local targetIdx = ComputeInsertIdx()
            if not (from and targetIdx) then return end
            if IsNoopDrop(from, targetIdx) then return end
            local moved = blocks[from]
            BarStep("Move", function()
                ns.MoveBlockTo(cfg.id, moved.id, targetIdx)
                -- Full refresh: the preview strip lives in the content header,
                -- which a plain RefreshPage never rebuilds.
                HardRefresh()
                return L(TYPE_LABEL[moved.type] or moved.type)
            end)
        end

        local function BeginDrag(fromIdx)
            dragIdx = fromIdx
            local sb = segBtns[fromIdx]
            if sb._brd then sb._brd:Hide() end
            sb:SetAlpha(0.3)
            local ghost = EnsureDragGhost()
            local gw, gh = sb:GetSize()
            if not gw or gw < 24 then gw = 24 end
            if not gh or gh < 12 then gh = stripThick end
            ghost:SetSize(gw, gh)
            local tl = TYPE_LABEL[blocks[fromIdx].type] or blocks[fromIdx].type
            ghost._lbl:SetText(L(tl))
            ghost:SetScale(0.5)
            ghost:Show()
            EnsureAnimTicker()
            -- Cursor follow + release detection (mouse-up can land anywhere).
            strip:SetScript("OnUpdate", function()
                if not IsMouseButtonDown("LeftButton") then
                    FinishDrag()
                    return
                end
                local cx, cy = GetCursorPosition()
                local sc = UIParent:GetEffectiveScale()
                cx, cy = cx / sc, cy / sc
                local gs = dragGhost:GetScale() or 1
                dragGhost:ClearAllPoints()
                dragGhost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / gs, cy / gs)
                UpdateDragVisuals()
            end)
        end

        -- Right-click context menu on a segment: block actions only
        -- (bar deletion = the selector dropdown's inline delete). Built on its
        -- first open and kept across header builds (_edbMenus.seg); each open
        -- points it at that segment's bar and block.
        local function ShowSegmentMenu(anchorBtn, blockId, blockType)
            local menu = _edbMenus.seg
            if menu then
                if menu:IsShown() then menu:Hide() end
            else
                local ROW_H2 = 24
                menu = CreateFrame("Frame", nil, UIParent)
                menu:SetFrameStrata("FULLSCREEN_DIALOG")
                menu:SetFrameLevel(300)
                menu:SetClampedToScreen(true)
                menu:SetWidth(150)
                menu:Hide()
                local bg = menu:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(DDS.BG_R, DDS.BG_G, DDS.BG_B, DDS.BG_HA)
                EllesmereUI.MakeRoundedBorder(menu, 1, 1, 1, DDS.BRD_A, bg, nil, true)
                local rowY = -3
                local function AddRow(text, onClick)
                    local row = CreateFrame("Button", nil, menu)
                    row:SetHeight(ROW_H2)
                    row:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, rowY)
                    row:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, rowY)
                    local hl = row:CreateTexture(nil, "HIGHLIGHT")
                    hl:SetAllPoints()
                    hl:SetColorTexture(1, 1, 1, 0.08)
                    local lbl = EllesmereUI.MakeFont(row, 11, nil, 1, 1, 1, 0.9)
                    lbl:SetPoint("LEFT", row, "LEFT", 10, 0)
                    lbl:SetText(text)
                    row:SetScript("OnClick", function()
                        menu:Hide()
                        onClick()
                    end)
                    rowY = rowY - ROW_H2
                end
                AddRow(L("Remove Block"), function()
                    BarStep("Remove Block", function()
                        ns.RemoveBlock(menu._barId, menu._blockId)
                        -- Full refresh: the preview strip lives in the content
                        -- header, which a plain RefreshPage never rebuilds.
                        HardRefresh()
                        return L(TYPE_LABEL[menu._blockType] or menu._blockType)
                    end)
                    -- The page just lost a whole section; a bottom-scrolled view
                    -- would be left staring at blank space.
                    if EllesmereUI.SmoothScrollTo then EllesmereUI.SmoothScrollTo(0) end
                end)
                menu:SetHeight(-rowY + 3)
                -- Click-away dismiss. The opening right-button is STILL DOWN on
                -- the first frames (the menu opens on RightButtonDown) -- without
                -- the guard (menu._openGuard, set per open) the menu dismissed
                -- itself instantly.
                menu:SetScript("OnUpdate", function(m)
                    if m._openGuard then
                        if not IsMouseButtonDown("RightButton") then m._openGuard = nil end
                        return
                    end
                    if not m:IsMouseOver()
                       and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")) then
                        m:Hide()
                    end
                end)
                _edbMenus.seg = menu
            end
            menu._barId = cfg.id
            menu._blockId = blockId
            menu._blockType = blockType
            menu:ClearAllPoints()
            menu:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -2)
            menu._openGuard = true
            menu:Show()
        end
        -- The menu is a child of UIParent: it closes with the preview (the window, a page switch).
        strip:SetScript("OnHide", function() if _edbMenus.seg then _edbMenus.seg:Hide() end end)

        -- Manual 3px drag threshold (CDM preview pattern -- WoW's native
        -- drag threshold is too coarse for small segments). Left press arms
        -- the pending tracker; movement starts the drag; right-click opens
        -- the context menu. dragEndTime guards the release-click.
        local DRAG_THRESHOLD = 3
        for i = 1, nBlocks do
            local segBtn = segBtns[i]
            local segBlockId, segBlockType = blocks[i].id, blocks[i].type
            segBtn:RegisterForClicks("LeftButtonUp", "RightButtonDown")
            segBtn:SetScript("OnClick", function(sb, mbtn)
                -- The dragEndTime guard swallows the release-click of a
                -- drag; a press that never crossed the 3px threshold is a
                -- TRUE click (drag starts never fire OnClick at all).
                if GetTime() - dragEndTime < 0.2 then return end
                if mbtn == "RightButton" then
                    ShowSegmentMenu(sb, segBlockId, segBlockType)
                elseif mbtn == "LeftButton" then
                    if _edbNavigateFn then _edbNavigateFn("block:" .. segBlockId) end
                end
            end)
            segBtn:SetScript("OnMouseDown", function(sb, mbtn)
                if mbtn ~= "LeftButton" then return end
                if _dividerDragging or dragIdx then return end
                local cx, cy = GetCursorPosition()
                sb._pendX, sb._pendY = cx, cy
                sb:SetScript("OnUpdate", function(s3)
                    if not IsMouseButtonDown("LeftButton") then
                        s3:SetScript("OnUpdate", nil)
                        s3._pendX, s3._pendY = nil, nil
                        return
                    end
                    local nx, nyy = GetCursorPosition()
                    if math.abs(nx - (s3._pendX or nx)) > DRAG_THRESHOLD
                       or math.abs(nyy - (s3._pendY or nyy)) > DRAG_THRESHOLD then
                        s3:SetScript("OnUpdate", nil)
                        s3._pendX, s3._pendY = nil, nil
                        BeginDrag(i)
                    end
                end)
            end)
        end

        -- "+" add-block tile (CDM preview add-button look): bar-height
        -- square, 4px off the strip, dark fill, colored "+" glyph that
        -- lights up with an accent border on hover.
        local addBtn
        if vertical then
            -- Kept in the popout with the strip (see the vertical branch above).
            addBtn = Pool.Kept(_edbKeep, "popAddBtn", "Button", stripParent)
        else
            addBtn = CreateFrame("Button", nil, stripParent)
        end
        PP.Size(addBtn, stripThick, stripThick)
        if vertical then
            PP.Point(addBtn, "TOP", strip, "BOTTOM", 0, -4)
        else
            PP.Point(addBtn, "LEFT", strip, "RIGHT", 4, 0)
        end
        addBtn:SetFrameLevel(strip:GetFrameLevel() + 2)
        local addBg = addBtn:CreateTexture(nil, "BACKGROUND")
        addBg:SetAllPoints()
        addBg:SetColorTexture(0.08, 0.08, 0.08, 0.6)
        if addBg.SetSnapToPixelGrid then addBg:SetSnapToPixelGrid(false); addBg:SetTexelSnappingBias(0) end
        PP.CreateBorder(addBtn, 0.3, 0.3, 0.3, 0.5, 1, "OVERLAY", 7)
        local addLbl = EllesmereUI.MakeFont(addBtn, 22, nil, EGc.r, EGc.g, EGc.b, 0.7)
        addBtn:SetAlpha(readOnly and 0.45 or 1)
        if readOnly then addLbl:SetTextColor(0.6, 0.6, 0.6, 0.6) end
        addLbl:SetPoint("CENTER", 0, 1)
        addLbl:SetText("+")
        local addHlCont = CreateFrame("Frame", nil, addBtn)
        addHlCont:SetAllPoints()
        addHlCont:SetFrameLevel(addBtn:GetFrameLevel() + 1)
        local addBrd = PP.CreateBorder(addHlCont, EGc.r, EGc.g, EGc.b, 1, 2, "OVERLAY", 7)
        addBrd:Hide()

        -- The add-block menu: built on its first open and kept across header
        -- builds (_edbMenus.add); each open points it at this header's tile
        -- and re-applies the on-bar dimming for this bar.
        local function ToggleAddMenu()
            local menu = _edbMenus.add
            if menu and menu:IsShown() then
                menu:Hide()
                return
            end
            local ITEM_H = 24
            local hlA = DDS.ITEM_HL_A
            if not menu then
                menu = CreateFrame("Frame", nil, UIParent)
                menu:SetFrameStrata("FULLSCREEN_DIALOG")
                menu:SetFrameLevel(300)
                menu:SetClampedToScreen(true)
                menu:SetWidth(190)
                menu:Hide()
                local bg = menu:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(DDS.BG_R, DDS.BG_G, DDS.BG_B, DDS.BG_HA)
                EllesmereUI.MakeRoundedBorder(menu, 1, 1, 1, DDS.BRD_A, bg, nil, true)
                menu._rows = {}
                local mH = 4
                for _, t in ipairs(ns.OfferedBlockTypes()) do
                    local item = CreateFrame("Button", nil, menu)
                    item:SetHeight(ITEM_H)
                    item:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -mH)
                    item:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -mH)
                    item:SetFrameLevel(menu:GetFrameLevel() + 2)
                    local iLbl = EllesmereUI.MakeFont(item, 11, nil, tDimR, tDimG, tDimB, tDimA)
                    iLbl:SetPoint("LEFT", item, "LEFT", 10, 0)
                    iLbl:SetJustifyH("LEFT")
                    iLbl:SetText(L(t.label))
                    local iHl = item:CreateTexture(nil, "ARTWORK")
                    iHl:SetAllPoints()
                    iHl:SetColorTexture(1, 1, 1, 1)
                    -- item._baseA / item._hoverA: this open's label alphas.
                    item:SetScript("OnEnter", function()
                        iLbl:SetTextColor(1, 1, 1, item._hoverA)
                        iHl:SetAlpha(hlA)
                    end)
                    item:SetScript("OnLeave", function()
                        iLbl:SetTextColor(tDimR, tDimG, tDimB, item._baseA)
                        iHl:SetAlpha(0)
                    end)
                    local typeKey = t.key
                    item:SetScript("OnClick", function()
                        menu:Hide()
                        local nb
                        BarStep("Add", function()
                            nb = ns.AddBlock(menu._barId, typeKey)
                            HardRefresh()
                            return L(t.label)
                        end)
                        if nb then
                            local navKey = "block:" .. nb.id
                            -- A currency block lands unusable until one is picked,
                            -- so aim at the picker itself: that target pulses until
                            -- it is filled in, instead of the one-shot section glow.
                            if typeKey == "currency" then navKey = navKey .. ":currency" end
                            -- Same for a broker block: unusable until a plugin is picked.
                            if typeKey == "ldb" then navKey = navKey .. ":ldb" end
                            C_Timer.After(0.05, function()
                                if _edbNavigateFn then _edbNavigateFn(navKey) end
                            end)
                        end
                    end)
                    item._typeKey, item._lbl, item._hl = typeKey, iLbl, iHl
                    menu._rows[#menu._rows + 1] = item
                    mH = mH + ITEM_H
                end
                menu:SetHeight(mH + 4)
                menu._closeOutside = function(m)
                    if not m:IsMouseOver() and not m._anchor:IsMouseOver() and IsMouseButtonDown("LeftButton") then
                        m:Hide()
                    end
                end
                menu:HookScript("OnHide", function(m) m:SetScript("OnUpdate", nil) end)
                _edbMenus.add = menu
            end
            local rows = menu._rows
            for i = 1, #rows do
                local item = rows[i]
                local typeKey = item._typeKey
                -- Types already on this bar render dimmed -- still fully clickable
                -- (duplicates are legal), just an at-a-glance cue for what the bar is
                -- missing. Re-applied on every open, so this never goes stale.
                local onBar = false
                for bi = 1, #cfg.blocks do
                    if cfg.blocks[bi].type == typeKey then onBar = true break end
                end
                -- Spacers are the one type meant to repeat on a bar, so the
                -- already-on-bar dim cue never applies to them. Broker blocks
                -- repeat for the same reason: one per plugin is the normal setup,
                -- so a second one is not the accident the dim cue warns about.
                if typeKey == "spacer" or typeKey == "ldb" then onBar = false end
                local baseA = tDimA
                local hoverA = 1
                if onBar then baseA = 0.28; hoverA = 0.55 end
                item._baseA, item._hoverA = baseA, hoverA
                item._lbl:SetTextColor(tDimR, tDimG, tDimB, baseA)
                item._hl:SetAlpha(0)
            end
            menu._barId = cfg.id
            menu._anchor = addBtn
            menu:ClearAllPoints()
            menu:SetPoint("TOPRIGHT", addBtn, "BOTTOMRIGHT", 0, -2)
            menu:SetScript("OnUpdate", menu._closeOutside)
            menu:Show()
        end
        addBtn:SetScript("OnClick", ToggleAddMenu)
        addBtn:SetScript("OnEnter", function()
            addLbl:SetTextColor(EGc.r, EGc.g, EGc.b, 1)
            addBrd:Show()
            EllesmereUI.ShowWidgetTooltip(addBtn, L("Add a block to this bar"))
        end)
        addBtn:SetScript("OnLeave", function()
            addLbl:SetTextColor(EGc.r, EGc.g, EGc.b, 0.7)
            addBrd:Hide()
            EllesmereUI.HideWidgetTooltip()
        end)
        addBtn:HookScript("OnHide", function() if _edbMenus.add then _edbMenus.add:Hide() end end)

        if vertical then
            -- The strip lives in the docked popout; the header only carries
            -- a pointer to it.
            local vh = EllesmereUI.MakeFont(hdr, 12, nil, 1, 1, 1, 0.4)
            vh:SetPoint("TOP", hdr, "TOP", 0, fy - 2)
            vh:SetJustifyH("CENTER")
            vh:SetText(L("Vertical bar: the interactive preview is docked beside this window."))
            fy = fy - 24
        else
            fy = fy - stripThick - 8
            if readOnly then return math.abs(fy) + 6 end
            -- Interaction hint directly below the preview (CDM preview pattern).
            local ph = EllesmereUI.MakeFont(hdr, 11, nil, 0.62, 0.62, 0.62, 0.9)
            ph:SetPoint("TOP", strip, "BOTTOM", 0, -8)
            ph:SetWidth(stripLen - 20)
            ph:SetJustifyH("CENTER")
            ph:SetWordWrap(true)
            ph:SetText(L("Drag to Reorder. Click to Scroll. Right Click to Remove."))
            fy = fy - 16 - 10
        end

        return math.abs(fy)
    end

    ---------------------------------------------------------------------------
    --  Page body
    ---------------------------------------------------------------------------
    local function BuildDataBarsPage(pageName, parent, yOffset)
        local W = EllesmereUI.Widgets
        local y = yOffset
        local _, h, hdr
        local row

        parent._showRowDivider = true
        parent._edbClickTargets = {}

        -------------------------------------------------------------------
        --  Click navigation (preview segments -> block sections). The map
        --  lives on parent._edbClickTargets; the header overlays call the
        --  current build's closure through the _edbNavigateFn upvalue so a
        --  cached/restored header never fires a stale closure.
        -------------------------------------------------------------------
        -- Second arg holdWhile keeps the glow pulsing while the setting still
        -- needs filling in (a 0.75s flash is gone before they finish reading).
        local PlaySettingGlow = EllesmereUI.MakeSettingGlow({ color = EllesmereUI.ELLESMERE_GREEN })

        local function GlowTargetOf(m)
            if not m.slotSide then return m.target end
            local region
            if m.slotSide == "left" then region = m.target._leftRegion else region = m.target._rightRegion end
            return region or m.target
        end

        local function NavigateToSetting(key)
            local targets = parent._edbClickTargets
            if not targets then return end
            local m = targets[key]
            if not m or not m.section or not m.target then return end
            local _, _, _, _, headerY = m.section:GetPoint(1)
            if not headerY then return end
            EllesmereUI.SmoothScrollTo(math.max(0, math.abs(headerY) - 40))
            local glowTarget = GlowTargetOf(m)
            if m.holdWhile then _edbHeldGlowKey, _edbHeldGlowY = key, headerY end
            -- A target of the page pool that is dressed again for another row by
            -- then belongs to a newer build (which re-arms its own glow).
            local gen = Pool.Gen(glowTarget)
            C_Timer.After(0.15, function()
                if Pool.Gen(glowTarget) ~= gen or Pool.IsIdle(glowTarget) then return end
                PlaySettingGlow(glowTarget, m.holdWhile)
            end)
        end

        -- A held glow belongs to the SETTING, not to the navigation that first
        -- showed it. A page rebuild -- reordering a block, switching bars,
        -- adding or removing one -- destroys the row it was parented to, which
        -- released the pulse for good even though the setting was still empty.
        -- Re-attach it to the freshly built row.
        --
        -- Scope: rebuilds only. Reopening the panel takes SelectPage's warm
        -- path (EllesmereUI.lua), which re-shows the cached wrapper without
        -- running the page builder, so nothing calls this -- the pulse stays
        -- dead until the next rebuild. Covering that means driving this from
        -- onPageCacheRestore too, the way _edbStripRelayout is.
        local function RearmHeldGlow()
            if not _edbHeldGlowKey then return end
            local targets = parent._edbClickTargets
            local m = targets and targets[_edbHeldGlowKey]
            -- Absent from this build (another bar is selected): keep the key so
            -- coming back re-arms. Only a satisfied predicate retires it.
            if not (m and m.section and m.target and m.holdWhile) then return end
            if not m.holdWhile() then
                _edbHeldGlowKey = nil
                return
            end
            -- Sections are laid out in bar order, so reordering blocks moves
            -- this row: re-glowing in place would pulse off-screen. Follow it
            -- only when it actually moved -- yanking the view on an unrelated
            -- rebuild (a Fill toggle, a theme change) would be worse.
            local _, _, _, _, headerY = m.section:GetPoint(1)
            if headerY ~= _edbHeldGlowY then
                NavigateToSetting(_edbHeldGlowKey)
                return
            end
            PlaySettingGlow(GlowTargetOf(m), m.holdWhile)
        end

        -- Never retarget the live header's click handler from a hidden
        -- global-search pre-build: its targets belong to an off-screen
        -- wrapper. (SetContentHeader itself is stubbed out during pre-builds
        -- by the search module, so that call needs no guard.)
        if not EllesmereUI._prebuilding then
            _edbNavigateFn = NavigateToSetting
            _edbRoot = parent
        end

        local p = Profile()
        if not p then return math.abs(y) end
        -- the header (selector only) is this build's to set: else A's stays
        if PeekBarGone() then
            EllesmereUI:SetContentHeader(_edbHeaderBuilder)
            EllesmereUI.ComparePeekNote(parent, y - 40)
            return math.abs(y) + 80
        end
        local cfg = SelectedBar()
        -- Undo: a step keeps this bar and undo selects it again (a bar that is
        -- gone leaves the fallback bar: the step is skipped). Named as the
        -- dropdown shows it. The zero-bar screen drops an id whose bar is
        -- gone (undo of a create there leaves no selection on disk).
        do
            local id = cfg and cfg.id
            local nm = cfg and cfg.name
            EllesmereUI._UndoView("bar:" .. tostring(id or "-"), function()
                local pr = Profile()
                if not pr then return end
                if id then
                    if ns.GetBar(id) then pr.selectedBarId = id end
                elseif pr.selectedBarId and not ns.GetBar(pr.selectedBarId) then
                    pr.selectedBarId = nil
                end
            end, nm ~= "" and nm or nil)
        end

        -- Bar selected -> editor chrome; zero bars -> no header, the body
        -- below renders the full starting screen.
        if cfg then
            EllesmereUI:SetContentHeader(_edbHeaderBuilder)
        else
            EllesmereUI:ClearContentHeader()
        end

        -------------------------------------------------------------------
        --  Zero bars: template-card empty state
        -------------------------------------------------------------------
        if not cfg then
            -- No setting on it: a hidden build would only leave its frames behind.
            if EllesmereUI._prebuilding then return math.abs(y) end
            local PADC = EllesmereUI.CONTENT_PAD
            if not PADC then PADC = 10 end
            local hostW = parent:GetWidth() - PADC * 2
            local gap = 12
            local cw = floor((hostW - gap) / 2)
            local ch = 76
            local hostH = 40 + ch * 2 + gap + 10
            -- Explicit size + single TOPLEFT anchor (search contract); the
            -- host doubles as a search pseudo-section.
            local host = CreateFrame("Frame", nil, parent)
            EllesmereUI.PanelPP.Size(host, hostW, hostH)
            EllesmereUI.PanelPP.Point(host, "TOPLEFT", parent, "TOPLEFT", PADC, y)
            host._isSectionHeader = true
            host._sectionName = "Create New DataBar"
            local hint = EllesmereUI.MakeFont(host, 13, nil, 1, 1, 1, 0.55)
            hint:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -8)
            hint:SetText(L("Create your first DataBar from a starter template, or start empty."))
            for i = 1, 4 do
                local col = (i - 1) % 2
                local rowI = floor((i - 1) / 2)
                MakeTemplateCard(host, col * (cw + gap), -40 - rowI * (ch + gap), cw, ch, TEMPLATE_CARDS[i])
            end
            y = y - hostH - 10
            -- Compare Profiles: the other profile's bars, a card each
            local cards = EllesmereUI.CompareCards and EllesmereUI.CompareCards() or {}
            if #cards > 0 then
                local rows = math.ceil(#cards / 2)
                local cmpHost = CreateFrame("Frame", nil, parent)
                EllesmereUI.PanelPP.Size(cmpHost, hostW, 40 + rows * (ch + gap))
                EllesmereUI.PanelPP.Point(cmpHost, "TOPLEFT", parent, "TOPLEFT", PADC, y)
                local _, _, bName = EllesmereUI.CompareOtherProfile("EllesmereUIDataBars")
                bName = tostring(bName or "?"):gsub("|", "||")
                local head = EllesmereUI.MakeFont(cmpHost, 13, nil, 1, 1, 1, 0.55)
                head:SetPoint("TOPLEFT", cmpHost, "TOPLEFT", 4, -8)
                head:SetText(Lf("'%1$s' has these DataBars. Click one to preview it.", bName))
                for i, e in ipairs(cards) do
                    MakeCompareCard(cmpHost, ((i - 1) % 2) * (cw + gap), -40 - floor((i - 1) / 2) * (ch + gap), cw, ch, e, bName)
                end
                y = y - 40 - rows * (ch + gap)
            end
            return math.abs(y)
        end

        local barId = cfg.id
        local vertical = cfg.orientation == "V"
        local theme = cfg.theme
        if not theme then
            theme = { style = "eui", euiAlpha = 0.5, modernColor = { r = 0.067, g = 0.067, b = 0.067, a = 0.95 } }
            cfg.theme = theme
        end
        -- Compare Profiles: the getters read this bar in the profile being
        -- read (same id, EllesmereUI.CompareRebind); the blocks rebind below.
        if EllesmereUI.CompareRebind then
            EllesmereUI.CompareRebind(function()
                local c = ns.GetBar(barId)
                if c then cfg = c; theme = c.theme or theme end
            end)
        end

        local function Apply()
            ns.ApplyBar(barId)
        end

        -- Sizing mode: centered segmented two-button toggle (the shared
        -- segmented control), in its OWN space between
        -- the preview header and BAR SETTINGS with 15px above and below.
        -- BAR-level -- it owns every block's width: Auto Sized = content +
        -- per-side gaps with one Fill Remaining block; Even Split = equal
        -- segments. Switching rebuilds the page (block sections gain/lose
        -- their sizing rows).
        y = y - 15
        do
            local BTN_W, BTN_H = 150, 26
            local labels = { auto = "Auto Sized", even = "Even Split" }
            local function SetMode(key)
                if ns.BarSizingMode(cfg) == key then return end
                cfg.sizingMode = key
                ns.ApplyBar(barId)
                HardRefresh()
            end
            -- Compare Profiles marks host: its edge stands 4 px left of the
            -- box, as high as it, the tint lies on the box (_cmpBox).
            local host = CreateFrame("Frame", nil, parent)
            local seg = EllesmereUI.BuildSegmentedControl({
                parent     = host,
                keys       = { "auto", "even" },
                labels     = labels,
                undo       = true,   -- one value: cfg.sizingMode
                width      = BTN_W * 2,
                square     = true,
                height     = BTN_H,
                getChecked = function(key) return ns.BarSizingMode(cfg) == key end,
                onToggle   = SetMode,
            })
            EllesmereUI.PanelPP.Size(host, seg:GetWidth() + 18, BTN_H + 10)
            host:SetPoint("TOP", parent, "TOP", 0, y + 5)
            host._cmpBox = seg
            seg:SetPoint("CENTER", host, "CENTER", 0, 0)
            EllesmereUI.CompareSetting(host, { type = "dropdown", text = "Block Sizing",
                values = labels, order = { "auto", "even" },
                getValue = function() return ns.BarSizingMode(cfg) end, setValue = SetMode })
            y = y - (BTN_H + 15)
        end

        -------------------------------------------------------------------
        --  BAR SETTINGS
        -------------------------------------------------------------------
        hdr, h = W:SectionHeader(parent, "BAR SETTINGS", y);  y = y - h
        -- The Move in Unlock Mode button on the selected bar's first section:
        -- the key is read at the click, so it highlights the bar the selector shows.
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = function()
            local c = SelectedBar()
            return c and ("EDB_" .. c.id) or nil
        end })

        -- Visibility | Visibility Options (renaming lives in the selector's
        -- inline edit; "Never" visibility fully disables the bar's work).
        local visRow
        visRow, h = EllesmereUI.BuildVisibilityRow(W, parent, y,
            { getStore = function() return ns.GetBar(barId) end,
              legacyKey = "visibility",
              caps = ns.EDB_VIS_CAPS,
              onChanged = function()
                  -- "Never" tears the bar down entirely (and un-Never
                  -- rebuilds), so run the full apply, not just the vis pass.
                  ns.ApplyBar(barId)
                  ns.UpdateAllBarVisibility()
              end,
              onOptionChanged = function() ns.UpdateAllBarVisibility() end },
            -- Hide Border moved up from the section's old trailing half-row into the slot
            -- the Visibility Options dropdown left behind, so neither row is half empty.
            { type = "toggle", text = "Hide Border",
              getValue = function() return cfg.hideBorder == true end,
              setValue = function(v)
                  cfg.hideBorder = v and true or false
                  ns.ApplyTheme(barId)
                  RefreshPreviewTheme()
                  -- The Border Style row greys under it.
                  EllesmereUI:RefreshPage()
              end });  y = y - h
        -- Corner Radius cog on Hide Border (borderCornerRadius, 0 to 16, unset
        -- = square; ns.RoundBarHost): the background rounds inside the outline,
        -- which is drawn round (and fades with it under Hide Border). A Border
        -- Style that does not round greys it while that border shows (read
        -- at every check, so a style pick needs no rebuild). Built outside
        -- every prebuild guard (the search reads it).
        EllesmereUI.BuildInlineCog(visRow._rightRegion, EllesmereUI.AuraRadiusCogCfg(
            function() return Look.RadiusStyle(cfg) end,
            function() return cfg.borderCornerRadius or 0 end,
            function(v)
                Look.Radius(cfg, v)
                ns.ApplyTheme(barId)
                RefreshPreviewTheme()
            end))
        -- Inline cog on the Visibility dropdown: Bar Strata. Lives here rather
        -- than as a row of its own because it answers the same question the
        -- visibility controls do -- when and where this bar shows up -- and it
        -- is a set-once setting that should not cost a row.
        do
            local leftRgn = visRow._leftRegion
            EllesmereUI.BuildInlineCog(leftRgn, {
                title = "Bar Layer",
                rows = {
                    { type = "dropdown", label = "Bar Strata",
                      tooltip = "Higher layers draw over lower ones.",
                      values = EllesmereUI.FRAME_STRATA_LABELS,
                      order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
                      get = function()
                          local c = ns.GetBar(barId)
                          return (c and c.barStrata) or "MEDIUM"
                      end,
                      set = function(v)
                          local c = ns.GetBar(barId)
                          if not c then return end
                          c.barStrata = v
                          ns.ApplyBar(barId)
                      end },
                },
            })
        end

        -- Border Style | Border Size (+ the border's color): borderTexture,
        -- borderSize (a numeric step, the "databars" registry's size key),
        -- borderSizePx and borderColor, all unset = the 1 px black outline at
        -- 0.8 (ns.ApplyBarBorderStyle). Greyed under Hide Border. A style pick
        -- keeps the color's alpha and takes the style's own color and size.
        local function BorderRepaint()
            ns.ApplyTheme(barId)
            RefreshPreviewTheme()
        end
        local function BorderHidden() return cfg.hideBorder == true end
        local bdValues, bdOrder = EllesmereUI.GetBorderTextureDropdown()
        local borderRow
        borderRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Border Style",
              values = bdValues, order = bdOrder,
              disabled = BorderHidden, disabledTooltip = "Hide Border", requireState = "disabled",
              getValue = function() return cfg.borderTexture or "solid" end,
              setValue = function(v)
                  Look.BorderStyle(cfg, v)
                  BorderRepaint()
                  EllesmereUI:RefreshPage()
              end },
            EllesmereUI.BorderPxSliderCfg(Look.BorderSizeSpec(function() return cfg end, { text = "Border Size",
              disabled = BorderHidden, disabledTooltip = "Hide Border", requireState = "disabled",
              apply = BorderRepaint })));  y = y - h
        EllesmereUI.BuildInlineSwatches(borderRow._rightRegion, {
            { tooltip = "Border Color", hasAlpha = true,
              getValue = function()
                  local c = cfg.borderColor
                  if not c then return 0, 0, 0, 0.8 end
                  local a = c.a
                  if a == nil then a = 0.8 end
                  return c.r or 0, c.g or 0, c.b or 0, a
              end,
              setValue = function(r, g, b2, a)
                  Look.BorderColor(cfg, r, g, b2, a)
                  BorderRepaint()
              end },
        }, { disabled = BorderHidden, disabledTooltip = "Hide Border", requireState = "disabled" })

        -- Orientation | Theme (inline cog = EllesmereUI Backdrop Dim)
        local themeRow
        themeRow, h = W:DualRow(parent, y,
            -- undoDeep: the setter also moves an edge snap.
            { type = "dropdown", text = "Orientation",
              undoDeep = true, undoAfter = BarAfter,
              values = { H = "Horizontal", V = "Vertical" }, order = { "H", "V" },
              getValue = function()
                  if cfg.orientation == "V" then return "V" end
                  return "H"
              end,
              setValue = function(v)
                  cfg.orientation = v
                  -- An edge snap that no longer matches the orientation
                  -- remaps to the nearest valid edge.
                  local e = cfg.snapEdge
                  if v == "V" and (e == "bottom" or e == "top") then
                      cfg.snapEdge = "left"
                  elseif v == "H" and (e == "left" or e == "right") then
                      cfg.snapEdge = "bottom"
                  end
                  ns.ApplyBar(barId)
                  HardRefresh()
              end },
            { type = "dropdown", text = "Background Style",
              tooltip = "EllesmereUI matches the window-skin shell; Modern is a flat color.",
              -- undoDeep: Modern also sets Bar Opacity.
              undoDeep = true, undoCogShallow = true, undoAfter = BarAfter,
              values = { eui = "EllesmereUI", modern = "Modern" }, order = { "eui", "modern" },
              getValue = function()
                  if theme.style == "modern" then return "modern" end
                  return "eui"
              end,
              setValue = function(v)
                  theme.style = v
                  -- Selecting Modern starts Bar Opacity at 95.
                  if v == "modern" then
                      local c = theme.modernColor
                      if not c then
                          c = { r = 0.067, g = 0.067, b = 0.067 }
                          theme.modernColor = c
                      end
                      c.a = 0.95
                  end
                  ns.ApplyTheme(barId)
                  HardRefresh()
              end });  y = y - h
        EllesmereUI.BuildInlineCog(themeRow._rightRegion, {
            title = "EllesmereUI Background",
            disabled = function() return theme.style ~= "eui" end,
            disabledTooltip = "the EllesmereUI theme",
            rows = {
                { type = "slider", label = "Backdrop Dim", min = 0, max = 100, step = 1,
                  get = function()
                      local a = theme.euiAlpha
                      if a == nil then a = 0.5 end
                      return floor(a * 100 + 0.5)
                  end,
                  set = function(v)
                      theme.euiAlpha = v / 100
                      ns.ApplyTheme(barId)
                      RefreshPreviewTheme()
                  end },
            },
        })

        -- Bar Texture: 1:1 with the Unit Frames picker -- same built-in texture set
        -- plus SharedMedia statusbars appended live on every build (late-registered
        -- packs always appear), with texture preview backgrounds on the menu items.
        local function BuildBarTexDropdown()
            EllesmereUI.AppendSharedMediaTextures(
                ns.barTextureNames or {},
                ns.barTextureOrder or {},
                nil,
                ns.barTextures
            )
            local btValues, btOrder = {}, {}
            local texNames = ns.barTextureNames or {}
            local texOrder = ns.barTextureOrder or {}
            for _, key in ipairs(texOrder) do
                if key ~= "---" then
                    btValues[key] = texNames[key] or key
                    btOrder[#btOrder + 1] = key
                end
            end
            local texLookup = ns.barTextures or {}
            btValues._menuOpts = {
                itemHeight = 28,
                background = function(key)
                    return texLookup[key]
                end,
            }
            return btValues, btOrder
        end
        local btValues, btOrder = BuildBarTexDropdown()
        local barTexCfg = { type = "dropdown", text = "Bar Texture",
              -- Textures are a Modern-style feature; the EllesmereUI style
              -- always renders its own untextured art stack.
              disabled = function() return (theme and theme.style) ~= "modern" end,
              disabledTooltip = "Modern Background Style is required.", rawTooltip = true,
              values = btValues, order = btOrder,
              getValue = function() return cfg.barTexture or "none" end,
              setValue = function(v)
                  Look.Texture(cfg, v)
                  if ns.ApplyTheme then ns.ApplyTheme(barId) end
                  Apply()
              end }
        local scaleCfg = { type = "slider", text = "Text Scale", min = 50, max = 150, step = 5,
              getValue = function()
                  local v = cfg.fontScale
                  if v == nil then v = 100 end
                  return v
              end,
              setValue = function(v)
                  cfg.fontScale = v
                  Apply()
              end }
        -- One bar-wide switch (was a per-block toggle).
        local hoverBlocksCfg = { type = "toggle", text = "Hover Highlight Blocks",
              getValue = function() return cfg.hoverHighlight == true end,
              setValue = function(v)
                  cfg.hoverHighlight = v and true or false
                  Apply()
              end }
        -- Bar Opacity drives BOTH styles: the Modern flat color's alpha or
        -- the EllesmereUI shell's backdrop dim, whichever is active.
        local opacityRow
        opacityRow, h = W:DualRow(parent, y,
            { type = "slider", text = "Bar Opacity", min = 0, max = 100, step = 1,
              tooltip = "The swatch picks the Modern background color.",
              getValue = function()
                  if theme.style == "modern" then
                      local c = theme.modernColor
                      local a = c and c.a
                      if a == nil then a = 0.95 end
                      return floor(a * 100 + 0.5)
                  end
                  local a = theme.euiOpacity
                  if a == nil then a = 1 end
                  return floor(a * 100 + 0.5)
              end,
              setValue = function(v)
                  if theme.style == "modern" then
                      local c = theme.modernColor
                      if not c then
                          c = { r = 0.067, g = 0.067, b = 0.067 }
                          theme.modernColor = c
                      end
                      c.a = v / 100
                  else
                      theme.euiOpacity = v / 100
                  end
                  ns.ApplyTheme(barId)
                  RefreshPreviewTheme()
              end },
            barTexCfg);  y = y - h
        -- The Modern background's Gradient (the parent's gradient swatch),
        -- left of the Modern color swatch it starts from: to its own color at
        -- the Bar Opacity (theme.modernGradientEnabled / modernGradientDir /
        -- modernGradientColor). While it is on the color swatch dims and a
        -- click on it turns the gradient off. Greyed with the EllesmereUI
        -- style, as the color is.
        local function ThemeRepaint()
            ns.ApplyTheme(barId)
            RefreshPreviewTheme()
        end
        local function NotModern() return theme.style ~= "modern" end
        local modernGradient = {
            tooltip = "Gradient", hasAlpha = false,
            disabled = NotModern,
            getValue = function()
                local gc = theme.modernGradientColor
                if gc then return gc.r or 0.20, gc.g or 0.20, gc.b or 0.80, 1 end
                return 0.20, 0.20, 0.80, 1
            end,
            setValue = function(r, g, b2)
                theme.modernGradientColor = { r = r, g = g, b = b2 }
                ThemeRepaint()
            end,
            gradientPicker = EllesmereUI.GradientPickerKeys(function() return theme end,
                "modernGradientEnabled", "modernGradientDir", ThemeRepaint, {
                start = function()
                    local c = theme.modernColor
                    return c and c.r or 0.067, c and c.g or 0.067, c and c.b or 0.067, 1
                end,
                setStart = function(r, g, b2)
                    local c = theme.modernColor
                    if not c then c = { a = 0.95 }; theme.modernColor = c end
                    c.r = r; c.g = g; c.b = b2
                    ThemeRepaint()
                end,
                snapshot = function()
                    return EllesmereUI.KeySnapshot(theme, ThemeRepaint, "modernGradientEnabled",
                        "modernGradientDir", "modernGradientColor", "modernColor")
                end,
            }),
        }
        local modernColorGet = function()
            local c = theme.modernColor
            if not c then return 0.067, 0.067, 0.067 end
            local r = c.r; if r == nil then r = 0.067 end
            local g = c.g; if g == nil then g = 0.067 end
            local b2 = c.b; if b2 == nil then b2 = 0.067 end
            return r, g, b2
        end
        local modernColorSet = function(r, g, b2)
            local c = theme.modernColor
            if not c then c = { a = 0.95 }; theme.modernColor = c end
            c.r = r; c.g = g; c.b = b2
            ns.ApplyTheme(barId)
            RefreshPreviewTheme()
        end
        EllesmereUI.PrebuildSwatchCapture(opacityRow._leftRegion, modernColorGet, modernColorSet)
        if not EllesmereUI._prebuilding then
            -- Inline Modern-background swatch: always present, disabled
            -- (house pattern) while the EllesmereUI style is active. Style
            -- changes HardRefresh, so the state re-evaluates on switch.
            local rgn = opacityRow._leftRegion
            local swatch = EllesmereUI.BuildColorSwatch(
                rgn, opacityRow:GetFrameLevel() + 3,
                modernColorGet,
                modernColorSet,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            EllesmereUI.PanelPP.Point(swatch, "RIGHT", rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            if theme.style ~= "modern" then
                swatch:SetAlpha(0.3)
                local blk = CreateFrame("Frame", nil, swatch)
                blk:SetAllPoints()
                blk:SetFrameLevel(swatch:GetFrameLevel() + 5)
                blk:EnableMouse(true)
                blk:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("the Modern background style"))
                end)
                blk:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            else
                local swAlpha = EllesmereUI.GradientSibling(rgn, swatch, {}, modernGradient, true)
                local function SwAlpha() swatch:SetAlpha(swAlpha()) end
                EllesmereUI.RegisterWidgetRefresh(SwAlpha)
                SwAlpha()
            end
        end
        -- The search finds the gradient, so its list is built outside the prebuild guard.
        EllesmereUI.BuildInlineSwatches(opacityRow._leftRegion, { modernGradient },
            { disabled = NotModern, disabledTooltip = "the Modern background style" })

        -- Full Screen Width/Height | Snap to Screen Edge, then Width +
        -- Height together on the next row. The sizing labels are PURELY a
        -- front-end relabel: cfg.length is always the along-axis extent
        -- and cfg.thickness the cross-axis, unchanged -- the labels flip
        -- with orientation so users read screen terms.
        local lenLabel, fullLabel, thickLabel
        if vertical then
            lenLabel, fullLabel, thickLabel = "Height", "Full Screen Height", "Width"
        else
            lenLabel, fullLabel, thickLabel = "Width", "Full Screen Width", "Height"
        end
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = fullLabel,
              getValue = function() return cfg.lengthMode == "full" end,
              setValue = function(v)
                  if v then cfg.lengthMode = "full" else cfg.lengthMode = "custom" end
                  ns.ApplyBar(barId)
                  if _edbStripRelayout then _edbStripRelayout() end
                  EllesmereUI:RefreshPage()
              end },
            { type = "dropdown", text = "Snap to Screen Edge",
              tooltip = "Moving the bar in unlock mode resets this to None.",
              values = { none = "None", bottom = "Bottom", top = "Top", left = "Left", right = "Right" },
              order = { "none", "bottom", "top", "left", "right" },
              itemDisabled = function(v)
                  if vertical then
                      return v == "bottom" or v == "top"
                  end
                  return v == "left" or v == "right"
              end,
              itemDisabledTooltip = function(v)
                  if v == "bottom" or v == "top" then
                      return "Not available for vertical bars"
                  end
                  return "Not available for horizontal bars"
              end,
              itemRawTooltip = true,
              getValue = function()
                  local v = cfg.snapEdge
                  if v == nil then v = "none" end
                  return v
              end,
              setValue = function(v)
                  cfg.snapEdge = v
                  ns.ApplyBar(barId)
              end });  y = y - h

        -- Width | Height (length + thickness in screen terms)
        _, h = W:DualRow(parent, y,
            { type = "slider", text = lenLabel, min = 100, max = 3000, step = 10,
              disabled = function() return cfg.lengthMode == "full" end,
              disabledTooltip = EllesmereUI.Lf("Disabled while %1$s is enabled.", EllesmereUI.L(fullLabel)),
              rawTooltip = true,
              getValue = function()
                  local v = cfg.length
                  if v == nil then v = 400 end
                  return v
              end,
              setValue = function(v)
                  cfg.length = v
                  ns.ApplyBar(barId)
                  if _edbStripRelayout then _edbStripRelayout() end
              end },
            { type = "slider", text = thickLabel, min = 16, max = 3000, step = 1,
              getValue = function()
                  local v = cfg.thickness
                  if v == nil then v = 30 end
                  return v
              end,
              setValue = function(v)
                  cfg.thickness = v
                  Apply()
              end });  y = y - h

        local scaleRow
        scaleRow, h = W:DualRow(parent, y, scaleCfg, hoverBlocksCfg);  y = y - h

        -- Bar deletion lives in the selector dropdown's inline delete -- no
        -- body row. Visibility moved to the top of the section; rename =
        -- selector inline edit.

        -------------------------------------------------------------------
        --  One section per block
        -------------------------------------------------------------------
        local blocks = cfg.blocks
        if EllesmereUI.IS_FOREVER then
            -- Hidden blocks get no section (see BlockHidden); the rest keep
            -- bar order.
            local shown = {}
            for i = 1, #blocks do
                if not BlockHidden(blocks[i]) then shown[#shown + 1] = blocks[i] end
            end
            blocks = shown
        end
        local blockHoverRegions = {}   -- { id, rgn } Width % control regions
        -- Compare Profiles: a block's rows read as unset in a profile whose bar
        -- lacks it; a block only that profile has counts on the Scale row.
        local function BlockIn(id, blockType)
            local c = ns.GetBar(barId)
            for _, x in ipairs(c and c.blocks or {}) do
                if x.id == id and x.type == blockType then return x end
            end
        end
        local builtBlocks, blockFrom = {}, {}
        if EllesmereUI.CompareItems then
            EllesmereUI.CompareItems(scaleRow._leftRegion, "Blocks", function()
                local c, out = ns.GetBar(barId), {}
                for _, x in ipairs(c and c.blocks or {}) do
                    if builtBlocks[x.id] ~= x.type then
                        out[#out + 1] = { key = x.id, text = TYPE_LABEL[x.type] or x.type, value = true }
                    end
                end
                return out
            end)
        end
        for i = 1, #blocks do
            local b = blocks[i]
            local blockId = b.id
            local s = b.settings
            if not s then s = {}; b.settings = s end
            local blockType = b.type
            builtBlocks[blockId] = blockType
            blockFrom[i] = EllesmereUI.CompareRowMark and EllesmereUI.CompareRowMark(parent) or 0
            if EllesmereUI.CompareRebind then
                EllesmereUI.CompareRebind(function()
                    local x = BlockIn(blockId, blockType)
                    if x then b = x; s = x.settings or s end
                end)
            end
            local isSpacer = b.type == "spacer"
            local typeLabel = TYPE_LABEL[b.type]
            if not typeLabel then typeLabel = b.type end

            local secHdr
            secHdr, h = W:SectionHeader(parent, string.upper(EllesmereUI.L(typeLabel)), y);  y = y - h

            -- Bar-level sizing owns all widths now (Auto Sized / Even Split toggle at
            -- the top of Bar Settings). Auto mode: every block except the single Fill
            -- Remaining block gets a per-side gaps row, and every block gets the fill
            -- designation toggle. Even Split: no per-block sizing rows at all.
            local barMode = ns.BarSizingMode(cfg)
            local isFillBlock = barMode == "auto"
                and ns.EnsureFillBlock(cfg) == blockId
            local sizingRow
            if barMode == "auto" and not isFillBlock then
                local gapLLabel, gapRLabel
                if vertical then
                    gapLLabel, gapRLabel = "Top Gap", "Bottom Gap"
                else
                    gapLLabel, gapRLabel = "Left Gap", "Right Gap"
                end
                sizingRow, h = W:DualRow(parent, y,
                    { type = "slider", text = gapLLabel, min = 0, max = 200, step = 1,
                      getValue = function()
                          local l = ns.ContentGapsOf(b)
                          return l
                      end,
                      setValue = function(v)
                          b.contentGapL = v
                          Apply()
                          if _edbStripRelayout then _edbStripRelayout() end
                      end },
                    { type = "slider", text = gapRLabel, min = 0, max = 200, step = 1,
                      getValue = function()
                          local _, r = ns.ContentGapsOf(b)
                          return r
                      end,
                      setValue = function(v)
                          b.contentGapR = v
                          Apply()
                          if _edbStripRelayout then _edbStripRelayout() end
                      end });  y = y - h
            end
            if barMode == "auto" then
                local fillRow
                fillRow, h = W:DualRow(parent, y,
                    { type = "toggle", text = "Set as 'Fill Remaining Space' Block",
                      tooltip = "Stretches this block to use the leftover space.",
                      disabled = function()
                          return ns.EnsureFillBlock(cfg) == blockId
                      end,
                      disabledTooltip = "This block is already the 'Fill Remaining Space' block. Check another block to move the role.",
                      rawTooltip = true,
                      -- The setter ignores false: undo gives the role back
                      -- through the step's own copy.
                      undoDeep = true, undoAfter = BarAfter,
                      getValue = function()
                          return ns.EnsureFillBlock(cfg) == blockId
                      end,
                      setValue = function(v)
                          if v then
                              ns.SetFillBlock(barId, blockId)
                              HardRefresh()
                          end
                      end,
                      -- Compare Profiles: only another block can take the role
                      cmpNoImport = function(v)
                          return not v and "This block is already the 'Fill Remaining Space' block. Check another block to move the role." or nil
                      end },
                    { type = "toggle", text = "Force Centered",
                      tooltip = "Pins this block to the exact center of the bar.",
                      -- Turning it on takes the role from another block: undo
                      -- gives it back through the step's own copy.
                      undoDeep = true, undoAfter = BarAfter,
                      getValue = function()
                          return cfg.centerBlockId == blockId
                      end,
                      setValue = function(v)
                          if v then
                              ns.SetCenterBlock(barId, blockId)
                          elseif cfg.centerBlockId == blockId then
                              ns.SetCenterBlock(barId, nil)
                          end
                          HardRefresh()
                      end });  y = y - h
                if not sizingRow then sizingRow = fillRow end
            end

            -- The sizing rows drive the hover highlight (auto mode only;
            -- Even Split blocks light up from segment hover alone).
            if sizingRow then
                blockHoverRegions[#blockHoverRegions + 1] = {
                    id = blockId,
                    rgn = sizingRow,
                }
            end

            parent._edbClickTargets["block:" .. blockId] = { section = secHdr, target = sizingRow or secHdr }

            -- Text Align + X/Y offsets (skipped for spacers)
            if not isSpacer then
                local alignValues
                if vertical then
                    alignValues = { LEFT = "Top", CENTER = "Center", RIGHT = "Bottom" }
                else
                    alignValues = { LEFT = "Left", CENTER = "Center", RIGHT = "Right" }
                end
                -- Text Align (X/Y offsets live in the inline cog) | Content
                -- Scale (icons + texts scale together as a group). Micro menu:
                -- alignment is meaningless (the button strip lays itself out), so its
                -- slot hosts an Enable Text toggle instead -- a view over the existing
                -- hideSocialText key (default enabled). The Text Position cog still
                -- moves the counter texts.
                local alignLeftCfg
                if b.type == "micromenu" then
                    alignLeftCfg = { type = "toggle", text = "Enable Text",
                      tooltip = "Shows the online friend and guild counters.",
                      getValue = function() return s.hideSocialText ~= true end,
                      setValue = function(v)
                          s.hideSocialText = not v
                          Apply()
                      end }
                else
                    alignLeftCfg = { type = "dropdown", text = "Text Align",
                      values = alignValues, order = { "LEFT", "CENTER", "RIGHT" },
                      getValue = function()
                          local a = b.align
                          if a == nil then a = "CENTER" end
                          return a
                      end,
                      setValue = function(v)
                          b.align = v
                          -- XP / Rep: a picked alignment also places the bar's
                          -- label (unset keeps the label left, as it always was).
                          if b.type == "xprep" then b.labelAlign = v end
                          Apply()
                      end }
                end
                local alignRow
                alignRow, h = W:DualRow(parent, y,
                    alignLeftCfg,
                    { type = "slider", text = "Content Scale", min = 50, max = 200, step = 5,
                      -- The setter also writes slotScale: undo gives both back.
                      undoDeep = true, undoAfter = function() ns.RestartLayout(barId) end,
                      getValue = function()
                          local v = b.scale
                          if v == nil then v = 100 end
                          return v
                      end,
                      setValue = function(v)
                          -- slotScale = scale: the slot is measured at the scaled
                          -- size (ns.SolveLayout). Only a changed value sets it.
                          if v ~= (b.scale or 100) then
                              b.slotScale = v > 100 and v or nil
                          end
                          b.scale = v
                          Apply()
                      end });  y = y - h
                do
                    -- Text Position cog: offsets the TEXT only (factories
                    -- inject these into every text anchor; icons stay put).
                    EllesmereUI.BuildInlineCog(alignRow._leftRegion, {
                        title = "Text Position",
                        rows = {
                            { type = "slider", label = "X Offset", min = -50, max = 50, step = 1,
                              get = function()
                                  local v = b.textXOff
                                  if v == nil then v = 0 end
                                  return v
                              end,
                              set = function(v)
                                  b.textXOff = v
                                  if ns.ReflowBlocks then ns.ReflowBlocks(barId) end
                              end },
                            { type = "slider", label = "Y Offset", min = -50, max = 50, step = 1,
                              get = function()
                                  local v = b.textYOff
                                  if v == nil then v = 0 end
                                  return v
                              end,
                              set = function(v)
                                  b.textYOff = v
                                  if ns.ReflowBlocks then ns.ReflowBlocks(barId) end
                              end },
                        },
                    })

                    -- Content Position cog (next to Content Scale): offsets
                    -- the WHOLE block content group, text included.
                    EllesmereUI.BuildInlineCog(alignRow._rightRegion, {
                        title = "Content Position",
                        rows = {
                            { type = "slider", label = "X Offset", min = -50, max = 50, step = 1,
                              get = function()
                                  local v = b.xOff
                                  if v == nil then v = 0 end
                                  return v
                              end,
                              set = function(v) b.xOff = v; Apply() end },
                            { type = "slider", label = "Y Offset", min = -50, max = 50, step = 1,
                              get = function()
                                  local v = b.yOff
                                  if v == nil then v = 0 end
                                  return v
                              end,
                              set = function(v) b.yOff = v; Apply() end },
                        },
                    })
                end
            end

            -- Block Background (inline swatch) | Text Color (Custom/Class/
            -- Accent swatches: text tint; icon-bearing blocks tint icons via the
            -- separate Icon Color row below, other icon users -- micro menu, social --
            -- still ride this color). (Hover Highlight is a bar-level setting in BAR
            -- SETTINGS now.) Colors apply during block re-render, so force a full
            -- reflow (a plain apply skips blocks whose width did not change).
            local function ApplyBlockColor()
                if ns.ReflowBlocks then ns.ReflowBlocks(barId) end
            end
            local colorCfg = { type = "multiSwatch", text = "Text Color",
                  swatches = {
                    { tooltip = "Custom Color", hasAlpha = false,
                      getValue = function()
                          local c = b.color
                          if c then return c.r or 1, c.g or 1, c.b or 1 end
                          return 1, 1, 1
                      end,
                      setValue = function(r, g, bl)
                          b.color = { r = r, g = g, b = bl }
                          ApplyBlockColor()
                      end,
                      onClick = function(self)
                          if b.useClassColor or b.useAccentColor then
                              b.useClassColor = nil
                              b.useAccentColor = nil
                              ApplyBlockColor(); EllesmereUI:RefreshPage()
                              return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = function()
                          return (b.useClassColor or b.useAccentColor) and 0.3 or 1
                      end },
                    { tooltip = "Class Colored", hasAlpha = false,
                      getValue = function() return EllesmereUI.PlayerClassRGB(EllesmereUI.GetOwnClassColor) end,
                      setValue = function() end,
                      onClick = function()
                          b.useClassColor = true
                          b.useAccentColor = nil
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function() return b.useClassColor and 1 or 0.3 end },
                    { tooltip = "Accent Color", hasAlpha = false,
                      getValue = function() return ns.GetAccent() end,
                      setValue = function() end,
                      onClick = function()
                          b.useAccentColor = true
                          b.useClassColor = nil
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function() return b.useAccentColor and 1 or 0.3 end },
                  } }
            -- Gold block: 4th "Coin Colored" swatch on Text Color -- white
            -- numbers, coin-tinted g/s/c letters; the forced default (see
            -- the factory's coinForced one-shot). Picking any of the three
            -- standard swatches clears the flag.
            if b.type == "gold" then
                local sw = colorCfg.swatches
                local origCustomClick = sw[1].onClick
                sw[1].onClick = function(self)
                    if b.useCoinColor then
                        b.useCoinColor = nil
                        ApplyBlockColor(); EllesmereUI:RefreshPage()
                        return
                    end
                    origCustomClick(self)
                end
                local origCustomAlpha = sw[1].refreshAlpha
                sw[1].refreshAlpha = function()
                    if b.useCoinColor then return 0.3 end
                    return origCustomAlpha()
                end
                for i = 2, 3 do
                    local origClick = sw[i].onClick
                    sw[i].onClick = function(...)
                        b.useCoinColor = nil
                        return origClick(...)
                    end
                end
                sw[4] = { tooltip = "Coin Colored", hasAlpha = false,
                    -- E2AC7A -- matches DENOMINATIONS' gold letter (user-set).
                    getValue = function() return 0.886, 0.675, 0.478 end,
                    setValue = function() end,
                    onClick = function()
                        b.useCoinColor = true
                        b.useClassColor = nil
                        b.useAccentColor = nil
                        ApplyBlockColor(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function() return b.useCoinColor and 1 or 0.3 end }
            end
            -- Crests block: 4th "Crest Colors" swatch on Text Color -- each
            -- amount tinted with its own tier color. Unlike Gold's coin mode
            -- this is the nothing-stored DEFAULT, resolved by ns.CrestColorMode
            -- rather than a forced write, so Custom has to SEED b.color on its
            -- first click to take the selection (same shape as the Icon Color
            -- row's Custom/Default pair below).
            if b.type == "crests" then
                local sw = colorCfg.swatches
                local origCustomClick = sw[1].onClick
                sw[1].onClick = function(self)
                    if ns.CrestColorMode(b) or b.useClassColor or b.useAccentColor then
                        b.useCrestColor = nil
                        b.useClassColor = nil
                        b.useAccentColor = nil
                        if b.color == nil then b.color = { r = 1, g = 1, b = 1 } end
                        ApplyBlockColor(); EllesmereUI:RefreshPage()
                        return
                    end
                    origCustomClick(self)
                end
                sw[1].refreshAlpha = function()
                    if ns.CrestColorMode(b) or b.useClassColor or b.useAccentColor then
                        return 0.3
                    end
                    return 1
                end
                for i = 2, 3 do
                    local origClick = sw[i].onClick
                    sw[i].onClick = function(...)
                        b.useCrestColor = nil
                        return origClick(...)
                    end
                end
                sw[4] = { tooltip = "Crest Colors", hasAlpha = false,
                    -- Myth gold: the top crest, and the most recognizable of
                    -- the five as a single preview swatch.
                    getValue = function() return 1, 0.82, 0 end,
                    setValue = function() end,
                    onClick = function()
                        b.useCrestColor = true
                        b.useClassColor = nil
                        b.useAccentColor = nil
                        ApplyBlockColor(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function() return ns.CrestColorMode(b) and 1 or 0.3 end }
            end
            -- Optional 4th state-driven swatch on Text Color. Durability gets
            -- the same red->green gradient its icon's Dynamic mode uses; the
            -- location blocks get the zone's PvP ruleset color. NOT the
            -- default in any case: nothing-stored stays custom/white.
            local DYNAMIC_TEXT_BLOCKS = {
                durability = "Dynamic", location = "Reactive", coords = "Reactive",
                -- Item level: the crest color of the upgrade track the gear
                -- sits in (Adventurer green through Myth gold).
                ilvl = "Band",
            }
            if DYNAMIC_TEXT_BLOCKS[b.type] then
                local sw = colorCfg.swatches
                local origCustomClick = sw[1].onClick
                sw[1].onClick = function(self)
                    if b.useDynamicColor then
                        b.useDynamicColor = nil
                        ApplyBlockColor(); EllesmereUI:RefreshPage()
                        return
                    end
                    origCustomClick(self)
                end
                local origCustomAlpha = sw[1].refreshAlpha
                sw[1].refreshAlpha = function()
                    if b.useDynamicColor then return 0.3 end
                    return origCustomAlpha()
                end
                for i = 2, 3 do
                    local origClick = sw[i].onClick
                    sw[i].onClick = function(...)
                        b.useDynamicColor = nil
                        return origClick(...)
                    end
                end
                sw[4] = { tooltip = DYNAMIC_TEXT_BLOCKS[b.type], hasAlpha = false,
                    getValue = function() return ns.BlockTextDynamic(b.type) end,
                    setValue = function() end,
                    onClick = function()
                        b.useDynamicColor = true
                        b.useClassColor = nil
                        b.useAccentColor = nil
                        ApplyBlockColor(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function() return b.useDynamicColor and 1 or 0.3 end }
            end
            local bgRow
            local bgRightCfg
            if isSpacer then bgRightCfg = { type = "label", text = "" } else bgRightCfg = colorCfg end
            bgRow, h = W:DualRow(parent, y,
                { type = "toggle", text = "Block Background",
                  getValue = function() return b.bg ~= nil end,
                  setValue = function(v)
                      if v then
                          if not b.bg then b.bg = { r = 0, g = 0, b = 0, a = 0.5 } end
                      else
                          b.bg = nil
                      end
                      Apply()
                      EllesmereUI:RefreshPage()
                  end },
                bgRightCfg);  y = y - h
            -- The block background's Gradient (the parent's gradient swatch),
            -- left of the color swatch it starts from: to its own color at the
            -- background's opacity (bgGradientEnabled / bgGradientDir /
            -- bgGradientColor on the block). While it is on the color swatch
            -- dims and a click on it turns it off. Greyed while Block
            -- Background is off, as the color is.
            local function BgOff() return b.bg == nil end
            -- Corner Radius cog nearest the toggle (the block's bgCornerRadius,
            -- 0 to 16, unset = square), the color swatches left of it. Built
            -- outside every prebuild guard (the search reads it).
            EllesmereUI.BuildInlineCog(bgRow._leftRegion, {
                title = "Corner Radius", tip = "Corner Radius",
                disabled = BgOff, disabledTooltip = "Enable Block Background",
                rows = { EllesmereUI.AuraRadiusRow(
                    function() return b.bgCornerRadius or 0 end,
                    function(v)
                        Look.BlockRadius(b, v)
                        Apply()
                    end) },
            })
            local blockGradient = {
                tooltip = "Gradient", hasAlpha = false,
                disabled = BgOff,
                getValue = function()
                    local gc = b.bgGradientColor
                    if gc then return gc.r or 0.20, gc.g or 0.20, gc.b or 0.80, 1 end
                    return 0.20, 0.20, 0.80, 1
                end,
                setValue = function(r, g, b2)
                    b.bgGradientColor = { r = r, g = g, b = b2 }
                    Apply()
                end,
                gradientPicker = EllesmereUI.GradientPickerKeys(function() return b end,
                    "bgGradientEnabled", "bgGradientDir", Apply, {
                    startHasAlpha = true,
                    start = function()
                        local c = b.bg
                        if not c then return 0, 0, 0, 0.5 end
                        return c.r or 0, c.g or 0, c.b or 0, c.a or 0.5
                    end,
                    setStart = function(r, g, b2, a)
                        b.bg = { r = r, g = g, b = b2, a = a }
                        Apply()
                    end,
                    snapshot = function()
                        return EllesmereUI.KeySnapshot(b, Apply, "bgGradientEnabled", "bgGradientDir",
                            "bgGradientColor", "bg")
                    end,
                }),
            }
            local bgColorGet = function()
                local c = b.bg
                if not c then return 0, 0, 0, 0.5 end
                local r = c.r; if r == nil then r = 0 end
                local g = c.g; if g == nil then g = 0 end
                local b2 = c.b; if b2 == nil then b2 = 0 end
                local a = c.a; if a == nil then a = 0.5 end
                return r, g, b2, a
            end
            local bgColorSet = function(r, g, b2, a)
                b.bg = { r = r, g = g, b = b2, a = a }
                Apply()
            end
            EllesmereUI.PrebuildSwatchCapture(bgRow._leftRegion, bgColorGet, bgColorSet, true)
            if not EllesmereUI._prebuilding then
                local rgn = bgRow._leftRegion
                local ctrl = rgn._control
                local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                    rgn, bgRow:GetFrameLevel() + 3,
                    bgColorGet,
                    bgColorSet,
                    true, EllesmereUI.INLINE_SWATCH_SIZE)
                EllesmereUI.PanelPP.Point(swatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
                rgn._lastInline = swatch
                local block = CreateFrame("Frame", nil, swatch)
                block:SetAllPoints()
                block:SetFrameLevel(swatch:GetFrameLevel() + 10)
                block:EnableMouse(true)
                block:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("Enable Block Background"))
                end)
                block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                local swAlpha = EllesmereUI.GradientSibling(rgn, swatch, {}, blockGradient, true)
                local function UpdateState()
                    if b.bg then
                        swatch:SetAlpha(swAlpha())
                        block:Hide()
                    else
                        swatch:SetAlpha(0.3)
                        block:Show()
                    end
                end
                EllesmereUI.RegisterWidgetRefresh(function() updateSwatch(); UpdateState() end)
                UpdateState()
            end
            -- The search finds the gradient, so its list is built outside the prebuild guard.
            EllesmereUI.BuildInlineSwatches(bgRow._leftRegion, { blockGradient },
                { disabled = BgOff, disabledTooltip = "Enable Block Background" })

            -- Toggle row for a setting whose default is ON: nil has to read as
            -- true, which the `== true` of MkToggle (further down) cannot
            -- express. Declared here because the icon row below needs it too.
            -- Every Show Icon switch refreshes the page: Icon Style greys by it.
            local function MkToggleOn(label, key, tip)
                return { type = "toggle", text = label, tooltip = tip,
                    getValue = function() return s[key] ~= false end,
                    setValue = function(v)
                        s[key] = v and true or false
                        Apply(); EllesmereUI:RefreshPage()
                    end }
            end

            -- Icon Color (icon-bearing blocks only): the same three swatches
            -- as Text Color plus a "Default" swatch. Nothing stored resolves
            -- to the block's themed default (ns.BlockIconDefault).
            -- Deliberately absent: crests. Its icons are inline |T|t escapes
            -- inside one FontString, which cannot be vertex-tinted (see the
            -- note by ICON_DEFAULTS in Blocks\Shared.lua).
            -- WoW Forever has no Mythic+ teleports, so the travel block builds
            -- no Show M+ Portals toggle there: its Icon Color row is handed to
            -- the type rows instead, where it pairs with Left Click.
            local travelIconCfg
            local ICON_COLOR_BLOCKS = {
                durability = true, gold = true, travel = true, spec = true,
                profession = true, profession2 = true, currency = true,
                greatvault = true, audio = true, location = true, coords = true,
                ilvl = true, bags = true,
                ldb = true, supplies = true, lootmethod = true,
            }
            if ICON_COLOR_BLOCKS[b.type] then
                local function IconFlagsOff()
                    return not b.useIconClassColor and not b.useIconAccentColor
                        and not b.useIconDefaultColor
                end
                local iconColorCfg = { type = "multiSwatch", text = "Icon Color",
                  swatches = {
                    { tooltip = "Custom Color", hasAlpha = false,
                      getValue = function()
                          local c = b.iconColor
                          if c then return c.r or 1, c.g or 1, c.b or 1 end
                          return ns.BlockIconDefault(b.type, s)
                      end,
                      setValue = function(r, g, bl)
                          b.iconColor = { r = r, g = g, b = bl }
                          ApplyBlockColor()
                      end,
                      onClick = function(self)
                          -- Switching from Class/Accent/Default: SEED the custom color
                          -- (from the themed default) so custom actually lights on this
                          -- click -- unlike the Text Color row, flag-less with nothing
                          -- stored means DEFAULT here, so clearing flags alone landed
                          -- the selection on Default until the picker stored a color.
                          -- Second click opens the picker as usual.
                          if not IconFlagsOff() or b.iconColor == nil then
                              b.useIconClassColor = nil
                              b.useIconAccentColor = nil
                              b.useIconDefaultColor = nil
                              if b.iconColor == nil then
                                  local dr, dg2, db2 = ns.BlockIconDefault(b.type, s)
                                  b.iconColor = { r = dr, g = dg2, b = db2 }
                              end
                              ApplyBlockColor(); EllesmereUI:RefreshPage()
                              return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = function()
                          return (IconFlagsOff() and b.iconColor ~= nil) and 1 or 0.3
                      end },
                    { tooltip = "Class Colored", hasAlpha = false,
                      getValue = function() return EllesmereUI.PlayerClassRGB(EllesmereUI.GetOwnClassColor) end,
                      setValue = function() end,
                      onClick = function()
                          b.useIconClassColor = true
                          b.useIconAccentColor = nil
                          b.useIconDefaultColor = nil
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function() return b.useIconClassColor and 1 or 0.3 end },
                    { tooltip = "Accent Color", hasAlpha = false,
                      getValue = function() return ns.GetAccent() end,
                      setValue = function() end,
                      onClick = function()
                          b.useIconAccentColor = true
                          b.useIconClassColor = nil
                          b.useIconDefaultColor = nil
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function() return b.useIconAccentColor and 1 or 0.3 end },
                    { tooltip = "Default", hasAlpha = false,
                      getValue = function() return ns.BlockIconDefault(b.type, s) end,
                      setValue = function() end,
                      onClick = function()
                          -- Mode switch only -- the stored custom color stays
                          -- stashed for the Custom swatch.
                          b.useIconDefaultColor = true
                          b.useIconClassColor = nil
                          b.useIconAccentColor = nil
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function()
                          return (b.useIconDefaultColor
                              or (IconFlagsOff() and b.iconColor == nil)) and 1 or 0.3
                      end },
                  } }
                if b.type == "durability" then
                    -- Durability's default tint is DYNAMIC (red -> green by
                    -- lowest durability); same mode semantics, clearer name.
                    iconColorCfg.swatches[4].tooltip = "Dynamic"
                end
                if b.type == "spec" and s.iconStyle ~= "wow" then
                    -- Spec defaults to CLASS color: no Default swatch; the Class swatch
                    -- reads as selected in the nothing-stored state, and a legacy
                    -- stored Default-mode flag (from when the swatch existed) lights it
                    -- too -- both render class color.
                    iconColorCfg.swatches[4] = nil
                    iconColorCfg.swatches[2].refreshAlpha = function()
                        if b.useIconClassColor or b.useIconDefaultColor then return 1 end
                        return (IconFlagsOff() and b.iconColor == nil) and 1 or 0.3
                    end
                end
                if (b.type == "profession" or b.type == "profession2") and s.iconStyle ~= "wow" then
                    -- Professions default to ACCENT (matches the skill-bar
                    -- fill), so they carry no Default swatch -- and Accent
                    -- reads as selected in the nothing-stored state too.
                    iconColorCfg.swatches[4] = nil
                    iconColorCfg.swatches[3].refreshAlpha = function()
                        if b.useIconAccentColor then return 1 end
                        return (IconFlagsOff() and b.iconColor == nil) and 1 or 0.3
                    end
                end
                -- Gold / travel: a type row rides the Icon Color row's
                -- otherwise-empty right slot instead of trailing alone below.
                local iconRowRight = { type = "label", text = "" }
                if b.type == "travel" and not EllesmereUI.IS_FOREVER then
                    -- Default ON (nil = shown), so this can't use MkToggle's
                    -- `== true` read.
                    iconRowRight = { type = "toggle", text = "Show M+ Portals",
                      tooltip = "Lets you click ready portals in the tooltip to teleport.",
                      getValue = function() return s.clickableTeleports ~= false end,
                      setValue = function(v)
                          s.clickableTeleports = v and true or false
                          Apply()
                      end }
                end
                if b.type == "audio" then
                    -- Default ON (nil = shown), so this can't use MkToggle's
                    -- `== true` read.
                    iconRowRight = { type = "toggle", text = "Show Icon",
                      getValue = function() return s.showIcon ~= false end,
                      setValue = function(v)
                          s.showIcon = v and true or false
                          Apply(); EllesmereUI:RefreshPage()
                      end }
                end
                if b.type == "profession" or b.type == "profession2" then
                    -- Default ON (nil = shown), so this can't use MkToggle's
                    -- `== true` read.
                    iconRowRight = { type = "toggle", text = "Show Icon",
                      getValue = function() return s.showIcon ~= false end,
                      setValue = function(v)
                          s.showIcon = v and true or false
                          Apply(); EllesmereUI:RefreshPage()
                      end }
                end
                if b.type == "spec" then
                    -- Default ON (nil = shown), so this can't use MkToggle's
                    -- `== true` read.
                    iconRowRight = { type = "toggle", text = "Show Icon",
                      getValue = function() return s.showIcon ~= false end,
                      setValue = function(v)
                          s.showIcon = v and true or false
                          Apply(); EllesmereUI:RefreshPage()
                      end }
                end
                if b.type == "supplies" then
                    iconRowRight = MkToggleOn("Show Icon", "showIcon")
                elseif b.type == "location" then
                    iconRowRight = MkToggleOn("Show Icon", "showIcon")
                elseif b.type == "coords" then
                    iconRowRight = MkToggleOn("Show Icon", "showIcon")
                elseif b.type == "bags" then
                    iconRowRight = MkToggleOn("Show Icon", "showIcon")
                elseif b.type == "lootmethod" then
                    iconRowRight = MkToggleOn("Show Icon", "showIcon")
                end
                if b.type == "durability" then
                    iconRowRight = { type = "toggle", text = "Show Icon",
                      getValue = function() return s.showIcon == true end,
                      setValue = function(v)
                          s.showIcon = v and true or false
                          Apply(); EllesmereUI:RefreshPage()
                      end }
                end
                if b.type == "ilvl" then
                    -- The icon is one of four prefix modes, so the choice
                    -- rides the Icon Color row rather than a toggle.
                    iconRowRight = { type = "dropdown", text = "Prefix",
                      tooltip = "Icon shows the character icon, tinted by the swatches.",
                      values = { none = "None", short = "ILVL",
                                 long = "Item Level", icon = "Icon" },
                      order = { "none", "short", "long", "icon" },
                      getValue = function()
                          local p = s.prefix
                          if p == nil then p = "short" end
                          return p
                      end,
                      setValue = function(v) s.prefix = v; Apply() end }
                end
                if b.type == "gold" then
                    iconRowRight = { type = "toggle", text = "Show Silver and Copper",
                      getValue = function() return s.showSmall == true end,
                      setValue = function(v)
                          s.showSmall = v and true or false
                          Apply()
                      end }
                end
                if b.type == "travel" and EllesmereUI.IS_FOREVER then
                    travelIconCfg = iconColorCfg
                else
                    _, h = W:DualRow(parent, y,
                        iconColorCfg, iconRowRight);  y = y - h
                end
            end

            -- Type-specific rows (sequential DualRow fill; odd tail gets a
            -- blank label in the remaining slot)
            local function MkToggle(label, key, tip)
                return { type = "toggle", text = label, tooltip = tip,
                    getValue = function() return s[key] == true end,
                    setValue = function(v)
                        s[key] = v and true or false
                        Apply(); EllesmereUI:RefreshPage()
                    end }
            end

            local typeRows = {}
            -- Travel: its three click dropdowns, set by the row loop below.
            local travelClickDD
            if b.type == "audio" then
                typeRows = {
                    { type = "dropdown", text = "Audio Channel",
                      values = { master = "Master", sfx = "Sound Effects",
                                 music = "Music", ambience = "Ambience",
                                 dialog = "Dialog" },
                      order = { "master", "sfx", "music", "ambience", "dialog" },
                      getValue = function() return s.channel or "master" end,
                      setValue = function(v)
                          s.channel = v
                          Apply()
                      end },
                }
            elseif b.type == "clock" then
                -- The two time toggles show the EFFECTIVE mode: untouched,
                -- the clock follows the game's Time Manager CVars (same as
                -- the minimap clock); toggling stores a per-block override.
                typeRows = {
                    { type = "toggle", text = "Local Time",
                      getValue = function()
                          if s.localTime == nil then
                              return GetCVar("timeMgrUseLocalTime") == "1"
                          end
                          return s.localTime == true
                      end,
                      setValue = function(v)
                          s.localTime = v and true or false
                          Apply()
                      end },
                    { type = "toggle", text = "24 Hour Clock",
                      getValue = function()
                          if s.twentyFour == nil then
                              return GetCVar("timeMgrUseMilitaryTime") == "1"
                          end
                          return s.twentyFour == true
                      end,
                      setValue = function(v)
                          s.twentyFour = v and true or false
                          Apply()
                      end },
                    MkToggle("Mail Alert", "showMail"),
                    MkToggle("Resting Icon", "showResting"),
                }
            elseif b.type == "combat" then
                typeRows = {
                    MkToggle("Show Only In Combat", "onlyInCombat"),
                }
            elseif b.type == "ms" then
                typeRows = {
                    { type = "dropdown", text = "Latency",
                      values = { home = "Home", world = "World", both = "Both" },
                      order = { "home", "world", "both" },
                      getValue = function() return ns.LatencyMode(s) end,
                      setValue = function(v) s.latencyMode = v; Apply() end },
                    -- Not MkToggle: the inline icon-color swatches below key
                    -- their disabled state off this toggle, so it has to
                    -- rebuild the page (house pattern for inline controls).
                    { type = "toggle", text = "Show Icon",
                      getValue = function() return s.showIcon == true end,
                      setValue = function(v)
                          s.showIcon = v and true or false
                          Apply(); EllesmereUI:RefreshPage()
                      end },
                }
            elseif b.type == "location" then
                -- Width only reaches the layout when the solver actually reads
                -- this block's measured extent. Even Split hands every block an
                -- equal share, and the Fill Remaining block gets the leftover:
                -- in both the setting would silently do nothing, so say so rather than
                -- shipping a control that lies. EnsureFillBlock, not the raw
                -- cfg.fillBlockId: an unset or stale id heals to the last block, and
                -- reading the field directly would leave the control enabled on a block
                -- that IS the fill -- the very case this guards.
                local function WidthInert()
                    if ns.BarSizingMode(cfg) ~= "auto" then return true end
                    return ns.EnsureFillBlock(cfg) == blockId
                end
                local INERT_TIP = "This bar sizes its blocks itself, so the width is not this block's to choose."
                typeRows = {
                    { type = "dropdown", text = "Width",
                      tooltip = "Manual keeps a fixed width and clips longer names.",
                      values = { auto = "Automatic", manual = "Manual" },
                      order = { "auto", "manual" },
                      disabled = WidthInert,
                      disabledTooltip = INERT_TIP, rawTooltip = true,
                      getValue = function() return ns.LocationWidthMode(s) end,
                      setValue = function(v)
                          s.widthMode = v
                          -- Every switch to Manual re-arms the pulse, whether
                          -- the block is new or was already configured: the
                          -- slider is the control that just took over, so it
                          -- has to announce itself each time.
                          _edbWidthPulse[b] = (v == "manual") or nil
                          Apply()
                          -- The slider's disabled state keys off this value.
                          EllesmereUI:RefreshPage()
                          -- Deferred so the REBUILT row is the one that lights
                          -- up, not the one this handler is running on.
                          if v == "manual" then
                              C_Timer.After(0, function()
                                  if _edbNavigateFn then
                                      _edbNavigateFn("block:" .. blockId .. ":maxwidth")
                                  end
                              end)
                          end
                      end },
                    { type = "slider", pixel = true, text = "Max Width", min = 60, max = 400, step = 5,
                      disabled = function()
                          if WidthInert() then return true end
                          return ns.LocationWidthMode(s) ~= "manual"
                      end,
                      -- Two reasons to be disabled, two different sentences:
                      -- a fixed "Manual width is required." would be plainly
                      -- wrong on an Even Split bar.
                      disabledTooltip = function()
                          if WidthInert() then return INERT_TIP end
                          return "Manual width is required."
                      end,
                      rawTooltip = true,
                      getValue = function()
                          local v = s.maxWidth
                          if v == nil then v = ns.LOC_MAX_WIDTH_DEFAULT end
                          return v
                      end,
                      setValue = function(v)
                          s.maxWidth = v
                          -- Touched: the pulse has done its job.
                          _edbWidthPulse[b] = nil
                          Apply()
                      end },
                    MkToggleOn("Zone and Subzone", "showSubZone"),
                }
            elseif b.type == "coords" then
                typeRows = {
                    { type = "dropdown", text = "Decimals",
                      values = { [0] = "None", [1] = "One", [2] = "Two" },
                      order = { 0, 1, 2 },
                      getValue = function()
                          local p = s.precision
                          if p == nil then p = 0 end
                          return p
                      end,
                      setValue = function(v) s.precision = v; Apply() end },
                    MkToggleOn("Hide in Instance", "hideInInstance",
                        "Coordinates are unavailable in instances."),
                }
            elseif b.type == "gold" then
                typeRows = {
                    MkToggle("Show Icon", "showIcons"),
                    MkToggle("Show Bag Space", "showBagSpace"),
                    -- Off (default) = the letter suffixes; on = coin textures.
                    -- Independent of Coin Colored, which tints those letters.
                    MkToggle("Coin Icons", "coinIcons"),
                    -- Rides the slot next to Coin Icons; the checklist
                    -- dropdown swaps in after the loop (goldTipRow capture).
                    { type = "dropdown", text = "Show Tooltip Data",
                      values = { __placeholder = "..." }, order = { "__placeholder" },
                      getValue = function() return "__placeholder" end,
                      setValue = function() end },
                    MkToggle("Abbreviate Amount", "abbreviate"),
                    -- Account-wide switch shared with the Bags options (noCapture: Spec
                    -- Overrides never capture an account setting).
                    { type = "toggle", text = "Gold Tracking and History", noCapture = true,
                      tooltip = "Shows every character's gold on hover.",
                      getValue = function() return EllesmereUI.GetGoldLedger().IsTracking() end,
                      -- The refresh: the Factions row of WoW Forever greys by it.
                      setValue = function(v) EllesmereUI.GetGoldLedger().SetTracking(v); EllesmereUI:RefreshPage() end },
                }
                -- WoW Forever: which characters the gold tooltip lists, the ledger's account-wide
                -- choice shared with Gold Tracking and History in the bags' panel (noCapture, as above).
                if EllesmereUI.IS_FOREVER then
                    typeRows[#typeRows + 1] = { type = "dropdown", text = "Factions", noCapture = true,
                        values = { faction = "My Faction", all = "All Factions" },
                        order = { "faction", "all" },
                        disabled = function() return not EllesmereUI.GetGoldLedger().IsTracking() end,
                        disabledTooltip = "Gold Tracking and History",
                        getValue = function() return EllesmereUI.GetGoldLedger().FactionMode() end,
                        setValue = function(v) EllesmereUI.GetGoldLedger().SetFactionMode(v) end }
                end
                -- Force English Units: only where the effective locale actually
                -- has its own abbreviation algorithm (currently the CJK wan/yi
                -- grouping tables in EllesmereUI_NumberFormat.lua); every other
                -- locale already gets K/M/B, so the toggle would be a no-op.
                -- Mirrors the Damage Meters options row (EUI_DamageMeters_Options.lua).
                if EllesmereUI.LocaleHasNumberAbbreviation() then
                    typeRows[#typeRows + 1] = MkToggle("Force English Units (K/M/B)", "forceEnglishUnits")
                end
            elseif b.type == "profession" or b.type == "profession2" then
                typeRows = {
                    { type = "dropdown", text = "Text Display",
                      values = { name = "Name and Bar", values = "Values" },
                      order = { "name", "values" },
                      getValue = function() return s.textDisplay or "name" end,
                      setValue = function(v) s.textDisplay = v; Apply() end },
                }
            elseif b.type == "xprep" then
                typeRows = {
                    { type = "dropdown", text = "Text Display",
                      values = { off = "Off", values = "Values", percentage = "Percentage" },
                      order = { "off", "values", "percentage" },
                      getValue = function() return ns.GetXPRepTextDisplay(s) end,
                      setValue = function(v) s.textDisplay = v; Apply() end },
                    { type = "dropdown", text = "Text Format",
                      values = { context = "With Level / Faction", plain = "Value Only" },
                      order = { "context", "plain" },
                      getValue = function() return s.textFormat or "context" end,
                      setValue = function(v) s.textFormat = v; Apply() end,
                      disabled = function() return ns.GetXPRepTextDisplay(s) == "off" end },
                    { type = "dropdown", text = "Mode",
                      tooltip = "Automatic shows XP while leveling and reputation at max level.",
                      values = { auto = "Automatic", xp = "Experience", rep = "Reputation" },
                      order = { "auto", "xp", "rep" },
                      getValue = function()
                          local m = s.mode
                          if m == nil then m = "auto" end
                          return m
                      end,
                      setValue = function(v) s.mode = v; Apply() end },
                }
            elseif b.type == "spec" then
                typeRows = {
                    MkToggle("Show Loadout Name", "showLoadout"),
                    MkToggle("Uppercase Text", "useUppercase"),
                }
            elseif b.type == "travel" then
                local function ChoiceOf(btn) return ns.TravelClickChoice(s, btn) end
                -- Houses arrive asynchronously: the page refresh lists them (the refill below).
                ns.TravelRequestHouseList(function()
                    if EllesmereUI:GetActiveModule() == "EllesmereUIDataBars" then EllesmereUI:RefreshPage() end
                end)
                -- Fills values / order in place: a built dropdown keeps reading these tables.
                local function BuildClickValues(btn, values, order)
                    wipe(values); wipe(order)
                    if btn == 3 then values.none = "None"; order[1] = "none" end
                    values.random = "Random Hearthstone"; order[#order + 1] = "random"
                    local cur = ChoiceOf(btn)
                    -- A saved house missing from the list (not loaded yet, or sold) stays listed as "Home".
                    local houses = ns.TravelHouseChoices()
                    local curIsHouse = type(cur) == "string" and cur:find("house:", 1, true) == 1
                    if #houses > 0 or curIsHouse then
                        order[#order + 1] = "---house"
                        for _, house in ipairs(houses) do
                            values[house.key] = house.name
                            order[#order + 1] = house.key
                        end
                        if curIsHouse and not values[cur] then
                            values[cur] = "Home"
                            order[#order + 1] = cur
                        end
                    end
                    local curPlaced = type(cur) ~= "number"
                    local groups = {
                        { key = "---travel", ids = ns.TravelExtraIDs, usable = ns.TravelExtraUsable },
                        { key = "---hearth", ids = ns.TravelHearthstoneIDs, usable = ns.TravelIsUsable },
                    }
                    for gi, g in ipairs(groups) do
                        local list, curInGroup = {}, false
                        if g.ids and g.usable then
                            for _, id in ipairs(g.ids) do
                                if id == cur then curInGroup = true end
                                if g.usable(id) and id ~= cur then list[#list + 1] = id end
                            end
                        end
                        -- Keep the current pick listed even if it went unowned,
                        -- so the dropdown shows its label instead of a blank.
                        if not curPlaced and (curInGroup or gi == #groups) then
                            list[#list + 1] = cur
                            curPlaced = true
                        end
                        if #list > 0 then
                            local names = {}
                            for _, id in ipairs(list) do
                                names[id] = ns.TravelEntryName(id) or ("Item " .. id)
                            end
                            table.sort(list, function(a, z) return names[a] < names[z] end)
                            order[#order + 1] = g.key
                            for _, id in ipairs(list) do
                                values[id] = names[id]
                                order[#order + 1] = id
                            end
                        end
                    end
                    return values, order
                end
                local CLICK_LABELS = { "Left Click", "Right Click", "Middle Click" }
                local CLICK_KEYS = { "hsChoice", "hsChoiceRight", "hsChoiceMiddle" }
                local TEXT_LABELS = { "Left Click Text", "Right Click Text", "Middle Click Text" }
                local TEXT_KEYS = { "textLeft", "textRight", "textMiddle" }
                local TEXT_VALUES = { location = "Destination", smart = "Cooldown Else Destination",
                                      both = "Destination and Cooldown", cooldown = "Cooldown Only", none = "None" }
                local TEXT_ORDER = { "location", "smart", "both", "cooldown", "none" }
                typeRows = {}
                local clickVals, clickOrd = {}, {}
                for btn = 1, 3 do
                    local vals, ord = BuildClickValues(btn, {}, {})
                    clickVals[btn], clickOrd[btn] = vals, ord
                    typeRows[#typeRows + 1] = { type = "dropdown", text = CLICK_LABELS[btn],
                      values = vals, order = ord,
                      getValue = function() return ChoiceOf(btn) end,
                      setValue = function(v)
                          s[CLICK_KEYS[btn]] = v
                          -- Mirrored for old readers/exports of the legacy boolean.
                          if btn == 1 then s.randomizeHs = (v == "random") end
                          Apply(); EllesmereUI:RefreshPage()
                      end }
                    typeRows[#typeRows + 1] = { type = "dropdown", text = TEXT_LABELS[btn],
                      values = TEXT_VALUES, order = TEXT_ORDER,
                      getValue = function() return ns.TravelClickTextMode(s, btn) end,
                      setValue = function(v) s[TEXT_KEYS[btn]] = v; Apply() end,
                      disabled = function() return ChoiceOf(btn) == "none" end,
                      disabledTooltip = "Set this click to something other than None.",
                      rawTooltip = true }
                end
                -- Last, so each click keeps its choice and text on one row.
                if travelIconCfg then typeRows[#typeRows + 1] = travelIconCfg end
                typeRows[#typeRows + 1] = MkToggle("Show Other Characters", "altHearths",
                    "Other characters appear after logging in once with this on.")
                -- A house list that arrived after the build: refill the three menus in place.
                if not EllesmereUI._prebuilding then
                    travelClickDD = {}
                    local clickDD, listGen = travelClickDD, ns.TravelHouseListGen()
                    EllesmereUI.RegisterWidgetRefresh(function()
                        local gen = ns.TravelHouseListGen()
                        if gen == listGen then return end
                        listGen = gen
                        for btn = 1, 3 do
                            BuildClickValues(btn, clickVals[btn], clickOrd[btn])
                            local dd = clickDD[btn]
                            if dd and dd._invalidateMenu then dd._invalidateMenu() end
                        end
                    end)
                end
            elseif b.type == "micromenu" then
                -- Align Content returns here as a type row (its shared-row
                -- slot hosts the Enable Text toggle instead): anchors the
                -- whole icon strip within the block's slot via b.align.
                local mmAlignValues
                if vertical then
                    mmAlignValues = { LEFT = "Top", CENTER = "Center", RIGHT = "Bottom" }
                else
                    mmAlignValues = { LEFT = "Left", CENTER = "Center", RIGHT = "Right" }
                end
                typeRows = {
                    { type = "dropdown", text = "Align Content",
                      values = mmAlignValues, order = { "LEFT", "CENTER", "RIGHT" },
                      getValue = function()
                          local a = b.align
                          if a == nil then a = "CENTER" end
                          return a
                      end,
                      setValue = function(v) b.align = v; Apply() end },
                    MkToggle("Hide Blizzard Micro Menu", "disableBlizzardMicroMenu", "Hides Blizzard's micro menu while any bar has this on."),
                    { type = "slider", pixel = true, text = "Menu Spacing", min = 0, max = 16, step = 1,
                      getValue = function()
                          local v = s.mainMenuSpacing
                          if v == nil then v = 4 end
                          return v
                      end,
                      setValue = function(v) s.mainMenuSpacing = v; Apply() end },
                    { type = "slider", pixel = true, text = "Icon Spacing", min = 0, max = 16, step = 1,
                      getValue = function()
                          local v = s.iconSpacing
                          if v == nil then v = 2 end
                          return v
                      end,
                      setValue = function(v) s.iconSpacing = v; Apply() end },
                    -- Individual button toggles live in the "Menu Elements"
                    -- checklist dropdown appended after the shared row loop.
                }
            elseif b.type == "supplies" then
                typeRows = {
                    { type = "dropdown", text = "Visible Items",
                      values = { __placeholder = "..." }, order = { "__placeholder" },
                      getValue = function() return "__placeholder" end,
                      setValue = function() end },
                    MkToggle("Show Label", "showLabel"),
                }
            elseif b.type == "currency" then
                local cValues, cOrder = ns.BuildCurrencyList()
                cValues._noLoc = true
                cValues._menuOpts = { searchable = true, itemHeight = 26 }
                cValues[0] = L("Select a currency")
                table.insert(cOrder, 1, 0)
                typeRows = {
                    { type = "dropdown", text = "Currency",
                      values = cValues, order = cOrder,
                      getValue = function()
                          local id = s.currencyId
                          if id == nil then id = 0 end
                          return id
                      end,
                      setValue = function(v)
                          if v == 0 then s.currencyId = nil else s.currencyId = v end
                          Apply()
                      end },
                    MkToggle("Show Icon", "showIcon"),
                    MkToggleOn("Show Description", "showDescription", "Turn off for a compact tooltip."),
                }
            elseif b.type == "crests" then
                typeRows = {
                    -- Placeholder: the checklist dropdown swaps into this slot
                    -- after the row loop (crestListRow capture), same idiom as
                    -- the gold tooltip checklist.
                    { type = "dropdown", text = "Crests Shown",
                      values = { __placeholder = "..." }, order = { "__placeholder" },
                      getValue = function() return "__placeholder" end,
                      setValue = function() end },
                    { type = "dropdown", text = "Separator",
                      values = { slash = "Slash", line = "Line",
                                 dash = "Dash", space = "Space" },
                      order = { "slash", "line", "dash", "space" },
                      getValue = function()
                          local v = s.separator
                          if v == nil then v = "slash" end
                          return v
                      end,
                      setValue = function(v) s.separator = v; Apply() end },
                    MkToggleOn("Show Icons", "showIcons"),
                    -- Not an addition but a SWAP: the leading number stops
                    -- being the spendable amount and becomes the season total.
                    -- The tooltip always shows both, so it stays the reference.
                    MkToggle("Show Season Progress", "showSeasonProgress", "Shows crests earned this season, out of the cap, instead of the spendable amount."),
                    MkToggle("Hide Empty Crests", "hideEmpty"),
                    { type = "dropdown", text = "Order",
                      values = { asc = "Lowest First", desc = "Highest First" },
                      order = { "asc", "desc" },
                      getValue = function()
                          if s.reverse == true then return "desc" end
                          return "asc"
                      end,
                      setValue = function(v)
                          s.reverse = (v == "desc")
                          Apply()
                      end },
                }
            elseif b.type == "bags" then
                -- Show Icon rides the Icon Color row's right slot above.
                typeRows = {
                    { type = "dropdown", text = "Display",
                      values = { free = "Free", used = "Used",
                                 freeTotal = "Free / Total", usedTotal = "Used / Total" },
                      order = { "free", "used", "freeTotal", "usedTotal" },
                      getValue = function() return s.value or "free" end,
                      setValue = function(v) s.value = v; Apply() end },
                    MkToggle("Include Reagent Bag", "reagent"),
                    -- Inline color swatch built after the row loop (bagsLowRow).
                    { type = "slider", text = "Low Space Warning", min = 0, max = 50, step = 1,
                      tooltip = "Colors the count below this many free slots. 0 turns it off.",
                      getValue = function() return s.lowThreshold or 0 end,
                      setValue = function(v)
                          local wasOn = (s.lowThreshold or 0) > 0
                          s.lowThreshold = v
                          Apply()
                          -- Swatch enable state flips only when crossing zero.
                          if wasOn ~= (v > 0) then EllesmereUI:RefreshPage() end
                      end },
                }
            elseif b.type == "mplussummary" then
                typeRows = {
                    MkToggle("Hide When Empty", "hideWhenEmpty"),
                }
            elseif b.type == "timeplayed" then
                typeRows = {
                    MkToggle("Always Show Total", "alwaysTotal",
                        "Shows total time played, not time at this level."),
                }
            elseif b.type == "lootmethod" then
                typeRows = {
                    MkToggle("Hide When Solo", "hideSolo", "Hides the block while you are not in a group."),
                }
            elseif b.type == "ilvl" then
                -- Prefix rides the Icon Color row's right slot above.
                typeRows = {
                    { type = "dropdown", text = "Item Level",
                      tooltip = "Total also counts upgrades in your bags.",
                      values = { equipped = "Equipped", total = "Total", both = "Both" },
                      order = { "equipped", "total", "both" },
                      getValue = function()
                          local v = s.value
                          if v == nil then v = "equipped" end
                          return v
                      end,
                      setValue = function(v) s.value = v; Apply() end },
                    { type = "dropdown", text = "Decimals",
                      values = { [0] = "None", [1] = "One", [2] = "Two" },
                      order = { 0, 1, 2 },
                      getValue = function()
                          local p = s.precision
                          if p == nil then p = 0 end
                          return p
                      end,
                      setValue = function(v) s.precision = v; Apply() end },
                }
            elseif b.type == "dualspec" then
                -- The player's own names for the two spec groups. Empty shows
                -- the group's leading talent tree.
                local function NameInput(label, key, tip)
                    return { type = "input", text = label, inputStyle = "popup",
                        inputWidth = 140, placeholder = "Talent tree name", tooltip = tip,
                        getValue = function() return s[key] or "" end,
                        setValue = function(text)
                            text = strtrim(text or "")
                            if text == "" then s[key] = nil else s[key] = EllesmereUI.Utf8Prefix(text, 32) end
                            Apply()
                        end }
                end
                typeRows = {
                    NameInput("Primary Name", "primaryLabel",
                        "Shift + Left Click activates these talents. Empty uses the top tree's name."),
                    NameInput("Secondary Name", "secondaryLabel",
                        "Shift + Right Click activates these talents. Empty uses the top tree's name."),
                    MkToggleOn("Show Icon", "showIcon"),
                }
            elseif b.type == "role" then
                typeRows = {
                    MkToggleOn("Show Icon", "showIcon"),
                    MkToggle("Hide When Solo", "hideSolo", "Hides the block while you are not in a group."),
                }
            elseif b.type == "ldb" then
                -- Rebuilt on every page draw, never cached: plugins register on
                -- their own schedule and some only appear once their addon has
                -- finished loading.
                local lValues, lOrder = ns.BuildLDBList()
                lValues._noLoc = true
                lValues._menuOpts = { searchable = true, itemHeight = 26 }
                lValues[""] = L("Select a plugin")
                table.insert(lOrder, 1, "")
                -- A source whose addon is not loaded this session still has to
                -- read as the current pick: an empty-looking dropdown invites a
                -- change the player never meant to make, and the block itself is
                -- only collapsed, not unconfigured.
                if s.source and not lValues[s.source] then
                    lValues[s.source] = s.source .. " |cff808080(" .. L("not loaded") .. ")|r"
                    lOrder[#lOrder + 1] = s.source
                end
                typeRows = {
                    { type = "dropdown", text = "Plugin",
                      tooltip = "One plugin per block; add another block for a second.",
                      values = lValues, order = lOrder,
                      getValue = function() return s.source or "" end,
                      setValue = function(v)
                          if v == "" then s.source = nil else s.source = v end
                          Apply()
                      end },
                    MkToggleOn("Show Icon", "showIcon"),
                    MkToggleOn("Show Text", "showText",
                        "Off leaves an icon-only block."),
                    MkToggle("Show Label", "showLabel", "Adds the plugin's name before its text."),
                    -- Default ON: broker text arrives carrying the plugin's color
                    -- codes, which would otherwise silently beat the Text Color
                    -- row above and the accent hover.
                    MkToggleOn("Strip Colors", "stripColors",
                        "Lets this block's Text Color override the plugin's own colors."),
                    { type = "slider", pixel = true, text = "Max Width", min = 0, max = 400, step = 5,
                      tooltip = "Clips longer text to this width. 0 fits the text.",
                      getValue = function() return s.maxWidth or 0 end,
                      setValue = function(v)
                          if v == 0 then s.maxWidth = nil else s.maxWidth = v end
                          Apply()
                      end },
                }
            end

            local msIconRow
            local goldTipRow
            local crestListRow
            local bagsLowRow
            -- Icon Style: a plain dropdown, as on the Damage Meters page. It
            -- fills the next free type-row slot; micromenu puts it beside
            -- Menu Elements instead. The page refresh re-evaluates the
            -- style-dependent swatches.
            local iconStyleCfg
            if ns.BlockHasIconStyle(b.type) then
                iconStyleCfg = { type = "dropdown", text = "Icon Style",
                    values = { custom = "Custom", wow = "Blizzard" },
                    order = { "custom", "wow" },
                    -- Item Level shows its icon only as the "Icon" prefix.
                    disabled = function()
                        if b.type == "ilvl" then return s.prefix ~= "icon" end
                        if b.type == "gold" then return s.showIcons == false end
                        return s.showIcon == false
                    end,
                    disabledTooltip = b.type == "ilvl" and "Prefix: Icon" or "Show Icon",
                    getValue = function() return s.iconStyle or "custom" end,
                    setValue = function(v)
                        s.iconStyle = v
                        Apply()
                        -- Rebuild: the icon color swatches depend on the style.
                        EllesmereUI:RefreshPage(true)
                    end }
                if b.type ~= "micromenu" then typeRows[#typeRows + 1] = iconStyleCfg end
            end
            if b.type == "durability" then
                typeRows[#typeRows + 1] = MkToggle("Show Repair Cost", "showRepairCost",
                    "Shows the estimated cost to repair your equipped gear in the Durability tooltip.")
            end
            -- Travel, last so the block's own rows keep their pairs: Prioritize Favorite Hearthstones, the
            -- parent's account-wide switch (EllesmereUI.FavoriteHearthPool; also the Minimap's M+ Portals cog
            -- on retail, the only control on WoW Forever). noCapture: Spec Overrides never capture an account
            -- setting. Every random pick reads it live, so nothing is applied.
            if b.type == "travel" then
                typeRows[#typeRows + 1] = { type = "toggle", text = "Prioritize Favorite Hearthstones", noCapture = true,
                    tooltip = "Random hearthstone picks use your Toy Box favorites.",
                    getValue = function() return EllesmereUIDB and EllesmereUIDB.prioritizeFavoriteHearthstones or false end,
                    setValue = function(v)
                        if not EllesmereUIDB then return end
                        EllesmereUIDB.prioritizeFavoriteHearthstones = v or nil
                    end }
            end
            for k = 1, #typeRows, 2 do
                local rightCfg = typeRows[k + 1]
                if not rightCfg then rightCfg = { type = "label", text = "" } end
                row, h = W:DualRow(parent, y, typeRows[k], rightCfg);  y = y - h
                -- Travel: the first three rows hold the click dropdowns on their left.
                if travelClickDD and k <= 5 then travelClickDD[(k + 1) / 2] = row._leftRegion._control end
                -- Compare Profiles reads the boxes, frameless pass included.
                local function ItemShown(key) return ns.ClassResourceShown(s, key) end
                if b.type == "supplies" and k == 1 then
                    EllesmereUI.CompareCheckItems(row._leftRegion, "Visible Items", ns.ClassResourceChoices, ItemShown)
                end
                if b.type == "supplies" and k == 1 and not EllesmereUI._prebuilding then
                    local region = row._leftRegion
                    if region._control then region._control:Hide() end
                    local dropdown, refresh = EllesmereUI.BuildVisOptsCBDropdown(
                        region, 210, region:GetFrameLevel() + 2, ns.ClassResourceChoices,
                        ItemShown,
                        function(key, value)
                            s.hiddenItems = s.hiddenItems or {}
                            s.hiddenItems[key] = not value
                            Apply()
                        end, nil, 10, true, nil, nil, { undo = true })
                    EllesmereUI.PanelPP.Point(dropdown, "RIGHT", region, "RIGHT", -20, 0)
                    region._control = dropdown
                    region._lastInline = nil
                    if refresh then EllesmereUI.RegisterWidgetRefresh(refresh) end
                    parent._edbClickTargets["block:" .. blockId .. ":resources"] =
                        { section = secHdr, target = row, slotSide = "left" }
                end
                -- Latency: the Show Icon toggle rides this row's right slot and
                -- carries the inline icon-color swatches built after the loop.
                if b.type == "ms" and k == 1 then msIconRow = row end
                -- Gold: Show Tooltip Data rides the Coin Icons row's right slot.
                if b.type == "gold" and k == 3 then goldTipRow = row end
                -- Crests: the Crests Shown checklist heads the type rows, so
                -- its placeholder is this row's LEFT slot.
                if b.type == "crests" and k == 1 then crestListRow = row end
                -- Bags: Low Space Warning heads the second row (left slot).
                if b.type == "bags" and k == 3 then bagsLowRow = row end
                -- Deep-link target for an unconfigured currency block: clicking
                -- its "Select a currency" placeholder on the live bar lands on
                -- the picker itself, not just the section (ns.OpenBlockSettings).
                -- k == 1 IS the Currency dropdown: it heads the currency
                -- typeRows built above. Prepend a row there and retarget here.
                if b.type == "currency" and k == 1 then
                    parent._edbClickTargets["block:" .. blockId .. ":currency"] =
                        { section = secHdr, target = row, slotSide = "left",
                          -- Pulse until the player actually picks one.
                          holdWhile = function() return s.currencyId == nil end }
                end
                -- Same contract for the location block's Max Width: switching
                -- Width to Manual hands the decision to a slider the player has
                -- never touched, so point at it and hold the pulse until they
                -- do. k == 1 is the Width dropdown; the slider rides its right
                -- slot. Released by the first drag (maxWidth stops being nil).
                -- Same contract for a broker block with no plugin picked:
                -- clicking its placeholder on the live bar lands on the picker,
                -- which pulses until it is filled in.
                if b.type == "ldb" and k == 1 then
                    parent._edbClickTargets["block:" .. blockId .. ":ldb"] =
                        { section = secHdr, target = row, slotSide = "left",
                          holdWhile = function() return s.source == nil end }
                end
                if b.type == "location" and k == 1 then
                    parent._edbClickTargets["block:" .. blockId .. ":maxwidth"] =
                        { section = secHdr, target = row, slotSide = "right",
                          holdWhile = function() return _edbWidthPulse[b] == true end }
                end
            end

            -- Latency icon color: the same Custom / Class / Accent trio as the
            -- Text Color row above, inline on Show Icon instead of a row of its
            -- own (the block has one icon set, not a second colorable element).
            -- Stores on the shared per-block icon keys that IconColorOf already
            -- reads, so nothing stored = Custom white, matching the block's
            -- untinted default -- no migration and no new default key.
            if msIconRow and (EllesmereUI._comparePrebuild or not EllesmereUI._prebuilding) then
                local function IconOn() return s.showIcon == true end
                local function FlagsOff()
                    return not b.useIconClassColor and not b.useIconAccentColor
                        and not b.useIconDefaultColor
                end
                local function ClearFlags()
                    b.useIconClassColor = nil
                    b.useIconAccentColor = nil
                    b.useIconDefaultColor = nil
                end

                -- Custom | Class | Accent left-to-right, like Text Color.
                -- While Show Icon is off the icons are not drawn, so their
                -- color is not editable: every swatch blocks.
                EllesmereUI.BuildInlineSwatches(msIconRow._rightRegion, {
                    { tooltip = "Custom Color", hasAlpha = false,
                      getValue = function()
                          local c = b.iconColor
                          if c then return c.r or 1, c.g or 1, c.b or 1, 1 end
                          return 1, 1, 1, 1
                      end,
                      setValue = function(r, g, bl)
                          b.iconColor = { r = r, g = g, b = bl }
                          ApplyBlockColor()
                      end,
                      -- House multiSwatch convention: a click on an inactive
                      -- custom swatch only selects custom; the picker opens on
                      -- the second click, once custom is already active.
                      onClick = function(self)
                          if not FlagsOff() then
                              ClearFlags()
                              ApplyBlockColor(); EllesmereUI:RefreshPage()
                              return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = function() return FlagsOff() and 1 or 0.3 end },
                    { tooltip = "Class Colored", hasAlpha = false,
                      getValue = function() return EllesmereUI.PlayerClassRGB(EllesmereUI.GetOwnClassColor) end,
                      setValue = function() end,
                      onClick = function()
                          ClearFlags(); b.useIconClassColor = true
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function() return b.useIconClassColor == true and 1 or 0.3 end },
                    { tooltip = "Accent Color", hasAlpha = false,
                      getValue = function() local r, g, bl = ns.GetAccent(); return r, g, bl, 1 end,
                      setValue = function() end,
                      onClick = function()
                          ClearFlags(); b.useIconAccentColor = true
                          ApplyBlockColor(); EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha = function() return b.useIconAccentColor == true and 1 or 0.3 end },
                }, {
                    disabled = function() return not IconOn() end,
                    disabledTooltip = "Show Icon",
                })
            end

            -- Bags low space color: inline on the threshold slider, disabled
            -- (house pattern) while the threshold is zero.
            local function LowColor()
                local d = ns.BAGS_LOW_COLOR
                local c = s.lowColor
                if c then return c.r or d[1], c.g or d[2], c.b or d[3] end
                return d[1], d[2], d[3]
            end
            local function SetLowColor(r, g, bl)
                s.lowColor = { r = r, g = g, b = bl }
                Apply()
            end
            if bagsLowRow then
                EllesmereUI.PrebuildSwatchCapture(bagsLowRow._leftRegion, LowColor, SetLowColor, false)
            end
            if bagsLowRow and not EllesmereUI._prebuilding then
                local rgn = bagsLowRow._leftRegion
                local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                    rgn, bagsLowRow:GetFrameLevel() + 3, LowColor, SetLowColor,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                EllesmereUI.PanelPP.Point(swatch, "RIGHT", rgn._control, "LEFT", -8, 0)
                local blk = CreateFrame("Frame", nil, swatch)
                blk:SetAllPoints()
                blk:SetFrameLevel(swatch:GetFrameLevel() + 5)
                blk:EnableMouse(true)
                blk:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("Low Space Warning"))
                end)
                blk:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                local function UpdateState()
                    if (s.lowThreshold or 0) > 0 then
                        swatch:SetAlpha(1); blk:Hide()
                    else
                        swatch:SetAlpha(0.3); blk:Show()
                    end
                end
                EllesmereUI.RegisterWidgetRefresh(function() updateSwatch(); UpdateState() end)
                UpdateState()
                rgn._lastInline = swatch
            end

            if b.type == "gold" and goldTipRow then
                -- Show Tooltip Data: ONE checklist dropdown for the gold
                -- tooltip's sections (same placeholder-swap idiom as the
                -- micro menu's Menu Elements below). Characters includes the
                -- Warbank row and the Total. All three default ON. The
                -- placeholder itself is the Coin Icons row's right slot.
                local GOLD_TIP_ELEMENTS = {
                    { key = "tipSession",    label = "Session" },
                    { key = "tipCharacters", label = "Characters" },
                    { key = "tipToken",      label = "WoW Token" },
                }
                local function TipDataOn(k) return s[k] ~= false end
                EllesmereUI.CompareCheckItems(goldTipRow._rightRegion, "Show Tooltip Data", GOLD_TIP_ELEMENTS, TipDataOn)
                if not EllesmereUI._prebuilding then
                    local rightRgn = goldTipRow._rightRegion
                    if rightRgn._control then rightRgn._control:Hide() end
                    local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        rightRgn, 210, rightRgn:GetFrameLevel() + 2,
                        GOLD_TIP_ELEMENTS,
                        TipDataOn,
                        function(k, v)
                            if v then s[k] = true else s[k] = false end
                        end, nil, nil, nil, nil, nil, { undo = true })
                    EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rightRgn, "RIGHT", -20, 0)
                    rightRgn._control = cbDD
                    rightRgn._lastInline = nil
                    if cbDDRefresh then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
                end
            end

            if b.type == "crests" and crestListRow then
                -- Crests Shown: ONE checklist dropdown for the season's crest
                -- tiers (same placeholder-swap idiom as Menu Elements below).
                -- Labels come from the live currency names so they follow the
                -- client's locale; the tier keys (t1..t5) are what gets stored,
                -- so a season's id swap keeps the selection. All default ON.
                -- Function form: the list re-evaluates on every menu open, so a
                -- crest whose name had not landed yet at page-build time is not
                -- stuck showing its id.
                local function CrestElements()
                    local out = {}
                    for i = 1, #ns.CRESTS do
                        local c = ns.CRESTS[i]
                        local name
                        if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
                            local info = C_CurrencyInfo.GetCurrencyInfo(c.id)
                            if info then name = info.name end
                        end
                        out[i] = { key = c.key, label = name or ("#" .. c.id) }
                    end
                    return out
                end
                local function CrestOn(k) return s[k] ~= false end
                EllesmereUI.CompareCheckItems(crestListRow._leftRegion, "Crests Shown", CrestElements, CrestOn)
                if not EllesmereUI._prebuilding then
                    local leftRgn = crestListRow._leftRegion
                    if leftRgn._control then leftRgn._control:Hide() end
                    local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        leftRgn, 210, leftRgn:GetFrameLevel() + 2,
                        CrestElements,
                        CrestOn,
                        function(k, v)
                            if v then s[k] = true else s[k] = false end
                            Apply()
                        end, nil, nil, nil, nil, nil, { undo = true })
                    EllesmereUI.PanelPP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
                    leftRgn._control = cbDD
                    leftRgn._lastInline = nil
                    if cbDDRefresh then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
                end
            end

            if b.type == "micromenu" then
                -- Menu Elements: ONE checklist dropdown for the individual
                -- micro menu buttons (same placeholder-swap idiom as the
                -- bar's Visibility Options row above).
                local MM_ELEMENTS = {
                    { key = "menu",    label = "Menu" },
                    { key = "guild",   label = "Guild" },
                    { key = "social",  label = "Social" },
                    { key = "char",    label = "Character" },
                    { key = "spell",   label = "Spellbook" },
                    { key = "ach",     label = "Achievements" },
                    { key = "quest",   label = "Quests" },
                    { key = "lfg",     label = "Group Finder" },
                    { key = "pvp",     label = "PvP" },
                    { key = "housing", label = "Housing" },
                    { key = "journal", label = "Adventure Journal" },
                    { key = "pet",     label = "Collections" },
                    { key = "shop",    label = "Shop" },
                    { key = "help",    label = "Help" },
                }
                -- WoW Forever has separate Talents, Professions and Legacy
                -- buttons, right after the Spellbook.
                if EllesmereUI.IS_FOREVER then
                    for i, el in ipairs(MM_ELEMENTS) do
                        if el.key == "spell" then
                            table.insert(MM_ELEMENTS, i + 1, { key = "talent", label = "Talents" })
                            table.insert(MM_ELEMENTS, i + 2, { key = "profession", label = "Professions" })
                            table.insert(MM_ELEMENTS, i + 3, { key = "legacy", label = "Legacy" })
                            break
                        end
                    end
                end
                local mmRow
                mmRow, h = W:DualRow(parent, y,
                    { type = "dropdown", text = "Menu Elements",
                      values = { __placeholder = "..." }, order = { "__placeholder" },
                      getValue = function() return "__placeholder" end,
                      setValue = function() end },
                    iconStyleCfg or EllesmereUI.BlankRowCfg());  y = y - h
                do
                    local leftRgn = mmRow._leftRegion
                    if leftRgn._control then leftRgn._control:Hide() end
                    -- Compare Profiles reads the boxes and the order (s follows the
                    -- profile read, CompareRebind above), frameless pass included.
                    EllesmereUI.CompareCheckItems(leftRgn, "Menu Elements", MM_ELEMENTS,
                        function(k) return ns.MicroMenuButtonOn(s, k) end,
                        function() return ns.GetMicroMenuOrder(s, {}) end)
                    -- Rows follow the block's saved button order.
                    local labels, items = {}, {}
                    for _, el in ipairs(MM_ELEMENTS) do labels[el.key] = el.label end
                    for _, key in ipairs(ns.GetMicroMenuOrder(s, {})) do
                        if labels[key] then items[#items + 1] = { key = key, label = labels[key] } end
                    end
                    local cbDD, cbDDRefresh = EllesmereUI.BuildReorderCBDropdown(
                        leftRgn, 210, leftRgn:GetFrameLevel() + 2,
                        items,
                        function(k)
                            return ns.MicroMenuButtonOn(s, k)
                        end,
                        function(k, v)
                            if v then s[k] = true else s[k] = false end
                            Apply()
                        end,
                        { undoDeep = function() return s end, undoAfter = function() Apply() end, setOrder = function(keys) ns.SetMicroMenuOrder(s, keys); Apply() end })
                    EllesmereUI.PanelPP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
                    leftRgn._control = cbDD
                    leftRgn._lastInline = nil
                    if cbDDRefresh then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
                end

                local notesRow
                notesRow, h = W:DualRow(parent, y,
                    { type = "toggle", text = "Show Guild Notes",
                      tooltip = "Shows members' public notes in the Guild tooltip.",
                      getValue = function() return s.showGuildNotes == true end,
                      setValue = function(v)
                          s.showGuildNotes = v and true or false
                          Apply(); EllesmereUI:RefreshPage()
                      end },
                    EllesmereUI.BlankRowCfg());  y = y - h
                local guildNoteColorGet = function()
                    local c = s.guildNoteColor
                    if not c then return 0.925, 0.839, 0.447 end
                    return c.r or 0.925, c.g or 0.839, c.b or 0.447
                end
                local guildNoteColorSet = function(r, g, b2)
                    s.guildNoteColor = { r = r, g = g, b = b2 }
                    Apply()
                end
                EllesmereUI.PrebuildSwatchCapture(notesRow._leftRegion, guildNoteColorGet, guildNoteColorSet)
                if not EllesmereUI._prebuilding then
                    local rgn = notesRow._leftRegion
                    local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                        rgn, notesRow:GetFrameLevel() + 3,
                        guildNoteColorGet,
                        guildNoteColorSet,
                        false, EllesmereUI.INLINE_SWATCH_SIZE)
                    EllesmereUI.PanelPP.Point(swatch, "RIGHT", rgn._control, "LEFT", -8, 0)
                    rgn._lastInline = swatch
                    local block = CreateFrame("Frame", nil, swatch)
                    block:SetAllPoints()
                    block:SetFrameLevel(swatch:GetFrameLevel() + 10)
                    block:EnableMouse(true)
                    block:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("Show Guild Notes"))
                    end)
                    block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                    local function UpdateState()
                        if s.showGuildNotes == true then
                            swatch:SetAlpha(1)
                            block:Hide()
                        else
                            swatch:SetAlpha(0.3)
                            block:Show()
                        end
                    end
                    EllesmereUI.RegisterWidgetRefresh(function() updateSwatch(); UpdateState() end)
                    UpdateState()
                end
            end

            -- Reordering = drag the segment in the preview strip; removal =
            -- right-click the segment (Remove Block). No body rows for either.
        end
        if EllesmereUI.CompareGateRows then
            for i = 1, #blocks do
                local id, blockType = blocks[i].id, blocks[i].type
                EllesmereUI.CompareGateRows(parent, blockFrom[i], function() return BlockIn(id, blockType) ~= nil end,
                    blockFrom[i + 1] or EllesmereUI.CompareRowMark(parent))
            end
        end

        -- Width % hover highlight: while the cursor is over a block's Width % control
        -- (just that control, not the whole section), wash that block 8 percent white
        -- on BOTH the preview segment and the live bar slot. Poll watcher is parented
        -- to the page wrapper, so it stops (and clears) when the page hides.
        if #blockHoverRegions > 0 and not EllesmereUI._prebuilding then
            local watcher = CreateFrame("Frame", nil, parent)
            watcher:SetSize(1, 1)
            local acc = 0
            local curHL
            local function SetHL(id)
                if id == curHL then return end
                curHL = id
                if _edbSegHighlightFn then _edbSegHighlightFn(id) end
                if ns.SetBlockEditHighlight then
                    if id then
                        ns.SetBlockEditHighlight(barId, id)
                    elseif not _edbSegHoverId then
                        -- A segment hover owns the live highlight right now;
                        -- clearing here would kill it 0.1s after OnEnter.
                        ns.SetBlockEditHighlight(nil, nil)
                    end
                end
            end
            watcher:SetScript("OnUpdate", function(_, elapsed)
                acc = acc + elapsed
                if acc < 0.1 then return end
                acc = 0
                if not parent:GetTop() or not parent:IsMouseOver() then
                    SetHL(nil)
                    return
                end
                -- The preview header (and the vertical popout) float OVER the scrolled
                -- body, and IsMouseOver is a pure rect test that ignores clipping -- a
                -- control scrolled under the preview would highlight while the cursor
                -- is on the strip. Only count the cursor inside the scroll viewport.
                local sf = EllesmereUI._scrollFrame
                if sf and not sf:IsMouseOver() then
                    SetHL(nil)
                    return
                end
                local hit
                for k = 1, #blockHoverRegions do
                    local hr = blockHoverRegions[k]
                    if hr.rgn and hr.rgn:IsMouseOver() then
                        hit = hr.id
                        break
                    end
                end
                SetHL(hit)
            end)
            watcher:HookScript("OnHide", function() SetHL(nil) end)
        end

        -- Adding blocks lives in the preview strip's "+" tile only -- no body section.
        W:Spacer(parent, y, 20);  y = y - 20

        -- Every click target of this build is registered by now. Same settle delay the
        -- navigation paths use, and the same pre-build guard: a hidden search pre-build
        -- would steal the shared glow frame for rows nobody can see.
        if not EllesmereUI._prebuilding then
            -- A kept page wrapper dressed again by a newer build by then holds
            -- that build's rows, and that build re-arms on its own.
            local gen = Pool.Gen(parent)
            C_Timer.After(0.05, function()
                if Pool.Gen(parent) ~= gen then return end
                RearmHeldGlow()
            end)
        end

        return math.abs(y)
    end

    ---------------------------------------------------------------------------
    --  Deep link from a live block to its own settings row. A block whose
    --  empty state invites a click (the currency picker's placeholder) calls
    --  this so the invitation leads to the control that fulfills it; the
    --  preview strip navigates through _edbNavigateFn directly.
    ---------------------------------------------------------------------------
    function ns.OpenBlockSettings(barId, blockId, settingKey)
        -- The options never open in combat; nor does the scroll below run then.
        if InCombatLockdown() then
            EllesmereUI.PrintError("Cannot open options during combat.")
            return
        end
        local key = "block:" .. blockId .. ":" .. settingKey
        EllesmereUI:NavigateToElementSettings("EllesmereUIDataBars", PAGE_DATABARS, nil,
            function()
                local p = Profile()
                if p then p.selectedBarId = barId end
            end)
        -- The click-target map belongs to the page build the call above kicks
        -- off; resolve the scroll target once it has repopulated (same settle
        -- delay NavigateToElementSettings uses for its own section lookup).
        C_Timer.After(0.05, function()
            if _edbNavigateFn then _edbNavigateFn(key) end
        end)
    end

    ---------------------------------------------------------------------------
    --  The live bar measures its auto-sized blocks in its own layout pass,
    --  which the runtime runs a frame after a change applies, so a strip
    --  solved in the same frame as the change (a new bar, an added block)
    --  holds the extents from before that pass. The runtime reports each
    --  finished pass here, and the strip re-solves while it shows that bar.
    ---------------------------------------------------------------------------
    function ns.OnBarLaidOut(barId)
        local host = _edbPreviewHost
        if barId ~= _edbStripBarId or not (_edbStripRelayout and host and host:IsVisible()) then return end
        -- A reorder drag (the strip's only OnUpdate) owns the segment
        -- positions until it ends.
        if host:GetScript("OnUpdate") then return end
        _edbStripRelayout()
    end

    -- Compare Profiles' peek builds the header strip again under the other
    -- profile: its segments come from the build, as for a header-only change.
    -- The build tracks its selector again (CompareTrackMenu).
    EllesmereUI._comparePreview = EllesmereUI._comparePreview or {}
    EllesmereUI._comparePreview.EllesmereUIDataBars = function()
        if EllesmereUI:GetActivePage() == PAGE_DATABARS then HeaderOnly() end
    end

    -- Compare Profiles: each profile numbers its bars itself, so the same
    -- number can be another bar. B's copy takes A's numbers: same number and
    -- name first, then the same name; any other bar gets a number A never
    -- used (a deleted bar's Unlock Mode links stay) and keeps it on the next
    -- runs (kept). Writes the copy only; returns old number -> new and the
    -- bars' Unlock Mode key prefix.
    local kept = setmetatable({}, { __mode = "k" })   -- copy -> numbers of bars only in B
    EllesmereUI._compareAlign = EllesmereUI._compareAlign or {}
    EllesmereUI._compareAlign.EllesmereUIDataBars = function(copy, live)
        local bars, aBars = copy.bars, live and live.bars
        if type(bars) ~= "table" or type(aBars) ~= "table" then return end
        local used, claimed, new = {}, {}, {}
        local top = math.max(copy.nextBarId or 0, live.nextBarId or 0)
        for _, a in ipairs(aBars) do used[a.id] = true; top = math.max(top, a.id) end
        for _, b in ipairs(bars) do
            top = math.max(top, b.id)
            for _, a in ipairs(aBars) do
                if a.id == b.id and a.name == b.name then new[b], claimed[a] = a.id, true end
            end
        end
        for _, b in ipairs(bars) do
            for _, a in ipairs(aBars) do
                if not new[b] and not claimed[a] and a.name == b.name then new[b], claimed[a] = a.id, true end
            end
        end
        local was, own = kept[copy] or {}, {}
        for _, b in ipairs(bars) do
            if not new[b] then
                local id = b.id
                if used[id] or (id <= (live.nextBarId or 0) and not was[id]) then top = top + 1; id = top end
                new[b], own[id] = id, true
            end
        end
        kept[copy] = own
        local sel, map = copy.selectedBarId, {}
        for _, b in ipairs(bars) do
            if sel ~= nil and b.id == sel then copy.selectedBarId, sel = new[b], nil end
            map[b.id] = new[b]
            b.id = new[b]
        end
        return map, { "EDB_" }
    end

    ---------------------------------------------------------------------------
    --  Module registration
    ---------------------------------------------------------------------------
    EllesmereUI:RegisterModule("EllesmereUIDataBars", {
        title       = "DataBars",
        description = "User-created info bars: clock, gold, XP, micro menu and more.",
        pages       = { PAGE_DATABARS },
        buildPage   = function(pageName, parent, yOffset)
            return BuildDataBarsPage(pageName, parent, yOffset)
        end,
        -- Compare Profiles only (allInstances): one variant per bar. The
        -- selection lives in the profile: the setter writes the profile in
        -- use (B's throwaway copy while B is read), restore puts back the
        -- stored value as it was (nil included), and currentKey is the bar
        -- the page shows, read without SelectedBar's fallback write.
        -- identity: the same bar in both profiles needs id and name.
        getPrebuildVariants = function(pageName, allInstances)
            if pageName ~= PAGE_DATABARS or not allInstances then return nil end
            local p = Profile()
            local bars = p and p.bars
            if not bars or #bars == 0 then return nil end
            local keys = {}
            for i = 1, #bars do keys[i] = bars[i].id end
            local stored = p.selectedBarId
            local shown = (stored and ns.GetBar(stored)) or bars[1]
            return {
                keys = keys,
                currentKey = shown.id,
                setter = function(id)
                    local pr = Profile()
                    if pr then pr.selectedBarId = id end
                end,
                restore = function() p.selectedBarId = stored end,
                identity = function(id)
                    local b = ns.GetBar(id)
                    return b and (tostring(id) .. ":" .. tostring(b.name)) or nil
                end,
                label = function(id)
                    local b = ns.GetBar(id)
                    return b and tostring(b.name or id) or nil
                end,
            }
        end,
        comparePrebuildCached = true,
        getHeaderBuilder = function(pageName)
            if pageName == PAGE_DATABARS then return _edbHeaderBuilder end
            return nil
        end,
        onPageCacheRestore = function(pageName)
            -- Bars can be resized/width-matched via unlock mode between
            -- visits; re-solve the restored preview from the live cfg.
            if pageName == PAGE_DATABARS then
                if _edbStripRelayout then _edbStripRelayout() end
                ReassertPreviewPopout()
            end
        end,
        -- The Reset Settings tab's question names the one bar this reset touches.
        resetMessage = function()
            local p = ns.GetProfile()
            local cfg = p and ((p.selectedBarId and ns.GetBar(p.selectedBarId)) or (p.bars and p.bars[1]))
            if not (cfg and cfg.name) then return nil end
            return EllesmereUI.Lf("Are you sure you want to reset the data bar selected on the Data Bars page (%1$s) to its default look? Its blocks are kept. This will reload your UI.", cfg.name)
        end,
        onReset = function()
            -- Resets the SELECTED bar's appearance/behavior to defaults;
            -- keeps its id, name and blocks. Never wipes the bar list.
            -- (The Reset Settings tab confirms and reloads for us.)
            local p = ns.GetProfile()
            if not p then return end
            local cfg = nil
            if p.selectedBarId then cfg = ns.GetBar(p.selectedBarId) end
            if not cfg then cfg = p.bars[1] end
            if not cfg then return end
            cfg.orientation = "H"
            cfg.lengthMode = "custom"
            cfg.length = 400
            cfg.thickness = 30
            cfg.sizingMode = "auto"
            cfg.fontScale = 100
            cfg.theme = { style = "eui", euiAlpha = 0.5, modernColor = { r = 0.067, g = 0.067, b = 0.067, a = 0.95 } }
            cfg.hideBorder = nil
            -- Border Style and Corner Radius: unset = the 1 px outline, square.
            cfg.borderTexture, cfg.borderSize, cfg.borderSizePx, cfg.borderColor = nil, nil, nil, nil
            cfg.borderCornerRadius = nil
            cfg.barTexture = nil
            cfg.hoverHighlight = nil
            cfg.visibility = "always"
            cfg.visibilityModes = nil
            cfg.visibilityMatch = nil
            -- VIS_OPT_KEYS, not VIS_OPT_ITEMS: the counter-lane keys have no row in the
            -- legacy item list, and a reset that skipped them would leave a bar hidden.
            for _, k in ipairs(EllesmereUI.VIS_OPT_KEYS) do
                cfg[k] = nil
            end
            cfg.barStrata = nil
            cfg.snapEdge = nil
            cfg.savedPos = nil
            ns.ApplyBar(cfg.id)
            ns.UpdateAllBarVisibility()
            EllesmereUI:InvalidatePageCache()
        end,
    })

    ---------------------------------------------------------------------------
    --  Slash command  /edb  opens EllesmereUI to the DataBars module
    ---------------------------------------------------------------------------
    SLASH_ELLESMEREDATABARS1 = "/edb"
    SlashCmdList.ELLESMEREDATABARS = function()
        if InCombatLockdown and InCombatLockdown() then
            print("Cannot open options in combat")
            return
        end
        EllesmereUI:ShowModule("EllesmereUIDataBars")
    end
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
