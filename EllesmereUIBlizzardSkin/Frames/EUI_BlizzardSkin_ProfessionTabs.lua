if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Profession window restyle (EllesmereUIDB.professionTabs, card "professions"),
-- WoW Forever and retail. Runs only while the card is skinned:
--   * Profession tabs. WoW Forever's own side tabs stay where Blizzard puts
--     them and take the house rim. Retail has none: its tabs are ours, in the
--     window's title row (a side column while the window is minimized or the
--     row has no room), and open the profession through
--     C_TradeSkillUI.OpenTradeSkill, out of combat. WoW Forever's Title Row
--     Tabs (EllesmereUIDB.professionTitleTabs, opt-in) draws ours there too;
--     Blizzard's profession tabs stay at the side out of sight, and its
--     overview tab sits invisible under our title-row tab for it (only its
--     own click opens that page).
--   * EllesmereUI.ProfessionTabs: other addons' tabs among ours (public API,
--     PLUGINS_API.md, API version 11).
--   * Recipe rows: icon, name in the crafted item's quality color and the
--     chance of a skill point in the recipe's difficulty color. Category
--     headers in the house look. The options' Recipe Rows switch the icon and
--     the chance, each shown unless false (EllesmereUIDB.professionRowIcons /
--     professionRowChance), applied at once; the Unlearned list's icon
--     follows the same switch.
--   * Two lists beside the window, switched from text toggles in the title row:
--     where a price addon is loaded, "Most profitable", the ten best crafts
--     in the list; and on WoW Forever, whose own list never shows them,
--     "Unlearned", the recipes yet to learn
--     (EllesmereUIDB.professionUnlearnedSort orders it: by skill level, by
--     name, or under the game's categories).
--   * A panel under the recipe: chance of a skill point with the orange /
--     yellow / green / grey breakpoints. Where the recipe leaves it no room it
--     shrinks to one line, or steps aside: it never covers the recipe's own
--     content or another addon's.
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

-------------------------------------------------------------------------------
--  Public API (PLUGINS_API.md, API version 11): another addon's tab among the
--  profession tabs. Defined while Blizzard Skins+ loads, whatever the
--  settings, so an addon may register at any time; its tab shows only while
--  IsHosting() (the tabs are ours: retail, and WoW Forever's Title Row Tabs).
--  Plain tables until a tab is drawn; every call into the addon is guarded.
-------------------------------------------------------------------------------
local addonSpecs, addonOrder, layoutCallbacks = {}, {}, {}
local apiLayout          -- set at install: one layout on the next frame
local hosting = false    -- the profession tabs are drawn by us
local inTitleRow = false -- and stand in the title row (not the side column)

local function Report(ok, err)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    return ok
end
-- One answer from another addon's function; nil when it raised.
local function CallSpec(fn)
    local ok, v = pcall(fn)
    if not ok then Report(ok, v) return nil end
    return v
end

local PT = {}
EllesmereUI.ProfessionTabs = PT
-- key: a unique string. spec: text (a string, or a function returning one),
-- onClick(key, mouseButton), and optionally isSelected() and isShown().
function PT.RegisterTab(key, spec)
    if type(key) ~= "string" or key == "" or addonSpecs[key] or type(spec) ~= "table" then return false end
    local text = spec.text
    if (type(text) ~= "string" and type(text) ~= "function") or type(spec.onClick) ~= "function" then return false end
    if spec.isSelected ~= nil and type(spec.isSelected) ~= "function" then return false end
    if spec.isShown ~= nil and type(spec.isShown) ~= "function" then return false end
    addonSpecs[key] = { text = text, onClick = spec.onClick, isSelected = spec.isSelected, isShown = spec.isShown }
    addonOrder[#addonOrder + 1] = key
    if apiLayout then apiLayout() end
    return true
end
function PT.UnregisterTab(key)
    if not addonSpecs[key] then return false end
    addonSpecs[key] = nil
    for i = #addonOrder, 1, -1 do
        if addonOrder[i] == key then table.remove(addonOrder, i) end
    end
    if apiLayout then apiLayout() end
    return true
end
function PT.IsHosting() return hosting end
function PT.IsInTitleRow() return hosting and inTitleRow end
-- A registered tab's text, selection or shown state changed.
function PT.Refresh() if apiLayout then apiLayout() end end
-- fn(hosting, inTitleRow) after every layout of the tabs.
function PT.RegisterLayoutCallback(fn)
    if type(fn) ~= "function" then return false end
    for i = 1, #layoutCallbacks do
        if layoutCallbacks[i] == fn then return false end
    end
    layoutCallbacks[#layoutCallbacks + 1] = fn
    return true
end

-- Read at file scope (the toggle reloads): nothing is created or registered
-- while the option is off, the card is at Blizz Default, window skins are
-- disabled, or under the Gamepad interface style.
do
    local db = EllesmereUIDB
    if not (db and db.professionTabs ~= false and db.reskinProfessions ~= false) then return end
    if EllesmereUI.PadGamepadUI() then return end
    -- Window Skins off altogether: the window stays stock, and so does this.
    if EllesmereUI.BlizzWindowSkinsKilled() then return end
end
-- WoW Forever's Title Row Tabs (the toggle reloads).
local TITLE_TABS = EllesmereUI.IS_FOREVER == true and EllesmereUIDB.professionTitleTabs == true

local WSkin = ns.WSkin
local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

if not (WSkin and WSkin.Tab and WSkin.SetTabSelection and WSkin.SetIconCrop and WSkin.Debounce
        and WSkin.AddBorder and WSkin.Font and WSkin.Shell and WSkin.GetFFD
        and WSkin.AccentBarColor and WSkin.AccentBarShown and WSkin.RegisterAccentUnderline and WSkin.OnLooksChanged
        and WSkin.ResolveTheme) then return end

local _, GetFD = EllesmereUI.NewFrameData()
local IsSecret = EllesmereUI.IsSecret
local events = CreateFrame("Frame")

local ROW_ICON = 14
-- The tabs stand in the shell's 25px top bar, their underline on its bottom edge.
local TAB_H, TAB_PAD = 23, 16
local MUTED = { 0.62, 0.64, 0.67 }
-- Enum.TradeskillRelativeDifficulty: Optimal, Medium, Easy, Trivial.
local DIFF = {
    [0] = { 1.00, 0.50, 0.25 },
    [1] = { 1.00, 0.82, 0.00 },
    [2] = { 0.25, 0.75, 0.25 },
    [3] = { 0.50, 0.50, 0.50 },
}

-- Recipe Rows: the icon and the skill-up chance, each shown unless switched off.
local function RowIcons() return EllesmereUIDB.professionRowIcons ~= false end
local function RowChance() return EllesmereUIDB.professionRowChance ~= false end

-- House font (theme face, outline and shadow), at a size.
local function Font(fs, size, r, g, b)
    WSkin.Font(fs, r, g, b, size)
end

-- A text's full width, whatever room it has now.
local function TextWidth(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    return ceil(w or 0)
end

-- One physical pixel in a frame's own units: the gap of the engine's tab rows
-- and the weight of its header rules.
local function OnePixel(frame)
    local PP = EllesmereUI.PP
    local es = frame:GetEffectiveScale()
    if PP and PP.perfect and es and es > 0.1 and es < 10 then return PP.perfect / es end
    return 1
end

-- House panel look inside the window: the engine's shaded fill over the
-- window's backdrop, and its 1px border. Not WSkin.Panel: that signs the
-- frame up for the engine's restrip pass, which fades every texture on it
-- (this frame's own fills and dividers too).
local function Box(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
    bg:SetColorTexture(0, 0, 0, 0.25)
    bg:SetAllPoints(frame)
    WSkin.AddBorder(frame)
end

-- A panel beside the window is a small window of its own, on the game world
-- and whatever else is on screen: the professions window's shell (its
-- backdrop, border style and corner radius, kept live by the engine) with the
-- title centered in the top bar, as the house dialogs have it. The frame gets
-- no textures of ours: the engine fades a shell's own.
local SIDE_TOP = 25   -- the shell's top bar
local function SideWindow(frame, text)
    WSkin.Shell("professions", frame)
    local title = frame:CreateFontString(nil, "OVERLAY")
    Font(title, 12, 1, 1, 1)
    title:SetText(text)
    local topBar = WSkin.GetFFD(frame).topBar
    if topBar and WSkin.CenteredWindowHeader then
        WSkin.CenteredWindowHeader(frame, topBar, title)
    else
        title:SetPoint("TOP", frame, "TOP", 0, -7)
    end
    return title
end

-------------------------------------------------------------------------------
--  Skill-up data. The yellow level is game data (SkillLineAbility), not in
--  the API (the grey level is: maxTrivialLevel):
--  EUI_BlizzardSkin_ProfessionTabsData<client>.lua holds both per
--  skillLineAbilityID. Green starts halfway from yellow to grey; past yellow
--  the chance falls in a straight line to 0 at grey. WoW Forever's data also
--  has the recipes that turn grey straight from orange (grey = yellow): no
--  chance to show for those, but a level to order the Unlearned list by.
-------------------------------------------------------------------------------
local skillUps
local function SkillUps(id)
    if not skillUps then
        local data = ns.ProfessionSkillUpData
        if not data then return end
        skillUps = {}
        local prev = 0
        for step, y, g in data:gmatch("(%w+) (%w+) (%w+)") do
            prev = prev + tonumber(step, 36)
            local yellow = tonumber(y, 36)
            skillUps[prev] = yellow * 1024 + yellow + tonumber(g, 36)
        end
        ns.ProfessionSkillUpData = nil
    end
    local v = id and skillUps[id]
    if not v then return end
    return floor(v / 1024), v % 1024
end

-- WoW Forever's data also names the recipes that make an item its build has
-- no data for: leftovers of other versions of the game, and recipes of
-- content yet to come. Step-coded skillLineAbilityIDs.
local noItem
local function NoItemInData(id)
    if noItem == nil then
        noItem = false
        local data = ns.ProfessionNoItemData
        if data then
            noItem = {}
            local prev = 0
            for step in data:gmatch("%w+") do
                prev = prev + tonumber(step, 36)
                noItem[prev] = true
            end
            ns.ProfessionNoItemData = nil
        end
    end
    return noItem and id and noItem[id] or false
end

-- Effective skill, cached until the profession or the list changes.
local skillNow, skillBase
local function CurrentSkill()
    if skillNow == nil then
        local info = Professions.GetProfessionInfo()
        local s = info and info.skillLevel
        skillBase = (s and s > 0) and s or nil
        skillNow = skillBase and (s + (info.skillModifier or 0)) or false
    end
    return skillNow or nil, skillBase
end

-- pct, yellow, grey, skill, points for a recipe that can still give a skill
-- point. The game's own difficulty settles orange (always) and grey (never);
-- the breakpoints place a yellow or green recipe between the two. A skill
-- bonus counts against the breakpoints on some recipes and not on others, so
-- the skill that puts the recipe where the game has it is the one used, and no
-- chance shows for a yellow or green recipe that neither puts there.
local function Fits(d, skill, yellow, grey)
    if d == 0 then return skill < yellow end
    if d == 3 then return skill >= grey end
    if d == 1 or d == 2 then return skill >= yellow and skill < grey end
    return true
end

local function Chance(recipeInfo)
    if not (recipeInfo and recipeInfo.learned and recipeInfo.canSkillUp) then return end
    if not Professions.InLocalCraftingMode() then return end
    local d = recipeInfo.relativeDifficulty
    local yellow, grey = SkillUps(recipeInfo.skillLineAbilityID)
    if not grey or grey <= yellow then
        -- No levels to draw (a recipe that turns grey straight from orange):
        -- orange by the game is still a certain point, for the row.
        if d == 0 then return 100 end
        return
    end
    local skill, base = CurrentSkill()
    if not skill then return end
    -- Retail reads its breakpoints against the plain skill (seen in game: a
    -- recipe orange at 76 with a +40 bonus has its yellow at 80), so that one
    -- is tried first there.
    local other = base
    if not EllesmereUI.IS_FOREVER then skill, other = base, skill end
    if not Fits(d, skill, yellow, grey) then
        if Fits(d, other, yellow, grey) then
            skill = other
        elseif d == 1 or d == 2 then
            return
        end
    end
    local pct
    if d == 0 then
        pct = 100
    elseif d == 3 or skill >= grey then
        pct = 0
    elseif skill < yellow then
        pct = 100
    else
        pct = floor((grey - skill) / (grey - yellow) * 100 + 0.5)
    end
    local points = recipeInfo.numSkillUps
    return pct, yellow, grey, skill, (type(points) == "number" and points > 1) and points or nil
end

-------------------------------------------------------------------------------
--  Profession tabs. WoW Forever has Blizzard's own side tabs: they stay where
--  Blizzard puts them (other addons anchor to them and add their own after
--  them) and only take the house rim. Retail has none: its tabs are ours, in
--  the title row, or in a side column while the window is minimized or the
--  row has no room for them. WoW Forever's Title Row Tabs draws ours as well.
-------------------------------------------------------------------------------
local ownTabs, shownTabs = {}, {}
local addonTabs = {}   -- key -> our tab for another addon's registration (kept once built)
local bookTab          -- Title Row Tabs: our tab over Blizzard's overview tab
local parked = {}      -- Title Row Tabs: Blizzard's own tabs, out of sight
local mine = {}        -- our own frames among the window's children
local profs = {}       -- GetProfessions' five slots, reused
local sideWidth = 0    -- the side column's width, 0 without one
local TAB_PAD_MIN = 6

local function TitleText(f)
    return (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
end

local function IsMinimized()
    return ProfessionsUtil and ProfessionsUtil.IsCraftingMinimized
        and ProfessionsUtil.IsCraftingMinimized() and true or false
end

-- WoW Forever: Blizzard's side tabs take the house rim where Blizzard puts
-- them. Under Title Row Tabs its profession tabs stay there too, at alpha 0
-- with their mouse off (each tab alone, nothing under it is touched): other
-- addons find them where they expect them, and ours stand in the title row.
-- Its overview tab goes to alpha 0 too but keeps its mouse: it sits under our
-- title-row tab for it (SeatBook).
local function RestyleForever(f)
    local side = WSkin.SideTab
    local book = f.ProfessionsOverviewTab
    if book and not book:IsForbidden() then
        if TITLE_TABS then
            parked[book] = true
            if book:GetAlpha() ~= 0 then book:SetAlpha(0) end
        elseif side then
            side(book)
        end
    end
    for _, tab in ipairs(f.rightProfessionTabs) do
        if tab and not tab:IsForbidden() then
            if TITLE_TABS then
                parked[tab] = true
                if tab:GetAlpha() ~= 0 then tab:SetAlpha(0) end
                if tab:IsMouseEnabled() then tab:EnableMouse(false) end
            elseif side then
                side(tab)
            end
        end
    end
end

-- A region's rect in another's units: left, right, bottom, top.
local function Rect(region, es)
    local l, r, b, t = region:GetLeft(), region:GetRight(), region:GetBottom(), region:GetTop()
    if not (l and r and b and t) then return end
    local s = region:GetEffectiveScale() / es
    return l * s, r * s, b * s, t * s
end

-- Blizzard's own children of a frame leave a secure reference behind: a
-- secure name, or a secure key on their parent. Every other child that is not
-- ours is treated as another addon's (theirs often have neither a name nor a
-- key). issecurevariable reads taint without spreading it.
local ownKeyed = {}
local function OwnChildren(parent)
    wipe(ownKeyed)
    for key, v in pairs(parent) do
        if type(key) == "string" and not IsSecret(v) and type(v) == "table"
            and issecurevariable(parent, key) then
            ownKeyed[v] = true
        end
    end
    return ownKeyed
end
local function IsOthers(k, own)
    if mine[k] or own[k] then return false end
    local name = k:GetName()
    if name and _G[name] == k and issecurevariable(name) then return false end
    return true
end

-- How far past the window's right edge something already stands: Blizzard's
-- side tabs on WoW Forever, and the tabs and windows other addons keep there.
-- Whatever reaches past the edge counts, and so does what a frame standing at
-- the edge holds (addons share a thin side bar there for their tabs, and move
-- Blizzard's own into it).
local function RightEdge(f)
    local left, right, top, bottom = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
    local es = f:GetEffectiveScale()
    if not (left and right and top and bottom and es and es > 0) then return 0 end
    local mid, far = (left + right) / 2, right
    local function Reach(k, depth)
        if mine[k] or parked[k] or k:IsForbidden() or not k:IsShown() then return end
        local l, r, b, t = Rect(k, es)
        if not l or l < mid or b >= top or t <= bottom then return end
        if r > far then far = r end
        if depth < 3 and l >= right - 8 then
            local kids = { k:GetChildren() }
            for i = 1, #kids do Reach(kids[i], depth + 1) end
        end
    end
    local kids = { f:GetChildren() }
    for i = 1, #kids do Reach(kids[i], 1) end
    return far - right
end

-- The title row's free span, from the window's left edge: where it starts and
-- how wide it is. Whatever another addon shows in the row is kept clear of
-- (at its left it moves the start, at its right the end), and so are the
-- window's own buttons at its right.
local function TitleSpan(f)
    local left, right, top, es = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetEffectiveScale()
    if not (left and right and top and es and es > 0) then return 8, 0 end
    local from, to = left + 8, right - 8
    local mid = (left + right) / 2
    local function Edge(k)
        if not k or mine[k] or k:IsForbidden() or not k:IsShown() then return end
        local l, r, b, t = Rect(k, es)
        if not l or b >= top or t <= top - SIDE_TOP or r - l > (right - left) / 2 then return end
        if (l + r) / 2 < mid then
            if r + 6 > from then from = r + 6 end
        elseif l - 6 < to then
            to = l - 6
        end
    end
    Edge(f.CloseButton)
    Edge(f.MaximizeMinimize)
    -- Blizzard's help button stands in the title row on some professions. Hide
    -- Tutorial Pop-ups (Quality of Life) leaves it shown at alpha 0: no gap then.
    local help = f.CraftingPage and f.CraftingPage.TutorialButton
    if help and help:GetAlpha() > 0 then Edge(help) end
    local own = OwnChildren(f)
    local kids = { f:GetChildren() }
    for i = 1, #kids do
        local k = kids[i]
        if not k:IsForbidden() and IsOthers(k, own) then Edge(k) end
    end
    return from - left, to - from
end

local function DressTab(tab, text)
    local d = GetFD(tab)
    if not d.dressed then
        d.dressed = true
        WSkin.Tab(tab, { text = text or "", darkActive = true })
    end
    local label = WSkin.GetFFD(tab).label
    if label and text then label:SetText(text) end
    d.tw = floor((label and label:GetStringWidth() or 40) + 0.5)
end

local function OpenProfession(tab)
    local id = GetFD(tab).skillLine
    if not id or InCombatLockdown() then return end
    local cur = C_TradeSkillUI.GetBaseProfessionInfo()
    if cur and cur.professionID == id then
        -- WoW Forever: the open profession behind the overview page is opened
        -- again, which brings its recipes back (Blizzard's TRADE_SKILL_SHOW).
        local f = _G.ProfessionsFrame
        local onBook = f and f.BookPage
        if not (onBook and onBook:IsShown()) then return end
    end
    C_TradeSkillUI.OpenTradeSkill(id)
end

-- Another addon's tab: its click is the addon's.
local function AddonTabClick(tab, button)
    local key = GetFD(tab).key
    local spec = key and addonSpecs[key]
    if spec then Report(pcall(spec.onClick, key, button)) end
    if apiLayout then apiLayout() end
end

local function ProfessionTab(f, n)
    local tab = ownTabs[n]
    if not tab then
        tab = CreateFrame("Button", nil, f)
        tab:RegisterForClicks("LeftButtonUp")
        tab:SetScript("OnClick", OpenProfession)
        ownTabs[n] = tab
        mine[tab] = true
    end
    return tab
end

-- Our tab for Blizzard's overview tab. Its mouse is off: the click goes to
-- Blizzard's own tab under it.
local function BookTab(f)
    if not bookTab then
        bookTab = CreateFrame("Button", nil, f)
        mine[bookTab] = true
    end
    return bookTab
end

-- Title Row Tabs: Blizzard's overview tab, invisible, takes our tab's rect, so
-- a click on it stays Blizzard's own (from our code the overview page would
-- run tainted, and its spell buttons are secure). Its first profession tab
-- takes the overview tab's old spot: Blizzard's hidden column, and what other
-- addons hang after it, stay at the side.
local function SeatBook(f, over)
    local book = f.ProfessionsOverviewTab
    if not (over and book) or book:IsForbidden() then return end
    book:ClearAllPoints()
    book:SetAllPoints(over)
    local first = f.rightProfessionTabs[1]
    if first and not first:IsForbidden() then
        first:ClearAllPoints()
        first:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -60)
    end
end

local function AddonTab(f, key)
    local tab = addonTabs[key]
    if not tab then
        tab = CreateFrame("Button", nil, f)
        tab:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        tab:SetScript("OnClick", AddonTabClick)
        GetFD(tab).key = key
        addonTabs[key] = tab
        mine[tab] = true
    end
    return tab
end

-- Our tabs: one per profession with a crafting window, then each tab another
-- addon registered. Retail reads the player's professions (Archaeology, the
-- third slot, opens its own window and gets none); WoW Forever's Title Row
-- Tabs follows Blizzard's own profession tabs, one for each it shows.
local function LayoutTabs(f, reserve, forever)
    local n, pn = 0, 0   -- all our tabs; the profession tabs among them
    local over
    if forever then
        local eff = Professions.GetEffectiveSkillLineID and Professions.GetEffectiveSkillLineID()
        local onBook = f.BookPage and f.BookPage:IsShown()
        -- The overview first, as in Blizzard's column.
        local book = f.ProfessionsOverviewTab
        local bookText = book and book.tooltipText
        if type(bookText) ~= "string" then bookText = _G.TRADE_SKILLS end
        -- Blizzard hides it while someone else crafts for you.
        if book and not book:IsForbidden() and book:IsShown() and type(bookText) == "string" then
            n = n + 1
            over = BookTab(f)
            DressTab(over, bookText)
            over:EnableMouse(false)
            over:Show()
            WSkin.SetTabSelection(over, onBook and true or false)
            shownTabs[n] = over
        end
        for _, btab in ipairs(f.rightProfessionTabs) do
            local line, name = btab.skillLine, btab.tooltipText
            if btab:IsShown() and type(line) == "number" and not IsSecret(line) and type(name) == "string" then
                n, pn = n + 1, pn + 1
                local tab = ProfessionTab(f, pn)
                GetFD(tab).skillLine = line
                DressTab(tab, name)
                tab:Show()
                WSkin.SetTabSelection(tab, line == eff and not onBook)
                shownTabs[n] = tab
            end
        end
    else
        local inLocal = Professions.InLocalCraftingMode()
        local cur = C_TradeSkillUI.GetBaseProfessionInfo()
        local curID = cur and cur.professionID
        -- GetProfessions leaves nil holes (no archaeology, no second profession).
        profs[1], profs[2], profs[3], profs[4], profs[5] = GetProfessions()
        for i = 1, 5 do
            local name, offset, skillLine
            if inLocal and profs[i] and i ~= 3 then
                local _
                name, _, _, _, _, offset, skillLine = GetProfessionInfo(profs[i])
            end
            local item = offset and C_SpellBook.GetSpellBookItemInfo(offset + 1, Enum.SpellBookSpellBank.Player)
            local spellID = item and item.spellID
            if skillLine and spellID and C_TradeSkillUI.CanTradeSkillShowCraftingUI(spellID) then
                n, pn = n + 1, pn + 1
                local tab = ProfessionTab(f, pn)
                GetFD(tab).skillLine = skillLine
                DressTab(tab, name)
                tab:Show()
                WSkin.SetTabSelection(tab, skillLine == curID)
                shownTabs[n] = tab
            end
        end
    end
    for i = pn + 1, #ownTabs do ownTabs[i]:Hide() end
    -- Other addons' tabs (the public API), after the professions.
    for _, tab in pairs(addonTabs) do tab:Hide() end
    for i = 1, #addonOrder do
        local key = addonOrder[i]
        local spec = addonSpecs[key]
        local text = spec.text
        if type(text) == "function" then text = CallSpec(text) end
        if type(text) == "string" and text ~= "" and (not spec.isShown or CallSpec(spec.isShown)) then
            n = n + 1
            local tab = AddonTab(f, key)
            DressTab(tab, text)
            tab:Show()
            WSkin.SetTabSelection(tab, spec.isSelected ~= nil and CallSpec(spec.isSelected) == true)
            shownTabs[n] = tab
        end
    end
    for i = n + 1, #shownTabs do shownTabs[i] = nil end

    -- The title row where the tabs fit it (closer together before giving it
    -- up: long profession names), the side column otherwise.
    local side, pad, x0 = IsMinimized(), TAB_PAD, 8
    local gap = OnePixel(f)
    local text, widest = 0, 0
    for i = 1, n do
        local tw = GetFD(shownTabs[i]).tw
        text = text + tw
        widest = max(widest, tw)
    end
    if not side and n > 0 then
        local from, room = TitleSpan(f)
        x0 = from
        -- The list toggles stand at the row's right end.
        if reserve and reserve > 0 then room = room - reserve - 16 end
        room = room - gap * (n - 1) - text
        if room < TAB_PAD * 2 * n then
            pad = floor(room / (2 * n))
            if pad < TAB_PAD_MIN then side = true end
        end
    end
    widest = widest + TAB_PAD * 2
    local out = side and RightEdge(f) or 0
    for i = 1, n do
        local tab = shownTabs[i]
        tab:ClearAllPoints()
        if side then
            tab:SetSize(widest, TAB_H)
            if i == 1 then
                tab:SetPoint("TOPLEFT", f, "TOPRIGHT", out + 2, -40)
            else
                tab:SetPoint("TOPLEFT", shownTabs[i - 1], "BOTTOMLEFT", 0, -2)
            end
        else
            tab:SetSize(GetFD(tab).tw + pad * 2, TAB_H)
            if i == 1 then
                tab:SetPoint("TOPLEFT", f, "TOPLEFT", x0, -2)
            else
                tab:SetPoint("LEFT", shownTabs[i - 1], "RIGHT", gap, 0)
            end
        end
    end
    -- The active tab names the profession: the title stays only without tabs.
    local title = TitleText(f)
    if title then title:SetAlpha((n > 0 and not side) and 0 or 1) end
    sideWidth = (side and n > 0) and (widest + 2) or 0
    if over then SeatBook(f, over) end
    inTitleRow = n > 0 and not side
    for i = 1, #layoutCallbacks do Report(pcall(layoutCallbacks[i], hosting, inTitleRow)) end
end

-------------------------------------------------------------------------------
--  Recipe rows: icon, quality-colored name, skill-up chance
-------------------------------------------------------------------------------
local recipeList, listBox   -- Blizzard's recipe list and its scroll box, set at install
local repaintSoon

-- What a recipe makes and takes, asked of the game once per recipe: the item,
-- how many, and each basic reagent as { itemID, count }. false for a recipe
-- that makes no item. The rows and the profit list go through every recipe on
-- every list update, so neither asks the game again.
local schematics = {}
local function Schematic(recipeID)
    local s = schematics[recipeID]
    if s == nil then
        local sch = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
        if not sch then return end
        s = false
        if sch.outputItemID then
            s = { item = sch.outputItemID, count = max(1, sch.quantityMin or 1) }
            for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
                if slot.reagentType == Enum.CraftingReagentType.Basic and slot.required ~= false then
                    local r = slot.reagents and slot.reagents[1]
                    s[#s + 1] = { r and r.itemID or false, slot.quantityRequired or 1 }
                end
            end
        end
        schematics[recipeID] = s
    end
    return s or nil
end

local qualityCache = {}   -- recipeID -> quality of the item it makes
local itemsAsked = {}     -- itemID -> true while its data is on the way

-- Item data is asked of the game directly and heard on this file's own frame.
-- Blizzard's shared item listener (Item:ContinueOnItemLoad) keeps every
-- caller's callbacks in one table per item: an addon's entry there taints
-- what Blizzard's own code runs next for the same item, the recipe list with it.
local itemWaits, itemWaiting = {}, 0   -- itemID -> 1 row colors, 2 unlearned list, 3 both
local function AskItem(itemID, what)
    local w = itemWaits[itemID]
    if not w then
        if itemWaiting == 0 then events:RegisterEvent("ITEM_DATA_LOAD_RESULT") end
        itemWaiting = itemWaiting + 1
        itemWaits[itemID] = what
        C_Item.RequestLoadItemDataByID(itemID)
    elseif w ~= what and w ~= 3 then
        itemWaits[itemID] = 3
    end
end

local function RecipeQuality(recipeID)
    local q = qualityCache[recipeID]
    if q then return q end
    local s = Schematic(recipeID)
    local itemID = s and s.item
    if not itemID then return nil end
    q = C_Item.GetItemQualityByID(itemID)
    if q then
        qualityCache[recipeID] = q
        return q
    end
    -- Not cached yet: repaint the list once the item arrives. Asked once: the
    -- callback runs for a failed load too, and that one is not asked again.
    if not itemsAsked[itemID] and C_Item.RequestLoadItemDataByID
        and (not C_Item.DoesItemExistByID or C_Item.DoesItemExistByID(itemID)) then
        itemsAsked[itemID] = true
        AskItem(itemID, 1)
    end
    return nil
end

local function PaintLabel(btn)
    local d = GetFD(btn)
    local c = d.color
    if not c or d.hover then return end
    btn.Label:SetVertexColor(c.r, c.g, c.b)
end

-- The chance sits PCT_INSET in from the row's right end, PCT_GAP clear of the
-- name. Blizzard's own sum for the name (FitRowLabel) already leaves BLIZZ_END
-- free at the row's end (its skill-up art at -9 and 26 wide, the name 4 after
-- it, its padding 10), so a row keeps only what its shown text needs past
-- that, and a row with no chance keeps nothing.
local PCT_INSET, PCT_GAP, BLIZZ_END = 4, 6, 15

-- Blizzard sizes the name to the row, less its lock icon. The same room here,
-- less what the row holds besides: the icon, the craftable count after the
-- name (Blizzard leaves it out of its own sum, so a count ran on over the
-- chance) and the chance at the row's end.
local function FitRowLabel(btn)
    local d = GetFD(btn)
    local lock = btn.LockedIcon:IsShown() and btn.LockedIcon:GetWidth() or 0
    local count = btn.Count
    local counted = (count and count:IsShown()) and count:GetStringWidth() or 0
    local icon = d.iconOn and (ROW_ICON + 6) or 0
    local room = btn:GetWidth() - (lock + 10 + btn.SkillUps:GetWidth() + icon + counted + (d.ends or 0))
    btn.Label:SetWidth(btn:GetWidth())
    btn.Label:SetWidth(max(1, min(room, btn.Label:GetStringWidth())))
end

-- The name after the icon, or where Blizzard puts it while the icon is off.
-- The anchors change only when the choice does.
local function SetRowIcon(btn, d, on)
    if d.iconOn == on then return end
    d.iconOn = on
    d.icon:SetShown(on)
    btn.Label:ClearAllPoints()
    if on then
        btn.Label:SetPoint("LEFT", d.icon, "RIGHT", 4, 0)
    else
        local p = d.labelPt
        btn.Label:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end
end

local function DecorateRow(btn, recipeInfo)
    if not (btn and btn.Label and btn.SkillUps) or btn:IsForbidden() then return end
    local d = GetFD(btn)
    if not d.icon then
        -- Blizzard's own place for the name, read before anything moves it.
        local p, rel, rp, x, y = btn.Label:GetPoint(1)
        d.labelPt = { p or "LEFT", rel or btn.SkillUps, rp or "RIGHT", x or 0, y or 0 }
        local ic = btn:CreateTexture(nil, "OVERLAY")
        ic:SetSize(ROW_ICON, ROW_ICON)
        ic:SetPoint("LEFT", btn.SkillUps, "RIGHT", 2, 0)
        WSkin.SetIconCrop(ic, 0.08)
        d.icon = ic
        local pct = btn:CreateFontString(nil, "OVERLAY")
        Font(pct, 10, MUTED[1], MUTED[2], MUTED[3])
        pct:SetPoint("RIGHT", btn, "RIGHT", -PCT_INSET, 0)
        pct:SetWidth(34)
        pct:SetJustifyH("RIGHT")
        d.pct = pct
        -- Blizzard writes the count again as the bags change: the name makes room again.
        if btn.SetCraftableCount then hooksecurefunc(btn, "SetCraftableCount", FitRowLabel) end
        -- Blizzard repaints the label on Init, hover and leave: keep the quality color.
        hooksecurefunc(btn, "SetLabelFontColors", function(self, color)
            -- White under the mouse only: a selected row keeps its quality color.
            GetFD(self).hover = (color == HIGHLIGHT_FONT_COLOR) and self:IsMouseOver()
            PaintLabel(self)
        end)
    end
    local shown = Professions.GetHighestLearnedRecipe(recipeInfo) or recipeInfo
    SetRowIcon(btn, d, RowIcons())
    if d.iconOn then d.icon:SetTexture(shown.icon or recipeInfo.icon) end

    -- A recipe Blizzard locks has its lock icon at the row's end: no chance
    -- there; none either while Recipe Rows leaves it off. The chance takes the
    -- recipe's difficulty color.
    local locked = btn.LockedIcon:IsShown()
    local pct = (not locked) and RowChance() and Chance(shown)
    if pct then
        local c = (shown.learned and DIFF[shown.relativeDifficulty]) or MUTED
        d.pct:SetTextColor(c[1], c[2], c[3])
        d.pct:SetText(pct .. "%")
        d.ends = max(0, ceil(d.pct:GetStringWidth() or 0) + PCT_INSET + PCT_GAP - BLIZZ_END)
    else
        d.pct:SetText("")
        d.ends = 0
    end
    FitRowLabel(btn)

    local q = shown.learned and RecipeQuality(shown.recipeID)
    if q and q > 1 then
        local r, g, b = C_Item.GetItemQualityColor(q)
        d.color = d.color or {}
        d.color.r, d.color.g, d.color.b = r, g, b
        PaintLabel(btn)
    else
        -- Rows are reused while scrolling: drop a color left from the last recipe.
        d.color = nil
        if not d.hover then btn.Label:SetVertexColor(btn:GetLabelColor():GetRGB()) end
    end
end

-- Category headers: Blizzard's gold bar art gives way to the house look, as
-- the quest log's headers have it: the name in the house font, a -/+ sign for
-- its state, a faint rule under it. Blizzard's own title stays (unseen): its
-- tooltip for a cut name reads it.
local function HeaderSign(btn, collapsed)
    local d = GetFD(btn)
    if not d.sign then return end
    d.sign:SetText(collapsed and "+" or "-")
    -- Blizzard sets its +/- art again with every state: keep it out of sight.
    local cb = btn.CollapseButton
    if cb then
        if cb.Icon then cb.Icon:SetAlpha(0) end
        local hl = cb.GetHighlightTexture and cb:GetHighlightTexture()
        if hl then hl:SetAlpha(0) end
    end
end

local function DecorateHeader(btn, categoryInfo, node)
    if not btn.GetTitleRegion or btn:IsForbidden() then return end
    local d = GetFD(btn)
    if not d.label then
        local art = btn.GetNormalTexture and btn:GetNormalTexture()
        if art then art:SetAlpha(0) end
        art = btn.GetHighlightTexture and btn:GetHighlightTexture()
        if art then art:SetAlpha(0) end
        local title = btn:GetTitleRegion()
        if title then title:SetAlpha(0) end
        local sign = btn:CreateFontString(nil, "OVERLAY")
        Font(sign, 12, MUTED[1], MUTED[2], MUTED[3])
        if btn.CollapseButton then
            sign:SetPoint("CENTER", btn.CollapseButton, "CENTER", 0, 0)
        else
            sign:SetPoint("RIGHT", btn, "RIGHT", -12, 0)
        end
        d.sign = sign
        local label = btn:CreateFontString(nil, "OVERLAY")
        Font(label, 12, 1, 1, 1)
        label:SetPoint("LEFT", btn, "LEFT", 8, 0)
        label:SetPoint("RIGHT", sign, "LEFT", -8, 0)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        d.label = label
        local rule = btn:CreateTexture(nil, "ARTWORK")
        rule:SetColorTexture(1, 1, 1, 0.12)
        rule:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 6, 2)
        rule:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -6, 2)
        d.rule = rule
        local hover = btn:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints(btn)
        hover:SetColorTexture(1, 1, 1, 0.06)
        -- The click sets the state through this: the sign follows it.
        if btn.UpdateCollapsedState then hooksecurefunc(btn, "UpdateCollapsedState", HeaderSign) end
    end
    d.rule:SetHeight(OnePixel(btn))
    d.label:SetText(categoryInfo.name or "")
    if categoryInfo.unlearned then
        d.label:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
    else
        d.label:SetTextColor(1, 1, 1)
    end
    HeaderSign(btn, node.IsCollapsed and node:IsCollapsed())
end

local function OnRowInit(_, btn, node, again)
    local data = node and node.GetData and node:GetData()
    if not data then return end
    if data.recipeInfo then
        -- A row painted again without a new list: its info is as old as the list.
        DecorateRow(btn, again and C_TradeSkillUI.GetRecipeInfo(data.recipeInfo.recipeID) or data.recipeInfo)
    elseif data.categoryInfo then
        DecorateHeader(btn, data.categoryInfo, node)
    end
end

local RepaintUnlearned   -- the unlearned list's rows, below

repaintSoon = WSkin.Debounce(function()
    if listBox and listBox:IsVisible() then
        listBox:ForEachFrame(function(btn, node) OnRowInit(nil, btn, node, true) end)
    end
    RepaintUnlearned()
end)

-- Each rebuilt list: the skill is read again for its rows.
local lastList
local function OnListReassigned()
    local list = listBox:GetDataProvider()
    if list == lastList then return end
    lastList = list
    skillNow = nil
end

-------------------------------------------------------------------------------
--  The lists that open beside the window are switched from two text toggles
--  at the right of the window's title row (the accent line under an open
--  one), before the window's own buttons; on retail the profession tabs leave
--  them room. Nothing is put in the recipe list or in
--  Blizzard's Filter menu: re-anchoring the list's scroll box for a row of
--  filters, and adding entries to that menu, each tainted every recipe row on
--  retail.
-------------------------------------------------------------------------------
local profitOpen, unlearnedOpen = false, false
local SetProfitOpen, SetUnlearnedOpen   -- the lists beside the window, below

-- The price addon's API, where it is loaded.
local function PriceAPI()
    local a = _G.Auctionator
    return a and a.API and a.API.v1 and a.API.v1.GetAuctionPriceByItemID and a.API.v1
end

-- WoW Forever's own list never shows a recipe the character has yet to learn
-- (retail's does): there they get a list of their own, below.
local function CanListUnlearned()
    return EllesmereUI.IS_FOREVER == true
        and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.IsRecipeInSkillLine
        and Professions.GetFirstRecipe and CreateScrollBoxListLinearView and CreateDataProvider
        and ScrollBoxConstants and ScrollUtil.InitScrollBoxListWithScrollBar and true or false
end

local chips, chipsWidth = {}, 0
local CHIP_PAD, CHIP_GAP = 6, 10

local function PaintChips()
    local bar = WSkin.AccentBarShown()
    for _, chip in ipairs(chips) do
        local d = GetFD(chip)
        local on = d.get() and true or false
        d.underline:SetShown(on and bar)
        if on then d.label:SetTextColor(1, 1, 1) else d.label:SetTextColor(MUTED[1], MUTED[2], MUTED[3]) end
    end
end

local function ChipClick(chip)
    local d = GetFD(chip)
    d.set(not d.get())
    PaintChips()
end

-- The list's children, so they leave with it (retail's minimized window).
local function BuildChips(f, rl)
    local function Add(text, get, set)
        local chip = CreateFrame("Button", nil, rl)
        -- Over the crafting page's own art, which reaches up to the title row's edge.
        chip:SetFrameLevel(max(f:GetFrameLevel(), rl:GetFrameLevel()) + 20)
        local d = GetFD(chip)
        d.get, d.set = get, set
        local ul = chip:CreateTexture(nil, "OVERLAY")
        ul:SetPoint("BOTTOMLEFT", chip, "BOTTOMLEFT", 0, 0)
        ul:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT", 0, 0)
        ul:SetHeight(2)
        ul:SetColorTexture(WSkin.AccentBarColor())
        WSkin.RegisterAccentUnderline(ul)
        d.underline = ul
        local label = chip:CreateFontString(nil, "OVERLAY")
        Font(label, 11)
        label:SetPoint("CENTER", chip, "CENTER", 0, 0)
        label:SetText(text)
        d.label = label
        local w = TextWidth(label) + CHIP_PAD * 2
        chip:SetSize(w, TAB_H)
        chip:SetScript("OnClick", ChipClick)
        chipsWidth = chipsWidth + w + (#chips > 0 and CHIP_GAP or 0)
        chips[#chips + 1] = chip
    end
    if PriceAPI() then
        Add(EllesmereUI.L("Most profitable"), function() return profitOpen end, function(v) SetProfitOpen(v) end)
    end
    if CanListUnlearned() then
        Add(EllesmereUI.L("Unlearned"), function() return unlearnedOpen end, function(v) SetUnlearnedOpen(v) end)
    end
    if #chips == 0 then return end
    WSkin.OnLooksChanged(PaintChips)
    PaintChips()
end

-- At the right end of the title row's free span, on both clients.
local function PlaceChips(f)
    if #chips == 0 then return end
    local from, room = TitleSpan(f)
    local x = from + room - chipsWidth
    for i, chip in ipairs(chips) do
        chip:ClearAllPoints()
        if i == 1 then
            chip:SetPoint("TOPLEFT", f, "TOPLEFT", x, -2)
        else
            chip:SetPoint("LEFT", chips[i - 1], "RIGHT", CHIP_GAP, 0)
        end
    end
end

-------------------------------------------------------------------------------
--  Recipe panel: the skill-up chance and its breakpoints, under the reagents
-------------------------------------------------------------------------------
local panel, strip
local BAR_H = 8
local SEG = {
    { 1.00, 0.50, 0.25 },   -- orange
    { 1.00, 0.82, 0.00 },   -- yellow
    { 0.25, 0.75, 0.25 },   -- green
    { 0.50, 0.50, 0.50 },   -- grey
}
local PANEL_H = 96
local PANEL_PAD = 10  -- above and below what the panel holds
local PANEL_X = 28    -- in from the form's sides
local COMPACT_H = 52  -- the panel without its heading: one line and the bar
local STRIP_H = 24
local STRIP_MIN = 18  -- the strip at its tightest: retail minimized leaves it 19
local PANEL_GAP = 12  -- least room kept under what the recipe shows
-- The panel's bottom edge above the form's: well clear of the checkboxes at
-- the form's bottom (Track Recipe on WoW Forever, best quality on retail).
local PANEL_Y = 52

local function EnsurePanel(form)
    if panel then return panel end
    panel = CreateFrame("Frame", nil, form)
    -- Placed and sized by Fit, where the recipe leaves it room.
    panel:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", PANEL_X, PANEL_Y)
    panel:SetSize(200, PANEL_H)
    mine[panel] = true
    Box(panel)

    local skill = CreateFrame("Frame", nil, panel)
    skill:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -PANEL_PAD)
    skill:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, PANEL_PAD)
    panel.skill = skill
    local head = skill:CreateFontString(nil, "OVERLAY")
    Font(head, 10, MUTED[1], MUTED[2], MUTED[3])
    head:SetPoint("TOPLEFT", skill, "TOPLEFT", 0, 0)
    head:SetText(EllesmereUI.L("SKILL UP"))
    skill.head = head
    local you = skill:CreateFontString(nil, "OVERLAY")
    Font(you, 11, 1, 1, 1)
    you:SetPoint("TOPLEFT", skill, "TOPLEFT", 0, -18)
    skill.you = you
    local chance = skill:CreateFontString(nil, "OVERLAY")
    Font(chance, 11)
    chance:SetPoint("TOPRIGHT", skill, "TOPRIGHT", 0, -18)
    skill.chance = chance
    local bar = CreateFrame("Frame", nil, skill)
    bar:SetPoint("TOPLEFT", skill, "TOPLEFT", 0, -40)
    bar:SetPoint("TOPRIGHT", skill, "TOPRIGHT", 0, -40)
    bar:SetHeight(BAR_H)
    skill.bar = bar
    skill.segs, skill.marks = {}, {}
    for i = 1, 4 do
        local s = bar:CreateTexture(nil, "ARTWORK")
        s:SetColorTexture(SEG[i][1], SEG[i][2], SEG[i][3], 0.85)
        skill.segs[i] = s
        if i > 1 then
            local m = skill:CreateFontString(nil, "OVERLAY")
            Font(m, 9, MUTED[1], MUTED[2], MUTED[3])
            skill.marks[i] = m
        end
    end
    local cur = bar:CreateTexture(nil, "OVERLAY")
    cur:SetColorTexture(1, 1, 1, 1)
    cur:SetSize(2, BAR_H + 4)
    skill.cur = cur
    panel:Hide()
    return panel
end

local function SkillText(s, pct, yellow, grey, skill, points)
    local green = floor((yellow + grey) / 2)
    s.you:SetText(EllesmereUI.Lf("You: %d", skill))
    if points then
        s.chance:SetText(EllesmereUI.Lf("%1$d%% chance, %2$d points", pct, points))
    else
        s.chance:SetText(EllesmereUI.Lf("%d%% chance", pct))
    end
    local c = pct >= 100 and SEG[1] or pct > 0 and (skill < green and SEG[2] or SEG[3]) or SEG[4]
    s.chance:SetTextColor(c[1], c[2], c[3], 1)
    return c
end

local function DrawSkill(s, w, yellow, grey, skill)
    local green = floor((yellow + grey) / 2)
    -- The learn level is not in the data: orange gets as much room as yellow.
    local lo = max(1, yellow - (grey - yellow))
    local hi = grey + max(5, floor((grey - lo) * 0.1))
    local span = hi - lo
    local function X(v) return (v - lo) / span * w end
    local edges = { lo, yellow, green, grey, hi }
    for i = 1, 4 do
        local seg = s.segs[i]
        local x0, x1 = X(edges[i]), X(edges[i + 1])
        seg:ClearAllPoints()
        seg:SetPoint("TOPLEFT", s.bar, "TOPLEFT", x0, 0)
        seg:SetSize(max(1, x1 - x0), BAR_H)
        local m = s.marks[i]
        if m then
            m:ClearAllPoints()
            m:SetPoint("TOP", s.bar, "TOPLEFT", x0, -(BAR_H + 3))
            m:SetText(edges[i])
        end
    end
    s.cur:ClearAllPoints()
    s.cur:SetPoint("CENTER", s.bar, "LEFT", X(min(max(skill, lo), hi)), 0)
end

-- Where there is no room for the panel: the chance alone, on one line.
local function EnsureStrip(form)
    if strip then return strip end
    strip = CreateFrame("Frame", nil, form)
    -- Placed and sized by Fit.
    strip:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", PANEL_X, PANEL_Y)
    strip:SetSize(200, STRIP_H)
    mine[strip] = true
    Box(strip)
    local sh = strip:CreateFontString(nil, "OVERLAY")
    Font(sh, 10, MUTED[1], MUTED[2], MUTED[3])
    sh:SetPoint("LEFT", strip, "LEFT", 12, 0)
    sh:SetText(EllesmereUI.L("SKILL UP"))
    strip.head = sh
    local sv = strip:CreateFontString(nil, "OVERLAY")
    Font(sv, 11)
    sv:SetPoint("RIGHT", strip, "RIGHT", -12, 0)
    strip.skill = sv
    strip:Hide()
    return strip
end

-- The lowest thing standing over the panel's place, and that place's bottom
-- edge, in the form's units. By rect, whatever its size or parent: the
-- recipe's own texts, reagent slots, crafting details and best-quality
-- checkbox, and every frame and text another addon shows there (on the form,
-- on the crafting page or on the window, their own children included, since
-- a text can run past the frame that holds it).
-- Over the panel's own span, or over the span from..to (the form's x) with its
-- bottom edge off above the form's.
local function ContentBottom(form, from, to, off)
    local es, base = form:GetEffectiveScale(), form:GetBottom()
    local left, right = form:GetLeft(), form:GetRight()
    if not (es and es > 0 and base and left and right) then return end
    local edge = base + (off or PANEL_Y)
    local fl0, fr0 = left, right
    left, right = from or (left + PANEL_X), to or (right - PANEL_X)
    local low
    local fl, fr, ft = fl0, fr0, form:GetTop()
    local function Take(region, frame)
        if region == panel or region == strip or region:IsForbidden() or not region:IsVisible() then return end
        local l, r, b, t = Rect(region, es)
        if not l or t <= edge or r <= left or l >= right then return end
        -- A frame the whole pane fits in is a holder or a backdrop, not content:
        -- what it holds is looked at instead.
        if frame and l <= fl and r >= fr and b <= base and ft and t >= ft then return end
        if not low or b < low then low = b end
    end
    -- The crafting details box by what it draws: minimized, its frame runs on
    -- well under the quality bar it shows.
    local function TakeInk(frame)
        if frame:IsForbidden() or not frame:IsVisible() then return end
        local l, r, b, t = Rect(frame, es)
        if not l or t <= edge or r <= left or l >= right then return end
        local ink
        local function Seen(k, region)
            if k:IsForbidden() or not k:IsShown() then return end
            if k.GetAlpha and k:GetAlpha() <= 0 then return end
            -- Among regions only a font string has a text; an empty one draws nothing.
            if region and k.GetText then
                local text = k:GetText()
                if not text or (not IsSecret(text) and text == "") then return end
            end
            local _, _, kb, kt = Rect(k, es)
            if kb and kt > kb and (not ink or kb < ink) then ink = kb end
        end
        local regions = { frame:GetRegions() }
        for i = 1, #regions do Seen(regions[i], true) end
        local kids = { frame:GetChildren() }
        for i = 1, #kids do Seen(kids[i]) end
        if ink and ink > b then b = ink end
        if b >= t then return end
        if not low or b < low then low = b end
    end
    local function Texts(frame)
        local regions = { frame:GetRegions() }
        for i = 1, #regions do
            local fs = regions[i]
            if fs.GetText and not fs:IsForbidden() then
                local text = fs:GetText()
                -- A secret text cannot be compared: it counts as shown.
                if text and (IsSecret(text) or text ~= "") then Take(fs) end
            end
        end
    end
    local function Foreign(frame, depth)
        if frame:IsForbidden() or not frame:IsShown() then return end
        Take(frame, true)
        Texts(frame)
        if depth >= 3 then return end
        local kids = { frame:GetChildren() }
        for i = 1, #kids do Foreign(kids[i], depth + 1) end
    end
    local function Others(parent)
        if not parent then return end
        local own = OwnChildren(parent)
        local kids = { parent:GetChildren() }
        for i = 1, #kids do
            local k = kids[i]
            if not k:IsForbidden() and IsOthers(k, own) then Foreign(k, 1) end
        end
    end
    Texts(form)
    if form.reagentSlotPool and form.reagentSlotPool.EnumerateActive then
        for slot in form.reagentSlotPool:EnumerateActive() do Take(slot) end
    end
    -- The recraft, salvage and enchant target slots stand outside that pool.
    local extra = form.extraSlotFrames
    if extra then
        for i = 1, #extra do Take(extra[i]) end
    end
    if form.Details then TakeInk(form.Details) end
    if form.AllocateBestQualityCheckbox then Take(form.AllocateBestQualityCheckbox) end
    Others(form)
    local page = form:GetParent()
    Others(page)
    Others(page and page:GetParent())
    return low, edge
end

-- The panel where the recipe leaves it room: whole, or without its heading
-- where there is less. A recipe that fills the pane down to its checkboxes
-- (retail's current recipes) leaves none there: the panel then goes under the
-- crafting details box, at that box's width. Failing all of that the strip,
-- and nothing where there is no room for that either.
local SIDE_GAP, SIDE_Y = 2, 4   -- the panel keeps twice the gap
local LOW_GAP, LOW_Y = 4, 1    -- the low place: just over the Create button's row
local LOW_MIN_W = 160
local fitForm, fitWanted
local drawYellow, drawGrey, drawSkill

-- The two edges late recipe data moves: the description's bottom, which the
-- slots hang from, and the crafting details box's (false while there is none).
-- One table, with the two Fit last placed by: this file is near Lua's 200 locals.
local placed = {}
function placed.Edges(form)
    local text, box = form.Description, form.Details
    return text and not text:IsForbidden() and text:GetBottom() or false,
        box and not box:IsForbidden() and box:IsVisible() and box:GetBottom() or false
end

local function Place(form, compact, x, y, w)
    local s = panel.skill
    panel:ClearAllPoints()
    panel:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", x, y)
    panel:SetSize(w, compact and COMPACT_H or PANEL_H)
    s.head:SetShown(not compact)
    local top = compact and 0 or -18
    s.you:ClearAllPoints()
    s.you:SetPoint("TOPLEFT", s, "TOPLEFT", 0, top)
    s.chance:ClearAllPoints()
    s.chance:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, top)
    local by = compact and -17 or -40
    s.bar:ClearAllPoints()
    s.bar:SetPoint("TOPLEFT", s, "TOPLEFT", 0, by)
    s.bar:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, by)
    DrawSkill(s, w - 24, drawYellow, drawGrey, drawSkill)
    panel:Show()
