if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Profession Tabs (EllesmereUIDB.professionTabs, card "professions"), both
-- clients: an icon on each recipe, recipe names in the crafted item's quality
-- color, and the selected recipe's skill-up chance with its color breakpoints.
-- Profession tabs: WoW Forever's crafting window has Blizzard's own side tabs
-- and keeps them as they are. Retail has none, so it gets the same Blizzard
-- side tabs (LargeSideTabButtonTemplate), opening the profession through
-- C_TradeSkillUI.OpenTradeSkill, out of combat.
-- Read once at load (the toggle reloads): nothing installs while it is off.
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local WSkin = ns.WSkin
if not (WSkin and WSkin.SetIconCrop and WSkin.Debounce) then return end

local floor, max = math.floor, math.max
local _, GetFD = EllesmereUI.NewFrameData()
local events = CreateFrame("Frame")

local ROW_ICON = 14

local function Enabled()
    return EllesmereUIDB and EllesmereUIDB.professionTabs == true
end

-------------------------------------------------------------------------------
--  Retail side tabs, placed as WoW Forever places its own: down the right edge
-------------------------------------------------------------------------------
local sideTabs = {}

local function OpenProfession(tab, button, upInside)
    if button ~= "LeftButton" or not upInside then return end
    local id = GetFD(tab).skillLine
    if not id or InCombatLockdown() then return end
    local cur = C_TradeSkillUI.GetBaseProfessionInfo()
    if cur and cur.professionID == id then return end
    C_TradeSkillUI.OpenTradeSkill(id)
end

local function RefreshSideTabs(f)
    local inLocal = Professions.InLocalCraftingMode()
    local cur = C_TradeSkillUI.GetBaseProfessionInfo()
    local curID = cur and cur.professionID
    local n = 0
    -- GetProfessions leaves nil holes (no archaeology, no second profession).
    -- Archaeology (the third) opens its own window, not this one: no tab.
    local profs = { GetProfessions() }
    for i = 1, 7 do
        local name, texture, offset, skillLine
        if inLocal and profs[i] and i ~= 3 then
            local _
            name, texture, _, _, _, offset, skillLine = GetProfessionInfo(profs[i])
        end
        local item = offset and C_SpellBook.GetSpellBookItemInfo(offset + 1, Enum.SpellBookSpellBank.Player)
        local spellID = item and item.spellID
        if skillLine and spellID and C_TradeSkillUI.CanTradeSkillShowCraftingUI(spellID) then
            n = n + 1
            local tab = sideTabs[n]
            if not tab then
                tab = CreateFrame("Frame", nil, f, "LargeSideTabButtonTemplate")
                tab:SetCustomOnMouseUpHandler(OpenProfession)
                tab:SetFillToInterior(true)
                if n == 1 then
                    tab:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -60)
                else
                    tab:SetPoint("TOPLEFT", sideTabs[n - 1], "BOTTOMLEFT", 0, -2)
                end
                sideTabs[n] = tab
            end
            GetFD(tab).skillLine = skillLine
            tab.Icon:SetTexture(texture)
            tab.tooltipText = name
            tab:SetChecked(skillLine == curID)
            tab:Show()
        end
    end
    for i = n + 1, #sideTabs do sideTabs[i]:Hide() end
end

-------------------------------------------------------------------------------
--  Recipe list: icon and quality-colored name
-------------------------------------------------------------------------------
local qualityCache = {}   -- recipeID -> quality, or false for no item output
local listBox
local repaintSoon

local function RecipeQuality(recipeID)
    local q = qualityCache[recipeID]
    if q ~= nil then return q or nil end
    local out = C_TradeSkillUI.GetRecipeOutputItemData(recipeID)
    local itemID = out and out.itemID
    if not itemID then
        qualityCache[recipeID] = false
        return nil
    end
    q = C_Item.GetItemQualityByID(itemID)
    if q then
        qualityCache[recipeID] = q
        return q
    end
    -- Not cached yet: repaint the list once the item arrives.
    if Item and Item.CreateFromItemID then
        Item:CreateFromItemID(itemID):ContinueOnItemLoad(repaintSoon)
    end
    return nil
end

local function PaintLabel(btn)
    local d = GetFD(btn)
    local c = d.color
    if not c or d.hover then return end
    btn.Label:SetVertexColor(c.r, c.g, c.b)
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
        -- Blizzard repaints the label on Init, hover and leave: keep the quality color.
        hooksecurefunc(btn, "SetLabelFontColors", function(self, color)
            GetFD(self).hover = (color == HIGHLIGHT_FONT_COLOR)
            PaintLabel(self)
        end)
    end
    local shown = Professions.GetHighestLearnedRecipe(recipeInfo) or recipeInfo
    d.icon:SetTexture(shown.icon or recipeInfo.icon)
    -- Init sized the label without the icon: the same room, less the icon.
    local right = btn.LockedIcon:IsShown() and btn.LockedIcon:GetWidth() or 0
    local room = btn:GetWidth() - (right + 10 + btn.SkillUps:GetWidth() + ROW_ICON + 6)
    btn.Label:SetWidth(btn:GetWidth())
    btn.Label:SetWidth(max(1, math.min(room, btn.Label:GetStringWidth())))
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

local function OnRowInit(_, btn, node)
    local data = node and node.GetData and node:GetData()
    if data and data.recipeInfo then DecorateRow(btn, data.recipeInfo) end
end

repaintSoon = WSkin.Debounce(function()
    if not (listBox and listBox:IsVisible()) then return end
    listBox:ForEachFrame(function(btn, node) OnRowInit(nil, btn, node) end)
end)

