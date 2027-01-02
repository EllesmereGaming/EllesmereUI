if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/ResourceBars_Parts.lua
--  Click to Edit Anything: the elements, links and parts of Resource Bars
--  (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is
--  built at load; every function in it runs while the mode is on and reads
--  only.
--
--  Each Resource Bars bar is an Unlock Mode element; the links below give each
--  the settings row the UI Builder's close-up opens for it (Show Health Bar,
--  Show Power Bar, Show Class Resource, Height, Row Height, Icon Size). Three
--  movers are boxes around what may draw nothing (the Totem Bar's four slots,
--  the Other Bars' whole stack, Arcane Soul's proxy without its buff): their
--  links name the page alone, so the box is never offered, and what they draw
--  is offered instead (the totem buttons, each Other Bar, the Arcane Soul
--  icon). Registered here: WoW Forever's Mana Bar while Shapeshifted (drawn
--  beside the Power Bar, outside its rect), Blizzard's class resource frame
--  while Blizzard Class Resource Art holds it (the bar's own slot is at
--  alpha 0 then), and each Other Bar on screen.
--
--  Parts: the builder's pieces the game draws, named as the builder names
--  them: each bar (its Show toggle), the Health, Power and Class Resource
--  texts, the bottom separators, WoW Forever's Mana Bar while Shapeshifted
--  and its text, the Player Cast Bar's spell icon and texts, the totem
--  buttons, the Swing Timer rows' time, weapon label and spark, the Other
--  Bars' texts (drawn with the Player Cast Bar's Spell Text and Duration Text
--  settings, which they open) and Arcane Soul. Not offered: the totem
--  buttons' timers (the countdown text of Blizzard's own cooldown frames, not
--  a named region of ours).
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIResourceBars"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local ns = EllesmereUI._ModuleNS[FOLDER]
local rawget, select = rawget, select
local IsSecret = EllesmereUI.IsSecret
local Extent = CTE.TextExtent

local PAGE_BARS  = "Class, Power and Health Bars"
local PAGE_CAST  = "Cast Bar"
local PAGE_GCD   = "GCD Bar"
local PAGE_SWING = "Swing Timer"
local PAGE_TOTEM = "Totem Bar"

-------------------------------------------------------------------------------
--  Part builders
-------------------------------------------------------------------------------
local function Nav(page, section, highlight)
    return { module = FOLDER, page = page, section = section, highlight = highlight }
end

local function Field(name)
    return function(frame) return rawget(frame, name) end
end
local function Self(frame) return frame end
-- A text part's piece (span): the drawn text, not its font string's box.
local function TextSpan(region)
    if Extent and region:GetObjectType() == "FontString" then return Extent(region) end
    return region:GetRect()
end

-- A bar's bottom separator line (ns.ERB_Separators: a host frame of ours on
-- the bar, its horizontal line _erbH), only while it is drawn.
local function SepLine(frame)
    local host = rawget(frame, "_erbSep")
    return host and rawget(host, "_erbH")
end

-- Children and regions read into kept tables (no table per call).
local KIDS, REGS = {}, {}
local function Fill(t, ...)
    local n = select("#", ...)
    for i = 1, n do t[i] = (select(i, ...)) end
    for i = #t, n + 1, -1 do t[i] = nil end
    return n
end