end

local function PlaceStrip(form, x, y, w, h)
    strip:ClearAllPoints()
    strip:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", x, y)
    strip:SetSize(w, h or STRIP_H)
    -- The heading only where it fits beside the chance.
    strip.head:SetShown(TextWidth(strip.head) + TextWidth(strip.skill) + 8 <= w - 24)
    strip:Show()
end

local function Fit()
    if not (panel and strip) then return end
    panel:Hide()
    strip:Hide()
    local form = fitForm
    if not (form and fitWanted and drawGrey) then return end
    placed.text, placed.box = placed.Edges(form)
    local fw = form:GetWidth()
    if not fw or fw <= 0 then return end
    local low, edge = ContentBottom(form)
    local room = low and (low - PANEL_GAP - edge) or PANEL_H
    if room >= COMPACT_H then
        Place(form, room < PANEL_H, PANEL_X, PANEL_Y, fw - PANEL_X * 2)
        return
    end
    -- WoW Forever: under a long recipe, left of the Track Recipe checkbox.
    if EllesmereUI.IS_FOREVER then
        local l, track = form:GetLeft(), form.TrackRecipeCheckbox
        local r = track and not track:IsForbidden() and Rect(track, form:GetEffectiveScale())
        local w = l and r and (r - 8 - l - PANEL_X) or 0
        if w >= LOW_MIN_W then
            local lowU, edgeU = ContentBottom(form, l + PANEL_X, l + PANEL_X + w, LOW_Y)
            local roomU = lowU and (lowU - LOW_GAP - edgeU) or COMPACT_H
            if roomU >= COMPACT_H then
                Place(form, true, PANEL_X, LOW_Y, w)
                return
            end
            if room < STRIP_H and roomU >= STRIP_MIN then
                PlaceStrip(form, PANEL_X, LOW_Y, w, min(STRIP_H, floor(roomU)))
                return
            end
        end
    end
    local d = form.Details
    if d and not d:IsForbidden() and d:IsVisible() then
        local l, r = Rect(d, form:GetEffectiveScale())
        local fl = form:GetLeft()
        if l and fl and r - l >= 160 then
            local lowD, edgeD = ContentBottom(form, l, r, SIDE_Y)
            local roomD = lowD and (lowD - SIDE_GAP - edgeD) or 0
            if roomD - SIDE_GAP >= COMPACT_H then
                Place(form, roomD - SIDE_GAP < PANEL_H, l - fl, SIDE_Y, r - l)
                return
            end
            if room < STRIP_H and roomD >= STRIP_MIN then
                PlaceStrip(form, l - fl, SIDE_Y, r - l, min(STRIP_H, floor(roomD)))
                return
            end
        end
    end
    if room >= STRIP_H then PlaceStrip(form, PANEL_X, PANEL_Y, fw - PANEL_X * 2) end