-------------------------------------------------------------------------------
--  Skill-up chance and breakpoints (orange -> yellow -> green -> grey). The
--  breakpoints are game data (SkillLineAbility), not in the API: the data file
--  (EUI_BlizzardSkin_ProfessionTabsData<client>.lua) holds them per
--  skillLineAbilityID. Green starts halfway from yellow to grey; past yellow
--  the chance falls in a straight line to 0 at grey.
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

local strip
local BAR_H = 8
local SEG = {
    { 1.00, 0.50, 0.25 },   -- orange
    { 1.00, 1.00, 0.00 },   -- yellow
    { 0.25, 0.75, 0.25 },   -- green
    { 0.50, 0.50, 0.50 },   -- grey
}

local function EnsureStrip(form)
    if strip then return strip end
    strip = CreateFrame("Frame", nil, form)
    -- Just above Track Recipe: under the reagents and clear of the text other
    -- addons (Auctionator's craft cost and profit) put lower in the form.
    strip:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 28, 60)
    strip:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", -28, 60)
    strip:SetHeight(32)
    local you = strip:CreateFontString(nil, "OVERLAY")
    you:SetFont(WSkin.Theme.fontPath, 10, WSkin.Theme.fontFlag or "")
    you:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, 0)
    you:SetTextColor(1, 1, 1, 0.7)
    strip.you = you
    local chance = strip:CreateFontString(nil, "OVERLAY")
    chance:SetFont(WSkin.Theme.fontPath, 10, WSkin.Theme.fontFlag or "")
    chance:SetPoint("TOPRIGHT", strip, "TOPRIGHT", 0, 0)
    strip.chance = chance
    local bar = CreateFrame("Frame", nil, strip)
    bar:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, -13)
    bar:SetPoint("TOPRIGHT", strip, "TOPRIGHT", 0, -13)
    bar:SetHeight(BAR_H)
    strip.bar = bar
    strip.segs, strip.marks = {}, {}
    for i = 1, 4 do
        local s = bar:CreateTexture(nil, "ARTWORK")
        s:SetColorTexture(SEG[i][1], SEG[i][2], SEG[i][3], 0.85)
        strip.segs[i] = s
        if i > 1 then
            local m = strip:CreateFontString(nil, "OVERLAY")
            m:SetFont(WSkin.Theme.fontPath, 9, WSkin.Theme.fontFlag or "")
            m:SetTextColor(1, 1, 1, 0.6)
            strip.marks[i] = m
        end
    end
    local cur = bar:CreateTexture(nil, "OVERLAY")
    cur:SetColorTexture(1, 1, 1, 1)
    cur:SetSize(2, BAR_H + 4)
    strip.cur = cur
    return strip
end

local function ShowSkillUp(form, recipeInfo)
    local s = EnsureStrip(form)
    s:Hide()
    if not (recipeInfo and recipeInfo.learned) then return end
    -- Quality and crafting-stat recipes (Dragonflight on) skill up another way.
    if recipeInfo.supportsQualities or recipeInfo.supportsCraftingStats then return end
    if not Professions.InLocalCraftingMode() then return end
    local yellow, grey = SkillUps(recipeInfo.skillLineAbilityID)
    if not grey or grey <= yellow then return end
    local info = Professions.GetProfessionInfo()
    local skill = info and info.skillLevel
    if not skill or skill <= 0 then return end
    skill = skill + (info.skillModifier or 0)
    local green = floor((yellow + grey) / 2)
    local pct
    if skill >= grey then
        pct = 0
    elseif skill < yellow then
        pct = 100
    else
        pct = floor((grey - skill) / (grey - yellow) * 100 + 0.5)
    end
    local w = s.bar:GetWidth()
    if not w or w <= 0 then return end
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
            m:SetPoint("TOP", s.bar, "TOPLEFT", x0, -(BAR_H + 2))
            m:SetText(edges[i])
        end
    end
    local cx = X(math.min(math.max(skill, lo), hi))
    s.cur:ClearAllPoints()
    s.cur:SetPoint("CENTER", s.bar, "LEFT", cx, 0)
    s.you:SetText(EllesmereUI.Lf("You: %d", skill))
    s.chance:SetText(EllesmereUI.Lf("%d%% chance of a skill point", pct))
    local c = pct >= 100 and SEG[1] or pct > 0 and (skill < green and SEG[2] or SEG[3]) or SEG[4]
    s.chance:SetTextColor(c[1], c[2], c[3], 1)
    s:Show()
end

-------------------------------------------------------------------------------
--  Install: once Blizzard_Professions is in
-------------------------------------------------------------------------------
local installed

local function Setup()
    local f = _G.ProfessionsFrame
    if installed or not f or f:IsForbidden() then return end
    installed = true
    local cp = f.CraftingPage

    -- WoW Forever has its own (rightProfessionTabs): left as they are.
    if not f.rightProfessionTabs then
        local refresh = function() RefreshSideTabs(f) end
        f:HookScript("OnShow", refresh)
        hooksecurefunc(f, "Refresh", refresh)
        if f.RefreshRightTabs then hooksecurefunc(f, "RefreshRightTabs", refresh) end
    end

    local rl = cp and cp.RecipeList
    if rl and rl.ScrollBox and ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
        listBox = rl.ScrollBox
        ScrollUtil.AddInitializedFrameCallback(listBox, OnRowInit, nil, true)
    end

    local form = cp and cp.SchematicForm
    if form and form.Init then
        hooksecurefunc(form, "Init", ShowSkillUp)
    end
end

local function Install()
    if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then
        Setup()
    else
        events:RegisterEvent("ADDON_LOADED")
    end
end

events:SetScript("OnEvent", function(self, event, arg1)
    if arg1 == ADDON_NAME then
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
