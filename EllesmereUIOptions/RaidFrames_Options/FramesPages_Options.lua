if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  RaidFrames_Options\FramesPages_Options.lua
--  Raid & Party Frames options: the Frames page (Raid tab, BuildMainPage), the Party page
--  (BuildPartyPage) and the Sort By control both use. Definitions only; the
--  shared helpers come from ns._RFO_OptEnv (filled by EUI_RaidFrames_Options.lua).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIRaidFrames"]
if not ns then return end  -- module disabled: no options page

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host (a kept page wrapper or menu and every frame it hands out) are reset
-- and dressed again by the next build instead of made anew; elsewhere this is
-- CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame
local PoolKept = EllesmereUI._Pool.Kept

---------------------------------------------------------------------------
--  Shared "Sort By" control: Group/Role radio + drag-to-reorder role rows, installed into a DualRow half-region
--  (replaces its placeholder dropdown); used by both raid LAYOUT and party FRAMES tabs. opts wires it to:
--      opts.readMode()    -> "INDEX" | "ROLE"
--      opts.writeMode(v)  -- persist sort mode + trigger reload/preview
--      opts.readRoles()   -> { role, role, role }  (read-only)
--      opts.writeRoles(t) -- persist role order + trigger reload/preview
--      opts.reload()      -- the writes' reload/preview alone (after undo / redo)
--  A hidden build makes no frames: only what Compare Profiles reads and imports.
---------------------------------------------------------------------------
local ROLE_LABELS = { TANK = "Tank", HEALER = "Healer", DAMAGER = "DPS" }
local function SortRoles(opts)
    local roles = opts.readRoles()
    if type(roles) ~= "table" or #roles < 3 then roles = { "TANK", "HEALER", "DAMAGER" } end
    return roles