end
-- Again a frame later: other addons place their own lines after the recipe shows.
local fitSoon = WSkin.Debounce(Fit)

-- Blizzard runs the form's Init on every bag update: the panel is redone only
-- for another recipe, or the same one at another skill or difficulty.
local shown = {}
local function ShowPanel(form, recipeInfo)
    local p, st = EnsurePanel(form), EnsureStrip(form)
    -- Blizzard hands the form the info it had when the recipe was picked, however
    -- often it runs Init: the difficulty in it stays the one of that moment.
    if recipeInfo then recipeInfo = C_TradeSkillUI.GetRecipeInfo(recipeInfo.recipeID) or recipeInfo end
    local id = recipeInfo and recipeInfo.recipeID
    local skill = CurrentSkill()
    local learned = recipeInfo and recipeInfo.learned
    local can = recipeInfo and recipeInfo.canSkillUp
    local diff = recipeInfo and recipeInfo.relativeDifficulty
    local w = form:GetWidth()
    shown.info = recipeInfo
    if form == fitForm and id == shown.recipe and skill == shown.skill and learned == shown.learned
        and can == shown.can and diff == shown.diff and w == shown.width then
        return
    end
    shown.recipe, shown.skill, shown.learned = id, skill, learned
    shown.can, shown.diff, shown.width = can, diff, w
    fitForm, fitWanted = form, false
    p:Hide()
    st:Hide()
    local pct, yellow, grey, used, points = Chance(recipeInfo)
    if not (pct and grey) then return end
    if not w or w <= 0 then
        shown.recipe = nil
        return
    end
    skill = used
    local c = SkillText(p.skill, pct, yellow, grey, skill, points)
    st.skill:SetText(p.skill.chance:GetText())
    st.skill:SetTextColor(c[1], c[2], c[3], 1)
    drawYellow, drawGrey, drawSkill = yellow, grey, skill
    fitWanted = true
    Fit()
    fitSoon()
