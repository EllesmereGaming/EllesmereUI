if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_BlizzardSkin_Dialogs.lua
--
--  Quick Keybind frame, premade group invite, LFG application dialog and
--  the game menu.
--  Reads EUI_BlizzardSkin_Core.lua through ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EUI_BlizzardSkin_Core.lua or an earlier EUI_BlizzardSkin_*.lua file
-- failed to load.
if not I or I.last ~= "TooltipSkin" then return end

local GetFFD = I.GetFFD

-------------------------------------------------------------------------------
--  Quick Keybind Frame: dark reskin matching the queue popup style.
-------------------------------------------------------------------------------
do
    local _qkbSkinned = false
    local function SkinQuickKeybindFrame()
        if _qkbSkinned then return end
        local qkb = QuickKeybindFrame
        if not qkb then return end
        _qkbSkinned = true

        local RS = EllesmereUI.RESKIN
        local _PP = EllesmereUI and EllesmereUI.PP

        if qkb.NineSlice then qkb.NineSlice:SetAlpha(0) end
        if qkb.BG then qkb.BG:SetAlpha(0) end
        if qkb.Border then qkb.Border:SetAlpha(0) end
        if qkb.Bg then qkb.Bg:SetAlpha(0) end
        local regions = { qkb:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                r:SetAlpha(0)
            end
        end

        local bgFrame = CreateFrame("Frame", nil, qkb)
        bgFrame:SetAllPoints(qkb)
        bgFrame:SetFrameLevel(math.max(1, qkb:GetFrameLevel() - 1))
        local bg = bgFrame:CreateTexture(nil, "ARTWORK")
        bg:SetAllPoints()
        bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
        GetFFD(bg).owned = true
        if _PP and _PP.CreateBorder then
            _PP.CreateBorder(bgFrame, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
        end

        -- The header is a Frame with sub-textures: strip art, raise level.
        if qkb.Header then
            qkb.Header:SetFrameLevel(qkb:GetFrameLevel() + 2)
            if qkb.Header.LeftBG then qkb.Header.LeftBG:SetAlpha(0) end
            if qkb.Header.CenterBG then qkb.Header.CenterBG:SetAlpha(0) end
            if qkb.Header.RightBG then qkb.Header.RightBG:SetAlpha(0) end
        end
        -- Raise the instruction/output text above our bg.
        if qkb.InstructionText then
            qkb.InstructionText:SetDrawLayer("OVERLAY", 6)
        end
        if qkb.OutputText then
            qkb.OutputText:SetDrawLayer("OVERLAY", 6)
        end
        if qkb.CancelDescriptionText then
            qkb.CancelDescriptionText:SetDrawLayer("OVERLAY", 6)
        end

        local btnNames = { "OkayButton", "CancelButton", "DefaultsButton" }
        -- Native mode leaves button text un-recolored.
        local er,eg,eb=EllesmereUI._getPopupMenuButtonTextColor(); local EG={r=er,g=eg,b=eb}
        local useAccent = (EllesmereUI._getPopupMenuElementMode() ~= "native") and EG
        for _, name in ipairs(btnNames) do
            local btn = qkb[name]
            if btn and not GetFFD(btn).skinned then
                GetFFD(btn).skinned = true
                local regions2 = { btn:GetRegions() }
                for j = 1, #regions2 do
                    local r = regions2[j]
                    if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned and r ~= btn:GetFontString() then
                        r:SetAlpha(0)
                    end
                end
                if btn.Left then btn.Left:SetAlpha(0) end
                if btn.Middle then btn.Middle:SetAlpha(0) end
                if btn.Right then btn.Right:SetAlpha(0) end
                -- C++ swaps these on press, so re-suppress via a SetAlpha hook.
                for _, texKey in ipairs({ "Left", "Middle", "Right" }) do
                    local tex = btn[texKey]
                    if tex and tex.SetAlpha then
                        hooksecurefunc(tex, "SetAlpha", function(self, a)
                            if a > 0 then self:SetAlpha(0) end
                        end)
                    end
                end
                local btnBg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
                btnBg:SetAllPoints()
                btnBg:SetColorTexture(0.1, 0.1, 0.1, 0.8)
                GetFFD(btnBg).owned = true
                if _PP and _PP.CreateBorder then
                    if useAccent then
                        _PP.CreateBorder(btn, EG.r, EG.g, EG.b, 0.5, 1, "OVERLAY", 7)
                    else
                        _PP.CreateBorder(btn, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
                    end
                end
                -- Accent the text; Blizzard's hover turns it white.
                local fs = btn:GetFontString()
                if fs and useAccent then
                    fs:SetTextColor(EG.r, EG.g, EG.b, 1)
                end
            end
        end

        -- UseCharacterBindingsButton is a CheckButton: left functional, only its label is raised for legibility.
        if qkb.UseCharacterBindingsButton and qkb.UseCharacterBindingsButton.SetCheckedTexture then
            local cbText = qkb.UseCharacterBindingsButton.Text or qkb.UseCharacterBindingsButton.text
            if cbText then
                cbText:SetDrawLayer("OVERLAY", 6)
            end
        end
    end

    -- Blizzard_QuickKeybind is LoadOnDemand, so the frame may not exist at login: try after login, with ADDON_LOADED as the late-load fallback.
    local _qkbHooked = false
    local function TryHookQKB()
        if _qkbHooked then return end
        if not EllesmereUIDB then return end
        if EllesmereUIDB.reskinQueuePopup == false then return end
        local qkb = QuickKeybindFrame
        if qkb then
            _qkbHooked = true
            qkb:HookScript("OnShow", SkinQuickKeybindFrame)
        end
    end
    local qkbSkinFrame = CreateFrame("Frame")
    qkbSkinFrame:RegisterEvent("PLAYER_LOGIN")
    qkbSkinFrame:RegisterEvent("ADDON_LOADED")
    qkbSkinFrame:SetScript("OnEvent", function(self, event, arg1)
        if event == "PLAYER_LOGIN" then
            self:UnregisterEvent("PLAYER_LOGIN")
            C_Timer.After(2, TryHookQKB)
        elseif event == "ADDON_LOADED" and arg1 == "Blizzard_QuickKeybind" then
            self:UnregisterEvent("ADDON_LOADED")
            C_Timer.After(0, TryHookQKB)
        end
    end)
end

-------------------------------------------------------------------------------
--  Premade Group Invite Popup: same dark skin as the LFG queue popup.
--  LFGListInviteDialog appears when a group leader accepts your application.
-------------------------------------------------------------------------------
do
    local function SkinPremadeInvite()
        local dialog = _G.LFGListInviteDialog
        if not dialog then return end
        if not EllesmereUIDB or not EllesmereUIDB.reskinQueuePopup then return end
        if GetFFD(dialog).skinned then return end
        GetFFD(dialog).skinned = true

        local RS = EllesmereUI.RESKIN
        local _PP = EllesmereUI and EllesmereUI.PP

        -- Border/decoration only; role icon and content are preserved.
        if dialog.Bg then dialog.Bg:SetAlpha(0) end
        if dialog.BG then dialog.BG:SetAlpha(0) end
        if dialog.NineSlice then dialog.NineSlice:SetAlpha(0) end
        if dialog.Border then dialog.Border:SetAlpha(0) end

        local bg = dialog:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
        GetFFD(bg).owned = true
        if _PP and _PP.CreateBorder then
            _PP.CreateBorder(dialog, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
        end

        local function _accentOn()
            -- Native mode leaves text/border un-accented.
            return EllesmereUI._getPopupMenuElementMode() ~= "native"
        end
        for _, btnName in ipairs({ "AcceptButton", "DeclineButton", "AcknowledgeButton" }) do
            local btn = dialog[btnName]
            if btn then
                -- Re-stripped every show; Blizzard re-applies the art.
                local regions = { btn:GetRegions() }
                for j = 1, #regions do
                    local r = regions[j]
                    if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned and r ~= btn:GetFontString() then
                        r:SetAlpha(0)
                    end
                end
                if btn.Left then btn.Left:SetAlpha(0) end
                if btn.Middle then btn.Middle:SetAlpha(0) end
                if btn.Right then btn.Right:SetAlpha(0) end
                if not GetFFD(btn).skinned then
                    GetFFD(btn).skinned = true
                    for _, texKey in ipairs({ "Left", "Middle", "Right" }) do
                        local tex = btn[texKey]
                        if tex and tex.SetAlpha then
                            hooksecurefunc(tex, "SetAlpha", function(self, a)
                                if a > 0 then self:SetAlpha(0) end
                            end)
                        end
                    end
                    local er,eg,eb=EllesmereUI._getPopupMenuButtonTextColor(); local EG={r=er,g=eg,b=eb}
                    local useAccent = _accentOn() and EG
                    local btnBg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
                    btnBg:SetAllPoints()
                    btnBg:SetColorTexture(0.1, 0.1, 0.1, 0.8)
                    GetFFD(btnBg).owned = true
                    if _PP and _PP.CreateBorder then
                        if useAccent then
                            _PP.CreateBorder(btn, EG.r, EG.g, EG.b, 0.5, 1, "OVERLAY", 7)
                        else
                            _PP.CreateBorder(btn, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
                        end
                    end
                end
                -- Text accent re-applied every show.
                local er,eg,eb=EllesmereUI._getPopupMenuButtonTextColor(); local EG={r=er,g=eg,b=eb}
                local useAccent = _accentOn() and EG
                local fs = btn:GetFontString()
                if fs and useAccent then
                    fs:SetTextColor(EG.r, EG.g, EG.b, 1)
                end
            end
        end
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_LOADED")
    f:SetScript("OnEvent", function(self, _, addon)
        if _G.LFGListInviteDialog then
            self:UnregisterAllEvents()
            _G.LFGListInviteDialog:HookScript("OnShow", SkinPremadeInvite)
        end
    end)
end

-------------------------------------------------------------------------------
--  LFG Application Dialog (Sign Up popup): same dark skin.
-------------------------------------------------------------------------------
do
    local function SkinApplicationDialog()
        local dialog = _G.LFGListApplicationDialog
        if not dialog then return end
        if EllesmereUIDB and EllesmereUIDB.reskinQueuePopup == false then return end
        local d = GetFFD(dialog)
        if d.skinned then
            EllesmereUI._paintPopupMenuBackground(d.bg)
            return
        end
        d.skinned = true

        local RS = EllesmereUI.RESKIN
        local _PP = EllesmereUI and EllesmereUI.PP

        -- Border/decoration only; content is preserved.
        if dialog.Bg then dialog.Bg:SetAlpha(0) end
        if dialog.BG then dialog.BG:SetAlpha(0) end
        if dialog.NineSlice then dialog.NineSlice:SetAlpha(0) end
        if dialog.Border then dialog.Border:SetAlpha(0) end

        local bg = dialog:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        EllesmereUI._paintPopupMenuBackground(bg)
        d.bg = bg
        GetFFD(bg).owned = true
        if _PP and _PP.CreateBorder then
            _PP.CreateBorder(dialog, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
        end

        local desc = _G.LFGListApplicationDialogDescription
        if desc then
            local regions = { desc:GetRegions() }
            for i = 1, #regions do
                local r = regions[i]
                if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                    r:SetAlpha(0)
                end
            end
            if desc.NineSlice then desc.NineSlice:SetAlpha(0) end
            local descBg = desc:CreateTexture(nil, "BACKGROUND")
            descBg:SetAllPoints()
            descBg:SetColorTexture(0.06, 0.06, 0.06, 0.8)
            GetFFD(descBg).owned = true
            if _PP and _PP.CreateBorder then
                _PP.CreateBorder(desc, 1, 1, 1, 0.08, 1, "OVERLAY", 7)
            end
        end

        local function _accentOn()
            -- Native mode leaves text/border un-accented.
            return EllesmereUI._getPopupMenuElementMode() ~= "native"
        end
        for _, btnName in ipairs({ "SignUpButton", "CancelButton" }) do
            local btn = dialog[btnName]
            if btn and not GetFFD(btn).skinned then
                GetFFD(btn).skinned = true
                local regions = { btn:GetRegions() }
                for j = 1, #regions do
                    local r = regions[j]
                    if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned and r ~= btn:GetFontString() then
                        r:SetAlpha(0)
                    end
                end
                if btn.Left then btn.Left:SetAlpha(0) end
                if btn.Middle then btn.Middle:SetAlpha(0) end
                if btn.Right then btn.Right:SetAlpha(0) end
                for _, texKey in ipairs({ "Left", "Middle", "Right" }) do
                    local tex = btn[texKey]
                    if tex and tex.SetAlpha then
                        hooksecurefunc(tex, "SetAlpha", function(self, a)
                            if a > 0 then self:SetAlpha(0) end
                        end)
                    end
                end
                local er,eg,eb=EllesmereUI._getPopupMenuButtonTextColor(); local EG={r=er,g=eg,b=eb}
                local useAccent = _accentOn() and EG
                local btnBg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
                btnBg:SetAllPoints()
                btnBg:SetColorTexture(0.1, 0.1, 0.1, 0.8)
                GetFFD(btnBg).owned = true
                if _PP and _PP.CreateBorder then
                    if useAccent then
                        _PP.CreateBorder(btn, EG.r, EG.g, EG.b, 0.5, 1, "OVERLAY", 7)
                    else
                        _PP.CreateBorder(btn, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
                    end
                end
                local fs = btn:GetFontString()
                if fs and useAccent then
                    fs:SetTextColor(EG.r, EG.g, EG.b, 1)
                end
            end
        end
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_LOADED")
    f:SetScript("OnEvent", function(self, _, addon)
        if _G.LFGListApplicationDialog then
            self:UnregisterAllEvents()
            _G.LFGListApplicationDialog:HookScript("OnShow", SkinApplicationDialog)
        end
    end)
end

-------------------------------------------------------------------------------
--  Return to Graveyard button (GhostFrame, shown to ghosts, both clients):
--  dressed like the static popups it shows beside, from their border, Corner
--  Radius and Popup Background settings. Opt-in (reskinGhostFrame == true); off,
--  one login frame that drops itself. As the popups, it reads them on every show.
-------------------------------------------------------------------------------
do
    local ghostTex = {}

    local function DressGhostFrame()
        EllesmereUI._paintPopupMenuBackground(ghostTex[1])
        EllesmereUI._applyBlizzardConfiguredBorder(_G.GhostFrame, "popupMenu", 1)
        EllesmereUI._roundBlizzardConfiguredBorder(_G.GhostFrame, "popupMenu", ghostTex)
    end

    local function InstallGhostFrame()
        local btn = _G.GhostFrame
        if ghostTex[1] or not btn then return end
        -- Blizzard swaps the files of its art on every click, never the alpha.
        for _, r in ipairs({ btn:GetRegions() }) do
            if r:GetObjectType() == "Texture" then r:SetAlpha(0) end
        end
        local bg = btn:CreateTexture(nil, "BACKGROUND", nil, -8)
        bg:SetAllPoints()
        local hover = btn:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.05)
        ghostTex[1], ghostTex[2] = bg, hover
        _G.GhostFrameContentsFrameIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        _G.GhostFrameContentsFrameText:SetTextColor(1, 1, 1)
        btn:HookScript("OnShow", DressGhostFrame)
        DressGhostFrame()
    end
    -- The options toggle turns the reskin on live; off needs a reload.
    EllesmereUI._GhostFrameInstall = InstallGhostFrame

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        self:SetScript("OnEvent", nil)
        if EllesmereUIDB and EllesmereUIDB.reskinGhostFrame == true then InstallGhostFrame() end
    end)
end

-------------------------------------------------------------------------------
--  PvP queue popup (PVPReadyDialog, both clients): dressed like the dungeon queue
--  popup, from the settings of Blizzard Popups & Menus. Opt-in
--  (reskinPVPQueuePopup == true); off, one login frame that drops itself.
--  Show Queue Timer and its style apply here too.
-------------------------------------------------------------------------------
do
    local BUTTON_RADIUS = 4
    local dialogTex, timer = {}, nil

    local function FadeArt(frame)
        for _, r in ipairs({ frame:GetRegions() }) do
            if r:GetObjectType() == "Texture" then r:SetAlpha(0) end
        end
    end

    -- The engine runs the bar and the text; nothing here ticks.
    local function BuildTimer(dialog)
        timer = CreateFrame("StatusBar", nil, dialog)
        timer:SetPoint("BOTTOMLEFT", 1, 1)
        timer:SetPoint("BOTTOMRIGHT", -1, 1)
        timer:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        local bg = timer:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.5)
        timer.text = timer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        timer.dur = C_DurationUtil.CreateDuration()
        local binding = C_DurationUtil.CreateDurationTextBinding()
        binding:SetFontString(timer.text)
        binding:SetDuration(timer.dur)
        local formatter = EllesmereUI.AuraKit.GetDurationFormatter(false, 360)
        if formatter then binding:SetFormatter(formatter) end
        timer.binding = binding
    end

    local function DressTimer(dialog)
        local db, QT = EllesmereUIDB, EllesmereUI.QUEUE_TIMER
        local left = db.showQueueTimer ~= false and GetBattlefieldPortExpiration(dialog.activeIndex) or 0
        if left <= 0 then
            if timer then
                timer.binding:SetEnabled(false)
                timer:Hide()
            end
            return
        end
        if not timer then BuildTimer(dialog) end
        timer:SetHeight(db.queueTimerBarHeight or QT.BAR_HEIGHT)
        local r, g, b = EllesmereUI.GetAccentColor()
        timer:SetStatusBarColor(r, g, b, 0.75)
        local c = db.queueTimerTextColor
        EllesmereUI.PrimeFontShadow(timer.text, true)
        timer.text:SetFont(EllesmereUI.GetFontPath("extras") or "Fonts\\FRIZQT__.TTF",
            db.queueTimerTextSize or QT.TEXT_SIZE, "")
        timer.text:SetTextColor(c and c.r or QT.TEXT_R, c and c.g or QT.TEXT_G, c and c.b or QT.TEXT_B, 1)
        timer.text:SetPoint("CENTER", 0, db.queueTimerTextOffsetY or QT.TEXT_OFFSET_Y)
        timer.dur:SetTimeFromStart(GetTime(), left)
        timer:SetTimerDuration(timer.dur, Enum.StatusBarInterpolation.Immediate,
            Enum.StatusBarTimerDirection.RemainingTime)
        timer.binding:SetEnabled(true)
        timer:Show()
    end

    local function DressButton(btn)
        local tex = GetFFD(btn).popupTex
        local db = EllesmereUIDB
        local c = db.popupMenuButtonBackgroundColor
        if c then
            tex[1]:SetColorTexture(c.r, c.g, c.b, c.a or 0.8)
        else
            tex[1]:SetColorTexture(0.1, 0.1, 0.1, 0.8)
        end
        EllesmereUI._applyBlizzardConfiguredBorder(btn, "popupMenuButton", 1)
        EllesmereUI._roundBlizzardConfiguredBorder(btn, "popupMenuButton", tex,
            db.roundedButtons == false and 0 or BUTTON_RADIUS, true)
        local r, g, b = 1, 1, 1
        if EllesmereUI._getPopupMenuElementMode() ~= "native" then
            r, g, b = EllesmereUI._getPopupMenuButtonTextColor()
        end
        btn:GetFontString():SetTextColor(r, g, b, 1)
    end

    -- Every show, as the other popups: the settings may have changed.
    local function DressDialog(dialog)
        EllesmereUI._paintPopupMenuBackground(dialogTex[1])
        EllesmereUI._applyBlizzardConfiguredBorder(dialog, "popupMenu", 1)
        EllesmereUI._roundBlizzardConfiguredBorder(dialog, "popupMenu", dialogTex)
        DressButton(dialog.enterButton)
        DressButton(dialog.leaveButton)
        DressTimer(dialog)
    end

    local function Install()
        local dialog = _G.PVPReadyDialog
        if not dialog then return end
        -- Blizzard swaps the files of this art per queue, never its alpha.
        dialog.background:SetAlpha(0)
        dialog.bottomArt:SetAlpha(0)
        dialog.instanceInfo.underline:SetAlpha(0)
        dialog.Border:SetAlpha(0)
        local bg = dialog:CreateTexture(nil, "BACKGROUND", nil, -8)
        bg:SetAllPoints()
        dialogTex[1] = bg
        for _, btn in ipairs({ dialog.enterButton, dialog.leaveButton }) do
            FadeArt(btn)
            local fill = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
            fill:SetAllPoints()
            local hover = btn:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(1, 1, 1, 0.05)
            GetFFD(btn).popupTex = { fill, hover }
        end
        ns.WSkin.CloseButton(dialog.closeButton)
        dialog:HookScript("OnShow", DressDialog)
        if dialog:IsShown() then DressDialog(dialog) end
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        self:SetScript("OnEvent", nil)
        if EllesmereUIDB and EllesmereUIDB.reskinPVPQueuePopup == true then Install() end
    end)
end

-- The pause menu (GameMenuFrame) is a window pack with a Window Skins card
-- of its own (EllesmereUIBlizzardSkin_WindowPacks.lua, Game Menu).

I.last = "Dialogs"
