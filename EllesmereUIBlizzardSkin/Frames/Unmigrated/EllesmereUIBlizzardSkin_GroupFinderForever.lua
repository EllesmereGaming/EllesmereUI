if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  Looking For Group on WoW Forever
--
--  Forever's Looking For Group window is the vanilla LFGParentFrame (from the
--  load-on-demand Blizzard_GroupFinder_VanillaStyle), not retail's PVEFrame, so
--  the retail Group Finder skin never reaches it. This skins it under the same
--  card and key ("lfg", enable key reskinLFGMenu): the listing, group browser
--  and who list views, their controls, result rows, side tabs, comment box,
--  row checkboxes and the group-entry tooltip. Forever only.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local WSkin = ns.WSkin
if not (WSkin and WSkin.RegisterWindow and WSkin.Shell) then return end

local FFD, GetFFD = EllesmereUI.NewFrameData()

do
-- Chrome atlases covering the house shell: the metal frame and textured backdrops.
local LFG_FADE = {
    "ui-frame-metal", "ui-frame-portraitmetal", "toptilestreaks",
    "groupfinder-background", "groupfinder-stat-stonebg", "common-insideframe",
    "gamepad-uiframemetal", "groupfinder-button-cover",
}
local VIEWS = { "LFGBrowseFrame", "LFGListingFrame", "LFGWhoListFrame" }
-- Views whose plain grey BACKGROUND fill (no atlas) sits over the shell.
local FILL_VIEWS = { "LFGListingFrame", "LFGBrowseFrame", "LFGWhoListFrame",
    "LFGListingFrameCategoryView", "LFGListingFrameActivityView", "LFGListingFrameLockedView" }
-- Views that repaint the window when swapped in.
local SHOW_VIEWS = { "LFGListingFrame", "LFGBrowseFrame", "LFGWhoListFrame",
    "LFGListingFrameCategoryView", "LFGListingFrameActivityView" }
local BUTTONS = {
    "LFGBrowseFrameSendMessageButton", "LFGBrowseFrameGroupInviteButton",
    "LFGListingFrameBackButton", "LFGListingFramePostButton",
}
local DROPDOWNS = { "LFGBrowseFrameCategoryDropdown", "LFGBrowseFrameActivityDropdown" }
local SIDE_TABS = { "ListingTab", "BrowsingTab", "WhoListingTab" }
-- Border hugs the dark box; white hover over it.
local CHECK_OPTS = { borderInset = 4, hover = 0.18 }

-- FontStrings already given the house font (pooled lines are reused as is).
local fonted = setmetatable({}, { __mode = "k" })
-- family: a text that shows other players' writing (leader and member names,
-- comments, guild names) takes the house font as a font family, which draws the
-- scripts that font lacks.
local function FontOnce(fs, family)
    if fonted[fs] then return end
    fonted[fs] = true
    if family then WSkin.FontFamily(fs) else WSkin.Font(fs) end
end
-- The keys of the texts that show other players' writing, on the frame that holds
-- them: a result row's leader (Name), a who row's player, guild and its sortable
-- column (Variable, which can show the guild), the entry tooltip's leader and
-- member names (Name) and the group's comment (Comment).
local WRITING_KEYS = { "Name", "GuildName", "Variable", "Comment" }
local function ShowsWriting(fr, fs)
    for i = 1, #WRITING_KEYS do
        if fr[WRITING_KEYS[i]] == fs then return true end
    end
    return false
end

