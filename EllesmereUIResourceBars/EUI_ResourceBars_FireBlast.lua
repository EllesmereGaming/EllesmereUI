if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ResourceBars_FireBlast.lua
--
--  Fire Mage Fire Blast Bar: Fire Blast charges as class resource pips. The
--  charge that is recharging fills its pip on the game's own timer, and Show
--  Recharge Timer puts its countdown on that pip.
--
--  The charge count and the recharge time are secret under cooldown
--  restrictions, so neither is read here. For each count k clip frames sit
--  between the fills of two invisible StatusBars fed the count: they span the
--  bar while the count is k and have no width otherwise, and the recharge fill
--  and timer drawn for count k live inside them.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
if not I or I.broken then return end
I.broken = true

local EllesmereUI = _G.EllesmereUI
local GetSpellChargeDuration = C_Spell.GetSpellChargeDuration
local ERB, pips, SPELL = I.ERB, I.pips, I.FIRE_BLAST_SPELL_ID
local ApplyBarOrientation, DrawFill = I.ApplyBarOrientation, I.PipTextureHelpers.DrawFill
local IMMEDIATE = Enum.StatusBarInterpolation.Immediate
local ELAPSED = Enum.StatusBarTimerDirection.ElapsedTime
local WHITE = "Interface\\Buttons\\WHITE8x8"

local CEIL_BIAS = 0.499   -- "%.0f" of remaining + bias reads as whole seconds rounded up
local CURVE_SPAN = 600    -- seconds the timer curve covers
local TEXT_ROOM = 40      -- px the timer clip reaches past the bar, plus the text offset

-- gates[k + 1] = { reach, pass, reachTex, passTex, clip, fill, fillTex, pip,
--                  textClip, textHost, text } for count k
local S = { gates = {} }
local driver = CreateFrame("Frame") -- inert until the bar is shown

local function GateBar(host, lo)
    local b = CreateFrame("StatusBar", nil, host)
    b:SetStatusBarTexture(WHITE)
    b:SetStatusBarColor(0, 0, 0, 0)
    b:SetMinMaxValues(lo, lo + 1)
    b:SetValue(lo)
    b:Show()
    return b
end

-- The gate bars run roomX past each end of the bar, so the active clip covers
-- a timer pushed sideways while an inactive one still has no width.
local function PlaceGateBar(b, host)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", host, "TOPLEFT", -S.roomX, 0)
    b:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", S.roomX, 0)
end

local function AnchorGate(c, G)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", G.passTex, "TOPRIGHT", 0, S.roomY)
    c:SetPoint("BOTTOMRIGHT", G.reachTex, "BOTTOMRIGHT", 0, -S.roomY)
end

-- Called after every value change of the gate bars.
local function AnchorClip(G)
    AnchorGate(G.clip, G)
    if G.textClip and S.timers then AnchorGate(G.textClip, G) end
end

local function HideGate(G)
    G.clip:Hide()
    if G.textClip then G.textClip:Hide() end
end

local function Gate(host, k)
    local G = S.gates[k + 1]
    if G then return G end
    G = {}
    G.reach = GateBar(host, k - 1) -- full once the count reaches k
    G.pass = GateBar(host, k)      -- full once the count passes k
    G.reachTex, G.passTex = G.reach:GetStatusBarTexture(), G.pass:GetStatusBarTexture()
    G.clip = CreateFrame("Frame", nil, host)
    G.clip:SetClipsChildren(true)
    G.fill = CreateFrame("StatusBar", nil, G.clip)
    S.gates[k + 1] = G
    return G
end

-- A charge gained has no other prompt; the module's 10 Hz poll does the rest.
driver:SetScript("OnEvent", function() I.UpdateSecondaryResource() end)

