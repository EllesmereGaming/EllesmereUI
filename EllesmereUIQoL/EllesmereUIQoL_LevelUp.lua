if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_LevelUp.lua
--  Level Up Toast (Quality of Life > General; account-wide
--  EllesmereUIDB.levelUpToast, on by default: only Off is saved, as false).
--  When the player levels up, a quiet toast near the top of the screen, with
--  no panel or backdrop (owner pick 2026-12-16, option G of the restyle): the
--  new level on the left, a solid hairline in the accent color, then
--  "Level Up" in the accent over a line of what the level
--  gave (health, mana, the main stat; owner 2026-11-29: never the talent
--  point, the same one every level, nor stamina, which the health gain
--  already says, nor the other stats), read from the level-up event itself,
--  and on WoW Forever a line under it with the spells this level opens at a
--  trainer, only when it opens any. All of it on the toast's middle line.
--  Nothing to set but the switch.
--
--  It takes the place of Blizzard's own level-up toast: the event toast whose
--  eventType is LevelUp is ended as it comes up, through the ending Hide Top
--  Screen Banners uses (ns.EndEventToast, EllesmereUIQoL.lua). Blizzard's
--  other level toasts (a new spell, a dungeon) still show where they always
--  do, behind this one where the two meet.
--
--  Its motion is the feature's own (owner 2026-12-01), whatever the Relaxed
--  Animations picks: it fades in, its hairline draws out from its middle and
--  its numbers count up, and after its hold it fades out slowly, through the
--  motion engine's toast path (EllesmereUI.Motion.Toast, taken at the first
--  show).
--
--  Turned off: nothing exists but these functions. On: PLAYER_LEVEL_UP alone;
--  the toast is built at its first show; the Blizzard toast hooks go in once
--  and return at once while off. Ticking the option plays a preview.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local EllesmereUI = EllesmereUI

local floor, max = math.floor, math.max
local IsSecret = EllesmereUI.IsSecret

local FONT_DIR = EllesmereUI.MEDIA_PATH .. "fonts\\"
local NUMBER_FONT = FONT_DIR .. "Barlow Condensed.ttf"
local TEXT_FONT = FONT_DIR .. "FiraSans Medium.ttf"

-- The layout, in UI units around the toast's centre: the number, GAP, the
-- hairline, GAP, the words; the whole centred, the words' block centred on
-- the middle line, one line of words STEP below the last.
local WIDTH = 640
local NUMBER_SIZE = 64
local LABEL_SIZE = 13
local GAIN_SIZE = 13
local GAP = 16             -- the number to the hairline, the hairline to the words
local LINE_H = 52          -- the hairline's height
local NUMBER_H = 52        -- the number's height on the middle line
local TEXT_H = 15          -- one line of words
local STEP = 19            -- one line of words to the next, top to top
local GAIN_GAP = 14        -- between two gains
local HOLD = 5             -- seconds from the show to the leave
-- The toast's bottom edge below UIParent's top. It reaches into Blizzard's
-- event toast area (from -190 down, HIGH strata), so a toast Blizzard shows
-- right after a level (a new spell) comes up behind this one.
local BOTTOM_Y = -284
-- Over everything but tooltips: the error text (DIALOG), Blizzard's toasts
-- and the settings window, which the option's preview plays over.
local STRATA = "FULLSCREEN_DIALOG"

local NAME_R, NAME_G, NAME_B = 0.78, 0.80, 0.81      -- a gain's name
-- A gain's number, its + sign included, in a soft color of its kind (owner
-- 2026-11-29): health green, mana blue, and the main stat in a color of the
-- stat shown (Strength red-orange, Agility gold, Intellect violet: none near
-- the other two). The trainer line's count takes the accent.
local HEALTH_C = { 0.49, 0.85, 0.53 }
local MANA_C   = { 0.47, 0.69, 1.00 }
local STAT_C   = {
    [3] = { 1.00, 0.55, 0.42 },   -- Strength
    [4] = { 1.00, 0.84, 0.40 },   -- Agility
    [6] = { 0.75, 0.62, 1.00 },   -- Intellect
}
local NUMBER_R, NUMBER_G, NUMBER_B = 0.965, 0.969, 0.973
local LINE_ALPHA = 0.9

-- The payload's gains, kept per kind: health, power (mana: Blizzard's own
-- level-up lines call it that; a class whose power has a fixed top gains none),
-- then Strength, Agility, Stamina, Intellect and Spirit (WoW Forever's payload
-- alone has Spirit). The toast shows health, mana and the main stat.
local KIND_N = 7
local STAT_FALLBACK = { "Strength", "Agility", "Stamina", "Intellect", "Spirit" }