end
local function BuildSortByControl(rgn, opts)
    EllesmereUI.CompareSetting(rgn, { type = "multi", text = "Sort By", accessors = {
        { type = "dropdown", text = "Sort By", values = { INDEX = "Group", ROLE = "Role", FRAMESORT = "FrameSort" },
          order = { "INDEX", "ROLE", "FRAMESORT" }, getValue = opts.readMode, setValue = opts.writeMode },
        { type = "order", cmpOrder = true, cmpPre = "Sort By", text = "Order",
          getValue = function() return SortRoles(opts), ROLE_LABELS end,
          setValue = function(roles) opts.writeRoles({ unpack(roles) }) end,
          -- the menu's role rows are laid out by a page build
          cmpClosed = function() EllesmereUI:RefreshPage(true) end },
    } })
    if EllesmereUI._prebuilding then return end
    local env = ns._RFO_OptEnv
    local PP = env.PP
    if rgn._control then rgn._control:Hide() end

    local sortBtn = CreateFrame("Button", nil, rgn)
    sortBtn:SetSize(170, 30)
    PP.Point(sortBtn, "RIGHT", rgn, "RIGHT", -20, 0)
    sortBtn:SetFrameLevel(rgn:GetFrameLevel() + 2)

    local sBg = sortBtn:CreateTexture(nil, "BACKGROUND")
    sBg:SetAllPoints()
    sBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
    local sBrd = EllesmereUI.MakeRoundedBorder(sortBtn, 1, 1, 1, EllesmereUI.DD_BRD_A, sBg)

    local sLabel = EllesmereUI.MakeFont(sortBtn, 13, nil, 1, 1, 1)
    sLabel:SetAlpha(EllesmereUI.DD_TXT_A)
    sLabel:SetJustifyH("LEFT")
    sLabel:SetWordWrap(false)
    sLabel:SetMaxLines(1)
    sLabel:SetPoint("LEFT", sortBtn, "LEFT", 8, 0)
    local sArrow = EllesmereUI.MakeDropdownArrow(sortBtn, 12, PP)
    sLabel:SetPoint("RIGHT", sArrow, "LEFT", -5, 0)

    local function UpdateSortLabel()
        local mode = opts.readMode()
        if mode == "FRAMESORT" then
            sLabel:SetText("FrameSort")
        else
            sLabel:SetText(mode == "ROLE" and EllesmereUI.L("Role") or EllesmereUI.L("Group"))
        end
    end
    UpdateSortLabel()

    -- One undo step per write that changes something (undo rebuilds the page, so the
    -- button and the menu read the restored values).
    local function Write(fn, v)
        EllesmereUI._UndoDo(rgn, nil, nil, true, opts.reload, function() fn(v) end)
    end

    sortBtn:SetScript("OnEnter", function()
        sBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_HA)
        sBrd:SetColor(1, 1, 1, EllesmereUI.DD_BRD_HA)
        sLabel:SetAlpha(EllesmereUI.DD_TXT_HA)
    end)
    sortBtn:SetScript("OnLeave", function()
        sBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
        sBrd:SetColor(1, 1, 1, EllesmereUI.DD_BRD_A)
        sLabel:SetAlpha(EllesmereUI.DD_TXT_A)
    end)

    local MH = 26       -- row height
    local DH = 16       -- divider height
    local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }

    -- Kept per Sort By button (the options page pool): a page build that
    -- dresses the same button again dresses the same menu again.
    local menuFrame = PoolKept(sortBtn, "rfSortMenu", "Frame", UIParent)
    menuFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    menuFrame:SetFrameLevel(200)
    menuFrame:SetClampedToScreen(true)
    menuFrame:SetWidth(170)
    menuFrame:Hide()

    local mBg = menuFrame:CreateTexture(nil, "BACKGROUND")
    mBg:SetAllPoints()
    mBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, 0.98)
    EllesmereUI.MakeRoundedBorder(menuFrame, 1, 1, 1, EllesmereUI.DD_BRD_A, mBg, nil, true)

    -- Declared before OnShow: its OnUpdate suppresses click-away dismiss while a row is dragged.
    local dragRow, dsY, isDragging = nil, nil, false

    menuFrame:SetScript("OnShow", function(self)
        local sc = sortBtn:GetEffectiveScale() / UIParent:GetEffectiveScale()
        self:SetScale(sc)
        self:SetScript("OnUpdate", function(m)
            if isDragging then return end  -- never dismiss mid-drag
            if not sortBtn:IsMouseOver() and not m:IsMouseOver() then
                if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then m:Hide() end
            end
        end)
    end)
    menuFrame:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    menuFrame:SetPoint("TOPLEFT", sortBtn, "BOTTOMLEFT", 0, -2)

    local mY = -2
    local FONT = (EllesmereUI.GetFontPath("raidFrames")) or "Fonts\\FRIZQT__.TTF"

    local radioItems = {
        { key = "INDEX", label = "Group" },
        { key = "ROLE",  label = "Role" },
    }
    -- Offered only while FrameSort's API is present (its sorted unit list
    -- orders the frames; the same test the frames use). A saved choice
    -- with the addon gone falls back to Group order in the frames and
    -- keeps its label here.
    if ns._FrameSortApi and ns._FrameSortApi() then
        radioItems[#radioItems + 1] = { key = "FRAMESORT", label = "FrameSort", noLoc = true }
    end
    local SEL_A = EllesmereUI.DD_ITEM_SEL_A
    local HL_A  = EllesmereUI.DD_ITEM_HL_A
    local itemDimA = EllesmereUI.TEXT_DIM_A or 0.53
    local radioRows = {}
    for _, ri in ipairs(radioItems) do
        local rr = CreateFrame("Button", nil, menuFrame)
        rr:SetHeight(MH)
        rr:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 1, mY)
        rr:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -1, mY)
        rr:SetFrameLevel(menuFrame:GetFrameLevel() + 1)

        local rl = rr:CreateFontString(nil, "OVERLAY")
        rl:SetFont(FONT, 13, "")
        rl:SetPoint("LEFT", rr, "LEFT", 10, 0)
        rl:SetJustifyH("LEFT")

        local rHL = rr:CreateTexture(nil, "ARTWORK")
        rHL:SetAllPoints(); rHL:SetColorTexture(1, 1, 1, 1); rHL:SetAlpha(0)

        local function UpdateRadio()
            local isSel = opts.readMode() == ri.key
            rl:SetTextColor(1, 1, 1, itemDimA)
            rHL:SetAlpha(isSel and SEL_A or 0)
        end
        UpdateRadio()
        rr._updateRadio = UpdateRadio

        rr:SetScript("OnEnter", function() rHL:SetAlpha(HL_A) end)
        rr:SetScript("OnLeave", function() UpdateRadio() end)
        rr:SetScript("OnClick", function()
            Write(opts.writeMode, ri.key)
            UpdateSortLabel()
            for _, r2 in ipairs(radioRows) do r2._updateRadio() end
            menuFrame:Hide()
        end)

        rl:SetText(ri.noLoc and ri.label or EllesmereUI.L(ri.label))
        radioRows[#radioRows + 1] = rr
        mY = mY - MH
    end
    -- An import writes the mode from outside the menu.
    EllesmereUI.RegisterWidgetRefresh(function()
        UpdateSortLabel()
        for _, r2 in ipairs(radioRows) do r2._updateRadio() end
    end)

    local dv = CreateFrame("Frame", nil, menuFrame)
    dv:SetHeight(DH)
    dv:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 0, mY)
    dv:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", 0, mY)
    local dl = dv:CreateTexture(nil, "ARTWORK")
    dl:SetHeight(1)
    dl:SetPoint("LEFT", dv, "LEFT", 10, 0)
    dl:SetPoint("RIGHT", dv, "RIGHT", -10, 0)
    dl:SetColorTexture(1, 1, 1, 0.08)
    mY = mY - DH

    local ht = CreateFrame("Frame", nil, menuFrame)
    ht:SetHeight(18)
    ht:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 0, mY)
    ht:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", 0, mY)
    local hfs = ht:CreateFontString(nil, "OVERLAY")
    hfs:SetFont(FONT, 10, "")
    hfs:SetPoint("LEFT", ht, "LEFT", 10, 0)
    hfs:SetTextColor(1, 1, 1, 0.25)
    hfs:SetText(EllesmereUI.L("Drag to Reorder Roles"))
    mY = mY - 18

    -- Draggable role rows
    local roleItems = {}
    for i, rk in ipairs(SortRoles(opts)) do
        roleItems[i] = { key = rk, label = ROLE_LABELS[rk] or rk }
    end

    local cbBaseY = mY
    local rowFrames = {}
    local insLine = menuFrame:CreateTexture(nil, "OVERLAY", nil, 7)
    insLine:SetHeight(2)
    insLine:SetColorTexture(EG.r, EG.g, EG.b, 0.9)
    insLine:Hide()

    for ci, cb in ipairs(roleItems) do
        local row = CreateFrame("Button", nil, menuFrame)
        row:SetHeight(MH)
        row._baseY = mY
        row._cbIndex = ci
        row._cb = cb
        row:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 1, mY)
        row:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -1, mY)
        row:SetFrameLevel(menuFrame:GetFrameLevel() + 2)

        local rl = row:CreateFontString(nil, "OVERLAY")
        rl:SetFont(FONT, 13, "")
        rl:SetPoint("LEFT", row, "LEFT", 20, 0)
        rl:SetJustifyH("LEFT")
        rl:SetText(EllesmereUI.L(cb.label))
        rl:SetTextColor(0.75, 0.75, 0.75, 1)
        row._lbl = rl

        -- Drag handle dots
        local grip = row:CreateFontString(nil, "OVERLAY")
        grip:SetFont(FONT, 10, "")
        grip:SetPoint("LEFT", row, "LEFT", 8, 0)
        grip:SetText("=")
        grip:SetTextColor(1, 1, 1, 0.2)

        local rHL = row:CreateTexture(nil, "ARTWORK")
        rHL:SetAllPoints(); rHL:SetColorTexture(1, 1, 1, 0)

        row:SetScript("OnEnter", function()
            if isDragging then return end
            rl:SetTextColor(1, 1, 1, 1); rHL:SetColorTexture(1, 1, 1, 0.04)
        end)
        row:SetScript("OnLeave", function()
            if isDragging then return end
            rl:SetTextColor(0.75, 0.75, 0.75, 1); rHL:SetColorTexture(1, 1, 1, 0)
        end)

        row:SetScript("OnMouseDown", function(self, b)
            if b ~= "LeftButton" then return end
            local _, cy = GetCursorPosition()
            dsY = cy
            dragRow = self
        end)

        row:SetScript("OnUpdate", function(self)
            if dragRow ~= self then return end
            if not dsY then return end
            local _, cy = GetCursorPosition()
            if not isDragging then
                if math.abs(cy - dsY) < 3 then return end
                isDragging = true
                self:SetFrameLevel(menuFrame:GetFrameLevel() + 10)
                self:SetAlpha(0.8)
                for _, rf in ipairs(rowFrames) do
                    if rf._lbl then rf._lbl:SetTextColor(0.75, 0.75, 0.75, 1) end
                end
            end
            -- Insertion line
            local sc = menuFrame:GetEffectiveScale()
            local cY = cy / sc
            local mT = menuFrame:GetTop() or 0
            local iI = #roleItems
            for ri, rf in ipairs(rowFrames) do
                if rf ~= self and rf._baseY then
                    local rm = mT + rf._baseY - MH / 2
                    if cY > rm then iI = ri; break end
                    iI = ri + 1
                end
            end
            iI = math.max(1, math.min(iI, #roleItems + 1))
            local lnY = (iI <= 1) and (cbBaseY + 1) or (cbBaseY - (iI - 1) * MH + 1)
            insLine:ClearAllPoints()
            insLine:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 8, lnY)
            insLine:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -8, lnY)
            insLine:Show()

            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 1, cY - mT)
            self:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -1, cY - mT)
        end)

        -- A row hidden while held gets no OnMouseUp: cancel its press or drag,
        -- so the next open starts with the row in its place.
        row:SetScript("OnHide", function(self)
            if dragRow ~= self then return end
            dsY, dragRow = nil, nil
            if not isDragging then return end
            isDragging = false; insLine:Hide()
            rl:SetTextColor(0.75, 0.75, 0.75, 1); rHL:SetColorTexture(1, 1, 1, 0)
            self:SetFrameLevel(menuFrame:GetFrameLevel() + 2); self:SetAlpha(1)
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 1, self._baseY)
            self:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -1, self._baseY)
        end)

        row:SetScript("OnMouseUp", function(self, b)
            if b ~= "LeftButton" then return end
            if dragRow ~= self then return end
            dsY = nil
            dragRow = nil
            if not isDragging then return end
            isDragging = false; insLine:Hide()
            self:SetFrameLevel(menuFrame:GetFrameLevel() + 2); self:SetAlpha(1)

            local _, cy = GetCursorPosition()
            local sc = menuFrame:GetEffectiveScale(); cy = cy / sc
            local mT = menuFrame:GetTop() or 0
            local from = self._cbIndex
            -- Same logic as insertion line: skip the dragged row
            local iI = #roleItems
            for ri, rf in ipairs(rowFrames) do
                if rf ~= self and rf._baseY then
                    local rm = mT + rf._baseY - MH / 2
                    if cy > rm then iI = ri; break end
                    iI = ri + 1
                end
            end
            iI = math.max(1, math.min(iI, #roleItems + 1))
            -- Adjust for index shift from table.remove
            if from < iI then iI = iI - 1 end
            local to = math.max(1, math.min(iI, #roleItems))

            if from ~= to then
                -- Persist as a FRESH table -- mutating in place would corrupt the raid order via party fallback.
                local mvItem = table.remove(roleItems, from)
                table.insert(roleItems, to, mvItem)
                local ro = {}
                for _, it in ipairs(roleItems) do ro[#ro + 1] = it.key end
                Write(opts.writeRoles, ro)
            end

            for ri = 1, #rowFrames do
                local rf = rowFrames[ri]
                rf._cbIndex = ri
                rf._cb = roleItems[ri]
                rf._lbl:SetText(roleItems[ri].label)
                local ry = cbBaseY - (ri - 1) * MH
                rf._baseY = ry
                rf:ClearAllPoints()
                rf:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", 1, ry)
                rf:SetPoint("TOPRIGHT", menuFrame, "TOPRIGHT", -1, ry)
            end
        end)

        rowFrames[#rowFrames + 1] = row
        mY = mY - MH
    end

    menuFrame:SetHeight(math.abs(mY) + 4)

    sortBtn:SetScript("OnClick", function()
        if menuFrame:IsShown() then menuFrame:Hide() else menuFrame:Show() end
    end)
    -- The menu is a child of UIParent: it closes with its button (the window, a page switch).
    sortBtn:SetScript("OnHide", function() menuFrame:Hide() end)

    rgn._control = sortBtn
    rgn._lastInline = nil
end

---------------------------------------------------------------------------
--  Frame border picks: what a Border Style or Border Color pick writes. The
--  FRAME DISPLAY rows and the Appearance look controls
--  (EUI_Appearance_Adapters_Frames.lua) both call these, so a pick made on
--  either writes the same keys. Nothing here repaints.
---------------------------------------------------------------------------
-- Border Style through the tab's writer write(key, v) (the Party tab's goes
-- to party_<key> on a custom section) and getPx() (the exact size the tab
-- reads): the style, its offsets and shifts cleared, the style's color, its
-- Show Behind, its default size and a set exact size cleared. Alpha stays.
function ns.RFO_PickBorderStyle(write, getPx, v)
    write("borderTexture", v)
    write("borderTextureOffset", nil)
    write("borderTextureOffsetY", nil)
    write("borderTextureShiftX", nil)
    write("borderTextureShiftY", nil)
    local col, behind = EllesmereUI.GetBorderStyleSelectDefaults(v)
    write("borderColor", col)
    write("borderBehind", behind)
    local defSz = EllesmereUI.GetBorderDefaultSize("unitframes", v)
    if defSz then write("borderSize", defSz) end
    if getPx() then write("borderSizePx", false) end
end

-- The Raid tab's Border Color picks (profile p), as its Border Size swatches
-- pick them: Gradient | Custom | Class Colored, another swatch's click turning
-- a drawn gradient off, a gradient pick writing its Start as the Start stop
-- does. v = { mode = "custom", r, g, b, a } | { mode = "class" } |
-- { mode = "gradient", r, g, b, a (Start), dir, er, eg, eb (End), endMode }.
function ns.RFO_PickBorderColor(p, v)
    if v.mode == "gradient" then
        p.borderColor = { r = v.r, g = v.g, b = v.b }
        if p.borderClassColored then p.borderClassColored = false end
        p.borderGradientEnabled = true
        p.borderGradientDir = (v.dir == "VERTICAL") and "VERTICAL" or "HORIZONTAL"
        p.borderGradientColor = { r = v.er, g = v.eg, b = v.eb }
        p.borderGradientEndMode = v.endMode
        return
    end
    if p.borderGradientEnabled and ns.RF_BorderGradientPainter(p) then p.borderGradientEnabled = false end
    if v.mode == "class" then
        if not p.borderClassColored then p.borderClassColored = true end
    else
        if p.borderClassColored then p.borderClassColored = false end
        p.borderColor = { r = v.r, g = v.g, b = v.b }
        p.borderAlpha = v.a or 1
    end
end

---------------------------------------------------------------------------
--  Page Builder
---------------------------------------------------------------------------
local BORDER_GRADIENT_STYLE_TIP = EllesmereUI.BORDER_GRADIENT_STYLES_TIP

-- The Border Size slot's inline swatches (Gradient | Custom | Class Colored): the
-- gradient swatch opens the gradient picker (EllesmereUI_Widgets_Gradient.lua); the
-- other two pick the mode, a click on the dimmed one switches to it. rgn = the slot.
local function BorderColorSwatches(rgn)
    local env = ns._RFO_OptEnv
    local SGet, SVal, SWrite = env.SGet, env.SVal, env.SWrite
    -- The gradient is the Raid tab's (the Party tab shows it, greyed), and its writes
    -- are for the profile this page was built for (a picker can outlive the page).
    local profile = env.db.profile
    local function GradientLive()
        return env.db.profile == profile and not env.optState._partyCtx
            and ns.RF_BorderGradientPainter(profile) ~= nil
    end
    local function IsClassColored()
        return SVal("borderClassColored", false)
    end
    local function SetColorMode(enabled)
        local snap = EllesmereUI._SOAttribution(rgn)
        env.SSet("borderClassColored", enabled)
        EllesmereUI._settingsChanged = true
        EllesmereUI._NotifySettingWrite(rgn, snap)
        EllesmereUI:RefreshPage()
    end
    local function ClassRGB()
        local c = EllesmereUI.GetClassColor(EllesmereUI._playerClass)
        if c then return c.r, c.g, c.b end
        return 1, 1, 1
    end
    -- Compact Mode's shared outlines draw neither stop in a class color (Class
    -- Colored greys there): the picker's stops show the colors drawn, the Class
    -- chips show the saved mode and say why it does not draw, and the Start's
    -- Class chip is locked there as the row's Class Colored swatch is.
    local function Compact() return ns.RF_CompactOnTab(false) end
    -- English source text: the picker translates a chip's line itself (a built
    -- DisabledTooltip sentence is already translated and no catalog key).
    local function ClassFollows()
        if Compact() then return "Not drawn while Compact Mode is on" end
        return "Follows each unit's class color"
    end
    local function CustomRGB()
        local r, g, b = ns.RF_BaseBorderColor(nil, SGet("borderColor"), 1)
        return r, g, b, 1
    end
    local function ApplyBorder()
        if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
        env.ReloadAndUpdate()
    end
    -- The End stop's chips: borderGradientEndMode (unset = the picked end color),
    -- written for the Raid tab and the profile this page was built for.
    local endModes = EllesmereUI.GradientEndModes(function() return env.db.profile end,
        "borderGradientEndMode", ApplyBorder, { "class" },
        function() if GradientLive() then return profile end end, { class = ClassFollows })
    for i = 1, #endModes do
        local e = endModes[i]
        local own = e.color
        e.color = function()
            if Compact() then return nil end
            return own()
        end
    end
    return {
        { tooltip = "Gradient",
          disabled = function()
              return (env.optState._partyCtx and true or false) or not ns.RF_BorderGradientPainter(env.db.profile)
          end,
          disabledTooltip = function()
              if env.optState._partyCtx then return "Configure gradients on the Raid Frames tab." end
              return BORDER_GRADIENT_STYLE_TIP
          end,
          rawTooltip = true,
          getValue = function() return ns.RF_BorderGradientRGB(env.db.profile) end,
          setValue = function(r, g, b)
              if not GradientLive() then return end
              SWrite("borderGradientColor", { r=r, g=g, b=b })
              env.ReloadAndUpdate()
          end,
          gradientPicker = {
              enabled = function() return env.db.profile.borderGradientEnabled and true or false end,
              setEnabled = function(v)
                  if GradientLive() then env.SSet("borderGradientEnabled", v and true or false) end
              end,
              dir = function()
                  return env.db.profile.borderGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
              end,
              setDir = function(v)
                  if GradientLive() then env.SSet("borderGradientDir", v) end
              end,
              -- As drawn: Compact Mode's outline is the custom color whatever the mode.
              start = function()
                  if IsClassColored() and not Compact() then return ClassRGB() end
                  local r, g, b = ns.RF_BaseBorderColor(nil, SGet("borderColor"), 1)
                  return r, g, b
              end,
              startModes = {
                  { id = "class", label = "Class",
                    on = function() return IsClassColored() and true or false end,
                    set = function()
                        if GradientLive() and not Compact() then env.SSet("borderClassColored", true) end
                    end,
                    color = ClassRGB, follows = ClassFollows },
              },
              startCustom = CustomRGB,
              endModes = endModes,
              setStart = function(r, g, b)
                  if not GradientLive() then return end
                  SWrite("borderColor", { r=r, g=g, b=b })
                  if IsClassColored() then
                      env.SSet("borderClassColored", false)
                      EllesmereUI:RefreshPage()
                  else
                      env.ReloadAndUpdate()
                  end
              end,
              startNote = function()
                  if IsClassColored() then return "Class Colored. Picking a color switches the border to Custom Color." end
              end,
              snapshot = function()
                  return EllesmereUI.KeySnapshot(profile, function()
                      if env.db.profile ~= profile then return end
                      if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
                      env.ReloadAndUpdate()
                  end, "borderGradientEnabled", "borderGradientDir", "borderGradientColor", "borderGradientEndMode",
                      "borderColor", "borderClassColored")
              end,
          } },
        { tooltip = "Custom Color", hasAlpha = true,
          getValue = function() return ns.RF_BaseBorderColor(nil, SGet("borderColor"), SVal("borderAlpha", 1)) end,
          setValue = function(r, g, b, a)
              SWrite("borderColor", { r=r, g=g, b=b })
              SWrite("borderAlpha", a)
              env.ReloadAndUpdate()
          end,
          bindPicker = function()
              local profile = env.db.profile
              local oldColor, oldAlpha = profile.borderColor, profile.borderAlpha
              local lastColor, lastAlpha
              return function(r, g, b, a)
                  if env.db.profile ~= profile or env.optState._partyCtx then return false end
                  lastColor, lastAlpha = { r=r, g=g, b=b }, a
                  SWrite("borderColor", lastColor)
                  SWrite("borderAlpha", lastAlpha)
                  env.ReloadAndUpdate()
              end, function()
                  if profile.borderColor ~= lastColor or profile.borderAlpha ~= lastAlpha then return false end
                  profile.borderColor, profile.borderAlpha = oldColor, oldAlpha
                  if env.db.profile ~= profile then return false end
                  if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
                  env.ReloadAndUpdate()
              end
          end,
          onClick = function(self)
              if IsClassColored() then
                  SetColorMode(false)
              elseif self._eabOrigClick then
                  self._eabOrigClick(self)
              end
          end,
          refreshAlpha = function() return IsClassColored() and 0.3 or 1 end },
        { tooltip = "Class Colored", hasAlpha = false,
          disabled = function() return ns.RF_CompactOnTab(false) end,
          disabledTooltip = "Compact Mode", requireState = "disabled",
          getValue = ClassRGB,
          setValue = function() end,
          onClick = function()
              if not IsClassColored() then SetColorMode(true) end
          end,
          refreshAlpha = function() return IsClassColored() and 1 or 0.3 end },
    }
end

local function BuildMainPage(pageName, parent, yOffset)
    local env = ns._RFO_OptEnv
    local allGrowthOrder, BuildPreviewModeRow, BuildVisualSections, db = env.allGrowthOrder, env.BuildPreviewModeRow, env.BuildVisualSections, env.db
    local growthValues, KeepGrowthPerpendicular, PP, ReloadAndUpdate = env.growthValues, env.KeepGrowthPerpendicular, env.PP, env.ReloadAndUpdate
    local groupGrowthValues, groupGrowthOrder, ReadGroupGrowth = env.groupGrowthValues, env.groupGrowthOrder, env.ReadGroupGrowth
    local SGet, SGetPx, SSet, SVal = env.SGet, env.SGetPx, env.SSet, env.SVal
    local SWrite, optState = env.SWrite, env.optState
    local W = EllesmereUI.Widgets
    local _, h, hdr
    local row

    -- Both Group Growth menus grey out the grid flows while groups are merged,
    -- where they would render as Right (ReadGroupGrowth).
    local function GridFlowOff(v)
        if ns._RFIsGridFlow(v) and SVal("mergeGroups", false) then
            return EllesmereUI.DisabledTooltip("Merge Groups", "disabled")
        end
    end

    -- Center Groups (base and per-tier): the grid flows never center
    -- (ns._RFGroupCentered), read through the runtime's own self-heal, which
    -- renders them as Right in merged mode. Locked in combat: the layout pass
    -- bails there and would not pick the change up afterwards.
    local CENTER_TIP = "Centers the shown groups instead of starting at one edge."
    local CENTER_OFF_TIP = "This option is not available with the Down and then Right group growth."
    local CENTER_OFF_TIP_RD = "This option is not available with the Right and then Down group growth."
    local function EffectiveGroupGrowth(gg)
        local _, eg = ns._RFEffectiveGrowth("DOWN", gg, SVal("mergeGroups", false))
        return eg
    end
    local function IsEffectiveGrid(gg)
        return ns._RFIsGridFlow(EffectiveGroupGrowth(gg))
    end
    local function CenterBlocked(gg)
        if InCombatLockdown() then return true end
        return IsEffectiveGrid(gg)
    end
    -- getGG returns the Group Growth the toggle belongs to (base or tier).
    local function CenterBlockedTip(getGG)
        return function()
            if InCombatLockdown() then return "Unavailable in combat" end
            return EffectiveGroupGrowth(getGG()) == "RIGHTDOWN" and CENTER_OFF_TIP_RD or CENTER_OFF_TIP
        end
    end

    -- Groups Before Wrap (base and per-tier): only the grid flows wrap. Locked
    -- in combat like Center Groups.
    local GRID_OFF_TIP = "This option is only available with the Down and then Right or Right and then Down group growth."
    local function GridSizeBlocked(gg)
        if InCombatLockdown() then return true end
        return not IsEffectiveGrid(gg)
    end
    local function GridSizeBlockedTip()
        return InCombatLockdown() and "Unavailable in combat" or GRID_OFF_TIP
    end

    parent._showRowDivider = true
    local y = yOffset

    y = BuildPreviewModeRow(parent, y)

    -------------------------------------------------------------------
    --  FRAME SIZES
    -------------------------------------------------------------------
    hdr, h = W:SectionHeader(parent, "FRAME SIZES", y); y = y - h
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "RF_RaidFrames" })

    _, h = W:DualRow(parent, y,
        { type="slider", text="20 Man Frame Width", min=40, max=300, step=1,
          getValue=function() return SVal("frameWidth", 72) end,
          setValue=function(v) SSet("frameWidth", v) end },
        { type="slider", text="20 Man Frame Height", min=20, max=150, step=1,
          getValue=function() return SVal("frameHeight", 46) end,
          setValue=function(v) SSet("frameHeight", v) end });  y = y - h

    -- One row per defined custom raid size.
    do
        local CUSTOM_TIERS = { 10, 15, 25, 30, 40 }
        local TIER_LABELS = { [10] = "10 Man", [15] = "15 Man", [25] = "25 Man", [30] = "30 Man", [40] = "40 Man" }
        local overrides = db.profile.raidSizeOverrides
        local CLOSE_ICON    = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png"
        -- The raid preview redraws while it draws this size (Preview Size).
        local function RedrawTierPreview(tier)
            if ns._pvTierKey == tier and ns.previewActive() then
                ns.ShowPreview()
                if ns._pvBuffTicker then ns.StopPvBuffTicker(); ns.StartPvBuffTicker() end
            end
        end

        for _, tier in ipairs(CUSTOM_TIERS) do
            if ns._RFAddedSize(overrides, tier) then
                local tierLabel = TIER_LABELS[tier]
                local sizeRow
                sizeRow, h = W:DualRow(parent, y,
                    { type="slider", text=tierLabel .. " Frame Width", min=40, max=300, step=1,
                      getValue=function()
                          local ov = db.profile.raidSizeOverrides
                          return ov and ov[tier] and ov[tier].width or SVal("frameWidth", 72)
                      end,
                      setValue=function(v)
                          local ovs = ns._EnsureRaidSizeOverrides()
                          if not ovs[tier] then
                              ovs[tier] = { width = v, height = db.profile.frameHeight or 60 }
                          else
                              ovs[tier].width = v
                          end
                          RedrawTierPreview(tier)
                          if ns._ResizeButtons then
                              local num = GetNumGroupMembers()
                              if num > 0 then
                                  local w, h = ns._GetRaidSizeFrameDimensions(num)
                                  ns._ResizeButtons(w, h)
                              end
                          end
                          -- Full reload on drag end applies indicator scaling.
                          if not EllesmereUI._sliderDragging then
                              ReloadAndUpdate()
                          end
                      end },
                    { type="slider", text=tierLabel .. " Frame Height", min=20, max=150, step=1,
                      getValue=function()
                          local ov = db.profile.raidSizeOverrides
                          return ov and ov[tier] and ov[tier].height or SVal("frameHeight", 46)
                      end,
                      setValue=function(v)
                          local ovs = ns._EnsureRaidSizeOverrides()
                          if not ovs[tier] then
                              ovs[tier] = { width = db.profile.frameWidth or 125, height = v }
                          else
                              ovs[tier].height = v
                          end
                          RedrawTierPreview(tier)
                          if ns._ResizeButtons then
                              local num = GetNumGroupMembers()
                              if num > 0 then
                                  local w, h = ns._GetRaidSizeFrameDimensions(num)
                                  ns._ResizeButtons(w, h)
                              end
                          end
                          -- Full reload on drag end applies indicator scaling.
                          if not EllesmereUI._sliderDragging then
                              ReloadAndUpdate()
                          end
                      end });  y = y - h

                if not EllesmereUI._prebuilding then
                    local closeBtn = CreateFrame("Button", nil, sizeRow)
                    closeBtn:SetSize(18, 18)
                    -- Left of the row, centered where a 24 px glyph 5 px off its edge would be.
                    closeBtn:SetPoint("CENTER", sizeRow, "LEFT", -17, 0)
                    closeBtn:SetFrameLevel(sizeRow:GetFrameLevel() + 5)
                    closeBtn:SetAlpha(0.45)
                    local closeTex = closeBtn:CreateTexture(nil, "OVERLAY")
                    closeTex:SetAllPoints()
                    closeTex:SetTexture(CLOSE_ICON)
                    closeBtn:SetScript("OnEnter", function(self)
                        self:SetAlpha(0.7)
                        EllesmereUI.ShowWidgetTooltip(self, "Remove " .. tierLabel .. " size")
                    end)
                    closeBtn:SetScript("OnLeave", function(self)
                        self:SetAlpha(0.45)
                        EllesmereUI.HideWidgetTooltip()
                    end)
                    closeBtn:SetScript("OnClick", function()
                        local u = EllesmereUI._UndoDoBegin(sizeRow._leftRegion, nil, nil, true, ReloadAndUpdate)
                        local ovs = db.profile.raidSizeOverrides
                        if ovs then
                            ovs[tier] = nil
                            -- Conversion markers (_topLeftAnchored/_cornerAnchored) always stay in the table; only tier TABLES count as content.
                            local anyTier = false
                            for _, o in pairs(ovs) do
                                if type(o) == "table" then anyTier = true; break end
                            end
                            if not anyTier then
                                db.profile.raidSizeOverrides = nil
                            end
                        end
                        if u then EllesmereUI._UndoEnd(u) end
                        ReloadAndUpdate()
                        EllesmereUI:RefreshPage(true)
                    end)
                end

                -- X/Y offset cog on the width slider.
                do
                    local rgn = sizeRow._leftRegion
                    local function EnsureTierOv()
                        local ovs = ns._EnsureRaidSizeOverrides()
                        if not ovs[tier] then
                            ovs[tier] = { width = db.profile.frameWidth or 125, height = db.profile.frameHeight or 60 }
                        end
                        return ovs[tier]
                    end
                    local function TierGroupGrowth()
                        local ovs = db.profile.raidSizeOverrides
                        return ovs and ovs[tier] and ovs[tier].groupGrowth
                            or db.profile.groupGrowth or "RIGHT"
                    end
                    local function TierGrowthChanged()
                        -- ReloadAndUpdate reloads the live frames (including the growth-corner anchor) AND redraws the preview, so the two never diverge.
                        ReloadAndUpdate()
                    end
                    -- Custom switch boundary per tier (consumed by
                    -- ns._RFResolveTierOverride): lower tiers set the highest
                    -- count they cover, upper tiers the count they engage at.
                    -- Every upper tier may engage from 21: a raid with no 25
                    -- Man size can still have its 30 or 40 Man take over
                    -- there (the largest added size reached wins).
                    local TIER_BOUNDS = {
                        [10] = { key = "sizeCap", label = "Covers Up To", def = 10, min = 5,  max = 14 },
                        [15] = { key = "sizeCap", label = "Covers Up To", def = 15, min = 11, max = 19 },
                        [25] = { key = "sizeMin", label = "Switch At", def = 21, min = 21, max = 30,
                                 tip = "Group size where this replaces the 20 Man layout." },
                        [30] = { key = "sizeMin", label = "Switch At", def = 26, min = 21, max = 40,
                                 tip = "Group size where this replaces the layouts of smaller raid sizes." },
                        [40] = { key = "sizeMin", label = "Switch At", def = 31, min = 21, max = 40,
                                 tip = "Group size where this replaces the layouts of smaller raid sizes." },
                    }
                    local tb = TIER_BOUNDS[tier]
                    local function TierCustomScaleOff()
                        local ov = db.profile.raidSizeOverrides
                        return not (ov and ov[tier] and ov[tier].customIconScale)
                    end
                    EllesmereUI.BuildInlineCog(rgn, {
                        title = EllesmereUI.Lf("%1$s Options", EllesmereUI.L(tierLabel)),
                        rows = {
                            { type="slider", label=tb.label, min=tb.min, max=tb.max, step=1,
                              tooltip=tb.tip,
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier][tb.key] or tb.def
                              end,
                              set=function(v)
                                  EnsureTierOv()[tb.key] = v
                                  -- Re-resolves the live tier against the new boundary.
                                  ReloadAndUpdate()
                              end },
                            { type="dropdown", label="Group Growth",
                              values=groupGrowthValues, order=groupGrowthOrder,
                              itemDisabled=GridFlowOff,
                              undoDeep=true,   -- merged: the other axis may turn with it
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ReadGroupGrowth(
                                      ov and ov[tier] and ov[tier].groupGrowth
                                      or db.profile.groupGrowth or "RIGHT")
                              end,
                              set=function(v)
                                  -- Separated groups allow every combination (see
                                  -- the main LAYOUT dropdowns); merged needs this
                                  -- tier's effective Unit Growth kept perpendicular.
                                  local ov = EnsureTierOv()
                                  ov.groupGrowth = v
                                  if SVal("mergeGroups", false) then
                                      local ovs = db.profile.raidSizeOverrides
                                      KeepGrowthPerpendicular(v,
                                          function() return (ovs and ovs[tier] and ovs[tier].unitGrowth) or db.profile.unitGrowth or "DOWN" end,
                                          function(nv) ov.unitGrowth = nv end)
                                  end
                                  TierGrowthChanged()
                              end },
                            { type="toggle", label="Center Groups", tooltip=CENTER_TIP,
                              get=function()
                                  local ovs = db.profile.raidSizeOverrides
                                  local o = ovs and ovs[tier]
                                  if o and o.groupGrowthCentered ~= nil then return o.groupGrowthCentered end
                                  return db.profile.groupGrowthCentered == true
                              end,
                              set=function(v)
                                  if InCombatLockdown() then return end
                                  EnsureTierOv().groupGrowthCentered = v
                                  TierGrowthChanged()
                              end,
                              disabled=function() return CenterBlocked(TierGroupGrowth()) end,
                              disabledTooltip=CenterBlockedTip(TierGroupGrowth), rawTooltip=true },
                            { type="slider", label="Groups Before Wrap", min=1, max=7, step=1,
                              get=function()
                                  local ovs = db.profile.raidSizeOverrides
                                  return ns._RFGridSize(ovs and ovs[tier])
                              end,
                              set=function(v)
                                  if InCombatLockdown() then return end
                                  EnsureTierOv().groupGridSize = v
                                  TierGrowthChanged()
                              end,
                              disabled=function() return GridSizeBlocked(TierGroupGrowth()) end,
                              disabledTooltip=GridSizeBlockedTip, rawTooltip=true },
                            { type="dropdown", label="Unit Growth",
                              values=growthValues, order=allGrowthOrder,
                              undoDeep=true,
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier].unitGrowth or db.profile.unitGrowth or "DOWN"
                              end,
                              set=function(v)
                                  local ov = EnsureTierOv()
                                  ov.unitGrowth = v
                                  if SVal("mergeGroups", false) then
                                      local ovs = db.profile.raidSizeOverrides
                                      KeepGrowthPerpendicular(v,
                                          function() return (ovs and ovs[tier] and ovs[tier].groupGrowth) or db.profile.groupGrowth or "RIGHT" end,
                                          function(nv) ov.groupGrowth = nv end)
                                  end
                                  TierGrowthChanged()
                              end },
                            { type="slider", label="X Offset", min=-1000, max=1000, step=1,
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier].offsetX or 0
                              end,
                              set=function(v)
                                  EnsureTierOv().offsetX = v
                                  -- Update BOTH: live frames (cheap per-tick corner re-anchor) and the preview when it draws this size.
                                  if ns._ApplyTierOffset then ns._ApplyTierOffset() end
                                  RedrawTierPreview(tier)
                              end },
                            { type="slider", label="Y Offset", min=-1000, max=1000, step=1,
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier].offsetY or 0
                              end,
                              set=function(v)
                                  EnsureTierOv().offsetY = v
                                  -- Update BOTH: live frames (cheap per-tick corner re-anchor) and the preview when it draws this size.
                                  if ns._ApplyTierOffset then ns._ApplyTierOffset() end
                                  RedrawTierPreview(tier)
                              end },
                            { type="toggle", label="Custom Icon Scale",
                              tooltip="Override Auto Resize Icons with fixed scale percentages for this raid size.",
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier].customIconScale == true or false
                              end,
                              set=function(v)
                                  EnsureTierOv().customIconScale = v and true or nil
                                  RedrawTierPreview(tier)
                                  ReloadAndUpdate()
                              end },
                            { type="slider", label="Tracked Buffs Scale", min=40, max=200, step=5,
                              tooltip="Scale percentage for Buff Manager indicators at this raid size.",
                              disabled=TierCustomScaleOff, disabledTooltip="Custom Icon Scale",
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier].bmScale or 100
                              end,
                              set=function(v)
                                  EnsureTierOv().bmScale = v
                                  RedrawTierPreview(tier)
                                  if not EllesmereUI._sliderDragging then
                                      ReloadAndUpdate()
                                  end
                              end },
                            { type="slider", label="Indicators & Auras Scale", min=40, max=200, step=5,
                              tooltip="Scale percentage for debuffs, icons, and text at this raid size.",
                              disabled=TierCustomScaleOff, disabledTooltip="Custom Icon Scale",
                              get=function()
                                  local ov = db.profile.raidSizeOverrides
                                  return ov and ov[tier] and ov[tier].indicatorScale or 100
                              end,
                              set=function(v)
                                  EnsureTierOv().indicatorScale = v
                                  RedrawTierPreview(tier)
                                  if not EllesmereUI._sliderDragging then
                                      ReloadAndUpdate()
                                  end
                              end },
                        },
                    })
                end
            end
        end

        -- Add Custom Raid Size | Auto Resize Indicators. Offered tiers exclude the already-added ones.
        local availableTiers = {}
        local availableValues = { _select = "Select Raid Size" }
        local availableOrder = { "_select" }
        for _, tier in ipairs(CUSTOM_TIERS) do
            if not ns._RFAddedSize(overrides, tier) then
                availableTiers[#availableTiers + 1] = tier
                availableValues[tostring(tier)] = TIER_LABELS[tier]
                availableOrder[#availableOrder + 1] = tostring(tier)
            end
        end

        -- Auto Resize Icons: checkbox dropdown, pure VIEW (no migration) over autoResizeIndicators ("Indicators & Auras") and autoResizeTrackedBuffs ("Tracked Buffs"). Tracked Buffs defaults on.
        local autoResizeRow
        local autoResizeSlot = { type="dropdown", text="Auto Resize Icons",
            values={ __placeholder = "All" }, order={ "__placeholder" },
            getValue=function() return "__placeholder" end,
            setValue=function() end }
        if #availableTiers > 0 then
            autoResizeRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Add Custom Raid Size",
                  tooltip="Sets custom frame sizing for a raid size. Resizes after combat, not during it.",
                  values=availableValues, order=availableOrder,
                  getValue=function() return "_select" end,
                  setValue=function(v)
                      local tier = tonumber(v)
                      if not tier then return end
                      -- Its own undo step: the getter always reads _select, so the dropdown's step sees no change.
                      local u = EllesmereUI._UndoDoBegin(autoResizeRow._leftRegion, nil, nil, true, ReloadAndUpdate)
                      local ovs = ns._EnsureRaidSizeOverrides()
                      -- Seed from the current 20 man size.
                      ovs[tier] = {
                          width = db.profile.frameWidth or 125,
                          height = db.profile.frameHeight or 60,
                      }
                      if u then EllesmereUI._UndoEnd(u) end
                      ReloadAndUpdate()
                      EllesmereUI:RefreshPage(true)
                  end },
                autoResizeSlot);  y = y - h
        else
            -- All tiers added: only Auto Resize Icons remains.
            autoResizeRow, h = W:DualRow(parent, y,  -- eui-style: allow dualrow-left-gap (the checkbox dropdown below overlays the right region)
                { type="label", text="" },
                autoResizeSlot);  y = y - h
        end
        -- Compare Profiles: the sizes only the other profile has. One this profile
        -- has is compared by its own rows above.
        if #availableTiers > 0 and EllesmereUI.CompareItems then
            EllesmereUI.CompareItems(autoResizeRow._leftRegion, "Add Custom Raid Size", function()
                local out = {}
                for _, tier in ipairs(availableTiers) do
                    local ov = ns._RFAddedSize(db.profile.raidSizeOverrides, tier)
                    if ov then
                        out[#out + 1] = { key = tier, text = TIER_LABELS[tier], value = true, copy = ov,
                            chip = (ov.width or SVal("frameWidth", 72)) .. " x " .. (ov.height or SVal("frameHeight", 46)) }
                    end
                end
                return out
            end, function(tier, ov)
                if ov then ns._EnsureRaidSizeOverrides()[tier] = ov
                elseif db.profile.raidSizeOverrides then db.profile.raidSizeOverrides[tier] = nil end
                ReloadAndUpdate()
            end)
        end
        -- Overlay the checkbox dropdown onto the right region, mirroring the "Hover Borders" conversion pattern.
        local arKeyMap = { indicators = "autoResizeIndicators", trackedBuffs = "autoResizeTrackedBuffs" }
        local arItems = {
            { key = "indicators",   label = "Indicators & Auras" },
            { key = "trackedBuffs", label = "Tracked Buffs" },
        }
        local function ARGet(k)
            -- Tracked Buffs defaults on, Indicators & Auras off.
            if k == "trackedBuffs" then return SVal(arKeyMap[k], true) end
            return SVal(arKeyMap[k], false)
        end
        EllesmereUI.CompareCheckItems(autoResizeRow._rightRegion, "Auto Resize Icons", arItems, ARGet)
        if not EllesmereUI._prebuilding then
            local rightRgn = autoResizeRow._rightRegion
            if rightRgn._control then rightRgn._control:Hide() end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rightRgn, 170, rightRgn:GetFrameLevel() + 2,
                arItems, ARGet,
                function(k, v) SSet(arKeyMap[k], v) end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rightRgn, "RIGHT", -20, 0)
            rightRgn._control = cbDD
            -- the summary follows a write from outside the menu (undo, a Compare import)
            if type(cbDDRefresh) == "function" then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
        end
    end

    -------------------------------------------------------------------
    --  FRAME DISPLAY
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "FRAME DISPLAY", y); y = y - h
    -- Stock styles: the stock frame edge stands in for the EllesmereUI
    -- border (its style/size row hides; the hover border stays).
    if EllesmereUI.BlizzStyle then y = EllesmereUI.BlizzStyle.Note(parent, y, "raidframes") end
    local function StockGate(cfg)
        if EllesmereUI.BlizzStyle then return EllesmereUI.BlizzStyle.Gate("raidframes", cfg) end
        return cfg
    end

    -- Compact Mode (Frame Spacing cog) and Grid Mode (Group Spacing cog) use one
    -- pixel, so the slider each replaces greys out while it is in effect; the saved
    -- value comes back when it is off.
    local spacingRow
    spacingRow, h = W:DualRow(parent, y,
        { type="slider", pixel=true, text="Frame Spacing", min=-5, max=50, step=1,
          disabled=function() return ns.RF_CompactOn(db.profile, false) end,
          disabledTooltip="Compact Mode", requireState="disabled",
          getValue=function() return SVal("cellSpacing", 2) end,
          setValue=function(v) SSet("cellSpacing", v) end },
        { type="slider", pixel=true, text="Group Spacing", min=-5, max=50, step=1,
          disabled=function() return ns.RF_GridOn(db.profile) end,
          disabledTooltip="Grid Mode", requireState="disabled",
          getValue=function() return SVal("groupSpacing", 8) end,
          setValue=function(v) SSet("groupSpacing", v) end });  y = y - h
    do
        -- A mode that is on stays reachable, so it can always be turned off.
        local COMPACT_TIP = "This option requires a Pixels or Pixels Textured border above size 0 on the EllesmereUI look."
        local function CompactBlocked()
            return not db.profile.raidCompactMode and not ns.RF_CompactEligible(db.profile)
        end
        local function GridBlocked()
            return not db.profile.raidGridMode and not ns.RF_CompactOn(db.profile, false)
        end
        EllesmereUI.BuildInlineCog(spacingRow._leftRegion, { title = "Frame Spacing",
            disabled = CompactBlocked, disabledTooltip = COMPACT_TIP, rows = {
            { type="toggle", label="Compact Mode",
              tooltip="Joins each group's frames into one bordered block.",
              get=function() return db.profile.raidCompactMode == true end,
              set=function(v)
                  if v and not ns.RF_CompactEligible(db.profile) then return end
                  db.profile.raidCompactMode = v
                  ReloadAndUpdate(); EllesmereUI:RefreshPage()
              end,
              disabled=CompactBlocked, disabledTooltip=COMPACT_TIP },
        } })
        -- Extra Row Spacing: only the grid flows have rows of groups, on the
        -- base growth or on any size tier's (IsEffectiveGrid: Merge Groups
        -- renders them as Right). Grid Mode joins the groups, so none there.
        local function RowSpacingBlocked()
            local p = db.profile
            if ns.RF_GridOn(p) then return true end
            if IsEffectiveGrid(p.groupGrowth) then return false end
            local tiers = p.raidSizeOverrides
            if tiers then
                for tier in pairs(tiers) do
                    local ov = ns._RFAddedSize(tiers, tier)
                    if ov and IsEffectiveGrid(ov.groupGrowth) then return false end
                end
            end
            return true
        end
        -- The cog opens while either of its rows can be used.
        local function SpacingCogBlocked() return GridBlocked() and RowSpacingBlocked() end
        EllesmereUI.BuildInlineCog(spacingRow._rightRegion, { title = "Group Spacing",
            disabled = SpacingCogBlocked, rawTooltip = true,
            disabledTooltip = "This option requires Compact Mode, or the Down and then Right or Right and then Down group growth.",
            rows = {
            { type="slider", pixel=true, label="Extra Row Spacing", min=0, max=50, step=1,
              tooltip="Adds vertical space between rows of groups only.",
              get=function() return db.profile.groupRowSpacing or 0 end,
              set=function(v) SSet("groupRowSpacing", v) end,
              disabled=RowSpacingBlocked, requireState="disabled",
              disabledTooltip=function() return ns.RF_GridOn(db.profile) and "Grid Mode" or GRID_OFF_TIP end,
              rawTooltip=function() return not ns.RF_GridOn(db.profile) end },
            { type="toggle", label="Grid Mode",
              tooltip="Joins the raid groups into one grid.",
              get=function() return db.profile.raidGridMode == true end,
              set=function(v)
                  if v and not ns.RF_CompactOn(db.profile, false) then return end
                  db.profile.raidGridMode = v
                  ReloadAndUpdate(); EllesmereUI:RefreshPage()
              end,
              disabled=GridBlocked, disabledTooltip="Compact Mode" },
        } })
    end

    -- Border Style (+ options cog) | Border Size (+ Border swatches). Mirrors Unit Frames: ONE border recolored by state (hover/target), full SharedMedia support. Hover/Target swatches live on the row below.
    local bdrTexValues, bdrTexOrder = EllesmereUI.GetBorderTextureDropdown()
    local borderStyleRow
    borderStyleRow, h = W:DualRow(parent, y,
        StockGate({ type="dropdown", text="Border Style", values=bdrTexValues, order=bdrTexOrder,
          getValue=function() return SGet("borderTexture") or "solid" end,
          setValue=function(v)
              ns.RFO_PickBorderStyle(SWrite, function() return SGetPx("borderSizePx", "borderSize") end, v)
              -- Rebuild: the offset row below exists only for a textured style.
              ReloadAndUpdate(); EllesmereUI:RefreshPage(true)
          end }),
        -- Exact pixel size: borderSize keeps its step, borderSizePx the pixels.
        StockGate(EllesmereUI.BorderPxSliderCfg({ trackWidth=120,
          getStep=function() return SVal("borderSize", 1) end,
          setStep=function(v) SWrite("borderSize", v) end,
          getTex=function() return SGet("borderTexture") or "solid" end,
          getPx=function() return SGetPx("borderSizePx", "borderSize") end,
          setPx=function(v) SWrite("borderSizePx", v) end,
          apply=ReloadAndUpdate })));  y = y - h
    do
        local rgn = borderStyleRow._leftRegion
        local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
            title = "Border Options",
            rows = {
                { type="slider", label="Shift X", min=-10, max=10, step=1,
                  get=function()
                      local v = SGet("borderTextureShiftX"); if v then return v end
                      local _, _, dsx = EllesmereUI.GetBorderDefaults("unitframes", SGet("borderTexture") or "solid", SVal("borderSize", 1))
                      return dsx
                  end,
                  set=function(v) SSet("borderTextureShiftX", v) end },
                { type="slider", label="Shift Y", min=-10, max=10, step=1,
                  get=function()
                      local v = SGet("borderTextureShiftY"); if v then return v end
                      local _, _, _, dsy = EllesmereUI.GetBorderDefaults("unitframes", SGet("borderTexture") or "solid", SVal("borderSize", 1))
                      return dsy
                  end,
                  set=function(v) SSet("borderTextureShiftY", v) end },
                { type="toggle", label="Show Behind",
                  get=function() return SVal("borderBehind", false) end,
                  set=function(v) SSet("borderBehind", v) end },
            },
        })
        if not EllesmereUI._prebuilding then
            local function UpdateCogVis()
                local tex = SGet("borderTexture") or "solid"
                if tex == "solid" then cogBtn:Hide() else cogBtn:Show() end
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
            UpdateCogVis()
        end
    end
    do
        local rgn = borderStyleRow._rightRegion
        -- Corner Radius (EllesmereUI_RoundedCorners.lua): an inline cog beside
        -- the control, the Border swatches left of it.
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Corner Radius", tip = "Corner Radius",
            disabled = function() return not EllesmereUI.RoundedStyleOK(SGet("borderTexture")) end,
            disabledTooltip = "This option requires the Solid, Glow or Shadow border style.",
            rows = EllesmereUI.RoundedCornerRows({
                { type = "slider", label = "Corner Radius", min = 0, max = EllesmereUI.ROUNDED_MAX_RADIUS, step = 1,
                  get = function() return SVal("cornerRadius", 0) end,
                  set = function(v) SSet("cornerRadius", v) end },
            }, function() return SGet("cornerMask") end, function(v) SSet("cornerMask", v) end),
        })
        EllesmereUI.BuildInlineSwatches(rgn, BorderColorSwatches(rgn))
    end

    -- Width Offset | Height Offset: the textured edge's outward offsets as their
    -- own row, present only while a textured style is selected (the Border Style
    -- setter rebuilds the page). Each slider shows what is drawn: the override,
    -- else the unitframes registry default for the step (scaled to a set exact
    -- size), and clears the override when a click lands on that default, so the
    -- per-texture defaults keep seeding. Reads and writes go through the party
    -- twin helpers exactly as the cog rows did.
    local bdrTex = SGet("borderTexture")
    if bdrTex and bdrTex ~= "" and bdrTex ~= "solid" then
        -- Party tab: a cleared party override inherits the RAID override, not the
        -- texture default, so a click on the default pins it explicitly whenever
        -- the raid holds one (else the party slider could never reach it). The pin
        -- is the default as drawn: scaled to a set exact size, as nil draws it.
        local function SetOffset(key, v, isY)
            SWrite(key, v)
            if v == nil and SGet(key) ~= nil then
                local tex, step = SGet("borderTexture") or "solid", SVal("borderSize", 1)
                local dx, dy = EllesmereUI.GetBorderDefaults("unitframes", tex, step)
                local px = EllesmereUI.BorderPx(SGetPx("borderSizePx", "borderSize"), step, tex)
                if px then
                    local PPg, EM = EllesmereUI.PP, EllesmereUI.BORDER_EDGE_MAP
                    local f = (px * PPg.mult) / (EM[step] or EM[1])
                    dx, dy = PPg.Snap(dx * f), PPg.Snap(dy * f)
                end
                if isY then SWrite(key, dy) else SWrite(key, dx) end
            end
        end
        local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
            addonKey = "unitframes",
            getTex = function() return SGet("borderTexture") or "solid" end,
            getStep = function() return SVal("borderSize", 1) end,
            getSizeKey = function() return SVal("borderSize", 1) end,
            getPx = function() return SGetPx("borderSizePx", "borderSize") end,
            getX = function() return SGet("borderTextureOffset") end,
            setX = function(v) SetOffset("borderTextureOffset", v, false) end,
            getY = function() return SGet("borderTextureOffsetY") end,
            setY = function(v) SetOffset("borderTextureOffsetY", v, true) end,
            apply = ReloadAndUpdate })
        _, h = W:DualRow(parent, y, StockGate(ocfgL), StockGate(ocfgR));  y = y - h
    end

    -- Show When Solo | Hover Borders: which highlight states are active. Disabling one skips that recolor entirely and the frame keeps its normal border. Hover + Target swatches are inline here.
    local hoverBordersRow
    hoverBordersRow, h = W:DualRow(parent, y,
        { type="toggle", text="Show When Solo",
          -- Disabled only while Party's is the ONE that is on: a profile holding both
          -- flags (older profile, override swap, import) shows the player twice, and
          -- each toggle must stay clickable to switch itself off.
          disabled=function() return db.profile.partyShowWhenSolo and not db.profile.showWhenSolo end,
          disabledTooltip="Party Frames Show When Solo", requireState="disabled",
          getValue=function() return SVal("showWhenSolo", false) end,
          setValue=function(v)
              SSet("showWhenSolo", v)
              if ns.UpdateVisibility then ns.UpdateVisibility() end
              if ns._UpdatePartyVisibility then ns._UpdatePartyVisibility() end
              EllesmereUI:RefreshPage()
          end },
        { type="dropdown", text="Hover Borders",
          values={ __placeholder = "All" }, order={ "__placeholder" },
          getValue=function() return "__placeholder" end,
          setValue=function() end });  y = y - h
    do
        local rightRgn = hoverBordersRow._rightRegion
        local UpdateHBSwatchVis  -- forward declare; assigned after swatches
        local cbDD
        local hbItems = {
            { key = "hover",  label = "Hover Border" },
            { key = "target", label = "Target Border" },
        }
        local hbKeyMap = { hover = "hoverBorderEnabled", target = "targetBorderEnabled" }
        local function HBGet(k) return SVal(hbKeyMap[k], true) end
        -- Compare Profiles reads the boxes here; the dropdown lends its setter.
        EllesmereUI.CompareCheckItems(rightRgn, "Hover Borders", hbItems, HBGet)
        if not EllesmereUI._prebuilding then
            if rightRgn._control then rightRgn._control:Hide() end
            local cbDDRefresh
            cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rightRgn, 170, rightRgn:GetFrameLevel() + 2,
                hbItems,
                HBGet,
                function(k, v)
                    SSet(hbKeyMap[k], v)
                    if UpdateHBSwatchVis then UpdateHBSwatchVis() end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rightRgn, "RIGHT", -20, 0)
            rightRgn._control = cbDD
            rightRgn._lastInline = nil
            -- the summary follows a write from outside the menu (undo, a Compare import)
            if type(cbDDRefresh) == "function" then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
        end

        -- Highlight thickness when borderless or compact; a drawn individual border is recolored.
        -- Exact pixel sizes (hover/targetBorderSizePx beside the steps) in the frame's
        -- border style; under a stock style the hover border draws solid, so the
        -- slider reads and writes against Solid there. The floor stays at 1.
        local function HlTex()
            if (ns.RF_Stock and ns.RF_Stock())
                or ns.RF_CompactOnTab(optState._partyCtx) then return "solid" end
            return SGet("borderTexture") or "solid"
        end
        local hoverPx = EllesmereUI.BorderPxSliderCfg({
            getStep=function() return SVal("hoverBorderSize", 1) end,
            setStep=function(v) SWrite("hoverBorderSize", v) end,
            getTex=HlTex,
            getPx=function() return SGetPx("hoverBorderSizePx", "hoverBorderSize") end,
            setPx=function(v) SWrite("hoverBorderSizePx", v) end,
            apply=ReloadAndUpdate })
        local targetPx = EllesmereUI.BorderPxSliderCfg({
            getStep=function() return SVal("targetBorderSize", 1) end,
            setStep=function(v) SWrite("targetBorderSize", v) end,
            getTex=HlTex,
            getPx=function() return SGetPx("targetBorderSizePx", "targetBorderSize") end,
            setPx=function(v) SWrite("targetBorderSizePx", v) end,
            apply=ReloadAndUpdate })
        local hlCog = EllesmereUI.BuildInlineCog(rightRgn, {
            title = "Highlight Border",
            rows = {
                { type="slider", label="Hover Border Size", min=1, max=hoverPx.max, step=1,
                  tooltip=hoverPx.tooltip,
                  get=hoverPx.getValue, set=hoverPx.setValue },
                { type="slider", label="Target Border Size", min=1, max=targetPx.max, step=1,
                  tooltip=targetPx.tooltip,
                  -- Stock styles draw the stock selection ring instead.
                  disabled=function() return ns.RF_Stock and ns.RF_Stock() end,
                  disabledTooltip=EllesmereUI.BlizzStyle and EllesmereUI.BlizzStyle.Label("raidframes") or nil, requireState="disabled",
                  get=targetPx.getValue, set=targetPx.setValue },
            },
        })

        local hoverBorderColorGet = function()
            local c = SGet("hoverBorderColor") or { r = 1, g = 1, b = 1 }
            return c.r, c.g, c.b, SVal("hoverBorderAlpha", 1)
        end
        local hoverBorderColorSet = function(r, g, b, a)
            SWrite("hoverBorderColor", { r=r, g=g, b=b }); SWrite("hoverBorderAlpha", a); ReloadAndUpdate()
        end
        EllesmereUI.PrebuildSwatchCapture(rightRgn, hoverBorderColorGet, hoverBorderColorSet, true, "Hover")
        local targetBorderColorGet = function()
            local c = SGet("targetBorderColor") or { r = 1, g = 1, b = 1 }
            return c.r, c.g, c.b, SVal("targetBorderAlpha", 1)
        end
        local targetBorderColorSet = function(r, g, b, a)
            SWrite("targetBorderColor", { r=r, g=g, b=b }); SWrite("targetBorderAlpha", a); ReloadAndUpdate()
        end
        EllesmereUI.PrebuildSwatchCapture(rightRgn, targetBorderColorGet, targetBorderColorSet, true, "Target")
        if not EllesmereUI._prebuilding then
            -- Hover sits nearest the cog (the dropdown while the cog is hidden),
            -- Target to its left.
            local lvl = hoverBordersRow:GetFrameLevel() + 3
            local hoverSwatch, updHover = EllesmereUI.BuildColorSwatch(
                rightRgn, lvl,
                hoverBorderColorGet,
                hoverBorderColorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
            hoverSwatch:SetPoint("RIGHT", rightRgn._lastInline or rightRgn._control, "LEFT", -8, 0)
            local hoverAnchor = rightRgn._lastInline or rightRgn._control  -- memo: what Hover hangs from
            rightRgn._lastInline = hoverSwatch
            hoverSwatch:SetScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(hoverSwatch, "Hover") end)
            EllesmereUI.NameCaptureAccessor(rightRgn, hoverBorderColorGet, "Hover")
            hoverSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            local targetSwatch, updTarget = EllesmereUI.BuildColorSwatch(
                rightRgn, lvl,
                targetBorderColorGet,
                targetBorderColorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
            targetSwatch:SetPoint("RIGHT", rightRgn._lastInline, "LEFT", -8, 0)
            rightRgn._lastInline = targetSwatch
            targetSwatch:SetScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(targetSwatch, "Target") end)
            EllesmereUI.NameCaptureAccessor(rightRgn, targetBorderColorGet, "Target")
            targetSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            -- Stock styles: the stock selection ring carries its own color.
            local targetBlocked = EllesmereUI.BlizzStyle
                and EllesmereUI.BlizzStyle.BlockInline("raidframes", targetSwatch) or false

            local function UpdateHLCogVis()
                -- Under a stock style the EllesmereUI border is stood down, so
                -- the hover border draws on its own at this size.
                local bs = (ns.RF_Stock and ns.RF_Stock()) and 0 or SVal("borderSize", 1)
                if bs > 0 and not ns.RF_CompactOnTab(optState._partyCtx) then
                    hlCog:Hide()
                else hlCog:Show() end
                -- The swatches close up on the dropdown while the cog is hidden.
                local anchor = hlCog:IsShown() and hlCog or cbDD
                if anchor ~= hoverAnchor then
                    hoverAnchor = anchor
                    hoverSwatch:ClearAllPoints()
                    hoverSwatch:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
                end
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateHLCogVis)
            UpdateHLCogVis()

            -- Gray a swatch when its border state is off but keep it clickable so the color can be pre-set (matches the Heal Prediction swatch).
            UpdateHBSwatchVis = function()
                hoverSwatch:SetAlpha(SVal("hoverBorderEnabled", true) and 1 or 0.3)
                targetSwatch:SetAlpha((not targetBlocked and SVal("targetBorderEnabled", true)) and 1 or 0.3)
            end
            EllesmereUI.RegisterWidgetRefresh(function() updHover(); updTarget(); UpdateHBSwatchVis() end)
            UpdateHBSwatchVis()
        end
    end

    -------------------------------------------------------------------
    --  LAYOUT
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h

    -- Group Growth | Unit Growth: separated groups (Merge Groups off) support every
    -- combination of the two axes (6 Group Growth values x 4 Unit Growth ones), but
    -- merged mode's single Blizzard flat header can only make its column direction
    -- perpendicular to Unit Growth, so a same-axis pair -- and the two-axis grid
    -- flows, which it renders as a plain RIGHT run (see ReadGroupGrowth in
    -- EUI_RaidFrames_Options.lua) -- gets silently reinterpreted (see the colAnchor
    -- comment in EUI_RaidFrames_Layout.lua)
    -- -- KeepGrowthPerpendicular bumps the other axis instead. A base edit can also
    -- leave a per-tier override same-axis (an override that only set one axis
    -- inherits the other from base), so fix those up too.
    local function FixTierOverridesPerpendicular()
        local overrides = db.profile.raidSizeOverrides
        if type(overrides) ~= "table" then return end
        for _, ov in pairs(overrides) do
            if type(ov) == "table" then
                KeepGrowthPerpendicular(ov.groupGrowth or SVal("groupGrowth", "RIGHT"),
                    function() return ov.unitGrowth or SVal("unitGrowth", "DOWN") end,
                    function(nv) ov.unitGrowth = nv end)
            end
        end
    end

    -- While merged a pick can turn the other axis too (here and in the size
    -- overrides): undo puts all of it back.
    local growthRow
    growthRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Group Growth", values=groupGrowthValues, order=groupGrowthOrder,
          disabledValues=GridFlowOff,
          undoDeep=true, undoCogShallow=true, undoAfter=function() ReloadAndUpdate() end,
          getValue=function() return ReadGroupGrowth(SVal("groupGrowth", "RIGHT")) end,
          setValue=function(v)
              db.profile.groupGrowth = v
              if SVal("mergeGroups", false) then
                  KeepGrowthPerpendicular(v,
                      function() return SVal("unitGrowth", "DOWN") end,
                      function(nv) db.profile.unitGrowth = nv end)
                  FixTierOverridesPerpendicular()
                  EllesmereUI:RefreshPage() -- the sibling dropdown may have just changed
              end
              if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
              ReloadAndUpdate()
          end },
        { type="dropdown", text="Unit Growth", values=growthValues, order=allGrowthOrder,
          undoDeep=true, undoAfter=function() ReloadAndUpdate() end,
          getValue=function() return SVal("unitGrowth", "DOWN") end,
          setValue=function(v)
              db.profile.unitGrowth = v
              if SVal("mergeGroups", false) then
                  KeepGrowthPerpendicular(v,
                      function() return SVal("groupGrowth", "RIGHT") end,
                      function(nv) db.profile.groupGrowth = nv end)
                  FixTierOverridesPerpendicular()
                  EllesmereUI:RefreshPage() -- the sibling dropdown may have just changed
              end
              if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
              ReloadAndUpdate()
          end });  y = y - h
    EllesmereUI.BuildInlineCog(growthRow._leftRegion, { title = "Group Growth",
        captureRegion = growthRow._leftRegion, rows = {
        { type="toggle", label="Center Groups", tooltip=CENTER_TIP,
          get=function() return db.profile.groupGrowthCentered == true end,
          set=function(v)
              if InCombatLockdown() then return end
              db.profile.groupGrowthCentered = v
              ReloadAndUpdate()
          end,
          disabled=function() return CenterBlocked(SVal("groupGrowth", "RIGHT")) end,
          disabledTooltip=CenterBlockedTip(function() return SVal("groupGrowth", "RIGHT") end),
          rawTooltip=true },
        { type="slider", label="Groups Before Wrap", min=1, max=7, step=1,
          get=function() return ns._RFGridSize(nil, db.profile) end,
          set=function(v)
              if InCombatLockdown() then return end
              db.profile.groupGridSize = v
              ReloadAndUpdate()
          end,
          disabled=function() return GridSizeBlocked(SVal("groupGrowth", "RIGHT")) end,
          disabledTooltip=GridSizeBlockedTip, rawTooltip=true },
    } })

    -- Row 4: Sort By (custom dropdown with drag-to-reorder roles) | Self Position
    local sortRow
    do
        sortRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Sort By",
              values={ __placeholder = "Group" }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end },
            { type="dropdown", text="Self Position",
              values={ none = "Default", first = "First", last = "Last" },
              order={ "none", "first", "last" },
              getValue=function()
                  if SVal("showSelfLast", false) then return "last" end
                  if SVal("showSelfFirst", false) then return "first" end
                  return "none"
              end,
              setValue=function(v)
                  SSet("showSelfFirst", v == "first")
                  SSet("showSelfLast", v == "last")
                  EllesmereUI:RefreshPage()
              end });  y = y - h

        -- Swap the placeholder dropdown for the shared Sort By control, wired to the raid keys.
        BuildSortByControl(sortRow._leftRegion, {
            readMode   = function() return SVal("sortMode", "INDEX") end,
            writeMode  = function(v) SSet("sortMode", v) end,
            readRoles  = function() return SVal("roleOrder", { "TANK", "HEALER", "DAMAGER" }) end,
            writeRoles = function(ro) db.profile.roleOrder = ro; ReloadAndUpdate() end,
            reload     = ReloadAndUpdate,
        })

        -- Cog next to Sort By: Prioritize Class toggle plus a drag-to-reorder
        -- Class Order list the toggle disables (the party cog, on the raid keys).
        local rgn = sortRow._leftRegion
        -- Class list in saved order, always covering every class: any missing/new
        -- class is appended from the default alphabetical order.
        local function GetClassItems()
            local def = ns._GetDefaultClassOrder()  -- also populates ns._classNameByToken
            local names = ns._classNameByToken or {}
            local saved = db.profile.classOrder
            local order, seen = {}, {}
            if saved then
                for _, t in ipairs(saved) do
                    if names[t] and not seen[t] then order[#order + 1] = t; seen[t] = true end
                end
            end
            for _, t in ipairs(def) do if not seen[t] then order[#order + 1] = t; seen[t] = true end end
            local out = {}
            for _, t in ipairs(order) do out[#out + 1] = { key = t, label = names[t] or t } end
            return out
        end
        -- FrameSort's list owns the order while it is the loaded Sort By choice.
        local function FsOwns()
            return db.profile.sortMode == "FRAMESORT" and ns._FrameSortApi and ns._FrameSortApi() ~= nil or false
        end
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Class Sorting",
            rows = {
                { type = "toggle", label = "Prioritize Class",
                  tooltip = "Does not override sorting by role.",
                  get = function() return db.profile.prioritizeClass end,
                  set = function(v) db.profile.prioritizeClass = v; ReloadAndUpdate() end,
                  disabled = FsOwns,
                  disabledTooltip = "FrameSort sets the order while Sort By is FrameSort.", rawTooltip = true },
                { type = "reorder", label = "Class Order", hint = "Drag to Reorder Classes",
                  items = GetClassItems,
                  set = function(keys) db.profile.classOrder = keys; ReloadAndUpdate() end,
                  disabled = function() return not db.profile.prioritizeClass or FsOwns() end },
            },
        })
    end

    -- Row 3: Show Groups (checkbox dropdown) | Merge Groups
    local showGroupsRow
    do
        showGroupsRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Show Groups",
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end },
            { type="toggle", text="Merge Groups",
              undoDeep=true, undoAfter=function() ReloadAndUpdate() end,
              getValue=function() return SVal("mergeGroups", false) end,
              -- Custom Group Order only applies to separated groups, so a flip that
              -- changes whether it applies rebuilds the Show Groups dropdown.
              setValue=EllesmereUI.DependentSetValue(function()
                  return db.profile.customGroupOrder and not db.profile.mergeGroups
              end, function(v)
                  -- Fix up an already-saved same-axis Group/Unit Growth pair so the
                  -- SAVED profile and the dropdowns stay honest about what's rendering
                  -- (the runtime's own read-time backstop, ns._RFEffectiveGrowth, already
                  -- makes the first merged render correct either way). Covers both the
                  -- base pair and every per-tier override, same as the per-tier cog
                  -- dropdowns do while merge is already on.
                  if v then
                      KeepGrowthPerpendicular(SVal("groupGrowth", "RIGHT"),
                          function() return SVal("unitGrowth", "DOWN") end,
                          function(nv) db.profile.unitGrowth = nv end)
                      FixTierOverridesPerpendicular()
                  end
                  SSet("mergeGroups", v)
                  EllesmereUI:RefreshPage()
              end) });  y = y - h

        -- Left dropdown becomes a checkbox dropdown for groups 1-8.
        do
        local rgn = showGroupsRow._leftRegion
        if not EllesmereUI._prebuilding then
            if rgn._control then rgn._control:Hide() end
        end

        -- The order is ignored while groups are merged, so only offer dragging when it applies.
        local useCustomOrder = db.profile.customGroupOrder and not db.profile.mergeGroups
        local groupItems = {}
        if useCustomOrder then
            local savedGroupOrder = ns._RFValidatedGroupOrder(db.profile.groupOrder)
            for i = 1, 8 do
                local group = savedGroupOrder and savedGroupOrder[i] or i
                groupItems[i] = { key = group, label = "Group " .. group }
            end
        else
            for i = 1, 8 do
                groupItems[i] = { key = i, label = "Group " .. i }
            end
        end

        local function GroupVisible(k)
            local vg = db.profile.visibleGroups
            return vg and vg[k] ~= false
        end
        local function SetGroupVisible(k, v)
            if not db.profile.visibleGroups then
                db.profile.visibleGroups = ns.RF_DefaultVisibleGroups()
            end
            db.profile.visibleGroups[k] = v
            ReloadAndUpdate()
        end

        -- Compare Profiles reads the boxes, frameless pass included, and the
        -- group order where it applies (custom order, not merged).
        EllesmereUI.CompareCheckItems(rgn, "Show Groups", groupItems, GroupVisible, function()
            local p = db.profile
            if not p.customGroupOrder or p.mergeGroups then return nil end
            return ns._RFValidatedGroupOrder(p.groupOrder) or { 1, 2, 3, 4, 5, 6, 7, 8 }
        end)
        if not EllesmereUI._prebuilding then
            local cbDD, cbDDRefresh
            if useCustomOrder then
                cbDD, cbDDRefresh = EllesmereUI.BuildReorderCBDropdown(
                    rgn, 170, rgn:GetFrameLevel() + 2,
                    groupItems, GroupVisible, SetGroupVisible, { undoDeep = true, undoAfter = function() ReloadAndUpdate() end,
                        hint = EllesmereUI.L("Drag to Reorder Groups"),
                        canReorder = function() return not InCombatLockdown() and not db.profile.mergeGroups end,
                        setOrder = function(order)
                            if InCombatLockdown() or db.profile.mergeGroups then return end
                            db.profile.groupOrder = order
                            ReloadAndUpdate()
                        end,
                        summaryLabel = function(movable, _, getFn)
                            local visible = {}
                            for _, item in ipairs(movable) do
                                if getFn(item.key) then
                                    visible[#visible + 1] = EllesmereUI.L("Group") .. " " .. item.key
                                end
                            end
                            return #visible > 0 and table.concat(visible, ", ") or EllesmereUI.L("None")
                        end,
                    })
            else
                cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 170, rgn:GetFrameLevel() + 2,
                    groupItems, GroupVisible, SetGroupVisible, nil, nil, nil, nil, nil, { undo = true })
            end
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end
        local cogShow
        local cogRows = {
                { type="toggle", label="Hide Empty Groups",
                  tooltip="Closes the gaps left by empty groups. Real raid frames only.",
                  get=function() return SVal("hideEmptyGroups", true) end,
                  set=function(v) SSet("hideEmptyGroups", v) end },
                { type="toggle", label="Hide Groups 5-8 in Mythic Raid",
                  tooltip="Hides groups 5-8 inside Mythic raids. Groups 1-4 still follow Show Groups.",
                  get=function() return SVal("mythicRaidHideGroups", false) end,
                  set=function(v) SSet("mythicRaidHideGroups", v) end },
                { type="toggle", label="Exclude Hidden from Size",
                  tooltip="Members in hidden groups do not count toward custom raid sizes.",
                  get=function() return SVal("excludeHiddenGroupsFromSize", true) end,
                  set=function(v) SSet("excludeHiddenGroupsFromSize", v) end },
                { type="toggle", label=EllesmereUI.L("Custom Group Order"),
                  get=function() return db.profile.customGroupOrder == true end,
                  set=function(v)
                      if InCombatLockdown() then return end
                      db.profile.customGroupOrder = v
                      ReloadAndUpdate()
                      if cogShow and cogShow._popupFrame then cogShow._popupFrame:Hide() end
                      EllesmereUI:RefreshPage(true)
                  end,
                  disabled=function() return InCombatLockdown() end,
                  disabledTooltip=EllesmereUI.L("Unavailable in combat"), rawTooltip=true },
        }
        cogShow = select(2, EllesmereUI.BuildInlineCog(rgn, { title = "Show Groups", rows = cogRows }))
    end
        end


    y = BuildVisualSections(parent, y, W)

    return math.abs(y)
