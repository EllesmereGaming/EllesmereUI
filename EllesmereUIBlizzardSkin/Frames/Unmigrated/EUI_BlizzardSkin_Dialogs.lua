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
        if GetFFD(dialog).skinned then return end
        GetFFD(dialog).skinned = true

        local RS = EllesmereUI.RESKIN
        local _PP = EllesmereUI and EllesmereUI.PP

        -- Border/decoration only; content is preserved.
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
--  PvP Queue Ready Popup (PVPReadyDialog): same dark skin + queue timer bar.
-------------------------------------------------------------------------------
do
    local function ApplyPopupBorderAndRadius(frame, bgTex, clipFrame)
        local db = EllesmereUIDB
        local style = (db and db.popupMenuBorderTexture) or "solid"
        local radius = math.max(0, tonumber(db and db.popupMenuBorderCornerRadius) or 0)
        local cb
        if EllesmereUI._applyBlizzardConfiguredBorder then
            cb = EllesmereUI._applyBlizzardConfiguredBorder(frame, "popupMenu", 1)
            if cb then cb:Show() end
        end
        local d = GetFFD(frame)
        if radius > 0 and EllesmereUI.RoundedStyleOK and EllesmereUI.RoundedStyleOK(style) then
            EllesmereUI.RoundCorners(frame, radius, {
                roots = clipFrame and { clipFrame } or {},
                textures = { bgTex },
                border = cb,
                clip = clipFrame,
                style = style,
            })
            d.rounded = true
        elseif d.rounded then
            EllesmereUI.RoundCorners(frame, 0)
            d.rounded = nil
        end
    end

