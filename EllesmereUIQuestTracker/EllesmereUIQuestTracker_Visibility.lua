if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Visibility.lua
--
-- Visibility and positioning for ObjectiveTrackerFrame.
--
-- Rules that must never be broken:
--   1. Never SetScript on ObjectiveTrackerFrame -- HookScript only.
--   2. Never walk the tracker's children to call EnableMouse, and never
--      SetParent / SetPoint / Hide the EditMode-managed frame from our
--      execution (its show and size handlers mark the container dirty under
--      our taint). Hiding is alpha on the frame plus mouse-off on the NAMED
--      click sinks Blizzard hangs off each block (EQT.ApplyTrackerMouse in
--      the Skin file), restored only for the frames we switched off.
--   3. Positioning is delegated to Blizzard's Edit Mode; we provide a
--      ctrl-drag session-only nudge on top, nothing persistent.
-------------------------------------------------------------------------------
local _, ns = ...
local EQT = ns.EQT

local _eqtSuppressed      = false

-- Forward-declared so the auto-hide path can toggle BG visibility. The BG
-- is actually created further down (EnsureBG / InitVisibility).
local _bgFrame
-- Whether Blizzard's tracker lists anything (defined with GetLowestContentFrame).
local TrackerHasContent

local function GetTracker() return _G.ObjectiveTrackerFrame end

-- BG and top accent divider anchor directly to the tracker's own top edge. The custom
-- top-module-padding system (and the EQT.TOP_ANCHOR_OFFSET it used to publish) was
-- removed from Skin.lua -- Blizzard's own default topModulePadding now governs the
-- header-to-content gap, so the BG/divider no longer need a matching Y-offset.
local function TopGapOffset()
    return 0
end

local function GetBGLeftOffset()
    -- Blizzard quest icons extend 13px left of the tracker. Preserve the
    -- existing 6px breathing room without widening icon-disabled layouts.
    return EQT.Cfg("showQuestIcons") and -19 or -6
end

-- When "Hide All Objectives" is on, otf.Header/HeaderMenu is faded to alpha 0 but
-- Blizzard's topModulePadding still reserves its layout slot above the first module
-- (the same "dead gap" this suite has run into before) -- otf:GetTop() doesn't move to
-- reclaim it. Anchor the BG's top edge to the header's own bottom edge in that case
-- instead, so the BG shrinks to skip the empty gap. When the header is shown, keep
-- anchoring to the tracker's own top edge so the BG covers the header as before.
-- Returns: anchorFrame, relPoint ("TOP" or "BOTTOM" -- caller appends LEFT/RIGHT).
local function GetBGTopAnchor()
    local otf = GetTracker()
    if not otf then return nil, "TOP" end
    if EQT.ShouldHideMasterHeader and EQT.ShouldHideMasterHeader() then
        local header = otf.HeaderMenu or otf.Header
        if header then return header, "BOTTOM" end
    end
    return otf, "TOP"
end

-------------------------------------------------------------------------------
-- Auto-hide: arenas always hide. Raids hide per the "Hide When In Raid"
-- option -- "always" hides for the whole raid, "boss" (default) only hides
-- during an encounter. _inEncounter is driven by ENCOUNTER_START/END below.
-------------------------------------------------------------------------------
local _inEncounter = false
-- Instance type cached on the zone events below: GetInstanceInfo per
-- evaluation showed up in idle profiles (the shared mouseover scan calls
-- ShouldAutoHide at 6.7 Hz). Pure Lua-side caching of our own evaluation
-- input -- no frame writes, no hooks, nothing the tracker taint rules cover.
local _instanceType = select(2, GetInstanceInfo()) or "none"
local function ShouldAutoHide()
    local instanceType = _instanceType
    if instanceType == "arena" then return true end
    if instanceType == "raid" then
        local cfg = EQT.DB()
        if cfg and cfg.hideInRaidMode == "always" then
            return true
        end
        if cfg and cfg.hideInRaidMode == "never" then
            return false
        end
        -- Default / "boss": only hide during an encounter.
        return _inEncounter
    end
    return false
end

