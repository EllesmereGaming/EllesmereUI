if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  Item Text (books, letters, and readable world objects)
-------------------------------------------------------------------------------
local _, ns = ...
local WSkin = ns.WSkin
if not WSkin then return end

local Theme = WSkin.Theme
local GetFFD = WSkin.GetFFD

local function SkinReaderPageButton(button, gamepad, label, glyph)
    if button:IsForbidden() or button:IsProtected() then return end
    WSkin.PageButton(button, glyph, 15)
    -- Native labels and art can sit outside the button's state textures.
    local d = GetFFD(button)
    local regions = { button:GetRegions() }
    for i = 1, #regions do
        local region = regions[i]
        if region and region ~= d.arrow and region ~= d.bg and region ~= d.hover and region.IsObjectType
           and (region:IsObjectType("FontString") or region:IsObjectType("Texture")) then
            region:SetAlpha(0)
        end
    end

    local previous = glyph == "<"
    button:ClearAllPoints()
    button:SetPoint(previous and "RIGHT" or "LEFT", label, previous and "LEFT" or "RIGHT", previous and -7 or 7, 0)
    button:SetSize(18, 18)
    button:SetHitRectInsets(-6, -6, -6, -6)
    local pp = EllesmereUI.PanelPP or EllesmereUI.PP
    WSkin.RegisterWindowBorder(button, pp.GetBorders(button))
    if gamepad then
        gamepad:ClearAllPoints()
        gamepad:SetPoint("CENTER", button)
    end
end

local function SkinReaderScrollBar(scroll)
    local bar = scroll.ScrollBar
    WSkin.ScrollBar(bar)

    -- The fade runs on a frame of ours: Blizzard's bar is never an Alpha
    -- animation's host, its alpha is written from the group's update.
    local driver = CreateFrame("Frame", nil, scroll)
    local fade = driver:CreateAnimationGroup()
    local timing = fade:CreateAnimation("Alpha")
    timing:SetFromAlpha(1)
    timing:SetToAlpha(1)
    timing:SetStartDelay(0.5)
    timing:SetDuration(0.2)
    fade:SetScript("OnUpdate", function() bar:SetAlpha(1 - timing:GetProgress()) end)
    fade:SetScript("OnFinished", function() bar:SetAlpha(0) end)

    local function UpdateVisibility(scrolling)
        fade:Stop()
        if WSkin.GetStyle("itemtext") == "off" or not scroll:IsVisible() or scroll:GetVerticalScrollRange() <= 0 then
            bar:SetAlpha(0)
        elseif scroll:IsMouseOver() or bar:IsMouseOver() or bar:IsThumbMouseDown() then
            bar:SetAlpha(1)
        elseif scrolling then
            bar:SetAlpha(1)
            fade:Play()
        else
            bar:SetAlpha(0)
        end
    end
    local function Refresh() UpdateVisibility(false) end
    scroll:SetMouseMotionEnabled(true)
    local track, thumb = bar.Track, bar:GetThumb()
    for _, region in pairs({ scroll, bar, track, thumb, bar.Back, bar.Forward }) do
        region:HookScript("OnEnter", Refresh)
        region:HookScript("OnLeave", Refresh)
    end
    thumb:HookScript("OnMouseUp", Refresh)
    scroll:HookScript("OnShow", Refresh)
    scroll:HookScript("OnHide", Refresh)
    scroll:HookScript("OnScrollRangeChanged", Refresh)
    scroll:HookScript("OnVerticalScroll", function() UpdateVisibility(true) end)
    Refresh()
    return Refresh
end

local function SetupReaderWheel(frame, scroll)
    local wheel = CreateFrame("Frame", nil, frame)
    wheel:SetAllPoints(frame)
    wheel:SetFrameLevel(math.max(frame:GetFrameLevel(), scroll:GetFrameLevel(), scroll.ScrollBar:GetFrameLevel()) + 1)
    wheel:EnableMouseWheel(true)
    wheel:SetMouseClickEnabled(false)
    wheel:SetMouseMotionEnabled(false)
    local waitingForPage = false
    wheel:SetScript("OnHide", function() waitingForPage = false end)

    local function CanTurnPage()
        return WSkin.GetStyle("itemtext") ~= "off"
            and frame:IsShown() and scroll:IsShown() and not ItemTextStatusBar:IsShown()
            and scroll:GetVerticalScrollRange() <= 0
    end

    local function RefreshWheel()
        wheel:SetShown(CanTurnPage() and (ItemTextGetPage() > 1 or ItemTextHasNextPage()) or false)
    end

    wheel:SetScript("OnMouseWheel", function(_, delta)
        if waitingForPage or InCombatLockdown() or not CanTurnPage() then return end
        if delta > 0 and ItemTextGetPage() > 1 then
            waitingForPage = true
            ItemTextFrame_PrevPageOnClick()
        elseif delta < 0 and ItemTextHasNextPage() then
            waitingForPage = true
            ItemTextFrame_NextPageOnClick()
        end
    end)

    frame:HookScript("OnEvent", function(_, event)
        if WSkin.GetStyle("itemtext") == "off" then return end
        if event == "ITEM_TEXT_READY" then
            waitingForPage = false
            RefreshWheel()
        elseif event == "ITEM_TEXT_BEGIN" or event == "ITEM_TEXT_TRANSLATION" or event == "ITEM_TEXT_CLOSED" then
            waitingForPage = false
            wheel:Hide()
        end
    end)
    scroll:HookScript("OnScrollRangeChanged", RefreshWheel)
    WSkin.OnStylesChanged(RefreshWheel)
    RefreshWheel()
