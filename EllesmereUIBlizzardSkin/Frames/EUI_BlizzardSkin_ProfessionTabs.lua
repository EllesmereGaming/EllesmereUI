if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Profession window restyle (EllesmereUIDB.professionTabs, card "professions"),
-- WoW Forever and retail:
--   * Profession tabs in the window's title row (side column while retail's
--     window is minimized). WoW Forever's own tabs (Blizzard's side tabs, which
--     cast the profession spell) are moved there and restyled, so clicks stay
--     Blizzard's; retail has none, so its tabs are ours and open the
--     profession through C_TradeSkillUI.OpenTradeSkill, out of combat.
--   * Recipe rows: icon, name in the crafted item's quality color, a
--     difficulty dot and the chance of a skill point. Category headers in the
--     house look; categories keep the way the player left them (collapsed or
--     open) when the list is rebuilt.
--   * Filter tabs under the search box (text, the accent line under an
--     active one) for Blizzard's own "has skill up" and "have materials"
--     filters; with Auctionator a "Most profitable" list of the ten best
--     crafts in the list, beside the window; and on WoW Forever, whose own
--     list never shows them, an "Unlearned" list of the recipes yet to learn
--     (EllesmereUIDB.professionUnlearnedSort orders it: by skill level, by
--     name, or under the game's categories).
--   * A panel under the recipe: chance of a skill point with the orange /
--     yellow / green / grey breakpoints, and a profit breakdown when
--     Auctionator is loaded (its price API). Where the recipe leaves it no
--     room it shrinks to one line, or steps aside: it never covers the
--     recipe's own content or another addon's.
--   * A dock beside the window for other addons' panels (queues, guides,
--     zone recipes). Nothing shows until an addon registers one:
--
--     EllesmereUI.ProfessionDock.Register(key, {
--         title    = "Craft queue",              -- panel heading
--         height   = 120,                        -- content height, 40-400
--         OnCreate = function(content) end,      -- build into content, once
--         OnRecipe = function(content, recipeInfo) end, -- optional: recipe shown
--     })
--
-- Read once at load (the toggle reloads): nothing installs while it is off.
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local WSkin = ns.WSkin

local floor, ceil, max, min, abs = math.floor, math.ceil, math.max, math.min, math.abs

-------------------------------------------------------------------------------
--  Dock API: defined always (a table and a list, no frames) so addons can
--  register before or after this feature is on; panels build only when it is.
-------------------------------------------------------------------------------
local dockSpecs, dockOrder = {}, {}
local BuildDockPanel   -- set below once the feature installs