-- Single source of truth for "is the tracker visually on screen right now".
-- otf:IsShown() alone is not enough: HardHide() (below) falls back to SetAlpha(0) in
-- combat because Show()/Hide() are protected on this EditMode frame, so IsShown() stays
-- true while the frame is invisible. Every place that decides whether to show/hide our
-- BG chrome must read this instead of re-deriving its own partial view of "visible" --
-- that drift (some checks knew about alpha/ShouldAutoHide, some didn't) is what caused
-- the BG to flicker back in during combat.
local function TrackerIsVisible(otf)
    if not otf then return false end
    if not otf:IsShown() then return false end
    if otf:GetAlpha() <= 0 then return false end
    if ShouldAutoHide() then return false end
    return true
end
EQT.TrackerIsVisible = TrackerIsVisible

-- Suspend/resume all QT event frames in raids/arenas/M+. Prevents quest
-- events (QUEST_LOG_UPDATE etc.) from doing skin/resize/classify work when
-- the tracker is hidden anyway. Re-registers on zone-out / unsuppress.
local _eventsSuspended = false
-- Acts once per hide: no frame joins the set after the first suspend (all
-- enroll at file load or in the login init, before any visibility pass).
local function SuspendQTEvents()
    if _eventsSuspended then return end
    _eventsSuspended = true
    if EQT._eventFrames then
        for _, f in ipairs(EQT._eventFrames) do
            f:UnregisterAllEvents()
        end
    end
end
local function ResumeQTEvents()
    if not _eventsSuspended then return end
    _eventsSuspended = false
    if EQT._eventFrames and EQT._eventRegistrations then
        for i, f in ipairs(EQT._eventFrames) do
            local evts = EQT._eventRegistrations[i]
            if evts then
                local refresh
                for _, ev in ipairs(evts) do
                    f:RegisterEvent(ev)
                    if ev == "PLAYER_ENTERING_WORLD" then refresh = true end
                end
                -- Catch up on what was missed while unregistered.
                local onEvent = refresh and f:GetScript("OnEvent")
                if onEvent then onEvent(f, "PLAYER_ENTERING_WORLD") end
            end
        end
    end
end

-- Suppression API (cross-module hide). Routed through UpdateVisibility so
-- suppression composes with the user's chosen visibility mode / options.
function EQT.ApplySuppression(on)
    _eqtSuppressed = on and true or false
    if EQT.UpdateVisibility then EQT.UpdateVisibility() end
end

-- ObjectiveTrackerFrame is EditMode-managed: Hide()/Show() route through the system
-- template's protected HideBase/ShowBase, so calling either from addon execution during
-- combat is blocked (ADDON_ACTION_BLOCKED) -- and the raid/encounter auto-hide fires
-- exactly at combat start (vehicle boss pulls hit this). In combat fall back to alpha
-- suppression on the top-level frame, with the block click sinks switched off by name
-- (EQT.ApplyTrackerMouse; alpha alone left them clickable). The shared visibility
-- dispatcher re-runs UpdateVisibility on PLAYER_REGEN_ENABLED, where the real Hide()
-- lands -- same recovery shape as the M+ timer's HideTracker, minus the private regen
-- listener it needs (we are dispatcher-driven).
local function HardHide(otf)
    if InCombatLockdown() then
        otf:SetAlpha(0)
        if EQT.ApplyTrackerMouse then EQT.ApplyTrackerMouse(false) end
    else
        otf:SetAlpha(1)  -- clear any combat alpha-suppression before hiding
        otf:Hide()
    end
end

local _showHookInstalled = false
local function InstallShowHook()
    if _showHookInstalled then return end
    local otf = GetTracker()
    if not otf then return end
    _showHookInstalled = true
    -- Raid/arena auto-hide. Runs before other Show hooks (hooksecurefunc
    -- stacks); the M+ timer installs its own similar hook for M+.
    hooksecurefunc(otf, "Show", function(self)
        if _eqtSuppressed then return end
        if ShouldAutoHide() then HardHide(self) end
    end)
    -- BG follows the tracker's actual IsShown() state, regardless of who hid it (us, M+
    -- timer, Blizzard). OnHide fires after the Hide lands, OnShow fires after Show
    -- lands but the M+ timer's Show-hook re-hides it synchronously, so by the time
    -- OnShow fires the frame may already be hidden again -- we re-check IsShown().
    otf:HookScript("OnHide", function() if _bgFrame then _bgFrame:Hide() end end)
    otf:HookScript("OnShow", function()
        if _eqtSuppressed then return end
        if EQT.ResizeBGToContent then EQT.ResizeBGToContent() end
        if EQT.QueueResize then EQT.QueueResize() end
    end)
