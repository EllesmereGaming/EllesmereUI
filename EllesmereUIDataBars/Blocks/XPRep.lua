if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Blocks\XPRep.lua
-- XP / reputation bar block factory.

local ADDON_NAME, ns = ...
local L = ns.L
local K = ns.BlockKit

-- Upvalues
local _G               = _G
local CreateFrame      = CreateFrame
local InCombatLockdown = InCombatLockdown
local type             = type
local rawget           = rawget
local floor            = math.floor
local max              = math.max
local min              = math.min

local CONTENT_BASE         = K.CONTENT_BASE
local InstKey              = K.InstKey
local MakeEventFrame       = K.MakeEventFrame
local RegisterInstEvents   = K.RegisterInstEvents
local UnregisterInstEvents = K.UnregisterInstEvents
local HBudget              = K.HBudget
local VSlotW               = K.VSlotW
local MaybeRelayout        = K.MaybeRelayout
local AttachTextOffset     = K.AttachTextOffset
local BlockColorOf         = K.BlockColorOf

-------------------------------------------------------------------------------
--  XPREP (XP / Reputation bar)
--  Auto extent here means "reasonable fixed content size" (icon + 120px minimum bar); templates ship this type in pct mode.
-------------------------------------------------------------------------------
function ns.GetXPRepTextDisplay(settings)
    return settings.textDisplay or "percentage"
end

-- Relaxed Animations (K.CountPaint): the label at the progress in vals[1], as
-- Refresh writes it: the block's own ProgressLabel (r.label) between the rest
-- of the label (r.pre, r.post), all set at the paint.
local function XPRepCountText(r, vals)
    return r.pre .. (r.label(floor(vals[1]), r.total)) .. r.post
end

-- A gain on the same bar (its name or level and its range) counts the label
-- up. Only while the feature is on. Progress and Label are the block's own
-- GetProgressValues and ProgressLabel.
local function XPRepCount(inst, fs, state, showText, Progress, Label)
    local r = K.CountRec(inst, fs)
    r.n = 0
    local key
    if showText then
        local p, t = Progress(state.curV, state.minV, state.maxV)
        local core = (Label(p, t))
        local label = state.label
        local nc, nl = #core, #label
        local pre, post
        -- The progress leads an XP label and ends a reputation one.
        if nc > 0 and nl >= nc then
            if state.isXP then
                if label:sub(1, nc) == core then pre, post = "", label:sub(nc + 1) end
            elseif label:sub(nl - nc + 1) == core then
                pre, post = label:sub(1, nl - nc), ""
            end
        end
        if pre then
            r.pre, r.post, r.label, r.total = pre, post, Label, t
            r.v[1], r.n = p, 1
            key = (state.tooltipLabel or "") .. "|" .. t
        end
    end
    K.CountPaint(r, key, showText and state.label or "", XPRepCountText)
end

