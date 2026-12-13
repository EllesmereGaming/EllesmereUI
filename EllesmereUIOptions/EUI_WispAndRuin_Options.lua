if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_WispAndRuin_Options.lua
--  Wisp & Ruin's settings page: the game's switch, the places its button
--  shows in, and a way in. The settings are kept by the game's resident side
--  in the parent (EllesmereUI_WispAndRuin.lua); the game itself is a
--  load-on-demand addon, and this page never loads it.
--  DEFERRED: body runs on first EllesmereUI:EnsureLoaded() call, not at load.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
EllesmereUI._deferredInits[#EllesmereUI._deferredInits + 1] = function()
    -- The resident side. There is none while the game is held back
    -- (EllesmereUI.HELD_BACK_ADDONS), and then nothing registers.
    local WR = EllesmereUI._WispAndRuinStub
    if not WR then return end

    local PAGE = "Wisp & Ruin"

    local function WispOff() return not WR.Get("enabled") end

    local function BuildPage(_, parent, yOffset)
        local W = EllesmereUI.Widgets
        local y = yOffset
        local _, h
        parent._showRowDivider = true

        local hdr
        hdr, h = W:SectionHeader(parent, "WISP & RUIN", y);  y = y - h
        -- The game's button is the element Unlock Mode moves.
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "WispAndRuin", disabled = WispOff, disabledTooltip = "Enable Wisp & Ruin" })
        local iconRow
        iconRow, h = W:DualRow(parent, y,
            { type="toggle", text="Enable Wisp & Ruin",
              tooltip="A small action game. Type /wisp to open it anywhere.",
              getValue=function() return WR.Get("enabled") end,
              setValue=function(v)
                  WR.Cfg().enabled = v
                  WR.Apply()
                  EllesmereUI:RefreshPage()
              end },
            { type="label", text="Show Icon",
              tooltip="Where the game's icon shows. Never inside an instance." }
        );  y = y - h
        if not EllesmereUI._prebuilding then
            local rgn = iconRow._rightRegion
            local iconDD, iconRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                {
                    { key = "rested", label = "Rested Area" },
                    { key = "flight", label = "Flight Path" },
                    { key = "world",  label = "Open World" },
                },
                WR.Get,
                function(key, v)
                    WR.Cfg()[key] = v
                    WR.Apply()
                end, nil, nil, nil, nil, nil,
                { undo = true, emptyLabel = "Never", disabled = WispOff, disabledTooltip = "Enable Wisp & Ruin" })
            EllesmereUI.PanelPP.Point(iconDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = iconDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(iconRefresh)
        end

        _, h = W:DualRow(parent, y,
            { type="labeledButton", text="Wisp & Ruin", buttonText="Open", width=90,
              disabled=WispOff, disabledTooltip="Enable Wisp & Ruin",
              onClick=WR.Open },
            EllesmereUI.BlankRowCfg()
        );  y = y - h

        return math.abs(y)
    end

    EllesmereUI:RegisterModule("EllesmereUIWispAndRuin", {
        title       = "Wisp & Ruin",
        description = "A small action game, played anywhere out of combat.",
        pages       = { PAGE },
        buildPage   = BuildPage,
        resetScope  = "account",
        -- The switch, the places and the button's place; never the game's own saved data.
        onReset     = WR.Reset,
    })
end