end

---------------------------------------------------------------------------
--  Party page
---------------------------------------------------------------------------
-- Party reuses BuildPreviewModeRow (same previewMode key + pvModeDropdowns).

local function PartyReload(done)
    -- ReloadPartyFrames handles container sizing internally.
    if ns.ReloadPartyFrames and not done then
        ns.ReloadPartyFrames()
    end
    if ns.partyPvActive and ns.partyPvActive() and ns.ShowPartyPreview then
        ns.ShowPartyPreview()
    end
end
local function PartyReloadAndUpdate()
    if not (ns.RF_HoldReload and ns.RF_HoldReload(PartyReload)) then PartyReload() end
end

-- The settings that together put the party buffs above a frame at a custom scale, each with
-- its half of the pair. Turned on here, a half is marked "<key>Room": the room above each
-- frame then follows the custom scale (KitAboveScale in EUI_RaidFrames_Stock.lua). Turned
-- off, its mark goes. The rows that write them take undoDeep, for the mark.
local function KitBuffsAbove(p) return ns.RF_KitBuffMode(p) == "ABOVE" end
local KIT_ROOM_HALF = {
    partyCustomIconScale = function(p) return p.partyCustomIconScale == true end,
    partyKitBuffAnchor = KitBuffsAbove,
    partyHorizontal = KitBuffsAbove,
}