EllesmereUI.ProfessionDock = EllesmereUI.ProfessionDock or {}
function EllesmereUI.ProfessionDock.Register(key, spec)
    if type(key) ~= "string" or type(spec) ~= "table" or dockSpecs[key] then return false end
    if type(spec.title) ~= "string" or type(spec.OnCreate) ~= "function" then return false end
    dockSpecs[key] = spec
    dockOrder[#dockOrder + 1] = key
    if BuildDockPanel then BuildDockPanel(key) end
    return true
end

if not (WSkin and WSkin.Tab and WSkin.SetTabSelection and WSkin.SetIconCrop and WSkin.Debounce
        and WSkin.AccentBarColor and WSkin.AccentBarShown and WSkin.AddBorder and WSkin.Font
        and WSkin.RegisterAccentUnderline and WSkin.OnLooksChanged and WSkin.Shell and WSkin.GetFFD) then return end

local _, GetFD = EllesmereUI.NewFrameData()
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

local function Enabled()
    return EllesmereUIDB and EllesmereUIDB.professionTabs == true
end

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
--  Skill-up data. The breakpoints are game data (SkillLineAbility), not in the
--  API: EUI_BlizzardSkin_ProfessionTabsData<client>.lua holds them per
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
local skillNow
local function CurrentSkill()
    if skillNow == nil then
        local info = Professions.GetProfessionInfo()
        local s = info and info.skillLevel
        skillNow = (s and s > 0) and (s + (info.skillModifier or 0)) or false
    end
    return skillNow or nil
end

-- pct, yellow, grey, skill for a recipe that skills up by breakpoints.
-- Quality and crafting-stat recipes (Dragonflight on) skill up another way.
local function Chance(recipeInfo)
    if not (recipeInfo and recipeInfo.learned) then return end
    if recipeInfo.supportsQualities or recipeInfo.supportsCraftingStats then return end
    if not Professions.InLocalCraftingMode() then return end
    local yellow, grey = SkillUps(recipeInfo.skillLineAbilityID)
    if not grey or grey <= yellow then return end
    local skill = CurrentSkill()
    if not skill then return end
    local pct
    if skill >= grey then
        pct = 0
    elseif skill < yellow then
        pct = 100
    else
        pct = floor((grey - skill) / (grey - yellow) * 100 + 0.5)
    end
    return pct, yellow, grey, skill
end

-------------------------------------------------------------------------------
--  Profession tabs: title row, or a side column while retail is minimized
-------------------------------------------------------------------------------
local ownTabs = {}
local sideMode = false
local tabRule   -- the rule after WoW Forever's overview tab

local function TitleText(f)
    return (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
end

local function IsMinimized()
    return ProfessionsUtil and ProfessionsUtil.IsCraftingMinimized
        and ProfessionsUtil.IsCraftingMinimized() and true or false
end

local function DressTab(tab, text)
    local d = GetFD(tab)
    if not d.dressed then
        d.dressed = true
        WSkin.Tab(tab, { text = text or "", darkActive = true })
        -- WoW Forever's side tabs draw an icon; these tabs are text.
        if tab.Icon then tab.Icon:SetAlpha(0) end
    end
    local label = WSkin.GetFFD(tab).label
    if label and text then label:SetText(text) end
    d.w = floor((label and label:GetStringWidth() or 40) + TAB_PAD * 2 + 0.5)
end

local function PlaceTabs(f, tabs)
    sideMode = IsMinimized()
    local widest = 0
    for i = 1, #tabs do widest = max(widest, GetFD(tabs[i]).w or 0) end
    for i, tab in ipairs(tabs) do
        tab:ClearAllPoints()
        if sideMode then
            tab:SetSize(widest, TAB_H)
            if i == 1 then
                tab:SetPoint("TOPLEFT", f, "TOPRIGHT", 2, -40)
            else
                tab:SetPoint("TOPLEFT", tabs[i - 1], "BOTTOMLEFT", 0, -2)
            end
        else
            tab:SetSize(GetFD(tab).w, TAB_H)
            if i == 1 then
                tab:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -2)
            else
                -- One pixel apart, as the engine spaces a tab row; room for
                -- the rule after WoW Forever's overview tab.
                local gap = OnePixel(tab)
                if tabs[i - 1] == f.ProfessionsOverviewTab then gap = gap + 16 end
                tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", gap, 0)
            end
        end
    end
    -- WoW Forever's overview tab (the profession book) is the way home, not a
    -- profession: a rule sets it apart from the professions after it.
    local book = f.ProfessionsOverviewTab
    local ruled = (book and not sideMode and #tabs > 1 and tabs[1] == book) and true or false
    if ruled and not tabRule then
        -- Its own frame: the engine fades the textures of the window itself.
        tabRule = CreateFrame("Frame", nil, f)
        tabRule:SetSize(OnePixel(f), 12)
        local T = WSkin.Theme
        local line = tabRule:CreateTexture(nil, "ARTWORK")
        line:SetAllPoints(tabRule)
        line:SetColorTexture(T.brdR, T.brdG, T.brdB, T.brdA)
    end
    if tabRule then
        tabRule:SetShown(ruled)
        if ruled then
            tabRule:ClearAllPoints()
            tabRule:SetPoint("LEFT", book, "RIGHT", 8, 0)
        end
    end
    -- The active tab names the profession: the title stays only without tabs.
    local title = TitleText(f)
    if title then title:SetAlpha((#tabs > 0 and not sideMode) and 0 or 1) end
    GetFD(f).sideWidth = (sideMode and #tabs > 0) and (widest + 2) or 0
end

-- WoW Forever: Blizzard's overview tab, then its profession tabs.
local function ForeverTabs(f)
    local list = { f.ProfessionsOverviewTab }
    for _, tab in ipairs(f.rightProfessionTabs) do list[#list + 1] = tab end
    return list
end

local function LayoutForever(f)
    local shown = {}
    for _, tab in ipairs(ForeverTabs(f)) do
        if tab and not tab:IsForbidden() then
            DressTab(tab, tab.tooltipText)
            if tab:IsShown() then shown[#shown + 1] = tab end
        end
    end
    PlaceTabs(f, shown)
end

local function ForeverSelected(f, selected)
    for _, tab in ipairs(ForeverTabs(f)) do
        if tab and GetFD(tab).dressed then WSkin.SetTabSelection(tab, tab == selected) end
    end
end

local function OpenProfession(tab)
    local id = GetFD(tab).skillLine
    if not id or InCombatLockdown() then return end
    local cur = C_TradeSkillUI.GetBaseProfessionInfo()
    if cur and cur.professionID == id then return end
    C_TradeSkillUI.OpenTradeSkill(id)
end

-- Retail: one tab per profession with a crafting window. Archaeology (the
-- third slot) opens its own window, so it gets none.
local function LayoutRetail(f)
    local inLocal = Professions.InLocalCraftingMode()
    local cur = C_TradeSkillUI.GetBaseProfessionInfo()
    local curID = cur and cur.professionID
    local shown = {}
    -- GetProfessions leaves nil holes (no archaeology, no second profession).
    local profs = { GetProfessions() }
    for i = 1, 7 do
        local name, offset, skillLine
        if inLocal and profs[i] and i ~= 3 then
            local _
            name, _, _, _, _, offset, skillLine = GetProfessionInfo(profs[i])
        end
        local item = offset and C_SpellBook.GetSpellBookItemInfo(offset + 1, Enum.SpellBookSpellBank.Player)
        local spellID = item and item.spellID
        if skillLine and spellID and C_TradeSkillUI.CanTradeSkillShowCraftingUI(spellID) then
            local n = #shown + 1
            local tab = ownTabs[n]
            if not tab then
                tab = CreateFrame("Button", nil, f)
                tab:RegisterForClicks("LeftButtonUp")
                tab:SetScript("OnClick", OpenProfession)
                ownTabs[n] = tab
            end
            GetFD(tab).skillLine = skillLine
            DressTab(tab, name)
            tab:Show()
            WSkin.SetTabSelection(tab, skillLine == curID)
            shown[n] = tab
        end
    end
    for i = #shown + 1, #ownTabs do ownTabs[i]:Hide() end
    PlaceTabs(f, shown)
end

-------------------------------------------------------------------------------
--  Recipe rows: icon, quality-colored name, difficulty dot, skill-up chance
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
    -- Not cached yet: repaint the list once the item arrives (asked once).
    if not itemsAsked[itemID] and Item and Item.CreateFromItemID then
        itemsAsked[itemID] = true
        Item:CreateFromItemID(itemID):ContinueOnItemLoad(function()
            itemsAsked[itemID] = nil
            repaintSoon()
        end)
    end
    return nil
end

local function PaintLabel(btn)
    local d = GetFD(btn)
    local c = d.color
    if not c or d.hover then return end
    btn.Label:SetVertexColor(c.r, c.g, c.b)
end

local RIGHT_W = 50     -- dot and chance at the row's right end
local RIGHT_DOT = 16   -- the dot alone
-- Whether the list on show has a skill-up chance on any recipe. Where it has
-- none (retail's quality recipes, a linked profession) the rows keep no empty
-- column for it: the dot sits at the row's end.
local pctColumn = true

local function ListHasChance(list)
    if not (list and list.ForEach) then return true end
    local found = false
    list:ForEach(function(node)
        if found then return end
        local data = node.GetData and node:GetData()
        local info = data and data.recipeInfo
        if info and Chance(Professions.GetHighestLearnedRecipe(info) or info) then found = true end
    end, false)
    return found
end

-- Blizzard sizes the name to the row, less its lock icon. The same room here,
-- less what the row holds besides: the icon, the craftable count after the
-- name (Blizzard leaves it out of its own sum, so a count ran on over the
-- dot) and the dot and chance at the row's end.
local function FitRowLabel(btn)
    local lock = btn.LockedIcon:IsShown() and btn.LockedIcon:GetWidth() or 0
    local count = btn.Count
    local counted = (count and count:IsShown()) and count:GetStringWidth() or 0
    local room = btn:GetWidth() - (lock + 10 + btn.SkillUps:GetWidth() + ROW_ICON + 6 + counted + (GetFD(btn).ends or 0))
    btn.Label:SetWidth(btn:GetWidth())
    btn.Label:SetWidth(max(1, min(room, btn.Label:GetStringWidth())))
end

local function DecorateRow(btn, recipeInfo)
    if not (btn and btn.Label and btn.SkillUps) or btn:IsForbidden() then return end
    local d = GetFD(btn)
    if not d.icon then
        local ic = btn:CreateTexture(nil, "OVERLAY")
        ic:SetSize(ROW_ICON, ROW_ICON)
        ic:SetPoint("LEFT", btn.SkillUps, "RIGHT", 2, 0)
        WSkin.SetIconCrop(ic, 0.08)
        d.icon = ic
        btn.Label:ClearAllPoints()
        btn.Label:SetPoint("LEFT", ic, "RIGHT", 4, 0)
        local pct = btn:CreateFontString(nil, "OVERLAY")
        Font(pct, 10, MUTED[1], MUTED[2], MUTED[3])
        pct:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        pct:SetWidth(34)
        pct:SetJustifyH("RIGHT")
        d.pct = pct
        local dot = btn:CreateTexture(nil, "OVERLAY")
        dot:SetSize(6, 6)
        dot:SetPoint("RIGHT", pct, "LEFT", -4, 0)
        d.dot, d.dotAtEnd = dot, false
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
    d.icon:SetTexture(shown.icon or recipeInfo.icon)

    -- A recipe Blizzard locks has its lock icon at the row's end: no dot or chance there.
    local locked = btn.LockedIcon:IsShown()
    local c = (not locked) and shown.learned and DIFF[shown.relativeDifficulty]
    if c then
        d.dot:SetColorTexture(c[1], c[2], c[3], 1)
        d.dot:Show()
    else
        d.dot:Hide()
    end
    local pct = (not locked) and pctColumn and Chance(shown)
    d.pct:SetText(pct and (pct .. "%") or "")
    -- The dot left of the chance column, or at the row's end in a list without one.
    if d.dotAtEnd == pctColumn then
        d.dotAtEnd = not pctColumn
        d.dot:ClearAllPoints()
        if pctColumn then
            d.dot:SetPoint("RIGHT", d.pct, "LEFT", -4, 0)
        else
            d.dot:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
        end
    end
    d.ends = locked and 0 or (pctColumn and RIGHT_W or RIGHT_DOT)
    FitRowLabel(btn)

    local q = shown.learned and RecipeQuality(shown.recipeID)
    if q and q ~= 1 then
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

local function OnRowInit(_, btn, node)
    local data = node and node.GetData and node:GetData()
    if not data then return end
    if data.recipeInfo then
        DecorateRow(btn, data.recipeInfo)
    elseif data.categoryInfo then
        DecorateHeader(btn, data.categoryInfo, node)
    end
end

local RepaintUnlearned   -- the unlearned list's rows, below

repaintSoon = WSkin.Debounce(function()
    if listBox and listBox:IsVisible() then
        listBox:ForEachFrame(function(btn, node) OnRowInit(nil, btn, node) end)
    end
    RepaintUnlearned()
end)

-------------------------------------------------------------------------------
--  Collapsed categories. Blizzard records which categories are collapsed only
--  when the window closes, and rebuilds the list from that record on every
--  list update (a filter, a craft, a skill point): a category collapsed or
--  opened since then springs back. Each rebuilt list takes over the state of
--  the list it replaces instead. Search results stay as Blizzard builds them.
-------------------------------------------------------------------------------
local categoryState = {}    -- category -> collapsed, as the lists last showed it
local lastList, lastSearch

-- Learned and unlearned recipes sit in separate copies of a category.
local function CategoryKey(node)
    local data = node.GetData and node:GetData()
    local cat = data and data.categoryInfo
    if cat and cat.categoryID then return cat.categoryID .. ":" .. tostring(data.group) end
end

local function OnListReassigned()
    local list = listBox:GetDataProvider()
    -- The same list set again (a rebuild in place) already has its state.
    if list == lastList then return end
    -- Its rows are laid out next: with a chance column or without.
    skillNow = nil
    pctColumn = ListHasChance(list)
    if lastList and not lastSearch and lastList.ForEach then
        lastList:ForEach(function(node)
            local key = CategoryKey(node)
            if key then categoryState[key] = node:IsCollapsed() and true or false end
        end, false)
    end
    lastList = list
    lastSearch = recipeList.SearchBox and recipeList.SearchBox:HasText() or false
    if not list or lastSearch or not list.ForEach then return end
    local changed = false
    list:ForEach(function(node)
        local key = CategoryKey(node)
        local want = key and categoryState[key]
        if want ~= nil and want ~= (node:IsCollapsed() and true or false) then
            node:SetCollapsed(want, false, true)   -- quietly: one layout below
            changed = true
        end
    end, false)
    -- The list keeps a flat copy of its open rows: this has it made again.
    if changed then list:Invalidate() end
end

-- A recipe in a collapsed category is not in the list to select: open the
-- categories it sits in first.
local function RevealRecipe(recipeID)
    local list = listBox and listBox:GetDataProvider()
    if not (list and list.FindElementDataByPredicate) then return end
    local node = list:FindElementDataByPredicate(function(n)
        local data = n.GetData and n:GetData()
        local info = data and data.recipeInfo
        return info and info.recipeID == recipeID and not info.favoritesInstance
    end, false)
    local parent = node and node:GetParent()
    local opened = false
    while parent do
        if parent:IsCollapsed() then
            parent:SetCollapsed(false, false, true)
            opened = true
        end
        parent = parent:GetParent()
    end
    if opened then list:Invalidate() end
end

-------------------------------------------------------------------------------
--  Filter tabs under the search box: Blizzard's own filters, one click each,
--  and the lists that open beside the window. Text alone, no background and
--  no border, the accent line under an active one (owner 2026-12-13).
-------------------------------------------------------------------------------
local chips = {}
local profitOpen, unlearnedOpen = false, false
local SetProfitOpen, SetUnlearnedOpen   -- the lists beside the window, below

-- Blizzard's own list filter, as a tab.
local function FilterChip(text, getName, setName)
    local get, set = C_TradeSkillUI[getName], C_TradeSkillUI[setName]
    if not (text and get and set) then return end
    return { text = text, get = get, set = set }
end

local function Auctionator()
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

-- The tab row takes CHIP_ROW of the list's height: the tabs, and the same
-- room over them (under the search box) as under them.
local CHIP_H, CHIP_ROW, CHIP_Y = 22, 33, 37
local CHIP_X = 13        -- the row's start: the first label stands over the category names
local CHIP_PAD = 4       -- either side of a label: the accent line runs that far past the text
local CHIP_GAP = 16      -- between two tabs where the row has the room,
local CHIP_GAP_MIN = 4   -- and at the least

-- Each tab is as wide as its label, from the list's left, the search row's
-- width at most. Labels too long for that (another font, another language)
-- close up first, then step the text down a size; past the smallest size the
-- row is shared by label length and a cut label shows whole in a tooltip.
local function LayoutChips()
    local n = #chips
    if n == 0 or not recipeList then return end
    local listW = recipeList:GetWidth()
    if not listW or listW <= 0 then listW = 274 end
    local room = floor(listW) - CHIP_X - 8
    local least = CHIP_GAP_MIN * (n - 1)
    local need, widths
    for size = 10, 8, -1 do
        need, widths = 0, {}
        for i, chip in ipairs(chips) do
            local label = GetFD(chip).label
            Font(label, size)
            widths[i] = TextWidth(label) + CHIP_PAD * 2
            need = need + widths[i]
        end
        if need + least <= room then break end
    end
    local gap = CHIP_GAP_MIN
    if need + least <= room then
        if n > 1 then gap = min(CHIP_GAP, floor((room - need) / (n - 1))) end
    else
        local share = room - least
        for i = 1, n do widths[i] = max(1, floor(share * widths[i] / need)) end
    end
    for i, chip in ipairs(chips) do
        chip:SetWidth(widths[i])
        chip:ClearAllPoints()
        if i == 1 then
            chip:SetPoint("TOPLEFT", recipeList, "TOPLEFT", CHIP_X, -CHIP_Y)
        else
            chip:SetPoint("LEFT", chips[i - 1], "RIGHT", gap, 0)
        end
    end
end

local function ChipEnter(chip)
    local label = GetFD(chip).label
    if label:IsTruncated() then EllesmereUI.ShowWidgetTooltip(chip, label:GetText()) end
end

local function ChipLeave()
    EllesmereUI.HideWidgetTooltip()
end

-- On: the accent underline, as on the house tabs, and the label at full
-- white. Off: the label alone, muted.
local function PaintChips()
    local bar = WSkin.AccentBarShown()
    for _, chip in ipairs(chips) do
        local d = GetFD(chip)
        local on = d.def.get() and true or false
        d.underline:SetShown(on and bar)
        if on then d.label:SetTextColor(1, 1, 1) else d.label:SetTextColor(MUTED[1], MUTED[2], MUTED[3]) end
    end
end

local function ChipClick(chip)
    local def = GetFD(chip).def
    def.set(not def.get())
    PaintChips()
end

local function BuildChips(rl)
    if not (rl.SearchBox and rl.ScrollBox) then return end
    local defs = {}
    local function Add(def)
        if def then defs[#defs + 1] = def end
    end
    Add(FilterChip(_G.TRADESKILL_FILTER_HAS_SKILL_UP, "GetOnlyShowSkillUpRecipes", "SetOnlyShowSkillUpRecipes"))
    Add(FilterChip(_G.CRAFT_IS_MAKEABLE, "GetOnlyShowMakeableRecipes", "SetOnlyShowMakeableRecipes"))
    if Auctionator() then
        Add({
            text = EllesmereUI.L("Most profitable"),
            get = function() return profitOpen end,
            set = function(v) SetProfitOpen(v) end,
        })
    end
    if CanListUnlearned() then
        Add({
            text = EllesmereUI.L("Unlearned"),
            get = function() return unlearnedOpen end,
            set = function(v) SetUnlearnedOpen(v) end,
        })
    end
    for _, def in ipairs(defs) do
        local chip = CreateFrame("Button", nil, rl)
        chip:SetHeight(CHIP_H)
        local d = GetFD(chip)
        d.def = def
        local ul = chip:CreateTexture(nil, "OVERLAY")
        ul:SetPoint("BOTTOMLEFT", chip, "BOTTOMLEFT", 0, 0)
        ul:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT", 0, 0)
        ul:SetHeight(2)
        ul:SetColorTexture(WSkin.AccentBarColor())
        WSkin.RegisterAccentUnderline(ul)
        d.underline = ul
        local label = chip:CreateFontString(nil, "OVERLAY")
        Font(label, 10)
        label:SetPoint("LEFT", chip, "LEFT", CHIP_PAD - 1, 0)
        label:SetPoint("RIGHT", chip, "RIGHT", 1 - CHIP_PAD, 0)
        label:SetWordWrap(false)
        label:SetText(def.text)
        d.label = label
        chip:SetScript("OnClick", ChipClick)
        chip:SetScript("OnEnter", ChipEnter)
        chip:SetScript("OnLeave", ChipLeave)
        chips[#chips + 1] = chip
    end
    if #chips == 0 then return end
    LayoutChips()
    WSkin.OnLooksChanged(PaintChips)
    -- Room for the tabs: the list starts one tab row lower (all points kept).
    local box = rl.ScrollBox
    local pts = {}
    for i = 1, box:GetNumPoints() do
        local p, rel, rp, x, y = box:GetPoint(i)
        if not p then return end
        if p == "TOPLEFT" or p == "TOP" or p == "TOPRIGHT" then y = (y or 0) - CHIP_ROW end
        pts[i] = { p, rel, rp, x or 0, y or 0 }
    end
    box:ClearAllPoints()
    for i = 1, #pts do
        local t = pts[i]
        box:SetPoint(t[1], t[2], t[3], t[4], t[5])
    end
    PaintChips()
end

-------------------------------------------------------------------------------
--  Recipe panel: skill-up chance and profit, under the reagents
-------------------------------------------------------------------------------
local panel
local BAR_H = 8
local SEG = {
    { 1.00, 0.50, 0.25 },   -- orange
    { 1.00, 0.82, 0.00 },   -- yellow
    { 0.25, 0.75, 0.25 },   -- green
    { 0.50, 0.50, 0.50 },   -- grey
}
local PANEL_H = 96
local PANEL_PAD = 10  -- above and below what the panel holds
local ROW_GAP = 15    -- profit rows, heading included
local PROFIT_ROWS = 4
local STRIP_H = 24
local PANEL_GAP = 12  -- least room kept under what the recipe shows
-- The panel's bottom edge above the form's: well clear of the checkboxes at
-- the form's bottom (Track Recipe on WoW Forever, best quality on retail).
local PANEL_Y = 52

local function EnsurePanel(form)
    if panel then return panel end
    panel = CreateFrame("Frame", nil, form)
    panel:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 28, PANEL_Y)
    panel:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -28, PANEL_Y)
    panel:SetHeight(PANEL_H)
    Box(panel)

    local skill = CreateFrame("Frame", nil, panel)
    panel.skill = skill
    local head = skill:CreateFontString(nil, "OVERLAY")
    Font(head, 10, MUTED[1], MUTED[2], MUTED[3])
    head:SetPoint("TOPLEFT", skill, "TOPLEFT", 0, 0)
    head:SetText(EllesmereUI.L("SKILL UP"))
    local you = skill:CreateFontString(nil, "OVERLAY")
    Font(you, 11, 1, 1, 1)
    you:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -8)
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

    local profit = CreateFrame("Frame", nil, panel)
    panel.profit = profit
    local ph = profit:CreateFontString(nil, "OVERLAY")
    Font(ph, 10, MUTED[1], MUTED[2], MUTED[3])
    ph:SetPoint("TOPLEFT", profit, "TOPLEFT", 0, 0)
    ph:SetText(EllesmereUI.L("PROFIT"))
    profit.rows = {}
    for i = 1, PROFIT_ROWS do
        local l = profit:CreateFontString(nil, "OVERLAY")
        local v = profit:CreateFontString(nil, "OVERLAY")
        Font(l, 11, MUTED[1], MUTED[2], MUTED[3])
        Font(v, 11, 1, 1, 1)
        l:SetPoint("TOPLEFT", profit, "TOPLEFT", 0, -2 - i * ROW_GAP)
        v:SetPoint("TOPRIGHT", profit, "TOPRIGHT", 0, -2 - i * ROW_GAP)
        v:SetJustifyH("RIGHT")
        profit.rows[i] = { l = l, v = v }
    end
    profit.rows[1].l:SetText(EllesmereUI.L("Materials"))
    profit.rows[2].l:SetText(EllesmereUI.L("Sells for"))
    profit.rows[3].l:SetText(EllesmereUI.L("AH cut"))
    profit.rows[4].l:SetText(EllesmereUI.L("Profit"))
    Font(profit.rows[4].l, 11, 1, 1, 1)

    local divider = panel:CreateTexture(nil, "BORDER")
    local T = WSkin.Theme
    divider:SetColorTexture(T.brdR, T.brdG, T.brdB, T.brdA)
    divider:SetWidth(1)
    panel.divider = divider
    return panel
end

local function SkillText(s, pct, yellow, grey, skill)
    local green = floor((yellow + grey) / 2)
    s.you:SetText(EllesmereUI.Lf("You: %d", skill))
    s.chance:SetText(EllesmereUI.Lf("%d%% chance", pct))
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

-- Auctionator's price API, when it is loaded: copper or nil. A reagent costs
-- the cheaper of its vendor and auction prices (as Auctionator's own To Craft
-- counts it); what the recipe makes sells at the auction price.
local function Ask(fn, itemID)
    if not fn then return end
    local ok, v = pcall(fn, "EllesmereUI", itemID)
    if ok and type(v) == "number" and v > 0 then return v end
end

local function Price(itemID, reagent)
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    if not (api and itemID) then return end
    local ah = Ask(api.GetAuctionPriceByItemID, itemID)
    if not reagent then return ah end
    local vendor = Ask(api.GetVendorPriceByItemID, itemID)
    if ah and vendor then return min(ah, vendor) end
    return ah or vendor
end

-- trim, for where the whole amount has no room: 1 rounds an amount of a gold
-- or more to the silver, 2 also rounds one of a hundred gold or more to the gold.
local function Money(copper, trim)
    local v = abs(copper)
    if trim and trim > 0 and v >= 10000 then
        local unit = (trim > 1 and v >= 1000000) and 10000 or 100
        v = floor(v / unit + 0.5) * unit
    end
    local s = GetMoneyString(v, true)
    return copper < 0 and ("-" .. s) or s
end

-- Materials, sale, cut, profit; nil when a price is missing.
local function Profit(recipeInfo)
    if not (recipeInfo and recipeInfo.recipeID and _G.Auctionator) then return end
    local s = Schematic(recipeInfo.recipeID)
    local sale = s and Price(s.item)
    if not sale then return end
    sale = sale * s.count
    local mats = 0
    for i = 1, #s do
        local p = s[i][1] and Price(s[i][1], true)
        if not p then return end
        mats = mats + p * s[i][2]
    end
    local cut = floor(sale * 0.05 + 0.5)
    return mats, sale, cut, sale - cut - mats
end

-- The four amounts at a trim; the widest of them.
local function FillMoney(rows, mats, sale, cut, net, trim)
    rows[1].v:SetText(Money(mats, trim))
    rows[2].v:SetText(Money(sale, trim))
    rows[3].v:SetText(Money(-cut, trim))
    rows[4].v:SetText(Money(net, trim))
    local wide = 0
    for i = 1, PROFIT_ROWS do wide = max(wide, TextWidth(rows[i].v)) end
    return wide
end

-- Where there is no room for the panel: the two numbers that matter, on one line.
local strip
local function EnsureStrip(form)
    if strip then return strip end
    strip = CreateFrame("Frame", nil, form)
    strip:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 28, PANEL_Y)
    strip:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -28, PANEL_Y)
    strip:SetHeight(STRIP_H)
    Box(strip)
    local sh = strip:CreateFontString(nil, "OVERLAY")
    Font(sh, 10, MUTED[1], MUTED[2], MUTED[3])
    sh:SetPoint("LEFT", strip, "LEFT", 12, 0)
    sh:SetText(EllesmereUI.L("SKILL UP"))
    local sv = strip:CreateFontString(nil, "OVERLAY")
    Font(sv, 11)
    sv:SetPoint("LEFT", sh, "RIGHT", 6, 0)
    local pv = strip:CreateFontString(nil, "OVERLAY")
    Font(pv, 11)
    pv:SetPoint("RIGHT", strip, "RIGHT", -12, 0)
    local ph = strip:CreateFontString(nil, "OVERLAY")
    Font(ph, 10, MUTED[1], MUTED[2], MUTED[3])
    ph:SetPoint("RIGHT", pv, "LEFT", -6, 0)
    ph:SetText(EllesmereUI.L("PROFIT"))
    strip.skillHead, strip.skill, strip.profitHead, strip.profit = sh, sv, ph, pv
    strip:Hide()
    return strip
end

-- The lowest thing the recipe shows over the panel's place, and that place's
-- bottom edge, in the form's units: Blizzard's reagent slots (up to four
-- rows), and what another addon has put in the form (Auctionator's cost
-- lines under them). What sits wholly under the panel's place is not in its
-- way, and neither is a frame too tall to be a block of text.
local function ContentBottom(form)
    local es, base = form:GetEffectiveScale(), form:GetBottom()
    if not (es and es > 0 and base) then return end
    local edge = base + PANEL_Y
    local low
    local function Take(frame, tallest)
        if frame == panel or frame == strip or frame:IsForbidden() or not frame:IsShown() then return end
        local b, t = frame:GetBottom(), frame:GetTop()
        if not (b and t) then return end
        local scale = (frame.GetEffectiveScale and frame:GetEffectiveScale() or es) / es
        b, t = b * scale, t * scale
        if t <= edge or (tallest and t - b > tallest) then return end
        if not low or b < low then low = b end
    end
    if form.reagentSlotPool and form.reagentSlotPool.EnumerateActive then
        for slot in form.reagentSlotPool:EnumerateActive() do Take(slot) end
    end
    -- Retail's crafting details (the quality bar) drop to the foot of the
    -- minimized window, and its best-quality checkbox sits under the reagents.
    if form.Details then Take(form.Details) end
    if form.AllocateBestQualityCheckbox then Take(form.AllocateBestQualityCheckbox) end
    if WSkin.IsForeignFrame then
        local kids = { form:GetChildren() }
        for i = 1, #kids do
            if WSkin.IsForeignFrame(kids[i], form) then Take(kids[i], 120) end
        end
    end
    return low, edge
end

-- The panel where the recipe leaves it room, the strip where it leaves less,
-- neither where it leaves none: nothing of ours covers the recipe's own
-- content or another addon's.
local fitForm, fitWanted
local function Fit()
    if not (panel and strip) then return end
    panel:Hide()
    strip:Hide()
    if not (fitForm and fitWanted) then return end
    local low, edge = ContentBottom(fitForm)
    local room = low and (low - PANEL_GAP - edge) or PANEL_H
    if room >= PANEL_H then
        panel:Show()
    elseif room >= STRIP_H then
        strip:Show()
    end
end
-- Again a frame later: other addons place their own lines after the recipe shows.
local fitSoon = WSkin.Debounce(Fit)

local function ShowPanel(form, recipeInfo)
    local p, st = EnsurePanel(form), EnsureStrip(form)
    fitForm, fitWanted = form, false
    p:Hide()
    st:Hide()
    if not Professions.InLocalCraftingMode() then return end
    local pct, yellow, grey, skill = Chance(recipeInfo)
    local mats, sale, cut, net = Profit(recipeInfo)
    if not pct and not mats then return end
    local w = p:GetWidth()
    if not w or w <= 0 then return end
    local inner = w - 24
    local both = (pct and mats) and true or false
    p.skill:ClearAllPoints()
    p.profit:ClearAllPoints()
    p.skill:SetShown(pct and true or false)
    p.profit:SetShown(mats and true or false)
    p.divider:SetShown(both)
    st.skillHead:SetShown(pct and true or false)
    st.skill:SetShown(pct and true or false)
    st.profitHead:SetShown(mats and true or false)
    st.profit:SetShown(mats and true or false)

    -- What each half needs: the skill-up line its two texts, the money column
    -- its widest label and amount. Amounts that do not fit beside the
    -- skill-up half lose their copper, then their silver, before anything
    -- overlaps. The room left over is shared, a little under half to skill-up.
    local room = both and (inner - 24) or inner
    local needSkill, needMoney = 0, 0
    if pct then
        local c = SkillText(p.skill, pct, yellow, grey, skill)
        needSkill = TextWidth(p.skill.you) + 10 + TextWidth(p.skill.chance)
        st.skill:SetText(p.skill.chance:GetText())
        st.skill:SetTextColor(c[1], c[2], c[3], 1)
    end
    if mats then
        local rows = p.profit.rows
        local labels = 0
        for i = 1, PROFIT_ROWS do labels = max(labels, TextWidth(rows[i].l)) end
        for trim = 0, 2 do
            needMoney = labels + 12 + FillMoney(rows, mats, sale, cut, net, trim)
            if needSkill + needMoney <= room then break end
        end
        local r, g, b = 0.25, 0.75, 0.25
        if net < 0 then r, g, b = 1, 0.35, 0.35 end
        rows[4].v:SetTextColor(r, g, b)
        st.profit:SetText(Money(net, 1))
        st.profit:SetTextColor(r, g, b)
    end
    local split = inner
    if both then
        local spare = room - needSkill - needMoney
        if spare >= 0 then
            split = needSkill + floor(spare * 0.46)
        else
            split = floor(room * needSkill / (needSkill + needMoney))
        end
    end

    if pct then
        p.skill:SetPoint("TOPLEFT", p, "TOPLEFT", 12, -PANEL_PAD)
        p.skill:SetSize(split, PANEL_H - PANEL_PAD * 2)
        DrawSkill(p.skill, split, yellow, grey, skill)
    end
    if mats then
        local left = pct and (12 + split + 24) or 12
        p.profit:SetPoint("TOPLEFT", p, "TOPLEFT", left, -PANEL_PAD)
        p.profit:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, PANEL_PAD)
        if pct then
            p.divider:ClearAllPoints()
            p.divider:SetPoint("TOP", p, "TOPLEFT", 12 + split + 12, -PANEL_PAD)
            p.divider:SetPoint("BOTTOM", p, "BOTTOMLEFT", 12 + split + 12, PANEL_PAD)
        end
    end
    fitWanted = true
    Fit()
    fitSoon()
end

-------------------------------------------------------------------------------
--  Dock: other addons' panels, stacked beside the window
-------------------------------------------------------------------------------
local dock, dockPanels = nil, {}
local DOCK_W = 240
local SIDE_ROW_H = 20
-- The unlearned list at its smallest: three rows under the top bar.
local UNLEARNED_MIN_H = SIDE_TOP + 6 + 3 * SIDE_ROW_H + 8

-- The lists this feature opens beside the window stand over the dock, the
-- profit list first. They belong to the crafting page, so they leave with it
-- (WoW Forever's overview page, retail's other tabs).
local profitList, unlearnedList
local function LayoutDock(f)
    local x = 6 + (GetFD(f).sideWidth or 0)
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
            local h = max(UNLEARNED_MIN_H, min(want, (f:GetHeight() or 0) - top))
            unlearnedList:SetHeight(h)
            top = top + h + 8
        end
    end
    if not dock then return end
    dock:ClearAllPoints()
    dock:SetPoint("TOPLEFT", f, "TOPRIGHT", x, -top)
    local y = 0
    for _, key in ipairs(dockOrder) do
        local pf = dockPanels[key]
        if pf then
            pf:ClearAllPoints()
            pf:SetPoint("TOPLEFT", dock, "TOPLEFT", 0, -y)
            y = y + pf:GetHeight() + 8
        end
    end
    dock:SetSize(DOCK_W, max(1, y))
end

local function MakeDockPanel(f, key)
    local spec = dockSpecs[key]
    if not spec or dockPanels[key] then return end
    if not dock then
        dock = CreateFrame("Frame", nil, f)
    end
    local h = min(400, max(40, tonumber(spec.height) or 120))
    local pf = CreateFrame("Frame", nil, dock)
    pf:SetSize(DOCK_W, SIDE_TOP + 10 + h + 10)
    SideWindow(pf, spec.title)
    local content = CreateFrame("Frame", nil, pf)
    content:SetPoint("TOPLEFT", pf, "TOPLEFT", 12, -(SIDE_TOP + 10))
    content:SetSize(DOCK_W - 24, h)
    GetFD(pf).content = content
    dockPanels[key] = pf
    -- An addon's error goes to the error handler, never into this window's code.
    xpcall(function() return spec.OnCreate(content) end, CallErrorHandler)
    LayoutDock(f)
end

local function DockRecipe(recipeInfo)
    for _, key in ipairs(dockOrder) do
        local spec, pf = dockSpecs[key], dockPanels[key]
        if pf and type(spec.OnRecipe) == "function" then
            local content = GetFD(pf).content
            xpcall(function() return spec.OnRecipe(content, recipeInfo) end, CallErrorHandler)
        end
    end
end

-------------------------------------------------------------------------------
--  Most profitable: the ten best crafts among the recipes the list shows
--  (Blizzard's filters and search apply), from Auctionator prices. A click
--  selects the recipe in Blizzard's list.
-------------------------------------------------------------------------------
local PROFIT_TOP = 10
local PROFIT_ROW_H = SIDE_ROW_H
local profitRows = {}

local function TopProfits()
    local box = recipeList and recipeList.ScrollBox
    local dp = box and box:GetDataProvider()
    if not dp then return {} end
    local seen, out = {}, {}
    dp:ForEach(function(node)
        local data = node:GetData()
        local info = data and data.recipeInfo
        if info and info.learned and not info.favoritesInstance and not seen[info.recipeID] then
            seen[info.recipeID] = true
            local _, _, _, net = Profit(info)
            if net then out[#out + 1] = { info = info, net = net } end
        end
    end, false)
    table.sort(out, function(a, b) return a.net > b.net end)
    for i = #out, PROFIT_TOP + 1, -1 do out[i] = nil end
    return out
end

local function PickProfitRow(row)
    local info = GetFD(row).info
    if not (info and recipeList) then return end
    RevealRecipe(info.recipeID)
    recipeList:SelectRecipe(info, true)
end

local function FillProfitList()
    if not (profitList and profitList:IsShown()) then return end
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
            if q and q ~= 1 then r, g, b = C_Item.GetItemQualityColor(q) end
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
    LayoutDock(f)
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
--    * The dot is the color the recipe would have at the character's skill.
--      The tooltip is the recipe's own, with its skill-up levels. A modified
--      click links the recipe, as in Blizzard's list.
-------------------------------------------------------------------------------
local refillUnlearnedSoon   -- set below

-- The difficulty a recipe would have at a skill, as a key of DIFF.
local function WouldBe(yellow, grey, skill)
    if skill < yellow then return 0 end
    if skill >= grey then return 3 end
    return skill < floor((yellow + grey) / 2) and 1 or 2
end

-- Whether a recipe makes an item the game has no data for. The data names
-- the candidates as of its build; the game has the last word, asked once for
-- each, so a recipe whose item has arrived since joins the list.
local missingAsked = {}
local function ItemMissing(info)
    if not NoItemInData(info.skillLineAbilityID) then return false end
    local s = Schematic(info.recipeID)
    local itemID = s and s.item
    if not itemID then return true end
    if C_Item.GetItemQualityByID(itemID) then return false end
    if not missingAsked[itemID] and Item and Item.CreateFromItemID then
        missingAsked[itemID] = true
        -- Called only if the item's data does arrive.
        Item:CreateFromItemID(itemID):ContinueOnItemLoad(function() refillUnlearnedSoon() end)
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
    local skill = CurrentSkill()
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
                local e = { info = info, diff = info.relativeDifficulty }
                -- Its levels, where the data has them (grey may equal yellow:
                -- a recipe that turns grey straight from orange).
                local yellow, grey = SkillUps(info.skillLineAbilityID)
                if grey then
                    e.yellow, e.grey = yellow, grey
                    if skill then e.diff = WouldBe(yellow, grey, skill) end
                end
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
    return ("|cff%02x%02x%02x%d|r"):format(floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5), level)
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
        d.dot = row:CreateTexture(nil, "OVERLAY")
        d.dot:SetSize(6, 6)
        d.dot:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        d.name = row:CreateFontString(nil, "OVERLAY")
        Font(d.name, 11)
        d.name:SetPoint("LEFT", d.icon, "RIGHT", 5, 0)
        d.name:SetPoint("RIGHT", d.dot, "LEFT", -6, 0)
        d.name:SetJustifyH("LEFT")
        d.name:SetWordWrap(false)
        row:SetScript("OnEnter", UnlearnedEnter)
        row:SetScript("OnLeave", UnlearnedLeave)
        row:SetScript("OnClick", UnlearnedClick)
    end
    d.entry = e
    local info = e.info
    d.icon:SetTexture(info.icon)
    d.name:SetText(info.name)
    local r, g, b = 1, 1, 1
    local q = RecipeQuality(info.recipeID)
    if q and q ~= 1 then r, g, b = C_Item.GetItemQualityColor(q) end
    d.name:SetTextColor(r, g, b)
    local c = DIFF[e.diff]
    if c then d.dot:SetColorTexture(c[1], c[2], c[3], 1) end
    d.dot:SetShown(c ~= nil)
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
    if not (win and win:IsShown()) then return end
    -- Between two professions the game has neither's recipes: the list waits
    -- for the update that follows, as Blizzard's does.
    if C_TradeSkillUI.IsDataSourceChanging and C_TradeSkillUI.IsDataSourceChanging() then return end
    local d = GetFD(win)
    local rows, n = UnlearnedRecipes()
    d.title:SetText(n > 0 and EllesmereUI.Lf("Unlearned (%d)", n) or EllesmereUI.L("Unlearned"))
    d.empty:SetShown(n == 0)
    d.want = SIDE_TOP + 6 + #rows * SIDE_ROW_H + 8
    -- The window's height first: the list lays out in it.
    local f = _G.ProfessionsFrame
    if f then LayoutDock(f) end
    -- Another profession, or another order, starts at the top; the same keeps its place.
    local prof = Professions.GetProfessionInfo()
    local line, mode = prof and prof.professionID, SortMode()
    local same = line == d.line and mode == d.mode
    d.line, d.mode = line, mode
    d.box:SetDataProvider(CreateDataProvider(rows),
        same and ScrollBoxConstants.RetainScrollPosition or ScrollBoxConstants.DiscardScrollPosition)
end
refillUnlearnedSoon = WSkin.Debounce(FillUnlearnedList)

SetUnlearnedOpen = function(open)
    local f = _G.ProfessionsFrame
    if not f then return end
    unlearnedOpen = open and true or false
    EnsureUnlearnedList(f):SetShown(unlearnedOpen)
    LayoutDock(f)
    FillUnlearnedList()
end

-------------------------------------------------------------------------------
--  Install: once Blizzard_Professions is in
-------------------------------------------------------------------------------
local installed

local function OnListChanged()
    skillNow = nil
    PaintChips()
    repaintSoon()
    if profitOpen then refillSoon() end
    if unlearnedOpen then refillUnlearnedSoon() end
end

local function Setup()
    local f = _G.ProfessionsFrame
    if installed or not f or f:IsForbidden() then return end
    installed = true
    local cp = f.CraftingPage

    local layout
    if f.rightProfessionTabs and f.ProfessionsOverviewTab then
        layout = function() LayoutForever(f) end
        hooksecurefunc(f, "RightTabSelected", ForeverSelected)
    else
        layout = function() LayoutRetail(f) end
        hooksecurefunc(f, "Refresh", layout)
    end
    local relayout = function()
        layout()
        LayoutDock(f)
        if profitOpen then refillSoon() end
        if unlearnedOpen then refillUnlearnedSoon() end
    end
    layout()
    f:HookScript("OnShow", function()
        skillNow = nil
        relayout()
        LayoutChips()   -- the font or the list's width may have changed since
        events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
        events:RegisterEvent("SKILL_LINES_CHANGED")
    end)
    f:HookScript("OnHide", function()
        events:UnregisterEvent("TRADE_SKILL_LIST_UPDATE")
        events:UnregisterEvent("SKILL_LINES_CHANGED")
    end)
    -- Blizzard refills names and icons on every refresh (opening, learning).
    if f.RefreshRightTabs then hooksecurefunc(f, "RefreshRightTabs", relayout) end
    if f.SetMaximized then hooksecurefunc(f, "SetMaximized", relayout) end
    if f.SetMinimized then hooksecurefunc(f, "SetMinimized", relayout) end

    local rl = cp and cp.RecipeList
    recipeList = rl
    if rl and rl.ScrollBox and ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
        listBox = rl.ScrollBox
        ScrollUtil.AddInitializedFrameCallback(listBox, OnRowInit, nil, true)
        BuildChips(rl)
        -- Told of each rebuilt list before the scroll box lays it out.
        local reassigned = ScrollBoxListMixin and ScrollBoxListMixin.Event
            and ScrollBoxListMixin.Event.OnDataProviderReassigned
        if reassigned and listBox.RegisterCallback and listBox.GetDataProvider then
            lastList = listBox:GetDataProvider()
            lastSearch = rl.SearchBox and rl.SearchBox:HasText() or false
            pctColumn = ListHasChance(lastList)
            listBox:RegisterCallback(reassigned, OnListReassigned, events)
        end
    end

    local form = cp and cp.SchematicForm
    if form and form.Init then
        hooksecurefunc(form, "Init", function(self, recipeInfo)
            ShowPanel(self, recipeInfo)
            DockRecipe(recipeInfo)
        end)
    end

    -- The options page's Unlearned Sort: the open list takes the new order at once.
    EllesmereUI._refreshProfessionUnlearned = function()
        if unlearnedOpen then refillUnlearnedSoon() end
    end

    BuildDockPanel = function(key) MakeDockPanel(f, key) end
    for _, key in ipairs(dockOrder) do MakeDockPanel(f, key) end
end

local function Install()
    if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then
        Setup()
    else
        events:RegisterEvent("ADDON_LOADED")
    end
end

events:SetScript("OnEvent", function(self, event, arg1)
    if event == "TRADE_SKILL_LIST_UPDATE" or event == "SKILL_LINES_CHANGED" then
        OnListChanged()
    elseif arg1 == ADDON_NAME then
        if not (Enabled() and not EllesmereUI.PadGamepadUI()) then
            self:UnregisterEvent("ADDON_LOADED")
            return
        end
        Install()
        if installed then self:UnregisterEvent("ADDON_LOADED") end
    elseif arg1 == "Blizzard_Professions" then
        self:UnregisterEvent("ADDON_LOADED")
        Setup()
    end
end)
events:RegisterEvent("ADDON_LOADED")
