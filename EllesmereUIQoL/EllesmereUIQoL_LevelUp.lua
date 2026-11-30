if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_LevelUp.lua
--  Level Up Toast (Quality of Life > General; account-wide
--  EllesmereUIDB.levelUpToast, on by default: only Off is saved, as false).
--  When the player levels up, a quiet toast near the top of the screen: a
--  small, widely spaced LEVEL label in the accent color, the new level in a
--  large light face, a short accent line, and a line of what the level gave
--  (health, mana, the main stat; owner 2026-11-29: never the talent point,
--  the same one every level, nor stamina, which the health gain already says,
--  nor the other stats), read from the level-up event itself, and on WoW
--  Forever a line under it with the spells this level opens at a trainer,
--  only when it opens any. Nothing to set but the switch.
--
--  It takes the place of Blizzard's own level-up toast: the event toast whose
--  eventType is LevelUp is ended as it comes up, through the ending Hide Top
--  Screen Banners uses (ns.EndEventToast, EllesmereUIQoL.lua). Blizzard's
--  other level toasts (a new spell, a dungeon) still show where they always
--  do, behind this one where the two meet.
--
--  Relaxed Animations, the Toasts category: it fades in, its line draws out
--  from its centre and its numbers count up (with Counting Numbers), and after
--  its hold it fades out slowly. Off: the same layout shows and hides at once.
--
--  Turned off: nothing exists but these functions. On: PLAYER_LEVEL_UP alone;
--  the toast is built at its first show; the Blizzard toast hooks go in once
--  and return at once while off. Ticking the option plays a preview.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local EllesmereUI = EllesmereUI

local floor = math.floor
local IsSecret = EllesmereUI.IsSecret

local FONT_DIR = EllesmereUI.MEDIA_PATH .. "fonts\\"
local NUMBER_FONT = FONT_DIR .. "FiraSans Light.ttf"
local TEXT_FONT = FONT_DIR .. "FiraSans Medium.ttf"

-- The layout, in UI units from the toast's top: the label's caps sit about 19
-- above the number's, the line 6 under the number's baseline, the gains'
-- caps 13 under the line (FiraSans: ascender 0.935 em, caps 0.69 em).
local WIDTH = 640
local LABEL_SIZE = 12
local NUMBER_SIZE = 64
local GAIN_SIZE = 13
local NUMBER_Y = -15
local LINE_Y = -81
local LINE_W = 120
local GAINS_Y = -91
local GAIN_STEP = 18       -- the trainer line under the gains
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
local DOT_R, DOT_G, DOT_B = 0.431, 0.455, 0.471       -- the dot between two gains
local NUMBER_R, NUMBER_G, NUMBER_B = 0.965, 0.969, 0.973
local LINE_ALPHA = 0.9
local SEP = "  \194\183  "                            -- the dot between two gains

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

-- The label's text: ASCII letters in capitals (other scripts keep their own),
-- one space after every character but the last, for its wide spacing.
local function Tracked(s)
    return (s:upper():gsub("([%z\1-\127\194-\244][\128-\191]*)", "%1 "):gsub(" $", ""))
end

local enabled = false
local toast, label, number, line, holdGroup, trainer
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