local function Layout(frame, sp)
    local n = S.n
    local g = ERB.db.profile.general
    local tex = EllesmereUI.ResolveTexturePath(_G._ERB_BarTextures, g.barTexture or "none", WHITE)
    local dx, dy = sp.textXOffset or 0, sp.textYOffset or 0
    S.roomX, S.roomY = TEXT_ROOM + math.abs(dx), TEXT_ROOM + math.abs(dy)
    local font = S.timers and ns.GetRBFont()
    if S.timers and not S.curve then
        S.curve = C_CurveUtil.CreateCurve()
        S.curve:SetType(Enum.LuaCurveType.Linear)
        S.curve:AddPoint(0, CEIL_BIAS)
        S.curve:AddPoint(CURVE_SPAN, CURVE_SPAN + CEIL_BIAS)
    end
    local ori = sp.pipOrientation or "HORIZONTAL"
    if ori == "VERTICAL" then ori = "VERTICAL_DOWN" end
    for k = 0, n - 1 do
        local G = Gate(frame, k)
        -- A clipping frame draws its children at its own level, so the timer
        -- gets a clip of its own above the pips, at the rune timers' level.
        if S.timers and not G.textClip then
            G.textClip = CreateFrame("Frame", nil, frame)
            G.textClip:SetClipsChildren(true)
            G.textHost = CreateFrame("Frame", nil, G.textClip)
            G.textHost:SetAllPoints(frame)
            G.text = G.textHost:CreateFontString(nil, "OVERLAY")
        end
        PlaceGateBar(G.reach, frame)
        PlaceGateBar(G.pass, frame)
        AnchorClip(G)
        local pip = pips[k + 1]
        G.pip = pip
        G.clip:SetFrameLevel(pip:GetFrameLevel())
        G.fill:SetFrameLevel(pip:GetFrameLevel())
        G.fill:ClearAllPoints()
        G.fill:SetAllPoints(pip)
        if G.fill._tex ~= tex then
            G.fill:SetStatusBarTexture(tex)
            G.fill._tex = tex
        end
        G.fillTex = G.fill:GetStatusBarTexture()
        if pip._blizzMask then ns.ERB_MaskTex(G.fillTex, pip._blizzMask) end
        if not S.continuous and G.fill._continuousClip then G.fill._continuousClip:Hide() end
        ApplyBarOrientation(G.fill, ori)
        if S.timers then
            G.textClip:SetFrameLevel(frame:GetFrameLevel() + 10)
            G.textClip:Show()
            local t = G.text
            ns.SetRBFont(t, font, sp.textSize or 9)
            t:SetTextColor(sp.textR or 1, sp.textG or 1, sp.textB or 1, 0.8)
            t:ClearAllPoints()
            t:SetPoint("CENTER", pip, "CENTER", dx, dy)
            t:SetText("")
        elseif G.textClip then
            G.textClip:Hide()
        end
        G.clip:Show()
    end
    for k = n + 1, #S.gates do HideGate(S.gates[k]) end
end

-- BuildBars, with the class resource built: any power other than Fire Blast
-- parks the overlay and its events.
function ns.ERB_FireBlastSync(frame, sp, power, n)
    if power ~= "FIRE_BLAST" then
        if S.on then
            S.on = false
            for k = 1, #S.gates do HideGate(S.gates[k]) end
            driver:UnregisterAllEvents()
        end
        return
    end
    S.on, S.n, S.frame = true, n, frame
    -- The timer is Resource Text, as the rune timers are.
    S.timers = sp.showText and ERB.db.profile.secondary.fireMageFireBlastTimers
    S.continuous = sp.useContinuousTexture
    Layout(frame, sp)
    driver:RegisterEvent("SPELL_UPDATE_CHARGES")
end

-- UpdateSecondaryResource, after the pips are painted, on every event and on
-- the module's 10 Hz poll. cur may be secret.
function ns.ERB_FireBlastPaint(cur, r, g, b, a)
    if not S.on then return end
    -- At full charges every clip has no width, so the recharge work is skipped.
    local full = not issecretvalue(cur) and cur >= S.n
    local dur = not full and GetSpellChargeDuration(SPELL)
    for k = 1, S.n do
        local G = S.gates[k]
        G.reach:SetValue(cur)
        G.pass:SetValue(cur)
        AnchorClip(G)
        G.fill:SetStatusBarColor(r * 0.75, g * 0.75, b * 0.75, a)
        if dur then
            G.fill:SetTimerDuration(dur, IMMEDIATE, ELAPSED)
            if S.timers then
                G.text:SetFormattedText("%.0f", dur:EvaluateRemainingDuration(S.curve))
            end
        end
        -- Fill Opacity and Continuous Texture, as the rune recharge fill takes them.
        local op = G.pip._fillOp
        G.fillTex:SetAlpha(op and op < 1 and op or a)
        if S.continuous then DrawFill(G.pip, G.fill) end
    end
    -- The timer replaces the count text, as the rune timers do.
    if S.timers then
        local ct = S.frame._countText
        if ct then ct:SetText("") end
    end
end

I.broken = false