end

-------------------------------------------------------------------------------
--  The lists beside the window: Most profitable, then Unlearned. They start
--  after whatever already stands on the window's right edge, and belong to
--  the crafting page, so they leave with it (WoW Forever's overview page,
--  retail's other tabs).
-------------------------------------------------------------------------------
local DOCK_W = 240
local SIDE_ROW_H = 20
-- The unlearned list at its smallest: three rows under the top bar.
local UNLEARNED_MIN_H = SIDE_TOP + 6 + 3 * SIDE_ROW_H + 8

local profitList, unlearnedList
local function LayoutSide(f)
    if not (profitList or unlearnedList) then return end
    local x = RightEdge(f) + sideWidth + 6
    local top = 0
    if profitList then
        profitList:ClearAllPoints()
        profitList:SetPoint("TOPLEFT", f, "TOPRIGHT", x, 0)
        if profitList:IsShown() then top = profitList:GetHeight() + 8 end
    end
    if unlearnedList then
        unlearnedList:ClearAllPoints()
        unlearnedList:SetPoint("TOPLEFT", f, "TOPRIGHT", x, -top)
        if unlearnedList:IsShown() then
            -- As tall as its rows ask, down to the window's bottom edge at most.
            local want = GetFD(unlearnedList).want or UNLEARNED_MIN_H
            unlearnedList:SetHeight(max(UNLEARNED_MIN_H, min(want, (f:GetHeight() or 0) - top)))
        end
    end
end

-------------------------------------------------------------------------------
--  Most profitable: the ten best crafts among the recipes the list shows
--  (Blizzard's filters and search apply). A click selects the recipe in
--  Blizzard's list. Prices come from a price addon's API: copper or nil. A
--  reagent costs the cheaper of its vendor and auction prices (a slot's first
--  reagent); what the recipe makes sells at the auction price, less the 5% cut.
-------------------------------------------------------------------------------
local PROFIT_TOP = 10
local PROFIT_ROW_H = SIDE_ROW_H
local profitRows = {}

local function Ask(fn, itemID)
    if not fn then return end
    local ok, v = pcall(fn, "EllesmereUI", itemID)
    if ok and type(v) == "number" and v > 0 then return v end
end

local function Price(itemID, reagent)
    local api = PriceAPI()
    if not (api and itemID) then return end
    local ah = Ask(api.GetAuctionPriceByItemID, itemID)
    if not reagent then return ah end
    local vendor = Ask(api.GetVendorPriceByItemID, itemID)
    if ah and vendor then return min(ah, vendor) end
    return ah or vendor
end

local function Money(copper)
    local s = GetMoneyString(abs(copper), true)
    return copper < 0 and ("-" .. s) or s
end

-- A recipe's profit, priced once: kept until the prices change or the window
-- opens again. false where a price is missing.
local nets = {}
local function Net(info)
    local id = info.recipeID
    local v = nets[id]
    if v == nil then
        local s = Schematic(id)
        if s == nil and schematics[id] == nil then return end   -- not in yet: ask again
        v = false
        local sale = s and Price(s.item)
        if sale then
            sale = sale * s.count
            local mats = 0
            for i = 1, #s do
                local p = s[i][1] and Price(s[i][1], true)
                if not p then
                    mats = nil
                    break
                end
                mats = mats + p * s[i][2]
            end
            if mats then v = sale - floor(sale * 0.05 + 0.5) - mats end
        end
        nets[id] = v
    end
    return v or nil
end

-- Reused on every fill: the result, its entries and the seen set.
local topOut, topPool, topSeen, topN = {}, {}, {}, 0
local function TopVisit(node)
    local data = node:GetData()
    local info = data and data.recipeInfo
    if info and info.learned and not info.favoritesInstance and not topSeen[info.recipeID] then
        topSeen[info.recipeID] = true
        local net = Net(info)
        if net then
            topN = topN + 1
            local e = topPool[topN]
            if not e then
                e = {}
                topPool[topN] = e
            end
            e.info, e.net = info, net
            topOut[topN] = e
        end
    end
end
local function TopOrder(a, b) return a.net > b.net end
local function TopProfits()
    wipe(topOut)
    wipe(topSeen)
    topN = 0
    local dp = listBox and listBox:GetDataProvider()
    if not dp then return topOut end
    dp:ForEach(TopVisit, false)
    table.sort(topOut, TopOrder)
    for i = #topOut, PROFIT_TOP + 1, -1 do topOut[i] = nil end
    return topOut
end

-- The game's own open-recipe request: Blizzard's code selects the recipe,
-- also one in a collapsed category, and nothing of ours touches its list.
-- WoW Forever's window sits on the profession itself, with no expansion line
-- chosen (GetProfessionChildSkillLineID is 0). Blizzard takes an open-recipe
-- answer for another line as another profession's and holds it until the next
-- list update, which can be a minute away. Choosing the recipe's own line first,
-- as Blizzard does when it gets round to the answer, lets it open at once.
-- (Selecting the recipe in the list from here taints the list's rows.)
local function PickProfitRow(row)
    local info = GetFD(row).info
    if not info then return end
    if C_TradeSkillUI.OpenRecipe then
        local api = C_TradeSkillUI
        if EllesmereUI.IS_FOREVER == true and api.GetProfessionChildSkillLineID and api.SetProfessionChildSkillLineID
            and api.GetProfessionInfoByRecipeID and api.GetProfessionChildSkillLineID() == 0 then
            local own = api.GetProfessionInfoByRecipeID(info.recipeID)
            local line = own and own.parentProfessionID and own.professionID
            if line and line ~= 0 then api.SetProfessionChildSkillLineID(line) end
        end
        api.OpenRecipe(info.recipeID)
    elseif recipeList then
        recipeList:SelectRecipe(info, true)
    end
end

local function FillProfitList()
    -- IsShown stays true while the window is closed: IsVisible does not.
    if not (profitList and profitList:IsVisible()) then return end
    local top = TopProfits()
    for i = 1, PROFIT_TOP do
        local row, e = profitRows[i], top[i]
        local d = GetFD(row)
        d.info = e and e.info
        if e then
            d.name:SetText(e.info.name)
            -- Three numbers, named: the game's color call returns a hex string
            -- fourth, and SetTextColor takes a fourth for the alpha.
            local r, g, b = 1, 1, 1
            local q = RecipeQuality(e.info.recipeID)
            if q and q > 1 then r, g, b = C_Item.GetItemQualityColor(q) end
            d.name:SetTextColor(r, g, b)
            d.money:SetText(Money(e.net))
            if e.net >= 0 then d.money:SetTextColor(0.25, 0.75, 0.25) else d.money:SetTextColor(1, 0.35, 0.35) end
            row:Show()
        else
            row:Hide()
        end
    end
    profitList.empty:SetShown(#top == 0)
end
local refillSoon = WSkin.Debounce(FillProfitList)

local function EnsureProfitList(f)
    if profitList then return profitList end
    profitList = CreateFrame("Frame", nil, f.CraftingPage or f)
    mine[profitList] = true
    profitList:SetSize(DOCK_W, SIDE_TOP + 6 + PROFIT_TOP * PROFIT_ROW_H + 8)
    SideWindow(profitList, EllesmereUI.L("Most profitable"))
    local empty = profitList:CreateFontString(nil, "OVERLAY")
    Font(empty, 11, MUTED[1], MUTED[2], MUTED[3])
    empty:SetPoint("TOPLEFT", profitList, "TOPLEFT", 12, -(SIDE_TOP + 10))
    empty:SetText(EllesmereUI.L("No prices yet: scan the Auction House with Auctionator."))
    empty:SetWidth(DOCK_W - 24)
    empty:SetJustifyH("LEFT")
    empty:Hide()   -- like the rows: only a fill shows it
    profitList.empty = empty
    for i = 1, PROFIT_TOP do
        local row = CreateFrame("Button", nil, profitList)
        row:SetHeight(PROFIT_ROW_H)
        row:SetPoint("TOPLEFT", profitList, "TOPLEFT", 8, -(SIDE_TOP + 6) - (i - 1) * PROFIT_ROW_H)
        row:SetPoint("TOPRIGHT", profitList, "TOPRIGHT", -8, -(SIDE_TOP + 6) - (i - 1) * PROFIT_ROW_H)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(1, 1, 1, 0.06)
        local d = GetFD(row)
        d.money = row:CreateFontString(nil, "OVERLAY")
        Font(d.money, 11)
        d.money:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        d.name = row:CreateFontString(nil, "OVERLAY")
        Font(d.name, 11)
        d.name:SetPoint("LEFT", row, "LEFT", 4, 0)
        d.name:SetPoint("RIGHT", d.money, "LEFT", -6, 0)
        d.name:SetJustifyH("LEFT")
        d.name:SetWordWrap(false)
        row:SetScript("OnClick", PickProfitRow)
        row:Hide()
        profitRows[i] = row
    end
    return profitList
end

SetProfitOpen = function(open)
    local f = _G.ProfessionsFrame
    if not f then return end
    profitOpen = open and true or false
    EnsureProfitList(f):SetShown(profitOpen)
    LayoutSide(f)
    FillProfitList()
end

-------------------------------------------------------------------------------
--  Unlearned (WoW Forever): the open profession's recipes the character has
--  yet to learn, in a list beside the window. Blizzard's own list never shows
--  them there: its builder switches the "unlearned" filter off again after
--  every list it builds. So the list is ours, and Blizzard's list and filters
--  stay as they are.
--    * A recipe whose item the game has no data for cannot be made, and is
--      left out (the game lists such leftovers with the rest).
--    * EllesmereUIDB.professionUnlearnedSort orders it: "level" (unset), the
--      lowest first, by the skill a recipe turns yellow at (the skill it is
--      learned at is not in the game's data); "name"; or "category", under
--      the game's categories in the game's own order.
--    * The tooltip is the recipe's own, with its skill-up levels. A modified
--      click links the recipe, as in Blizzard's list.
-------------------------------------------------------------------------------
local refillUnlearnedSoon   -- set below
local unlearnedDirty = true   -- the learned set or an item's data changed since the last fill

-- Whether a recipe makes an item the game has no data for. The data names
-- the candidates as of its build; the game has the last word, asked once for
-- each, so a recipe whose item has arrived since joins the list.
local missingAsked = {}
local function ItemMissing(info)
    if not NoItemInData(info.skillLineAbilityID) then return false end
    local s = Schematic(info.recipeID)
    local itemID = s and s.item
    if not itemID then return true end
    -- No such item at all: asking for its data raises an error.
    if C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(itemID) then return true end
    if C_Item.GetItemQualityByID(itemID) then return false end
    if not missingAsked[itemID] and C_Item.RequestLoadItemDataByID then
        missingAsked[itemID] = true
        AskItem(itemID, 2)
    end
    return true
end

local function SortMode()
    local v = EllesmereUIDB and EllesmereUIDB.professionUnlearnedSort
    return (v == "name" or v == "category") and v or "level"
end

local function ByName(a, b)
    local an, bn = a.info.name, b.info.name
    if an ~= bn then
        -- As Blizzard's list compares names: letter case aside.
        local c = strcmputf8i and strcmputf8i(an, bn) or (an < bn and -1 or 1)
        if c ~= 0 then return c < 0 end
    end
    return a.info.recipeID < b.info.recipeID
end

-- Recipes with no levels in the data go last.
local function ByLevel(a, b)
    local la, lb = a.yellow or 1e9, b.yellow or 1e9
    if la ~= lb then return la < lb end
    return ByName(a, b)
end

local function ByCategory(a, b)
    local ka, kb = a.cat and a.cat.sort, b.cat and b.cat.sort
    if ka ~= kb then
        if not ka then return false end
        if not kb then return true end
        return ka < kb
    end
    return ByLevel(a, b)
end

-- A category's name and its place among the others as Blizzard's list has
-- them: by uiOrder then name, a parent's children together. One string per
-- category that sorts that way.
local function Category(categoryID, cache)
    local cat = cache[categoryID]
    if cat == nil then
        cat = false
        cache[categoryID] = cat   -- a category that names itself among its parents ends here
        local info = C_TradeSkillUI.GetCategoryInfo and C_TradeSkillUI.GetCategoryInfo(categoryID)
        if info then
            local own = ("%06d%s"):format(max(0, min(999999, floor(tonumber(info.uiOrder) or 0))), info.name or "")
            local parent = info.parentCategoryID and Category(info.parentCategoryID, cache)
            cat = { name = info.name, sort = (parent and (parent.sort .. "\1") or "") .. own }
            cache[categoryID] = cat
        end
    end
    return cat
end

-- The list's rows in order, and how many of them are recipes (the category
-- order has a heading before each category's recipes).
local function UnlearnedRecipes()
    local out = {}
    local ids = C_TradeSkillUI.GetAllRecipeIDs()
    if type(ids) ~= "table" then return out, 0 end
    local prof = Professions.GetProfessionInfo()
    local line = prof and prof.professionID
    if line == 0 then line = nil end
    local mode = SortMode()
    local seen, cats = {}, {}
    for _, id in ipairs(ids) do
        -- As Blizzard's list has it: a recipe of several ranks is its first.
        local info = Professions.GetFirstRecipe(C_TradeSkillUI.GetRecipeInfo(id))
        local recipeID = info and info.recipeID
        if recipeID and not seen[recipeID] then
            seen[recipeID] = true
            if not info.learned and info.name
                and (not line or C_TradeSkillUI.IsRecipeInSkillLine(recipeID, line))
                and not ItemMissing(info) then
                local e = { info = info }
                -- Its levels, where the data has them (grey may equal yellow:
                -- a recipe that turns grey straight from orange).
                local yellow, grey = SkillUps(info.skillLineAbilityID)
                if grey then e.yellow, e.grey = yellow, grey end
                if mode == "category" and info.categoryID then e.cat = Category(info.categoryID, cats) or nil end
                out[#out + 1] = e
            end
        end
    end
    local n = #out
    if mode ~= "category" then
        table.sort(out, mode == "name" and ByName or ByLevel)
        return out, n
    end
    table.sort(out, ByCategory)
    local rows, last = {}, nil
    for _, e in ipairs(out) do
        local key = e.cat and e.cat.sort or false
        if key ~= last then
            last = key
            rows[#rows + 1] = { header = e.cat and e.cat.name or _G.OTHER or "" }
        end
        rows[#rows + 1] = e
    end
    return rows, n
end

local function LevelText(c, level)
    return EllesmereUI.ColorText(level, c[1], c[2], c[3])
end

local function UnlearnedEnter(row)
    local e = GetFD(row).entry
    if not e then return end
    local info = e.info
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if info.hyperlink then
        GameTooltip:SetHyperlink(info.hyperlink)
    else
        GameTooltip:SetSpellByID(info.recipeID)
    end
    if e.grey then
        local levels = LevelText(DIFF[3], e.grey)
        if e.grey > e.yellow then
            levels = LevelText(DIFF[1], e.yellow) .. "  " .. LevelText(DIFF[2], floor((e.yellow + e.grey) / 2))
                .. "  " .. levels
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(EllesmereUI.L("Skill-up levels"), levels, MUTED[1], MUTED[2], MUTED[3], 1, 1, 1)
    end
    GameTooltip:Show()
end

local function UnlearnedLeave()
    GameTooltip:Hide()
end

local function UnlearnedClick(row)
    local e = GetFD(row).entry
    if not (e and IsModifiedClick()) then return end
    local link = e.info.hyperlink or (C_TradeSkillUI.GetRecipeLink and C_TradeSkillUI.GetRecipeLink(e.info.recipeID))
    if link then HandleModifiedItemClick(link) end
end

-- The scroll box hands out its rows again as the list moves: dressed once,
-- filled every time.
local function InitUnlearnedRow(row, e)
    local d = GetFD(row)
    if not d.name then
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(1, 1, 1, 0.06)
        d.icon = row:CreateTexture(nil, "ARTWORK")
        d.icon:SetSize(ROW_ICON, ROW_ICON)
        d.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        WSkin.SetIconCrop(d.icon, 0.08)
        d.name = row:CreateFontString(nil, "OVERLAY")
        Font(d.name, 11)
        d.name:SetJustifyH("LEFT")
        d.name:SetWordWrap(false)
        row:SetScript("OnEnter", UnlearnedEnter)
        row:SetScript("OnLeave", UnlearnedLeave)
        row:SetScript("OnClick", UnlearnedClick)
    end
    d.entry = e
    local info = e.info
    -- Recipe Rows: the name takes the icon's room while it is off (anchored
    -- again only when the switch changed).
    local iconOn = RowIcons()
    if d.iconOn ~= iconOn then
        d.iconOn = iconOn
        d.icon:SetShown(iconOn)
        d.name:ClearAllPoints()
        if iconOn then
            d.name:SetPoint("LEFT", d.icon, "RIGHT", 5, 0)
        else
            d.name:SetPoint("LEFT", row, "LEFT", 4, 0)
        end
        d.name:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    end
    if iconOn then d.icon:SetTexture(info.icon) end
    d.name:SetText(info.name)
    local r, g, b = 1, 1, 1
    local q = RecipeQuality(info.recipeID)
    if q and q > 1 then r, g, b = C_Item.GetItemQualityColor(q) end
    d.name:SetTextColor(r, g, b)
    -- A row that changes under the mouse changes its tooltip with it.
    if GameTooltip:IsOwned(row) then UnlearnedEnter(row) end
end

-- A category's heading in the category order: its name over a thin rule, as
-- the recipe list's own headings have them.
local function InitUnlearnedHeader(frame, e)
    local d = GetFD(frame)
    if not d.label then
        d.label = frame:CreateFontString(nil, "OVERLAY")
        Font(d.label, 11, MUTED[1], MUTED[2], MUTED[3])
        d.label:SetPoint("LEFT", frame, "LEFT", 4, -1)
        d.label:SetPoint("RIGHT", frame, "RIGHT", -6, -1)
        d.label:SetJustifyH("LEFT")
        d.label:SetWordWrap(false)
        local rule = frame:CreateTexture(nil, "ARTWORK")
        rule:SetColorTexture(1, 1, 1, 0.12)
        rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4, 0)
        rule:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 0)
        rule:SetHeight(OnePixel(frame))
    end
    d.label:SetText(e.header)
end

RepaintUnlearned = function()
    local win = unlearnedList
    if not (win and win:IsVisible()) then return end
    GetFD(win).box:ForEachFrame(function(frame, e)
        if not e.header then InitUnlearnedRow(frame, e) end
    end)
end

local function EnsureUnlearnedList(f)
    if unlearnedList then return unlearnedList end
    local win = CreateFrame("Frame", nil, f.CraftingPage or f)
    unlearnedList = win
    mine[win] = true
    win:SetSize(DOCK_W, UNLEARNED_MIN_H)
    local d = GetFD(win)
    d.title = SideWindow(win, EllesmereUI.L("Unlearned"))
    local empty = win:CreateFontString(nil, "OVERLAY")
    Font(empty, 11, MUTED[1], MUTED[2], MUTED[3])
    empty:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -(SIDE_TOP + 10))
    empty:SetWidth(DOCK_W - 24)
    empty:SetJustifyH("LEFT")
    empty:SetText(EllesmereUI.L("No unlearned recipes here."))
    empty:Hide()   -- only a fill shows it
    d.empty = empty

    -- Blizzard's scroll list and its slim bar, in the house look. The list
    -- takes the bar's room while there is nothing to scroll.
    local box = CreateFrame("Frame", nil, win, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, win, "MinimalScrollBar")
    box:SetPoint("TOPLEFT", win, "TOPLEFT", 8, -(SIDE_TOP + 6))
    box:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 8)
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(SIDE_ROW_H)   -- plain frame types have no height of their own
    view:SetElementFactory(function(factory, e)
        if e.header then
            factory("Frame", InitUnlearnedHeader)
        else
            factory("Button", InitUnlearnedRow)
        end
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    if ScrollUtil.AddManagedScrollBarVisibilityBehavior and CreateAnchor then
        ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar, {
            CreateAnchor("TOPLEFT", win, "TOPLEFT", 8, -(SIDE_TOP + 6)),
            CreateAnchor("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 8),
        }, {
            CreateAnchor("TOPLEFT", win, "TOPLEFT", 8, -(SIDE_TOP + 6)),
            CreateAnchor("BOTTOMRIGHT", win, "BOTTOMRIGHT", -8, 8),
        })
    end
    if WSkin.ScrollBar then WSkin.ScrollBar(bar) end
    d.box = box
    return win
end

local function FillUnlearnedList()
    local win = unlearnedList
    if not (win and win:IsVisible()) then return end
    -- Between two professions the game has neither's recipes: the list waits
    -- for the update that follows, as Blizzard's does.
    if C_TradeSkillUI.IsDataSourceChanging and C_TradeSkillUI.IsDataSourceChanging() then return end
    local d = GetFD(win)
    -- The whole list is built again only for another profession or order, a
    -- recipe learned, or an item's data arriving.
    local prof = Professions.GetProfessionInfo()
    local line, mode = prof and prof.professionID, SortMode()
    if not unlearnedDirty and line == d.line and mode == d.mode then return end
    unlearnedDirty = false
    local same = line == d.line and mode == d.mode
    d.line, d.mode = line, mode
    local rows, n = UnlearnedRecipes()
    d.title:SetText(n > 0 and EllesmereUI.Lf("Unlearned (%d)", n) or EllesmereUI.L("Unlearned"))
    d.empty:SetShown(n == 0)
    d.want = SIDE_TOP + 6 + #rows * SIDE_ROW_H + 8
    -- The window's height first: the list lays out in it.
    local f = _G.ProfessionsFrame
    if f then LayoutSide(f) end
    -- Another profession, or another order, starts at the top; the same keeps its place.
    d.box:SetDataProvider(CreateDataProvider(rows),
        same and ScrollBoxConstants.RetainScrollPosition or ScrollBoxConstants.DiscardScrollPosition)
end
refillUnlearnedSoon = WSkin.Debounce(FillUnlearnedList)

SetUnlearnedOpen = function(open)
    local f = _G.ProfessionsFrame
    if not f then return end
    unlearnedOpen = open and true or false
    unlearnedDirty = true
    EnsureUnlearnedList(f):SetShown(unlearnedOpen)
    LayoutSide(f)
    FillUnlearnedList()
end

-------------------------------------------------------------------------------
--  Install: once Blizzard_Professions is in
-------------------------------------------------------------------------------
local installed
-- Held only while the window is open.
local LIST_EVENTS = { "TRADE_SKILL_LIST_UPDATE", "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "TRADE_SKILL_CLOSE" }
local function Listen(on)
    for i = 1, #LIST_EVENTS do
        if on then events:RegisterEvent(LIST_EVENTS[i]) else events:UnregisterEvent(LIST_EVENTS[i]) end
    end
    -- Item data still on the way when the window closes is asked for again
    -- by the next open that needs it.
    if not on and itemWaiting > 0 then
        events:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
        for itemID in pairs(itemWaits) do
            itemsAsked[itemID] = nil
            missingAsked[itemID] = nil
        end
        wipe(itemWaits)
        itemWaiting = 0
    end
end

-- Reported for a failed load too: only data that arrived repaints or refills.
local function OnItemData(itemID, ok)
    local w = itemWaits[itemID]
    if not w then return end
    itemWaits[itemID] = nil
    itemWaiting = itemWaiting - 1
    if itemWaiting == 0 then events:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
    if not ok then return end
    if w ~= 2 then
        itemsAsked[itemID] = nil
        repaintSoon()
    end
    if w ~= 1 then
        unlearnedDirty = true
        refillUnlearnedSoon()
    end
end
local dropSoon   -- set at install

-- Rebuilt rows are dressed as the list hands them out: nothing to repaint here.
local function OnListChanged()
    local was = skillNow
    skillNow = nil
    -- A skill point with no new list behind it: the rows on show take the new chance.
    if was ~= nil and (CurrentSkill() or false) ~= was then repaintSoon() end
    if shown.info and fitForm then ShowPanel(fitForm, shown.info) end
    if profitOpen then refillSoon() end
    if unlearnedOpen then refillUnlearnedSoon() end
end

local function Setup()
    local f = _G.ProfessionsFrame
    if installed or not f or f:IsForbidden() then return end
    installed = true
    -- Another addon can load Blizzard_Professions before the theme is resolved.
    if not WSkin.Theme.fontPath then WSkin.ResolveTheme() end
    local cp = f.CraftingPage
    local forever = (f.rightProfessionTabs and f.ProfessionsOverviewTab) and true or false

    -- One pass a frame, however many of Blizzard's refreshes ask for it, and
    -- none while the window is closed (Blizzard refreshes its tabs on every
    -- skill line change).
    -- The tabs are ours on retail, and on WoW Forever under Title Row Tabs.
    hosting = (not forever) or TITLE_TABS
    local layoutSoon = WSkin.Debounce(function()
        if not f:IsShown() then return end
        if forever then RestyleForever(f) end
        if hosting then LayoutTabs(f, chipsWidth, forever) end
        PlaceChips(f)
        LayoutSide(f)
    end)
    local function relayout()
        if f:IsShown() then layoutSoon() end
    end
    if hosting then apiLayout = relayout end
    -- Some addons clear the window's OnHide script, and this hook with it: the
    -- close event lets go of the list events as well.
    dropSoon = WSkin.Debounce(function()
        if not f:IsShown() then Listen(false) end
    end)
    local function Opened()
        skillNow = nil
        wipe(nets)
        unlearnedDirty = true   -- a recipe may have been learned while it was closed
        layoutSoon()
        if profitOpen then refillSoon() end
        if unlearnedOpen then refillUnlearnedSoon() end
        Listen(true)
    end
    f:HookScript("OnShow", Opened)
    f:HookScript("OnHide", function() Listen(false) end)
    -- Retail's Refresh runs on every list update (each craft, filter, search):
    -- the tabs only change with the profession.
    if not forever then
        local lastLine
        hooksecurefunc(f, "Refresh", function()
            local info = f.professionInfo
            local line = info and info.profession
            if line == lastLine then return end
            lastLine = line
            relayout()
        end)
        -- Each of retail's pages has a width of its own: a layout made on a wider
        -- one is redone once the recipes, and the toggles with them, are back.
        f:HookScript("OnSizeChanged", function()
            if cp:IsVisible() then relayout() end
        end)
    end
    -- Blizzard refills names and icons on every refresh (opening, learning).
    if f.RefreshRightTabs then hooksecurefunc(f, "RefreshRightTabs", relayout) end
    -- Title Row Tabs: the overview page and back move the selection.
    if forever and TITLE_TABS and f.RightTabSelected then hooksecurefunc(f, "RightTabSelected", relayout) end
    local function resized()
        relayout()
        fitSoon()
    end
    if f.SetMaximized then hooksecurefunc(f, "SetMaximized", resized) end
    if f.SetMinimized then hooksecurefunc(f, "SetMinimized", resized) end

    local rl = cp and cp.RecipeList
    recipeList = rl
    if rl and rl.ScrollBox and ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
        listBox = rl.ScrollBox
        ScrollUtil.AddInitializedFrameCallback(listBox, OnRowInit, nil, false)
        BuildChips(f, rl)
        -- Told of each rebuilt list before the scroll box lays it out.
        local reassigned = ScrollBoxListMixin and ScrollBoxListMixin.Event
            and ScrollBoxListMixin.Event.OnDataProviderReassigned
        if reassigned and listBox.RegisterCallback and listBox.GetDataProvider then
            lastList = listBox:GetDataProvider()
            listBox:RegisterCallback(reassigned, OnListReassigned, events)
        end
        -- Rows on show before this installed.
        repaintSoon()
    end

    local form = cp and cp.SchematicForm
    if form and form.Init then hooksecurefunc(form, "Init", ShowPanel) end
    -- Late recipe data moves the slots after Init; Blizzard ends that with this
    -- call, and every Init with it too: measured again only where an edge the
    -- panel was placed by has moved.
    if form and form.UpdateOutputItem then
        hooksecurefunc(form, "UpdateOutputItem", function()
            if not fitWanted then return end
            local text, box = placed.Edges(form)
            if text ~= placed.text or box ~= placed.box then fitSoon() end
        end)
    end

    -- Kept profits go when the prices do, and an open Most profitable list
    -- takes the new prices.
    local api = PriceAPI()
    if api and api.RegisterForDBUpdate then
        pcall(api.RegisterForDBUpdate, "EllesmereUI", function()
            wipe(nets)
            if profitOpen then refillSoon() end
        end)
    end

    -- The options page's Unlearned Sort: the open list takes the new order at once.
    EllesmereUI._refreshProfessionUnlearned = function()
        if unlearnedOpen then refillUnlearnedSoon() end
    end
    -- The options page's Recipe Rows: the rows on show take the new choice at once.
    EllesmereUI._refreshProfessionRows = repaintSoon

    if f:IsShown() then Opened() end
end

events:SetScript("OnEvent", function(self, event, arg1, arg2)
    if event == "ITEM_DATA_LOAD_RESULT" then
        OnItemData(arg1, arg2)
    elseif event == "ADDON_LOADED" then
        if arg1 == "Blizzard_Professions" then
            self:UnregisterEvent("ADDON_LOADED")
            Setup()
        end
    elseif event == "TRADE_SKILL_CLOSE" then
        dropSoon()
    else
        if event == "NEW_RECIPE_LEARNED" then unlearnedDirty = true end
        OnListChanged()
    end
end)

if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then
    Setup()
else
    events:RegisterEvent("ADDON_LOADED")
end