local function KindName(i)
    if i == 1 then return HEALTH or "Health" end
    if i == 2 then return MANA or "Mana" end
    return _G["SPELL_STAT" .. (i - 2) .. "_NAME"] or STAT_FALLBACK[i - 2]
end

-- The main stat's kind on retail: the spec's (its LE_UNIT_STAT index: 1
-- Strength, 2 Agility, 4 Intellect), nil when it names none.
local STAT_KIND = { [1] = 3, [2] = 4, [4] = 6 }
local MAIN_KINDS = { 3, 4, 6 }
local function SpecStatKind()
    if EllesmereUI.IS_FOREVER then return nil end
    local spec = C_SpecializationInfo.GetSpecialization()
    if not spec or spec <= 0 then return nil end
    local _, _, _, _, _, stat = C_SpecializationInfo.GetSpecializationInfo(spec)
    return STAT_KIND[stat]
end

local enabled = false
local toast, label, number, line, holdGroup, trainer
local T                           -- the motion engine's toast path, taken by Build
local totals = { 0, 0, 0, 0, 0, 0, 0 }
local trainerN = 0                -- spells opened at a trainer by the levels on the toast

-- The stat the toast shows (its kind): the spec's main stat on retail; on WoW
-- Forever, which has none (one spec per class), the one of Strength, Agility
-- and Intellect that rose most (owner pick 2026-11-29), the first of them on
-- a tie; retail falls back to that too while its spec names no main stat.
-- nil while none of the three rose.
local function MainStatKind()
    local k = SpecStatKind()
    if k then return k end
    local best, bestV = nil, 0
    for _, kind in ipairs(MAIN_KINDS) do
        if totals[kind] > bestV then best, bestV = kind, totals[kind] end
    end
    return best
end

-- The gains line (built with the toast): per gain a number string (its kind's
-- color) and a name string (grey), GAIN_GAP between two gains, pooled by
-- position and kept. It is laid out from its FINAL numbers' widths, so a
-- count changes the digits alone: the names never move (owner 2026-11-29:
-- the numbers' space is held, as the Mythic+ timer holds its clock's). vals:
-- each gain's total, fin: its final text, n: the gains shown.
local row
local progress = 1                -- where the count stands (0 .. 1)
local relaid = false              -- the one next-frame layout of this show is asked for
local laidLines = 0               -- the lines of words under the label, at the last layout
local Leave

-- The hairline: where its grow stands (0 .. 1), its left (UI units), its top
-- below the toast's and its whole height (whole pixels), the cut last written.
local lineP = 1
local lineX, lineTop, lineFull, lineCut = 0, 0, 0, -1

-- The hairline at point p of its grow (0 = none, 1 = whole), cut by whole
-- pixels at both ends: it grows from its middle with its ends always on the
-- pixel grid. (Drawn by a Scale animation, the whole line blinked as the
-- scale settled; its alpha read clean throughout, owner's trace 2026-12-16.)
-- Writes only when the cut changes.
local function WriteLine(_, p)
    lineP = p
    local cut = floor((1 - p) * lineFull / 2 + 0.5)
    if cut == lineCut then return end
    lineCut = cut
    local h = lineFull - 2 * cut
    if h <= 0 then
        line:Hide()
        return
    end
    local m = EllesmereUI.PP.mult
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", toast, "TOP", lineX, -(lineTop + cut) * m)
    line:SetSize(m, h * m)
    line:Show()
end

-- Writes every gain at point p of the count (0 = all zero, 1 = the totals):
-- the count's write, and the toast's own write when nothing counts.
local function WriteGains(_, p)
    progress = p
    local nums, vals = row.nums, row.vals
    for k = 1, row.n do nums[k]:SetFormattedText("+%d", floor(vals[k] * p + 0.5)) end
end

local function Seg(list, k, cr, cg, cb)
    local fs = list[k]
    if not fs then
        fs = toast:CreateFontString(nil, "OVERLAY")
        EllesmereUI.SetFontFamily(fs, TEXT_FONT, GAIN_SIZE, "", true)
        fs:SetTextColor(cr, cg, cb)
        list[k] = fs
    end
    return fs
end

-- Writes each gain's final text (the caller writes the count's value after)
-- and returns the line's width, and whether a string read no width (its font
-- not loaded yet).
local function MeasureRow(r)
    local nums, names, fin = r.nums, r.names, r.fin
    local total, blank = 0, false
    for k = 1, r.n do
        nums[k]:SetText(fin[k])
        local w = nums[k]:GetStringWidth() or 0
        local wn = names[k]:GetStringWidth() or 0
        if w <= 0 or wn <= 0 then blank = true end
        total = total + w + wn + (k > 1 and GAIN_GAP or 0)
    end
    return total, blank