end

-- The hover scan keeps its answer until the visibility dispatcher's next event, and a
-- boss pull or the Mythic+ Timer's suppression is none: a verdict that turns the hover
-- on or off drops the kept answer.
local _hoverTarget, _hoverable  -- the proxy registered with the scan; the last verdict
local function SetHoverable(on)
    if on == _hoverable then return end
    _hoverable = on
    if _hoverTarget then EllesmereUI.InvalidateMouseoverTarget(_hoverTarget) end
end

local function UpdateVisibility()
    InstallShowHook()
    local autoHide = ShouldAutoHide()
    if _eqtSuppressed or autoHide then SuspendQTEvents() else ResumeQTEvents() end
    local otf = GetTracker()
    if not otf then return end

    -- Raid/arena auto-hide takes precedence and uses a hard Hide(); the
    -- Show-hook re-hides if Blizzard tries to bring it back.
    if autoHide then
        SetHoverable(false)
        HardHide(otf)
        if _bgFrame then _bgFrame:Hide() end
        return
    end

    -- Revealed and under the cursor, by the rect the hover scan tests (moProxy).
    -- Read before the Show() below, which can bring back a hidden tracker at alpha 1.
    local hoverRevealed = TrackerIsVisible(otf)
        and (_bgFrame and _bgFrame:IsShown() and _bgFrame or otf):IsMouseOver()

    -- Blizzard hides its tracker while it has nothing to list and shows it with
    -- the next thing it lists: an empty one stays hidden.
    if not otf:IsShown() and TrackerHasContent(otf) then
        -- Show() is protected in combat like Hide() (see HardHide). Skip;
        -- the dispatcher's PLAYER_REGEN_ENABLED pass re-runs us and the
        -- real Show() lands then.
        if not InCombatLockdown() then otf:Show() end
    end

    -- User visibility: enabled flag, visibility mode, and the visHide* opts.
    -- EvalVisibility returns true / false / "mouseover".
    local cfg = EQT.DB()
    local vis = true
    if EllesmereUI and EllesmereUI.EvalVisibility then
        vis = EllesmereUI.EvalVisibility(cfg)
    end
    -- Not revealed on screen now, so this pass writes alpha 0: the scan asks again,
    -- as it may have revealed a tracker that was still hidden (in a fight).
    if vis == "mouseover" and not hoverRevealed then _hoverable = nil end
    SetHoverable(not _eqtSuppressed and vis == "mouseover")

    local alpha
    if _eqtSuppressed or vis == false then
        alpha = 0
    elseif vis == "mouseover" then
        -- Mouseover poll raises alpha to 1 on hover, only on a change of its own:
        -- a tracker it holds revealed keeps its alpha.
        alpha = hoverRevealed and 1 or 0
    else
        alpha = 1
    end

    otf:SetAlpha(alpha)
    if _bgFrame then _bgFrame:SetAlpha(alpha) end
    -- Alpha never affects mouse: an invisible tracker's block buttons would
    -- still take the clicks meant for the world (see EQT.ApplyTrackerMouse).
    if EQT.ApplyTrackerMouse then EQT.ApplyTrackerMouse(alpha > 0) end

    -- Let ResizeBGToContent decide BG shown/hidden based on real content;
    -- an unconditional Show here would resurrect the empty-state BG.
    if EQT.ResizeBGToContent then EQT.ResizeBGToContent() end
end
EQT.UpdateVisibility = UpdateVisibility

-- The options pages' refresh: a shared visibility pass, not the bare updater,
-- so the mouseover scan drops its cached answer after a settings change.
function EQT.RefreshStateDriver() EllesmereUI.RequestVisibilityUpdate() end