local function FadeLFGArt(fr, depth)
    if depth > 5 or not fr or fr:IsForbidden() then return end
    if depth > 0 and WSkin.IsForeignFrame(fr) then return end
    local regions = { fr:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        -- Result rows' class and role icons carry secret atlases in instances.
        local a = r.GetAtlas and EllesmereUI.PlainString(r:GetAtlas())
        if a then
            local la = a:lower()
            for _, w in ipairs(LFG_FADE) do
                if la:find(w, 1, true) then r:SetAlpha(0); break end
            end
            -- The gold ring behind a role glyph goes a neutral grey; the glyph stays.
            if la:find("roleicon", 1, true) and la:find("background", 1, true) then
                r:SetVertexColor(0.32, 0.32, 0.34)
            end
        end
    end
    local children = { fr:GetChildren() }
    for i = 1, #children do FadeLFGArt(children[i], depth + 1) end
end

-- House font on the window's text. Buttons and edit boxes keep Blizzard's font;
-- browse rows get theirs from SkinBrowseFrame.
local function ApplyFont(fr, depth)
    if depth > 9 or not fr or fr:IsForbidden() then return end
    if depth > 0 then
        if fr:IsObjectType("Button") or fr:IsObjectType("EditBox") then return end
        if WSkin.IsForeignFrame(fr) then return end
    end
    local regions = { fr:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r:GetObjectType() == "FontString" then FontOnce(r) end
    end
    local children = { fr:GetChildren() }
    for i = 1, #children do ApplyFont(children[i], depth + 1) end
end

-- One pooled browse frame, skinned once (a pooled frame keeps its template).
-- Collapse headers (Groups / Players) get a dark fill in place of the ornate bar
-- and a gold title; result rows lose the light list stripe. Both get white hover
-- and selection washes. Role, leader, class and newcomer glyphs stay stock.
local function SkinBrowseFrame(row)
    if not row or row:IsForbidden() then return end
    local d = GetFFD(row)
    if d.skinned then return end
    d.skinned = true
    local bg, hl, sel = row.ResultBG, row.Highlight, row.Selected
    if row.CategoryLabel then
        if bg then
            bg:SetAlpha(0)
            local fill = row:CreateTexture(nil, "BACKGROUND")
            fill:SetColorTexture(0.08, 0.08, 0.08, 0.92)
            fill:SetAllPoints(bg)
        end
        if hl then hl:SetColorTexture(1, 1, 1, 0.05) end
        WSkin.Font(row.CategoryLabel, 0.95, 0.78, 0.32)
        return
    end
    local a = bg and bg.GetAtlas and bg:GetAtlas()
    if a and a:lower():find("button-list-", 1, true) then bg:SetAlpha(0) end
    if hl then hl:SetColorTexture(1, 1, 1, 0.1) end
    if sel then sel:SetColorTexture(1, 1, 1, 0.15) end
    local regions = { row:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r:GetObjectType() == "FontString" then FontOnce(r, ShowsWriting(row, r)) end
    end
end

-- A pooled who list row: house font, once.
local function SkinWhoRow(row)
    if not row or row:IsForbidden() then return end
    local d = GetFFD(row)
    if d.skinned then return end
    d.skinned = true
    local regions = { row:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r:GetObjectType() == "FontString" then FontOnce(r, ShowsWriting(row, r)) end
    end
end

-- Blizzard anchors the browse ScrollBox about 24px below the list's bottom
-- divider, so the last partial row overhangs the footer. The raised offset is
-- measured once the list is laid out; the point's other values stay Blizzard's,
-- whose x differs with and without the scroll bar.
local function ClampBrowseBottom(sb)
    local sd = GetFFD(sb)
    local raise
    if not sd.clampY then
        local bf = _G.LFGBrowseFrame
        if not bf then return end
        local line
        local regions = { bf:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            local a = r.GetAtlas and r:GetAtlas()
            if a and a:lower():find("scrollline", 1, true)
               and (not line or (r:GetTop() or 0) < (line:GetTop() or 0)) then line = r end
        end
        local target = line and line:GetTop()
        local cur = sb:GetBottom()
        if not (target and cur and (target - cur) > 1) then return end
        raise = target - cur
    end
    for i = 1, sb:GetNumPoints() do
        local p, rel, rp, x, y = sb:GetPoint(i)
        if p and p:find("BOTTOM", 1, true) and y then
            sd.clampY = sd.clampY or (y + raise)
            sd.clamping = true
            sb:SetPoint(p, rel, rp, x, sd.clampY)
            sd.clamping = false
            break
        end
    end
end

-- The group-entry tooltip is its own frame, not a GameTooltip, so the tooltip
-- skin never reaches it: same look on every show, plus the house font.
local function FontTip(fr, depth)
    if depth > 4 or not fr then return end
    if depth > 0 and WSkin.IsForeignFrame(fr) then return end
    local regions = { fr:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r:GetObjectType() == "FontString" then FontOnce(r, ShowsWriting(fr, r)) end
    end
    local children = { fr:GetChildren() }
    for i = 1, #children do FontTip(children[i], depth + 1) end
end
local function SkinLFGTooltip(t)
    if t:IsForbidden() or (EllesmereUIDB and EllesmereUIDB.customTooltips == false) then return end
    EllesmereUI._skinBlizzardTooltipFrame(t)
    FontTip(t, 0)
end

-- The List Self restyle (retail checks, the expand squares, the padded comment
-- box) goes with the Group Finder's own list: only while it is loaded and on.
-- Turning it on or off reloads, so reading it once per skin pass is enough.
-- The module's own switch: its namespace exists only while it is loaded.
local function GroupFinderOn()
    local gf = EllesmereUI._ModuleNS.EllesmereUIGroupFinder
    return gf and gf.Enabled and gf.Enabled() or false
end

-- A dungeon row's check as retail's: a 14x14 bordered box on the left, the
-- accent filling it when ticked (half strength when only some of a group is),
-- a soft wash on hover or ticked. Blizzard's art stays, clear; state is read
-- through hooks, never written.
local function RetailCheck(cb)
    local d = GetFFD(cb)
    if d.skinned then return end
    d.skinned = true
    local function Clear()
        for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture",
                             "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
            local t = cb[g] and cb[g](cb)
            if t and t.SetAlpha then t:SetAlpha(0) end
        end
    end
    Clear()
    local box = CreateFrame("Frame", nil, cb)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", cb, "LEFT", 4, 0)
    box:SetFrameLevel(cb:GetFrameLevel() + 1)
    box:EnableMouse(false)
    local fill = box:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetColorTexture(0.02, 0.02, 0.02, 1)
    WSkin.AddBorder(box, 0.25, 0.25, 0.25, 1)
    local tick = box:CreateTexture(nil, "OVERLAY")
    tick:SetPoint("TOPLEFT", 3, -3)
    tick:SetPoint("BOTTOMRIGHT", -3, 3)
    WSkin.AccentTick(tick)
    local wash = box:CreateTexture(nil, "ARTWORK")
    wash:SetAllPoints()
    wash:SetColorTexture(1, 1, 1, 0.1)
    wash:Hide()
    local hovering, partial = false, false
    local function Paint()
        local on = cb:GetChecked() and true or false
        tick:SetShown(on)
        tick:SetAlpha(partial and 0.5 or 1)
        wash:SetShown(hovering or on)
        box:SetAlpha(cb:IsEnabled() and 1 or 0.5)
    end
    local function Hover(on) hovering = on; Paint() end
    cb:HookScript("OnEnter", function() Hover(true) end)
    cb:HookScript("OnLeave", function() Hover(false) end)
    -- the row's name lights the box through blizzard's lock
    hooksecurefunc(cb, "LockHighlight", function() Hover(true) end)
    hooksecurefunc(cb, "UnlockHighlight", function() Hover(false) end)
    -- PostClick: blizzard SetScripts OnClick on every row setup, which drops a hook there
    cb:HookScript("PostClick", Paint)
    cb:HookScript("OnEnable", Paint)
    cb:HookScript("OnDisable", Paint)
    hooksecurefunc(cb, "SetChecked", Paint)
    -- blizzard swaps in its part-ticked art for a part-picked group
    hooksecurefunc(cb, "SetCheckedTexture", function(_, tex)
        partial = type(tex) == "string" and tex:find("MultiCheck", 1, true) ~= nil
        Clear()
        Paint()
    end)
    hooksecurefunc(cb, "SetDisabledCheckedTexture", Clear)
    -- The row's first setup ran before this: the art it picked stands already
    -- (GetTexture answers a path or its file id).
    local ct = cb:GetCheckedTexture()
    local file = ct and ct:GetTexture()
    partial = file ~= nil and (file == GetFileIDFromPath("Interface\\Buttons\\UI-MultiCheck-Up")
        or type(file) == "string" and file:find("MultiCheck", 1, true) ~= nil)
    Paint()
end

-- Checkboxes in the List Self view (roles, Show All Level Ranges, dungeon rows).
local function SkinChecksIn(fr, depth)
    if depth > 6 or not fr or fr:IsForbidden() then return end
    if depth > 0 and WSkin.IsForeignFrame(fr) then return end
    if fr:IsObjectType("CheckButton") then
        local row = fr:GetParent()
        if row and row.NameButton and row.CheckButton == fr and GroupFinderOn() then RetailCheck(fr)
        else WSkin.Checkbox(fr, CHECK_OPTS) end
    end
    local children = { fr:GetChildren() }
    for i = 1, #children do SkinChecksIn(children[i], depth + 1) end
end
-- A pooled dungeon row, once (a pooled frame keeps its template).
-- A dungeon group's expand/collapse as a skinned square with a +/- of ours.
-- Blizzard's button stays the clicker, its art clear; which sign shows is read
-- from the texture blizzard sets.
local function SkinExpand(btn)
    local d = GetFFD(btn)
    if d.skinned then return end
    d.skinned = true
    local box = CreateFrame("Button", nil, btn)
    box:SetSize(14, 14)
    box:SetPoint("LEFT", btn, "LEFT", 4, 0)
    box:SetFrameLevel(btn:GetFrameLevel() + 1)
    box:EnableMouse(false)
    box:SetText(" ")
    WSkin.Button(box)
    local top = CreateFrame("Frame", nil, box)
    top:SetAllPoints()
    top:SetFrameLevel(box:GetFrameLevel() + 3)
    top:EnableMouse(false)
    local px = (EllesmereUI.PP and EllesmereUI.PP.mult) or 1
    local bar = top:CreateTexture(nil, "OVERLAY")
    bar:SetSize(8, 2 * px)
    bar:SetPoint("CENTER")
    local stem = top:CreateTexture(nil, "OVERLAY")
    stem:SetSize(2 * px, 8)
    stem:SetPoint("CENTER")
    local hover, collapsed = false, false
    local function Paint()
        local a = hover and 1 or 0.8
        bar:SetColorTexture(1, 1, 1, a)
        stem:SetColorTexture(1, 1, 1, a)
        stem:SetShown(collapsed)
        if hover then box:LockHighlight() else box:UnlockHighlight() end
    end
    local function Clear()
        for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
            local t = btn[g] and btn[g](btn)
            if t and t.SetAlpha then t:SetAlpha(0) end
        end
    end
    hooksecurefunc(btn, "SetNormalTexture", function(_, tex)
        if type(tex) == "string" then collapsed = tex:lower():find("plus", 1, true) ~= nil end
        Clear()
        Paint()
    end)
    btn:HookScript("OnEnter", function() hover = true; Paint() end)
    btn:HookScript("OnLeave", function() hover = false; Paint() end)
    local nt = btn:GetNormalTexture()
    local file = nt and nt.GetTexture and nt:GetTexture()
    collapsed = type(file) == "string" and file:lower():find("plus", 1, true) ~= nil
    Clear()
    Paint()
end

local function SkinActivityRow(row)
    local d = GetFFD(row)
    if d.checksSkinned then return end
    d.checksSkinned = true
    SkinChecksIn(row, 0)
    if row.ExpandOrCollapseButton and GroupFinderOn() then SkinExpand(row.ExpandOrCollapseButton) end
end

-- 1px border hugging a tile's content (its Icon, else its largest visible art).
local function BorderContent(btn)
    local d = GetFFD(btn)
    if d.contentBorder then return end
    local anchor = btn.Icon
    if not anchor then
        local best, bestArea
        local regions = { btn:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            if r:GetObjectType() == "Texture" and r:IsShown() and (r:GetAlpha() or 0) > 0.1 then
                local atl = r.GetAtlas and r:GetAtlas()
                if not (atl and atl:lower():find("background", 1, true)) then
                    local area = (r:GetWidth() or 0) * (r:GetHeight() or 0)
                    if area > 0 and (not bestArea or area > bestArea) then best, bestArea = r, area end
                end
            end
        end
        anchor = best
    end
    anchor = anchor or btn
    local host = CreateFrame("Frame", nil, btn)
    host:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, 0)
    host:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
    WSkin.AddBorder(host)
    d.contentBorder = host
end
-- Category tiles (the wide buttons only).
local function BorderTiles(fr, depth)
    if depth > 5 or not fr or fr:IsForbidden() then return end
    if depth > 0 and WSkin.IsForeignFrame(fr) then return end
    if fr:GetObjectType() == "Button" and (fr:GetWidth() or 0) >= 100 then BorderContent(fr) end
    local children = { fr:GetChildren() }
    for i = 1, #children do BorderTiles(children[i], depth + 1) end
end

local function Skin_LFGVanilla()
    local f = _G.LFGParentFrame
    if not f then return end
    WSkin.Shell("lfg", f)
    WSkin.RemovePortrait(f)
    -- The big animated eye in the portrait slot is a button of its own (no
    -- portrait key) that Blizzard shows on every open: gone by alpha, with
    -- the mouse off so the invisible 64 px HIGH-strata button catches no
    -- clicks over the window's corner.
    local eye = _G.LFGParentFramePortrait
    if eye then
        eye:SetAlpha(0)
        eye:EnableMouse(false)
    end
    WSkin.CommonChrome(f, "LFGParentFrame")
    FadeLFGArt(f, 0)
    -- The List Self role header's art runs a few pixels past the divider
    -- line at the inset's top; a mask ends it on the line, so the header and
    -- the body meet there (the art keeps its size and coordinates).
    local lf = _G.LFGListingFrame
    local roles, inset = lf and lf.RolesSection, lf and lf.Inset
    if roles and inset and not GetFFD(roles).mask then
        local regions = { roles:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            local a = r.GetAtlas and r:GetAtlas()
            if a and a:lower() == "groupfinder-roles-background" then
                local mask = roles:CreateMaskTexture()
                mask:SetTexture("Interface\\Buttons\\WHITE8X8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetPoint("TOPLEFT", r, "TOPLEFT")
                mask:SetPoint("RIGHT", r, "RIGHT")
                mask:SetPoint("BOTTOM", inset, "TOP")
                r:AddMaskTexture(mask)
                GetFFD(roles).mask = mask
                break
            end
        end
    end
    for _, vn in ipairs(FILL_VIEWS) do
        local v = _G[vn]
        if v then
            local regions = { v:GetRegions() }
            for i = 1, #regions do
                local r = regions[i]
                if r:GetObjectType() == "Texture" and not r:GetAtlas()
                   and r:GetDrawLayer() == "BACKGROUND" then
                    r:SetAlpha(0)
                end
            end
        end
    end
    local title = (f.TitleContainer and f.TitleContainer.TitleText) or _G.LFGParentFrameTitleText
    if title then WSkin.Font(title); WSkin.White(title) end

    for _, n in ipairs(DROPDOWNS) do
        local dd = _G[n]
        if dd then WSkin.Dropdown(dd) end
    end
    -- The listing's Playstyle pick (a group needs one to post) and its Voice
    -- Chat pick.
    local av = _G.LFGListingFrameActivityView
    if av and av.PlayStyleDropdown then WSkin.Dropdown(av.PlayStyleDropdown) end
    if av and av.VoiceChatDropdown then WSkin.Dropdown(av.VoiceChatDropdown) end
    for _, n in ipairs(BUTTONS) do
        local b = _G[n]
        -- list self greys while blizzard has it off (no category or activity picked yet)
        if b then
            WSkin.Button(b)
            if n == "LFGListingFramePostButton" then WSkin.StateButtonLabel(b) else WSkin.WhiteButtonLabel(b) end
        end
    end
    -- The browser's refresh button: the house glyph, as on retail.
    WSkin.RefreshGlyph(_G.LFGBrowseFrameRefreshButton)
    -- Its options cog (Show All Level Ranges) stays a bare cog, white like the
    -- refresh glyph; Blizzard's own hover still lifts it from 0.8 to full.
    local cog = _G.LFGBrowseFrameOptionsButton
    if cog and cog.Icon then
        cog.Icon:SetDesaturated(true)
        cog.Icon:SetVertexColor(1, 1, 1)
    end
    local who = _G.LFGWhoListFrame
    if who and who.EditBox then WSkin.EditBox(who.EditBox) end
    local wsb = who and who.ScrollBox
    if wsb and wsb.ForEachFrame then
        wsb:ForEachFrame(SkinWhoRow)
        local wd = GetFFD(wsb)
        if not wd.hooked then
            wd.hooked = true
            hooksecurefunc(wsb, "Update", function() wsb:ForEachFrame(SkinWhoRow) end)
        end
    end
    if _G.LFGBrowseFrameScrollBar then WSkin.ScrollBar(_G.LFGBrowseFrameScrollBar) end
    for _, vn in ipairs(VIEWS) do
        local v = _G[vn]
        if v then WSkin.ControlsIn(v) end
    end

    -- Side view tabs.
    for _, tn in ipairs(SIDE_TABS) do WSkin.SideTab(f[tn]) end

    -- "More details" comment box: its border is loose BACKGROUND textures on the
    -- ScrollFrame wrapper, so the wrapper gets the dark fill and border; the inner
    -- EditBox stays stock. With the Group Finder on, a black box of ours a little
    -- outside it instead (the text padded off the edges, as the list's search boxes).
    local cmt = _G.LFGListingComment
    if cmt then
        local cd = GetFFD(cmt)
        local regions = { cmt:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            if r ~= cd.commentFill and r:GetObjectType() == "Texture"
               and r:GetDrawLayer() == "BACKGROUND" then
                r:SetAlpha(0)
            end
        end
        if not cd.commentFill and not GroupFinderOn() then
            cd.commentFill = cmt:CreateTexture(nil, "BACKGROUND", nil, -8)
            cd.commentFill:SetColorTexture(0.08, 0.08, 0.08, 0.92)
            cd.commentFill:SetAllPoints(cmt)
            WSkin.AddBorder(cmt)
        end
        if not cd.commentFill then
            local PAD_X, PAD_Y = 6, 5
            local box = CreateFrame("Frame", nil, cmt:GetParent())
            box:SetPoint("TOPLEFT", cmt, "TOPLEFT", -PAD_X, PAD_Y)
            box:SetPoint("BOTTOMRIGHT", cmt, "BOTTOMRIGHT", PAD_X, -PAD_Y)
            box:SetFrameLevel(math.max(0, cmt:GetFrameLevel() - 1))
            box:EnableMouse(false)
            cd.commentFill = box:CreateTexture(nil, "BACKGROUND", nil, -8)
            cd.commentFill:SetColorTexture(0.02, 0.02, 0.02, 1)  -- the search boxes' black
            cd.commentFill:SetAllPoints(box)
            WSkin.AddBorder(box)
            -- the box goes where the comment goes (blizzard hides it for some views)
            box:SetShown(cmt:IsShown())
            cmt:HookScript("OnShow", function() box:Show() end)
            cmt:HookScript("OnHide", function() box:Hide() end)
        end
    end

    if _G.LFGListingFrame then SkinChecksIn(_G.LFGListingFrame, 0) end
    local asb = _G.LFGListingFrameActivityViewScrollBox
    if asb and asb.ForEachFrame then
        local ad = GetFFD(asb)
        if not ad.hooked then
            ad.hooked = true
            hooksecurefunc(asb, "Update", function() asb:ForEachFrame(SkinActivityRow) end)
        end
    end
    if _G.LFGListingFrameCategoryView then BorderTiles(_G.LFGListingFrameCategoryView, 0) end
    ApplyFont(f, 0)

    local sb = _G.LFGBrowseFrameScrollBox
    if sb and sb.ForEachFrame then
        -- Clip so the last partial row cannot bleed into the footer.
        sb:SetClipsChildren(true)
        ClampBrowseBottom(sb)
        sb:ForEachFrame(SkinBrowseFrame)
        local sd = GetFFD(sb)
        if not sd.hooked then
            sd.hooked = true
            hooksecurefunc(sb, "Update", function()
                if not sd.clampY then ClampBrowseBottom(sb) end
                sb:ForEachFrame(SkinBrowseFrame)
            end)
            -- Blizzard re-anchors the list whenever its scroll bar shows or hides.
            hooksecurefunc(sb, "SetPoint", function()
                if sd.clampY and not sd.clamping then ClampBrowseBottom(sb) end
            end)
        end
    end

    local tip = _G.LFGBrowseSearchEntryTooltip
    if tip then
        local td = GetFFD(tip)
        if not td.hooked then
            td.hooked = true
            tip:HookScript("OnShow", SkinLFGTooltip)
        end
        if tip:IsShown() then SkinLFGTooltip(tip) end
    end

    -- Repaint (debounced) on the window's show and on each view swap.
    local d = GetFFD(f)
    if not d.hooked then
        d.hooked = true
        local repaint = WSkin.Debounce(function()
            if f:IsVisible() then Skin_LFGVanilla() end
        end)
        WSkin.HookShow(f, repaint)
        for _, vn in ipairs(SHOW_VIEWS) do
            local v = _G[vn]
            if v then WSkin.HookShow(v, repaint) end
        end
    end
end

WSkin.RegisterWindow({
    key = "lfg",
    apply = Skin_LFGVanilla,
    addons = { Blizzard_GroupFinder_VanillaStyle = true },
})
end