end

-- Places the line's strings side by side from x, their tops at y (both from
-- the toast's centre), at the final texts' widths; hides the unused ones.
local function PlaceRow(r, x, y)
    local nums, names = r.nums, r.names
    for k = 1, r.n do
        if k > 1 then x = x + GAIN_GAP end
        local num, name = nums[k], names[k]
        num:ClearAllPoints()
        num:SetPoint("TOPLEFT", toast, "CENTER", x, y)
        num:Show()
        x = x + (num:GetStringWidth() or 0)
        name:ClearAllPoints()
        name:SetPoint("TOPLEFT", toast, "CENTER", x, y)
        name:Show()
        x = x + (name:GetStringWidth() or 0)
    end
    for k = r.n + 1, #nums do nums[k]:Hide() end
    for k = r.n + 1, #names do names[k]:Hide() end
end

-- The tallest of the number, the hairline and the words' block, a little room.
local function Height(lines)
    return max(NUMBER_H, LINE_H, TEXT_H + lines * STEP) + 4
end

-- Lays the toast out from its final texts: the number, the hairline, then the
-- label over the gains and the trainer line (lines: how many of those two
-- show), the whole centred on the toast and the words' block on its middle
-- line. Returns whether a string read no width.
local function Layout(lines)
    local PP = EllesmereUI.PP
    laidLines = lines
    local gainsW, blank = MeasureRow(row)
    local numW = number:GetStringWidth() or 0
    local labelW = label:GetStringWidth() or 0
    local trainerW = trainer:IsShown() and (trainer:GetStringWidth() or 0) or 0
    if numW <= 0 or labelW <= 0 then blank = true end
    local x = -floor((numW + 2 * GAP + max(labelW, gainsW, trainerW)) / 2 + 0.5)
    number:ClearAllPoints()
    number:SetPoint("LEFT", toast, "CENTER", x, 0)
    x = x + numW + GAP
    -- The hairline: on whole pixels, hung from the toast's top (centred, odd
    -- and even pixel heights would put its ends on half pixels), written at
    -- where its grow stands.
    local m = PP.mult
    lineX = PP.Scale(floor(x + 0.5))
    lineTop = floor(PP.Scale(floor((Height(lines) - LINE_H) / 2)) / m + 0.5)
    lineFull = floor(PP.Scale(LINE_H) / m + 0.5)
    lineCut = -1
    WriteLine(nil, lineP)
    x = x + GAP
    local y = floor((TEXT_H + lines * STEP) / 2 + 0.5)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", toast, "CENTER", x, y)
    y = y - STEP
    PlaceRow(row, x, y)
    if row.n > 0 then y = y - STEP end
    if trainer:IsShown() then
        trainer:ClearAllPoints()
        trainer:SetPoint("TOPLEFT", toast, "CENTER", x, y)
    end
    return blank
end

-- The layout once more on the next frame, when a string read no width as
-- the toast showed (its font file loading): the count's value written back.
local function Relay()
    if not (toast and toast:IsShown()) then return end
    Layout(laidLines)
    WriteGains(nil, progress)
end

-- WoW Forever: the spells a level opens at a trainer, read from the spell book
-- as Blizzard's own reads it (a spell not learned yet is a FutureSpell item,
-- shown as Trainable once its level is reached): those learned at exactly
-- that level. Retail learns its spells by itself: none.
local function TrainerSpells(level)
    if not EllesmereUI.IS_FOREVER then return 0 end
    local SB = C_SpellBook
    local FUTURE, BANK = Enum.SpellBookItemType.FutureSpell, Enum.SpellBookSpellBank.Player
    local n = 0
    for i = 1, SB.GetNumSpellBookSkillLines() or 0 do
        local info = SB.GetSpellBookSkillLineInfo(i)
        if info and not info.shouldHide and not info.offSpecID then
            local first = info.itemIndexOffset
            for slot = first + 1, first + info.numSpellBookItems do
                if SB.GetSpellBookItemType(slot, BANK) == FUTURE
                    and SB.GetSpellBookItemLevelLearned(slot, BANK) == level then
                    n = n + 1
                end
            end
        end
    end
    return n
end