-------------------------------------------------------------------------------
-- Entry point
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
-- Background frame. Our own UIParent-parented frame anchored to the tracker's
-- bounds. Never a child of ObjectiveTrackerFrame -- keeps us off the secure
-- tree. Color and alpha driven by DB (bgR/G/B/Alpha).
-------------------------------------------------------------------------------
local function EnsureBG()
    if _bgFrame then return _bgFrame end
    -- Stock styles keep Blizzard's own panel behind the tracker: no background.
    if EQT.Blizz() then return nil end
    local otf = GetTracker()
    if not otf then return nil end
    _bgFrame = CreateFrame("Frame", "EllesmereUIQTBackground", UIParent)
    _bgFrame:SetFrameStrata(otf:GetFrameStrata() or "MEDIUM")
    _bgFrame:SetFrameLevel(math.max(0, otf:GetFrameLevel() - 1))
    -- Start the background flush with the top anchor (see GetBGTopAnchor()
    -- above) so it doesn't bleed above the content or leave a gap below it.
    -- Bottom edge extends past the last block (re-anchored dynamically below).
    local topOfs = TopGapOffset()
    local leftOfs = GetBGLeftOffset()
    local anchorFrame, anchorPoint = GetBGTopAnchor()
    anchorFrame = anchorFrame or otf
    _bgFrame:SetPoint("TOPLEFT", anchorFrame, anchorPoint .. "LEFT", leftOfs, topOfs)
    -- Bottom is re-anchored dynamically in ResizeBGToContent(); this is
    -- only the fallback extent when no content has loaded yet (30px tall).
    _bgFrame:SetPoint("BOTTOMRIGHT", anchorFrame, anchorPoint .. "RIGHT", 11, topOfs - 30)
    local tex = _bgFrame:CreateTexture(nil, "BACKGROUND")
    tex:SetAllPoints()
    _bgFrame._tex = tex

    -- 1px physical-pixel-perfect accent divider at the very top of the BG
    -- (i.e. at the topOfs cutoff line). Full width of the tracker, anchored
    -- directly to it so the line matches tracker width regardless of BG
    -- padding. Same snap pattern as PP.CreateBorder.
    local divider = _bgFrame:CreateTexture(nil, "OVERLAY")
    divider:SetPoint("TOPLEFT",  anchorFrame, anchorPoint .. "LEFT",  leftOfs, topOfs)
    divider:SetPoint("TOPRIGHT", anchorFrame, anchorPoint .. "RIGHT",  11, topOfs)
    _bgFrame._divider = divider
    return _bgFrame
end

local function ApplyTopDivider()
    local bg = _bgFrame
    if not bg or not bg._divider then return end
    local tex = bg._divider
    if EQT.Cfg("showTopLine") == false then
        tex:Hide()
        return
    end
    local PP_CORE = EllesmereUI and EllesmereUI.PP
    local PP_SEC  = EllesmereUI and EllesmereUI.PanelPP
    if PP_SEC and PP_SEC.DisablePixelSnap then PP_SEC.DisablePixelSnap(tex) end
    local perfect = (PP_CORE and PP_CORE.perfect) or (PP_SEC and PP_SEC.mult) or 1
    local otf = GetTracker()
    local es = (otf and otf.GetEffectiveScale and otf:GetEffectiveScale()) or 1
    local onePixel = (es and es > 0) and (perfect / es) or (PP_SEC and PP_SEC.mult) or 1
    tex:SetHeight(onePixel)
    -- In the Header Line's color, at its Opacity (its cog).
    local r, g, b = EQT.GetLineRGB()
    tex:SetColorTexture(r, g, b, EQT.GetLineAlpha())
    tex:Show()
end

-- Find the module that sits at the bottom of the tracker. Used to anchor the
-- BG's bottom edge.
--
-- Reference-only: no coordinate is read here, because Blizzard's block geometry
-- turns into a secret value once our execution is tainted and comparing one
-- throws. The container anchors each displayed module below the previous one in
-- ipairs(modules) order, so the last displayed one owns the bottom edge -- the
-- same frame Blizzard anchors its own NineSlice background to.
local function IsUsableAnchor(frame)
    if not frame or type(frame) ~= "table" then return false end
    if not frame.IsShown or not frame.GetObjectType then return false end
    return frame:IsShown()
end

