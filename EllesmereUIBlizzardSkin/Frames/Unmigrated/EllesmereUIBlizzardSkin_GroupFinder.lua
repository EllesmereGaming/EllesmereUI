if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBlizzardSkin_GroupFinder.lua
--  Dark, minimal reskin of Blizzard's Group Finder window (PVEFrame): Dungeon
--  Finder, Premade Groups (LFGList), Raid Finder, and the Mythic+ panel, themed
--  to match the rest of EllesmereUI (CharacterSheet / Bags house style).
--
--  Scope: this file owns the PVEFrame WINDOW and everything docked inside it
--  (shell, bottom tabs, left category rail, the LFD / RaidFinder / LFGList /
--  Challenges panels and their widgets). Transient floating popups (the ready
--  dialog, the premade invite/application dialogs, the role-check popup) are
--  owned by the separate "Reskin Queue Popup" feature and are NOT touched here.
--
--  Taint / secret-value safety (read before editing):
--   - All per-frame skin state lives in an EXTERNAL weak-keyed table (FFD), never
--     as custom keys on Blizzard frame tables. (CLAUDE.md hard rule.)
--   - Visual-only: we SetAlpha(0) native textures and lay our own layers under
--     them. We NEVER Hide/Show/SetParent a Blizzard frame and never recurse
--     EnableMouse over the frame tree.
--   - Post-hooks only (hooksecurefunc) on globals/methods; HookScript (never
--     SetScript) on secure frames. The original secure handler always runs first.
--   - We NEVER read per-result/per-member search data. In Midnight the browse/
--     apply phase makes GetSearchResultInfo (and member/leader info) SECRET, and
--     reading it throws. We only restyle row regions, never inspect their data.
--   - The whole skin is gated on EllesmereUIDB.reskinLFGMenu; when off, no hooks
--     are installed and the file costs nothing.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = EllesmereUI
local issecretvalue = issecretvalue or function() return false end

-- Shared primitives from the window engine (loads before this file).
local WSkin = ns.WSkin
-- Our per-frame state lives in our OWN weak table: the engine's uses the same
-- generic keys (border, skinned, bg, x ...) for its own skins, so a shared
-- table would let whichever skinner runs second silently no-op on a frame both
-- touch. The engine's table is read for one key only: the Modern backdrop
-- AdoptShell files there (modernBg).
local FFD, GetFFD = EllesmereUI.NewFrameData()
local EngineFFD = WSkin.FFD
local Theme, ResolveTheme = WSkin.Theme, WSkin.ResolveTheme
local SolidTex, FadeRegions = WSkin.SolidTex, WSkin.FadeRegions

-------------------------------------------------------------------------------
--  Enable gate. Independent toggle, default on (not tied to any master reskin).
-------------------------------------------------------------------------------
local function SkinEnabled()
    return (not EllesmereUIDB or EllesmereUIDB.reskinLFGMenu ~= false)
        and not (EllesmereUI.BlizzWindowSkinsKilled and EllesmereUI.BlizzWindowSkinsKilled())
end

-- Unlike WSkin.AddBorder: OVERLAY/7 strips at the default container level.
local function AddBorder(frame, r, g, b, a)
    if GetFFD(frame).border then return end
    local PP = EUI and (EUI.PanelPP or EUI.PP)
    if PP and PP.CreateBorder then
        PP.CreateBorder(frame, r or Theme.brdR, g or Theme.brdG, b or Theme.brdB, a or Theme.brdA, 1, "OVERLAY", 7)
        GetFFD(frame).border = true
    end
end

-- Frames we have skinned; re-flattened whenever Blizzard repaints (tab switch,
-- category click). Strong refs are fine: these are all permanent frames.
local _restrip = {}
local function Register(frame, keep) if frame then _restrip[frame] = keep or true end end
local function Restrip()
    for frame, keep in pairs(_restrip) do
        if frame and not frame:IsForbidden() then
            local k = (type(keep) == "table") and keep or nil
            local d = FFD[frame]
            -- Protect every texture we created ourselves: the backdrop pieces,
            -- the hover highlight, and state bars. Without this the re-strip
            -- pass zeroes our own hover/selection art along with Blizzard's.
            if d then
                k = k or {}
                if d.bg then k[d.bg] = true end
                if d.bgOverlay then k[d.bgOverlay] = true end
                if d.topBar then k[d.topBar] = true end
                if d.hover then k[d.hover] = true end
                if d.selWash then k[d.selWash] = true end
                if d.leftWash then k[d.leftWash] = true end
                if d.leftSep then k[d.leftSep] = true end
            end
            -- AdoptShell's Modern flat backdrop (the style's only background)
            -- lives in the ENGINE's table.
            local ed = EngineFFD[frame]
            if ed and ed.modernBg then
                k = k or {}
                k[ed.modernBg] = true
            end
            FadeRegions(frame, k)
        end
    end
end

-------------------------------------------------------------------------------
--  Primitive skinners
-------------------------------------------------------------------------------

local function SkinAtlasPanel(frame)
    if not frame or frame:IsForbidden() then return end
    local d = GetFFD(frame)
    local keep = {}
    if d.bg then keep[d.bg] = true end
    if d.bgOverlay then keep[d.bgOverlay] = true end
    if d.topBar then keep[d.topBar] = true end
    if d.leftWash then keep[d.leftWash] = true end
    if d.leftSep then keep[d.leftSep] = true end
    local ed = EngineFFD[frame]
    if ed and ed.modernBg then keep[ed.modernBg] = true end
    FadeRegions(frame, keep)
    Register(frame, true)
    if not d.bg then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        bg:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
        bg:SetAllPoints(frame)
        d.bg = bg
        local overlay = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        overlay:SetColorTexture(0, 0, 0, 0.62)
        overlay:SetAllPoints(frame)
        d.bgOverlay = overlay

        -- Black top bar behind the window title, matching the engine shell's
        -- strip. Sits above both style backdrops (-8/-7/-6) and below content.
        local topBar = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
        topBar:SetColorTexture(0, 0, 0, 0.5)
        topBar:SetPoint("TOPLEFT")
        topBar:SetPoint("TOPRIGHT")
        topBar:SetHeight(25)
        d.topBar = topBar

        ns.WSkin.FitBackdropOnResize(frame, bg)
    end
    if ns.WSkin and ns.WSkin.AdoptShell then
        ns.WSkin.AdoptShell("lfg", frame, d.bg, d.bgOverlay)
    end
    if ns.WSkin and ns.WSkin.AtlasBorder then
        ns.WSkin.AtlasBorder(frame)
    else
        AddBorder(frame)
    end
end

-- Flat solid panel. opts.noBg = strip only (let the parent backdrop show through);
-- opts.inset = darker nested fill; opts.noBorder = skip border.
local function SkinPanel(frame, opts)
    if not frame or frame:IsForbidden() then return end
    opts = opts or {}
    local d = GetFFD(frame)
    local keep = {}
    if d.bg then keep[d.bg] = true end
    FadeRegions(frame, keep)
    Register(frame, true)
    if not d.bg and not opts.noBg then
        local r, g, b, a = Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA
        if opts.inset then r, g, b, a = Theme.insetR, Theme.insetG, Theme.insetB, Theme.insetA end
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        bg:SetColorTexture(r, g, b, a)
        bg:SetAllPoints(frame)
        d.bg = bg
    end
    if not opts.noBorder then AddBorder(frame) end
end

-- Strip an InsetFrameTemplate child (its Bg + rounded box) so it blends into the
-- panel backdrop instead of showing a nested box.
local function FadeInset(inset)
    if not inset or inset:IsForbidden() then return end
    FadeRegions(inset)
    if inset.Bg then inset.Bg:SetAlpha(0) end
    if inset.NineSlice then FadeRegions(inset.NineSlice) end
    Register(inset, true)
end

-- Generic action button -> flat dark block with hover. keepKeys preserves named
-- regions (e.g. {"Icon"}); never reads any data.
local function SkinButton(btn, keepKeys)
    if not btn or btn:IsForbidden() then return end
    local d = GetFFD(btn)
    if d.skinned then return end
    d.skinned = true

    local keep = {}
    if keepKeys then
        for _, k in ipairs(keepKeys) do
            local r = btn[k]; if r then keep[r] = true end
        end
    end
    FadeRegions(btn, keep)
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        local fn = btn[getter]
        local t = fn and fn(btn)
        if t and not keep[t] then t:SetAlpha(0) end
    end
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftSeparator", "RightSeparator" }) do
        local r = btn[k]; if r and not keep[r] and r.SetAlpha then r:SetAlpha(0) end
    end

    local fill = SolidTex(btn, "BACKGROUND", Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    fill:SetAllPoints(btn)
    d.bg = fill
    AddBorder(btn)

    local hover = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0.1)
    hover:SetAllPoints(btn)
    d.hover = hover

    -- Button labels keep Blizzard's font (no-font widget policy).
    Register(btn, keep)
end

-- Seat a button 5px higher (one-shot: captured original anchors + fixed lift,
-- so repeated skin passes never compound it). Handles multi-point anchoring by
-- lifting every point, not just the first.
local function LiftButton(btn)
    if not btn or btn:IsForbidden() then return end
    local d = GetFFD(btn)
    if d.lifted then return end
    local n = btn:GetNumPoints() or 0
    if n < 1 then return end
    local pts = {}
    for i = 1, n do
        local p, rel, rp, x, y = btn:GetPoint(i)
        if not p then return end
        pts[i] = { p, rel, rp, x or 0, (y or 0) + 5 }
    end
    d.lifted = true
    btn:ClearAllPoints()
    for i = 1, #pts do local t = pts[i]; btn:SetPoint(t[1], t[2], t[3], t[4], t[5]) end
end

-- Search / input box -> flat block, keep the magnifier + clear button art.
local function SkinEditBox(eb)
    if not eb or eb:IsForbidden() then return end
    local d = GetFFD(eb)
    if d.bg then return end
    FadeRegions(eb)
    for _, k in ipairs({ "Left", "Right", "Middle" }) do
        local r = eb[k]; if r and r.SetAlpha then r:SetAlpha(0) end
    end
    local fill = SolidTex(eb, "BACKGROUND", 0.02, 0.02, 0.02, 1)
    fill:SetAllPoints(eb)
    d.bg = fill
    AddBorder(eb, 0.25, 0.25, 0.25, 1)
end

