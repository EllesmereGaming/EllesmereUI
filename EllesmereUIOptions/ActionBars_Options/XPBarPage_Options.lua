if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ActionBars_Options\XPBarPage_Options.lua
--  Action Bars options: the XP Bar page (BuildXPBarPage), in CORE, CORE TEXT
--  POSITIONS and DISPLAY sections. The data bar controls it shares with the
--  reputation and House Favor bars come from the data bar kit
--  (ns.ABO_DataBarKit, defined in MenuBagsRepPage_Options.lua and read at
--  build time); this file holds the XP bar's own: XP Bar Style, Show Dividers
--  and its settings row, Fill Style, Rested Color, Background, Quest XP
--  Overlay and its cog, the bar's texts (a list of the ones that show
--  something: what each shows, the position it sits at, its Size, offsets
--  and Show Rested cog; Add Text Slot), Text Background and the Visibility
--  cog (with Click Through). Definitions only; the shared helpers come from
--  ns._ABO_OptEnv (filled by EUI_ActionBars_Options.lua).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIActionBars"]
if not ns then return end  -- module disabled: no options page
-- Options page pool (EllesmereUI_FramePool.lua, first in this addon): a frame
-- made here on a pool host (a kept page and every frame it hands out) is reset
-- and dressed again by the next build instead of made anew; on any other
-- parent this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local XP = "XPBar"

-- The profession skill-bar flipbooks Fill Style can offer (atlas, label).
local FLIP_CANDS = {
    { "Skillbar_Fill_Flipbook_Alchemy",        "Alchemy" },
    { "Skillbar_Fill_Flipbook_Blacksmithing",  "Blacksmithing" },
    { "Skillbar_Fill_Flipbook_Enchanting",     "Enchanting" },
    { "Skillbar_Fill_Flipbook_Engineering",    "Engineering" },
    { "Skillbar_Fill_Flipbook_Herbalism",      "Herbalism" },
    { "Skillbar_Fill_Flipbook_Inscription",    "Inscription" },
    { "Skillbar_Fill_Flipbook_Jewelcrafting",  "Jewelcrafting" },
    { "Skillbar_Fill_Flipbook_Leatherworking", "Leatherworking" },
    { "Skillbar_Fill_Flipbook_Mining",         "Mining" },
    { "Skillbar_Fill_Flipbook_Skinning",       "Skinning" },
    { "Skillbar_Fill_Flipbook_Tailoring",      "Tailoring" },
    { "Skillbar_Fill_Flipbook_Cooking",        "Cooking" },
    { "Skillbar_Fill_Flipbook_Fishing",        "Fishing" },
}

-- What a text can show (the bar reads a text's value through ns.XPTextItems):
-- the top items combine, " - " between them in the order dragged; a bottom
-- item shows on its own. The first four are the value items the Reputation
-- Bar shares (ns.DATA_VALUE_ITEMS).
local VALUE_ITEMS = ns.DATA_VALUE_ITEMS
local TOP_ITEMS = {
    VALUE_ITEMS[1], VALUE_ITEMS[2], VALUE_ITEMS[3], VALUE_ITEMS[4],
    { key = "restVal",   label = "Rested" },
    { key = "restPct",   label = "Rested %" },
    { key = "questVal",  label = "Completed Quests" },
    { key = "questPct",  label = "Completed Quests %" },
    { key = "level",     label = "Level" },
}
local SOLO_ITEMS = {
    { key = "xpPerHour",   label = "XP per Hour" },
    { key = "levelingIn",  label = "Leveling In" },
    { key = "timeLevel",   label = "Time This Level" },
    { key = "timeSession", label = "Time This Session" },
}
local ITEM_LABEL = {}
for _, list in ipairs({ TOP_ITEMS, SOLO_ITEMS }) do
    for _, it in ipairs(list) do ITEM_LABEL[it.key] = it.label end
end
-- Show Rested adds the rested XP after the first of these in a text.
local RESTED_ITEM = { pct = true, cur = true, curMax = true }
-- The text Add Text Slot just wrote (its key), across the rebuild it causes:
-- the new text's row reports the write to Spec Overrides once it exists.
local addedKey

---------------------------------------------------------------------------
--  XP Bar page  (dedicated tab)
--    CORE            XP Bar Style | Visibility, Width | Height, Show
--                    Dividers | Orientation (and 5% Line Style | Divider
--                    Text while dividers are on)
--    CORE TEXT POSITIONS  one slot per text that shows something (two to
--                    a row), then Add Text Slot
--    DISPLAY         Text Size | Text Background, Border Style | Border
--                    Size (and the offsets of a textured style), Fill
--                    Style | Rested Color, Background | Bar Texture,
--                    Quest XP Overlay | Overlay Texture
--  While the bar's visibility is Never only the first row is built.
---------------------------------------------------------------------------

---------------------------------------------------------------------------
--  Header preview: the XP bar as the live bar draws it (ns.StyleDataBarFrame,
--  ns.PaintXPFill and ns.PaintXPText on a frame of its own, never the live
--  bar) at sample values: 62% XP, 20% rested, and for the Quest XP Overlay 5%
--  completed and 10% incomplete (none under Completed Quests Only). Shown
--  while the bar is ours and not Never; ns.ApplyDataBarLayout repaints it.
--  Built once and hung into each new header (a header rebuild drops frames
--  the page pool does not own).
--  The same code draws the Reputation Bar's on WoW Forever's Menu, Bags &
--  Rep Bars page (ns.ABO_DataBarPreview): each preview has its own pv.
---------------------------------------------------------------------------
local PV_MAX = 125000
local PV_CUR, PV_RESTED = PV_MAX * 0.62, PV_MAX * 0.2
local PV_QDONE, PV_QINC = PV_MAX * 0.05, PV_MAX * 0.1
local PV_PAD = 15     -- header margin above and below the drawn bar and texts
local PV_BAR_H = 120  -- the tallest bar drawn (a vertical bar shrinks to it)
local PV_MAX_H = 200  -- the tallest bar and texts drawn together
-- frame, hdrW, h; pageWanted: the page on screen was built with a preview;
-- retry: a repaint queued for a rect not resolved yet; key, top, create,
-- paint, paintValue, retryFn: see ns.ABO_DataBarPreview
local pv = {}
local XPPreviewRepaint  -- forward: the queued retry calls it

-- As the page's Never gating (K.BarIsNever, after GetVisibilityKey
-- normalizes legacy settings) and the live bar's XPBarCanShow switches.
local function XPPreviewWanted(key)
    local env = ns._ABO_OptEnv
    local p = env.EAB.db.profile
    local s = p.bars[key or XP]
    if not s or p.useBlizzardDataBars or s.enabled == false then return false end
    return env.GetVisibilityKey(s) ~= "never" and not s.alwaysHidden
end

-- One text's reach past each of the bar's edges (l r t b), its Text
-- Background box when that shows (it encloses the text), folded into the
-- running maxima.
local function XPPreviewReach(fs, bg, l, r, t, b, oL, oR, oT, oB)
    if not (fs:IsShown() and (fs:GetText() or "") ~= "") then return oL, oR, oT, oB end
    local rgn = (bg and bg:IsShown()) and bg or fs
    local rl = rgn:GetLeft()
    if not rl then return oL, oR, oT, oB end
    return math.max(oL, l - rl), math.max(oR, rgn:GetRight() - r),
        math.max(oT, rgn:GetTop() - t), math.max(oB, b - rgn:GetBottom())
end

-- How far the shown texts reach past the bar's left, right, top and bottom
-- edges (frame units): texts can sit outside the bar. A rotated Center text
-- is placed inside the bar, and its region is the unrotated string's, so it
-- is left out. nil while the frame's rect is not resolved yet.
local function XPPreviewOverhang(f)
    local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
    if not l then return nil end
    local oL, oR, oT, oB = 0, 0, 0, 0
    if not f._textRotated then
        oL, oR, oT, oB = XPPreviewReach(f._text, f._textBg, l, r, t, b, oL, oR, oT, oB)
    end
    local recs = f._xpAny and f._xpRecs
    if recs then
        for i = 1, #recs do
            oL, oR, oT, oB = XPPreviewReach(recs[i].fs, recs[i].bg, l, r, t, b, oL, oR, oT, oB)
        end
    end
    return oL, oR, oT, oB
end