local function GetLowestContentFrame()
    local otf = GetTracker()
    if not otf then return nil end
    local modules = otf.modules or otf.MODULES
    if not modules then return nil end
    local lowestModule
    local _widgetTracker = _G.UIWidgetObjectiveTracker
    for _, tracker in ipairs(modules) do
        -- Skip UIWidgetObjectiveTracker: its blocks share Blizzard's widget
        -- pool with tooltip/AreaPOI widgets. ANY method call here (GetBottom,
        -- GetObjectType, IsShown) taints the pool, causing "attempt to compare
        -- a secret number value" in LayoutFrame.lua when GameTooltip later lays
        -- out an AreaPOI widget set. See HookTracker in the Skin module, which
        -- refuses to touch these frames for the same reason.
        --
        -- ScenarioObjectiveTracker counts: a zone event's, a delve's or a
        -- dungeon's objectives are content the background belongs behind, and
        -- with no quest tracked they are the only content there is (its module
        -- frame is a fixed XML frame, never a pooled widget). A key's blocks
        -- stay bare through ResizeBGToContent's challenge mode gate.
        if tracker == _widgetTracker then
            -- skip
        -- EndLayout hides a module that has nothing to display, so IsShown is
        -- the content gate, and a later module sits further down. Anchoring to
        -- the module rather than to its lowest block matters: blocks go back
        -- into Blizzard's pool on collapse, which clears their points and drags
        -- an anchored BG along; module frames are permanent.
        elseif IsUsableAnchor(tracker) then
            lowestModule = tracker
        end
    end
    return lowestModule
end

-- A module with nothing to list is hidden. A folded tracker hides them all, and
-- the widget module is not asked above: there the modules' last layout tells (a
-- plain field, no call on the widget module).
function TrackerHasContent(otf)
    if GetLowestContentFrame() then return true end
    for _, module in ipairs(otf.modules) do
        if module.hasTriedBlocks then return true end
    end
    return false
end

