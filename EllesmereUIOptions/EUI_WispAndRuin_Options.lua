if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_WispAndRuin_Options.lua
--  Wisp & Ruin's page. The game is an addon of its own (WispAndRuin), never
--  part of an EllesmereUI download, and EllesmereUI (the suite and every
--  standalone) keeps nothing of it but this page and its sidebar row:
--    installed      its settings, read and written through WispAndRuin.Entry
--                   (the settings live in that addon; the game itself is load
--                   on demand, and this page never loads it)
--    turned off     what the game is, and a button that turns it on
--    not installed  what the game is, and where to get it (a link to copy)
--  DEFERRED: body runs on first EllesmereUI:EnsureLoaded() call, not at load.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
-- Page reuse: frames through the options frame pool (EllesmereUI_FramePool.lua).
local CreateFrame, PoolGen = EllesmereUI._Pool.CreateFrame, EllesmereUI._Pool.Gen

-- ONE paste point for the game's CurseForge page.
local DOWNLOAD_URL = "https://www.curseforge.com/wow/addons/wisp-and-ruin"

EllesmereUI._deferredInits[#EllesmereUI._deferredInits + 1] = function()
    local ADDON, KEY, PAGE = "WispAndRuin", "EllesmereUIWispAndRuin", "Wisp & Ruin"
    if EllesmereUI._CLIENT_HIDDEN_ADDONS[KEY] then return end  -- no sidebar row, so no page (EllesmereUI.lua)
    local ART = EllesmereUI.MEDIA_PATH .. "wisp-and-ruin\\"

    -- The game's own way to its settings; nil while that addon is not running.
    local function Entry()
        return WispAndRuin and WispAndRuin.Entry
    end

    ---------------------------------------------------------------------------
    --  Installed: the settings.
    ---------------------------------------------------------------------------
    local function BuildSettings(parent, yOffset)
        local W = EllesmereUI.Widgets
        local WR = Entry()
        local y = yOffset
        local _, h
        parent._showRowDivider = true

        local function Percent(v) return math.floor(v * 100 + 0.5) end
        local function Toggle(key, text, tooltip)
            return { type="toggle", text=text, tooltip=tooltip,
                getValue=function() return WR.Get(key) end,
                setValue=function(v)
                    WR.Set(key, v)
                    EllesmereUI:RefreshPage()
                end }
        end

        _, h = W:SectionHeader(parent, "GAME", y);  y = y - h
        -- 100 is 860 of the screen's pixels across the playfield, 200 its paintings pixel for pixel.
        _, h = W:DualRow(parent, y,
            { type="labeledButton", text="Wisp & Ruin", buttonText="Open", width=90,
              tooltip="Type /wisp to open it anywhere.",
              onClick=WR.Open },
            { type="slider", text="Window Size", min=100, max=200, step=1,
              tooltip="How large the game's window is drawn. At 200 its art is pixel for pixel; a window larger than your screen is fitted to it. Ctrl + mouse wheel over the window changes it too, outside a fight, and the gear in the window has Auto.",
              getValue=function() return Percent(WR.Size()) end,
              setValue=function(v) WR.SetSize(v / 100) end }
        );  y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("theater", "Theater Mode", "Darkens the world around the game's window."),
            { type="slider", text="Theater Mode Dim", min=0, max=100, step=1,
              disabled=function() return not WR.Get("theater") end, disabledTooltip="Enable Theater Mode",
              getValue=function() return Percent(WR.Get("dim")) end,
              setValue=function(v) WR.Set("dim", v / 100) end }
        );  y = y - h
        _, h = W:DualRow(parent, y,
            Toggle("cine", "Dim During Cinematics", "Darkens the world while one of the game's story scenes plays."),
            EllesmereUI.BlankRowCfg()
        );  y = y - h

        local hdr
        _, h = W:Spacer(parent, y, 10);  y = y - h
        hdr, h = W:SectionHeader(parent, "ICON", y);  y = y - h
        -- The game's icon is an element of the suite's Unlock Mode (it can be dragged where it stands too). The
        -- game gives a standalone's Unlock Mode no element.
        local function NoIcon() return not (WR.Get("rested") or WR.Get("flight") or WR.Get("world")) end
        if not EllesmereUI._IS_STANDALONE then
            EllesmereUI.BuildSectionUnlockJump(hdr, { key = "WispAndRuin", disabled = NoIcon, disabledTooltip = "Pick a place under Show Icon", rawTooltip = true })
        end
        local iconRow
        iconRow, h = W:DualRow(parent, y,
            { type="label", text="Show Icon",
              tooltip="Where the game's icon shows. Never inside an instance." },
            { type="slider", text="Icon Size", min=100, max=200, step=1,
              tooltip="How large the game's icon is drawn.",
              disabled=NoIcon, disabledTooltip="Pick a place under Show Icon", rawTooltip=true,
              getValue=function() return Percent(WR.IconScale()) end,
              setValue=function(v) WR.SetIconScale(v / 100) end }
        );  y = y - h
        if not EllesmereUI._prebuilding then
            local rgn = iconRow._leftRegion
            local iconDD, iconRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                {
                    { key = "rested", label = "Rested Area" },
                    { key = "flight", label = "Flight Path" },
                    { key = "world",  label = "Open World" },
                },
                WR.Get,
                function(key, v)
                    WR.Set(key, v and true or false)
                    EllesmereUI:RefreshPage()
                end, nil, nil, nil, nil, nil,
                { undo = true, emptyLabel = "Never" })
            EllesmereUI.PanelPP.Point(iconDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = iconDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(iconRefresh)
        end
        return math.abs(y)
    end

    ---------------------------------------------------------------------------
    --  Not running: the game's title as it opens on it, what there is to play,
    --  and the way to it. off: it is installed and turned off.
    ---------------------------------------------------------------------------
    local function BuildHero(parent, yOffset, off)
        local PP = EllesmereUI.PanelPP
        local EG = EllesmereUI.ELLESMERE_GREEN
        local HERO_H, PICTURE_H = 546, 288
        local MakeFont = EllesmereUI.MakeFont

        local host = CreateFrame("Frame", nil, parent)
        local wide = parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2
        PP.Size(host, wide, HERO_H)
        PP.Point(host, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, yOffset - 20)

        -- The game's title picture (1290 x 735 at the sheet's top left), as much of its height as fits this
        -- shape, cut a little more from its top than from its foot.
        local pic = CreateFrame("Frame", nil, host)
        pic:SetFrameLevel(host:GetFrameLevel() + 1)
        PP.Size(pic, wide, PICTURE_H)
        PP.Point(pic, "TOPLEFT", host, "TOPLEFT", 0, 0)
        local art = pic:CreateTexture(nil, "BACKGROUND")
        art:SetAllPoints()
        art:SetTexture(ART .. "title.png", nil, nil, "TRILINEAR")
        local tall = math.min(735, 1290 * PICTURE_H / wide)
        local top = (735 - tall) * 0.45
        art:SetTexCoord(0, 1290 / 1536, top / 768, (top + tall) / 768)
        EllesmereUI.MakeRoundedBorder(pic, 1, 1, 1, 0.16, art)

        local veilkin = pic:CreateTexture(nil, "ARTWORK")
        veilkin:SetTexture(ART .. "veilkin.png", nil, nil, "TRILINEAR")
        PP.Size(veilkin, 128, 128)
        PP.Point(veilkin, "CENTER", pic, "TOP", 0, -88)

        -- The game's wordmark is a picture of its name: the same in every language.
        local mark = pic:CreateFontString(nil, "OVERLAY")
        mark:SetFont(EllesmereUI.MEDIA_PATH .. "fonts\\Cinzel Decorative.ttf", 44, "")
        mark:SetShadowColor(0, 0, 0, 0.6)
        mark:SetShadowOffset(0, -2)
        mark:SetText("|cfff2edd8WISP|r |cffb89a68&|r |cfff2edd8RUIN|r")
        PP.Point(mark, "CENTER", pic, "TOP", 0, -186)
        local rule = pic:CreateTexture(nil, "OVERLAY")
        rule:SetColorTexture(0.74, 0.64, 0.44, 0.5)
        PP.Size(rule, 218, 1)
        PP.Point(rule, "CENTER", pic, "TOP", 0, -218)
        local line = MakeFont(pic, 15, nil, 0.95, 0.93, 0.85, 0.9)
        PP.Point(line, "CENTER", pic, "TOP", 0, -238)
        line:SetText(EllesmereUI.L("Even the smallest light endures."))

        local desc = MakeFont(host, 15, nil, 1, 1, 1, 0.6)
        PP.Point(desc, "TOP", pic, "BOTTOM", 0, -20)
        desc:SetText(EllesmereUI.L("A small action game, played anywhere out of combat."))

        local prev
        for i, text in ipairs({
            EllesmereUI.L("Twenty levels in four chapters, each with a boss at its end"),
            EllesmereUI.L("Unbound: endless ranks with new twists on every fight"),
            EllesmereUI.L("The Sanctuary: a home of your own to decorate"),
        }) do
            local fs = MakeFont(host, 14, nil, 1, 1, 1, 0.75)
            fs:SetJustifyH("LEFT")
            if i == 1 then
                PP.Point(fs, "TOPLEFT", pic, "BOTTOM", -176, -54)
            else
                PP.Point(fs, "TOPLEFT", prev, "BOTTOMLEFT", 0, -10)
            end
            fs:SetText(text)
            local dot = host:CreateTexture(nil, "OVERLAY")
            dot:SetColorTexture(EG.r, EG.g, EG.b, 1)
            PP.Size(dot, 5, 5)
            PP.Point(dot, "RIGHT", fs, "LEFT", -10, 0)
            prev = fs
        end

        local foot = MakeFont(host, 12, nil, 1, 1, 1, 0.45)
        if off then
            local btn = CreateFrame("Button", nil, host)
            btn:SetFrameLevel(host:GetFrameLevel() + 2)
            PP.Size(btn, 220, 40)
            PP.Point(btn, "TOP", pic, "BOTTOM", 0, -146)
            EllesmereUI.MakeStyledButton(btn, "Enable Wisp & Ruin", 15, EllesmereUI.WB_COLOURS,
                function() EllesmereUI.ConfirmModuleToggle(ADDON, "Wisp & Ruin") end)
            PP.Point(foot, "TOP", btn, "BOTTOM", 0, -12)
            foot:SetText(EllesmereUI.L("Wisp & Ruin is installed but turned off."))
        else
            local head = MakeFont(host, 13, nil, EG.r, EG.g, EG.b, 0.95)
            PP.Point(head, "TOP", pic, "BOTTOM", 0, -142)
            head:SetText(EllesmereUI.L("Get it free on CurseForge"))
            local link = EllesmereUI.BuildCopyLink(host, { width = 440, create = CreateFrame, gen = PoolGen })
            PP.Point(link.well, "TOP", head, "BOTTOM", 0, -10)
            link.SetURL(DOWNLOAD_URL)
            PP.Point(foot, "TOP", link.well, "BOTTOM", 0, -30)
            foot:SetText(EllesmereUI.L("Once it is installed, its settings are on this page."))
        end
        return math.abs(yOffset - 20 - HERO_H)
    end

    local function BuildPage(_, parent, yOffset)
        if Entry() then return BuildSettings(parent, yOffset) end
        return BuildHero(parent, yOffset,
            C_AddOns.DoesAddOnExist(ADDON) and not C_AddOns.IsAddOnLoaded(ADDON))
    end

    EllesmereUI:RegisterModule(KEY, {
        accountWide = true,   -- Compare Profiles has nothing to compare here
        title       = "Wisp & Ruin",
        description = "A small action game, played anywhere out of combat.",
        pages       = { PAGE },
        buildPage   = BuildPage,
        resetScope  = "account",
        -- Its settings and its icon's place, never the game's own saved data; no reset where it is not running.
        onReset     = Entry() and Entry().Reset or nil,
    })
end