-- Checkbox -> the guild-roster "Show Offline Members" treatment: strip ALL
-- native art (regions + state textures) and drop a dedicated 14x14 bordered
-- box on the left, with a green tick when checked and a soft wash on
-- hover-or-checked. State is driven off the Blizzard checkbox via hooks so it
-- always mirrors the real value (no writing to the Blizzard frame's table).
local function SkinCheckbox(cb)
    if not cb or cb:IsForbidden() then return end
    local d = GetFFD(cb)
    if d.skinned then return end
    d.skinned = true
    local regions = { cb:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r.IsObjectType and r:GetObjectType() == "Texture" and r.SetTexture then
            r:SetTexture("")
        end
    end
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture",
                         "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
        local t = cb[g] and cb[g](cb)
        if t and t.SetTexture then t:SetTexture("") end
    end
    local boxF = CreateFrame("Frame", nil, cb)
    boxF:SetSize(14, 14)
    boxF:SetPoint("LEFT", cb, "LEFT", 4, 0)
    local fill = SolidTex(boxF, "BACKGROUND", 0.02, 0.02, 0.02, 1)
    fill:SetAllPoints(boxF)
    d.bg = fill
    AddBorder(boxF, 0.25, 0.25, 0.25, 1)
    local tick = boxF:CreateTexture(nil, "OVERLAY")
    tick:SetPoint("TOPLEFT", 3, -3)
    tick:SetPoint("BOTTOMRIGHT", -3, 3)
    WSkin.AccentTick(tick)
    local wash = SolidTex(boxF, "ARTWORK", 1, 1, 1, 0.1)
    wash:SetAllPoints(boxF)
    wash:Hide()
    local hovering = false
    local function updState()
        local checked = cb:GetChecked()
        if issecretvalue(checked) then
            -- LFGList apply-phase data can make the checked state SECRET, and
            -- boolean-testing it throws. Bind the tick straight off the secret
            -- via the boolean-accepting alpha setter; the wash tracks hover
            -- only while the state is unreadable.
            -- 12.2 UNTAGGED [CheckButton:GetChecked]: a state no setter takes
            -- leaves the tick's last look. Once tagged, drop the IS_122 half.
            if tick.SetAlphaFromBoolean and (EllesmereUI.IS_122 ~= true
               or EllesmereUI.SecretTakes("GetChecked", "Toggle", checked)) then
                tick:Show()
                tick:SetAlphaFromBoolean(checked, 1, 0)
            end
            wash:SetShown(hovering)
            return
        end
        checked = checked and true or false
        tick:SetAlpha(1)
        tick:SetShown(checked)
        wash:SetShown(hovering or checked)
    end
    cb:HookScript("OnEnter", function() hovering = true; updState() end)
    cb:HookScript("OnLeave", function() hovering = false; updState() end)
    cb:HookScript("OnClick", updState)
    hooksecurefunc(cb, "SetChecked", updState)
    updState()
end

-- Modern dropdown / selector -> flat block. Heavily nil-guarded because the
-- dropdown template changes shape across builds; a mismatch simply no-ops.
local function SkinDropdown(dd)
    if not dd or dd:IsForbidden() then return end
    local d = GetFFD(dd)
    if d.skinned then return end
    d.skinned = true
    FadeRegions(dd)
    -- Legacy UIDropDownMenu textures, if present.
    local name = dd.GetName and dd:GetName()
    if name then
        for _, suffix in ipairs({ "Left", "Middle", "Right" }) do
            local r = _G[name .. suffix]; if r and r.SetAlpha then r:SetAlpha(0) end
        end
    end
    if dd.Background then dd.Background:SetAlpha(0) end
    if dd.Texture then dd.Texture:SetAlpha(0) end
    local fill = SolidTex(dd, "BACKGROUND", Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    fill:SetAllPoints(dd)
    d.bg = fill
    AddBorder(dd, 0.25, 0.25, 0.25, 1)
    -- Slight lighten on hover.
    local hover = SolidTex(dd, "HIGHLIGHT", 1, 1, 1, 0.05)
    hover:SetAllPoints(dd)
    d.hover = hover
    -- Our own arrow on the right (Blizzard's is faded with the rest).
    -- Sized to the atlas's native 62x44 aspect.
    local arrow = dd:CreateTexture(nil, "OVERLAY")
    arrow:SetAtlas("Azerite-PointingArrow")
    arrow:SetSize(14, 10)
    arrow:SetPoint("RIGHT", dd, "RIGHT", -6, 0)
    d.arrow = arrow
end

-- MinimalScrollBar -> strip track/arrows; the thumb becomes a slim 5px white
-- strip centered in the thumb's hit area (the house scrollbar look).
local function SkinScrollBar(sb)
    if not sb or sb:IsForbidden() then return end
    local d = GetFFD(sb)
    if d.skinned then return end
    d.skinned = true
    for _, k in ipairs({ "Back", "Forward" }) do
        local b = sb[k]
        if b then
            FadeRegions(b)
            if b.Texture then b.Texture:SetAlpha(0) end
        end
    end
    local track = sb.Track
    if track then FadeRegions(track) end
    local thumb = (track and track.Thumb) or (sb.GetThumb and sb:GetThumb())
    if thumb and not GetFFD(thumb).bg then
        FadeRegions(thumb)
        local t = SolidTex(thumb, "ARTWORK", 1, 1, 1, 0.3)
        t:SetPoint("TOP", thumb, "TOP", 0, 0)
        t:SetPoint("BOTTOM", thumb, "BOTTOM", 0, 0)
        t:SetWidth(4)
        GetFFD(thumb).bg = t
    end
end

-- Close (X) button -> strip art, draw the house close glyph (the engine's).
local SkinCloseButton = WSkin.CloseButton

-- PVEFrame bottom tab -> CharacterSheet tab pattern (bg + accent underline when
-- active). Visuals driven by UpdateTabVisuals (reads PVEFrame.selectedTab).
local function SkinTab(tab)
    if not tab or tab:IsForbidden() then return end
    local d = GetFFD(tab)
    if d.bg then return end
    local regions = { tab:GetRegions() }
    for j = 1, #regions do
        local r = regions[j]
        if r and r:GetObjectType() == "Texture" then
            r:SetTexture("")
            if r.SetAtlas then r:SetAtlas("") end
        end
    end
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
        if tab[k] then tab[k]:SetTexture("") end
    end
    local hl = tab.GetHighlightTexture and tab:GetHighlightTexture()
    if hl then hl:SetTexture("") end

    d.bg = SolidTex(tab, "BACKGROUND", 0.068, 0.056, 0.052, 1)
    d.bg:SetAllPoints()

    local activeHL = tab:CreateTexture(nil, "ARTWORK", nil, -6)
    activeHL:SetAllPoints()
    activeHL:SetColorTexture(1, 1, 1, 0.02)
    activeHL:SetBlendMode("ADD")
    activeHL:Hide()
    d.activeHL = activeHL

    local blizLabel = tab.GetFontString and tab:GetFontString()
    local labelText = (blizLabel and blizLabel:GetText()) or ""
    if blizLabel then blizLabel:SetTextColor(0, 0, 0, 0) end
    if tab.SetPushedTextOffset then tab:SetPushedTextOffset(0, 0) end

    local label = tab:CreateFontString(nil, "OVERLAY")
    label:SetFont(Theme.fontPath, 11, "")
    label:SetPoint("CENTER", tab, "CENTER", 0, 0)
    label:SetText(labelText)
    d.label = label
    hooksecurefunc(tab, "SetText", function(_, newText)
        if newText and d.label then d.label:SetText(newText) end
    end)

    local underline = tab:CreateTexture(nil, "OVERLAY", nil, 6)
    if EUI and EUI.PanelPP and EUI.PanelPP.DisablePixelSnap then
        EUI.PanelPP.DisablePixelSnap(underline)
        underline:SetHeight(EUI.PanelPP.mult or 1)
    else
        underline:SetHeight(1)
    end
    underline:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
    underline:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
    -- Color + visibility follow the Blizzard Window Skins "Global Options"
    -- accent-bar setting; the window-skin engine recolors registered
    -- underlines on option edits and accent changes.
    local wsk = ns.WSkin
    if wsk and wsk.AccentBarColor then
        local ur, ug, ub = wsk.AccentBarColor()
        underline:SetColorTexture(ur, ug, ub, 1)
        if wsk.RegisterAccentUnderline then wsk.RegisterAccentUnderline(underline) end
    else
        underline:SetColorTexture(Theme.accR, Theme.accG, Theme.accB, 1)
        EUI.RegAccent({ type = "solid", obj = underline, a = 1 })
    end
    underline:Hide()
    d.underline = underline
end

local _gfLooksHooked = false
-- The left rail zone (wash + divider) belongs only to tabs that HAVE a left
-- category rail: Dungeons & Raids (GroupFinderFrame) and PvP (PVPUIFrame). It
-- is anchored to PVEFrame, so without this it persists onto the Mythic+ tab
-- (which has no rail). Gate its visibility on a rail-owning frame being shown.
local function UpdateRailZone()
    local d = PVEFrame and FFD[PVEFrame]
    if not d then return end
    local show = (GroupFinderFrame and GroupFinderFrame:IsShown())
        or (_G.PVPUIFrame and _G.PVPUIFrame:IsShown()) or false
    if d.leftWash then d.leftWash:SetShown(show and true or false) end
    if d.leftSep then d.leftSep:SetShown(show and true or false) end
end

local function UpdateTabVisuals()
    if not PVEFrame then return end
    UpdateRailZone()
    local sel = PVEFrame.selectedTab or 1
    local barsOn = not (ns.WSkin and ns.WSkin.AccentBarShown) or ns.WSkin.AccentBarShown()
    for i = 1, 4 do
        local tab = _G["PVEFrameTab" .. i]
        local d = tab and FFD[tab]
        if d then
            local isActive = (sel == i)
            if d.label then d.label:SetTextColor(1, 1, 1, isActive and 1 or 0.5) end
            if d.underline then d.underline:SetShown(isActive and barsOn) end
            if d.activeHL then d.activeHL:SetShown(isActive) end
        end
    end
    if not _gfLooksHooked and ns.WSkin and ns.WSkin.OnLooksChanged then
        _gfLooksHooked = true
        ns.WSkin.OnLooksChanged(UpdateTabVisuals)
    end
end

-- Left category rail buttons use the parentKey form GroupFinderFrame.groupButtonN
-- in modern clients; fall back to the older global name if absent.
local function CategoryButton(i)
    return (GroupFinderFrame and GroupFinderFrame["groupButton" .. i]) or _G["GroupFinderFrameGroupButton" .. i]
end

-- Left category rail button (GroupFinderGroupButtonTemplate): keep the icon,
-- flatten the rest, add a selected-state accent border. opts.keepRing spares
-- the icon's ring border (PvP rail keeps it per user; D&R strips it); opts.grow
-- is how much taller the button gets (12).
-- Re-apply a rail button's converted anchors from its stored spec. Chained
-- buttons hang off the previous button; the chain root pins to the rail wash.
local function ApplyRailAnchors(btn)
    local d = FFD[btn]
    local a = d and d.railAnchors
    if not a then return end
    btn:ClearAllPoints()
    if a.rel then
        btn:SetPoint("TOPLEFT", a.rel, "BOTTOMLEFT", 0, a.y)
        btn:SetPoint("TOPRIGHT", a.rel, "BOTTOMRIGHT", 0, a.y)
    else
        btn:SetPoint("TOPLEFT", a.wash, "TOPLEFT", 0, a.y)
        btn:SetPoint("TOPRIGHT", a.wash, "TOPRIGHT", 0, a.y)
    end
end

local function SkinCategoryButton(btn, opts)
    if not btn or btn:IsForbidden() then return end
    local d = GetFFD(btn)
    d.isRail = true
    -- Full-width cards: pin both side edges to the rail-column wash so every
    -- card runs edge-to-edge (offset guesses always left a gap against the
    -- stock insets). One-shot per button, retries until laid out. The chain
    -- root keeps its exact vertical seat; chained buttons keep their vertical
    -- gap (closed 10px) and ride the 12px-taller previous button down.
    if not d.railWide then
        local h = btn:GetHeight()
        local pd = PVEFrame and FFD[PVEFrame]
        local wash = pd and pd.leftWash
        if h and h > 10 and wash and btn:GetTop() and wash:GetTop() then
            d.railWide = true
            btn:SetHeight(h + (opts and opts.grow or 12))
            local p, rel, rp, x, y = btn:GetPoint(1)
            if p and rel and FFD[rel] and FFD[rel].isRail then
                d.railAnchors = { rel = rel, y = (y or 0) + 10 }
            else
                d.railAnchors = { wash = wash, y = btn:GetTop() - wash:GetTop() }
            end
            ApplyRailAnchors(btn)
            -- Blizzard re-anchors these buttons from its own layout passes
            -- (the PvP rail re-seats on every show), stomping a one-shot
            -- conversion: re-assert ours synchronously, reentry-guarded.
            hooksecurefunc(btn, "SetPoint", function()
                if d.inPin then return end
                d.inPin = true
                ApplyRailAnchors(btn)
                d.inPin = false
            end)
        end
    end
    -- Icon (and its ring, so the border keeps hugging it) 10px smaller and
    -- shifted 3px right; the BUTTON keeps its stock size. Outside the skinned
    -- guard so it retries per pass until the icon has a laid-out size.
    local icon0 = btn.icon or btn.Icon
    if icon0 and not GetFFD(icon0).shrunk then
        local w, h = icon0:GetSize()
        if w and h and w > 10 and h > 10 then
            GetFFD(icon0).shrunk = true
            icon0:SetSize(w - 10, h - 10)
            local np = icon0:GetNumPoints() or 0
            local pts, ok = {}, np > 0
            for i = 1, np do
                local p, rel, rp, x, y = icon0:GetPoint(i)
                if not p then ok = false break end
                pts[i] = { p, rel, rp, (x or 0) + 3, y or 0 }
            end
            if ok then
                icon0:ClearAllPoints()
                for i = 1, #pts do local t = pts[i]; icon0:SetPoint(t[1], t[2], t[3], t[4], t[5]) end
            end
            local ring0 = btn.ring or btn.Ring
            if ring0 and ring0.GetSize then
                local rw, rh = ring0:GetSize()
                if rw and rh and rw > 10 and rh > 10 then
                    ring0:SetSize(rw - 10, rh - 10)
                end
            end
        end
    end
    if d.skinned then return end
    d.skinned = true

    local keep = {}
    -- D&R buttons use lowercase keys (icon/ring); the PvP queue buttons use
    -- capitalized ones (Icon/Ring). Same template family otherwise.
    local icon = btn.icon or btn.Icon
    if icon then keep[icon] = true end
    if btn.bgGlow then btn.bgGlow:SetAlpha(0) end
    local ring = btn.ring or btn.Ring
    if ring then
        if opts and opts.keepRing then
            keep[ring] = true
        else
            ring:SetAlpha(0)
        end
    end
    FadeRegions(btn, keep)
    local hl = btn.GetHighlightTexture and btn:GetHighlightTexture()
    if hl then hl:SetAlpha(0) end

    -- Card look matches the Guild & Communities sidebar entries: the same dialog-sheet
    -- card atlas at half strength, pulled in 2px top and bottom so stacked tabs never
    -- sit flush. No border -- the card art carries its own soft edge. The stock
    -- template clips child regions to the button rect, which swallows any card overhang
    -- -- unclip so the art can reach the edges.
    if btn.SetClipsChildren then btn:SetClipsChildren(false) end
    local card = btn:CreateTexture(nil, "BACKGROUND")
    card:SetAtlas("Ui-Dialog-New-Background")
    card:SetAlpha(0.5)
    -- Horizontal overhang compensates for the atlas's baked-in transparent
    -- margins (and the rail column's own inset from the window edge) so the
    -- VISIBLE art reads edge-to-edge (user-measured offsets).
    card:SetPoint("TOPLEFT", btn, "TOPLEFT", -6, -2)
    card:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, 2)
    d.bg = card

    -- Hover + active wash: subtle white clamped 3px inside the card rect
    -- (the card atlas bakes in soft transparent edges, so a wash on the full
    -- rect reads bigger than the visible art).
    local hover = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0.05)
    hover:SetPoint("TOPLEFT", card, "TOPLEFT", 3, -3)
    hover:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -3, 3)
    d.hover = hover

    -- Held on while this category is selected.
    local selWash = SolidTex(btn, "ARTWORK", 1, 1, 1, 0.05)
    selWash:SetPoint("TOPLEFT", card, "TOPLEFT", 3, -3)
    selWash:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -3, 3)
    selWash:Hide()
    d.selWash = selWash

    -- Re-derive the selection visuals after Blizzard's own click handler has
    -- processed the category change.
    if opts and opts.onSelect then
        btn:HookScript("OnClick", opts.onSelect)
    end

    -- Category button labels keep Blizzard's font (no-font widget policy).
    Register(btn, keep)
end

-- Latest selection captured from Blizzard's own select call (authoritative
-- when available; the frame state fields proved unreliable in Midnight).
local _gfSelIndex
local _pvpSel

-- Resolve the selected rail entry from the strongest available signal:
-- captured select-call arg > CheckButton checked state > Blizzard's own
-- selection glow (we alpha-0 it, but Blizzard still Show/Hides it; only
-- trusted when exactly one is shown, i.e. it behaves like a selection) >
-- legacy holder-frame selection fields. Returns an index or a button.
local function ResolveRailSelection(getBtn, captured, holder)
    if captured ~= nil then return captured end
    for i = 1, 4 do
        local b = getBtn(i)
        if b and b.GetChecked then
            local c = b:GetChecked()
            -- Secret checked state is unreadable; fall through to the next
            -- signal in the cascade instead of boolean-testing it.
            if not issecretvalue(c) and c then return i end
        end
    end
    local glowSel, glowCount = nil, 0
    for i = 1, 4 do
        local b = getBtn(i)
        local g = b and (b.bgGlow or b.bg or b.SelectedTexture)
        if g and g.IsShown and g:IsShown() then
            glowCount = glowCount + 1
            glowSel = i
        end
    end
    if glowCount == 1 then return glowSel end
    return holder and (holder.selection or holder.selectionIndex) or nil
end

local function UpdateCategorySelection()
    local sel = ResolveRailSelection(CategoryButton, _gfSelIndex, _G.GroupFinderFrame)
    for i = 1, 4 do
        local btn = CategoryButton(i)
        local d = btn and FFD[btn]
        if d and d.selWash then
            d.selWash:SetShown((sel == i or sel == btn) and true or false)
        end
    end
end

-------------------------------------------------------------------------------
--  Frame-specific skins
-------------------------------------------------------------------------------

local function Skin_PVEFrame()
    if not PVEFrame then return end
    SkinAtlasPanel(PVEFrame)

    -- Portrait (top-left eye icon) lives in a child container the frame-level
    -- strip does not reach.
    local pc = PVEFrame.PortraitContainer
    if pc then FadeRegions(pc); Register(pc, true) end
    if PVEFrame.portrait and PVEFrame.portrait.SetAlpha then PVEFrame.portrait:SetAlpha(0) end
    if PVEFramePortrait and PVEFramePortrait.SetAlpha then PVEFramePortrait:SetAlpha(0) end
    if PVEFrame.shadows then FadeRegions(PVEFrame.shadows); Register(PVEFrame.shadows, true) end

    local closeBtn = PVEFrame.CloseButton or _G.PVEFrameCloseButton
    if closeBtn then SkinCloseButton(closeBtn) end

    -- Left column inset: strip its art so the shell backdrop shows through.
    local leftInset = PVEFrame.Inset or _G["PVEFrameLeftInset"]
    if leftInset then SkinPanel(leftInset, { noBg = true, noBorder = true }) end

    -- Rail zone: 10% black wash over the LEFT sidebar column + a
    -- 1-physical-px divider on its right edge, between the rail tabs and the
    -- content. Rides the left inset's rect (the definitive rail column).
    local d = GetFFD(PVEFrame)
    if not d.leftWash then
        local px = 1
        local PPx = EUI and EUI.PP
        local es = PVEFrame:GetEffectiveScale()
        if PPx and PPx.perfect and es and es > 0 then px = PPx.perfect / es end
        local wash = PVEFrame:CreateTexture(nil, "BACKGROUND", nil, -6)
        wash:SetColorTexture(0, 0, 0, 0.1)
        if leftInset then
            wash:SetAllPoints(leftInset)
        else
            wash:SetPoint("TOPLEFT", PVEFrame, "TOPLEFT", 7, -62)
            wash:SetPoint("BOTTOMRIGHT", PVEFrame, "BOTTOMLEFT", 206, 7)
        end
        d.leftWash = wash
        local sep = PVEFrame:CreateTexture(nil, "ARTWORK")
        sep:SetColorTexture(0.15, 0.15, 0.15, 1)
        sep:SetWidth(px)
        sep:SetPoint("TOPLEFT", wash, "TOPRIGHT", 0, 0)
        sep:SetPoint("BOTTOMLEFT", wash, "BOTTOMRIGHT", 0, 0)
        d.leftSep = sep
    end
    -- The Window Skins Corner Radius: this file's own layers at the window's
    -- corners (the title bar, the rail wash and its divider) round with the
    -- shell's backdrop and atlas border, our textures only.
    if ns.WSkin and ns.WSkin.ShellRoundLayers then
        ns.WSkin.ShellRoundLayers(PVEFrame, d.topBar, d.leftWash, d.leftSep)
    end

    local pveTabs = {}
    for i = 1, 4 do
        local tab = _G["PVEFrameTab" .. i]
        if tab then SkinTab(tab); pveTabs[#pveTabs + 1] = tab end
    end
    if ns.WSkin and ns.WSkin.NormalizeTabRow then ns.WSkin.NormalizeTabRow(pveTabs) end
    UpdateTabVisuals()
end

local function Skin_GroupFinder()
    for i = 1, 4 do
        local gb = CategoryButton(i)
        if gb then SkinCategoryButton(gb, { keepRing = true, onSelect = UpdateCategorySelection }) end
    end
    UpdateCategorySelection()

    -- Dungeon Finder (LFD)
    if LFDParentFrame then SkinPanel(LFDParentFrame, { noBg = true, noBorder = true }) end
    if _G.LFDParentFrameInset then FadeInset(_G.LFDParentFrameInset) end
    if LFDQueueFrame then SkinPanel(LFDQueueFrame, { noBg = true, noBorder = true }) end
    if LFDQueueFrameRandomScrollFrame then SkinPanel(LFDQueueFrameRandomScrollFrame, { noBg = true, noBorder = true }) end
    if LFDQueueFrameFindGroupButton then
        SkinButton(LFDQueueFrameFindGroupButton)
        LiftButton(LFDQueueFrameFindGroupButton)
    end
    if _G.LFDQueueFrameTypeDropdown then SkinDropdown(_G.LFDQueueFrameTypeDropdown) end
    local lfdSB = _G["LFDQueueFrameRandomScrollFrameScrollBar"]
        or (LFDQueueFrameRandomScrollFrame and LFDQueueFrameRandomScrollFrame.ScrollBar)
    if lfdSB then SkinScrollBar(lfdSB) end
    if _G.LFDQueueFrameSpecific and _G.LFDQueueFrameSpecific.ScrollBar then SkinScrollBar(_G.LFDQueueFrameSpecific.ScrollBar) end
end

-- Premade Groups category buttons (Dungeons / Raids / Arenas / ...): the base
-- button skin plus a white selection wash held on while that category is the
-- active pick, matching the left sidebar rail's active state.
local function SkinLFGCategoryButton(btn)
    if not btn or btn:IsForbidden() then return end
    SkinButton(btn)
    local d = GetFFD(btn)
    if not d.selWash then
        -- ARTWORK below the button label (sublevel -1) and above the fill.
        local selWash = SolidTex(btn, "ARTWORK", 1, 1, 1, 0.05, -1)
        selWash:SetAllPoints(btn)
        selWash:Hide()
        d.selWash = selWash
    end
    -- Match the sidebar rail: hover + active both 0.05 white.
    if d.hover then d.hover:SetColorTexture(1, 1, 1, 0.05) end
end

-- Is this category button the active pick? Blizzard's authoritative state is
-- CategorySelection.selectedCategory (+ selectedFilters), matched against each
-- button's own categoryID/filters. This is why SelectedTexture:IsShown() failed
-- for the first button: Blizzard HIDES that texture in the AddButton rebuild
-- and re-derives selection from the ID, and the first category is auto-selected
-- by default (never passing through the click hook).
local function IsLFGCategorySelected(cs, btn)
    return cs.selectedCategory ~= nil
        and btn.categoryID == cs.selectedCategory
        and btn.filters == cs.selectedFilters
end

local function UpdateLFGCategorySelection()
    local CS = LFGListFrame and LFGListFrame.CategorySelection
    if not (CS and CS.CategoryButtons) then return end
    for _, btn in ipairs(CS.CategoryButtons) do
        local d = FFD[btn]
        if d and d.selWash then
            d.selWash:SetShown(IsLFGCategorySelected(CS, btn) and true or false)
        end
    end
end

local function Skin_LFGList()
    if not LFGListFrame then return end

    local CS = LFGListFrame.CategorySelection
    if CS then
        SkinPanel(CS, { noBg = true, noBorder = true })
        if CS.Inset then FadeInset(CS.Inset) end
        if CS.CategoryButtons then
            for _, b in ipairs(CS.CategoryButtons) do SkinLFGCategoryButton(b) end
            UpdateLFGCategorySelection()
        end
        -- Blizzard rebuilds every category button through AddButton on the
        -- initial show AND on every selection change (SelectButton ->
        -- UpdateCategoryButtons -> AddButton per button), so this is the one
        -- hook that catches the default selection and every click alike.
        if LFGListCategorySelection_AddButton and not GetFFD(CS).addBtnHook then
            GetFFD(CS).addBtnHook = true
            hooksecurefunc("LFGListCategorySelection_AddButton", function(cs, btnIndex, categoryID, filters)
                local b = cs and cs.CategoryButtons and cs.CategoryButtons[btnIndex]
                if not b or b:IsForbidden() then return end
                SkinLFGCategoryButton(b)
                local d = FFD[b]
                if d and d.selWash then
                    local sel = (cs.selectedCategory == categoryID) and (cs.selectedFilters == filters)
                    d.selWash:SetShown(sel and true or false)
                end
            end)
        end
        if CS.FindGroupButton then SkinButton(CS.FindGroupButton); LiftButton(CS.FindGroupButton) end
        if CS.StartGroupButton then SkinButton(CS.StartGroupButton); LiftButton(CS.StartGroupButton) end
    end

    local SP = LFGListFrame.SearchPanel
    if SP then
        SkinPanel(SP, { noBg = true, noBorder = true })
        if SP.ResultsInset then FadeInset(SP.ResultsInset) end
        if SP.SearchBox then SkinEditBox(SP.SearchBox) end
        -- The suggestions under the search box, and the button a search with no
        -- result offers.
        SkinPanel(SP.AutoCompleteFrame)
        if SP.ScrollBox then SkinButton(SP.ScrollBox.StartGroupButton) end
        if SP.FilterButton then SkinButton(SP.FilterButton) end
        if SP.RefreshButton then WSkin.RefreshGlyph(SP.RefreshButton) end
        if SP.BackButton then SkinButton(SP.BackButton) end
        if SP.BackToGroupButton then SkinButton(SP.BackToGroupButton) end
        if SP.SignUpButton then SkinButton(SP.SignUpButton) end
        if SP.ScrollBar then SkinScrollBar(SP.ScrollBar) end
        -- The active-filter X, as on every other filter dropdown: it straddles
        -- the filter button's top edge, above the button's border.
        local reset = SP.FilterButton and SP.FilterButton.ResetButton
        if reset then WSkin.FilterResetX(reset, SP.FilterButton) end
    end

    local EC = LFGListFrame.EntryCreation
    if EC then
        SkinPanel(EC, { noBg = true, noBorder = true })
        if EC.Inset then FadeInset(EC.Inset) end
        if EC.CancelButton then SkinButton(EC.CancelButton) end
        if EC.ListGroupButton then SkinButton(EC.ListGroupButton) end
        if EC.Name then SkinEditBox(EC.Name) end
        if EC.Description then SkinEditBox(EC.Description) end
        for _, k in ipairs({ "GroupDropdown", "ActivityDropdown", "PlayStyleDropdown" }) do
            if EC[k] then SkinDropdown(EC[k]) end
        end
        for _, k in ipairs({ "ItemLevel", "MythicPlusRating", "PVPRating", "PvpItemLevel", "VoiceChat" }) do
            local req = EC[k]
            if req then
                if req.EditBox then SkinEditBox(req.EditBox) end
                if req.CheckButton then SkinCheckbox(req.CheckButton) end
                -- Voice chat's mode dropdown (where the row has one in place of a box)
                if req.Dropdown then SkinDropdown(req.Dropdown) end
            end
        end
        for _, k in ipairs({ "PrivateGroup", "CrossFactionGroup" }) do
            if EC[k] and EC[k].CheckButton then SkinCheckbox(EC[k].CheckButton) end
        end
    end

    -- The applicant viewer stays Blizzard's, like the search result rows: its
    -- updates run secret-value compares in Blizzard's code, and with this skin
    -- applied they error for raid leaders ("compare a secret number"; which
    -- write carries the taint is not pinned down). The viewer sits in
    -- PVEFrame's protected tree, so IsProtected() is true here and the block
    -- below does not run.
    local AV = LFGListFrame.ApplicationViewer
    if AV and not AV:IsProtected() then
        SkinPanel(AV, { noBg = true, noBorder = true })
        if AV.Inset then FadeInset(AV.Inset) end
        if AV.RefreshButton then WSkin.RefreshGlyph(AV.RefreshButton) end
        if AV.RemoveEntryButton then SkinButton(AV.RemoveEntryButton) end
        if AV.EditButton then SkinButton(AV.EditButton) end
        if AV.BrowseGroupsButton then SkinButton(AV.BrowseGroupsButton) end
        if AV.AutoAcceptButton then SkinCheckbox(AV.AutoAcceptButton) end
        for _, k in ipairs({ "NameColumnHeader", "RoleColumnHeader", "ItemLevelColumnHeader", "RatingColumnHeader" }) do
            if AV[k] then SkinButton(AV[k]) end
        end
        if AV.ScrollBar then SkinScrollBar(AV.ScrollBar) end
        if AV.InfoBackground then AV.InfoBackground:SetAlpha(0) end
    end

    -- Search result rows are left FULLY stock. We used to skin the per-row
    -- CancelButton (shown while you're applied/queued to that group), but that
    -- made the queued-state button read wrong, so it stays Blizzard's. We never
    -- read row data (secret in Midnight) or blanket-strip the row either.
end

-- Raid Finder leftover art. Blizzard re-raises the role inset's backdrop from
-- a path that fires when the panel shows (none of our restrip hooks cover that
-- transition), so this runs from both the skin pass AND an OnShow refade.
local _rbGuard = false
local function FadeRaidFinderArt()
    local ri = _G.RaidFinderFrameRoleInset
    if ri then
        FadeInset(ri)
        -- Explicit by key too: survives the case where Bg is not a direct
        -- region the sweep reaches.
        if ri.Bg and ri.Bg.SetAlpha then ri.Bg:SetAlpha(0) end
    end
    if _G.RaidFinderFrameBottomInset then FadeInset(_G.RaidFinderFrameBottomInset) end
    -- Role background (orange gradient behind the role buttons): Blizzard's
    -- rewards updaters (RaidFinderQueueFrameRewards_UpdateFrame and the shared
    -- LFGRewardsFrame_UpdateFrame) re-raise this art on every rewards/role/raid
    -- update, which is why one-shot fades never stuck. This helper is hooked to
    -- those updaters below, AND the art image itself is cleared so nothing
    -- shows even if a raise path slips through.
    local rb = _G.RaidFinderFrameRoleBackground
    if rb and rb.SetAlpha then
        _rbGuard = true
        rb:SetAlpha(0)
        _rbGuard = false
        if rb.SetTexture then rb:SetTexture("") end
        if rb.SetAtlas then rb:SetAtlas("") end
        local rd = GetFFD(rb)
        if not rd.alphaGuarded then
            rd.alphaGuarded = true
            hooksecurefunc(rb, "SetAlpha", function(t)
                if _rbGuard then return end
                _rbGuard = true
                t:SetAlpha(0)
                _rbGuard = false
            end)
        end
    end
    -- Questpaper scenic art behind the rewards list: re-textured by the same updaters.
    local qb = _G.RaidFinderQueueFrameBackground
    if qb and qb.SetAlpha then qb:SetAlpha(0) end
end

local _rfShowHooked = false
local function Skin_RaidFinder()
    if RaidFinderFrame then SkinPanel(RaidFinderFrame, { noBg = true, noBorder = true }) end
    FadeRaidFinderArt()
    if RaidFinderFrame and not _rfShowHooked then
        _rfShowHooked = true
        RaidFinderFrame:HookScript("OnShow", FadeRaidFinderArt)
    end
    if RaidFinderQueueFrame then SkinPanel(RaidFinderQueueFrame, { noBg = true, noBorder = true }) end
    if RaidFinderFrameFindRaidButton then
        SkinButton(RaidFinderFrameFindRaidButton)
        LiftButton(RaidFinderFrameFindRaidButton)
    end
    if _G.RaidFinderQueueFrameSelectionDropdown then SkinDropdown(_G.RaidFinderQueueFrameSelectionDropdown) end
    local rfSB = (_G.RaidFinderQueueFrameScrollFrame and _G.RaidFinderQueueFrameScrollFrame.ScrollBar)
        or _G.RaidFinderQueueFrameScrollFrameScrollBar
    if rfSB then SkinScrollBar(rfSB) end
end

-------------------------------------------------------------------------------
--  Reward tiles (Dungeon Finder + Raid Finder) and the M+ dungeon icon row.
-------------------------------------------------------------------------------

-- Rings and plates stacked on a LargeItemButtonTemplate icon. The same list the
-- quest reward tiles use, and for the same reason: IconBorder is a ROUNDED
-- quality ring drawn OVER the icon, so it defeats the square crop underneath
-- it, and NameFrame is the parchment plate behind the label.
local REWARD_ART = { "IconBorder", "IconOverlay", "IconOverlay2", "IconBorder2", "NameFrame" }

-- Rarity color for one reward tile, or nil for "no rarity" (border draws black).
-- Derived from the LFG reward API rather than the IconBorder ring: these tiles
-- never get SetItemButtonQuality, so the ring carries no color; the tile's
-- SetID(rewardIndex) + .dungeonID / .shortageIndex identify the reward.
local function RewardQualityColor(btn)
    local did, si = btn.dungeonID, btn.shortageIndex
    local id = btn.GetID and btn:GetID()
    if type(did) ~= "number" or type(id) ~= "number" or id <= 0 then return end
    -- `_` is declared LOCAL rather than left to fall through to the global of
    -- that name: this runs inside Blizzard's own call stack from a hook, and a
    -- stray global write from there is exactly the kind of thing this file's
    -- taint rules exist to avoid.
    local ok, _, numItems, rewardType, rewardID, quality
    if si ~= nil then
        if type(GetLFGDungeonShortageRewardInfo) ~= "function" then return end
        ok, _, _, numItems, _, rewardType, rewardID, quality =
            pcall(GetLFGDungeonShortageRewardInfo, did, si, id)
    else
        if type(GetLFGDungeonRewardInfo) ~= "function" then return end
        ok, _, _, numItems, _, rewardType, rewardID, quality =
            pcall(GetLFGDungeonRewardInfo, did, id)
    end
    if not ok then return end
    -- Currency CONTAINERS carry their own quality, not the raw currency's.
    -- Blizzard remaps it one line before it fills the tile, so a skin that
    -- skips this paints a bag of gold with the wrong rarity.
    if rewardType == "currency" and rewardID ~= nil and C_CurrencyInfo
       and C_CurrencyInfo.IsCurrencyContainer and CurrencyContainerUtil then
        local okC, isC = pcall(C_CurrencyInfo.IsCurrencyContainer, rewardID, numItems)
        if okC and isC then
            local okQ, _, _, _, q = pcall(CurrencyContainerUtil.GetCurrencyContainerInfo,
                                          rewardID, numItems, nil, nil, quality)
            if okQ then quality = q end
        end
    end
    if quality == nil or issecretvalue(quality) or type(quality) ~= "number" then return end
    local col = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if not (col and col.r) then return end
    -- Achromatic qualities (poor grey, common white) are not a cue -- they read
    -- as a colored border that happens to be grey. Same chroma test the engine
    -- applies when it reads a ring, so the two surfaces agree on what counts.
    local hi = math.max(col.r, col.g, col.b)
    local lo = math.min(col.r, col.g, col.b)
    if (hi - lo) <= 0.1 then return end
    return col.r, col.g, col.b
end

-- One reward tile, treated exactly like a quest reward: strip the rings and the
-- parchment plate, square the icon, put the rarity back as a SQUARE border.
local function SkinRewardTile(btn)
    if not btn or btn:IsForbidden() then return end
    for i = 1, #REWARD_ART do
        local t = btn[REWARD_ART[i]]
        if t and t.SetAlpha and t.IsObjectType and t:GetObjectType() == "Texture" then
            t:SetAlpha(0)
        end
    end
    if btn.Name and btn.Name.SetTextColor then btn.Name:SetTextColor(1, 1, 1) end
    local wsk = ns.WSkin
    if not (wsk and wsk.SquareIcon and btn.Icon) then return end
    local r, g, b = RewardQualityColor(btn)
    if r then
        -- Crop first, and only border what actually cropped: SquareIcon leaves a
        -- masked icon fully native, and a square border round something the mask
        -- renders as a different shape is worse than no border.
        if wsk.SquareIcon(btn.Icon, nil) and wsk.QualityBorder then
            wsk.QualityBorder(btn, btn.Icon, r, g, b)
        end
    else
        -- No rarity worth showing: let the engine draw its black edge.
        wsk.SquareIcon(btn.Icon, btn, true)
    end
end

-- Every tile in one rewards panel. Shared by the Dungeon Finder and the Raid
-- Finder: RaidFinderQueueFrameRewards_UpdateFrame delegates to
-- LFGRewardsFrame_UpdateFrame with its own child frame, so hooking the shared
-- updater covers both panels in one place.
--
-- The item rows are GLOBALS ($parentItem1..n), created on demand and counted by
-- parentFrame.numRewardFrames; MoneyReward is a parentKey. Both inherit
-- LargeItemButtonTemplate, so both take the same treatment -- the gold row is
-- the one in the screenshot.
local function SkinRewardsFrame(parentFrame)
    if not parentFrame or parentFrame:IsForbidden() then return end
    local name = parentFrame.GetName and parentFrame:GetName()
    local n = parentFrame.numRewardFrames
    if name and type(n) == "number" then
        for i = 1, n do
            SkinRewardTile(_G[name .. "Item" .. i])
        end
    end
    SkinRewardTile(parentFrame.MoneyReward)
end

-- The M+ dungeon icon row. The template draws a ROUNDED DungeonIconFrame atlas
-- over the icon as an unnamed BORDER-layer region, so cropping alone shows no
-- change: FadeRegions (icon kept) is the only way to reach it.
local _iconKeep = {}
local function SquareDungeonIcons()
    local cf = _G.ChallengesFrame
    local icons = cf and cf.DungeonIcons
    if type(icons) ~= "table" then return end
    for i = 1, #icons do
        local f = icons[i]
        if f and not f:IsForbidden() and f.Icon then
            wipe(_iconKeep); _iconKeep[f.Icon] = true
            FadeRegions(f, _iconKeep)
            f.Icon:ClearAllPoints()
            f.Icon:SetAllPoints(f)
            local wsk = ns.WSkin
            if wsk and wsk.SquareIcon then
                if wsk.SquareIcon(f.Icon, nil) and wsk.QualityBorder then
                    wsk.QualityBorder(f, f.Icon, 0, 0, 0)
                end
            elseif f.Icon.SetTexCoord then
                f.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            end
        end
    end
end

local _challengesHooked = false

local function Skin_Challenges()
    if not _G.ChallengesFrame then return end
    local cf = _G.ChallengesFrame
    -- ChallengesFrameMixin:Update rebuilds the icon row on show and on every
    -- C_MythicPlus data refresh (icons created after the panel-skin pass would
    -- otherwise stay round), so square from the updater.
    if not _challengesHooked and type(cf.Update) == "function" then
        _challengesHooked = true
        hooksecurefunc(cf, "Update", function()
            if SkinEnabled() then SquareDungeonIcons() end
        end)
    end
    SkinPanel(cf, { noBg = true, noBorder = true })
    -- The M+ main-area scenic backdrop (ChallengesFrame.Background + an anon
    -- BG texture) defeated every ALPHA approach we tried -- Blizzard re-raises
    -- their alpha from paths we never caught. Disabling the whole BACKGROUND
    -- draw LAYER kills them regardless of alpha (Blizzard would have to
    -- re-ENABLE the layer to bring them back, which it doesn't). Re-asserted
    -- each pass as a belt-and-braces against a future re-enable.
    if cf.DisableDrawLayer then cf:DisableDrawLayer("BACKGROUND") end
    if _G.ChallengesFrameInset then FadeInset(_G.ChallengesFrameInset) end
    local kf = _G.ChallengesKeystoneFrame
    if kf then
        SkinPanel(kf, { inset = true })
        if kf.StartButton then SkinButton(kf.StartButton) end
        if kf.CloseButton then SkinCloseButton(kf.CloseButton) end
    end
    SquareDungeonIcons()
end

-- QoL Keystone Window Buttons
function EllesmereUI._SkinKeystoneButton(btn)
    if not SkinEnabled() then return end
    if not Theme.bgR then ResolveTheme() end
    SkinButton(btn)
end

-- PvP tab (PVPUIFrame, Blizzard_PVPUI -- separate LoD addon): the D&R
-- treatment mirrored. Category rail buttons share SkinCategoryButton; panels
-- stripped so the shell backdrop shows through.
local function PVPCategoryButton(i)
    return _G.PVPQueueFrame and _G.PVPQueueFrame["CategoryButton" .. i]
end

local function UpdatePVPCategorySelection()
    local sel = ResolveRailSelection(PVPCategoryButton, _pvpSel, _G.PVPQueueFrame)
    for i = 1, 5 do
        local btn = PVPCategoryButton(i)
        local d = btn and FFD[btn]
        if d and d.selWash then
            d.selWash:SetShown((sel == i or sel == btn) and true or false)
        end
    end
end

-- The queue lists themselves: flat buttons, role checkboxes, the Conquest bar
-- and the honor panel. Art is cleared, not faded: Blizzard sets its alpha again
-- on every update, but not its files.
-- A Conquest bar keeps the game's fill, whose color says what it counts.
local function ClearArt(t) if t then t:SetTexture(nil) end end

local function SkinPVPQueueButton(btn)
    if not btn then return end
    local d = GetFFD(btn)
    if d.bg then return end
    ClearArt(btn:GetNormalTexture())
    ClearArt(btn:GetPushedTexture())
    ClearArt(btn:GetHighlightTexture())
    btn.SelectedTexture:SetBlendMode("BLEND")
    btn.SelectedTexture:SetColorTexture(1, 1, 1, 0.1)
    local bg = SolidTex(btn, "BACKGROUND", Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    bg:SetAllPoints(btn)
    d.bg = bg
    AddBorder(btn)
    local hover = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0.06)
    hover:SetAllPoints(btn)
end

-- A row of the "Specific" lists. The rows touch each other, so the look sits
-- a little inside them.
local function SkinPVPListRow(row)
    local d = GetFFD(row)
    if d.bg then return end
    ClearArt(row.Bg)
    ClearArt(row.Border)
    ClearArt(row:GetHighlightTexture())
    local body = CreateFrame("Frame", nil, row)
    body:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -1)
    body:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 1)
    AddBorder(body)
    local bg = SolidTex(row, "BACKGROUND", Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    bg:SetAllPoints(body)
    d.bg = bg
    row.SelectedTexture:SetBlendMode("BLEND")
    row.SelectedTexture:SetColorTexture(1, 1, 1, 0.1)
    row.SelectedTexture:SetAllPoints(body)
    local hover = SolidTex(row, "HIGHLIGHT", 1, 1, 1, 0.06)
    hover:SetAllPoints(body)
    row.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end

local function SkinPVPListRows(box)
    if not box then return end
    local d = GetFFD(box)
    if d.rowsHooked then return end
    d.rowsHooked = true
    ScrollUtil.AddInitializedFrameCallback(box, function(_, row) SkinPVPListRow(row) end, nil, false)
    box:ForEachFrame(SkinPVPListRow)
end

local function SkinPVPConquestBar(bar)
    if not bar then return end
    local d = GetFFD(bar)
    if d.bg then return end
    ClearArt(bar.Border)
    ClearArt(bar.Background)
    local bg = SolidTex(bar, "BACKGROUND", 0.10, 0.10, 0.10, 0.9, -8)
    bg:SetAllPoints(bar)
    d.bg = bg
    WSkin.AddBorder(bar)  -- under the reward ring and the lock, which cross its edge
end

local PVP_BUTTONS = {
    bonus = { "RandomBGButton", "RandomEpicBGButton", "Arena1Button", "BrawlButton", "BrawlButton2" },
    rated = { "RatedSoloShuffle", "RatedBGBlitz", "Arena2v2", "Arena3v3", "RatedBG" },
}
local function SkinPVPPanel(panel)
    if not panel then return end
    local icons = panel.RoleList and panel.RoleList.RoleIcons
    for i = 1, icons and #icons or 0 do SkinCheckbox(icons[i].checkButton) end
    SkinPVPConquestBar(panel.ConquestBar)
end

local function SkinPVPLists()
    local honor, rated, training = _G.HonorFrame, _G.ConquestFrame, _G.TrainingGroundsFrame
    SkinPVPPanel(honor)
    SkinPVPPanel(rated)
    SkinPVPPanel(training)
    if honor then
        local bonus = honor.BonusFrame
        if bonus then
            for _, key in ipairs(PVP_BUTTONS.bonus) do SkinPVPQueueButton(bonus[key]) end
            if bonus.ShadowOverlay then bonus.ShadowOverlay:SetAlpha(0) end
        end
        SkinPVPListRows(honor.SpecificScrollBox)
    end
    if rated then
        for _, key in ipairs(PVP_BUTTONS.rated) do SkinPVPQueueButton(rated[key]) end
        if rated.ShadowOverlay then rated.ShadowOverlay:SetAlpha(0) end
    end
    if training then
        local list = training.BonusTrainingGroundList
        local buttons = list and list.BonusTrainingGroundButtons
        for i = 1, buttons and #buttons or 0 do SkinPVPQueueButton(buttons[i]) end
        local specific = training.SpecificTrainingGroundList
        SkinPVPListRows(specific and specific.ScrollBox)
    end
    local inset = _G.PVPQueueFrame and _G.PVPQueueFrame.HonorInset
    if inset then FadeInset(inset) end
end

local function Skin_PVP()
    local pvp = _G.PVPUIFrame
    if not pvp then return end
    -- The PvP rail lays out late: at Blizzard_PVPUI load (and even inside the
    -- tab-switch hooks) the category buttons can still report no geometry, so
    -- the one-shot full-width conversion has nothing to measure and skips --
    -- leaving stock anchors that hang the card overhang off the rail edge.
    -- Re-run one frame after the window shows, when layout is real.
    if not GetFFD(pvp).showHook then
        GetFFD(pvp).showHook = true
        pvp:HookScript("OnShow", function()
            C_Timer.After(0, function()
                if pvp:IsShown() and SkinEnabled() then Skin_PVP() end
            end)
        end)
    end
    SkinPanel(pvp, { noBg = true, noBorder = true })
    local pq = _G.PVPQueueFrame
    if pq then
        SkinPanel(pq, { noBg = true, noBorder = true })
        -- The fifth shows only while a Plunderstorm event runs; five cards grow
        -- a little less, so that the last one still ends inside the rail.
        local five = PVPCategoryButton(5)
        local grow = five and five:IsShown() and 10 or 12
        for i = 1, 5 do
            local b = PVPCategoryButton(i)
            if b and b:IsShown() then SkinCategoryButton(b, { keepRing = true, onSelect = UpdatePVPCategorySelection, grow = grow }) end
        end
        UpdatePVPCategorySelection()
    end
    -- Casual (Honor) panel.
    local hf = _G.HonorFrame
    if hf then
        SkinPanel(hf, { noBg = true, noBorder = true })
        local inset = hf.Inset or _G.HonorFrameInset
        if inset then FadeInset(inset) end
        if hf.QueueButton then SkinButton(hf.QueueButton); LiftButton(hf.QueueButton) end
        if hf.TypeDropdown then SkinDropdown(hf.TypeDropdown) end
        local sfr = hf.SpecificScrollBox or hf.SpecificFrame
        local sb = (sfr and sfr.ScrollBar) or hf.ScrollBar
        if sb then SkinScrollBar(sb) end
        if hf.BonusFrame then SkinPanel(hf.BonusFrame, { noBg = true, noBorder = true }) end
    end
    -- Rated (Conquest) panel.
    local cf = _G.ConquestFrame
    if cf then
        SkinPanel(cf, { noBg = true, noBorder = true })
        local inset = cf.Inset or _G.ConquestFrameInset
        if inset then FadeInset(inset) end
        if cf.JoinButton then SkinButton(cf.JoinButton); LiftButton(cf.JoinButton) end
    end
    -- Training Grounds panel (PvP practice queue; mirrors the Honor panel).
    local tg = _G.TrainingGroundsFrame
    if tg then
        SkinPanel(tg, { noBg = true, noBorder = true })
        local inset = tg.Inset or _G.TrainingGroundsFrameInset
        if inset then FadeInset(inset) end
        if tg.QueueButton then SkinButton(tg.QueueButton); LiftButton(tg.QueueButton) end
        if tg.TypeDropdown then SkinDropdown(tg.TypeDropdown) end
        local spec = tg.SpecificTrainingGroundList
        if spec then
            SkinPanel(spec, { noBg = true, noBorder = true })
            local sb = spec.ScrollBar or (spec.ScrollBox and spec.ScrollBox.ScrollBar)
            if sb then SkinScrollBar(sb) end
        end
        local bonus = tg.BonusTrainingGroundList
        if bonus then
            SkinPanel(bonus, { noBg = true, noBorder = true })
            -- Leftover scenic art the panel sweep does not reach by region.
            if bonus.ShadowOverlay and bonus.ShadowOverlay.SetAlpha then bonus.ShadowOverlay:SetAlpha(0) end
            if bonus.WorldBattlesTexture and bonus.WorldBattlesTexture.SetAlpha then bonus.WorldBattlesTexture:SetAlpha(0) end
        end
    end
    SkinPVPLists()
end

-- Selection/repaint hooks for the PvP tab; installable only once its addon
-- has loaded (the globals don't exist before Blizzard_PVPUI).
local _pvpHooksInstalled = false
local function InstallPVPHooks()
    if _pvpHooksInstalled then return end
    _pvpHooksInstalled = true
    if _G.PVPQueueFrame_SelectButton then
        hooksecurefunc("PVPQueueFrame_SelectButton", function(sel)
            -- Arg is an index on some builds, the button itself on others.
            if type(sel) == "number" or type(sel) == "table" then _pvpSel = sel end
            Restrip(); UpdatePVPCategorySelection()
        end)
    end
    if _G.PVPQueueFrame_ShowFrame then
        hooksecurefunc("PVPQueueFrame_ShowFrame", Restrip)
    end
end

-- Full pass + re-strip; safe to call repeatedly (idempotent skinners).
local function RefreshAll()
    if not SkinEnabled() then return end
    Skin_PVEFrame()
    Skin_GroupFinder()
    Skin_LFGList()
    Skin_RaidFinder()
    Skin_Challenges()
    Skin_PVP()
    Restrip()
end

-------------------------------------------------------------------------------
--  Hook installation. Repaint hooks keep the skin stable across tab switches
--  and category navigation; installed once.
-------------------------------------------------------------------------------
local _hooksInstalled = false
local function InstallHooks()
    if _hooksInstalled or not PVEFrame then return end
    _hooksInstalled = true
    -- Deferred so this runs on its own tick, after the click that opened the
    -- frame has finished, instead of inside that same execution chain.
    hooksecurefunc(PVEFrame, "Show", function() C_Timer.After(0, RefreshAll) end)
    if PVEFrame_ShowFrame then
        hooksecurefunc("PVEFrame_ShowFrame", function()
            C_Timer.After(0, function() RefreshAll(); UpdateTabVisuals() end)
        end)
    end
    if PVEFrame_TabOnClick then hooksecurefunc("PVEFrame_TabOnClick", function() RefreshAll(); UpdateTabVisuals() end) end
    if GroupFinderFrame_SelectGroupButton then
        hooksecurefunc("GroupFinderFrame_SelectGroupButton", function(index)
            if type(index) == "number" then _gfSelIndex = index end
            Restrip(); UpdateCategorySelection()
        end)
    end
    if GroupFinderFrameGroupButton_OnClick then
        hooksecurefunc("GroupFinderFrameGroupButton_OnClick", function() Restrip(); UpdateCategorySelection() end)
    end
    if LFGListCategorySelectionButton_OnClick then
        -- Selection wash is driven by the AddButton rebuild hook (fires on
        -- every pick); here we only re-flatten art after the click.
        hooksecurefunc("LFGListCategorySelectionButton_OnClick", Restrip)
    end
    -- Blizzard's rewards updaters re-apply the questpaper background (LFD /
    -- Raid Finder / Scenario) and the Raid Finder role-row gradient on every
    -- rewards/role/raid update; one-shot fades never stick against them, so
    -- re-fade from the updaters themselves.
    if LFGRewardsFrame_UpdateFrame then
        hooksecurefunc("LFGRewardsFrame_UpdateFrame", function(parentFrame, _, background)
            if background and not issecretvalue(background) and background.SetAlpha then
                background:SetAlpha(0)
            end
            -- Reward tiles are re-filled from scratch on every one of these
            -- passes (SetItemButtonTexture re-shows the rings), so the skin has
            -- to ride the updater rather than being applied once when the panel
            -- is built.
            SkinRewardsFrame(parentFrame)
        end)
    end
    if RaidFinderQueueFrameRewards_UpdateFrame then
        hooksecurefunc("RaidFinderQueueFrameRewards_UpdateFrame", FadeRaidFinderArt)
    end
end

-------------------------------------------------------------------------------
--  QoL features. Independent of the skin toggle (a user may want either without
--  the dark style). Each self-gates on its own DB flag and costs nothing when
--  off. All reads here are of the addon's own data, the player's own character
--  data, or clean control APIs -- never per-result/member search data.
-------------------------------------------------------------------------------

-- REMEMBER SIGN-UP ROLES ------------------------------------------------------
-- Persists the Tank/Healer/DPS checkboxes you last applied with and restores
-- them when the same character opens the sign-up dialog again (intersected with
-- the roles your spec can actually fill, so it never checks an impossible
-- role). Pure clean widget state; reads/writes no search-result data.
local _restoringRoles = false

local function RememberRolesOn()
    return EllesmereUIDB and EllesmereUIDB.lfgRememberRoles == true
end

local function SaveAppRoles(dialog)
    if not (RememberRolesOn() and dialog and EllesmereUIDB) then return end
    local function chk(btn)
        local c = btn and btn.CheckButton and btn.CheckButton:GetChecked()
        if issecretvalue(c) then return nil end
        return c and true or false
    end
    local tank, healer, damager = chk(dialog.TankButton), chk(dialog.HealerButton), chk(dialog.DamagerButton)
    -- Any secret checked state means we cannot read what the user picked;
    -- keep the previous save rather than writing wrong roles.
    if tank == nil or healer == nil or damager == nil then return end
    EllesmereUIDB.lfgSavedRoles = {
        tank    = tank,
        healer  = healer,
        damager = damager,
        char    = EllesmereUI.CharGUID(),
    }
end

local function RestoreAppRoles(dialog)
    if _restoringRoles then return end
    if not (RememberRolesOn() and dialog and EllesmereUIDB and EllesmereUIDB.lfgSavedRoles) then return end
    if InCombatLockdown() then return end
    _restoringRoles = true
    pcall(function()
        local saved = EllesmereUIDB.lfgSavedRoles
        -- Ticked on another character: this one keeps the game's own choice,
        -- which Quick Signup would confirm unseen.
        if saved.char ~= EllesmereUI.CharGUID() then return end
        -- Blizzard hides the buttons of the roles this character cannot fill.
        local function usable(btn)
            return btn and btn:IsShown() and btn.CheckButton and btn.CheckButton:IsEnabled()
        end
        local tank, healer, damager = usable(dialog.TankButton), usable(dialog.HealerButton), usable(dialog.DamagerButton)
        -- None of the saved roles fits this character: the game's own choice stays.
        if not ((tank and saved.tank) or (healer and saved.healer) or (damager and saved.damager)) then return end
        if tank then dialog.TankButton.CheckButton:SetChecked(saved.tank) end
        if healer then dialog.HealerButton.CheckButton:SetChecked(saved.healer) end
        if damager then dialog.DamagerButton.CheckButton:SetChecked(saved.damager) end
        -- The Sign Up button follows the ticks. Never Blizzard's whole role
        -- update: it writes the game's stored roles over them.
        LFGListApplicationDialog_UpdateValidState(dialog)
    end)
    _restoringRoles = false
end

-- Install the role save/restore hooks once, only on first enable.
local _roleHooksInstalled = false
local function InstallRememberRolesHooks()
    if _roleHooksInstalled then return end
    local dialog = _G.LFGListApplicationDialog
    if not (dialog and LFGListApplicationDialog_UpdateRoles) then return end
    _roleHooksInstalled = true
    -- The dialog opens as: UpdateRoles(self) -> StaticPopupSpecial_Show(self)
    -- (which fires OnShow plus any Quick Signup auto-accept). The open-sequence
    -- UpdateRoles is the only one that runs while the dialog is still HIDDEN, so
    -- restoring there (a) applies BEFORE the dialog shows / auto-signs-up, and
    -- (b) never fights a user role click (clicks fire UpdateRoles while shown).
    hooksecurefunc("LFGListApplicationDialog_UpdateRoles", function(dlg)
        if _restoringRoles or not dlg then return end
        if dlg:IsShown() then return end
        RestoreAppRoles(dlg)
    end)
    for _, key in ipairs({ "TankButton", "HealerButton", "DamagerButton" }) do
        local btn = dialog[key]
        local cb = btn and btn.CheckButton
        if cb then cb:HookScript("OnClick", function() SaveAppRoles(dialog) end) end
    end
end

-- CHARACTER / PVEFRAME OVERLAP ------------------------------------------------ Stock
-- Blizzard has no docking relationship between CharacterFrame and PVEFrame (Dungeons &
-- Raids); both anchor near the same default screen position, so opening one while the
-- other is open overlaps them. Any addon that docks its own panel to PVEFrame's edge
-- is unaware of CharacterFrame, so that panel gets partially covered by CharacterFrame
-- in turn. PVEFrame is PROTECTED (it parents the LFGList applicant viewer, which
-- throws on tainted secret-value comparisons -- see EllesmereUIQoL_Shifter.lua's
-- SecureSetPoint), so it is never repositioned here; CharacterFrame docks beside
-- PVEFrame instead. It is not protected by itself, but becomes so when another addon
-- parents a secure frame to it: such a sheet is moved out of combat only. Reading
-- PVEFrame's position does not taint it -- only writing to it would. Independent of
-- reskinLFGMenu: a positioning fix, not part of the skin.
local PVE_DOCK_MARGIN = 4

local function CharacterFrameIsUserPinned()
    return EllesmereUIDB and EllesmereUIDB.shifterPositions
        and EllesmereUIDB.shifterPositions["CharacterFrame"] ~= nil
end

-- Third-party panels known to dock themselves beside PVEFrame with no awareness of
-- CharacterFrame (a Mythic+ profile panel, confirmed via /fstack). Checked by
-- name -- cheap and reliable -- instead of scanning every frame in the UI: that
-- approach kept missing the actual frame, once matched CharacterFrame's own child and
-- produced a circular anchor, and was slow enough on its own to cause a visible hitch.
-- Add another name here if a different addon is reported doing the same thing.
local KNOWN_PVE_COMPANIONS = { "RaiderIO_ProfileTooltip" }

-- The outermost edge (screen-absolute) of PVEFrame and the panels docked to it. Only
-- the edge, never the panel: a protected CharacterFrame anchored to another addon's
-- panel makes that panel protected too, and the addon's own calls on it are then
-- blocked in combat, even with both windows closed.
local function FindOutermostEdge(pve, side)
    local pveScale = pve:GetEffectiveScale() or 1
    local outEdgeAbs = ((side == "right" and pve:GetRight() or pve:GetLeft()) or 0) * pveScale
    local pveTop, pveBottom = pve:GetTop(), pve:GetBottom()
    if not pveTop or not pveBottom then return outEdgeAbs end
    local topAbs, bottomAbs = pveTop * pveScale, pveBottom * pveScale

    for _, name in ipairs(KNOWN_PVE_COMPANIONS) do
        local checkFrame = _G[name]
        if checkFrame and checkFrame:IsVisible() then
            local fLeft, fRight = checkFrame:GetLeft(), checkFrame:GetRight()
            local fTop, fBottom = checkFrame:GetTop(), checkFrame:GetBottom()
            if fLeft and fRight and fTop and fBottom then
                local fScale = checkFrame:GetEffectiveScale() or 1
                local fLeftAbs, fRightAbs = fLeft * fScale, fRight * fScale
                local fTopAbs, fBottomAbs = fTop * fScale, fBottom * fScale
                if fTopAbs > bottomAbs and fBottomAbs < topAbs then
                    if side == "right" and fRightAbs > outEdgeAbs then
                        outEdgeAbs = fRightAbs
                    elseif side == "left" and fLeftAbs < outEdgeAbs then
                        outEdgeAbs = fLeftAbs
                    end
                end
            end
        end
    end
    return outEdgeAbs
end

-- Guards our own SetPoint call below from re-triggering itself through the
-- hooksecurefunc on CharacterFrame's own SetPoint (needed so a Shifter
-- scale change, which always ends by re-applying position, re-docks too).
local _dockingCharacterFrame = false

local SettleCharacterFrame  -- docks or restores, whichever applies by then (below)

-- True when CharacterFrame cannot be moved now; the move is made after combat.
local function DeferCharacterMove(cf)
    if not (InCombatLockdown() and cf:IsProtected()) then return false end
    ns.CombatQueue.Defer("CharacterFrameDock", SettleCharacterFrame)
    return true
end

local function DockCharacterFrame()
    if _dockingCharacterFrame then return end
    local cf = _G.CharacterFrame
    local pve = PVEFrame
    if not cf or not pve then return end
    if not cf:IsShown() or not pve:IsShown() then return end
    -- No pin check here: PVEFrame is protected, so it can never get even the
    -- strata-only fallback Shifter gives its other managed windows (that
    -- write would taint it -- see EllesmereUIQoL_Shifter.lua). Repositioning
    -- CharacterFrame is the only way PVEFrame is ever kept from being buried
    -- under it, so this must run even when the user has Shifter-scaled or
    -- -pinned CharacterFrame -- their chosen SCALE is untouched, only the
    -- anchor point moves.

    local cs  = cf:GetEffectiveScale() or 1
    local ues = UIParent:GetEffectiveScale() or 1
    local wAbs = (cf:GetWidth() or 0) * cs
    local ps  = pve:GetEffectiveScale() or 1
    local leftEdgeAbs  = FindOutermostEdge(pve, "left")
    local rightEdgeAbs = FindOutermostEdge(pve, "right")
    local leftRoom  = leftEdgeAbs
    local rightRoom = (GetScreenWidth() or 0) * ues - rightEdgeAbs
    local dockLeft = leftRoom >= wAbs + PVE_DOCK_MARGIN * cs or leftRoom >= rightRoom

    -- Anchored to PVEFrame, with a companion panel's extra width in the offset.
    local targetPoint, targetRelPoint, targetX, expectedEdgeAbs
    if dockLeft then
        targetPoint, targetRelPoint = "TOPRIGHT", "TOPLEFT"
        expectedEdgeAbs = leftEdgeAbs - PVE_DOCK_MARGIN * cs
        targetX = (expectedEdgeAbs - (pve:GetLeft() or 0) * ps) / cs
    else
        targetPoint, targetRelPoint = "TOPLEFT", "TOPRIGHT"
        expectedEdgeAbs = rightEdgeAbs + PVE_DOCK_MARGIN * cs
        targetX = (expectedEdgeAbs - (pve:GetRight() or 0) * ps) / cs
    end

    -- PVEFrame's own internal layout re-anchors it (and a docked companion) repeatedly
    -- while it settles, and Shifter re-applies CharacterFrame's own saved/temp position
    -- on every scale step -- both re-trigger this constantly. Skip the write only when
    -- CharacterFrame's ACTUAL current edge already matches where we'd put it -- not by
    -- reading GetPoint() back (SetClampedToScreen can silently rewrite the stored
    -- anchor once it adjusts a frame to fit on screen) and not by caching our own last
    -- decision (Shifter's scale step can reposition CharacterFrame away from our dock
    -- via ITS OWN saved-position math without the edges or dockLeft ever
    -- changing, which a decision-only cache can't detect).
    local curEdgeAbs = (dockLeft and (cf:GetRight() or 0) or (cf:GetLeft() or 0)) * cs
    if math.abs(curEdgeAbs - expectedEdgeAbs) < 1 then
        return
    end
    if DeferCharacterMove(cf) then return end

    _dockingCharacterFrame = true
    -- Shifter installs its own hooksecurefunc(CharacterFrame, "SetPoint", ...) (on
    -- every frame it manages, independent of the docking-companions system) that
    -- re-applies a saved/temp Shifter position on every SetPoint call. Once a scale
    -- action has saved ANY position for CharacterFrame, that hook fires synchronously
    -- right after ours and snaps it straight back -- undoing this dock entirely.
    -- _shIgnoreSP is the exact flag Shifter sets around its OWN writes for the same
    -- reason; set it here too so our write isn't immediately reverted. This hook can
    -- itself fire NESTED inside a SetPoint call Shifter's own ApplyPosition made (with
    -- the flag already true) -- restore the PRIOR value rather than hardcoding false,
    -- or we'd clear it while still nested inside that call, letting Shifter's own
    -- SetPoint hook see it false and recurse.
    local shifterFFD = EllesmereUI._GetFFD(cf)
    local prevIgnoreSP = shifterFFD and shifterFFD._shIgnoreSP
    if shifterFFD then shifterFFD._shIgnoreSP = true end
    cf:ClearAllPoints()
    cf:SetPoint(targetPoint, pve, targetRelPoint, targetX, 0)
    if shifterFFD then shifterFFD._shIgnoreSP = prevIgnoreSP end
    _dockingCharacterFrame = false
end

-- Blizzard's native anchor, captured before we ever dock, so it can be
-- restored once PVEFrame is no longer there to dock beside.
local _defaultCharacterPoint

local function CaptureDefaultCharacterPoint()
    if _defaultCharacterPoint or not _G.CharacterFrame then return end
    local point, relativeTo, relativePoint, x, y = _G.CharacterFrame:GetPoint(1)
    if point then
        _defaultCharacterPoint = { point, relativeTo, relativePoint, x, y }
    end
end

local function RestoreDefaultCharacterPoint()
    if not _defaultCharacterPoint or not _G.CharacterFrame then return end
    if CharacterFrameIsUserPinned() then return end
    if DeferCharacterMove(_G.CharacterFrame) then return end
    _G.CharacterFrame:ClearAllPoints()
    _G.CharacterFrame:SetPoint(unpack(_defaultCharacterPoint))
end

SettleCharacterFrame = function()
    if not _G.CharacterFrame:IsShown() then return end
    if PVEFrame:IsShown() then DockCharacterFrame() else RestoreDefaultCharacterPoint() end
end

local _pveDockHooksInstalled = false
local function InstallPVEDockHooks()
    if _pveDockHooksInstalled or not PVEFrame or not _G.CharacterFrame then return end
    _pveDockHooksInstalled = true

    CaptureDefaultCharacterPoint()

    -- Direct everywhere: DockCharacterFrame already no-ops safely if either frame isn't
    -- shown yet, so there's no unsettled-state risk to defer for, and
    -- FindOutermostEdge is cheap now (named lookups, not a frame scan). Deferring a
    -- SetPoint-triggered re-dock to next frame (e.g. if Blizzard's layout system
    -- repositions CharacterFrame again after it's already rendering) is exactly what
    -- shows one frame at the wrong position before snapping into place. Blizzard's
    -- panel manager treats CharacterFrame and PVEFrame as one managed group and
    -- repositions CharacterFrame itself whenever PVEFrame opens; the SetPoint hook
    -- below re-docks it, and the dock's own re-entry guard (plus Shifter's) keeps
    -- that from looping. No field is written on CharacterFrame: the managed-frame
    -- opt-out flag is read only by the HUD's managed frame system, never for panels.
    _G.CharacterFrame:HookScript("OnShow", DockCharacterFrame)
    hooksecurefunc(_G.CharacterFrame, "SetPoint", DockCharacterFrame)

    PVEFrame:HookScript("OnShow", DockCharacterFrame)
    hooksecurefunc(PVEFrame, "SetPoint", DockCharacterFrame)
    PVEFrame:HookScript("OnHide", function()
        if _G.CharacterFrame and _G.CharacterFrame:IsShown() then
            RestoreDefaultCharacterPoint()
        end
    end)
end

-- INIT. Idempotent + existence-guarded; safe to call on PLAYER_LOGIN and again on
-- Blizzard_GroupFinder load (frames/globals only exist after that addon). Each
-- feature's hooks are installed ONLY when that feature is enabled, so a disabled
-- feature attaches no hooks and creates no frames.
EllesmereUI._GroupFinder_InitQoL = function()
    if RememberRolesOn() then InstallRememberRolesHooks() end
    InstallPVEDockHooks()
end

-- Called by the options toggle when a QoL flag flips: installs that feature's
-- hooks lazily on first enable. No reload needed.
EllesmereUI._GroupFinder_RefreshQoL = function()
    if RememberRolesOn() then InstallRememberRolesHooks() end
end

-------------------------------------------------------------------------------
--  Boot orchestration. PVEFrame lives in Blizzard_GroupFinder (load-on-demand);
--  ChallengesFrame in Blizzard_ChallengesUI. Skin on each addon's ADDON_LOADED,
--  install repaint hooks once, and sweep at login.
-------------------------------------------------------------------------------
local function DoSkinPass()
    if not Theme.bgR then ResolveTheme() end
    RefreshAll()
    InstallHooks()
end

local ON_ADDON = {
    Blizzard_GroupFinder  = function() DoSkinPass() end,
    Blizzard_ChallengesUI = function()
        if not SkinEnabled() then return end
        if not Theme.bgR then ResolveTheme() end
        Skin_Challenges(); Restrip()
    end,
    Blizzard_PVPUI = function()
        if not SkinEnabled() then return end
        if not Theme.bgR then ResolveTheme() end
        Skin_PVP(); InstallPVPHooks(); Restrip()
    end,
}

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGIN" then
        ResolveTheme()
        if SkinEnabled() then DoSkinPass() end
        if EllesmereUI._GroupFinder_InitQoL then EllesmereUI._GroupFinder_InitQoL() end
    elseif event == "ADDON_LOADED" then
        local fn = ON_ADDON[name]
        if fn and SkinEnabled() then fn() end
        -- QoL init also needs Blizzard_GroupFinder to exist; (re)try on its load.
        if name == "Blizzard_GroupFinder" and EllesmereUI._GroupFinder_InitQoL then
            EllesmereUI._GroupFinder_InitQoL()
        end
    end
end)
