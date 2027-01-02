if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_TalentConditionsPopup.lua
--  The Talent Conditions picker, EllesmereUI.ShowTalentConditionsPopup(opts).
--  Draws the current spec's class tree and spec tree side by side, laid out
--  from the game's own node positions, and lets the user mark talents:
--  click cycles Taken > Not Taken > cleared. A choice node is split in two
--  halves so either side can be picked. Hero trees are out of scope here.
--  WoW Forever: the class's three vanilla trees side by side instead, each on
--  its talent grid (EllesmereUI.ForeverTalentTrees / TalentTreeGrid, the
--  Classic Talents window's own layout); a talent with any rank is taken.
--
--  Opened by the Cooldown Manager's per-icon Talent Conditions
--  (EUI_CooldownManager_TalentConditions.lua) and the WoW Forever swing
--  timer's Forms and Talents cog. Each caller keeps its own list and decides
--  what the list hides; the check is the parent's EllesmereUI.TalentConditionsHold.
--  Talent Reminders opens it to pick ONE talent (opts.pick): a click picks
--  that talent and closes, the current pick wears the accent border, and
--  there is nothing to save or clear.
--  The tree read here is the ACTIVE talent config's committed build, the same
--  one the check reads, so what the popup shows is exactly what decides. A
--  saved condition no drawn node can show (a talent a patch removed, or a
--  choice side that no longer exists) is listed under the trees with its own
--  remove, since it still decides.
--
--  opts: title; conds (the saved list, read only); onConfirm(newList or nil);
--  texts = { hint, none, met(count), notMet(count) }, what the conditions
--  decide in the caller's words; fontKey, the caller's module font.
--  Or, to pick one talent: opts.pick = { spellID (the current pick or nil),
--  onPick({ spellID, nodeID, entryID }) }, with texts = { hint, none } (none:
--  the footer line) and no conds.
--
--  EllesmereUI.ShowTalentBuildPopup(opts) shows a Talent Builds string
--  (opts.str, any class) with its hero tree in a third panel, and with
--  opts.onSave edits it on the live tree (opts.str nil: from the current
--  talents). Edits are staged only and rolled back on every close.
--
--  Frames are built on first open and reused; nothing exists until then.
-------------------------------------------------------------------------------

-- The options page pool (EllesmereUI_FramePool.lua): the popup is built once
-- under its own shell, so every frame it asks for is a plain one.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local PP = EllesmereUI.PP

local POPUP_W, POPUP_H = 940, 620
-- Bump over the dimmer's panel scale: the popup draws at panelScale px per unit, the
-- density of the sibling CDM popups that every size below assumes.
local POPUP_BUMP = 1.2
local BUILD_BUMP = 1.8 -- a build shows ranks on its nodes: as large as 1080p fits, hero panel included
local HEADER_H, FOOTER_H = 70, 56
local SIDE_PAD, PANEL_GAP = 16, 12
-- One panel per tree: the class tree and the spec tree, or on WoW Forever the
-- three vanilla trees (sparse grids, so their talents draw larger).
local PANELS = EllesmereUI.IS_FOREVER and 3 or 2
local PANEL_W = (POPUP_W - SIDE_PAD * 2 - PANEL_GAP * (PANELS - 1)) / PANELS
local PANEL_H = POPUP_H - HEADER_H - FOOTER_H
local PANEL_LABEL_H = 24
local AREA_PAD = 12
-- Build mode adds the hero tree as a narrow panel on the right.
local HERO_PANEL, HERO_W = PANELS + 1, 220
local AREA_H = PANEL_H - PANEL_LABEL_H - AREA_PAD
local NODE = EllesmereUI.IS_FOREVER and 32 or 26
local BORDER_PX, MARK_PX = 1, 3
local NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B = 0.95, 0.30, 0.30
-- Footer buttons (MakeActionButton rows are 38 tall, their labels 15).
local BTN_W, BTN_GAP, BTN_BOTTOM, BTN_H, BTN_FONT = 110, 8, 9, 38, 15
-- Off-tree strip: one chip per condition no drawn node shows, four per row.
local OFF_PAD, OFF_LABEL_H = 10, 22
local CHIP_COLS, CHIP_W, CHIP_H, CHIP_GAP_X, CHIP_GAP_Y = 4, 218, 26, 12, 6
local CLOSE_ICON = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png"
-- Gate separators: the glow's dash strip (half dash, half gap), one dash and gap per DASH_PX.
local DASH_TEX, DASH_PX = "Interface\\AddOns\\EllesmereUI\\media\\glow-dash-h.tga", 10

local CLASS_HALF, SPEC_HALF = 1, 2
local EMPTY = {}

-- The "Not Taken" red, for a caller that marks its own conditions elsewhere
-- (the Cooldown Manager's preview slots).
EllesmereUI.TALENT_COND_NOT_TAKEN = { NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B }

-------------------------------------------------------------------------------
--  Fonts: the opener's module font. Every font string made here is kept with
--  its size, so an open that asks for another module's font (or finds that
--  font's settings changed) re-fonts what exists; chips made later take the
--  font in use.
-------------------------------------------------------------------------------
local fonted = {}         -- [i] = { fs, size }
local buttonLabels = {}   -- the footer buttons' labels
local fontKey, fontPath, fontFlags

local function SetTCFont(fs, size)
    fonted[#fonted + 1] = { fs = fs, size = size }
    EllesmereUI.ApplyModuleFont(fs, nil, size, fontKey)
end

local function UseFont(key)
    local path, flags = EllesmereUI.GetFontPath(key), EllesmereUI.GetFontOutlineFlag(key)
    if key == fontKey and path == fontPath and flags == fontFlags then return end
    fontKey, fontPath, fontFlags = key, path, flags
    for i = 1, #fonted do
        local f = fonted[i]
        EllesmereUI.ApplyModuleFont(f.fs, nil, f.size, key)
    end
    for i = 1, #buttonLabels do buttonLabels[i]:SetFont(path, BTN_FONT, "") end
end

-- A MakeActionButton's label (btn._label), re-fonted with the strings above.
local function KeepButtonLabel(btn)
    buttonLabels[#buttonLabels + 1] = btn._label
end

-------------------------------------------------------------------------------
--  Tree data (read fresh on every open; talents cannot change while it is up
--  in any way that matters, and a stale read only costs a reopen)
-------------------------------------------------------------------------------
-- Build mode: what the config holds now, staged picks included.
local function LiveTaken(info)
    return (info.activeRank or 0) > 0 and ((info.activeEntry and info.activeEntry.entryID) or true)
end

-- Build mode: why a bought node is cut off from the tree, or false. Blizzard's
-- own test (TalentButtonUtil.GetRefundInvalidInfo) is the links one; a gate
-- left short is read from its condition, which also catches a saved build.
local function Invalid(configID, info)
    if (info.ranksPurchased or 0) == 0 then return false end
    if not info.meetsEdgeRequirements then return EllesmereUI.L("A talent this one needs is not learned.") end
    for _, condID in ipairs(info.conditionIDs or EMPTY) do
        local cond = C_Traits.GetConditionInfo(configID, condID)
        if cond and cond.isGate and not cond.isMet then
            return EllesmereUI.L("Not enough points are spent in the rows above this one.")
        end
    end
    return false
end

local function ReadNode(configID, nodeID, info, live)
    local entries = {}
    for _, entryID in ipairs(info.entryIDs or EMPTY) do
        local entry = C_Traits.GetEntryInfo(configID, entryID)
        local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
        local spellID = def and def.spellID
        if spellID then
            entries[#entries + 1] = {
                entryID = entryID,
                spellID = spellID,
                icon = def.overrideIcon or C_Spell.GetSpellTexture(spellID) or 134400,
            }
        end
    end
    if #entries == 0 then return nil end
    -- Committed build only, the same test the condition check uses: a pick the
    -- player has staged but not applied is not taken yet (activeRank already
    -- counts it). A granted rank (activeRank above ranksPurchased) cannot be
    -- staged, so it counts as taken.
    local taken = false
    local committed = info.entryIDsWithCommittedRanks
    if live then
        taken = LiveTaken(info)
    elseif committed and #committed > 0 then
        taken = committed[1]
    elseif (info.activeRank or 0) > (info.ranksPurchased or 0) then
        taken = (info.activeEntry and info.activeEntry.entryID) or true
    end
    return {
        nodeID = nodeID,
        x = info.posX or 0,
        y = info.posY or 0,
        entries = entries,
        choice = (info.type == Enum.TraitNodeType.Selection) and #entries > 1,
        edges = info.visibleEdges,
        taken = taken,   -- current build: committed entryID, true, or false
        invalid = live and Invalid(configID, info) or false,
        rank = info.activeRank or 0,
        maxRanks = info.maxRanks or 1,
    }
end

-- Horizontal distance from x to a half's column range (0 inside it).
local function RangeDistance(half, x)
    if not half.minX then return math.huge end
    if x < half.minX then return half.minX - x end
    if x > half.maxX then return x - half.maxX end
    return 0
end

-- The active config's tree for the current spec, split into its class half and
-- spec half: { [CLASS_HALF] = nodes, [SPEC_HALF] = nodes }, plus the spec name.
-- Given a configID and specID (build mode), that config's tree read live, and
-- the hero nodes of its picked hero tree and that tree's subTreeID in place of
-- the spec name.
local function ReadTree(configID, specID)
    local live = configID ~= nil
    local specName, heroSub
    local hero = {}
    if not live then
        configID = C_ClassTalents.GetActiveConfigID()
        local specIndex = C_SpecializationInfo.GetSpecialization()
        if not configID or not specIndex or specIndex == 0 then return nil end
        specID, specName = C_SpecializationInfo.GetSpecializationInfo(specIndex)
    end
    local treeID = specID and C_ClassTalents.GetTraitTreeForSpec(specID)
    local nodeIDs = treeID and C_Traits.GetTreeNodes(treeID)
    if not nodeIDs then return nil end

    -- Which points a node costs tells the halves apart. The game lists the
    -- class currency first and the spec currency second.
    local currencies = C_Traits.GetTreeCurrencyInfo(configID, treeID, false)
    local classCur = currencies and currencies[1] and currencies[1].traitCurrencyID
    local specCur = currencies and currencies[2] and currencies[2].traitCurrencyID

    local halves = { {}, {} }
    local free = {}
    for _, nodeID in ipairs(nodeIDs) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        if live and info and info.type == Enum.TraitNodeType.SubTreeSelection then
            local entry = info.activeEntry and C_Traits.GetEntryInfo(configID, info.activeEntry.entryID)
            heroSub = heroSub or (entry and entry.subTreeID)
        elseif live and info and info.subTreeID then
            local node = ReadNode(configID, nodeID, info, true)
            if node then node.sub = info.subTreeID; hero[#hero + 1] = node end
        elseif info and info.isVisible and not info.subTreeID
           and info.type ~= Enum.TraitNodeType.SubTreeSelection then
            local node = ReadNode(configID, nodeID, info, live)
            if node then
                local half
                for _, cost in ipairs(C_Traits.GetNodeCost(configID, nodeID) or EMPTY) do
                    if cost.ID == specCur then half = SPEC_HALF; break end
                    if cost.ID == classCur then half = CLASS_HALF end
                end
                if half then
                    local h = halves[half]
                    h[#h + 1] = node
                    if not h.minX or node.x < h.minX then h.minX = node.x end
                    if not h.maxX or node.x > h.maxX then h.maxX = node.x end
                else
                    free[#free + 1] = node
                end
            end
        end
    end
    -- The starting talents each tree grants cost nothing: place them by position,
    -- into whichever half's columns they sit nearer to.
    for _, node in ipairs(free) do
        local c = RangeDistance(halves[CLASS_HALF], node.x)
        local s = RangeDistance(halves[SPEC_HALF], node.x)
        local h = halves[(s < c) and SPEC_HALF or CLASS_HALF]
        h[#h + 1] = node
    end
    if not live then return halves, specName end
    -- A string can carry the hero choice as granted, with no pick: then the
    -- hero tree is the one its taken hero talents sit in.
    for _, n in ipairs(hero) do
        if not heroSub and n.taken then heroSub = n.sub end
    end
    local heroNodes = {}
    for _, n in ipairs(hero) do
        if n.sub == heroSub then heroNodes[#heroNodes + 1] = n end
    end
    return halves, heroNodes, heroSub
end

-- WoW Forever: the class's vanilla trees in their order, { name, nodes }, each
-- node placed at its column and row on the tree's talent grid, and the grid
-- all of them share ({ x, y }: the last column and row any tree uses), so
-- their rows and columns line up side by side.
local function ReadForeverTrees()
    local configID, _, trees = EllesmereUI.ForeverTalentTrees()
    if not trees then return nil end
    local out, span = {}, { x = 1, y = 1 }
    for i, t in ipairs(trees) do
        local cells = EllesmereUI.TalentTreeGrid(configID, t.nodes)
        local nodes = {}
        for _, nodeID in ipairs(t.nodes) do
            local cell = cells[nodeID]
            local node = cell and ReadNode(configID, nodeID, cell.info)
            if node then
                node.x, node.y = cell.col, cell.row
                if node.x > span.x then span.x = node.x end
                if node.y > span.y then span.y = node.y end
                nodes[#nodes + 1] = node
            end
        end
        out[i] = { name = t.name, nodes = nodes }
    end
    return out, span
end

-------------------------------------------------------------------------------
--  Popup state
-------------------------------------------------------------------------------
local dimmer, popup, titleFS, hintFS, statusFS, offFrame
-- [i] = { frame, label, area, empty, lines = {}, buttons = {}, used = 0, gates = {} }, one per tree
-- (CLASS_HALF / SPEC_HALF, or WoW Forever's trees in order). Each panel keeps its own
-- button pool so a button never changes parent (its border's frame level is fixed
-- when it is built).
local panels = {}
local chips = {}       -- off-tree chip pool, [i] shows offTree[i]
local pending = {}     -- nodeID -> { nodeID, entryID, spellID, taken }
local offTree = {}     -- saved conditions no drawn node shows; kept unless removed
local onConfirm
local texts            -- the open's texts (opts.texts)
local pick             -- opts.pick while a pick open is up
local tipOwner         -- node button that set GameTooltip up (hidden only while it owns it)
-- A build open: { tb, str, onSave, configID, specID, treeID, heroCur, editing }.
local build
local popupW = POPUP_W -- the popup's width this open (build mode: wider)
local combatFrame      -- closes an edit when combat starts (registered only while editing)

-- The Talent Builds engine (AuraBuff Reminders), or nil (off, or WoW Forever).
local function TB()
    local abr = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUIAuraBuffReminders"]
    return abr and abr.TalentBuilds
end

local RepaintAll, UpdateStatus, LayoutOffTree, Close, StartEdit

local function ConditionOn(btn)
    local c = pending[btn.node.nodeID]
    if c and c.entryID == btn.entryID then return c end
    return nil
end

local function PaintButton(btn)
    local c = ConditionOn(btn)
    if pick then
        if pick.spellID ~= nil and btn.spellID == pick.spellID then
            local ar, ag, ab = EllesmereUI.GetAccentColor()
            PP.SetBorderColor(btn, ar, ag, ab, 1)
            PP.SetBorderSize(btn, MARK_PX)
        else
            PP.SetBorderColor(btn, 0.35, 0.35, 0.35, 0.9)
            PP.SetBorderSize(btn, BORDER_PX)
        end
    elseif build and btn.node.invalid then
        PP.SetBorderColor(btn, NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, 1)
        PP.SetBorderSize(btn, MARK_PX)
    elseif c then
        if c.taken then
            local ar, ag, ab = EllesmereUI.GetAccentColor()
            PP.SetBorderColor(btn, ar, ag, ab, 1)
        else
            PP.SetBorderColor(btn, NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, 1)
        end
        PP.SetBorderSize(btn, MARK_PX)
    else
        PP.SetBorderColor(btn, 0.35, 0.35, 0.35, 0.9)
        PP.SetBorderSize(btn, BORDER_PX)
    end
    -- Current build at a glance: taken talents in full color, the rest dimmed.
    local t = btn.node.taken
    local takenNow = t ~= false and (btn.entryID == nil or t == btn.entryID)
    btn.icon:SetDesaturated(not takenNow)
    btn.icon:SetAlpha(takenNow and 1 or 0.45)
    local n = btn.node
    btn.rank:SetText((build and not n.choice and n.maxRanks > 1) and (n.rank .. "/" .. n.maxRanks) or "")
end

local function ButtonOnEnter(btn)
    tipOwner = btn
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:SetSpellByID(btn.spellID)
    if build then
        if btn.node.invalid then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(btn.node.invalid, NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, true)
        end
        return GameTooltip:Show()
    end
    GameTooltip:AddLine(" ")
    local c = ConditionOn(btn)
    if pick then
        if pick.spellID ~= nil and btn.spellID == pick.spellID then
            local ar, ag, ab = EllesmereUI.GetAccentColor()
            GameTooltip:AddLine(EllesmereUI.L("Picked"), ar, ag, ab, true)
        else
            GameTooltip:AddLine(EllesmereUI.L("Click: pick this talent"), 0.7, 0.7, 0.7, true)
        end
    elseif not c then
        GameTooltip:AddLine(EllesmereUI.L("Click: show only while this talent is taken"), 0.7, 0.7, 0.7, true)
    elseif c.taken then
        local ar, ag, ab = EllesmereUI.GetAccentColor()
        GameTooltip:AddLine(EllesmereUI.L("Shown only while this talent is taken"), ar, ag, ab, true)
        GameTooltip:AddLine(EllesmereUI.L("Click: show only while it is NOT taken"), 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine(EllesmereUI.L("Shown only while this talent is NOT taken"), NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, true)
        GameTooltip:AddLine(EllesmereUI.L("Click: clear"), 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

local function ButtonOnLeave(btn)
    if GameTooltip:IsOwned(btn) then GameTooltip:Hide() end
    tipOwner = nil
end

-- Taken > Not Taken > cleared. On a choice node the condition names one side,
-- so clicking the other half moves it there (starting again at Taken). Only
-- this node's buttons can change paint.
-- Build edit: re-reads every drawn node from the config and repaints.
local function Retake()
    for _, panel in ipairs(panels) do
        for i = 1, panel.used do
            local n = panel.buttons[i].node
            local info = C_Traits.GetNodeInfo(build.configID, n.nodeID)
            if info then n.taken, n.rank, n.invalid = LiveTaken(info), info.activeRank or 0, Invalid(build.configID, info) end
        end
    end
    RepaintAll()
    UpdateStatus()
end

-- Build edit: true when the node's cost fits the points left (Blizzard's CanAfford).
local function Affords(configID, nodeID)
    local left = {}
    for _, c in ipairs(C_Traits.GetTreeCurrencyInfo(configID, build.treeID, false) or EMPTY) do
        left[c.traitCurrencyID] = c.quantity
    end
    for _, cost in ipairs(C_Traits.GetNodeCost(configID, nodeID) or EMPTY) do
        if (left[cost.ID] or 0) < cost.amount then return false end
    end
    return true
end

-- Build edit: Blizzard's own calls, click convention (left learns, right
-- unlearns, a choice half picks that side) and click tests (TalentButtonSpend,
-- TalentButtonSelect, TalentSelectionChoice). Like Blizzard's, an unlearn may
-- cut later talents off; those show red and block Save.
local function EditClick(btn, mouse)
    local configID, nodeID = build.configID, btn.node.nodeID
    local info = C_Traits.GetNodeInfo(configID, nodeID)
    if not info then return end
    local open = info.meetsEdgeRequirements and Affords(configID, nodeID)
    if mouse == "RightButton" then
        if not info.canRefundRank or (info.ranksPurchased or 0) == 0 then return end
        if btn.entryID then C_Traits.SetSelection(configID, nodeID, nil) else C_Traits.RefundRank(configID, nodeID) end
    elseif btn.entryID and btn.node.taken ~= btn.entryID then
        -- A picked node may switch sides; an unpicked one must be reachable.
        local entry = C_Traits.GetEntryInfo(configID, btn.entryID)
        if Invalid(configID, info) or not (entry and entry.isAvailable)
           or not (info.activeEntry or (open and info.isAvailable)) then return end
        C_Traits.SetSelection(configID, nodeID, btn.entryID)
    else
        if not (open and info.canPurchaseRank) then return end
        C_Traits.PurchaseRank(configID, nodeID)
    end
    Retake()
    ButtonOnEnter(btn)
end

local function ButtonOnClick(btn, mouse)
    if build then
        if build.editing then EditClick(btn, mouse) end
        return
    end
    if mouse == "RightButton" then return end -- right clicks are for build edits
    local nodeID = btn.node.nodeID
    if pick then
        -- A pick open: this talent, and close. Closing clears pick (dimmer OnHide).
        local onPick = pick.onPick
        Close()
        if onPick then onPick({ spellID = btn.spellID, nodeID = nodeID, entryID = btn.entryID }) end
        return
    end
    local c = ConditionOn(btn)
    if not c then
        pending[nodeID] = { nodeID = nodeID, entryID = btn.entryID, spellID = btn.spellID, taken = true }
    elseif c.taken then
        c.taken = false
    else
        pending[nodeID] = nil
    end
    for _, b in ipairs(btn.node.btns) do PaintButton(b) end
    UpdateStatus()
    ButtonOnEnter(btn)
end

local function AcquireButton(panel)
    panel.used = panel.used + 1
    local btn = panel.buttons[panel.used]
    if not btn then
        btn = CreateFrame("Button", nil, panel.area)
        btn:SetFrameLevel(panel.area:GetFrameLevel() + 2)
        btn.icon = btn:CreateTexture(nil, "ARTWORK")
        btn.icon:SetAllPoints()
        local border = PP.CreateBorder(btn, 0.35, 0.35, 0.35, 0.9, BORDER_PX, "BORDER")
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        btn.rank = border:CreateFontString(nil, "OVERLAY") -- on the border's frame, which draws over the button
        SetTCFont(btn.rank, 11)
        btn.rank:SetPoint("BOTTOM", btn, "BOTTOM", 0, 1)
        btn:SetScript("OnEnter", ButtonOnEnter)
        btn:SetScript("OnLeave", ButtonOnLeave)
        btn:SetScript("OnClick", ButtonOnClick)
        panel.buttons[panel.used] = btn
    end
    btn:Show()
    return btn
end

-- True when a drawn button can show a condition on this node side.
local function IsDrawn(nodeID, entryID)
    for _, panel in ipairs(panels) do
        for i = 1, panel.used do
            local b = panel.buttons[i]
            if b.node.nodeID == nodeID and b.entryID == entryID then return true end
        end
    end
    return false
end

-- The drawn node with this nodeID and its panel, or nil.
local function DrawnNode(nodeID)
    for _, panel in ipairs(panels) do
        for i = 1, panel.used do
            local n = panel.buttons[i].node
            if n.nodeID == nodeID then return panel, n end
        end
    end
end

-- Build mode: a dashed line just above each gate's first row (Blizzard's
-- RefreshGates: gates[i].topLeftNodeID) and, while the gate is unmet, the
-- points still to spend (TalentFrameGateMixin shows spentAmountRequired).
local function DrawGates()
    for _, panel in ipairs(panels) do
        for _, g in ipairs(panel.gates) do g.line:Hide(); g.label:Hide(); g.lock:Hide() end
        panel.usedGates = 0
    end
    local tree = build and C_Traits.GetTreeInfo(build.configID, build.treeID)
    for _, gate in ipairs(tree and tree.gates or EMPTY) do
        local panel, n = DrawnNode(gate.topLeftNodeID)
        if panel then
            panel.usedGates = panel.usedGates + 1
            local g = panel.gates[panel.usedGates]
            if not g then
                g = { line = panel.area:CreateTexture(nil, "BACKGROUND"), label = panel.area:CreateFontString(nil, "OVERLAY"),
                      lock = panel.area:CreateTexture(nil, "ARTWORK") }
                g.line:SetTexture(DASH_TEX, "REPEAT", "REPEAT")
                g.line:SetSize(panel.w, 1.5)
                g.line:SetTexCoord(0, panel.w / DASH_PX, 0, 1)
                g.line:SetVertexColor(0.45, 0.45, 0.45, 0.35)
                -- Blizzard's gate: the points still needed, then its lock (at the atlas's
                -- own proportions), at the line's left in its colour.
                g.lock:SetAtlas("talents-gate")
                local a = C_Texture.GetAtlasInfo("talents-gate")
                g.lock:SetSize(a and a.height > 0 and 16 * a.width / a.height or 16, 16)
                SetTCFont(g.label, 12)
                g.label:SetPoint("BOTTOMLEFT", g.line, "TOPLEFT", 4, 2)
                g.lock:SetPoint("LEFT", g.label, "RIGHT", 3, 0)
                g.label:SetTextColor(1, 0.64, 0.56, 1)
                panel.gates[panel.usedGates] = g
            end
            g.line:SetPoint("TOPLEFT", panel.area, "TOPLEFT", 0, -(n._cy - NODE / 2 - 6))
            g.line:Show()
            local cond = C_Traits.GetConditionInfo(build.configID, gate.conditionID)
            local left = cond and not cond.isMet and cond.spentAmountRequired
            if left then
                g.label:SetText(left)
                g.label:Show()
                g.lock:Show()
            end
        end
    end
end

RepaintAll = function()
    for _, panel in ipairs(panels) do
        for i = 1, panel.used do PaintButton(panel.buttons[i]) end
    end
    DrawGates()
end

-- Spent / total of one tree currency, or a dash.
local function Points(c) return c and (c.spent .. "/" .. (c.spent + c.quantity)) or "-" end

UpdateStatus = function()
    if build then
        -- Blizzard's window will not apply a tree with a red talent either.
        build.invalid = false
        for _, panel in ipairs(panels) do
            for i = 1, panel.used do
                if panel.buttons[i].node.invalid then build.invalid = true end
            end
        end
        popup._saveBtn:SetEnabled(not build.invalid)
        popup._saveBtn:SetAlpha(build.invalid and 0.4 or 1)
        if build.invalid then
            statusFS:SetText(build.editing and EllesmereUI.L("Talents in red are cut off from the tree. Learn what they need or unlearn them to save.")
                or EllesmereUI.L("Talents in red are cut off from the tree."))
            statusFS:SetTextColor(NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, 1)
            return
        end
        local cur, hero = C_Traits.GetTreeCurrencyInfo(build.configID, build.treeID, false) or EMPTY, nil
        for _, c in ipairs(cur) do
            if c.traitCurrencyID == build.heroCur then hero = c end
        end
        statusFS:SetText(EllesmereUI.Lf("Points spent: class %s, spec %s, hero %s", Points(cur[1]), Points(cur[2]), Points(hero)))
        statusFS:SetTextColor(0.7, 0.7, 0.7, 0.9)
        return
    end
    if pick then
        statusFS:SetText(texts.none or "")
        statusFS:SetTextColor(0.7, 0.7, 0.7, 0.9)
        return
    end
    local count, met = 0, true
    for _, c in pairs(pending) do
        count = count + 1
        if EllesmereUI.TalentCondIsTaken(c.nodeID, c.entryID) ~= c.taken then met = false end
    end
    for _, c in ipairs(offTree) do
        count = count + 1
        if EllesmereUI.TalentCondIsTaken(c.nodeID, c.entryID) ~= c.taken then met = false end
    end
    if count == 0 then
        statusFS:SetText(texts.none)
        statusFS:SetTextColor(0.7, 0.7, 0.7, 0.9)
    elseif met then
        local ar, ag, ab = EllesmereUI.GetAccentColor()
        statusFS:SetText(texts.met(count))
        statusFS:SetTextColor(ar, ag, ab, 1)
    else
        statusFS:SetText(texts.notMet(count))
        statusFS:SetTextColor(NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, 1)
    end
end

-------------------------------------------------------------------------------
--  Layout: one tree into one panel, scaled to fit, centred. span (WoW Forever):
--  the grid every tree shares, from column and row 0, in place of this tree's
--  own extent.
-------------------------------------------------------------------------------
local function LayoutPanel(panel, nodes, span)
    local area = panel.area
    local lines = panel.lines
    local usedLines = 0
    for i = 1, panel.used do panel.buttons[i]:Hide() end
    panel.used = 0

    if nodes and #nodes > 0 then
        local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
        if span then
            minX, maxX, minY, maxY = 0, span.x, 0, span.y
        else
            for _, n in ipairs(nodes) do
                if n.x < minX then minX = n.x end
                if n.x > maxX then maxX = n.x end
                if n.y < minY then minY = n.y end
                if n.y > maxY then maxY = n.y end
            end
        end
        local spanX = math.max(maxX - minX, 1)
        local spanY = math.max(maxY - minY, 1)
        local areaW, areaH = panel.w, panel.h
        local scale = math.min((areaW - NODE) / spanX, (areaH - NODE) / spanY)
        local offX = (areaW - (spanX * scale + NODE)) / 2
        local offY = (areaH - (spanY * scale + NODE)) / 2

        for _, n in ipairs(nodes) do
            local left = offX + (n.x - minX) * scale
            local top = offY + (n.y - minY) * scale
            n._cx, n._cy = left + NODE / 2, top + NODE / 2
            local parts = n.choice and 2 or 1
            local w = NODE / parts
            n.btns = {}
            for k = 1, parts do
                local e = n.entries[k]
                local btn = AcquireButton(panel)
                btn:SetSize(w, NODE)
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", area, "TOPLEFT", left + (k - 1) * w, -top)
                btn.icon:SetTexture(e.icon)
                if n.choice then
                    btn.icon:SetTexCoord(0.27, 0.73, 0.08, 0.92)
                else
                    btn.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                end
                btn.node = n
                btn.entryID = n.choice and e.entryID or nil
                btn.spellID = e.spellID
                n.btns[k] = btn
            end
        end

        -- Connections, drawn under the nodes. Only edges whose both ends sit in this tree.
        local byID = {}
        for _, n in ipairs(nodes) do byID[n.nodeID] = n end
        for _, n in ipairs(nodes) do
            for _, edge in ipairs(n.edges or EMPTY) do
                local target = edge.targetNode and byID[edge.targetNode]
                if target then
                    usedLines = usedLines + 1
                    local line = lines[usedLines]
                    if not line then
                        line = area:CreateLine(nil, "BACKGROUND")
                        line:SetThickness(1.5)
                        lines[usedLines] = line
                    end
                    line:SetColorTexture(0.45, 0.45, 0.45, 0.6)
                    line:SetStartPoint("TOPLEFT", area, n._cx, -n._cy)
                    line:SetEndPoint("TOPLEFT", area, target._cx, -target._cy)
                    line:Show()
                end
            end
        end
    end

    for i = usedLines + 1, #lines do lines[i]:Hide() end
    panel.empty:SetShown(not nodes or #nodes == 0)
end

-------------------------------------------------------------------------------
--  Off-tree strip: conditions no drawn node shows, each with its own remove
-------------------------------------------------------------------------------
local function ChipOnEnter(chip)
    chip.x:SetAlpha(1)
    local c = offTree[chip.index]
    if not c then return end
    local state = c.taken and EllesmereUI.L("Shown only while this talent is taken")
        or EllesmereUI.L("Shown only while this talent is NOT taken")
    EllesmereUI.ShowWidgetTooltip(chip, state .. "\n" .. EllesmereUI.L("Click: clear"))
end

local function ChipOnLeave(chip)
    chip.x:SetAlpha(0.6)
    EllesmereUI.HideWidgetTooltip()
end

local function ChipOnClick(chip)
    if not offTree[chip.index] then return end
    table.remove(offTree, chip.index)
    EllesmereUI.HideWidgetTooltip(true)
    LayoutOffTree()
    UpdateStatus()
    -- The chip under the cursor now shows the next condition: describe that one.
    if offTree[chip.index] then ChipOnEnter(chip) end
end

local function MakeChip(i)
    local chip = CreateFrame("Button", nil, offFrame)
    chip:SetSize(CHIP_W, CHIP_H)
    local bg = chip:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.060, 0.049, 0.037, 1)
    chip.border = EllesmereUI.MakeBorder(chip, 1, 1, 1, 0.10, PP)
    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetSize(CHIP_H - 8, CHIP_H - 8)
    chip.icon:SetPoint("LEFT", chip, "LEFT", 4, 0)
    chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    chip.x = chip:CreateTexture(nil, "ARTWORK")
    chip.x:SetSize(10, 10)
    chip.x:SetPoint("RIGHT", chip, "RIGHT", -8, 0)
    if chip.x.SetSnapToPixelGrid then chip.x:SetSnapToPixelGrid(false); chip.x:SetTexelSnappingBias(0) end
    chip.x:SetTexture(CLOSE_ICON)
    chip.x:SetAlpha(0.6)
    chip.label = chip:CreateFontString(nil, "OVERLAY")
    SetTCFont(chip.label, 11)
    chip.label:SetPoint("LEFT", chip.icon, "RIGHT", 6, 0)
    chip.label:SetPoint("RIGHT", chip.x, "LEFT", -6, 0)
    chip.label:SetJustifyH("LEFT")
    chip.label:SetWordWrap(false)
    chip.label:SetTextColor(0.85, 0.85, 0.85, 1)
    chip:SetScript("OnEnter", ChipOnEnter)
    chip:SetScript("OnLeave", ChipOnLeave)
    chip:SetScript("OnClick", ChipOnClick)
    chips[i] = chip
    return chip
end

-- Lays the strip out and sizes the popup to it (no strip: the base size). The
-- scale is re-fitted to the new height, so a long list still fits the screen.
LayoutOffTree = function()
    local n = #offTree
    local h = POPUP_H
    if n > 0 then
        local rows = math.ceil(n / CHIP_COLS)
        local stripH = OFF_LABEL_H + rows * CHIP_H + (rows - 1) * CHIP_GAP_Y
        h = POPUP_H + OFF_PAD + stripH
        offFrame:SetHeight(stripH)
        local ar, ag, ab = EllesmereUI.GetAccentColor()
        for i = 1, n do
            local c = offTree[i]
            local chip = chips[i] or MakeChip(i)
            local col = (i - 1) % CHIP_COLS
            local row = math.floor((i - 1) / CHIP_COLS)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", offFrame, "TOPLEFT", col * (CHIP_W + CHIP_GAP_X),
                -(OFF_LABEL_H + row * (CHIP_H + CHIP_GAP_Y)))
            chip.index = i
            chip.x:SetAlpha(0.6)
            local sid = type(c.spellID) == "number" and c.spellID or nil
            chip.icon:SetTexture((sid and C_Spell.GetSpellTexture(sid)) or 134400)
            chip.label:SetText((sid and C_Spell.GetSpellName(sid)) or EllesmereUI.L("Unknown talent"))
            if c.taken then
                chip.border:SetColor(ar, ag, ab, 1)
            else
                chip.border:SetColor(NOT_TAKEN_R, NOT_TAKEN_G, NOT_TAKEN_B, 1)
            end
            chip:Show()
        end
        offFrame:Show()
    else
        offFrame:Hide()
    end
    for i = n + 1, #chips do chips[i]:Hide() end
    popup:SetHeight(h)
    popup:SetScale(EllesmereUI.PopupBump(build and BUILD_BUMP or POPUP_BUMP))
    EllesmereUI.ClampPopupToScreen(popup, popupW, h)
    -- Also runs while shown (a chip removed, Clear All): refit the outline.
    popup._brd:Fit()
end

-------------------------------------------------------------------------------
--  Frames (built once, on first open)
-------------------------------------------------------------------------------
local function MakePanel(index, w)
    local frame = CreateFrame("Frame", nil, popup)
    frame:SetSize(w, PANEL_H)
    frame:SetPoint("TOPLEFT", popup, "TOPLEFT",
        SIDE_PAD + (index - 1) * (PANEL_W + PANEL_GAP), -HEADER_H)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.060, 0.049, 0.037, 1)
    EllesmereUI.MakeBorder(frame, 1, 1, 1, 0.10, PP)

    local label = frame:CreateFontString(nil, "OVERLAY")
    SetTCFont(label, 12)
    label:SetPoint("TOPLEFT", frame, "TOPLEFT", AREA_PAD, -6)
    label:SetTextColor(0.85, 0.85, 0.85, 1)

    local area = CreateFrame("Frame", nil, frame)
    area:SetSize(w - AREA_PAD * 2, AREA_H)
    area:SetPoint("TOPLEFT", frame, "TOPLEFT", AREA_PAD, -PANEL_LABEL_H)

    local empty = frame:CreateFontString(nil, "OVERLAY")
    SetTCFont(empty, 11)
    empty:SetPoint("CENTER")
    empty:SetTextColor(0.6, 0.6, 0.6, 0.8)
    empty:SetText(EllesmereUI.L("Talent data is not available right now."))
    empty:Hide()

    panels[index] = { frame = frame, label = label, area = area, empty = empty,
                      lines = {}, buttons = {}, used = 0, gates = {}, usedGates = 0, w = w - AREA_PAD * 2, h = AREA_H }
end

-- Every close ends a build open; an edit is rolled back, so the applied
-- talents never change.
local function EndBuild()
    local b = build
    build = nil
    if b and b.editing then
        combatFrame:UnregisterEvent("PLAYER_REGEN_DISABLED")
        b.tb.Rollback()
    end
end

Close = function()
    if tipOwner and GameTooltip:IsOwned(tipOwner) then GameTooltip:Hide() end
    tipOwner = nil
    -- A chip hidden under the cursor never gets OnLeave; the modal dimmer means
    -- only this popup can own the widget tooltip here.
    EllesmereUI.HideWidgetTooltip(true)
    dimmer:Hide()
end

local function Commit()
    if build then
        if build.invalid then return end
        -- Export before the close rolls the edit back.
        local str, onSave = build.tb.ExportActive(), build.onSave
        Close()
        if str and onSave then onSave(str) end
        return
    end
    local out = {}
    for _, c in pairs(pending) do
        out[#out + 1] = { nodeID = c.nodeID, entryID = c.entryID, spellID = c.spellID, taken = c.taken }
    end
    for _, c in ipairs(offTree) do out[#out + 1] = c end
    table.sort(out, function(a, b) return a.nodeID < b.nodeID end)
    -- Hiding clears onConfirm (dimmer OnHide), so take it first.
    local confirm = onConfirm
    Close()
    if confirm then confirm(#out > 0 and out or nil) end
end

-- Build mode widens the popup by the hero panel; other opens keep the base width.
local function SetWide(wide)
    local hero = panels[HERO_PANEL]
    if not hero then return end
    popupW = wide and (POPUP_W + PANEL_GAP + HERO_W) or POPUP_W
    popup:SetWidth(popupW)
    hero.frame:SetShown(wide)
    if not wide then LayoutPanel(hero, nil) end
end

-- Reads the build's config into the three panels and sets the footer.
local function ShowBuild()
    local b = build
    local halves, hero, heroSub = ReadTree(b.configID, b.specID)
    local classID = C_SpecializationInfo.GetClassIDFromSpecID(b.specID)
    local classInfo = classID and C_CreatureInfo.GetClassInfo(classID)
    local sub = heroSub and C_Traits.GetSubTreeInfo(b.configID, heroSub)
    b.heroCur = sub and sub.traitCurrencyID
    panels[CLASS_HALF].label:SetText(classInfo and classInfo.className or "")
    panels[SPEC_HALF].label:SetText(b.tb.SpecName(b.specID))
    panels[HERO_PANEL].label:SetText(sub and sub.name or "")
    LayoutPanel(panels[CLASS_HALF], halves and halves[CLASS_HALF])
    LayoutPanel(panels[SPEC_HALF], halves and halves[SPEC_HALF])
    LayoutPanel(panels[HERO_PANEL], hero)
    local editing = b.editing
    popup._saveBtn:SetShown(editing)
    popup._editBtn:SetShown(not editing and b.onSave ~= nil and b.specID == b.tb.CurrentSpecID())
    popup._cancelBtn._label:SetText(editing and EllesmereUI.L("Cancel") or EllesmereUI.L("Close"))
    hintFS:SetText(editing and EllesmereUI.L("Left-click a talent to learn it, right-click to unlearn it. Your talents in game do not change.") or "")
    RepaintAll()
    UpdateStatus()
end

-- Staged picks on the live tree are dropped when the edit closes, so ask first.
StartEdit = function(confirmed)
    local b = build
    if not b then return end
    local active = C_ClassTalents.GetActiveConfigID()
    if not confirmed and active and C_Traits.ConfigHasStagedChanges(active) then
        return EllesmereUI:ShowConfirmPopup({
            title = "Talent Builds",
            message = EllesmereUI.L("Your unapplied talent changes will be lost."),
            confirmText = "Edit",
            onConfirm = function() if build == b then StartEdit(true) end end,
        })
    end
    local configID, err = active, ERR_NOT_IN_COMBAT
    if b.str then
        configID, err = b.tb.Stage(b.str)
    elseif InCombatLockdown() then
        configID = nil
    end
    if not configID then return b.tb.Tell(false, err or LOADOUT_ERROR_IMPORT_FAILED) end
    b.configID, b.editing = configID, true
    combatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
    ShowBuild()
end

local function Build()
    if popup then return end
    -- Dimmer scaled by the panel scale, the popup by its bump (the sibling CDM popups'
    -- density), and registered so the Panel Scale slider rescales it. Clamped: the
    -- trees side by side are wide, and the dimmer eats every click behind it, so an
    -- overflowing popup would strand its buttons off-screen.
    dimmer, popup = EllesmereUI.BuildPopupShell("EUI_TalentConditions", {
        w = POPUP_W, h = POPUP_H, bump = POPUP_BUMP, dimAlpha = 0.25, clamp = true,
        onEscape = Close, onDimmerDown = Close,
    })
    dimmer:Hide()
    EllesmereUI._popupFrames[#EllesmereUI._popupFrames + 1] = { popup = popup, dimmer = dimmer }

    titleFS = popup:CreateFontString(nil, "OVERLAY")
    SetTCFont(titleFS, 16)
    titleFS:SetPoint("TOP", popup, "TOP", 0, -16)
    titleFS:SetTextColor(1, 1, 1, 1)

    hintFS = popup:CreateFontString(nil, "OVERLAY")
    SetTCFont(hintFS, 11)
    hintFS:SetPoint("TOP", titleFS, "BOTTOM", 0, -6)
    hintFS:SetTextColor(0.7, 0.7, 0.7, 0.85)

    for i = 1, PANELS do MakePanel(i, PANEL_W) end
    if not EllesmereUI.IS_FOREVER then MakePanel(HERO_PANEL, HERO_W) end

    offFrame = CreateFrame("Frame", nil, popup)
    offFrame:SetPoint("TOPLEFT", popup, "TOPLEFT", SIDE_PAD, -(HEADER_H + PANEL_H + OFF_PAD))
    offFrame:SetWidth(POPUP_W - SIDE_PAD * 2)
    offFrame:Hide()
    local offLabel = offFrame:CreateFontString(nil, "OVERLAY")
    SetTCFont(offLabel, 11)
    offLabel:SetPoint("TOPLEFT", offFrame, "TOPLEFT", 0, -2)
    offLabel:SetTextColor(0.7, 0.7, 0.7, 0.85)
    offLabel:SetText(EllesmereUI.L("Conditions on talents not shown above (they still apply):"))

    local ar, ag, ab = EllesmereUI.GetAccentColor()
    local saveBtn = EllesmereUI.MakeActionButton(popup, fontPath, EllesmereUI.L("Save"), ar, ag, ab, { w = BTN_W })
    saveBtn:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -SIDE_PAD, BTN_BOTTOM)
    saveBtn:SetScript("OnClick", Commit)
    popup._saveBtn = saveBtn
    KeepButtonLabel(saveBtn)

    local cancelBtn = EllesmereUI.MakeActionButton(popup, fontPath, EllesmereUI.L("Cancel"), 1, 1, 1,
        { w = BTN_W, secondary = true, hoverA = 0.8 })
    cancelBtn:SetPoint("RIGHT", saveBtn, "LEFT", -BTN_GAP, 0)
    cancelBtn:SetScript("OnClick", Close)
    popup._cancelBtn = cancelBtn
    KeepButtonLabel(cancelBtn)

    local clearBtn = EllesmereUI.MakeActionButton(popup, fontPath, EllesmereUI.L("Clear All"), 1, 1, 1,
        { w = BTN_W, secondary = true, hoverA = 0.8 })
    clearBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -BTN_GAP, 0)
    clearBtn:SetScript("OnClick", function()
        wipe(pending)
        wipe(offTree)
        LayoutOffTree()
        RepaintAll()
        UpdateStatus()
    end)
    popup._clearBtn = clearBtn
    KeepButtonLabel(clearBtn)

    local editBtn = EllesmereUI.MakeActionButton(popup, fontPath, EllesmereUI.L("Edit"), ar, ag, ab, { w = BTN_W })
    editBtn:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -SIDE_PAD, BTN_BOTTOM)
    editBtn:SetScript("OnClick", function() StartEdit() end)
    editBtn:Hide()
    popup._editBtn = editBtn
    KeepButtonLabel(editBtn)

    -- Status line: left of the buttons, on their centre line.
    local statusY = BTN_BOTTOM + BTN_H / 2
    statusFS = popup:CreateFontString(nil, "OVERLAY")
    SetTCFont(statusFS, 11)
    statusFS:SetPoint("LEFT", popup, "BOTTOMLEFT", SIDE_PAD, statusY)
    statusFS:SetPoint("RIGHT", popup, "BOTTOMRIGHT", -(SIDE_PAD + 3 * BTN_W + 3 * BTN_GAP), statusY)
    statusFS:SetJustifyH("LEFT")
    statusFS:SetWordWrap(false)

    -- Hooked, not set: hide hooks the popup shell or the controller cursor put
    -- on this dimmer must survive (with none, this is its only handler).
    dimmer:HookScript("OnHide", function() onConfirm = nil; pick = nil; EndBuild() end)
    combatFrame = CreateFrame("Frame")
    combatFrame:SetScript("OnEvent", function() Close() end)
    if EllesmereUI._mainFrame then
        EllesmereUI._mainFrame:HookScript("OnHide", function() if build then Close() end end)
    end
end

-------------------------------------------------------------------------------
--  Entry point. opts: see the header.
-------------------------------------------------------------------------------
function EllesmereUI.ShowTalentConditionsPopup(opts)
    EndBuild() -- a build open ends (and rolls back) first
    UseFont(opts.fontKey)
    Build()

    texts = opts.texts
    titleFS:SetText(opts.title or "")
    hintFS:SetText(texts.hint)
    -- A pick open has nothing to save or clear: Cancel alone (Escape and a
    -- click outside close it too).
    pick = type(opts.pick) == "table" and opts.pick or nil
    popup._saveBtn:SetShown(not pick)
    popup._saveBtn:SetEnabled(true) -- a build open may have left it off
    popup._saveBtn:SetAlpha(1)
    popup._clearBtn:SetShown(not pick)
    popup._editBtn:Hide()
    popup._cancelBtn._label:SetText(EllesmereUI.L("Cancel"))
    SetWide(false)

    if EllesmereUI.IS_FOREVER then
        local trees, span = ReadForeverTrees()
        for i, panel in ipairs(panels) do
            local t = trees and trees[i]
            panel.label:SetText(t and t.name or "")
            LayoutPanel(panel, t and t.nodes, span)
        end
    else
        local halves, specName = ReadTree()
        panels[CLASS_HALF].label:SetText((UnitClass("player")) or "")
        panels[SPEC_HALF].label:SetText(specName or "")
        LayoutPanel(panels[CLASS_HALF], halves and halves[CLASS_HALF])
        LayoutPanel(panels[SPEC_HALF], halves and halves[SPEC_HALF])
    end

    -- Seed the edit copy. A condition no drawn button can show (a talent a patch
    -- removed, a choice side that no longer exists, or a second condition on one
    -- node) goes to the off-tree strip, where it stays until removed there or by
    -- Clear All.
    wipe(pending)
    wipe(offTree)
    for _, c in ipairs(type(opts.conds) == "table" and opts.conds or EMPTY) do
        if type(c) == "table" and c.nodeID then
            local copy = { nodeID = c.nodeID, entryID = c.entryID, spellID = c.spellID, taken = c.taken ~= false }
            if not pending[c.nodeID] and IsDrawn(c.nodeID, c.entryID) then
                pending[c.nodeID] = copy
            else
                offTree[#offTree + 1] = copy
            end
        end
    end

    onConfirm = opts.onConfirm
    LayoutOffTree()
    RepaintAll()
    UpdateStatus()
    EllesmereUI.PadPopupOpen(dimmer, popup, popup._cancelBtn, Close)  -- controller cursor
    dimmer:Show()
end

-------------------------------------------------------------------------------
--  Build entry point. opts: title; str (a Talent Builds string, or nil: start
--  editing the current talents); onSave(newStr) or nil (view only).
-------------------------------------------------------------------------------
function EllesmereUI.ShowTalentBuildPopup(opts)
    local tb = not EllesmereUI.IS_FOREVER and TB()
    if not tb then return end
    if dimmer and dimmer:IsShown() then Close() end
    local configID, specID
    if opts.str then
        configID, specID = tb.LoadView(opts.str)
        if not configID then return tb.Tell(false, specID or LOADOUT_ERROR_IMPORT_FAILED) end
    else
        configID, specID = C_ClassTalents.GetActiveConfigID(), tb.CurrentSpecID()
        if not (configID and specID) then return tb.Tell(false, LOADOUT_ERROR_IMPORT_FAILED) end
    end
    UseFont(opts.fontKey)
    Build()
    build = { tb = tb, str = opts.str, onSave = opts.onSave, configID = configID, specID = specID,
              treeID = C_ClassTalents.GetTraitTreeForSpec(specID), editing = false }
    titleFS:SetText(opts.title or "")
    popup._clearBtn:Hide()
    wipe(pending)
    wipe(offTree)
    SetWide(true)
    LayoutOffTree()
    ShowBuild()
    EllesmereUI.PadPopupOpen(dimmer, popup, popup._cancelBtn, Close)  -- controller cursor
    dimmer:Show()
    if not opts.str then StartEdit() end
end