-- The queued measurement (pv.retry while queued). Its own paint does not
-- queue again when the rect is still unresolved; every other paint may.
local function XPPreviewRetry(pv)
    pv.retry = nil
    XPPreviewRepaint(pv, false, false, true)
end

-- Scales the preview to UIParent's scale (shrunk so the bar and its texts
-- fit the header's width and PV_MAX_H), centres bar and texts together,
-- paints it and returns the header height. The scale is taken from the
-- frame's parent: a cache restore moves the header's frames to another root.
-- A rect not resolved yet (a header just built) is measured again on the
-- next frame.
-- Styles and paints the preview at its current scale (the PP snapping in
-- the style pass reads it).
local function XPPreviewStyle(f, s)
    ns.StyleDataBarFrame(f, s)
    -- Completed Quests Only leaves the incomplete part out, as on the live bar.
    f._xpQuestXP, f._xpQuestDone, f._xpQuestInc = PV_QDONE, PV_QDONE, s.questOverlayCompleted and 0 or PV_QINC
    ns.PaintXPFill(f, s, PV_CUR, PV_MAX, PV_RESTED)
    ns.PaintXPText(f, s, nil, PV_CUR, PV_MAX, PV_RESTED, UnitLevel("player"))
end

-- The scale factor that fits the bar (w x h) and an overhang (frame units)
-- into availW across, PV_BAR_H for the bar and PV_MAX_H with its texts.
local function XPPreviewFit(availW, w, h, scale, oL, oR, oT, oB)
    return math.min(1, availW / ((w + oL + oR) * scale), PV_BAR_H / (h * scale),
        PV_MAX_H / ((h + oT + oB) * scale))
end

local function XPPreviewPaint(pv, noRetry)
    local s = ns._ABO_OptEnv.EAB.db.profile.bars[pv.key]
    local f = pv.frame
    local parent = f:GetParent()
    local w, h = s.width or 400, s.height or 18
    local scale = UIParent:GetEffectiveScale() / parent:GetEffectiveScale()
    -- The header's width now (a resized panel), else the one it was built at.
    local hdrW = parent:GetWidth()
    if not hdrW or hdrW <= 0 then hdrW = pv.hdrW end
    local availW = hdrW - EllesmereUI.CONTENT_PAD * 2
    -- Started from the last paint's overhang, so an unchanged layout styles
    -- once; a different one is styled again at its own scale, so its 1px
    -- lines snap to it (texts keep their frame-unit places across a rescale).
    local fit = XPPreviewFit(availW, w, h, scale, pv.oL or 0, pv.oR or 0, pv.oT or 0, pv.oB or 0)
    f:SetScale(scale * fit)
    pv.paint(f, s)
    local oL, oR, oT, oB = XPPreviewOverhang(f)
    if oL then
        pv.oL, pv.oR, pv.oT, pv.oB = oL, oR, oT, oB
    else
        oL, oR, oT, oB = 0, 0, 0, 0
        if not (pv.retry or noRetry) then
            pv.retry = true
            C_Timer.After(0, pv.retryFn)
        end
    end
    local fit2 = XPPreviewFit(availW, w, h, scale, oL, oR, oT, oB)
    if math.abs(fit2 - fit) > 0.001 then
        fit = fit2
        f:SetScale(scale * fit)
        pv.paint(f, s)
    end
    local fullH = h + oT + oB
    f:ClearAllPoints()
    if pv.top then
        -- Centred below the header's top part (header units, over the
        -- frame's own scale).
        local pvH = math.floor(fullH * scale * fit + PV_PAD * 2 + 0.5)
        ns._ABO_OptEnv.PP.Point(f, "CENTER", parent, "TOP", (oL - oR) / 2,
            -(pv.top + pvH / 2) / (scale * fit) + (oB - oT) / 2)
        return pv.top + pvH
    end
    ns._ABO_OptEnv.PP.Point(f, "CENTER", parent, "CENTER", (oL - oR) / 2, (oB - oT) / 2)
    return math.floor(fullH * scale * fit + PV_PAD * 2 + 0.5)
end

-- Repaints a shown preview and fits the header to it. valueOnly: only the
-- fill changed (a color), so the layout and texts are left as they are.
-- force: the header height is written even when unchanged (a restored
-- header comes back at its cached height). noRetry: the queued measurement.
XPPreviewRepaint = function(pv, valueOnly, force, noRetry)
    local f = pv.frame
    if not (f and f:IsVisible()) then return end
    if valueOnly and pv.paintValue then
        pv.paintValue(f, ns._ABO_OptEnv.EAB.db.profile.bars[pv.key])
        return
    end
    local h = XPPreviewPaint(pv, noRetry)
    if force or h ~= pv.h then
        pv.h = h
        EllesmereUI:SetContentHeaderHeightSilent(h)
    end
end

local function XPPreviewBuild(pv, hdr, hdrW)
    -- Every header root sits at the content header's own level
    -- (SetContentHeader), so the levels the frame set up when built (text
    -- host, border) hold in each header it moves into.
    local f = pv.frame
    if not f then
        f = pv.create(hdr)
        pv.frame = f
    else
        f:SetParent(hdr)
    end
    f:ClearAllPoints()
    ns._ABO_OptEnv.PP.Point(f, "CENTER", hdr, "CENTER", 0, 0)
    f:Show()
    pv.hdrW = hdrW
    pv.h = XPPreviewPaint(pv)
    return pv.h
end

local function XPHeaderBuilder(hdr, hdrW)
    return XPPreviewBuild(pv, hdr, hdrW)
end

-- The header for the XP Bar page (nil: none), also for getHeaderBuilder.
function ns.ABO_XPHeaderBuilder()
    return XPPreviewWanted() and XPHeaderBuilder or nil
end

-- A cached page shown again: its header comes back as it was cached. A page
-- built with the other answer (its rows gated by Never too) is built again
-- with its header (the panel has no hook before its own restore, and the
-- answer changes only with Blizzard's bars or Never set elsewhere);
-- otherwise the preview is repainted.
function ns.ABO_XPPreviewRefresh()
    -- nil: no shown build recorded one (only a shown build runs the header
    -- builder), so there is no preview to compare against: repaint only.
    if pv.pageWanted ~= nil and XPPreviewWanted() ~= pv.pageWanted then
        EllesmereUI:RefreshPage(true)
    else
        XPPreviewRepaint(pv, false, true)
    end
end

-- A data bar's preview, into the pv given (a new one by default). o.key: the
-- bar; o.create(hdr): its frame; o.paint(f, s): styles and paints it;
-- o.paintValue(f, s): the fill alone (nil: a full paint); o.top: the
-- header's height above it. Returns pv with Build(hdr, hdrW) (the header
-- height), Repaint(force) and Hide(). ns.RefreshDataBarPreview repaints it
-- after the live bar's layout or value update (valueOnly).
function ns.ABO_DataBarPreview(o, pv)
    pv = pv or {}
    pv.key, pv.top, pv.create, pv.paint, pv.paintValue = o.key, o.top, o.create, o.paint, o.paintValue
    pv.retryFn = function() XPPreviewRetry(pv) end
    pv.Build = function(hdr, hdrW) return XPPreviewBuild(pv, hdr, hdrW) end
    pv.Repaint = function(force) XPPreviewRepaint(pv, false, force) end
    pv.Hide = function() if pv.frame then pv.frame:Hide() end end
    ns._dataBarPreview = ns._dataBarPreview or {}
    ns._dataBarPreview[o.key] = function(valueOnly) XPPreviewRepaint(pv, valueOnly) end
    return pv
end
ns.ABO_DataBarPreviewWanted = XPPreviewWanted

ns.ABO_DataBarPreview({ key = XP, paint = XPPreviewStyle,
    create = function(hdr) return ns.CreateXPBarFrame(nil, hdr) end,
    paintValue = function(f, s) ns.PaintXPFill(f, s, PV_CUR, PV_MAX, PV_RESTED) end,
}, pv)