local function UpdatePVPQueueTimer(dialog)
        local d = GetFFD(dialog)
        if EllesmereUIDB and EllesmereUIDB.showQueueTimer == false then
            if d.timerBar then d.timerBar:Hide() end
            return
        end

        local QT = EllesmereUI.QUEUE_TIMER or { TEXT_SIZE = 11, BAR_HEIGHT = 12, TEXT_OFFSET_Y = 0, TEXT_R = 1, TEXT_G = 1, TEXT_B = 1 }
        local barH = (EllesmereUIDB and EllesmereUIDB.queueTimerBarHeight) or QT.BAR_HEIGHT
        local textSize = (EllesmereUIDB and EllesmereUIDB.queueTimerTextSize) or QT.TEXT_SIZE
        local textOffY = (EllesmereUIDB and EllesmereUIDB.queueTimerTextOffsetY) or QT.TEXT_OFFSET_Y
        local tc = EllesmereUIDB and EllesmereUIDB.queueTimerTextColor
        local tr, tg, tb = (tc and tc.r) or QT.TEXT_R, (tc and tc.g) or QT.TEXT_G, (tc and tc.b) or QT.TEXT_B

        if not d.timerBar then
            local host = CreateFrame("Frame", nil, dialog)
            host:SetPoint("TOPLEFT", dialog, "BOTTOMLEFT", 0, -4)
            host:SetPoint("TOPRIGHT", dialog, "BOTTOMRIGHT", 0, -4)
            host:SetFrameLevel(dialog:GetFrameLevel() + 2)

            local bg = host:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0.08, 0.08, 0.08, 0.92)
            host.bg = bg

            local clip = CreateFrame("Frame", nil, host)
            clip:SetClipsChildren(true)
            clip:SetAllPoints(host)
            clip:SetFrameLevel(host:GetFrameLevel() + 1)
            host.clip = clip

            local bar = CreateFrame("StatusBar", nil, clip)
            bar:SetAllPoints(clip)
            bar:SetMinMaxValues(0, 1)
            host.bar = bar

            local textFrame = CreateFrame("Frame", nil, host)
            textFrame:SetAllPoints(host)
            textFrame:SetFrameLevel(host:GetFrameLevel() + 6)
            local fs = textFrame:CreateFontString(nil, "OVERLAY")
            host.text = fs

            if C_DurationUtil and C_DurationUtil.CreateDuration and C_DurationUtil.CreateDurationTextBinding then
                host.dur = C_DurationUtil.CreateDuration()
                local binding = C_DurationUtil.CreateDurationTextBinding()
                binding:SetFontString(fs)
                binding:SetDuration(host.dur)
                if EllesmereUI.AuraKit and EllesmereUI.AuraKit.GetDurationFormatter then
                    local fmt = EllesmereUI.AuraKit.GetDurationFormatter(false, 360)
                    if fmt then binding:SetFormatter(fmt) end
                end
                binding:SetEnabled(false)
                host.binding = binding
            end

            d.timerBar = host
        end

        local host = d.timerBar
        local bar = host.bar
        host:SetHeight(barH)

        -- Follow Window Skins global Bar Style and Bar Color
        if ns.WSkin and ns.WSkin.ApplyBarFill then
            ns.WSkin.ApplyBarFill(bar, true)
        else
            bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
            local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.047, g = 0.824, b = 0.616 }
            bar:SetStatusBarColor(EG.r, EG.g, EG.b, 0.95)
        end

        -- Match popup border and corner radius
        ApplyPopupBorderAndRadius(host, host.bg, host.clip)

        local fontPath = (EllesmereUI.GetFontPath and EllesmereUI.GetFontPath("blizzardSkin")) or STANDARD_TEXT_FONT
        host.text:SetFont(fontPath, textSize, "OUTLINE")
        host.text:SetTextColor(tr, tg, tb, 1)
        host.text:ClearAllPoints()
        host.text:SetPoint("CENTER", host, "CENTER", 0, textOffY)

        -- Smooth engine-driven countdown
        local idx = dialog.activeIndex
        local rem = idx and GetBattlefieldPortExpiration and GetBattlefieldPortExpiration(idx) or 0
        if rem > 0 and host.dur and bar.SetTimerDuration then
            host.dur:SetTimeFromEnd(GetTime() + rem, rem)
            bar:SetTimerDuration(host.dur, Enum.StatusBarInterpolation.Immediate, Enum.StatusBarTimerDirection.RemainingTime)
            if host.binding then host.binding:SetEnabled(true) end
            host:Show()
        else
            if host.binding then host.binding:SetEnabled(false) end
            host:Hide()
        end
    end

    local function SkinPVPReadyDialog()
        local dialog = _G.PVPReadyDialog
        if not dialog or dialog:IsForbidden() then return end
        if EllesmereUIDB and EllesmereUIDB.reskinQueuePopup == false then return end

        local RS = EllesmereUI.RESKIN
        local _PP = EllesmereUI and EllesmereUI.PP
        local d = GetFFD(dialog)

        if not d.skinned then
            d.skinned = true
            if dialog.Bg then dialog.Bg:SetAlpha(0) end
            if dialog.BG then dialog.BG:SetAlpha(0) end
            if dialog.NineSlice then dialog.NineSlice:SetAlpha(0) end
            if dialog.Border then dialog.Border:SetAlpha(0) end
            if dialog.background then dialog.background:SetAlpha(0) end
            if dialog.filigree then dialog.filigree:SetAlpha(0) end
            if dialog.bottomArt then dialog.bottomArt:SetAlpha(0) end

            local bg = dialog:CreateTexture(nil, "BACKGROUND", nil, -8)
            bg:SetAllPoints()
            bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
            GetFFD(bg).owned = true
            d.bg = bg
        end

        ApplyPopupBorderAndRadius(dialog, d.bg)
        UpdatePVPQueueTimer(dialog)

        -- Top-right close button (Ellesmere white X)
        local closeBtn = _G.PVPReadyDialogCloseButton or dialog.CloseButton or dialog.closeButton
        if closeBtn and ns.WSkin and ns.WSkin.CloseButton then
            ns.WSkin.CloseButton(closeBtn)
        end

        local function _accentOn()
            return EllesmereUI._getPopupMenuElementMode() ~= "native"
        end
        for _, btnName in ipairs({ "enterButton", "leaveButton" }) do
            local btn = dialog[btnName]
            if btn then
                local bd = GetFFD(btn)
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
                if not bd.skinned then
                    bd.skinned = true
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
                    GetFFD(btnBg).owned = true
                    bd.btnBg = btnBg
                end

                local bgC = (EllesmereUIDB and EllesmereUIDB.popupMenuButtonBackgroundColor) or { r = 0.1, g = 0.1, b = 0.1, a = 0.8 }
                bd.btnBg:SetColorTexture(bgC.r, bgC.g, bgC.b, bgC.a)

                local cb
                if EllesmereUI._applyBlizzardConfiguredBorder then
                    cb = EllesmereUI._applyBlizzardConfiguredBorder(btn, "popupMenuButton", 1)
                    if cb then cb:Show() end
                end

                local rounded = not EllesmereUIDB or EllesmereUIDB.roundedButtons ~= false
                local btnStyle = (EllesmereUIDB and EllesmereUIDB.popupMenuButtonBorderTexture) or "solid"
                if rounded and EllesmereUI.RoundCorners and EllesmereUI.RoundedStyleOK and EllesmereUI.RoundedStyleOK(btnStyle) then
                    EllesmereUI.RoundCorners(btn, 4, {
                        textures = { bd.btnBg },
                        border = cb,
                        style = btnStyle,
                    })
                    bd.rounded = true
                elseif bd.rounded and EllesmereUI.RoundCorners then
                    EllesmereUI.RoundCorners(btn, 0)
                    bd.rounded = nil
                end

                local er, eg, eb = EllesmereUI._getPopupMenuButtonTextColor()
                local fs = btn:GetFontString()
                if fs and _accentOn() and er then
                    fs:SetTextColor(er, eg, eb, 1)
                end
            end
        end
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:RegisterEvent("ADDON_LOADED")
    f:SetScript("OnEvent", function(self)
        if _G.PVPReadyDialog then
            self:UnregisterAllEvents()
            _G.PVPReadyDialog:HookScript("OnShow", SkinPVPReadyDialog)
        end
    end)