ns.BlockFactories.xprep = function(blockCfg, slot, content, barCtx)
    local inst = { cfg = blockCfg, slot = slot, content = content, ctx = barCtx }
    inst.key = InstKey(barCtx, blockCfg)
    function inst:Rebind(b) blockCfg, self.cfg = b, b end
    inst.events = { "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "UPDATE_FACTION", "PLAYER_ENTERING_WORLD" }

    local _dbFitBuf = { "" }
    local mode = "rep"

    local function D() return blockCfg.settings or {} end
    local function BC() return barCtx.cfg end

    local XPAtMaxLevel = K.AtMaxLevel

    local function UpdateMode()
        local d = D()
        if d.mode == "xp"  then mode = "xp";  return end
        if d.mode == "rep" then mode = "rep"; return end
        local atMax = XPAtMaxLevel()
        local xpOff = IsXPUserDisabled and IsXPUserDisabled()
        mode = "rep"
        if not atMax and not xpOff then mode = "xp" end
    end

    -- Compat: legacy GetWatchedFactionInfo vs C_Reputation.GetWatchedFactionData.
    local LegacyGetWatchedFactionInfo = rawget(_G, "GetWatchedFactionInfo")
    local C_Rep = C_Reputation
    local function GetWatchedFactionInfoCompat()
        if LegacyGetWatchedFactionInfo then return LegacyGetWatchedFactionInfo() end
        if C_Rep and C_Rep.GetWatchedFactionData then
            local d = C_Rep.GetWatchedFactionData()
            if d then
                return d.name, d.reaction, d.currentReactionThreshold,
                       d.nextReactionThreshold, d.currentStanding, d.factionID
            end
        end
        return nil
    end

    local function GetProgressValues(cur, minV, maxV)
        if type(minV) ~= "number" then minV = 0 end
        if type(maxV) ~= "number" then maxV = minV + 1 end
        if type(cur)  ~= "number" then cur = minV end
        local pCur = cur - minV
        local pMax = maxV - minV
        if pMax <= 0 then
            local n = 1
            if pCur > 0 then n = pCur end
            return n, n, 100
        end
        return pCur, pMax, max(0, min(100, floor((pCur / pMax) * 100)))
    end

    -- Returns the label and whether the level/faction context applies to it.
    local function ProgressLabel(cur, total)
        local d = D()
        local display = ns.GetXPRepTextDisplay(d)
        if display == "off" then return "", false end
        local context = d.textFormat ~= "plain"
        if display == "values" then
            local bl = BreakUpLargeNumbers
            return (bl and bl(cur) or cur) .. " / " .. (bl and bl(total) or total), context, true
        end
        return floor(cur / max(1, total) * 100) .. "%", context
    end

    local barButton = CreateFrame("Button", nil, content)
    barButton:SetAllPoints()
    barButton:EnableMouse(true)
    barButton:RegisterForClicks("AnyUp")
    barButton:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" and not InCombatLockdown() then
            local d = D()
            if mode == "xp" then d.mode = "rep" else d.mode = "xp" end
            inst:Refresh()
            -- The tooltip stays up through the click: draw it again in the new mode.
            if ns.Tip_IsOwned(barButton) then barButton:GetScript("OnEnter")(barButton) end
        end
    end)
    local nameText = content:CreateFontString(nil, "OVERLAY")
    AttachTextOffset(inst, nameText)
    local bar = CreateFrame("StatusBar", nil, content)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    local barTrack = content:CreateTexture(nil, "BACKGROUND")
    local restBar = CreateFrame("StatusBar", nil, content)
    restBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    restBar:SetStatusBarColor(0.3, 0.3, 1, 0.5)
    restBar:Hide()

    -- Shared value/label computation. Returns nil when nothing to show.
    local function ComputeState()
        UpdateMode()
        if mode == "xp" then
            -- At the level cap (or with XP gains off) there is no XP. AUTO mode
            -- collapses (return nil) -- but an EXPLICIT d.mode must always render:
            -- nil hides `content`, and barButton is a CHILD of content, so a
            -- collapsed block has no hitbox and the right-click that toggles the
            -- persisted mode back can never fire again -- the block stayed
            -- cleared across reloads (field report 2026-08-13). The placeholder
            -- keeps the block alive and names the way back.
            local atMax = XPAtMaxLevel()
            local xpOff = IsXPUserDisabled and IsXPUserDisabled()
            if atMax or xpOff then
                if D().mode ~= "xp" then return nil end
                -- Bar text goes straight through SetText, which does not route through
                -- the locale like the Tip_* helpers do, so translate by hand.
                return {
                    label = xpOff and EllesmereUI.L("XP Off (Right-Click: Rep)")
                                   or EllesmereUI.L("Max Level (Right-Click: Rep)"),
                    minV = 0, maxV = 1, curV = 0,
                    r = 0.5, g = 0.5, b = 0.5, rested = 0,
                }
            end
            local curXP = UnitXP("player") or 0
            local maxXP = UnitXPMax("player") or 1
            if maxXP <= 0 then maxXP = 1 end
            curXP = max(0, min(maxXP, curXP))
            local level = 0
            if UnitLevel then level = UnitLevel("player") end
            local label, context, values = ProgressLabel(curXP, maxXP)
            if context then
                label = values and EllesmereUI.Lf("%1$s XP to level %2$d", label, level + 1)
                    or EllesmereUI.Lf("%1$s to level %2$d", label, level + 1)
            end
            local ar, ag, ab = ns.GetAccent()
            local rested = GetXPExhaustion() or 0
            return {
                label = label, tooltipLabel = EllesmereUI.Lf("Level %d XP", level),
                minV = 0, maxV = maxXP, curV = curXP,
                r = ar, g = ag, b = ab, rested = rested, isXP = true,
            }
        end
        local name, reaction, minV, maxV, curV, factionID = GetWatchedFactionInfoCompat()
        if not name then
            -- Same trap as the XP branch above: collapse only in AUTO mode. The
            -- reported repro is exactly this arm -- right-click on the XP bar
            -- forces d.mode="rep" with no watched faction, and the collapsed
            -- block ate every later click.
            if D().mode ~= "rep" then return nil end
            return {
                label = EllesmereUI.L("No Rep Tracked"),
                minV = 0, maxV = 1, curV = 0,
                r = 0.5, g = 0.5, b = 0.5, rested = 0,
            }
        end
        -- Friendship factions (Captain Tokka, Cursed Angler ranks, etc.): the
        -- watched-faction payload returns EQUAL reaction thresholds for these,
        -- which collapsed the range to zero and rendered a permanent 0% with a
        -- nonsense "8,400 / 8,401" tooltip (field report 2026-08-22). The
        -- friendship API carries the real rank window -- same handling as the
        -- Action Bars RepBar. Checked before renown, matching that code path.
        local isFriendship = false
        if factionID and C_GossipInfo and C_GossipInfo.GetFriendshipReputation then
            local fi = C_GossipInfo.GetFriendshipReputation(factionID)
            if fi and fi.friendshipFactionID and fi.friendshipFactionID > 0 then
                isFriendship = true
                minV = fi.reactionThreshold or 0
                curV = fi.standing or minV
                if fi.nextThreshold and fi.nextThreshold > minV then
                    maxV = fi.nextThreshold
                else
                    -- Maxed friendship rank: render a full bar.
                    minV, maxV, curV = 0, 1, 1
                end
            end
        end
        -- Paragon: progress to the next reward, the values the Action Bars RepBar
        -- shows. Checked before renown: a paragon major faction is at max renown.
        local isParagon = false
        if factionID and C_Rep.IsFactionParagonForCurrentPlayer and C_Rep.IsFactionParagonForCurrentPlayer(factionID) then
            local value, threshold = C_Rep.GetFactionParagonInfo(factionID)
            if value and threshold then
                isParagon = true
                minV, maxV, curV = 0, threshold, value % threshold
            end
        end
        -- Major Factions (renown progress)
        if not isFriendship and not isParagon and factionID and C_MajorFactions and C_MajorFactions.GetMajorFactionData then
            local mfd = C_MajorFactions.GetMajorFactionData(factionID)
            if mfd and type(mfd.renownLevelThreshold) == "number" and mfd.renownLevelThreshold > 0 then
                minV = 0; maxV = mfd.renownLevelThreshold; curV = mfd.renownReputationEarned or 0
            end
        end
        if type(minV) == "number" and type(maxV) == "number" and type(curV) == "number" then
            local nMax = maxV - minV
            local nCur = curV - minV
            if nMax > 0 then
                minV = 0; maxV = nMax; curV = nCur
            elseif nMax == 0 and reaction == 8 then
                -- Exalted with nothing left to earn has equal thresholds: a full bar.
                minV, maxV, curV = 0, 1, 1
            end
        end
        if type(minV) ~= "number" then minV = 0 end
        if type(maxV) ~= "number" then maxV = 1 end
        if type(curV) ~= "number" then curV = 0 end
        if maxV <= minV then maxV = minV + 1 end
        curV = max(minV, min(maxV, curV))
        local progress, total = GetProgressValues(curV, minV, maxV)
        -- 20 letters, not bytes: a cut inside one draws garbage.
        local dname = EllesmereUI.Utf8Prefix(name, 20)
        if dname ~= name then dname = dname .. "..." end
        local label, context = ProgressLabel(progress, total)
        if context then label = dname .. " " .. label end
        local cr, cg, cb
        local color = FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
        if color then cr, cg, cb = color.r, color.g, color.b
        else cr, cg, cb = ns.GetAccent() end
        return {
            label = label, tooltipLabel = name, minV = minV, maxV = maxV, curV = curV,
            r = cr, g = cg, b = cb, rested = 0,
        }
    end

    -- Tooltip parity with every other block (clock/FPS/gold): info + the
    -- action rows that document the mode toggle -- the toggle was invisible
    -- without it. Built from the SAME ComputeState the bar renders from, so
    -- the tip can never disagree with the bar (renown/paragon/placeholder
    -- labels all inherit). Built on hover only -- zero idle cost. Wired HERE,
    -- below ComputeState's declaration: at the barButton creation site above
    -- the name would compile as a nil global inside the closure.
    barButton:SetScript("OnEnter", function()
        local state = ComputeState()
        if not state then return end
        local ar, ag, ab = ns.GetAccent()
        ns.Tip_Begin(barButton)
        -- Text Display Off leaves no label; name the bar instead.
        local tipLabel = state.label
        if tipLabel == "" then tipLabel = state.tooltipLabel end
        ns.Tip_AddLine(tipLabel, 1, 1, 1)
        if state.maxV and state.maxV > 1 then
            local bl = BreakUpLargeNumbers
            ns.Tip_AddDouble(L["PROGRESS"],
                (bl and bl(state.curV) or state.curV) .. " / " .. (bl and bl(state.maxV) or state.maxV),
                0.6, 0.6, 0.6, 1, 1, 1)
        end
        if state.rested and state.rested > 0 then
            local bl = BreakUpLargeNumbers
            ns.Tip_AddDouble(L["RESTED"], (bl and bl(state.rested) or state.rested),
                0.6, 0.6, 0.6, 0.3, 0.3, 1)
        end
        ns.Tip_AddLine(" ")
        ns.Tip_AddDouble(L["RIGHT_CLICK"],
            mode == "xp" and L["SWITCH_TO_REP"] or L["SWITCH_TO_XP"],
            1, 1, 1, ar, ag, ab)
        ns.Tip_Show()
    end)
    barButton:SetScript("OnLeave", function()
        ns.Tip_Hide(barButton)
    end)

    function inst:Refresh()
        local barCfg = BC()
        local barH = barCtx.GetThickness()
        local isSide = barCtx.IsVertical()
        local textHeight = max(9, floor(CONTENT_BASE * 0.4333 + 0.5))

        local state = ComputeState()
        if not state then
            content:Hide()
            MaybeRelayout(inst)
            return
        end
        -- Relaxed Animations (ns._motion): a gain on the shown bar eases; the first
        -- paint, a reveal and a new mode, faction, level or range snap.
        local ease = ns._motion and ns._motion.ease and bar:IsVisible() and bar._mKey == (state.tooltipLabel or state.label)
            and state.curV >= bar:GetValue() and select(2, bar:GetMinMaxValues()) == state.maxV
        if ns._motion then bar._mKey = state.tooltipLabel or state.label end
        content:Show()
        local showText = ns.GetXPRepTextDisplay(D()) ~= "off"
        nameText:SetShown(showText)
        -- Auto-size measure needs the XP-only bar extension (see below).
        inst._xpExtend = (state.isXP and 40) or 0

        -- Block color applies to the label; the bar keeps its accent/faction color.
        do
            local br, bgr, bb = BlockColorOf(blockCfg)
            nameText:SetTextColor(br, bgr, bb, 1)
        end

        restBar:Hide()
        bar:SetStatusBarColor(state.r, state.g, state.b, 1)
        bar:SetMinMaxValues(state.minV, state.maxV)
        if ease then bar:SetValue(state.curV, ns._motion.ease) else bar:SetValue(state.curV) end
        if state.rested > 0 then
            restBar:SetMinMaxValues(state.minV, state.maxV)
            restBar:SetValue(min(state.curV + state.rested, state.maxV))
            restBar:Show()
        end

        if not showText then
            -- SetText on a never-fonted FontString hard-errors; text Off from load never fonts it.
            ns.SetFont(nameText, textHeight, barCfg)
            nameText:SetText("")
            inst._xpExtend = 0
            local width = isSide and max(24, VSlotW(inst) - 8) or max(20, min(120, HBudget(inst, 300)))
            local height = max(2, floor(CONTENT_BASE * 0.2 + 0.5) - 1)
            content:SetSize(isSide and VSlotW(inst) or width, isSide and 40 or barH)
            barTrack:ClearAllPoints()
            barTrack:SetPoint("CENTER", content, "CENTER", 0, 0)
            barTrack:SetSize(width, height)
            barTrack:SetColorTexture(1, 1, 1, 0.1)
            bar:ClearAllPoints()
            bar:SetAllPoints(barTrack)
            restBar:ClearAllPoints(); restBar:SetAllPoints(bar)
        elseif isSide then
            -- Vertical branch: stacked label above the bar.
            local slotW = VSlotW(inst)
            local innerW = max(24, slotW - 8)
            _dbFitBuf[1] = state.label
            local fitSize = textHeight
            ns.SetFont(nameText, fitSize, barCfg)
            nameText:SetText(state.label)
            ns.SetWrappedText(nameText, innerW, "CENTER")
            nameText:ClearAllPoints()
            nameText:SetPoint("TOP", content, "TOP", 0, -3)
            local textH = ns.SnapToPixelGrid(nameText:GetStringHeight())
            local bH = 4
            barTrack:ClearAllPoints()
            barTrack:SetPoint("TOP", content, "TOP", 0, -(3 + textH + 3))
            barTrack:SetSize(innerW, bH)
            barTrack:SetColorTexture(1, 1, 1, 0.1)
            bar:ClearAllPoints()
            bar:SetSize(innerW, bH)
            bar:SetPoint("TOP", content, "TOP", 0, -(3 + textH + 3))
            restBar:ClearAllPoints(); restBar:SetAllPoints(bar)
            content:SetSize(slotW, max(3 + textH + 3 + bH + 3, 40))
        else
            local slotW = HBudget(inst, 300)
            slotW = max(slotW, 60)
            local bH = max(2, floor(CONTENT_BASE * 0.2 + 0.5) - 1)

            -- No icon: text on top, bar underneath sharing the left edge, stack centered in the bar height. The bar tracks the TEXT width.
            _dbFitBuf[1] = state.label
            local fitSize = textHeight
            ns.SetFont(nameText, fitSize, barCfg)
            -- The label's place along the bar (the XP bar runs past it). The Text
            -- Align dropdown writes labelAlign beside align, so a block keeps its
            -- left label until an alignment is picked there.
            local align = blockCfg.labelAlign or "LEFT"
            local textPoint = align == "LEFT" and "TOPLEFT" or align == "RIGHT" and "TOPRIGHT" or "TOP"
            ns.ResetInlineText(nameText, align)
            nameText:SetText(state.label)

            local textW = nameText:GetStringWidth() or 0
            local maxTextW = max(20, slotW)
            if textW > maxTextW then
                textW = maxTextW
                nameText:SetWidth(textW)
            end
            if textW < 20 then textW = 20 end
            if ns.SnapToPixelGrid then textW = ns.SnapToPixelGrid(textW) end

            -- XP mode only: the bar runs 40px past the text's right edge (rep and professions keep bar width = text width).
            local barW = textW
            if state.isXP then barW = min(textW + 40, maxTextW) end

            local textH = ns.SnapToPixelGrid(nameText:GetStringHeight() or textHeight)
            local stackH = textH + 2 + bH
            local pad = max(0, floor((barH - stackH) / 2 + 0.5))
            content:SetSize(min(slotW, barW), barH)
            nameText:ClearAllPoints()
            nameText:SetPoint(textPoint, content, textPoint, 0, -pad)
            barTrack:ClearAllPoints()
            barTrack:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(pad + textH + 2))
            barTrack:SetSize(barW, bH)
            barTrack:SetColorTexture(1, 1, 1, 0.1)
            bar:ClearAllPoints(); bar:SetSize(barW, bH)
            bar:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(pad + textH + 2))
            restBar:ClearAllPoints(); restBar:SetAllPoints(bar)
        end
        -- Relaxed Animations (ns._motion): a gain counts the label up to the one above.
        if ns._motion then XPRepCount(inst, nameText, state, showText, GetProgressValues, ProgressLabel) end
        MaybeRelayout(inst)
    end

    inst.eventFrame = MakeEventFrame(inst, function(self)
        self:Refresh()
    end)

    function inst:Enable()
        content:Show()
        RegisterInstEvents(self)
    end

    function inst:Disable()
        UnregisterInstEvents(self)
        content:Hide()
        -- Relaxed Animations: the first paint after a re-enable snaps.
        if ns._motion then bar._mKey = nil end
    end

    function inst:GetAutoLength()
        -- Nothing to render (rep with no watched faction, or below-max with no XP source):
        -- claim no length so the solver reserves no dead gap; the changed-extent relayout gate restores the width when content returns.
        if not content:IsShown() then return 0 end
        local barH = barCtx.GetThickness()
        if barCtx.IsVertical() then
            return max(content:GetHeight() or 40, 40)
        end
        -- Auto size tracks the live text width (the bar matches it, plus the XP-only 40px extension). No icon term: text + bar only.
        -- A count measures the painted label (Relaxed Animations, K.CountPaint).
        local tw = self._mW or nameText:GetStringWidth() or 0
        local extend = self._xpExtend or 0
        -- The label is never cut below 60; no label counts as 120.
        self._edbCut, self._edbCutAdd = (tw < 20 and 120 or 60) + extend, extend
        if tw < 20 then tw = 120 end
        return tw + extend
    end

    function inst:Destroy()
        self._dead = true
        content:Hide()
    end

    return inst
end