local function BuildXPBarPage(pageName, parent, yOffset)
    local EAB = ns._ABO_OptEnv.EAB
    local W = EllesmereUI.Widgets
    local K = ns.ABO_DataBarKit(parent)
    local BLIZZ_DIS_TIP, _blizzDis = K.BLIZZ_DIS_TIP, K.BlizzDis
    local function S() return EAB.db.profile.bars[XP] end
    local function Vertical() return S().orientation == "VERTICAL" end
    -- Row chrome (never on the search pre-build's absorber rows). A Compare
    -- Profiles hidden build runs the shared builders, which hand it their
    -- settings; what makes frames of its own stays with live.
    local live = not EllesmereUI._prebuilding
    local chrome = live or EllesmereUI._comparePrebuild
    local y = yOffset
    local _, h, hdr

    -- The preview header while the bar is ours and not Never (a style or
    -- Never flip rebuilds the page); no bar selector.
    local hb = ns.ABO_XPHeaderBuilder()
    if not EllesmereUI._prebuilding then pv.pageWanted = hb ~= nil end
    if hb then
        EllesmereUI:SetContentHeader(hb)
    else
        EllesmereUI:ClearContentHeader()
    end
    parent._showRowDivider = true

    -------------------------------------------------------------------
    --  CORE
    -------------------------------------------------------------------
    hdr, h = W:SectionHeader(parent, "CORE", y);  y = y - h
    -- The Move in Unlock Mode button on the bar's first section: greyed while
    -- Blizzard's bars are in use, since our bar (and its mover) is not built then.
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "XPBar", disabled = _blizzDis, disabledTooltip = BLIZZ_DIS_TIP, rawTooltip = true })

    -- XP Bar Style: the EllesmereUI bar, plain, in the profession frame art or
    -- in WoW Forever's border (Forever: the chat and Damage Meters border,
    -- offered only on that client), or Blizzard's own bar. Blizz Default is
    -- the one saved switch for Blizzard's XP, reputation and House Favor bars,
    -- shared with Use Blizzard's Rep Bars (Menu, Bags & Rep Bars).
    local styleValues = { eui = "EllesmereUI", prof = "Professions", default = "Blizz Default" }
    local styleOrder = { "eui", "prof" }
    if EllesmereUI._XPBarArtAvailable("forever") then
        styleValues.forever = "Forever"
        styleOrder[#styleOrder + 1] = "forever"
    end
    styleOrder[#styleOrder + 1] = "default"
    -- The setting has no tooltip of its own: Blizz Default explains itself
    -- while hovered in the menu.
    styleValues._menuOpts = {
        onItemHover = function(key, item)
            if key == "default" and item then
                EllesmereUI.ShowWidgetTooltip(item, "Also switches the reputation bars to Blizzard's.")
            end
        end,
        onItemLeave = function(key)
            if key == "default" then EllesmereUI.HideWidgetTooltip() end
        end,
    }
    -- XP Bar Style | Visibility (its cog: Click Through); a Never flip
    -- rebuilds the page.
    local visOpts = K.VisOpts(XP, "Visibility", _blizzDis, BLIZZ_DIS_TIP, true)
    local visRow
    -- Undo/redo wrote xpArt and the Blizzard switch back: apply both live (the
    -- setters skip a switch whose stored flag already matches).
    local function AfterStyleUndo()
        local reload = ns.SetUseBlizzardDataBars(EAB.db.profile.useBlizzardDataBars and true or false)
        reload = EllesmereUI._SetXPBarStyle(EllesmereUI._GetXPBarStyle()) or reload
        K.AfterSwitch(reload)
    end
    visOpts.leftCfg = { type="dropdown", text="XP Bar Style", values=styleValues, order=styleOrder,
          -- A frame art this client lacks shows as the EllesmereUI bar it draws.
          getValue=function()
              local v = EllesmereUI._GetXPBarStyle()
              return styleValues[v] and v or "eui"
          end,
          -- Writes xpArt and maybe the Blizzard switch: one diff step over the
          -- profile, with the reload prompt inside it.
          setValue=function(v)
              local u = visRow and EllesmereUI._UndoDoBegin(visRow._leftRegion, nil, nil, true, AfterStyleUndo)
              K.AfterSwitch(EllesmereUI._SetXPBarStyle(v))
              if u then EllesmereUI._UndoEnd(u) end
          end }
    visRow, h = EllesmereUI.BuildVisibilityRow(W, parent, y, visOpts);  y = y - h
    if chrome then
        local rgn = visRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Visibility",
            anchorTo = rgn._control,
            rows = { K.ClickThroughRow(XP) },
        })
    end
    -- Rows below are hidden while visibility is Never (a Never flip rebuilds).
    if K.BarIsNever(XP) then return math.abs(y) end
    local gateFrom = EllesmereUI.CompareRowMark and EllesmereUI.CompareRowMark(parent) or 0

    y = K.SizeRow(y, XP)

    -- Show Dividers (its 5% and 10% colors inline; its settings row below
    -- exists only while it is on) | Orientation (its cog: Vertical Text).
    local divRowTop
    divRowTop, h = W:DualRow(parent, y,
        { type="toggle", text="Show Dividers",
          disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
          getValue=function() return S().showDividers end,
          setValue=EllesmereUI.SectionToggleSetValue(function(v)
              S().showDividers = v
              ns.ApplyDataBarLayout(XP)
          end) },
        K.OrientCfg({ XP }));  y = y - h
    K.OrientCog(divRowTop._rightRegion, { XP }, true)
    if chrome then
        -- The 5% Ticks swatch also greys while 5% Line Style is None (its
        -- tooltip then names every lock, the row's included).
        EllesmereUI.BuildInlineSwatches(divRowTop._leftRegion, {
            { tooltip = "5% Ticks", hasAlpha = true,
              disabled = function() return S().divider5Style == "none" end,
              disabledTooltip = function()
                  if _blizzDis() then return BLIZZ_DIS_TIP end
                  if not S().showDividers then return "Show Dividers" end
                  return "This option requires a 5% Line Style other than None"
              end,
              rawTooltip = _blizzDis,
              getValue = function()
                  local c = S().tick5Color
                  if c then return c.r or 220/255, c.g or 167/255, c.b or 127/255, c.a or 0.9 end
                  return 220/255, 167/255, 127/255, 0.9
              end,
              setValue = function(r, g, b, a)
                  EllesmereUI._PickerKeys(S(), nil, "tick5Color")
                  S().tick5Color = { r = r, g = g, b = b, a = a or 0.9 }
                  ns.ApplyDataBarLayout(XP)
              end },
            { tooltip = "10% Lines", hasAlpha = true,
              getValue = function()
                  local c = S().tick10Color
                  if c then return c.r or 1, c.g or 1, c.b or 1, c.a or 0.9 end
                  return 1, 1, 1, 0.9
              end,
              setValue = function(r, g, b, a)
                  EllesmereUI._PickerKeys(S(), nil, "tick10Color")
                  S().tick10Color = { r = r, g = g, b = b, a = a or 0.9 }
                  ns.ApplyDataBarLayout(XP)
              end },
        }, {
            disabled = function() return _blizzDis() or not S().showDividers end,
            disabledTooltip = function()
                if _blizzDis() then return BLIZZ_DIS_TIP end
                return "Show Dividers"
            end,
            rawTooltip = _blizzDis })
    end

    -- 5% Line Style (its cog: Show Ticks Over Fill Bar, the inverse of the
    -- saved smartTicks, which hides the marks the fill has passed) | Divider
    -- Text (its cog: the text's color, size and offsets), while Show
    -- Dividers is on.
    if S().showDividers then
        local divRow
        divRow, h = W:DualRow(parent, y,
            { type="dropdown", text="5% Line Style",
              values={ dashed="Dashed", dotted="Dotted", solid="Solid", none="None" },
              order={ "none", "dashed", "dotted", "solid" },
              disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
              getValue=function() return S().divider5Style or "dashed" end,
              setValue=function(v)
                  S().divider5Style = v
                  ns.ApplyDataBarLayout(XP)
                  EllesmereUI:RefreshPage()
              end },
            { type="toggle", text="Divider Text",
              disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
              getValue=function() return S().showDividerText end,
              setValue=function(v)
                  S().showDividerText = v
                  ns.ApplyDataBarLayout(XP)
                  EllesmereUI:RefreshPage()
              end });  y = y - h
        if chrome then
            local lRgn, rRgn = divRow._leftRegion, divRow._rightRegion
            EllesmereUI.BuildInlineCog(lRgn, {
                title = "Ticks",
                anchorTo = lRgn._control,
                captureRegion = lRgn,
                disabled = _blizzDis, disabledTooltip = BLIZZ_DIS_TIP, rawTooltip = true,
                rows = {
                    { type="toggle", label="Show Ticks Over Fill Bar",
                      get=function() return not S().smartTicks end,
                      set=function(v)
                          S().smartTicks = not v
                          ns.ApplyDataBarLayout(XP)
                      end },
                },
            })
            EllesmereUI.BuildInlineCog(rRgn, {
                title = "Divider Text",
                anchorTo = rRgn._control,
                captureRegion = rRgn,
                disabled = function() return _blizzDis() or not S().showDividerText end,
                disabledTooltip = function()
                    if _blizzDis() then return BLIZZ_DIS_TIP end
                    return "Divider Text"
                end,
                rawTooltip = _blizzDis,
                rows = {
                    { type="colorpicker", label="Text Color",
                      get=function()
                          local c = S().dividerTextColor
                          if c then return c.r or 1, c.g or 1, c.b or 1 end
                          return 1, 1, 1
                      end,
                      set=function(r, g, b)
                          EllesmereUI._PickerKeys(S(), nil, "dividerTextColor")
                          S().dividerTextColor = { r = r, g = g, b = b }
                          ns.ApplyDataBarLayout(XP)
                      end },
                    { type="slider", label="Text Size", min=6, max=18, step=1,
                      get=function() return S().dividerTextSize or 8 end,
                      set=function(v)
                          S().dividerTextSize = v
                          ns.ApplyDataBarLayout(XP)
                      end },
                    { type="slider", label="X Offset", min=-50, max=50, step=1,
                      get=function() return S().dividerTextOffX or 0 end,
                      set=function(v)
                          S().dividerTextOffX = v
                          ns.ApplyDataBarLayout(XP)
                      end },
                    { type="slider", label="Y Offset", min=-50, max=50, step=1,
                      get=function() return S().dividerTextOffY or 0 end,
                      set=function(v)
                          S().dividerTextOffY = v
                          ns.ApplyDataBarLayout(XP)
                      end },
                },
            })
        end
    end

    _, h = W:Spacer(parent, y, 12);  y = y - h

    -------------------------------------------------------------------
    --  CORE TEXT POSITIONS
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "CORE TEXT POSITIONS", y);  y = y - h

    -- The bar's texts, one slot each: only the ones that show something, two
    -- to a row, then Add Text Slot, which asks where the new text goes. Up to
    -- TEXTS_PER_POS texts share a position:
    -- its first is saved as textSlot<Stem> (unset, Center shows the old
    -- Default and the others nothing), the second and third as
    -- textSlot<Stem>2 / 3, each with its own Size, offsets and Show Rested;
    -- Center's first is the bar text, placed by Text Size and the Bar Text
    -- Offsets cog, and the only one a vertical bar shows. A text's name opens
    -- the positions it can move to; its dropdown checks and drags the items it
    -- shows, picks a bottom item instead, or takes it off (Remove, or every
    -- item unchecked by the time the list closes). A value saved before the
    -- items existed shows as its items here (the bar draws it as it was) and
    -- is rewritten only when edited. Structure changes rebuild the page.
    local MOVE_TIP = "Choose this text's slot position."
    local TEXTS_PER_POS = 3
    local POSITIONS = {
        { stem = "Center",      label = "Center Text",       name = "Center" },
        { stem = "Left",        label = "Left Text",         name = "Left" },
        { stem = "Right",       label = "Right Text",        name = "Right" },
        { stem = "TopLeft",     label = "Top Left Text",     name = "Top Left" },
        { stem = "TopRight",    label = "Top Right Text",    name = "Top Right" },
        { stem = "BottomLeft",  label = "Bottom Left Text",  name = "Bottom Left" },
        { stem = "BottomRight", label = "Bottom Right Text", name = "Bottom Right" },
    }
    local function SlotKey(stem, i) return "textSlot" .. stem .. (i > 1 and i or "") end
    -- Center's first text: the bar text itself.
    local function IsBarText(stem, i) return stem == "Center" and i == 1 end
    -- A text's saved value (the bar text: unset reads as the old Default).
    local function SlotRaw(stem, i)
        local v = S()[SlotKey(stem, i)]
        if v == nil and IsBarText(stem, i) then return "classic" end
        return v
    end
    -- Its items (into out) and their kind: "top", "solo" or nil for nothing,
    -- then true for the old Default text, then the value when the bar still
    -- draws it as it was. The bar text reads a value it does not know as
    -- Default, as the bar does.
    local function SlotItems(stem, i, out)
        local v = SlotRaw(stem, i)
        local kind, legacy, render = ns.XPTextItems(v, S(), out)
        if not kind and IsBarText(stem, i) and v ~= "none" then
            kind, legacy, render = ns.XPTextItems("classic", S(), out)
        end
        return kind, legacy, render
    end
    local scratch = {}
    local function Shows(stem, i) return SlotItems(stem, i, scratch) ~= nil end
    local function FreeIndex(stem)
        for i = 1, TEXTS_PER_POS do
            if not Shows(stem, i) then return i end
        end
    end
    -- Takes a text off: its value, Show Rested and its own size and offsets
    -- (the bar text: "none", its placement is the bar text's own).
    local function ClearSlot(stem, i)
        local s, key = S(), SlotKey(stem, i)
        s[key .. "Rested"] = nil
        if IsBarText(stem, i) then
            s[key] = "none"
        else
            s[key], s[key .. "Size"], s[key .. "XOffset"], s[key .. "YOffset"] = nil, nil, nil, nil
        end
    end
    local function Rebuild()
        ns.ApplyDataBarLayout(XP)
        EllesmereUI:RefreshPage(true)
    end
    -- Moves a text to the first free place at another position: its value and
    -- Show Rested, with its size and offsets unless either end is the bar text.
    -- One undo step on frame's row (it rewrites two slots); it takes over the
    -- menu pick's own step.
    local function MoveSlot(stem, i, toStem, frame)
        if toStem == stem then return end
        local j = FreeIndex(toStem)
        if not j then return end
        local u = EllesmereUI._UndoDoBegin(frame, nil, nil, true, Rebuild)
        local s, from, to = S(), SlotKey(stem, i), SlotKey(toStem, j)
        local v = SlotRaw(stem, i)
        -- The bar text shows a value it does not know as Default: so it moves.
        if not ns.XPTextItems(v, s, scratch) then v = "classic" end
        local rested = s[from .. "Rested"]
        local carry = not IsBarText(stem, i)
        local size, ox, oy = s[from .. "Size"], s[from .. "XOffset"], s[from .. "YOffset"]
        ClearSlot(stem, i)
        s[to] = v
        s[to .. "Rested"] = rested
        if not IsBarText(toStem, j) then
            s[to .. "Size"] = carry and size or nil
            s[to .. "XOffset"] = carry and ox or nil
            s[to .. "YOffset"] = carry and oy or nil
        end
        Rebuild()
        if u then EllesmereUI._UndoEnd(u) end
    end
    -- Add Text Slot: a fresh text at the first free place of the position the
    -- player picked from the button's list, showing Current % with Show
    -- Rested on. The rebuild is immediate, so the new row reports the write.
    -- One undo step on frame (the button), taking over the pick's step.
    local function AddAt(stem, frame)
        local idx = FreeIndex(stem)
        if not idx then return end
        local u = EllesmereUI._UndoDoBegin(frame, nil, nil, true, Rebuild)
        local s, key = S(), SlotKey(stem, idx)
        if not IsBarText(stem, idx) then ClearSlot(stem, idx) end
        s[key] = "pct"
        s[key .. "Rested"] = true
        addedKey = key
        Rebuild()
        addedKey = nil
        if u then EllesmereUI._UndoEnd(u) end
    end
    -- Room for another text: any free place, or on a vertical bar the bar
    -- text's own place (the only text a vertical bar draws).
    local function AddRoom()
        if Vertical() then return not Shows("Center", 1) end
        for _, p in ipairs(POSITIONS) do
            if FreeIndex(p.stem) then return true end
        end
        return false
    end

    -- The texts that show something, in position order; a position's second
    -- and third are numbered.
    -- Hold to Peek builds this page under the other profile: a text only the
    -- active profile shows keeps its entry there (struck, EllesmereUI.CompareInA).
    local CIA = EllesmereUI.CompareInA
    local entries = {}
    for _, p in ipairs(POSITIONS) do
        local rank = 0
        for i = 1, TEXTS_PER_POS do
            if Shows(p.stem, i) or (CIA and CIA(Shows, p.stem, i)) then
                rank = rank + 1
                entries[#entries + 1] = { pos = p, i = i, rank = rank }
            end
        end
    end
    local function EntryLabel(e)
        local base = EllesmereUI.L(e.pos.label)
        return e.rank > 1 and (base .. " " .. e.rank) or base
    end
    -- Every text but the bar text draws on a horizontal bar only.
    local function EntryLocked(e)
        return _blizzDis() or (not IsBarText(e.pos.stem, e.i) and Vertical())
    end
    local function SlotLockTip()
        if _blizzDis() then return BLIZZ_DIS_TIP end
        return "Horizontal Orientation"
    end
    -- A value's name: its items' names, " - " between them (nil for nothing).
    local labelScratch = {}
    local function ValueLabel(v)
        if not ns.XPTextItems(v, S(), labelScratch) then return nil end
        local names = {}
        for n = 1, #labelScratch do names[n] = EllesmereUI.L(ITEM_LABEL[labelScratch[n]]) end
        return table.concat(names, " - ")
    end
    -- The row's own dropdown, hidden under the checkbox list: Spec Overrides
    -- read and write the text's value through it. One entry per item; any
    -- other value is named by its items.
    local PH_VALUES = setmetatable({ none = "Remove" }, { __index = function(_, k)
        if type(k) == "string" and k:sub(1, 1) ~= "_" then return ValueLabel(k) end
    end })
    local PH_ORDER = { "none" }
    for _, list in ipairs({ TOP_ITEMS, SOLO_ITEMS }) do
        PH_ORDER[#PH_ORDER + 1] = "---"
        for _, it in ipairs(list) do
            PH_VALUES[it.key] = it.label
            PH_ORDER[#PH_ORDER + 1] = it.key
        end
    end
    local function EntryCfg(e)
        local stem, i = e.pos.stem, e.i
        return { type="dropdown", text=EntryLabel(e), values=PH_VALUES, order=PH_ORDER,
              disabled=function() return EntryLocked(e) end, disabledTooltip=SlotLockTip, rawTooltip=_blizzDis,
              getValue=function() return SlotRaw(stem, i) or "none" end,
              -- Compare Profiles: Remove shows nothing in that profile
              cmpGone=function(v) return v == "none" end,
              setValue=function(v)
                  S()[SlotKey(stem, i)] = v
                  ns.ApplyDataBarLayout(XP)
              end }
    end

    -- Saves a text's new value; the old Default text keeps its rested part
    -- (Show Rested) once it is rewritten. rgn: the row, for Spec Overrides,
    -- whose slot is read before the write (a rebuild may dress the row again
    -- for another setting).
    local function WriteSlot(stem, i, v, rgn)
        local snap = rgn and EllesmereUI._SOAttribution(rgn)
        local s, key = S(), SlotKey(stem, i)
        local _, legacy = SlotItems(stem, i, scratch)
        if legacy and s[key .. "Rested"] == nil then s[key .. "Rested"] = true end
        s[key] = v
        ns.ApplyDataBarLayout(XP)
        if rgn then EllesmereUI._NotifySettingWrite(rgn, snap) end
    end

    -- Show Rested: the rested XP after the text's first Current %, Current or
    -- Current / Max (on for the old Default text until set).
    local function RestedRow(stem, i)
        local key = SlotKey(stem, i) .. "Rested"
        local function Eligible()
            if SlotItems(stem, i, scratch) ~= "top" then return false end
            for n = 1, #scratch do
                if RESTED_ITEM[scratch[n]] then return true end
            end
            return false
        end
        return { type="toggle", label="Show Rested",
              disabled=function() return not Eligible() end,
              disabledTooltip="This option requires Current %, Current or Current / Max",
              get=function()
                  local _, legacy = SlotItems(stem, i, scratch)
                  return ns.XPTextRested(S(), key, legacy)
              end,
              set=function(v)
                  -- An old value the bar still draws as it was (the old Default
                  -- aside, whose rested part follows this) becomes its items.
                  local _, _, render = SlotItems(stem, i, scratch)
                  if render and render ~= "classic" then
                      S()[SlotKey(stem, i)] = table.concat(scratch, ",")
                  end
                  S()[key] = v and true or false
                  ns.ApplyDataBarLayout(XP)
              end }
    end

    -- The text's items: a checkbox list over its value (the top items, in the
    -- order dragged), Remove above it and the bottom items below it as plain
    -- choices. Checked items come first, in their order, each time it opens;
    -- the text's order is the order of its checked rows. Unchecking every item
    -- takes the text off once the list closes (until then another can be
    -- checked); a bottom item shows alone.
    local function ItemsDropdown(rgn, e)
        local stem, i = e.pos.stem, e.i
        local own = {}
        local emptied
        local rows = {}
        for n, it in ipairs(TOP_ITEMS) do rows[n] = { key = it.key, label = it.label } end
        local function Checked(k)
            if SlotItems(stem, i, own) ~= "top" then return false end
            for n = 1, #own do
                if own[n] == k then return true end
            end
            return false
        end
        -- The checked items in the list's order (k turned on or off first).
        local function WriteChecked(order, k, on)
            local set = {}
            if SlotItems(stem, i, own) == "top" then
                for n = 1, #own do set[own[n]] = true end
            end
            if k then set[k] = on or nil end
            local out = {}
            for n = 1, #order do
                if set[order[n]] then out[#out + 1] = order[n] end
            end
            emptied = (#out == 0)
            WriteSlot(stem, i, emptied and "none" or table.concat(out, ","), rgn)
            EllesmereUI:RefreshPage()
        end
        local ctrl = rgn._control
        local ddW = ctrl and ctrl:GetWidth() or 0
        if ddW < 50 then ddW = 210 end
        local cbDD, cbRefresh = EllesmereUI.BuildReorderCBDropdown(rgn, ddW, rgn:GetFrameLevel() + 2, rows,
            Checked,
            function(k, v, order) WriteChecked(order, k, v) end,
            { undoDeep = true, undoAfter = function() Rebuild() end,
                hint = "Drag to Reorder",
                head = { { key = "none", label = "Remove" } },
                onHead = function()
                    emptied = nil
                    -- the row's slot, read before the write and the rebuild
                    local snap = EllesmereUI._SOAttribution(rgn)
                    ClearSlot(stem, i)
                    EllesmereUI._NotifySettingWrite(rgn, snap)
                    Rebuild()
                end,
                tail = SOLO_ITEMS,
                tailSelected = function(k)
                    return SlotItems(stem, i, own) == "solo" and own[1] == k
                end,
                onTail = function(k)
                    emptied = nil
                    WriteSlot(stem, i, k, rgn)
                    EllesmereUI:RefreshPage()
                end,
                openOrder = function()
                    if SlotItems(stem, i, own) ~= "top" then return nil end
                    local keys = {}
                    for n = 1, #own do keys[n] = own[n] end
                    return keys
                end,
                setOrder = function(order)
                    if SlotItems(stem, i, own) == "top" then WriteChecked(order) end
                end,
                onClose = function()
                    if emptied and not Shows(stem, i) then
                        emptied = nil
                        -- the row's slot, read before the write and the rebuild
                        local snap = EllesmereUI._SOAttribution(rgn)
                        ClearSlot(stem, i)
                        EllesmereUI._NotifySettingWrite(rgn, snap)
                        Rebuild()
                    end
                end,
                summaryLabel = function() return ValueLabel(SlotRaw(stem, i)) or EllesmereUI.L("None") end,
            })
        local p1, rel, p2, ax, ay
        if ctrl then
            p1, rel, p2, ax, ay = ctrl:GetPoint(1)
            ctrl:Hide()
        end
        if p1 then cbDD:SetPoint(p1, rel, p2, ax, ay)
        else EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0) end
        rgn._control = cbDD
        rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbRefresh)
        -- The list has no disabled state of its own: grey it and block clicks;
        -- the row's disabled overlay explains the lock.
        local function SyncLock()
            local off = EntryLocked(e)
            cbDD:SetAlpha(off and 0.3 or 1)
            cbDD:EnableMouse(not off)
        end
        SyncLock()
        EllesmereUI.RegisterWidgetRefresh(SyncLock)
    end
    -- A text's cog (all but the bar text): its Size, offsets and Show Rested.
    local function SlotCog(rgn, e)
        local stem, i = e.pos.stem, e.i
        local key = SlotKey(stem, i)
        local sizeKey, xKey, yKey = key .. "Size", key .. "XOffset", key .. "YOffset"
        local rows = {
            { type="slider", label="Size", min=6, max=24, step=1,
              get=function() return S()[sizeKey] or S().textSize or 9 end,
              set=function(v)
                  S()[sizeKey] = v
                  ns.ApplyDataBarLayout(XP)
              end },
            { type="slider", label="X Offset", min=-150, max=150, step=1,
              get=function() return S()[xKey] or 0 end,
              set=function(v)
                  S()[xKey] = v
                  ns.ApplyDataBarLayout(XP)
              end },
            { type="slider", label="Y Offset", min=-150, max=150, step=1,
              get=function() return S()[yKey] or 0 end,
              set=function(v)
                  S()[yKey] = v
                  ns.ApplyDataBarLayout(XP)
              end },
        }
        rows[#rows + 1] = RestedRow(stem, i)
        EllesmereUI.BuildInlineCog(rgn, {
            title = EntryLabel(e),
            anchorTo = rgn._control,
            captureRegion = rgn,
            disabled = function() return EntryLocked(e) end,
            disabledTooltip = SlotLockTip,
            rawTooltip = _blizzDis,
            rows = rows,
        })
    end
    -- The text's name with a white chevron (the accent while hovered or open;
    -- a darker white when the accent itself is white): the standard dropdown
    -- list of the positions it can move to, built on first open (the one it
    -- is in selected, a full one greyed, all but Center on a vertical bar).
    local CHEVRON = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png"
    local POS_VALUES, POS_ORDER = {}, {}
    for _, p in ipairs(POSITIONS) do
        POS_VALUES[p.stem] = p.name
        POS_ORDER[#POS_ORDER + 1] = p.stem
    end
    local function ChevronHoverColor()
        local ac = EllesmereUI.ELLESMERE_GREEN
        if ac.r > 0.9 and ac.g > 0.9 and ac.b > 0.9 then return 0.72, 0.72, 0.72 end
        return ac.r, ac.g, ac.b
    end
    local NO_PAINT = { SetColor = function() end, SetColorTexture = function() end }
    local function PositionPicker(rgn, e)
        local label = rgn._label
        local btn = CreateFrame("Button", nil, rgn)
        btn:SetFrameLevel(rgn:GetFrameLevel() + 12)
        local arrow = btn:CreateTexture(nil, "ARTWORK")
        arrow:SetTexture(CHEVRON)
        arrow:SetSize(17, 17)
        arrow:SetPoint("LEFT", label, "LEFT", math.ceil(label:GetStringWidth()) + 6, -1)
        btn:SetPoint("TOPLEFT", label, "TOPLEFT", -4, 5)
        btn:SetPoint("BOTTOMRIGHT", arrow, "BOTTOMRIGHT", 2, -2)
        local menu
        -- The name takes the chevron's color while lit (its own white back).
        local function Lit(on)
            if on then
                local r, g, b = ChevronHoverColor()
                arrow:SetVertexColor(r, g, b)
                label:SetTextColor(r, g, b)
            else
                arrow:SetVertexColor(1, 1, 1)
                label:SetTextColor(EllesmereUI.TEXT_WHITE_R, EllesmereUI.TEXT_WHITE_G, EllesmereUI.TEXT_WHITE_B)
            end
        end
        Lit(false)
        local function OnEnter()
            if EntryLocked(e) then
                local tip = SlotLockTip()
                EllesmereUI.ShowWidgetTooltip(btn, _blizzDis() and tip or EllesmereUI.DisabledTooltip(tip))
                return
            end
            Lit(true)
            if not (menu and menu:IsShown()) then EllesmereUI.ShowWidgetTooltip(btn, MOVE_TIP) end
        end
        local function OnLeave()
            if not (menu and menu:IsShown()) then Lit(false) end
            EllesmereUI.HideWidgetTooltip()
        end
        btn:SetScript("OnEnter", OnEnter)
        btn:SetScript("OnLeave", OnLeave)
        -- The list's label stand-in: the menu writes the picked name there,
        -- never over the text's own name.
        local proxyLbl = EllesmereUI.MakeFont(btn, 12, nil, 1, 1, 1)
        proxyLbl:Hide()
        local function EnsureMenu()
            if menu then return menu end
            local refresh
            menu, _, refresh = EllesmereUI.BuildDropdownMenu(btn, 170, POS_ORDER, POS_VALUES,
                function() return e.pos.stem end,
                function(v) MoveSlot(e.pos.stem, e.i, v, rgn) end,
                proxyLbl, "regular",
                function(v)
                    if v == e.pos.stem then return nil end
                    if v ~= "Center" and Vertical() then return EllesmereUI.DisabledTooltip("Horizontal Orientation") end
                    if not FreeIndex(v) then return true end
                end)
            -- The standard open/close behaviour (scale, click-away, scroll-away);
            -- the button keeps its own look and clicks.
            EllesmereUI.WireDropdownScripts(btn, proxyLbl, NO_PAINT, NO_PAINT, menu, refresh, EllesmereUI.RD_DD_COLOURS, true)
            btn:HookScript("OnEnter", OnEnter)
            btn:HookScript("OnLeave", OnLeave)
            menu:HookScript("OnShow", function() Lit(true) end)
            menu:HookScript("OnHide", function() Lit(btn:IsMouseOver()) end)
            return menu
        end
        btn:SetScript("OnClick", function()
            if EntryLocked(e) then return end
            EllesmereUI.HideWidgetTooltip()
            local m = EnsureMenu()
            if m:IsShown() then m:Hide() else m:Show() end
        end)
        btn:HookScript("OnHide", function() if menu then menu:Hide() end end)
        local function SyncLock() arrow:SetShown(not EntryLocked(e)) end
        EllesmereUI.RegisterWidgetRefresh(SyncLock)
        SyncLock()
    end

    -- Add Text Slot opens the list of positions (the standard dropdown menu,
    -- as wide as the button, built on first open; a full position greyed,
    -- and on a vertical bar every position but the bar text's own): the
    -- player picks where the new text goes.
    local ADD_W = 220
    local addOpen   -- the button's click, once its row is built
    local function AddPicker(rgn)
        local btn = rgn._control
        -- Its own hover look, kept past the menu wiring (which takes the scripts).
        local enter, leave = btn:GetScript("OnEnter"), btn:GetScript("OnLeave")
        local proxyLbl = EllesmereUI.MakeFont(btn, 12, nil, 1, 1, 1)
        proxyLbl:Hide()
        local menu
        local function EnsureMenu()
            if menu then return menu end
            local refresh
            menu, _, refresh = EllesmereUI.BuildDropdownMenu(btn, ADD_W, POS_ORDER, POS_VALUES,
                function() return nil end,
                function(v) AddAt(v, btn) end,
                proxyLbl, "regular",
                function(v)
                    if Vertical() then
                        if v ~= "Center" then return EllesmereUI.DisabledTooltip("Horizontal Orientation") end
                        if Shows("Center", 1) then return true end
                        return nil
                    end
                    if not FreeIndex(v) then return true end
                end)
            EllesmereUI.WireDropdownScripts(btn, proxyLbl, NO_PAINT, NO_PAINT, menu, refresh, EllesmereUI.RD_DD_COLOURS, true)
            btn:HookScript("OnEnter", enter)
            btn:HookScript("OnLeave", function(self) if not menu:IsShown() then leave(self) end end)
            menu:HookScript("OnHide", function() if not btn:IsMouseOver() then leave(btn) end end)
            return menu
        end
        addOpen = function()
            local m = EnsureMenu()
            if m:IsShown() then m:Hide() else m:Show() end
        end
        btn:HookScript("OnHide", function() if menu then menu:Hide() end end)
    end

    -- The texts two to a row, Add Text Slot in the slot after the last.
    local addCfg = { type="button", text="+ Add Text Slot", width=ADD_W,
          onClick=function() if addOpen then addOpen() end end,
          disabled=function() return _blizzDis() or not AddRoom() end,
          disabledTooltip=function()
              if _blizzDis() then return BLIZZ_DIS_TIP end
              if Vertical() then return "Horizontal Orientation" end
              return "Every text position is full."
          end,
          rawTooltip=function() return _blizzDis() or not Vertical() end }
    local cells = {}
    for k = 1, #entries do cells[k] = entries[k] end
    cells[#cells + 1] = addCfg
    local function CellCfg(c)
        if c == nil then return EllesmereUI.BlankRowCfg() end
        if c == addCfg then return addCfg end
        return EntryCfg(c)
    end
    local function CellChrome(rgn, c)
        if not chrome or c == nil then return end
        if c == addCfg then
            if live then AddPicker(rgn) end
            return
        end
        if live then
            PositionPicker(rgn, c)
            ItemsDropdown(rgn, c)
        end
        if IsBarText(c.pos.stem, c.i) then
            K.TextCog(rgn, XP, { RestedRow(c.pos.stem, c.i) })
        else
            SlotCog(rgn, c)
        end
        -- The text Add Text Slot just made: its own row takes the write, its
        -- slot read now, while this build's row holds it.
        if live and addedKey and addedKey == SlotKey(c.pos.stem, c.i) then
            addedKey = nil
            local snap = EllesmereUI._SOAttribution(rgn)
            EllesmereUI._NotifySettingWrite(rgn, snap)
        end
    end
    for k = 1, #cells, 2 do
        local l, r = cells[k], cells[k + 1]
        local row
        row, h = W:DualRow(parent, y, CellCfg(l), CellCfg(r));  y = y - h
        CellChrome(row._leftRegion, l)
        CellChrome(row._rightRegion, r)
    end

    _, h = W:Spacer(parent, y, 12);  y = y - h

    -------------------------------------------------------------------
    --  DISPLAY
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "DISPLAY", y);  y = y - h

    -- Text Size (the bar text's, and every other text's until its own is
    -- set) | Text Background (its color and opacity inline): a box behind
    -- every text shown.
    local textBgRow
    textBgRow, h = W:DualRow(parent, y, K.TextSizeCfg(XP),
        { type="toggle", text="Text Background",
          disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
          getValue=function() return S().showTextBg end,
          setValue=function(v)
              S().showTextBg = v
              ns.ApplyDataBarLayout(XP)
              EllesmereUI:RefreshPage()
          end });  y = y - h
    if chrome then
        EllesmereUI.BuildInlineSwatches(textBgRow._rightRegion, {
            { tooltip = "Background Color", hasAlpha = true,
              getValue = function()
                  local c = S().textBgColor
                  if c then return c.r or 0.06, c.g or 0.06, c.b or 0.08, c.a or 0.9 end
                  return 0.06, 0.06, 0.08, 0.9
              end,
              setValue = function(r, g, b, a)
                  EllesmereUI._PickerKeys(S(), nil, "textBgColor")
                  S().textBgColor = { r = r, g = g, b = b, a = a or 0.9 }
                  ns.ApplyDataBarLayout(XP)
              end },
        }, {
            disabled = function() return _blizzDis() or not S().showTextBg end,
            disabledTooltip = function()
                if _blizzDis() then return BLIZZ_DIS_TIP end
                return "Text Background"
            end,
            rawTooltip = _blizzDis })
    end

    -- Border Style | Border Size, no Custom Border toggle: the plain line
    -- shows as Solid 1px until the first edit turns the border on.
    y = K.BorderRows(y, XP, true)

    -- Fill Style: Custom Color (the fill color swatches inline: Custom,
    -- Accent, Reactive), Horizontal / Vertical Gradient (s.fillGradient; its
    -- Gradient Start and End colors inline, s.fillGradStart / fillGradEnd,
    -- defaults in ns.XPBarGradient) or a profession skill-bar animation (its
    -- cog inline: Animate on XP Gain, on by default -- nil plays, false stops
    -- it -- and Loop Animation, off by default, one turning the other off;
    -- Stretch to Bar draws one copy across the bar instead of tiles at the
    -- art's proportions). Only the flipbooks this client has are offered, and
    -- none on a vertical bar (the art is horizontal). Switching to another
    -- kind rebuilds the page for its inline control.
    local fillVals = { custom = "Custom Color", gradH = "Horizontal Gradient", gradV = "Vertical Gradient" }
    local fillOrder = { "custom", "gradH", "gradV" }
    if not Vertical() then
        for _, c in ipairs(FLIP_CANDS) do
            if C_Texture.GetAtlasInfo(c[1]) then
                if #fillOrder == 3 then fillOrder[4] = "---" end
                fillVals[c[1]] = c[2]; fillOrder[#fillOrder + 1] = c[1]
            end
        end
    end
    local GRAD_KEY = { HORIZONTAL = "gradH", VERTICAL = "gradV" }
    local GRAD_DIR = { gradH = "HORIZONTAL", gradV = "VERTICAL" }
    local function FillKey()
        local f = S().fvFill
        if f and fillVals[f] then return f end
        return GRAD_KEY[S().fillGradient] or "custom"
    end
    local function FillKind()
        local k = FillKey()
        if k == "custom" then return "custom" end
        return GRAD_DIR[k] and "gradient" or "flip"
    end
    local function Custom() return FillKind() == "custom" end
    -- Rested Color: the rested XP shown ahead of the fill (dark blue at half
    -- opacity until set).
    local fillRow
    fillRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Fill Style", values=fillVals, order=fillOrder,
          disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
          getValue=FillKey,
          setValue=function(v)
              local was = FillKind()
              local s = S()
              s.fillGradient = GRAD_DIR[v]
              s.fvFill = (v ~= "custom" and not GRAD_DIR[v]) and v or nil
              ns.ApplyDataBarLayout(XP)
              -- Another kind needs its own inline control: rebuild.
              if FillKind() ~= was then EllesmereUI:RefreshPage(true) else EllesmereUI:RefreshPage() end
          end },
        { type="colorpicker", text="Rested Color", hasAlpha=true,
          disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
          getValue=function()
              local c = S().restedColor
              if c then return c.r or 0.15, c.g or 0.30, c.b or 0.60, c.a or 0.5 end
              return 0.15, 0.30, 0.60, 0.5
          end,
          setValue=function(r, g, b, a)
              EllesmereUI._PickerKeys(S(), nil, "restedColor")
              S().restedColor = { r = r, g = g, b = b, a = a or 0.5 }
              ns.ApplyDataBarLayout(XP)
          end });  y = y - h
    if chrome then
        local rgn = fillRow._leftRegion
        if Custom() then
            EllesmereUI.BuildInlineSwatches(rgn, K.ColorSwatches(XP),
                { disabled = _blizzDis, disabledTooltip = BLIZZ_DIS_TIP, rawTooltip = true })
        elseif FillKind() == "gradient" then
            -- One gradient swatch: its picker sets both colors and the direction
            -- (the dropdown's Horizontal / Vertical; Fill Style turns it off).
            EllesmereUI.BuildInlineSwatches(rgn, {
                { tooltip = "Gradient", hasAlpha = true,
                  getValue = function()
                      local _, _, _, _, _, r, g, b, a = ns.XPBarGradient(S())
                      return r, g, b, a
                  end,
                  setValue = function(r, g, b, a)
                      S().fillGradEnd = { r = r, g = g, b = b, a = a or 1 }
                      ns.ApplyDataBarLayout(XP)
                  end,
                  gradientPicker = {
                      noOff = true, startHasAlpha = true, captureStart = true,
                      enabled = function() return true end,
                      setEnabled = function() end,
                      dir = function() return S().fillGradient or "HORIZONTAL" end,
                      setDir = function(v)
                          S().fillGradient = v
                          ns.ApplyDataBarLayout(XP)
                      end,
                      start = function()
                          local _, r, g, b, a = ns.XPBarGradient(S())
                          return r, g, b, a
                      end,
                      setStart = function(r, g, b, a)
                          S().fillGradStart = { r = r, g = g, b = b, a = a or 1 }
                          ns.ApplyDataBarLayout(XP)
                      end,
                      snapshot = function()
                          return EllesmereUI.KeySnapshot(S(), function() ns.ApplyDataBarLayout(XP) end,
                              "fillGradient", "fillGradStart", "fillGradEnd")
                      end,
                  } },
            }, { disabled = _blizzDis, disabledTooltip = BLIZZ_DIS_TIP, rawTooltip = true })
        else
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Fill Animation",
                anchorTo = rgn._control,
                captureRegion = rgn,
                disabled = _blizzDis, disabledTooltip = BLIZZ_DIS_TIP, rawTooltip = true,
                rows = {
                    { type="toggle", label="Animate on XP Gain",
                      get=function() return S().fvFillSmart ~= false and not S().fvFillAnim end,
                      set=function(on)
                          if on then
                              S().fvFillSmart = nil; S().fvFillAnim = nil
                          else
                              S().fvFillSmart = false
                          end
                          ns.ApplyDataBarLayout(XP)
                      end },
                    { type="toggle", label="Loop Animation",
                      get=function() return S().fvFillAnim == true end,
                      set=function(on)
                          if on then
                              S().fvFillAnim = true; S().fvFillSmart = false
                          else
                              S().fvFillAnim = nil
                          end
                          ns.ApplyDataBarLayout(XP)
                      end },
                    { type="toggle", label="Stretch to Bar",
                      get=function() return S().fvFillStretch end,
                      set=function(on) S().fvFillStretch = on or nil; ns.ApplyDataBarLayout(XP) end },
                },
            })
        end
    end

    -- Background: its opacity (the slider, "Background Opacity" on hover) and
    -- its color inline, locked at 0%; both fall back to the style's own
    -- background until set, ns.XPBarBackground) | Bar Texture.
    local bgRow
    bgRow, h = W:DualRow(parent, y,
        { type="slider", text="Background", min=0, max=100, step=1,
          tooltipOnControl="Background Opacity",
          disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
          getValue=function()
              local _, _, _, op = ns.XPBarBackground(S())
              return op
          end,
          setValue=function(v)
              local _, _, _, was = ns.XPBarBackground(S())
              S().barBgOpacity = v
              ns.ApplyDataBarLayout(XP)
              -- The color swatch locks at 0%: refresh only on that edge.
              if (was <= 0) ~= (v <= 0) then EllesmereUI:RefreshPage() end
          end },
        K.TexCfg(XP));  y = y - h
    K.RadiusCog(bgRow._rightRegion, XP)
    -- The background's Gradient (the parent's gradient swatch) leads the
    -- list: from the Background Color (its Start) to its own color, at the
    -- Background opacity (barBgGradientEnabled / barBgGradientDir /
    -- barBgGradientColor). The search finds it, so the list is built outside
    -- the chrome guard (the builder returns in the prebuild by itself).
    do
        local function BgOff()
            if _blizzDis() then return true end
            local _, _, _, op = ns.XPBarBackground(S())
            return op <= 0
        end
        local function Relayout() ns.ApplyDataBarLayout(XP) end
        EllesmereUI.BuildInlineSwatches(bgRow._leftRegion, {
            { tooltip = "Gradient", hasAlpha = false,
              disabled = BgOff,
              getValue = function()
                  local c = S().barBgGradientColor
                  if c then return c.r or 0.20, c.g or 0.20, c.b or 0.80, 1 end
                  return 0.20, 0.20, 0.80, 1
              end,
              setValue = function(r, g, b)
                  S().barBgGradientColor = { r = r, g = g, b = b }
                  Relayout()
              end,
              gradientPicker = EllesmereUI.GradientPickerKeys(S, "barBgGradientEnabled", "barBgGradientDir", Relayout, {
                  start = function()
                      local r, g, b = ns.XPBarBackground(S())
                      return r, g, b, 1
                  end,
                  setStart = function(r, g, b)
                      S().barBgColor = { r = r, g = g, b = b }
                      Relayout()
                  end,
                  snapshot = function()
                      return EllesmereUI.KeySnapshot(S(), Relayout, "barBgGradientEnabled", "barBgGradientDir",
                          "barBgGradientColor", "barBgColor")
                  end,
              }) },
            { tooltip = "Background Color",
              getValue = function()
                  local r, g, b = ns.XPBarBackground(S())
                  return r, g, b
              end,
              setValue = function(r, g, b)
                  EllesmereUI._PickerKeys(S(), nil, "barBgColor")
                  S().barBgColor = { r = r, g = g, b = b }
                  ns.ApplyDataBarLayout(XP)
              end },
        }, {
            disabled = BgOff,
            disabledTooltip = function()
                if _blizzDis() then return BLIZZ_DIS_TIP end
                return "This option requires Background above 0%"
            end,
            rawTooltip = _blizzDis })
    end

    -- Quest XP Overlay: the completed / incomplete colors as inline swatches
    -- (green / gold at 60% until set, ns.XPQuestColor), the filters in its cog
    -- | Overlay Texture: the Bar Texture list led by Same as Bar (unset, the
    -- overlay draws with the bar's texture; s.questOverlayTexture).
    local function overlayOff() return _blizzDis() or not S().questOverlay end
    local function overlayOffTip()
        if _blizzDis() then return BLIZZ_DIS_TIP end
        return "Quest XP Overlay"
    end
    local ovTexValues = { __bar = "Same as Bar", _menuOpts = K.TexValues._menuOpts }
    local ovTexOrder = { "__bar", "---" }
    for _, key in ipairs(K.TexOrder) do
        if key ~= "---" then ovTexValues[key] = K.TexValues[key] end
        ovTexOrder[#ovTexOrder + 1] = key
    end
    local questRow
    questRow, h = W:DualRow(parent, y,
        { type="toggle", text="Quest XP Overlay",
          disabled=_blizzDis, disabledTooltip=BLIZZ_DIS_TIP, rawTooltip=true,
          getValue=function() return S().questOverlay end,
          setValue=function(v)
              S().questOverlay = v
              ns.ApplyDataBarLayout(XP)
              EllesmereUI:RefreshPage()
          end },
        { type="dropdown", text="Overlay Texture", values=ovTexValues, order=ovTexOrder,
          disabled=overlayOff, disabledTooltip=overlayOffTip, rawTooltip=_blizzDis,
          getValue=function() return S().questOverlayTexture or "__bar" end,
          setValue=function(v)
              S().questOverlayTexture = v ~= "__bar" and v or nil
              ns.ApplyDataBarLayout(XP)
          end });  y = y - h
    if chrome then
        local rgn = questRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Quest XP Overlay",
            captureRegion = rgn,
            disabled = overlayOff,
            disabledTooltip = overlayOffTip,
            rawTooltip = _blizzDis,
            rows = {
                { type="toggle", label="Completed Quests Only",
                  get=function() return S().questOverlayCompleted end,
                  set=function(v)
                      S().questOverlayCompleted = v or nil
                      ns.ApplyDataBarLayout(XP)
                      EllesmereUI:RefreshPage()
                  end },
                { type="toggle", label="Current Zone Only",
                  get=function() return S().questOverlayZone end,
                  set=function(v)
                      S().questOverlayZone = v or nil
                      ns.ApplyDataBarLayout(XP)
                  end },
                { type="toggle", label="Tracked Quests Only",
                  tooltip="Counts only the quests ticked in your quest log.",
                  get=function() return S().questOverlayTracked end,
                  set=function(v)
                      S().questOverlayTracked = v or nil
                      ns.ApplyDataBarLayout(XP)
                  end },
            },
        })
        EllesmereUI.BuildInlineSwatches(rgn, {
            { tooltip = "Completed Color", hasAlpha = true,
              getValue = function() return ns.XPQuestColor(S(), true) end,
              setValue = function(r, g, b, a)
                  EllesmereUI._PickerKeys(S(), nil, "questOverlayDoneColor")
                  S().questOverlayDoneColor = { r = r, g = g, b = b, a = a or 0.6 }
                  ns.ApplyDataBarLayout(XP)
              end },
            { tooltip = "Incomplete Color", hasAlpha = true,
              disabled = function() return S().questOverlayCompleted end,
              disabledTooltip = function()
                  if _blizzDis() then return BLIZZ_DIS_TIP end
                  if not S().questOverlay then return "Quest XP Overlay" end
                  return "Completed Quests Only"
              end,
              requireState = function()
                  if S().questOverlay and not _blizzDis() then return "disabled" end
              end,
              rawTooltip = _blizzDis,
              getValue = function() return ns.XPQuestColor(S(), false) end,
              setValue = function(r, g, b, a)
                  EllesmereUI._PickerKeys(S(), nil, "questOverlayColor")
                  S().questOverlayColor = { r = r, g = g, b = b, a = a or 0.6 }
                  ns.ApplyDataBarLayout(XP)
              end },
        }, { disabled = overlayOff, disabledTooltip = overlayOffTip, rawTooltip = _blizzDis })
    end

    K.GateNever(gateFrom, XP)
    return math.abs(y)
end

-- Used by EUI_ActionBars_Options.lua
ns.ABO_BuildXPBarPage = BuildXPBarPage