-------------------------------------------------------------------------------
--  Return to Graveyard button (GhostFrame): matches Blizzard Popups & Menus.
-------------------------------------------------------------------------------
    local function SkinGhostFrame()
        local gf = _G.GhostFrame
        if not gf or gf:IsForbidden() then return end
        if EllesmereUIDB and EllesmereUIDB.reskinPopupsMenus == false then return end

        local RS = EllesmereUI.RESKIN
        local d = GetFFD(gf)
        if not d.skinned then
            d.skinned = true
            for _, texName in ipairs({
                "GhostFrameLeft", "GhostFrameMiddle", "GhostFrameRight",
                "GhostFrameLeftHighlight", "GhostFrameMiddleHighlight", "GhostFrameRightHighlight",
            }) do
                local t = _G[texName]
                if t and t.SetAlpha then t:SetAlpha(0) end
            end
            local regions = { gf:GetRegions() }
            for i = 1, #regions do
                local r = regions[i]
                if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                    r:SetAlpha(0)
                end
            end

            local bg = gf:CreateTexture(nil, "BACKGROUND", nil, -6)
            bg:SetAllPoints()
            bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
            GetFFD(bg).owned = true
            d.bg = bg

            local hover = gf:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(1, 1, 1, 0.08)
            GetFFD(hover).owned = true
        end

        ApplyPopupBorderAndRadius(gf, d.bg)

        local icon = _G.GhostFrameContentsFrameIcon
        if icon and icon.SetTexCoord then
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        end
        local text = _G.GhostFrameContentsFrameText
        if text and text.SetTextColor then
            text:SetTextColor(1, 1, 1, 1)
        end
    end

    local gfEv = CreateFrame("Frame")
    gfEv:RegisterEvent("PLAYER_LOGIN")
    gfEv:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        if _G.GhostFrame then
            _G.GhostFrame:HookScript("OnShow", SkinGhostFrame)
            if _G.GhostFrame:IsShown() then SkinGhostFrame() end
        end
    end)
end

-- The pause menu (GameMenuFrame) is a window pack with a Window Skins card
-- of its own (EllesmereUIBlizzardSkin_WindowPacks.lua, Game Menu).

I.last = "Dialogs"