end

local textTags = { "P", "H1", "H2", "H3" }
local function LayoutItemTextPage(frame, refreshScrollBar)
    local scroll, html = ItemTextScrollFrame, ItemTextPageText
    -- READY restores the material-specific anchors and dimensions on every page.
    local inset = frame.Inset
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 16, -16)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 16)
    local child = scroll:GetScrollChild()
    html:ClearAllPoints()
    html:SetPoint("TOPLEFT", child)
    local width = scroll:GetWidth()
    html:SetWidth(width)
    for _, tag in ipairs(textTags) do
        local _, size = html:GetFont(tag)
        local family = EllesmereUI.GetFontFamily(Theme.fontPath, size, Theme.fontFlag, Theme.fontShadow)
        if family then html:SetFontObject(tag, family)
        else html:SetFont(tag, Theme.fontPath, size, Theme.fontFlag) end
        html:SetTextColor(tag, 0.92, 0.92, 0.92)
    end
    html:SetSpacing("P", 3)
    local height = math.max(1, math.ceil(html:GetContentHeight()))
    html:SetHeight(height)
    child:SetSize(width, height + 4)
    scroll:UpdateScrollChildRect()
    scroll.ScrollBar:ScrollToBegin()
    refreshScrollBar()

    local page = math.max(1, ItemTextGetPage())
    ItemTextCurrentPage:SetFormattedText(PAGE_NUMBER, page)
    ItemTextCurrentPage:SetWidth(math.ceil(ItemTextCurrentPage:GetStringWidth()))
    ItemTextCurrentPage:Show()
    ItemTextPrevPageButton:SetEnabled(page > 1)
    ItemTextNextPageButton:SetEnabled(not not ItemTextHasNextPage())
    if not (GamepadItemTextPrevPageButton and GamepadItemTextPrevPageButton:IsShown()) then
        ItemTextPrevPageButton:Show()
        ItemTextNextPageButton:Show()
    end
end

local function Skin_ItemText()
    local f = ItemTextFrame
    if not f or f:IsForbidden() or f:IsProtected() or WSkin.GetStyle("itemtext") == "off" then return end
    local d = GetFFD(f)
    if d.itemTextLayout then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("ItemTextLayout", Skin_ItemText)
        return
    end

    WSkin.Shell("itemtext", f)
    WSkin.RemovePortrait(f)
    WSkin.FadeNineSlice(f.NineSlice)
    WSkin.Inset(f.Inset)
    local header = d.topBar
    header:SetHeight(50)
    f.Inset:ClearAllPoints()
    f.Inset:SetPoint("TOPLEFT", header, "BOTTOMLEFT")
    f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 24)

    local iconBox = CreateFrame("Frame", nil, f)
    iconBox:SetSize(32, 32)
    iconBox:SetPoint("LEFT", header, "LEFT", 12, 0)
    local icon = iconBox:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    -- ItemTextFrame.xml supplies this same book for items and world objects.
    icon:SetTexture("Interface\\Spellbook\\Spellbook-Icon")
    WSkin.SetIconCrop(icon, 0.08)
    WSkin.AddBorder(iconBox, nil, nil, nil, nil, "OVERLAY", 7)
    WSkin.RegisterWindowIconBorder(iconBox, (EllesmereUI.PanelPP or EllesmereUI.PP).GetBorders(iconBox), nil, nil, true)

    local title, close = f:GetTitleText(), f.CloseButton
    WSkin.FontFamily(title, 1, 1, 1, 12)
    WSkin.CenteredWindowHeader(f, header, title, { titleInset = 54, styledDivider = true })
    if close and not close:IsForbidden() and not close:IsProtected() then
        WSkin.CloseButton(close)
        close:ClearAllPoints()
        close:SetPoint("CENTER", header, "RIGHT", -16, 0)
    end

    local refreshScrollBar = SkinReaderScrollBar(ItemTextScrollFrame)
    ItemTextCurrentPage:ClearAllPoints()
    ItemTextCurrentPage:SetPoint("CENTER", f, "BOTTOM", 0, 20)
    ItemTextCurrentPage:SetWidth(0)
    WSkin.Font(ItemTextCurrentPage, 0.7, 0.7, 0.7, 11)
    SkinReaderPageButton(ItemTextPrevPageButton, GamepadItemTextPrevPageButton, ItemTextCurrentPage, "<")
    SkinReaderPageButton(ItemTextNextPageButton, GamepadItemTextNextPageButton, ItemTextCurrentPage, ">")

    f:HookScript("OnEvent", function(frame, event)
        if event == "ITEM_TEXT_READY" and WSkin.GetStyle("itemtext") ~= "off" and frame:IsShown() then
            LayoutItemTextPage(frame, refreshScrollBar)
        end
    end)
    d.itemTextLayout = true
    if f:IsShown() and ItemTextScrollFrame:IsShown() then LayoutItemTextPage(f, refreshScrollBar) end
    if EllesmereUI.IS_FOREVER then SetupReaderWheel(f, ItemTextScrollFrame) end
end

WSkin.RegisterWindow({ key = "itemtext", apply = Skin_ItemText })