-- The gains line (built with the toast): per gain a number string (its kind's color) and
-- a name string (grey), a dot string between two gains, pooled by position and
-- kept. It is laid out from its FINAL numbers' widths, so a count changes the
-- digits alone: the names and dots never move (owner 2026-11-29: the numbers'
-- space is held, as the Mythic+ timer holds its clock's). vals: each gain's
-- total, fin: its final text, n: the gains shown.
local row
local progress = 1                -- where the count stands (0 .. 1)
local relaid = false              -- the one next-frame layout of this show is asked for
local Leave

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

-- Places one line's strings side by side, centred on the toast, from the
-- final texts (each number written at its total to be measured; the caller
-- writes the count's value after). Returns 1 for a line that shows, 0 else,
-- and whether a string read no width (its font not loaded yet).
local function LayRow(r)
    local n, nums, names, dots, fin = r.n, r.nums, r.names, r.dots, r.fin
    local total, blank = 0, false
    for k = 1, n do
        nums[k]:SetText(fin[k])
        local w = nums[k]:GetStringWidth() or 0
        local wn = names[k]:GetStringWidth() or 0
        if w <= 0 or wn <= 0 then blank = true end
        total = total + w + wn
        if k > 1 then total = total + (dots[k - 1]:GetStringWidth() or 0) end
    end
    local x = -total / 2
    for k = 1, n do
        if k > 1 then
            local d = dots[k - 1]
            d:ClearAllPoints()
            d:SetPoint("TOPLEFT", toast, "TOP", x, r.y)
            d:Show()
            x = x + (d:GetStringWidth() or 0)
        end
        local num, name = nums[k], names[k]
        num:ClearAllPoints()
        num:SetPoint("TOPLEFT", toast, "TOP", x, r.y)
        num:Show()
        x = x + (num:GetStringWidth() or 0)
        name:ClearAllPoints()
        name:SetPoint("TOPLEFT", toast, "TOP", x, r.y)
        name:Show()
        x = x + (name:GetStringWidth() or 0)
    end
    for k = n + 1, #nums do nums[k]:Hide() end
    for k = n + 1, #names do names[k]:Hide() end
    for k = math.max(n, 1), #dots do dots[k]:Hide() end
    return n > 0 and 1 or 0, blank
end

-- The layout once more on the next frame, when a string read no width as
-- the toast showed (its font file loading): the count's value written back.
local function Relay()
    if not (toast and toast:IsShown()) then return end
    LayRow(row)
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
    if k > 1 then Seg(r.dots, k - 1, DOT_R, DOT_G, DOT_B):SetText(SEP) end
end

-- Lays the toast's lines out: the gains (health, mana, the main stat), then
-- the trainer line under them while the levels opened a spell there. Returns
-- the number of lines.
local function Compose()
    local r = row
    r.n = 0
    AddGain(r, 1)
    AddGain(r, 2)
    AddGain(r, MainStatKind())
    local lines, blank = LayRow(r)
    if blank and not relaid then
        relaid = true
        C_Timer.After(0, Relay)
    end
    if trainerN > 0 then
        local accent = EllesmereUI.ELLESMERE_GREEN
        local n = EllesmereUI.HexColor(accent.r, accent.g, accent.b) .. trainerN .. "|r"
        trainer:SetText(trainerN == 1 and EllesmereUI.Lf("%1$s new spell to learn at your trainer", n)
            or EllesmereUI.Lf("%1$s new spells to learn at your trainer", n))
        trainer:ClearAllPoints()
        trainer:SetPoint("TOP", toast, "TOP", 0, GAINS_Y - lines * GAIN_STEP)
        trainer:Show()
        lines = lines + 1
    else
        trainer:Hide()
    end
    return lines
end

local function Height(lines)
    if lines == 0 then return -LINE_Y + 4 end
    return -GAINS_Y + GAIN_SIZE + 4 + (lines - 1) * GAIN_STEP
end

local function Build()
    if toast then return end
    toast = CreateFrame("Frame", nil, UIParent)
    toast:SetSize(WIDTH, Height(1))
    toast:SetFrameStrata(STRATA)
    toast:EnableMouse(false)
    toast:Hide()

    label = toast:CreateFontString(nil, "OVERLAY")
    EllesmereUI.SetFontFamily(label, TEXT_FONT, LABEL_SIZE, "", true)
    label:SetPoint("TOP", toast, "TOP", 0, 0)
    label:SetText(Tracked(LEVEL or "Level"))

    number = toast:CreateFontString(nil, "OVERLAY")
    number:SetFont(NUMBER_FONT, NUMBER_SIZE, "")
    number:SetShadowColor(0, 0, 0, 0.85)
    number:SetShadowOffset(1, -1)
    number:SetTextColor(NUMBER_R, NUMBER_G, NUMBER_B)
    number:SetPoint("TOP", toast, "TOP", 0, NUMBER_Y)

    line = toast:CreateTexture(nil, "ARTWORK")

    row = { y = GAINS_Y, n = 0, nums = {}, names = {}, dots = {}, vals = {}, fin = {} }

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
    local M = ns._motion
    if not (M and M.Depart(toast, "toast", HideToast)) then toast:Hide() end
end

-- The count from zero under the Toasts and Counting Numbers categories (lead:
-- a level-up's burst never refuses it, and it runs the engine's 1 s, past the
-- toast's fade); refused, the totals at once.
local function StartCount(M)
    if M and M.On("toasts") and M.On("counts") then
        WriteGains(toast, 0)
        if M.Count(toast, 0, 1, WriteGains, true) then return end
    end
    WriteGains(toast, 1)
end

-- Shows the toast for level with the totals. fresh: the totals start over
-- (else they were added to the ones on screen, which keep their count).
local function Present(level, fresh)
    local M = ns._motion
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
    line:ClearAllPoints()
    line:SetPoint("TOP", toast, "TOP", 0, PP.Scale(LINE_Y))
    line:SetSize(PP.Scale(LINE_W), PP.mult)
    holdGroup:Stop()
    if toast:IsShown() then
        -- Up already (another level within the hold, or one that came while
        -- it faded out): it stays where it is and its hold starts over.
        if M then M.Stay(toast) end
        if fresh then StartCount(M) else WriteGains(toast, progress) end
    else
        toast:SetAlpha(1)
        toast:Show()
        if M and M.On("toasts") then
            M.Arrive(toast, "toast")
            M.Draw(line)
        end
        StartCount(M)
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
    local M = ns._motion
    local fresh = not toast:IsShown() or (M ~= nil and M.Departing(toast))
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
        local M = ns._motion
        if M then
            M.Settle(toast)
            M.Settle(line)
        end
        toast:Hide()
    end
end

EllesmereUI._applyLevelUpToast = Apply
EllesmereUI._previewLevelUpToast = Preview

if Wanted() then Apply() end