-- One gain on the line, when its kind rose (kind nil: nothing).
local function AddGain(r, i)
    local v = i and totals[i]
    if not v or v <= 0 then return end
    local k = r.n + 1
    r.n = k
    r.vals[k], r.fin[k] = v, "+" .. v
    -- A pooled number string holds another kind from one level to the next:
    -- its color is written with every gain.
    local c = (i == 1 and HEALTH_C) or (i == 2 and MANA_C) or STAT_C[i]
    Seg(r.nums, k, 1, 1, 1):SetTextColor(c[1], c[2], c[3])
    Seg(r.names, k, NAME_R, NAME_G, NAME_B):SetText(" " .. KindName(i))
end

-- Fills the toast's words and lays it out: the gains (health, mana, the main
-- stat), then the trainer line under them while the levels opened a spell
-- there. Returns how many of those two lines show.
local function Compose()
    local r = row
    r.n = 0
    AddGain(r, 1)
    AddGain(r, 2)
    AddGain(r, MainStatKind())
    local lines = r.n > 0 and 1 or 0
    if trainerN > 0 then
        local accent = EllesmereUI.ELLESMERE_GREEN
        local n = EllesmereUI.HexColor(accent.r, accent.g, accent.b) .. trainerN .. "|r"
        trainer:SetText(trainerN == 1 and EllesmereUI.Lf("%1$s new spell to learn at your trainer", n)
            or EllesmereUI.Lf("%1$s new spells to learn at your trainer", n))
        trainer:Show()
        lines = lines + 1
    else
        trainer:Hide()
    end
    if Layout(lines) and not relaid then
        relaid = true
        C_Timer.After(0, Relay)
    end
    return lines
end

local function Build()
    if toast then return end
    T = EllesmereUI.Motion.Toast()
    toast = CreateFrame("Frame", nil, UIParent)
    toast:SetSize(WIDTH, Height(1))
    toast:SetFrameStrata(STRATA)
    toast:EnableMouse(false)
    toast:Hide()

    -- Placed by Layout, as are the number, the hairline and the gains.
    label = toast:CreateFontString(nil, "OVERLAY")
    EllesmereUI.SetFontFamily(label, TEXT_FONT, LABEL_SIZE, "", true)
    label:SetText(EllesmereUI.L("Level Up"))

    number = toast:CreateFontString(nil, "OVERLAY")
    EllesmereUI.SetScaledFont(number, NUMBER_FONT, NUMBER_SIZE, "")
    number:SetShadowColor(0, 0, 0, 0.85)
    number:SetShadowOffset(1, -1)
    number:SetTextColor(NUMBER_R, NUMBER_G, NUMBER_B)

    line = toast:CreateTexture(nil, "ARTWORK")

    row = { n = 0, nums = {}, names = {}, vals = {}, fin = {} }

    -- The trainer line (WoW Forever): one string, the count in the accent.
    trainer = toast:CreateFontString(nil, "OVERLAY")
    EllesmereUI.SetFontFamily(trainer, TEXT_FONT, GAIN_SIZE, "", true)
    trainer:SetTextColor(NAME_R, NAME_G, NAME_B)
    trainer:Hide()

    -- The hold: one plain animation that only times it, played again by
    -- every show, so nothing is made per level.
    holdGroup = toast:CreateAnimationGroup()
    local hold = holdGroup:CreateAnimation("Animation")
    hold:SetDuration(HOLD)
    holdGroup:SetScript("OnFinished", function() Leave() end)
end

local function HideToast(f)
    f:Hide()
end

Leave = function()
    if not T.Depart(toast, "toast", HideToast) then toast:Hide() end
end

-- The count from zero (lead: the toast's own, played whatever the picks, never
-- refused by a level-up's burst, and it runs the engine's 1 s, past the
-- toast's fade); refused (a loading screen, Unlock Mode), the totals at once.
local function StartCount()
    WriteGains(toast, 0)
    if T.Count(toast, 0, 1, WriteGains, true) then return end
    WriteGains(toast, 1)
end

-- The hairline grows from nothing over the count's second, with the show: a
-- second count of the engine's, on the line (started while it shows, then
-- cut to nothing); refused, it stands whole at once.
local function GrowLine()
    if T.Count(line, 0, 1, WriteLine, true) then
        WriteLine(line, 0)
        return
    end
    WriteLine(line, 1)
end

