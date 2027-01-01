if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  Social UI (12.1 friends window: SocialUIFrame, Blizzard_SocialUI).
--
--  CHROME ONLY: window shell, border, title, close button, Battle.net bar, and
--  the per-tab controls (search box, filter dropdown, action button).
--  Deliberately 100% stock: side tab icons (LargeSideTabButtonTemplate), every
--  ScrollBox/ScrollBar/pooled list row (friend cards are the friends kit's).
--
--  ENUMERATIVE on purpose: NO CommonChrome/ControlsIn/ButtonsIn/ScrollBarsIn
--  sweeps anywhere, since those walk the frame tree into list content and the tab strip. Every target below is named.
--
--  Under the card's EllesmereUI look only: Blizz Default keeps Blizzard's window
--  (the friends kit adds its decoration to the cards).
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local WSkin = ns.WSkin
if not WSkin then return end

local GetFFD = WSkin.GetFFD

local SP = {
    CONTENT_KEYS = {
        "FriendsList", "RecentAlliesList", "QuickJoinFrame",
        "FriendRequestsList", "RecruitAFriendFrame", "RaidFrame",
    },

    -- Blizzard ships the search box at 20 tall, filter dropdown at 30; both meet in the middle so the filter row reads as one strip.
    CONTROL_H  = 26,
    FILTER_PAD = 10,   -- left inset of the (now left-aligned) Filter label

    -- Hamburger is a 34px plate around a native-size atlas: shrink the plate, shrink the glyph less.
    MENU_BTN_SZ  = 28,
    MENU_ICON_SZ = 16,
    MENU_ICON_Y  = -1,   -- glyph nudged down inside the plate

    -- Filter dropdown's right edge, measured from the window's right edge:
    -- content frames sit at BOTTOMRIGHT -2, FilterBar spans them, dropdown
    -- inset RIGHT -10 inside that. WSkin.Dropdown/Button fill SetAllPoints, so frame edges are the visual edges.
    DD_RIGHT_INSET = 12,

    -- SearchBar sits at LEFT+15 inside FilterBar, and FilterBar shares a left
    -- edge with the Battle.net bar's ControlsContainer, so reusing 15 lines the
    -- status dropdown up with the search box exactly (Blizzard ships it at 65).
    STATUS_X = 15,
}

-- Geometry only, split out from the skin pass: these frames inherit
-- UserScaledFrameTemplate, and TextSizeManager re-derives their size from the
-- baseHeight KeyValue whenever text scale changes, so a one-shot resize silently reverts. Checked every pass,
-- written only when it differs: a size write on every open re-runs Blizzard's
-- layout of the filter bar and the list under it.
function SP.SetHeightIfNeeded(fr, h)
    if not (fr and fr.SetHeight) then return end
    local cur = fr:GetHeight()
    if issecretvalue(cur) or math.abs((cur or 0) - h) > 0.01 then fr:SetHeight(h) end
end

function SP.LayoutFilterBar(cf)
    local fb = cf.FilterBar
    if not fb then return end

    SP.SetHeightIfNeeded(fb.SearchBar, SP.CONTROL_H)

    local dd = fb.SearchFilterDropdown
    if dd then
        SP.SetHeightIfNeeded(dd, SP.CONTROL_H)
        -- Blizzard anchors the label to TOP with no left point, which centers
        -- it regardless of its LEFT justification. Re-anchor to the left edge,
        -- once (Blizzard never anchors it again).
        local txt = dd.Text
        if txt and not GetFFD(dd).textLeft then
            GetFFD(dd).textLeft = true
            txt:ClearAllPoints()
            txt:SetPoint("LEFT", dd, "LEFT", SP.FILTER_PAD, 0)
            txt:SetJustifyH("LEFT")
        end
    end
end

-- Right-align the Battle.net bar's hamburger with the filter dropdown below
-- it. They live in different containers (content frame stretches to the
-- window's right edge, ControlsContainer only spans the 413px Battle.net bar),
-- so there is no shared inset: offset must be measured and RE-measured whenever the window width changes (side windows resize it).
-- Blizzard never anchors the button again (its OnShow only refreshes its
-- menu) and the offset depends on the window's width alone, so it is measured
-- again only for a width it was not measured at (a side window opened or
-- closed): an ordinary open reads and writes nothing here.
function SP.AlignMenuButton(f)
    local cc = f.BattleNetBar and f.BattleNetBar.ControlsContainer
    local btn = cc and cc.BattleNetMenuButton
    if not btn then return end

    local w = f:GetWidth()
    if not w or issecretvalue(w) or w == SP.alignedW then return end
    local ccRight, winRight = cc:GetRight(), f:GetRight()
    if not ccRight or not winRight then return end
    if issecretvalue(ccRight) or issecretvalue(winRight) then return end
    SP.alignedW = w

    -- Keep the vertical anchor on ControlsContainer (stays centered in the
    -- bar), shift only x: anchoring straight to the window would drag the button to the window's vertical center.
    local dx = (winRight - SP.DD_RIGHT_INSET) - ccRight
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", cc, "RIGHT", dx, 0)
end

function SP.SkinContentFrame(cf)
    if not cf or cf:IsForbidden() then return end

    -- Geometry runs every pass; the skinning below only once.
    SP.LayoutFilterBar(cf)

    local d = GetFFD(cf)
    if d.socialContent then return end
    d.socialContent = true

    -- Blizzard's perks-divider art brackets the list area: flatten it so the shell reads clean (content frame's OWN regions, not the ScrollBox's).
    if cf.TopDivider then cf.TopDivider:SetAlpha(0) end
    if cf.BottomDivider then cf.BottomDivider:SetAlpha(0) end

    local fb = cf.FilterBar
    if fb then
        if fb.SearchBar then WSkin.EditBox(fb.SearchBar) end
        if fb.SearchFilterDropdown then WSkin.Dropdown(fb.SearchFilterDropdown) end
    end

    if cf.ActionButton then
        WSkin.Button(cf.ActionButton)
        WSkin.WhiteButtonLabel(cf.ActionButton)
    end

    -- cf.ScrollBox / cf.ScrollBar / cf.LoadingSpinner: intentionally stock.
end

function SP.Apply()
    local f = _G.SocialUIFrame
    if not f then return end
    if WSkin.GetStyle("socialui") == "blizzard" then return end

    WSkin.Shell("socialui", f)
    WSkin.RemovePortrait(f)
    if f.NineSlice then WSkin.FadeNineSlice(f.NineSlice) end

    -- Window-level art.
    if f.TopFade then f.TopFade:SetAlpha(0) end
    if f.BottomFade then f.BottomFade:SetAlpha(0) end
    if f.TopTileStreaks then f.TopTileStreaks:SetAlpha(0) end
    if f.Bg then f.Bg:SetAlpha(0) end

    local title = (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
    if title then
        WSkin.Font(title)
        WSkin.White(title)
    end

    local cb = f.CloseButton
        or (f.TitleContainer and f.TitleContainer.CloseButton)
        or (f.GetName and _G[(f:GetName() or "") .. "CloseButton"])
    if cb then WSkin.CloseButton(cb) end

    -- Battle.net bar: flatten the plate art, skin status dropdown and the square menu button (icon KEPT, only thing identifying it).
    local bar = f.BattleNetBar
    if bar then
        if bar.Background then bar.Background:SetAlpha(0) end
        local cc = bar.ControlsContainer
        if cc then
            if cc.BattleNetBackground then cc.BattleNetBackground:SetAlpha(0) end

            local osd = cc.OnlineStatusDropdown
            if osd then
                WSkin.Dropdown(osd)
                -- Blizzard anchors this at LEFT+65. ControlsContainer shares a
                -- left edge with the content frame's FilterBar, so matching SearchBar's own LEFT inset lines the two up exactly.
                osd:ClearAllPoints()
                osd:SetPoint("LEFT", cc, "LEFT", SP.STATUS_X, 0)
            end

            local menuBtn = cc.BattleNetMenuButton
            if menuBtn then
                WSkin.Button(menuBtn, { "Icon" })
                menuBtn:SetSize(SP.MENU_BTN_SZ, SP.MENU_BTN_SZ)
                -- The glyph is useAtlasSize in XML, so it ignores the button
                -- and needs an explicit size to grow inside the smaller plate.
                if menuBtn.Icon then
                    menuBtn.Icon:SetSize(SP.MENU_ICON_SZ, SP.MENU_ICON_SZ)
                    -- Re-seat off the XML's bare CENTER. AdjustPointsOffset (the
                    -- mixin's press feedback) shifts whatever points are current, so it keeps working against this one.
                    menuBtn.Icon:ClearAllPoints()
                    menuBtn.Icon:SetPoint("CENTER", menuBtn, "CENTER", 0, SP.MENU_ICON_Y)
                    -- Strip the atlas's gold tint to match the chrome. One-shot
                    -- is enough: the mixin only nudges the icon's OFFSET on mouse down/up, never its color.
                    menuBtn.Icon:SetDesaturated(true)
                    menuBtn.Icon:SetVertexColor(1, 1, 1)
                end
            end

            local tag = cc.PersonalBattleTagDisplay
            if tag and tag.DisplayText then WSkin.White(tag.DisplayText) end
        end
    end

    local function SkinContentFrames()
        for _, key in ipairs(SP.CONTENT_KEYS) do
            SP.SkinContentFrame(f[key])
        end
        SP.AlignMenuButton(f)
    end
    SkinContentFrames()

    -- Content frames exist only for tabs the client supports, and the set can
    -- change when a social system is toggled server-side, so re-run on show
    -- (SkinContentFrame is idempotent per frame).
    WSkin.HookShow(f, function()
        SkinContentFrames()
        -- First open: window has not laid out yet, GetRight returns nil and alignment no-ops; re-run once it has.
        C_Timer.After(0, function() SP.AlignMenuButton(f) end)
    end)

    -- NO SetWidth/SetSize hooks here. SocialUIFrame is UIPanel-managed and
    -- resizes itself via SetUIPanelAttribute+UpdateUIPanelPositions when a side
    -- window opens; hooking its sizers puts our code inside the panel
    -- manager's own path, tainting it and killing ToggleUIPanel (the Friends
    -- keybind silently dies). Realigning on show is enough -- only a side window moves the right edge, and that reshows the frame anyway.
end

WSkin.RegisterWindow({
    key = "socialui",
    -- Gates the whole pack to clients that ship the Social UI: where the addon
    -- does not exist, IsAddOnLoaded is false and apply never runs.
    addons = { Blizzard_SocialUI = true },
    apply = SP.Apply,
})