local function PSSet(key, val)
    local env = ns._RFO_OptEnv
    local db = env.db
    local half = KIT_ROOM_HALF[key]
    local was = half and half(db.profile)
    db.profile[key] = val
    if half then
        local on = half(db.profile)
        if on ~= was then db.profile[key .. "Room"] = on and "scaled" or nil end
    end
    -- Set showSolo directly: _UpdatePartyVisibility bails while preview is up.
    if key == "partyShowWhenSolo" and ns._partyHeader and not InCombatLockdown() then
        ns._partyHeader:SetAttribute("showSolo", val or false)
    end
    -- Dimension keys (the Party Frames kit's Frame Scale included) take the
    -- lightweight resize path.
    if (key == "partyFrameWidth" or key == "partyFrameHeight" or key == "partyKitScale")
        and ns._ResizePartyButtons then
        local w, h = ns.RF_PartyDims(db.profile)
        ns._ResizePartyButtons(w, h)
        -- Preview refresh needs no full reload.
        if ns.partyPvActive and ns.partyPvActive() and ns.ShowPartyPreview then
            ns.ShowPartyPreview()
        end
        -- Container SetSize re-processes the secure header (= blink), so the container resize is deferred off the hot path and run the moment the drag releases via the slider system's end-of-drag callback set, snapping frames to final position instead of on options close.
        if EllesmereUI._sliderDragging then
            EllesmereUI._deferredDriftChecks = EllesmereUI._deferredDriftChecks or {}
            EllesmereUI._deferredDriftChecks[PartyReloadAndUpdate] = true
        else
            -- Direct set (input box / post-release commit): finalize now and drop any pending registration so it runs once.
            if EllesmereUI._deferredDriftChecks then
                EllesmereUI._deferredDriftChecks[PartyReloadAndUpdate] = nil
            end
            PartyReloadAndUpdate()
        end
        return
    end
    PartyReloadAndUpdate()
end

local function BuildPartyPage(pageName, parent, yOffset)
    local env = ns._RFO_OptEnv
    local BuildPreviewModeRow, BuildVisualSections, db, optState = env.BuildPreviewModeRow, env.BuildVisualSections, env.db, env.optState
    local PP, SVal = env.PP, env.SVal
    local W = EllesmereUI.Widgets
    local _, h, hdr
    local row
    -- The Party Frames' Move in Unlock Mode button goes on the page's first
    -- section: FRAME STYLE where the stock-style block builds, else RAID
    -- SYNC AND SOLO.
    local jumped

    parent._showRowDivider = true
    local y = yOffset

    y = BuildPreviewModeRow(parent, y)

    -------------------------------------------------------------------
    --  FRAME STYLE (stock styles only): the party in the Raid Frames
    --  layout, or as the stock portrait party frame. Latched like the
    --  style itself, so a pick is written on the reload confirm only.
    -------------------------------------------------------------------
    local p0 = db.profile
    if ns.RF_Stock and ns.RF_Stock() and (p0.useBlizzardStyle or p0.useClassicStyle) then
        hdr, h = W:SectionHeader(parent, "FRAME STYLE", y); y = y - h
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "RF_PartyFrames" })
        jumped = true
        local kitOn = ns.RF_PartyKit and ns.RF_PartyKit()
        -- Frame Scale default (nil = this, 120%).
        local scaleDef = math.floor((ns.RF_KIT_SCALE or 1.2) * 100 + 0.5)
        local styleRow
        styleRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Frame Style",
              tooltip="Party Frames uses the stock portrait party frames.",
              values={ raid = "Raid Frames", party = "Party Frames" }, order={ "raid", "party" },
              noCapture=true,
              getValue=function() return (db.profile.partyFrameStyle == "party") and "party" or "raid" end,
              setValue=function(v)
                  local cur = (db.profile.partyFrameStyle == "party") and "party" or "raid"
                  if v == cur then return end
                  EllesmereUI:ShowConfirmPopup({
                      title = "Reload Required",
                      message = "Changing the party frame style requires a UI reload.",
                      confirmText = "Reload Now",
                      cancelText = "Cancel",
                      reload = true,
                      onConfirm = function()
                          EllesmereUI.SpecOverrides_CloseEditSessions()
                          db.profile.partyFrameStyle = (v == "party") and "party" or nil
                      end,
                  })
              end },
            kitOn and { type="slider", text="Frame Scale", min=50, max=200, step=5,
              getValue=function()
                  local k = db.profile.partyKitScale
                  return k and math.floor(k * 100 + 0.5) or scaleDef
              end,
              setValue=function(v) PSSet("partyKitScale", (v ~= scaleDef) and (v / 100) or nil) end }
            or { type="label", text="" });  y = y - h
        -- Frame Style is latched at load and never held by an override: lock it in any editing session.
        if not EllesmereUI._prebuilding then
            EllesmereUI.SpecOverrides_AttachEditLock(styleRow._leftRegion,
                "Frame Style is shared by every spec and can't be changed while editing an override",
                EllesmereUI.SpecOverrides_EditSessionActive)
        end
        if kitOn then
            -- Frame Scale cog: the gap between the party frames.
            EllesmereUI.BuildInlineCog(styleRow._rightRegion, { title = "Frame Scale", rows = {
                { type="slider", label="Spacing", min=0, max=30, step=1,
                  get=function() return db.profile.partyKitSpacing or ns.RF_KIT_SPACING or 6 end,
                  set=function(v) PSSet("partyKitSpacing", v) end },
            } })
            -- Party Frames: the aura row under the frame and the buff run
            -- beside it (sizes, X/Y, and where the buffs sit).
            local kitAuraRow
            kitAuraRow, h = W:DualRow(parent, y,
                { type="slider", text="Debuff Size", min=8, max=40, step=1,
                  getValue=function() return db.profile.partyKitDebuffSize or 15 end,
                  setValue=function(v) PSSet("partyKitDebuffSize", v) end },
                { type="slider", text="Buff Size", min=8, max=40, step=1,
                  undoDeep=true, undoCogShallow=true,
                  getValue=function() return db.profile.partyKitBuffSize or 15 end,
                  setValue=function(v) PSSet("partyKitBuffSize", v) end });  y = y - h
            EllesmereUI.BuildInlineCog(kitAuraRow._leftRegion, { title = "Debuff Position", rows = {
                { type="slider", label="Offset X", min=-100, max=100, step=1,
                  get=function() return db.profile.partyKitDebuffX or 0 end,
                  set=function(v) PSSet("partyKitDebuffX", v) end },
                { type="slider", label="Offset Y", min=-100, max=100, step=1,
                  get=function() return db.profile.partyKitDebuffY or 0 end,
                  set=function(v) PSSet("partyKitDebuffY", v) end },
            } })
            -- Horizontal Frames always puts the buffs above each frame
            -- (the next frame sits beside it): the side picks disable.
            EllesmereUI.BuildInlineCog(kitAuraRow._rightRegion, { title = "Buff Position", rows = {
                { type="dropdown", label="Anchor",
                  values={ right = "Right of Frame", left = "Left of Frame", above = "Above Frame" },
                  order={ "right", "left", "above" },
                  itemDisabled=function(v) return db.profile.partyHorizontal and v ~= "above" end,
                  get=function()
                      if db.profile.partyHorizontal then return "above" end
                      local a = db.profile.partyKitBuffAnchor
                      if a == "left" or a == "above" then return a end
                      return "right"
                  end,
                  set=function(v)
                      -- Horizontal frames show Above without storing it,
                      -- so the stacked choice survives.
                      if db.profile.partyHorizontal then return end
                      if v == "left" or v == "above" then PSSet("partyKitBuffAnchor", v)
                      else PSSet("partyKitBuffAnchor", nil) end
                  end },
                { type="slider", label="Offset X", min=-100, max=100, step=1,
                  get=function() return db.profile.partyKitBuffX or 0 end,
                  set=function(v) PSSet("partyKitBuffX", v) end },
                { type="slider", label="Offset Y", min=-100, max=100, step=1,
                  get=function() return db.profile.partyKitBuffY or 0 end,
                  set=function(v) PSSet("partyKitBuffY", v) end },
            } })
        end
    end

    -------------------------------------------------------------------
    --  RAID SYNC AND SOLO
    -------------------------------------------------------------------
    hdr, h = W:SectionHeader(parent, "RAID SYNC AND SOLO", y); y = y - h
    if not jumped then
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "RF_PartyFrames" })
    end

    -- Row 1: Use Raid Settings For (checkbox dropdown) | Show When Solo
    local SECTION_ORDER = ns._PARTY_SECTION_ORDER or {}
    local SECTION_LABELS = ns._PARTY_SECTION_LABELS or {}

    local syncItems = {}
    -- (The Party Frames kit has no Top Name Bar section to sync.)
    local kitPage = ns.RF_OptPartyKit()
    for _, secKey in ipairs(SECTION_ORDER) do
        if not (kitPage and secKey == "topNameBar") then
            syncItems[#syncItems + 1] = { key = secKey, label = SECTION_LABELS[secKey] or secKey }
        end
    end

    local syncRow
    syncRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Use Raid Settings For",
          values={ _placeholder = "..." }, order={ "_placeholder" },
          getValue=function() return "_placeholder" end,
          setValue=function() end },
        { type="toggle", text="Show When Solo",
          -- Same rule as the Raid toggle: both flags on must leave both clickable.
          disabled=function() return db.profile.showWhenSolo and not db.profile.partyShowWhenSolo end,
          disabledTooltip="Raid Frames Show When Solo", requireState="disabled",
          getValue=function() return SVal("partyShowWhenSolo", false) end,
          setValue=function(v)
              PSSet("partyShowWhenSolo", v)
              EllesmereUI:RefreshPage()
          end });  y = y - h

    do
        local rgn = syncRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Show When Solo",
            rows = {
                { type = "toggle", label = "Center When Solo",
                  tooltip = "Centers your frame when solo instead of anchoring it at the top.",
                  -- Off while only the Raid toggle is on: party never shows solo then (both on =
                  -- party does show). Show Self in Raid stands your frame at this spot in a raid.
                  disabled = function()
                      local p = db.profile
                      return p.showWhenSolo and not p.partyShowWhenSolo and not p.partyShowSelfInRaid
                  end,
                  disabledTooltip = "Raid Frames Show When Solo", requireState = "disabled",
                  get = function() return db.profile.partyCenterWhenSolo or false end,
                  set = function(v)
                      db.profile.partyCenterWhenSolo = v
                      if ns._LayoutPartyFrames then ns._LayoutPartyFrames() end
                  end },
                { type = "toggle", label = "Show Self in Raid",
                  tooltip = "Keeps your own party frame on screen while you are in a raid.",
                  get = function() return SVal("partyShowSelfInRaid", false) end,
                  set = function(v)
                      PSSet("partyShowSelfInRaid", v)
                      if ns._UpdatePartyVisibility then ns._UpdatePartyVisibility() end
                  end },
            },
        })
    end

    -- Left dropdown becomes a per-section sync checkbox dropdown.
    -- Checked = synced (using raid settings); default: all synced.
    local function Synced(k)
        local ss = db.profile.partySyncSections
        if not ss then return true end
        return ss[k] ~= false
    end
    -- changes: { [section] = synced }, one box (a click) or several (an import
    -- of Compare Profiles): asked about once, written together.
    local syncDD  -- forward declared for the setter closure
    -- The sections of changes that lose custom party values, in list order.
    local function CustomSections(changes)
        local has, out = {}, {}
        for key, section in pairs(ns._PARTY_KEY_SECTION) do
            if changes[section] and rawget(db.profile, "party_" .. key) ~= nil then has[section] = true end
        end
        for _, it in ipairs(syncItems) do
            if has[it.key] then out[#out + 1] = it.label end
        end
        return out, has
    end
    local function SetSync(changes)
        local function ApplySync()
            if not db.profile.partySyncSections then
                db.profile.partySyncSections = {}
            end
            for k, v in pairs(changes) do db.profile.partySyncSections[k] = v and true or false end
            if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
            -- Toggle the overlay directly; no page rebuild needed.
            for k, v in pairs(changes) do
                local ov = ns._syncOverlays and ns._syncOverlays[k]
                if ov then
                    if v then ov:Show() else ov:Hide() end
                end
            end
            -- The proxy now reads different values.
            if ns.ReloadPartyFrames then ns.ReloadPartyFrames() end
            if ns.partyPvActive and ns.partyPvActive() and ns.ShowPartyPreview then
                ns.ShowPartyPreview()
            end
            if ns._syncDDRefresh then ns._syncDDRefresh() end
        end

        -- Re-syncing discards custom party values; warn if any exist.
        local names, custom = CustomSections(changes)
        if #names == 0 then ApplySync(); return end
        -- Close the menu before the popup.
        if syncDD and syncDD._ddMenu then syncDD._ddMenu:Hide() end
        EllesmereUI:ShowConfirmPopup({
            title = EllesmereUI.Lf("Re-sync %1$s?", table.concat(names, ", ")),
            message = "This will discard your custom party settings for this section and use raid settings instead.",
            confirmText = "Sync",
            cancelText = "Cancel",
            -- The confirm drops the sections' party values: one undo step over
            -- the profile (the click itself wrote nothing, so the prompt
            -- leaves no barrier).
            undoOwnStep = true,
            onConfirm = function()
                local u = syncDD and EllesmereUI._UndoInputBegin(nil, syncDD, nil, function()
                    if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
                    if ns.ReloadPartyFrames then ns.ReloadPartyFrames() end
                    if ns._syncDDRefresh then ns._syncDDRefresh() end
                end, "diff", nil, true)
                for key, section in pairs(ns._PARTY_KEY_SECTION) do
                    if custom[section] then
                        db.profile["party_" .. key] = nil
                    end
                end
                ApplySync()
                if u then EllesmereUI._UndoInputEnd(u) end
                if EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end
            end,
        })
    end
    -- Compare Profiles reads the boxes, frameless pass included.
    EllesmereUI.CompareCheckItems(syncRow._leftRegion, "Use Raid Settings For", syncItems, Synced, nil, nil,
        { set = SetSync, asks = function(changes) return #CustomSections(changes) > 0 end })
    if not EllesmereUI._prebuilding then
        local rgn = syncRow._leftRegion
        if rgn._control then rgn._control:Hide() end

        local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 170, rgn:GetFrameLevel() + 2,
            syncItems,
            Synced,
            function(k, v) SetSync({ [k] = v }) end, nil, nil, nil, nil, nil, { undo = true })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        syncDD = cbDD
        ns._syncDDRefresh = cbDDRefresh
    end

    -------------------------------------------------------------------
    --  FRAMES
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "FRAMES", y); y = y - h

    -- (Party Frames kit: its Frame Scale, under FRAME STYLE, sizes it.)
    _, h = W:DualRow(parent, y,
        ns.RF_PartyKitGate({ type="slider", text="Frame Width", min=40, max=300, step=1,
          getValue=function() return SVal("partyFrameWidth", 125) end,
          setValue=function(v) PSSet("partyFrameWidth", v) end }),
        ns.RF_PartyKitGate({ type="slider", text="Frame Height", min=20, max=150, step=1,
          getValue=function() return SVal("partyFrameHeight", 60) end,
          setValue=function(v) PSSet("partyFrameHeight", v) end }));  y = y - h

    -- Horizontal Frames | Sort By: same control as the raid LAYOUT tab, wired to the party keys.
    -- (Party Frames kit: horizontal frames carry their buffs above each frame;
    -- RefreshPage re-reads the Buff Anchor that follows it.)
    local pSortRow
    pSortRow, h = W:DualRow(parent, y,
        { type="toggle", text="Horizontal Frames", undoDeep=true,
          disabled=function()
              local p = db.profile
              return p.partyCompactMode and p.partyShowTargets
                  and ns.PT_PositionAlongStack(p.partyTargetPosition, not p.partyHorizontal)
          end,
          disabledTooltip="Move Party Targets beside the frame stack or turn off Compact Mode.", rawTooltip=true,
          getValue=function() return db.profile.partyHorizontal end,
          setValue=function(v)
              local p = db.profile
              if p.partyCompactMode and p.partyShowTargets and ns.PT_PositionAlongStack(p.partyTargetPosition, v) then return end
              PSSet("partyHorizontal", v); EllesmereUI:RefreshPage()
          end },
        { type="dropdown", text="Sort By",
          values={ __placeholder = "Group" }, order={ "__placeholder" },
          getValue=function() return "__placeholder" end,
          setValue=function() end });  y = y - h

    BuildSortByControl(pSortRow._rightRegion, {
        readMode   = function() return SVal("partySortMode", "ROLE") end,
        writeMode  = function(v) PSSet("partySortMode", v) end,
        readRoles  = function() return db.profile.partyRoleOrder or db.profile.roleOrder or { "TANK", "HEALER", "DAMAGER" } end,
        writeRoles = function(ro) db.profile.partyRoleOrder = ro; PartyReloadAndUpdate() end,
        reload     = PartyReloadAndUpdate,
    })

    -- Cog next to Sort By (party only): Prioritize Class toggle plus a drag-to-reorder Class Order list the toggle disables.
    do
        local rgn = pSortRow._rightRegion
        -- Class list in saved order, always covering all 13 classes: any missing/new class is appended from the default alphabetical order.
        local function GetClassItems()
            local def = ns._GetDefaultClassOrder()  -- also populates ns._classNameByToken
            local names = ns._classNameByToken or {}
            local saved = db.profile.partyClassOrder
            local order, seen = {}, {}
            if saved then
                for _, t in ipairs(saved) do
                    if names[t] and not seen[t] then order[#order + 1] = t; seen[t] = true end
                end
            end
            for _, t in ipairs(def) do if not seen[t] then order[#order + 1] = t; seen[t] = true end end
            local out = {}
            for _, t in ipairs(order) do out[#out + 1] = { key = t, label = names[t] or t } end
            return out
        end
        -- FrameSort's list owns the order while it is the loaded Sort By choice.
        local function FsOwns()
            return (db.profile.partySortMode or db.profile.sortMode) == "FRAMESORT"
                and ns._FrameSortApi and ns._FrameSortApi() ~= nil or false
        end
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Class Sorting",
            rows = {
                { type = "toggle", label = "Prioritize Class",
                  tooltip = "Does not override sorting by role.",
                  get = function() return db.profile.partyPrioritizeClass end,
                  set = function(v) db.profile.partyPrioritizeClass = v; PartyReloadAndUpdate() end,
                  disabled = FsOwns,
                  disabledTooltip = "FrameSort sets the order while Sort By is FrameSort.", rawTooltip = true },
                { type = "reorder", label = "Class Order", hint = "Drag to Reorder Classes",
                  items = GetClassItems,
                  set = function(keys) db.profile.partyClassOrder = keys; PartyReloadAndUpdate() end,
                  disabled = function() return not db.profile.partyPrioritizeClass or FsOwns() end },
            },
        })
    end

    local selfRow
    selfRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Self Position",
          values={ none = "Default", first = "First", last = "Last" },
          order={ "none", "first", "last" },
          getValue=function()
              if SVal("partySelfLast", false) then return "last" end
              if SVal("partyShowSelfFirst", true) then return "first" end
              return "none"
          end,
          setValue=function(v)
              PSSet("partyShowSelfFirst", v == "first")
              PSSet("partySelfLast", v == "last")
          end },
        { type="toggle", text="Hide Self",
          getValue=function() return db.profile.partyHideSelf or false end,
          -- RefreshPage re-reads Include Own Target's disabled state.
          setValue=function(v) db.profile.partyHideSelf = v; PartyReloadAndUpdate(); EllesmereUI:RefreshPage() end })
    -- Hide Your Pet: with Hide Self, your own pet hides too (off keeps it in your empty slot).
    EllesmereUI.BuildInlineCog(selfRow._rightRegion, { title = "Hide Self",
        disabled = function() return db.profile.partyHideSelf ~= true end, disabledTooltip = "Hide Self",
        rows = {
            { type="toggle", label="Hide Your Pet",
              tooltip="Also hides your own pet.",
              get=function() return db.profile.partyHideSelfPet == true end,
              set=function(v)
                  db.profile.partyHideSelfPet = v
                  PartyReloadAndUpdate()
                  ns.PF_Apply()
                  ns.PF_ReAnchor()
              end },
        } })
    y = y - h

    -- Auto Resize Icons | Frame Spacing. The checkbox dropdown is a pure VIEW (no migration) over partyAutoResizeIndicators ("Indicators & Auras") and partyAutoResizeTrackedBuffs ("Tracked Buffs", defaults on).
    local partyAutoResizeRow
    partyAutoResizeRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Auto Resize Icons", undoDeep=true, undoCogShallow=true,
          values={ __placeholder = "All" }, order={ "__placeholder" },
          getValue=function() return "__placeholder" end,
          setValue=function() end },
        -- (The Party Frames kit keeps its own spacing, set in its Frame
        -- Scale cog, so the Raid Frames layout's value survives a switch
        -- between the two.)
        ns.RF_PartyKitGate({ type="slider", pixel=true, text="Frame Spacing", min=-5, max=50, step=1,
          -- Compact Mode (this slot's cog) uses one pixel instead.
          disabled=function() return ns.RF_CompactOn(db.profile, true) end,
          disabledTooltip="Compact Mode", requireState="disabled",
          getValue=function()
              if ns.RF_PartyKit() then return db.profile.partyKitSpacing or ns.RF_KIT_SPACING or 6 end
              return SVal("partyCellSpacing", db.profile.cellSpacing or 2)
          end,
          setValue=function(v) PSSet(ns.RF_PartyKit() and "partyKitSpacing" or "partyCellSpacing", v) end }));  y = y - h
    -- Auto Resize Icons sits in the LEFT slot here; same conversion pattern as the Frames tab.
    do
        -- Off while the party border is not a Pixels style or Party Targets sit along the
        -- frame stack; a mode that is on stays reachable, so it can always be turned off.
        local function PartyCompactBlocked()
            return not db.profile.partyCompactMode and (not ns.RF_CompactEligible(ns._partyProxy)
                or ns.PT_AlongStack(db.profile, db.profile.partyShowTargets == true))
        end
        local PARTY_COMPACT_TIP = "This option requires a Pixels or Pixels Textured border above size 0 on the EllesmereUI look, with Party Targets off or beside the frame stack."
        EllesmereUI.BuildInlineCog(partyAutoResizeRow._rightRegion, { title = "Frame Spacing",
            disabled = PartyCompactBlocked, disabledTooltip = PARTY_COMPACT_TIP, rows = {
            { type="toggle", label="Compact Mode",
              tooltip="Joins the party frames into one bordered block.",
              get=function() return db.profile.partyCompactMode == true end,
              set=function(v)
                  if v and PartyCompactBlocked() then return end
                  PSSet("partyCompactMode", v); EllesmereUI:RefreshPage()
              end,
              disabled=PartyCompactBlocked, disabledTooltip=PARTY_COMPACT_TIP },
        } })
        local arKeyMap = { indicators = "partyAutoResizeIndicators", trackedBuffs = "partyAutoResizeTrackedBuffs" }
        local arItems = {
            { key = "indicators",   label = "Indicators & Auras" },
            { key = "trackedBuffs", label = "Tracked Buffs" },
        }
        local function ARGet(k)
            -- Tracked Buffs defaults on, Indicators & Auras off.
            if k == "trackedBuffs" then return SVal(arKeyMap[k], true) end
            return SVal(arKeyMap[k], false)
        end
        EllesmereUI.CompareCheckItems(partyAutoResizeRow._leftRegion, "Auto Resize Icons", arItems, ARGet)
        if not EllesmereUI._prebuilding then
            local leftRgn = partyAutoResizeRow._leftRegion
            if leftRgn._control then leftRgn._control:Hide() end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                leftRgn, 170, leftRgn:GetFrameLevel() + 2,
                arItems, ARGet,
                function(k, v) PSSet(arKeyMap[k], v) end, nil, nil, nil, nil, nil,
                -- Custom Icon Scale replaces both checkboxes on the party frames.
                { undo = true, disabled = function() return db.profile.partyCustomIconScale == true end,
                  disabledTooltip = "Custom Icon Scale", requireState = "disabled" })
            PP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
            -- the summary follows a write from outside the menu (undo, a Compare import)
            if type(cbDDRefresh) == "function" then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
            leftRgn._control = cbDD
        end
        local function PartyCustomScaleOff()
            return db.profile.partyCustomIconScale ~= true
        end
        EllesmereUI.BuildInlineCog(partyAutoResizeRow._leftRegion, {
            title = "Auto Resize Icons",
            rows = {
                { type="toggle", label="Custom Icon Scale",
                  tooltip="Override Auto Resize Icons with fixed scale percentages for party frames.",
                  get=function() return db.profile.partyCustomIconScale == true end,
                  set=function(v)
                      PSSet("partyCustomIconScale", v and true or nil)
                      EllesmereUI:RefreshPage()   -- greys the Auto Resize Icons dropdown
                  end },
                { type="slider", label="Tracked Buffs Scale", min=40, max=200, step=5,
                  tooltip="Scale percentage for Buff Manager indicators on party frames.",
                  disabled=PartyCustomScaleOff, disabledTooltip="Custom Icon Scale",
                  get=function() return db.profile.partyBmScale or 100 end,
                  set=function(v) PSSet("partyBmScale", v) end },
                { type="slider", label="Indicators & Auras Scale", min=40, max=200, step=5,
                  tooltip="Scale percentage for debuffs, icons, and text on party frames.",
                  disabled=PartyCustomScaleOff, disabledTooltip="Custom Icon Scale",
                  get=function() return db.profile.partyIndicatorScale or 100 end,
                  set=function(v) PSSet("partyIndicatorScale", v) end },
            },
        })
    end

    -- Frame Growth is a VIEW over the tri-state partyFlipGrowth key (false=Default, true=Reversed, "centered"=Centered), the same key the Flip Frame Growth toggle wrote, so profiles, exports and spec-override entries carry over with no migration.
    _, h = W:DualRow(parent, y,
        { type="dropdown", text="Frame Growth",
          tooltip="Default grows down or right, Reversed up or left.",
          values={ default="Default", reversed="Reversed", centered="Centered" },
          order={ "default", "reversed", "centered" },
          getValue=function()
              local v = db.profile.partyFlipGrowth
              if v == "centered" then return "centered" end
              return v == true and "reversed" or "default"
          end,
          setValue=function(v)
              if v == "centered" then db.profile.partyFlipGrowth = "centered"
              elseif v == "reversed" then db.profile.partyFlipGrowth = true
              else db.profile.partyFlipGrowth = false end
              PartyReloadAndUpdate()
          end },
        { type="toggle", text="Party Frames in Small Raids",
          tooltip="Raids under 10 players show group 1 as party frames. Not in battlegrounds.",
          getValue=function() return db.profile.partySmallRaid or false end,
          setValue=function(v)
              db.profile.partySmallRaid = v
              -- Both visibility passes re-read the mode; the raid one runs
              -- first so its hidden branch never races the party show.
              if not InCombatLockdown() then
                  if ns.UpdateVisibility then ns.UpdateVisibility() end
                  if ns._UpdatePartyVisibility then ns._UpdatePartyVisibility() end
              end
          end });  y = y - h

    -------------------------------------------------------------------
    --  PARTY TARGETS (party only, every style; file-scope builder)
    -------------------------------------------------------------------
    y = ns.RF_BuildPartyTargets(parent, y, W)

    -------------------------------------------------------------------
    --  PORTRAIT (party only, every style; file-scope builder)
    -------------------------------------------------------------------
    y = ns.RF_BuildPartyPortrait(parent, y, W, PSSet)

    -------------------------------------------------------------------
    --  ALL VISUAL SECTIONS
    --  _partyCtx makes SGet/SSet/SVal read/write "party_<key>", so the same section builders produce party controls; synced sections get a per-section blocking overlay.
    -------------------------------------------------------------------
    local CPAD = EllesmereUI.CONTENT_PAD or 10
    local FONT = (EllesmereUI.GetFontPath("raidFrames")) or "Fonts\\FRIZQT__.TTF"

    local syncOverlays = {}
    ns._syncOverlays = syncOverlays

    local function SyncOverlay(sectionKey, startY, endY)
        -- None in the search pre-build: the overlays index nothing, and that page is never shown.
        if EllesmereUI._prebuilding then return end
        local hdrH = 40  -- SectionHeader height
        local contentStart = startY - hdrH
        local ov = CreateFrame("Frame", nil, parent)
        ov._searchIgnore = true  -- inline search must not re-anchor/collapse it
        ov:SetPoint("TOPLEFT", parent, "TOPLEFT", CPAD, contentStart)
        ov:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -CPAD, contentStart)
        ov:SetHeight(math.abs(endY - contentStart))
        ov:SetFrameLevel(parent:GetFrameLevel() + 50)
        ov:EnableMouse(true)
        local bg = ov:CreateTexture(nil, "OVERLAY")
        bg:SetAllPoints()
        bg:SetColorTexture(17/255, 15/255, 12/255, 0.98)
        local label = ov:CreateFontString(nil, "OVERLAY")
        label:SetFont(FONT, 13, "")
        label:SetPoint("CENTER", ov, "CENTER", 0, 0)
        label:SetTextColor(1, 1, 1, 0.56)
        label:SetText(EllesmereUI.L("Synced with Raid Settings"))
        -- Accent on hover so the overlay reads as clickable.
        ov:SetScript("OnEnter", function()
            local eg = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.83, b = 0.62 }
            label:SetTextColor(eg.r, eg.g, eg.b, 1)
        end)
        ov:SetScript("OnLeave", function() label:SetTextColor(1, 1, 1, 0.56) end)
        -- Click unsyncs the section (custom party settings), mirroring an uncheck in the "Use Raid Settings For" dropdown.
        ov:SetScript("OnMouseUp", function(self, button)
            if button ~= "LeftButton" then return end
            -- One undo step, named after the dropdown's row and this section.
            local u = EllesmereUI._UndoDoBegin(syncRow._leftRegion, nil,
                EllesmereUI.L(SECTION_LABELS[sectionKey] or sectionKey), true, function()
                    if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
                    PartyReloadAndUpdate()
                end)
            if not db.profile.partySyncSections then db.profile.partySyncSections = {} end
            db.profile.partySyncSections[sectionKey] = false
            if u then EllesmereUI._UndoEnd(u) end
            if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
            self:Hide()
            if ns.ReloadPartyFrames then ns.ReloadPartyFrames() end
            if ns.partyPvActive and ns.partyPvActive() and ns.ShowPartyPreview then
                ns.ShowPartyPreview()
            end
            if ns._syncDDRefresh then ns._syncDDRefresh() end
        end)
        syncOverlays[sectionKey] = ov
        -- Shown only while the section is synced.
        local ss = db.profile.partySyncSections
        if ss and ss[sectionKey] == false then ov:Hide() end
    end

    optState._partyCtx = true
    y = BuildVisualSections(parent, y, W, SyncOverlay)
    -- Do NOT reset _partyCtx here (the SelectPage hook owns it): resetting would break SSet after any RefreshPage on the party tab.

    return math.abs(y)
end

-- Used by EUI_RaidFrames_Options.lua
ns.RFO_BuildMainPage = BuildMainPage
ns.RFO_BuildPartyPage = BuildPartyPage