-- Shows the toast for level with the totals. fresh: the totals start over
-- (else they were added to the ones on screen, which keep their count).
local function Present(level, fresh)
    local PP = EllesmereUI.PP
    local accent = EllesmereUI.ELLESMERE_GREEN
    label:SetTextColor(accent.r, accent.g, accent.b)
    line:SetColorTexture(accent.r, accent.g, accent.b, LINE_ALPHA)
    number:SetFormattedText("%d", level)
    if not toast:IsShown() then relaid = false end
    local lines = Compose()
    toast:ClearAllPoints()
    toast:SetPoint("BOTTOM", UIParent, "TOP", 0, PP.Scale(BOTTOM_Y))
    toast:SetHeight(PP.Scale(Height(lines)))
    holdGroup:Stop()
    if toast:IsShown() then
        -- Up already (another level within the hold, or one that came while
        -- it faded out): it stays where it is and its hold starts over.
        T.Stay(toast)
        if fresh then StartCount() else WriteGains(toast, progress) end
    else
        toast:SetAlpha(1)
        toast:Show()
        T.Arrive(toast, "toast")
        GrowLine()
        StartCount()
    end
    holdGroup:Play()
end

-- A plain gain: a secret, a value that is not a number or one not above zero
-- shows nothing (tested before any compare).
local function Gain(v)
    if type(v) ~= "number" or IsSecret(v) or v ~= v or v <= 0 then return 0 end
    return floor(v + 0.5)
end

-- The payload's talent points and PvP talent slots are not shown (the same one
-- every level).
local function OnLevelUp(_, _, level, health, power, _, _, str, agi, sta, int, spi)
    if not enabled then return end
    level = Gain(level)
    if level <= 0 then return end
    Build()
    local fresh = not toast:IsShown() or T.Departing(toast)
    if fresh then
        for i = 1, KIND_N do totals[i] = 0 end
        trainerN = 0
    end
    trainerN = trainerN + TrainerSpells(level)
    totals[1] = totals[1] + Gain(health)
    totals[2] = totals[2] + Gain(power)
    totals[3] = totals[3] + Gain(str)
    totals[4] = totals[4] + Gain(agi)
    totals[5] = totals[5] + Gain(sta)
    totals[6] = totals[6] + Gain(int)
    totals[7] = totals[7] + Gain(spi)
    Present(level, fresh)
end

-- The preview the option's tick plays: the player's own level and a typical
-- level's gains (the spec's main stat on retail; on WoW Forever Intellect for
-- a mana user, else Strength, and two spells at the trainer).
local function Preview()
    if not enabled then return end
    Build()
    local mana = UnitPowerType("player") == (Enum.PowerType and Enum.PowerType.Mana or 0)
    for i = 1, KIND_N do totals[i] = 0 end
    totals[1] = 24
    totals[2] = mana and 30 or 0
    totals[SpecStatKind() or (mana and 6 or 3)] = 1
    trainerN = EllesmereUI.IS_FOREVER and 2 or 0
    local level = Gain(UnitLevel("player"))
    if level <= 0 then level = 1 end
    Present(level, true)
end

-------------------------------------------------------------------------------
--  Blizzard's level-up toast gives way: ended as it comes up (or as a queued
--  one becomes current), never another toast. Hide Top Screen Banners ends
--  every toast itself, so this stands aside while it is on.
-------------------------------------------------------------------------------
local LEVEL_TOAST = Enum.EventToastEventType and Enum.EventToastEventType.LevelUp
local hooked = false

local function EndBlizzardToast()
    if not enabled then return end
    local db = EllesmereUIDB
    if db and db.hideBanners then return end
    ns.EndEventToast(LEVEL_TOAST)
end

local function HookBlizzardToast()
    if hooked or not LEVEL_TOAST or not EventToastManagerFrame
        or type(TopBannerManager_Show) ~= "function" or type(TopBannerManager_BannerFinished) ~= "function" then
        return
    end
    hooked = true
    hooksecurefunc("TopBannerManager_Show", EndBlizzardToast)
    hooksecurefunc("TopBannerManager_BannerFinished", EndBlizzardToast)
end

-------------------------------------------------------------------------------
--  The switch
-------------------------------------------------------------------------------
local eventFrame

-- On by default (owner 2026-11-28): unset is on, only Off is saved (false).
local function Wanted()
    return not (EllesmereUIDB and EllesmereUIDB.levelUpToast == false)
end

local function Apply()
    enabled = Wanted()
    if enabled then
        if not eventFrame then
            eventFrame = CreateFrame("Frame")
            eventFrame:SetScript("OnEvent", OnLevelUp)
        end
        eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
        HookBlizzardToast()
        return
    end
    if eventFrame then eventFrame:UnregisterEvent("PLAYER_LEVEL_UP") end
    if toast and toast:IsShown() then
        holdGroup:Stop()
        T.Settle(toast)
        T.Settle(line)
        toast:Hide()
    end
end

EllesmereUI._applyLevelUpToast = Apply
EllesmereUI._previewLevelUpToast = Preview

if Wanted() then Apply() end