-- Event-driven resize with a debounce. Every QueueResize call coalesces into a single
-- deferred ResizeBGToContent pass; bursts of layout events that used to trigger up to
-- 60 frames of per-frame work now fire the resize once per tick. If the measured lowest
-- frame keeps shifting after a resize (e.g. Blizzard's collapse/expand animation), each
-- shift re- queues exactly one more pass -- never a continuous OnUpdate loop.
local _resizePending = false
local function QueueResize()
    -- No background (not built yet, or a stock style): nothing to resize, so
    -- arm no timer (ResizeBGToContent would return on the nil frame anyway).
    if _resizePending or not _bgFrame then return end
    _resizePending = true
    C_Timer.After(0.05, function()
        _resizePending = false
        if EQT.ResizeBGToContent then EQT.ResizeBGToContent() end
    end)
end
EQT.QueueResize = QueueResize

local function ResizeBGToContent()
    local bg = _bgFrame
    local otf = GetTracker()
    if not bg or not otf then return end
    -- Tracker hidden (e.g. raid/arena auto-hide, Blizzard hide, or the
    -- combat alpha-fallback in HardHide): BG follows.
    if not TrackerIsVisible(otf) then
        if bg:IsShown() then bg:Hide() end
        return
    end
    -- During active M+ challenge mode, always hide BG. The tracker shows Blizzard's
    -- scenario blocks (objectives/trash count) which aren't quest content we should
    -- decorate. Prevents chrome flashing during dungeon start/timer transitions.
    if C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive
       and C_ChallengeMode.IsChallengeModeActive() then
        if bg:IsShown() then bg:Hide() end
        return
    end
    local lowest = GetLowestContentFrame()
    -- Transient "no visible content" states happen for a frame during
    -- track/untrack/collapse/expand while blocks are recycled. Keep the
    -- BG at its last position to avoid a hide/show blink.
    if not lowest then
        if bg._lastLowest then
            -- Had content before -- keep BG visible at last known size.
            -- One deferred check hides it if content truly went away: it
            -- drops the memo first, so a pass that still finds none hides.
            if not bg._hideCheck then
                bg._hideCheck = C_Timer.NewTimer(0.2, function()
                    bg._hideCheck = nil
                    bg._lastLowest = nil
                    if EQT.ResizeBGToContent then EQT.ResizeBGToContent() end
                end)
            end
            return
        end
        -- Never had content: hide.
        if bg:IsShown() then bg:Hide() end
        return
    end
    if bg._hideCheck then
        bg._hideCheck:Cancel()
        bg._hideCheck = nil
    end
    if not bg:IsShown() then bg:Show() end
    local topOfs = TopGapOffset()
    local leftOfs = GetBGLeftOffset()
    local anchorFrame, anchorPoint = GetBGTopAnchor()
    anchorFrame = anchorFrame or otf
    if bg._divider then
        bg._divider:ClearAllPoints()
        bg._divider:SetPoint("TOPLEFT",  anchorFrame, anchorPoint .. "LEFT",  leftOfs, topOfs)
        bg._divider:SetPoint("TOPRIGHT", anchorFrame, anchorPoint .. "RIGHT", 11, topOfs)
    end
    -- UpdateHeight sizes a module to contentsHeight + bottomSpacing, so its
    -- bottom sits bottomSpacing below its last block. Adding that back keeps the
    -- 15px gap the old SetHeight calculation produced, still coordinate-free.
    local bottomSpacing = lowest.bottomSpacing
    if issecretvalue and issecretvalue(bottomSpacing) then bottomSpacing = nil end
    if type(bottomSpacing) ~= "number" then bottomSpacing = 0 end
    bg:ClearAllPoints()
    bg:SetPoint("TOPLEFT",  anchorFrame, anchorPoint .. "LEFT",  leftOfs, topOfs)
    bg:SetPoint("TOPRIGHT", anchorFrame, anchorPoint .. "RIGHT", 11, topOfs)
    bg:SetPoint("BOTTOM",   lowest,      "BOTTOM",               0, bottomSpacing - 15)
    bg._lastLowest = lowest
    -- A Corner Radius whose drawn radius the new size changes fits again.
    EQT.RefitChrome(bg)
end
EQT.ResizeBGToContent = ResizeBGToContent

function EQT.ApplyBackground()
    local bg = EnsureBG()
    if not bg then return end
    local cfg = EQT.DB()
    local r = cfg.bgR or 0
    local g = cfg.bgG or 0
    local b = cfg.bgB or 0
    local a = cfg.bgAlpha or 0.5
    -- Flat, or with its Gradient (bgGradientEnabled / Dir / Color, off by
    -- default) from the background color to the gradient's, both at the
    -- background's opacity.
    local gc = cfg.bgGradientColor
    EllesmereUI.Gradient.Solid(bg._tex,
        cfg.bgGradientEnabled and (cfg.bgGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL") or nil,
        r, g, b, a, gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80, a)
    ResizeBGToContent()
    ApplyTopDivider()
    -- Its border and Corner Radius (off by default: EQT.ApplyChrome).
    EQT.ApplyChrome(bg, bg._tex, bg._divider)
end

-- Force Quest Tracker on Screen: when the saved preference is on, keep the
-- ObjectiveTrackerFrame clamped to the screen; otherwise allow it to be dragged
-- off-screen (the default). Applied at load and whenever the options toggle
-- changes. Persists via the quest tracker DB.
function EQT.ApplyForceOnScreen()
    local otf = GetTracker()
    if not otf then return end
    local cfg = EQT.DB()
    local force = cfg and cfg.forceOnScreen == true or false
    otf:SetClampedToScreen(force)
end

function EQT.InitVisibility()
    local otf = GetTracker()
    if not otf then return end

    EnsureBG()
    EQT.ApplyBackground()
    EQT.ApplyForceOnScreen()
    InstallShowHook()

    -- Live-update the top accent divider when the user changes UI Accent Color
    -- (no background, so no divider, under the stock styles).
    if not EQT.Blizz() and EllesmereUI and EllesmereUI.RegAccent then
        EllesmereUI.RegAccent({ type = "callback", fn = function()
            ApplyTopDivider()
            -- An Accent Colored border follows the accent too.
            if _bgFrame and EQT.DB().bgBorderColorMode == "accent" then
                EQT.ApplyChrome(_bgFrame, _bgFrame._tex, _bgFrame._divider)
            end
        end })
    end

    -- After init, sync BG to the tracker's current shown state. On /reload
    -- inside M+ (or a raid), otf may already be hidden by the time we run
    -- and OnHide won't fire again, leaving BG + divider visible alone.
    local function SyncBGToTracker()
        if not _bgFrame then return end
        -- Through the content check: a collapsed tracker is visible too.
        ResizeBGToContent()
    end
    SyncBGToTracker()
    C_Timer.After(0.1, SyncBGToTracker)
    C_Timer.After(0.5, SyncBGToTracker)

    local evt = CreateFrame("Frame")
    evt:RegisterEvent("PLAYER_ENTERING_WORLD")
    evt:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    evt:RegisterEvent("ENCOUNTER_START")
    evt:RegisterEvent("ENCOUNTER_END")
    evt:SetScript("OnEvent", function(_, event)
        if event == "ENCOUNTER_START" then
            _inEncounter = true
        elseif event == "ENCOUNTER_END" then
            _inEncounter = false
        elseif event == "PLAYER_ENTERING_WORLD" then
            -- The game's own answer: a fight under way at a reload or a loading
            -- screen sends no second start, and an end can have been missed.
            _inEncounter = C_InstanceEncounter.IsEncounterInProgress()
        end
        -- Refresh the cached instance type on every edge here (zone changes
        -- carry it; the encounter events ride along harmlessly).
        _instanceType = select(2, GetInstanceInfo()) or "none"
        UpdateVisibility()
        SyncBGToTracker()
    end)

    -- Register with the shared visibility dispatcher for combat/mount
    -- visibility modes. Bails immediately when suppressed (M+/raid).
    EllesmereUI.RegisterVisibilityUpdater(function()
        if _eqtSuppressed then return end
        UpdateVisibility()
    end)

    -- Mouseover mode: poll both the tracker and our BG frame as one target
    -- so hovering either fades them in together. SetAlpha on the proxy
    -- drives both frames in lockstep.
    if EllesmereUI.RegisterMouseoverTarget then
        local moProxy = {}
        moProxy.IsShown = function()
            return TrackerIsVisible(otf)
        end
        moProxy.IsMouseOver = function()
            if otf and otf:IsMouseOver() then return true end
            if _bgFrame and _bgFrame:IsShown() and _bgFrame:IsMouseOver() then return true end
            return false
        end
        moProxy.GetRect = function()
            if _bgFrame and _bgFrame:IsShown() then return _bgFrame:GetRect() end
            if otf then return otf:GetRect() end
            return nil
        end
        moProxy.GetEffectiveScale = function()
            if otf then return otf:GetEffectiveScale() end
            return 1
        end
        moProxy.SetAlpha = function(_, a)
            if otf then otf:SetAlpha(a) end
            if _bgFrame then _bgFrame:SetAlpha(a) end
            if EQT.ApplyTrackerMouse then EQT.ApplyTrackerMouse((a or 0) > 0) end
        end
        -- The monitor reveals via SetAlpha(1) + Show(). The BG may have been Hidden by
        -- a resize pass while idling at alpha 0 (TrackerIsVisible reads mouseover-idle
        -- the same as the combat alpha-hide), so the reveal runs a resize pass, which
        -- shows it again while there is content behind which it belongs. Hide() stays
        -- alpha-only; the next resize pass re-hides the frame cleanly.
        moProxy.Show = function()
            ResizeBGToContent()
            if EQT.ApplyTrackerMouse then EQT.ApplyTrackerMouse(true) end
        end
        moProxy.Hide = function()
            if otf then otf:SetAlpha(0) end
            if _bgFrame then _bgFrame:SetAlpha(0) end
            if EQT.ApplyTrackerMouse then EQT.ApplyTrackerMouse(false) end
        end
        moProxy.EnableMouse = function() end
        EllesmereUI.RegisterMouseoverTarget(moProxy, function()
            if ShouldAutoHide() then return false end
            if _eqtSuppressed then return false end
            -- UpdateVisibility's own verdict: a mode or option row that
            -- hides the tracker refuses the hover too.
            return EllesmereUI.EvalVisibility(EQT.DB()) == "mouseover"
        end)
        _hoverTarget = moProxy
    end

    C_Timer.After(0.5, UpdateVisibility)
end