-- The nth font string among the regions of f's children, children in
-- order (the Mana Bar's text frame).
local function NthChildText(f, nth)
    local nk = Fill(KIDS, f:GetChildren())
    local seen = 0
    for i = 1, nk do
        local c = KIDS[i]
        local nr = Fill(REGS, c:GetRegions())
        for j = 1, nr do
            local r = REGS[j]
            if r:GetObjectType() == "FontString" then
                seen = seen + 1
                if seen == nth then return r end
            end
        end
    end
    return nil
end

-- The nth child of f that carries the field (the Swing Timer's rows).
local function NthChildWith(f, field, nth)
    local nk = Fill(KIDS, f:GetChildren())
    local seen = 0
    for i = 1, nk do
        local c = KIDS[i]
        if rawget(c, field) ~= nil then
            seen = seen + 1
            if seen == nth then return c end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
--  Elements: the druid Mana Bar, Blizzard's class resource frame while the
--  art holds it, and each Other Bar on screen (each list reused; no
--  allocation per call)
-------------------------------------------------------------------------------
-- Blizzard's class resource frame by class (as EUI_ResourceBars_BlizzClassArt.lua).
local ART_FRAMES = {
    DEATHKNIGHT = "RuneFrame", DRUID = "DruidComboPointBarFrame", EVOKER = "EssencePlayerFrame",
    MAGE = "MageArcaneChargesFrame", MONK = "MonkHarmonyBarFrame", PALADIN = "PaladinPowerBarFrame",
    ROGUE = "RogueComboPointBarFrame", WARLOCK = "WarlockPowerFrame",
}
local artList = {}
local function ArtFrames()
    local f
    local held = rawget(_G, "_ERB_BlizzArtHeld")
    if held and held() == true then
        local _, cls = UnitClass("player")
        local name = cls and ART_FRAMES[cls]
        f = name and rawget(_G, name)
    end
    artList[1] = f
    return artList
end

local mirrorList = {}
local function MirrorFrames()
    local kinds = ns.MT_KINDS
    local n = 0
    if kinds then
        for i = 1, #kinds do
            local K = kinds[i]
            if K.up and K.frame then
                n = n + 1
                mirrorList[n] = K.frame
            end
        end
    end
    for i = #mirrorList, n + 1, -1 do mirrorList[i] = nil end
    return mirrorList
end
-- An Other Bar's record (ns.MT_KINDS entry) by its frame.
local function MirrorKind(frame)
    local kinds = ns.MT_KINDS
    if not kinds then return nil end
    for i = 1, #kinds do
        if kinds[i].frame == frame then return kinds[i] end
    end
    return nil
end
local function MirrorText(field)
    return function(frame)
        local K = MirrorKind(frame)
        return K and K[field]
    end
end

-- WoW Forever's Mana Bar while Shapeshifted: a child of the Power Bar drawn
-- beside it (outside its rect), while it shows.
local manaList = {}
local function ManaFrames()
    manaList[1] = ns.FDM_Host and ns.FDM_Host() or nil
    return manaList
end

local ELEMENTS = {
    { id = "rb.druidMana", label = "Power Bar", frames = ManaFrames,
      nav = Nav(PAGE_BARS, "POWER BAR", "Mana Bar while Shapeshifted") },
    { id = "rb.classArt", label = "Class Resource", frames = ArtFrames,
      nav = Nav(PAGE_BARS, "BAR DISPLAY", "Blizzard Class Resource Art") },
    { id = "rb.mirror", label = "Other Bars", frames = MirrorFrames,
      nav = function(ctx)
          local K = MirrorKind(ctx.frame)
          return FOLDER, PAGE_CAST, "OTHER BARS", K and K.name or nil, nil
      end },
}

-- The movers' links. A page alone for the three boxes that can draw nothing
-- (never offered; what they draw has parts of its own).
local function TotemSection()
    return (EllesmereUI.IS_FOREVER == true) and "ACTIVE TOTEM BAR" or "LAYOUT"
end
local LINKS = {
    { key = "ERB_Health", nav = Nav(PAGE_BARS, "HEALTH BAR", "Show Health Bar") },
    { key = "ERB_Power", nav = Nav(PAGE_BARS, "POWER BAR", "Show Power Bar") },
    { key = "ERB_ClassResource", nav = Nav(PAGE_BARS, "CLASS RESOURCE BAR", "Show Class Resource") },
    { key = "ERB_CastBar", nav = Nav(PAGE_CAST, "LAYOUT", "Height") },
    { key = "ERB_GCDBar", nav = Nav(PAGE_GCD, "LAYOUT", "Height") },
    { key = "ERB_SwingTimer", nav = Nav(PAGE_SWING, "LAYOUT", "Row Height") },
    { key = "ERB_CallTotemBar", nav = Nav(PAGE_TOTEM, "CALL TOTEM BAR", "Icon Size") },
    { key = "ERB_TotemBar", nav = { module = FOLDER, page = PAGE_TOTEM } },
    { key = "ERB_MirrorBars", nav = { module = FOLDER, page = PAGE_CAST } },
    { key = "EUI_ArcaneSoul", nav = { module = FOLDER, page = PAGE_BARS } },
}

-- The Arcane Soul / Hyperthermia proxy while its icon shows (an engine aura
-- button filling the proxy, three levels down: proxy > phase host >
-- container > button, the host hidden for the phases the gate does not
-- want; a shown answer the game keeps secret is not taken as shown).
local HOSTS = {}
local function SoulShown(frame)
    local nh = Fill(HOSTS, frame:GetChildren())
    for h = 1, nh do
        if HOSTS[h]:IsShown() then
            local nk = Fill(KIDS, HOSTS[h]:GetChildren())
            for i = 1, nk do
                local nr = Fill(REGS, KIDS[i]:GetChildren())
                for j = 1, nr do
                    local shown = REGS[j]:IsShown()
                    if not IsSecret(shown) and shown == true then return frame end
                end
            end
        end
    end
    return nil
end

-------------------------------------------------------------------------------
--  Parts
-------------------------------------------------------------------------------
local MANA_ELEMENTS = { "ERB_Power", "rb.druidMana" }
local parts = {
    -- Class, Power and Health Bars page: each bar, its text, its separator.
    { id = "rb.health.bar", label = "Health Bar", element = "ERB_Health", find = Self,
      nav = Nav(PAGE_BARS, "HEALTH BAR", "Show Health Bar") },
    { id = "rb.health.text", label = "Health Text", element = "ERB_Health",
      find = Field("_text"), span = TextSpan,
      nav = Nav(PAGE_BARS, "HEALTH BAR", "Health Text") },
    { id = "rb.power.bar", label = "Power Bar", element = "ERB_Power", find = Self,
      nav = Nav(PAGE_BARS, "POWER BAR", "Show Power Bar") },
    { id = "rb.power.text", label = "Power Text", element = "ERB_Power",
      find = Field("_text"), span = TextSpan,
      nav = Nav(PAGE_BARS, "POWER BAR", "Power Text") },
    { id = "rb.power.sep", label = "Bottom Separator", element = "ERB_Power", find = SepLine,
      nav = Nav(PAGE_BARS, "POWER BAR", "Border Style") },
    { id = "rb.class.bar", label = "Class Resource", element = "ERB_ClassResource", find = Self,
      nav = Nav(PAGE_BARS, "CLASS RESOURCE BAR", "Show Class Resource") },
    { id = "rb.class.text", label = "Resource Text", element = "ERB_ClassResource",
      find = Field("_countText"), span = TextSpan,
      nav = Nav(PAGE_BARS, "CLASS RESOURCE BAR", "Resource Text") },
    { id = "rb.class.sep", label = "Separators", element = "ERB_ClassResource", find = SepLine,
      nav = Nav(PAGE_BARS, "CLASS RESOURCE BAR", "Border Style") },
    -- Blizzard Class Resource Art: Blizzard's own frame in the bar's place.
    { id = "rb.class.art", label = "Blizzard Class Resource Art", element = "rb.classArt", find = Self,
      nav = Nav(PAGE_BARS, "BAR DISPLAY", "Blizzard Class Resource Art") },
    -- WoW Forever druid: the Mana Bar while Shapeshifted, a child of the
    -- Power Bar (ns.FDM_Host answers only while it is shown).
    { id = "rb.manaBar", label = "Mana Bar while Shapeshifted", element = MANA_ELEMENTS,
      find = function() return ns.FDM_Host and ns.FDM_Host() or nil end,
      nav = Nav(PAGE_BARS, "POWER BAR", "Mana Bar while Shapeshifted") },
    { id = "rb.manaText", label = "Mana Bar Text", element = MANA_ELEMENTS,
      find = function()
          local host = ns.FDM_Host and ns.FDM_Host()
          return host and NthChildText(host, 1) or nil
      end, span = TextSpan,
      nav = Nav(PAGE_BARS, "POWER BAR", "Mana Bar Text") },
    -- Arcane Soul / Hyperthermia (Sunfury): its icon while it shows.
    { id = "rb.arcaneSoul", label = "Arcane Soul / Hyperthermia", element = "EUI_ArcaneSoul", find = SoulShown,
      nav = Nav(PAGE_BARS, "ARCANE SOUL / HYPERTHERMIA (SUNFURY)", "Enable Arcane Soul Helper") },

    -- Cast Bar page
    { id = "rb.castIcon", label = "Spell Icon", element = "ERB_CastBar",
      find = Field("_iconFrame"),
      nav = Nav(PAGE_CAST, "LAYOUT", "Show Spell Icon") },
    { id = "rb.castSpellText", label = "Spell Text", element = "ERB_CastBar",
      find = Field("_nameText"), span = TextSpan,
      nav = Nav(PAGE_CAST, "DISPLAY", "Spell Text") },
    { id = "rb.castTimer", label = "Duration Text", element = "ERB_CastBar",
      find = Field("_timerText"), span = TextSpan,
      nav = Nav(PAGE_CAST, "DISPLAY", "Duration Text") },
    { id = "rb.cast.sep", label = "Bottom Separator", element = "ERB_CastBar", find = SepLine,
      nav = Nav(PAGE_CAST, "DISPLAY", "Border Style") },

    -- GCD Bar page
    { id = "rb.gcd.sep", label = "Bottom Separator", element = "ERB_GCDBar", find = SepLine,
      nav = Nav(PAGE_GCD, "DISPLAY", "Border Style") },

    -- Totem Bar page: Blizzard's TotemFrame while the Totem Bar holds it, as
    -- large as its buttons shown.
    { id = "rb.totemButtons", label = "Icons", element = "ERB_TotemBar",
      find = function() return rawget(_G, "TotemFrame") end,
      nav = function() return FOLDER, PAGE_TOTEM, TotemSection(), "Icon Size" end },
}

-- Swing Timer (WoW Forever): each row's countdown, weapon tag and spark,
-- rows in the order the timer builds them (Main Hand, Off Hand, Ranged).
for i = 1, 3 do
    local row = i
    local function Row(frame, field)
        local r = NthChildWith(frame, field, row)
        return r and rawget(r, field)
    end
    parts[#parts + 1] = { id = "rb.swingTime" .. row, label = "Time", element = "ERB_SwingTimer",
        find = function(frame) return Row(frame, "_time") end, span = TextSpan,
        nav = Nav(PAGE_SWING, "LAYOUT", "Text Size") }
    parts[#parts + 1] = { id = "rb.swingLabel" .. row, label = "Weapon Label", element = "ERB_SwingTimer",
        find = function(frame) return Row(frame, "_tag") end, span = TextSpan,
        nav = Nav(PAGE_SWING, "LAYOUT", "Text Size") }
    parts[#parts + 1] = { id = "rb.swingSpark" .. row, label = "Spark", element = "ERB_SwingTimer",
        find = function(frame) return Row(frame, "_spark") end,
        nav = Nav(PAGE_SWING, "DISPLAY", "Show Spark") }
end

-- Other Bars: each bar's name (its first text) and seconds (its second),
-- drawn with the Player Cast Bar's Spell Text and Duration Text. The timers
-- show the cast bar's texts unless they are false (EUI_ResourceBars_MirrorTimer.lua),
-- the cast bar only while they are true: each Toggle reads its bar's rule.
parts[#parts + 1] = { id = "rb.mirrorName", label = "Spell Text", element = "rb.mirror",
    find = MirrorText("label"), span = TextSpan,
    nav = Nav(PAGE_CAST, "DISPLAY", "Spell Text") }
parts[#parts + 1] = { id = "rb.mirrorTime", label = "Duration Text", element = "rb.mirror",
    find = MirrorText("time"), span = TextSpan,
    nav = Nav(PAGE_CAST, "DISPLAY", "Duration Text") }

CTE.Register(FOLDER, {
    elements = ELEMENTS,
    links = LINKS,
    parts = parts,
})
