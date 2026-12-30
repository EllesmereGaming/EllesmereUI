if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end -- Forever Essentials loads on WoW Forever only
-------------------------------------------------------------------------------
--  EUI_ForeverEssentials_General_Options.lua
--  Builds the "General" page inside the Forever Essentials module: its
--  general quality of life features, one section each.
-------------------------------------------------------------------------------
if not EllesmereUI._ModuleNS["EllesmereUIForeverEssentials"] then return end  -- module disabled: no options page

-------------------------------------------------------------------------------
--  NAME FORMAT: one place for every Name Format in the suite, as two checkbox
--  dropdowns over the same module rows: a box shows that part of the name, so
--  First Name alone = first names, Last Name alone = last names, both = Full
--  Name. A name always shows, so a row's last checked box stays checked.
--  Each row is a WRITE-THROUGH MIRROR, as on the Appearance texture cards: it
--  reads and writes the module's OWN keys and calls the module's own apply, so
--  nothing is stored here and each module's page shows the same setting. A row
--  over several keys (every unit frame text; raid and party) reads checked in
--  neither while they differ, as does a module set to Abbreviated or a
--  Character Count (its own page sets those), and a click sets them all. A
--  module that is off has no row.
-------------------------------------------------------------------------------
-- A saved Name Format as a row value ("full" = Full Name), and back (nil).
local function ModeOf(v) return (v == nil or v == "full") and "full" or v end
local function Stored(v) return (v ~= "full") and v or nil end
-- One value while every input agrees, "mixed" once two differ (nil: none yet).
local function Merge(acc, m)
    if acc == nil or acc == m then return m end
    return "mixed"
end

-- The rows in page order: { text, tooltip, root (the table set writes to), get,
-- set (writes only), apply (shows it) [, disabled, disabledTooltip (the name of the setting it needs, or the
-- whole sentence with rawTooltip)] }.
local function NameFormatSources()
    local list, MNS = {}, EllesmereUI.ModuleNS

    -- Unit Frames: every text slot (the list the Unit Frames options publish).
    -- The slots that show a name on a frame of ours that is shown (its frame
    -- source, as the Unit Frames pages test it) decide what it reads; a pick
    -- sets every slot, so a text switched to a name later follows it.
    local uf = MNS("EllesmereUIUnitFrames")
    local slots = uf and uf.db and uf.UF_NAME_FORMAT_SLOTS
    if slots then
        list[#list + 1] = { text = "Unit Frames", root = function() return uf.db.profile end,
            get = function()
                local p, shown, all = uf.db.profile, nil, nil
                for i = 1, #slots do
                    local e = slots[i]
                    local s = p[e.unit]
                    if s and uf.GetUnitFrameSource(e.unit) == "eui" then
                        local m = ModeOf(s[e.format])
                        -- A power text without Custom never names, so it does
                        -- not count toward the fallback either.
                        if not e.power or s[e.content] == "custom" then all = Merge(all, m) end
                        -- A power text shows while its position is set and, under a
                        -- stock style, Hide Power Bar leaves it (ApplyPowerPercentText).
                        local powerShown = not e.power or ((s[e.power] or "none") ~= "none"
                            and not (uf.UF_Blizz() and uf.UF_IsMainSettings(s) and uf.UF_StockHidesPower(s)))
                        if uf.UF_ContentShowsName(s[e.content], s[e.custom]) and (not e.btb or s.bottomTextBar)
                           and powerShown then
                            shown = Merge(shown, m)
                        end
                    end
                end
                return shown or all or "full"
            end,
            set = function(v)
                local p, mode = uf.db.profile, Stored(v)
                for i = 1, #slots do
                    local s = p[slots[i].unit]
                    if s then s[slots[i].format] = mode end
                end
            end,
            apply = function() uf.ReloadFrames() end }
    end

    -- Raid Frames: the raid key, and the party's while its Text Display is
    -- unsynced (Raid Frames saves "full"; an unset party key reads the raid's).
    local rf = MNS("EllesmereUIRaidFrames")
    if rf and rf.db then
        local function partyOwn() return rf._IsPartySectionCustom("textDisplay") end
        list[#list + 1] = { text = "Raid & Party Frames", root = function() return rf.db.profile end,
            get = function()
                local p = rf.db.profile
                local m = ModeOf(p.nameFormat)
                if partyOwn() and p.party_nameFormat ~= nil then m = Merge(m, ModeOf(p.party_nameFormat)) end
                return m
            end,
            set = function(v)
                local p = rf.db.profile
                p.nameFormat = v
                -- A party key left from an unsync is set too, or a later unsync
                -- would bring the old value back.
                if partyOwn() or p.party_nameFormat ~= nil then p.party_nameFormat = v end
            end,
            apply = function()
                rf._BumpAbsorbGen()
                rf.ReloadFrames()
                rf.ReloadPartyFrames()
            end }
    end

    -- Nameplates: the enemy name, Target of Target and Custom slots showing a name
    -- or a target (a pick sets every slot's key, so a text moved later keeps it),
    -- then the friendly players.
    local np = MNS("EllesmereUINameplates")
    if np and np.db then
        local slotKeys, formatKey = np.textSlotKeys, {}
        for _, slot in ipairs(slotKeys) do formatKey[slot] = slot .. "NameFormat" end
        list[#list + 1] = { text = "Enemy Player Nameplates", root = function() return np.db.profile end,
            get = function()
                local p, m = np.db.profile, nil
                local nameSlot, totSlot = np.FindNameSlot(), np._npToTSlot
                if nameSlot then m = ModeOf(p[formatKey[nameSlot]]) end
                if totSlot then m = Merge(m, ModeOf(p[formatKey[totSlot]])) end
                for i = 1, #slotKeys do
                    local slot = slotKeys[i]
                    local parsed = p[slot] == "custom" and np.NP_CustomParse(slot)
                    if parsed and (parsed.has.name or parsed.has.target) then
                        m = Merge(m, ModeOf(p[formatKey[slot]]))
                    end
                end
                if not m then
                    for i = 1, #slotKeys do m = Merge(m, ModeOf(p[formatKey[slotKeys[i]]])) end
                end
                return m or "full"
            end,
            set = function(v)
                local p, mode = np.db.profile, Stored(v)
                for i = 1, #slotKeys do p[formatKey[slotKeys[i]]] = mode end
            end,
            apply = function() np.RefreshAllSettings() end }
        list[#list + 1] = { text = "Friendly Player Nameplates", root = function() return np.db.profile end,
            disabled = function() return np.db.profile.showFriendlyPlayers == false end,
            disabledTooltip = "Requires Friendly Nameplate Style set to Name Only or Nameplate", rawTooltip = true,
            get = function() return ModeOf(np.db.profile.friendlyNameFormat) end,
            set = function(v) np.db.profile.friendlyNameFormat = Stored(v) end,
            apply = function() np.NP_SyncFriendlyNameFormat() end }
    end

    -- Damage Meters: one key for every window.
    local dm = MNS("EllesmereUIDamageMeters")
    if dm and _G._EDM_DB then
        local DMCfg = dm.EDM.DB
        list[#list + 1] = { text = "Damage Meters", root = function() return DMCfg() end,
            get = function() return ModeOf(DMCfg().nameFormat) end,
            set = function(v) DMCfg().nameFormat = Stored(v) end,
            apply = function() dm.RefreshNames() end }
    end

    -- The threat meter (this module; account-wide like its other settings).
    local TM = EllesmereUI._ThreatMeter
    list[#list + 1] = { text = "Threat Meter", root = function() return TM.Cfg() end,
        tooltip = "Applies to all your characters.",
        disabled = function() return not TM.Get("enabled") end, disabledTooltip = "Threat Meter",
        get = function() return ModeOf(TM.Get("nameFormat")) end,
        set = function(v) TM.Cfg().nameFormat = Stored(v) end,
        apply = function() TM.ApplyStyle() end }
    return list
end

-- The FISHING section's listener for item names and equipment sets (built once).
local fishNames

_G._EUI_BuildForeverGeneralPage = function(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local SU, CS, CT = EllesmereUI._SpellUprank, EllesmereUI._ClassicSpellbook, EllesmereUI._ClassicTalents
    local MT = EllesmereUI._MapTravel
    local BLANK = EllesmereUI.BlankRowCfg
    local y = yOffset
    local _, h, hdr
    parent._showRowDivider = true

    ---------------------------------------------------------------------------
    --  GENERAL: Auto Uprank Spells on Bars | Classic Windows (the vanilla
    --  spellbook and talent window as one checkbox dropdown), then Most
    --  Valuable Quest Reward (EllesmereUIForeverEssentials_QuestRewards.lua) |
    --  Gathering Skill in Tooltips (EllesmereUIForeverEssentials_GatherSkill.lua;
    --  its cog: Skinning), then Auto Summon Pet | Favorites per
    --  Character, then Show Player Zones in LFG
    --  (EllesmereUIForeverEssentials_LFGZones.lua) | Sparkles
    --  (EllesmereUIForeverEssentials_LootSparkles.lua; its cog: what
    --  sparkles), then Sync Action Bars
    --  (EllesmereUIForeverEssentials_SyncActionBars.lua). Every control reads and
    --  writes its feature's own key and runs that feature's own apply.
    ---------------------------------------------------------------------------
    local QR, GS = EllesmereUI._QuestRewards, EllesmereUI._GatherSkill
    _, h = W:SectionHeader(parent, "GENERAL", y);  y = y - h

    local CW_LABEL = "Classic Windows"
    local cwItems = {
        { key = "spellbook", label = "Classic Spellbook",
          read = function() return CS.Get("enabled") end,
          write = function(v)
              CS.Cfg().enabled = v
              CS.Apply()
          end },
        { key = "talents", label = "Classic Talents",
          read = function() return CT.Get("enabled") end,
          write = function(v)
              CT.Cfg().enabled = v
              CT.Apply()
          end },
    }
    -- Global search sees row labels and tooltips only, so this row's entry,
    -- registered before the row (the index keeps the first one), carries the
    -- dropdown's names as search text; it is never shown.
    if EllesmereUI._RegisterSearchEntry then
        local words = {}
        for i = 1, #cwItems do
            local s = cwItems[i].label
            words[#words + 1] = s
            local loc = EllesmereUI.L(s)
            if loc ~= s then words[#words + 1] = loc end
        end
        local labelLoc = EllesmereUI.L(CW_LABEL)
        EllesmereUI._RegisterSearchEntry(CW_LABEL, labelLoc ~= CW_LABEL and labelLoc or nil,
            table.concat(words, " "), EllesmereUI._buildingModule, EllesmereUI._buildingPage,
            EllesmereUI._SearchSection(parent))
    end

    local generalRow
    generalRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Auto Uprank Spells on Bars",
          getValue = function() return SU.Get("enabled") end,
          setValue = function(v)
              SU.Cfg().enabled = v
              SU.Apply()
          end },
        { type = "label", text = CW_LABEL }
    );  y = y - h
    if not EllesmereUI._prebuilding then
        local rgn = generalRow._rightRegion
        local byKey = {}
        for i = 1, #cwItems do byKey[cwItems[i].key] = cwItems[i] end
        local cwDD, cwRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 210, rgn:GetFrameLevel() + 2, cwItems,
            function(key) return byKey[key].read() end,
            function(key, v) byKey[key].write(v) end, nil, nil, nil, nil, nil, { undo = true })
        EllesmereUI.PanelPP.Point(cwDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cwDD
        rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cwRefresh)
    end

    local rewardRow
    rewardRow, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Most Valuable Quest Reward",
          tooltip = "Marks the best-selling reward choice.",
          values = { none = "None", text = "Text", icon = "Icon" },
          order = { "none", "text", "icon" },
          getValue = QR.GetMode,
          setValue = function(v)
              QR.Cfg().mode = v
              QR.Apply()
          end },
        { type = "toggle", text = "Gathering Skill in Tooltips",
          tooltip = "Shows the skill a herb or ore node needs.",
          getValue = function() return GS.Get("enabled") end,
          setValue = function(v)
              GS.Cfg().enabled = v
              GS.Apply()
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end }
    );  y = y - h
    EllesmereUI.BuildInlineCog(rewardRow._rightRegion, {
        title = "Gathering Skill in Tooltips",
        rows = {
            { type = "toggle", label = "Skinning",
              get = function() return GS.Get("skinning") end,
              set = function(v)
                  GS.Cfg().skinning = v
                  GS.Apply()
              end },
        },
        disabled = function() return not GS.Get("enabled") end,
        disabledTooltip = "Gathering Skill in Tooltips",
    })

    -- Auto Summon Pet | Favorites per Character
    -- (EllesmereUIForeverEssentials_PetSummon.lua), while the Pet Journal exists.
    local PS = EllesmereUI._PetSummon
    if PS and C_PetJournal then
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Auto Summon Pet",
              tooltip = "Resummons a random favorite pet; a pet you dismiss stays away.",
              getValue = function() return PS.Get("enabled") end,
              setValue = function(v)
                  PS.Cfg().enabled = v
                  PS.Apply(v)  -- turning it on also ends an earlier dismissal
                  EllesmereUI:RefreshPage()  -- Favorites per Character's disabled state
              end },
            { type = "toggle", text = "Favorites per Character",
              tooltip = "Set them from a pet's right-click menu in the Pet Journal.",
              disabled = function() return not PS.Get("enabled") end,
              disabledTooltip = "Auto Summon Pet",
              -- This character's own setting, in the roster where the runtime reads
              -- it (EllesmereUI.CharData "petSummon"); a read makes no table.
              getValue = function()
                  local c = EllesmereUI.CharData("petSummon")
                  return c ~= nil and c.own == true
              end,
              setValue = function(v)
                  local c = EllesmereUI.CharData("petSummon", true)
                  if not c then return end
                  c.own = v or nil
                  PS.RefreshJournal()
              end }
        );  y = y - h
    end

    local LZ, LS = EllesmereUI._LFGZones, EllesmereUI._LootSparkles
    -- Turning the quest sparkle off reaches the game only after a restart.
    local function ApplySparkles()
        local held = LS.QuestHeld()
        LS.Apply()
        if held and not LS.QuestHeld() then
            EllesmereUI:ShowInfoPopup({
                title = EllesmereUI.L("Sparkles"),
                content = EllesmereUI.L("Quest items may keep sparkling until you restart the game. /reload is not enough."),
            })
        end
    end
    local function SparkleKind(key, label, tooltip)
        return { type = "toggle", label = label, tooltip = tooltip,
            get = function() return LS.Get(key) end,
            set = function(v)
                LS.Cfg()[key] = v
                ApplySparkles()
            end }
    end
    -- the game borrows the soft interact CVars under the Gamepad interface style
    local function SparkleColorKind(key, label, tooltip)
        return { type = "togglecolor", label = label, tooltip = tooltip,
            disabled = function() return EllesmereUI.PadGamepadUI() end,
            disabledTooltip = "This option does not work with the Gamepad interface style.",
            getToggle = function() return LS.KindOn(key) end,
            setToggle = function(v)
                LS.Cfg()[key] = v
                LS.Apply()
                EllesmereUI:RefreshPage()  -- the row's warning
            end,
            getColor = function() return LS.KindColor(key) end,
            setColor = function(r, g, b)
                LS.Cfg()[key .. "Color"] = { r = r, g = g, b = b }
                LS.Recolor()
            end }
    end
    local sparkleRow
    sparkleRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Show Player Zones in LFG",
          tooltip = "Shows solo players' zones in the Looking For Group list.",
          getValue = function() return LZ.Get("enabled") end,
          setValue = function(v)
              LZ.Cfg().enabled = v
              LZ.Apply()
          end },
        { type = "toggle", text = "Sparkles",
          tooltip = "Makes quest items, herbs, ore and corpses sparkle in the world, each picked in its cog.",
          getValue = function() return LS.Get("enabled") end,
          setValue = function(v)
              LS.Cfg().enabled = v
              ApplySparkles()
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end }
    );  y = y - h
    EllesmereUI.BuildInlineCog(sparkleRow._rightRegion, {
        title = "Sparkles",
        rows = {
            SparkleKind("quest", "Quest Items", "Makes lootable quest objects sparkle, like in retail."),
            SparkleColorKind("herbs", "Herbs",
                "Makes the herb your Interact key would use sparkle when you know Herbalism. Turns the game's Interact key targeting on."),
            SparkleColorKind("ore", "Ore",
                "Makes the ore vein your Interact key would use sparkle when you know Mining. Turns the game's Interact key targeting on."),
            SparkleColorKind("skin", "Skinnable Corpses",
                "Makes the corpse your Interact key would use sparkle once its loot is gone and you know Skinning; grey in reach when your skill is too low. Turns the game's Interact key targeting on."),
            SparkleColorKind("loot", "Corpses with Loot",
                "Makes the corpse your Interact key would use sparkle while it holds loot for you. Turns the game's Interact key targeting on."),
            { type = "toggle", label = "Longer Interact Reach",
              tooltip = "Sparkles show from up to 60 yards away. Your Interact key also targets anything that far, and object nameplates show that far while you move.",
              disabled = function() return EllesmereUI.PadGamepadUI() end,
              disabledTooltip = "This option does not work with the Gamepad interface style.",
              get = function() return LS.Get("reach") end,
              set = function(v)
                  LS.Cfg().reach = v
                  LS.Apply()
              end },
        },
        disabled = function() return not LS.Get("enabled") end,
        disabledTooltip = "Sparkles",
    })
    -- On the half row, not its toggle: the bubble would run off the page's edge.
    if not EllesmereUI._prebuilding then
        EllesmereUI.AttachEmptyFilterWarn(sparkleRow._rightRegion, sparkleRow._rightRegion, LS.InteractOffText(),
            function() return not LS.InteractOff() end)
    end

    local SAB = EllesmereUI._SyncActionBars
    local syncRow
    syncRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Sync Action Bars",
          tooltip = "Both talent sets keep the same action bars. Changes reach the other set only when you switch sets while this is on.",
          getValue = function() return SAB.Get("enabled") end,
          setValue = function(v)
              if v and SAB.HasDualSpec() then
                  SAB.Ask(function(which)
                      SAB.SetBaseline(which)
                      EllesmereUI._UndoDo(syncRow._leftRegion, nil, nil, SAB.Cfg, SAB.Apply, function()
                          SAB.Cfg().enabled = true
                          SAB.Apply()
                      end)
                      EllesmereUI:RefreshPage()
                  end, function() EllesmereUI:RefreshPage() end)
                  return
              end
              SAB.Cfg().enabled = v
              SAB.Apply()
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end },
        BLANK()
    );  y = y - h
    local syncBarRows = {}
    for _, bar in ipairs(SAB.BARS) do
        local key = bar.key
        syncBarRows[#syncBarRows + 1] = { type = "toggle", label = bar.label,
            get = function() return SAB.BarOn(key) end,
            set = function(v)
                local c = SAB.Cfg()
                c.off = c.off or {}
                c.off[key] = (not v) or nil
                SAB.Apply()
            end }
    end
    EllesmereUI.BuildInlineCog(syncRow._leftRegion, {
        title = "Sync Action Bars",
        rows = syncBarRows,
        disabled = function() return not SAB.Get("enabled") end,
        disabledTooltip = "Sync Action Bars",
    })

    ---------------------------------------------------------------------------
    --  NAME FORMAT (while a module with a Name Format is on)
    ---------------------------------------------------------------------------
    local sources = NameFormatSources()
    if #sources > 0 then
        _, h = W:Spacer(parent, y, 20);  y = y - h
        _, h = W:SectionHeader(parent, "NAME FORMAT", y);  y = y - h
        -- Placeholder dropdowns keep the labels, tooltips and search entries; the
        -- checkbox dropdowns replace them (DualRow only builds plain widgets).
        local function Slot(text, tooltip)
            return { type = "dropdown", text = text, tooltip = tooltip,
                values = { __placeholder = "..." }, order = { "__placeholder" },
                getValue = function() return "__placeholder" end,
                setValue = function() end }
        end
        local row
        row, h = W:DualRow(parent, y,
            Slot("First Name", "A module checked in both lists shows the full name."),
            Slot("Last Name", "A module checked in both lists shows the full name."));  y = y - h
        -- A module that is switched off stays greyed out and out of "All".
        local items = {}
        for i = 1, #sources do
            local src = sources[i]
            items[i] = { key = i, label = src.text, tooltip = src.tooltip,
                lockedFn = src.disabled, excludeFromSummaryFn = src.disabled,
                lockedTooltip = src.disabled and function()
                    if src.rawTooltip then return EllesmereUI.L(src.disabledTooltip) end
                    return EllesmereUI.DisabledTooltip(src.disabledTooltip)
                end or nil }
        end
        -- Whether a row value shows that part of the name ("mixed" shows neither box).
        local function Has(m, part) return m == part or m == "full" end
        -- Compare Profiles: one value per module, on the first half (a box alone
        -- cannot take over a name whose last box it would clear).
        rawset(row._leftRegion, "_cmpCfg", function()
            local accs = {}
            local values = { full = "Full Name", first = "First Name", last = "Last Name", abbr = "Abbreviated", mixed = "Mixed" }
            for i = 1, #sources do
                local src = sources[i]
                accs[i] = { type = "dropdown", text = src.text, values = values, order = { "full", "first", "last" },
                    getValue = src.get,
                    -- one value over several keys: undo puts each key back (cmpWhole)
                    cmpWhole = true, undoDeep = src.root, undoAfter = src.apply,
                    setValue = function(v) src.set(v); src.apply(); EllesmereUI:RefreshPage() end,
                    -- what the boxes cannot set, the module's own page does
                    cmpNoImport = function(v)
                        return v ~= "full" and v ~= "first" and v ~= "last" and "Cannot be imported" or nil
                    end }
            end
            return { type = "multi", text = "Name Format", accessors = accs }
        end)
        if not EllesmereUI._prebuilding then
            local PP = EllesmereUI.PanelPP
            local function List(rgn, part)
                local other = (part == "first") and "last" or "first"
                if rgn._control then rgn._control:Hide() end
                -- 260 wide: room for the longest row label (Friendly Player
                -- Nameplates and its translations); longer ones end in "...".
                local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 260, rgn:GetFrameLevel() + 2, items,
                    function(i) return Has(sources[i].get(), part) end,
                    function(i, on)
                        local theirs = Has(sources[i].get(), other)
                        -- A name always shows: unchecking the last box keeps it.
                        if not (on or theirs) then return end
                        sources[i].set((on and theirs) and "full" or (on and part or other))
                        sources[i].apply()
                        -- The other list reads the new value too.
                        EllesmereUI:RefreshPage()
                    end, nil, nil, nil, nil, nil, { undo = true })
                PP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
                rgn._control = dd
                rgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(refresh)
            end
            List(row._leftRegion, "first")
            List(row._rightRegion, "last")
        end
    end

    ---------------------------------------------------------------------------
    --  WORLD MAP (Fade Map While Moving | Show the Game Behind the Map, then
    --  Reveal Unexplored Areas with its color in the cog | Show Zone Levels,
    --  then Show Map Markers with its sets in the cog:
    --  EllesmereUIForeverEssentials_MapTravel.lua | Show Fishing Skill:
    --  EllesmereUIForeverEssentials_ZoneLevels.lua, then Show Waypoints in the
    --  World: EllesmereUIForeverEssentials_InGameNavigation.lua | Show Current
    --  Biome with its look in the cog: EllesmereUIForeverEssentials_Biome.lua,
    --  then Biome Gear Button alone: EllesmereUIForeverEssentials_BiomeGear.lua)
    ---------------------------------------------------------------------------
    local MR = EllesmereUI._MapReveal
    local ZL = EllesmereUI._ZoneLevels
    local function revealOff() return not MR.Get("enabled") end

    _, h = W:Spacer(parent, y, 20);  y = y - h
    _, h = W:SectionHeader(parent, "WORLD MAP", y);  y = y - h

    -- Fade Map While Moving | Show the Game Behind the Map. Runtime in
    -- EllesmereUIForeverEssentials_MapFade.lua.
    local MF = EllesmereUI._MapFade
    local function SetFade(key, v)
        MF.Cfg()[key] = v
        MF.Apply()
    end

    local fadeRow
    fadeRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Fade Map While Moving",
          getValue = function() return MF.Get("enabled") end,
          setValue = function(v) SetFade("enabled", v) end },
        { type = "toggle", text = "Show the Game Behind the Map",
          tooltip = "Lightens the black behind the maximized map.",
          getValue = function() return MF.Get("dim") end,
          setValue = function(v)
              SetFade("dim", v)
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end }
    );  y = y - h
    do
        EllesmereUI.BuildInlineCog(fadeRow._rightRegion, {
            title = "Map Background Settings",
            rows = {
                { type = "slider", label = "Opacity", min = 0, max = 100, step = 5,
                  get = function() return MF.Get("dimOpacity") end,
                  set = function(v) SetFade("dimOpacity", v) end },
                { type = "toggle", label = "Click Through",
                  get = function() return MF.Get("dimClickThrough") == true end,
                  set = function(v) SetFade("dimClickThrough", v) end },
            },
            gap = 9,
            disabled = function() return not MF.Get("dim") end,
            disabledTooltip = "Show the Game Behind the Map",
        })
    end

    local revealRow
    revealRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Reveal Unexplored Areas",
          getValue = function() return MR.Get("enabled") end,
          setValue = function(v)
              MR.Cfg().enabled = v
              MR.Apply()
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end },
        { type = "toggle", text = "Show Zone Levels",
          getValue = function() return ZL.Get("enabled") end,
          setValue = function(v)
              ZL.Cfg().enabled = v
              ZL.Apply()
          end }
    );  y = y - h

    local markersRow
    markersRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Show Map Markers",
          tooltip = "Click a marker to link it in chat.",
          getValue = function() return MT.Get("enabled") end,
          setValue = function(v)
              MT.Cfg().enabled = v
              MT.Apply()
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end },
        { type = "toggle", text = "Show Fishing Skill",
          tooltip = "Red: too low. Yellow: fish may escape. Green: none do.",
          getValue = function() return ZL.Get("fishing") end,
          setValue = function(v)
              ZL.Cfg().fishing = v
              ZL.Apply()
          end }
    );  y = y - h

    -- Show Waypoints in the World, only where the client lets it draw (Available).
    -- Runtime in EllesmereUIForeverEssentials_InGameNavigation.lua.
    local NG = EllesmereUI._InGameNavigation
    -- | Show Current Biome. Runtime in EllesmereUIForeverEssentials_Biome.lua.
    local BI = EllesmereUI._Biome
    local biomeCfg = { type = "toggle", text = "Show Current Biome",
        tooltip = "Names the biomes you are in under the minimap.",
        getValue = function() return BI.Get("enabled") end,
        setValue = function(v)
            BI.Cfg().enabled = v
            BI.Apply()
            EllesmereUI:RefreshPage()  -- the cog's disabled state
        end }
    -- Biome Gear Button. Runtime in EllesmereUIForeverEssentials_BiomeGear.lua.
    local BG = EllesmereUI._BiomeGear
    local gearCfg = { type = "toggle", text = "Biome Gear Button",
        tooltip = "A minimap button listing your biome gear and its bonuses.",
        getValue = function() return BG.Get("enabled") end,
        -- The Minimap module keeps it on its button row unless grouped there (its SUITE_UNGROUPED).
        setValue = function(v)
            BG.Cfg().enabled = v
            BG.Apply()
        end }
    local biomeRow, biomeRegion
    if NG.Available then
        biomeRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Waypoints in the World",
              tooltip = "Marks your tracked quest or map pin in the world.",
              getValue = function() return NG.Get("enabled") end,
              setValue = function(v) NG.Set(v) end },
            biomeCfg
        );  y = y - h
        biomeRegion = biomeRow._rightRegion
    else
        biomeRow, h = W:DualRow(parent, y, biomeCfg, gearCfg);  y = y - h
        biomeRegion = biomeRow._leftRegion
    end
    do
        local function Slider(label, key, min, max)
            return { type = "slider", label = label, min = min, max = max, step = 1,
                get = function() return BI.Get(key) end,
                set = function(v)
                    BI.Cfg()[key] = v
                    BI.Apply()
                end }
        end
        EllesmereUI.BuildInlineCog(biomeRegion, {
            title = "Current Biome Settings",
            rows = {
                { type = "toggle", label = "Color by Biome",
                  get = function() return BI.Get("colored") end,
                  set = function(v)
                      BI.Cfg().colored = v
                      BI.Apply()
                  end },
                Slider("Text Size", "size", 8, 20),
                Slider("X Offset", "offsetX", -200, 200),
                Slider("Y Offset", "offsetY", -300, 300),
            },
            disabled = function() return not BI.Get("enabled") end,
            disabledTooltip = "Show Current Biome",
        })
    end

    if NG.Available then
        _, h = W:DualRow(parent, y, gearCfg, BLANK());  y = y - h
    end

    do
        EllesmereUI.BuildInlineCog(revealRow._leftRegion, {
            title = "Reveal Unexplored Areas Settings",
            rows = {
                { type = "colorpicker", label = "Unexplored Color", hasAlpha = true,
                  get = function()
                      local c = MR.Get("color")
                      return c.r, c.g, c.b, c.a
                  end,
                  set = function(r, g, b, a)
                      MR.Cfg().color = { r = r, g = g, b = b, a = a or 1 }
                      MR.Apply()
                  end },
            },
            disabled = revealOff, disabledTooltip = "Reveal Unexplored Areas",
        })
    end

    -- Map Markers: one toggle; the cog picks the kinds, as the map's filter
    -- menu does, all shown until turned off.
    do
        local TIPS = {
            exits = "Arrows on zone maps point to the zone beyond.",
            flights = "Includes flight points you have not found yet.",
        }
        local rows = {}
        for _, key in ipairs(MT.Kinds) do
            rows[#rows + 1] = { type = "toggle", label = MT.Labels[key], tooltip = TIPS[key],
                get = function() return MT.Want(key) end,
                set = function(v)
                    MT.Cfg()[key] = v
                    MT.Apply()
                end }
        end
        EllesmereUI.BuildInlineCog(markersRow._leftRegion, {
            title = "Map Markers",
            rows = rows,
            disabled = function() return not MT.Get("enabled") end,
            disabledTooltip = "Show Map Markers",
        })
    end

    ---------------------------------------------------------------------------
    --  SIMPLIFIED STATS (item tooltips)
    ---------------------------------------------------------------------------
    local SS = EllesmereUI._SimplifiedStats
    if SS then
        local function Set(k, v)
            SS.Cfg()[k] = v
            EllesmereUI:RefreshPage()  -- update the dependent rows' disabled state
        end
        local function shortenOff() return not SS.Get("shorten") end
        local function colorsOff() return not SS.Get("colors") end

        _, h = W:Spacer(parent, y, 20);  y = y - h
        _, h = W:SectionHeader(parent, "SIMPLIFIED STATS", y);  y = y - h

        -- Shorten Equip Lines | Color Stats
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Shorten Equip Lines",
              tooltip = "Turns Equip: and Set: lines into +X Stat.",
              getValue = function() return SS.Get("shorten") end,
              setValue = function(v) Set("shorten", v) end },
            { type = "toggle", text = "Color Stats",
              getValue = function() return SS.Get("colors") end,
              setValue = function(v) Set("colors", v) end }
        );  y = y - h

        -- Merge Equal Spell Power | Number Color
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Merge Equal Spell Power",
              tooltip = "Equal damage and healing show as one line.",
              disabled = shortenOff, disabledTooltip = "Shorten Equip Lines",
              getValue = function() return SS.Get("merge") end,
              setValue = function(v) Set("merge", v) end },
            { type = "dropdown", text = "Number Color",
              disabled = colorsOff, disabledTooltip = "Color Stats",
              values = { signed = "Green / Red", stat = "Stat Color", line = "Line Color" },
              order = { "signed", "stat", "line" },
              getValue = function() return SS.Get("numColor") end,
              setValue = function(v) SS.Cfg().numColor = (v ~= "signed") and v or nil end }
        );  y = y - h
    end

    ---------------------------------------------------------------------------
    --  ACTIVE STANCE, FORM, ASPECT & AURA
    ---------------------------------------------------------------------------
    local AF = EllesmereUI._ActiveForm
    if AF then
        local function afOff() return not AF.Get("enabled") end
        local function AFSet(key, v)
            AF.Cfg()[key] = v
            AF.Apply()
        end
        local _, classFile = UnitClass("player")
        local label = classFile == "WARRIOR" and "Show Current Stance"
            or classFile == "DRUID" and "Show Current Form"
            or classFile == "PALADIN" and "Show Current Aura"
            or classFile == "HUNTER" and "Show Current Aspect"
            or "Show Current Stance / Form"

        _, h = W:Spacer(parent, y, 20);  y = y - h
        hdr, h = W:SectionHeader(parent, "ACTIVE STANCE, FORM, ASPECT & AURA", y);  y = y - h
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_ActiveForm", disabled = afOff, disabledTooltip = label })

        _, h = EllesmereUI.BuildVisibilityRow(W, parent, y, {
            leftCfg = { type = "toggle", text = label,
                getValue = function() return not afOff() end,
                setValue = EllesmereUI.SectionToggleSetValue(function(v) AFSet("enabled", v) end) },
            -- The table exists once it was turned on, and the row is greyed out
            -- while it is off, so viewing the page saves nothing.
            getStore = function() return afOff() and AF.Read() or AF.Cfg() end,
            caps = { partyIncludesRaid = false, luaDragonriding = true, noMouseover = true },
            disabledFn = afOff, disabledTooltip = label,
            onChanged = EllesmereUI.RequestVisibilityUpdate,
            onOptionChanged = EllesmereUI.RequestVisibilityUpdate,
        });  y = y - h

        if not afOff() then
            -- Icon Size | Icon Zoom
            _, h = W:DualRow(parent, y,
                { type = "slider", text = "Icon Size",
                  min = 16, max = 96, step = 1, isPercent = false,
                  getValue = function() return AF.Get("iconSize") end,
                  setValue = function(v) AFSet("iconSize", v) end },
                { type = "slider", text = "Icon Zoom",
                  min = 0, max = 25, step = 1, isPercent = false,
                  getValue = function() return AF.Get("zoom") end,
                  setValue = function(v) AFSet("zoom", v) end }
            );  y = y - h

            -- Border Style | Border Size (+ color swatch)
            local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
            local borderRow
            borderRow, h = W:DualRow(parent, y,
                { type = "dropdown", text = "Border Style", undoDeep = AF.Cfg, undoAfter = AF.Apply,
                  values = texValues, order = texOrder,
                  getValue = function() return AF.Get("borderTexture") end,
                  setValue = function(v)
                      local c = AF.Cfg()
                      c.borderTexture = v
                      c.borderTextureOffset, c.borderTextureOffsetY = nil, nil
                      local color = EllesmereUI.GetBorderStyleSelectDefaults(v)
                      c.borderR, c.borderG, c.borderB, c.borderA = color.r, color.g, color.b, 1
                      local defaultSize = EllesmereUI.GetBorderDefaultSize(nil, v)
                      if defaultSize then c.borderSize = defaultSize end
                      if c.borderSizePx then c.borderSizePx = false end
                      AF.Apply()
                      -- Rebuild: the offset row follows the Solid / textured pick.
                      EllesmereUI:RefreshPage(true)
                  end },
                EllesmereUI.BorderPxSliderCfg{
                  text = "Border Size",
                  getStep = function() return AF.Get("borderSize") end,
                  setStep = function(v) AF.Cfg().borderSize = v end,
                  getTex = function() return AF.Get("borderTexture") end,
                  getPx = function() return AF.Read().borderSizePx end,
                  setPx = function(v) AF.Cfg().borderSizePx = v end,
                  apply = AF.Apply }
            );  y = y - h

            local borderColorGet = function()
                return AF.Get("borderR"), AF.Get("borderG"), AF.Get("borderB"), AF.Get("borderA")
            end
            local borderColorSet = function(r, g, b, a)
                local c = AF.Cfg()
                c.borderR, c.borderG, c.borderB, c.borderA = r, g, b, a or 1
                AF.Apply()
            end
            EllesmereUI.PrebuildSwatchCapture(borderRow._rightRegion, borderColorGet, borderColorSet, true)
            if not EllesmereUI._prebuilding then
                local rgn = borderRow._rightRegion
                local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 5,
                    borderColorGet,
                    borderColorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
                swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -12, 0)
                rgn._lastInline = swatch
                EllesmereUI.RegisterWidgetRefresh(updateSwatch)
            end

            -- Width | Height Offset: only while a textured style is selected.
            local texKey = AF.Get("borderTexture")
            if texKey ~= "" and texKey ~= "solid" then
                local offL, offR = EllesmereUI.BorderOffsetRowCfgs{
                    getTex = function() return AF.Get("borderTexture") end,
                    getStep = function() return AF.Get("borderSize") end,
                    getSizeKey = function() return AF.Get("borderSize") end,
                    getPx = function() return AF.Read().borderSizePx end,
                    getX = function() return AF.Read().borderTextureOffset end,
                    setX = function(v) AF.Cfg().borderTextureOffset = v end,
                    getY = function() return AF.Read().borderTextureOffsetY end,
                    setY = function(v) AF.Cfg().borderTextureOffsetY = v end,
                    apply = AF.Apply,
                }
                _, h = W:DualRow(parent, y, offL, offR);  y = y - h
            end

            _, h = W:DualRow(parent, y,
                { type = "slider", text = "Opacity",
                  min = 5, max = 100, step = 1, isPercent = false,
                  getValue = function() return AF.Get("opacity") end,
                  setValue = function(v) AFSet("opacity", v) end },
                BLANK()
            );  y = y - h
        end
    end

    ---------------------------------------------------------------------------
    --  JUNK ITEMS (the rows after the toggle are built while the window is
    --  on; the toggle rebuilds the page)
    ---------------------------------------------------------------------------
    local JI = EllesmereUI._JunkItems
    local function junkOff() return not JI.Get("enabled") end
    -- Every write re-applies the window.
    local function JunkSet(key, v)
        JI.Cfg()[key] = v
        JI.Apply()
    end
    local function ClearJunkExclusions()
        EllesmereUI:ShowConfirmPopup({
            title       = EllesmereUI.L("Clear Excluded Items"),
            message     = EllesmereUI.L("Every item you middle-clicked away can show in the Junk Items window again."),
            confirmText = EllesmereUI.L("Clear"),
            cancelText  = CANCEL,
            onConfirm   = JI.ClearExclusions,
        })
    end

    _, h = W:Spacer(parent, y, 20);  y = y - h
    hdr, h = W:SectionHeader(parent, "JUNK ITEMS", y);  y = y - h
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_JunkList", disabled = junkOff, disabledTooltip = "Junk Items Window" })

    _, h = EllesmereUI.BuildVisibilityRow(W, parent, y, {
        leftCfg = { type = "toggle", text = "Enable Junk Items Window",
            tooltip = "Shows your cheapest junk in a small window.",
            getValue = function() return not junkOff() end,
            setValue = EllesmereUI.SectionToggleSetValue(function(v) JunkSet("enabled", v) end) },
        -- The window's table exists once it was turned on, and the row is
        -- greyed out while it is off, so viewing the page saves nothing.
        getStore = function() return junkOff() and JI.Read() or JI.Cfg() end,
        legacyKey = "visibility",
        caps = { partyIncludesRaid = false, luaDragonriding = true, noMouseover = true },
        disabledFn = junkOff, disabledTooltip = "Junk Items Window",
        onChanged = EllesmereUI.RequestVisibilityUpdate,
        onOptionChanged = EllesmereUI.RequestVisibilityUpdate,
    });  y = y - h

    if not junkOff() then
        -- Rare and better are never junk by quality (and need DELETE typed), so
        -- both lists stop at Uncommon.
        local qualityValues, qualityOrder = _G._EUI_ItemQualityValues(Enum.ItemQuality.Uncommon)

        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Items Shown",
              min = 1, max = 6, step = 1, isPercent = false,
              getValue = function() return JI.Get("itemCount") end,
              setValue = function(v) JunkSet("itemCount", v) end },
            { type = "dropdown", text = "Maximum Quality",
              values = qualityValues, order = qualityOrder,
              -- Bags holds the junk marks; a standalone lists by quality alone.
              tooltip = not EllesmereUI._IS_STANDALONE and "Better items show only if marked as junk in Bags." or nil,
              getValue = function() return tostring(JI.Get("maxQuality")) end,
              setValue = function(v) JunkSet("maxQuality", tonumber(v)) end }
        );  y = y - h

        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Delete Without Confirming",
              values = qualityValues, order = qualityOrder,
              tooltip = "Ctrl + Left Click deletes these at once; better items need a second click.",
              getValue = function() return tostring(JI.Get("oneClickQuality")) end,
              setValue = function(v) JunkSet("oneClickQuality", tonumber(v)) end },
            { type = "labeledButton", text = "Excluded Items", buttonText = "Clear", width = 90,
              tooltip = "Restores items you middle-clicked away.",
              onClick = ClearJunkExclusions }
        );  y = y - h

        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Icon Size",
              min = 16, max = 64, step = 1, isPercent = false,
              getValue = function() return JI.Get("iconSize") end,
              setValue = function(v) JunkSet("iconSize", v) end },
            { type = "slider", text = "Icon Spacing",
              tooltip = "Prices that don't fit show only their largest coin.",
              min = 0, max = 30, step = 1, isPercent = false,
              getValue = function() return JI.Get("iconSpacing") end,
              setValue = function(v) JunkSet("iconSpacing", v) end }
        );  y = y - h

        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Price Position",
              values = { bottom = "Below Icon", top = "Above Icon" },
              order = { "bottom", "top" },
              getValue = function() return JI.Get("priceSide") end,
              setValue = function(v) JunkSet("priceSide", v) end },
            { type = "toggle", text = "Show Empty Bag Slots",
              tooltip = "Shows free and total bag slots as the title.",
              getValue = function() return JI.Get("showFreeSlots") == true end,
              setValue = function(v) JunkSet("showFreeSlots", v) end }
        );  y = y - h

        local FE = EllesmereUI._ModuleNS["EllesmereUIForeverEssentials"]
        local function noPriceAddon()
            return not (FE.PriceSourceLoaded("AUCTIONATOR") or FE.PriceSourceLoaded("BBB"))
        end
        -- Only Show When Bag Space Is Low (its threshold in the cog) | Use Auction Prices (its addon in the cog)
        local lowRow
        lowRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Only Show When Bag Space Is Low",
              getValue = function() return JI.Get("onlyLowBagSpace") == true end,
              setValue = function(v)
                  JunkSet("onlyLowBagSpace", v)
                  EllesmereUI:RefreshPage()  -- the cog's disabled state
              end },
            { type = "toggle", text = "Use Auction Prices",
              disabled = noPriceAddon,
              disabledTooltip = "This option requires Auctionator or BootyBayBroker to be loaded.",
              getValue = function() return JI.Get("auctionPrices") == true end,
              setValue = function(v)
                  JunkSet("auctionPrices", v)
                  EllesmereUI:RefreshPage()  -- the cog's disabled state
              end }
        );  y = y - h
        do
            EllesmereUI.BuildInlineCog(lowRow._rightRegion, {
                title = "Use Auction Prices",
                disabled = function() return noPriceAddon() or JI.Get("auctionPrices") ~= true end,
                disabledTooltip = "Use Auction Prices",
                rows = {
                    { type = "dropdown", label = "Price Source",
                      values = FE.PRICE_SOURCES, order = FE.PRICE_SOURCE_ORDER,
                      get = function() return FE.PriceSource(JI.Get("priceSource")) end,
                      set = function(v) JunkSet("priceSource", v) end,
                      itemDisabled = function(v) return not FE.PriceSourceLoaded(v) end },
                },
            })
            EllesmereUI.BuildInlineCog(lowRow._leftRegion, {
                title = "Only Show When Bag Space Is Low",
                disabled = function() return JI.Get("onlyLowBagSpace") ~= true end,
                disabledTooltip = "Only Show When Bag Space Is Low",
                rows = {
                    { type = "slider", label = "Free-Slot Threshold", min = 1, max = 100, step = 1,
                      tooltip = "Counts regular bag slots only.",
                      get = function() return JI.Get("freeSlotThreshold") end,
                      set = function(v) JunkSet("freeSlotThreshold", v) end },
                },
            })
        end
    end

    ---------------------------------------------------------------------------
    --  RESTOCK AT VENDORS (EllesmereUIForeverEssentials_Restock.lua): the
    --  switch | Gold per Visit, then one row per good of your class (buy it |
    --  Keep in Bags), built while the switch is on (it rebuilds the page).
    ---------------------------------------------------------------------------
    local RS = EllesmereUI._Restock
    local function restockOff() return not RS.Get("enabled") end

    _, h = W:Spacer(parent, y, 20);  y = y - h
    _, h = W:SectionHeader(parent, "RESTOCK AT VENDORS", y);  y = y - h

    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Restock at Vendors",
          tooltip = "Buys class reagents, water and ammo when you open a vendor. Hold Shift to skip.",
          getValue = function() return not restockOff() end,
          setValue = EllesmereUI.SectionToggleSetValue(function(v)
              RS.Cfg().enabled = v
              RS.Apply()
          end) },
        { type = "slider", text = "Gold per Visit",
          tooltip = "The most one vendor visit spends.",
          min = 1, max = 200, step = 1, isPercent = false,
          disabled = restockOff, disabledTooltip = "Restock at Vendors",
          getValue = function() return RS.Get("maxSpend") end,
          setValue = function(v) RS.Cfg().maxSpend = v end }
    );  y = y - h

    if not restockOff() then
        local goods, class = RS.ClassGoods()
        local className = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class
        local classTip = EllesmereUI.Lf("Each class has its own list. This one is for %s.", className)
        local TIPS = {
            water = EllesmereUI.L("Buys the best water your level can use. Conjured water counts.") .. "\n" .. classTip,
            ammo = EllesmereUI.L("Buys the best arrows or bullets for your equipped weapon.") .. "\n" .. classTip,
        }
        for _, entry in ipairs(goods) do
            -- No Ammo row while the game uses no ammo.
            if entry.key ~= "ammo" or RS.AmmoUsed() then
                local name = RS.Name(entry)
                local goodRow
                goodRow, h = W:DualRow(parent, y,
                    { type = "toggle", text = name,
                      tooltip = TIPS[entry.key] or classTip,
                      getValue = function() return RS.Wanted(class, entry) end,
                      setValue = function(v)
                          RS.SetEntry(class, entry, "on", v)
                          EllesmereUI:RefreshPage()  -- Keep in Bags' and the cog's disabled state
                      end },
                    { type = "slider", text = "Keep in Bags",
                      tooltip = "Buys up to this many.",
                      min = entry.step, max = entry.max, step = entry.step, isPercent = false,
                      disabled = function() return not RS.Wanted(class, entry) end,
                      disabledTooltip = name,
                      getValue = function() return RS.Keep(class, entry) end,
                      setValue = function(v) RS.SetEntry(class, entry, "keep", v) end }
                );  y = y - h
                if entry.key == "water" or entry.key == "ammo" then
                    EllesmereUI.BuildInlineCog(goodRow._leftRegion, {
                        title = name,
                        rows = {
                            { type = "toggle", label = "Best Rank Only",
                              tooltip = "Buys only your level's best rank and ignores lower ones.",
                              get = function() return RS.BestOnly(class, entry) end,
                              set = function(v) RS.SetEntry(class, entry, "best", v) end },
                        },
                        disabled = function() return not RS.Wanted(class, entry) end,
                        disabledTooltip = name,
                    })
                end
            end
        end
    end

    ---------------------------------------------------------------------------
    --  FISHING (EllesmereUIForeverEssentials_Fishing.lua)
    ---------------------------------------------------------------------------
    local FI = EllesmereUI._Fishing
    local function SetFish(key, v)
        FI.Cfg()[key] = v
        FI.Apply()
    end

    -- A Fishing Key set before Fishing Mode existed still casts on its own; it keeps its own controls.
    local legacy = FI.Legacy()

    _, h = W:Spacer(parent, y, 20);  y = y - h
    hdr, h = W:SectionHeader(parent, "FISHING", y);  y = y - h
    -- The Bobber Indicator's mover exists while the indicator can show; the button names what's missing.
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_FishingBobber",
        disabled = function() return not FI.IndicatorOn() end,
        disabledTooltip = function()
            if not FI.Legacy() and FI.Get("fishingKey") == nil then return "Fishing Keybind" end
            if FI.Solo() and not FI.Get("reel") then return "Reel In With the Key" end
            return "Bobber Indicator"
        end })

    local function fishRow(label, tooltip, key)
        return { type = "toggle", label = label, tooltip = tooltip,
            get = function() return FI.Get(key) end,
            set = function(v) SetFish(key, v) end }
    end
    -- Leaving or entering the old single key changes the labels: rebuild then.
    local function SetKey(key, v)
        if key == "fishingKey" or not legacy then FI.Cfg().modeConfigured = true end
        SetFish(key, v)
        EllesmereUI:RefreshPage(FI.Legacy() ~= legacy)
    end

    -- The cast key's rows: the Fishing Key's cog, or the Fishing Keybind's
    -- (where Reel In and Equip Pole apply while it fishes alone).
    local indicatorRow = fishRow("Bobber Indicator", "Shows if the key will reel in. Move it in Unlock Mode.", "indicator")
    local equipTip = "Equips your best pole first when none is in hand. Off: the key only casts."

    local modeRow
    modeRow, h = W:DualRow(parent, y,
        legacy and { type = "label", text = "Fishing Key",
          tooltip = "Casts your line, equipping your best pole first." }
        or { type = "label", text = "Toggle Fishing Mode",
          tooltip = "Optional: swaps your fishing gear on and off; while bound, the Fishing Keybind fishes only in Fishing Mode." },
        { type = "toggle", text = "Fishing Sounds",
          tooltip = "Boosts sound and lowers music while you fish, even in the background.",
          getValue = function() return FI.Get("sound") end,
          setValue = function(v) SetFish("sound", v) end }
    );  y = y - h
    do
        local rgn = modeRow._leftRegion
        local kbBtn
        if not EllesmereUI._prebuilding then
        local refresh
        kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
            w = 140, h = 30, font = 13, wheel = true, mouse = true,
            get = function() return FI.Get("key") end,
            set = function(v) SetKey("key", v) end,
            tooltip = "Left-click, then press a key or scroll.\nRight-click to unbind.",
        })
        EllesmereUI.PanelPP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -20, 0)
        EllesmereUI.RegisterWidgetRefresh(refresh)
        end

        -- A label half has no control: the cog sits left of the keybind
        -- button, which also bounds the label.
        EllesmereUI.BuildInlineCog(rgn, legacy and {
            title = "Fishing Key",
            rows = {
                fishRow("Reel In With the Key", nil, "reel"),
                indicatorRow,
                fishRow("Equip Pole", equipTip, "equip"),
            },
            anchorTo = kbBtn,
            disabled = function() return FI.Get("key") == nil end,
            disabledTooltip = "Fishing Key",
        } or {
            title = "Toggle Fishing Mode",
            rows = {
                fishRow("Swap Weapons in Combat", "Puts your weapons on when combat starts and the fishing pole back on after it.", "combatWeapons"),
            },
            anchorTo = kbBtn,
            disabled = function() return FI.Get("key") == nil end,
            disabledTooltip = "Toggle Fishing Mode",
        })

        EllesmereUI.BuildInlineCog(modeRow._rightRegion, {
            title = "Fishing Sounds",
            rows = { fishRow("Include Master", "Set master volume to 100% while fishing and restore it afterward.", "soundMaster") },
            disabled = function() return not FI.Get("sound") end,
            disabledTooltip = "Fishing Sounds",
        })
    end

    local keyRow
    keyRow, h = W:DualRow(parent, y,
        legacy and { type = "label", text = "Fishing Keybind",
          tooltip = "Setting it turns on Fishing Mode: the Fishing Key above becomes the mode's toggle." }
        or { type = "label", text = "Fishing Keybind",
          tooltip = "Fishes anywhere, or only in Fishing Mode while Toggle Fishing Mode is bound." },
        { type = "toggle", text = "Double-Click to Cast",
          tooltip = "Double right-click the world to cast.",
          disabled = function() return EllesmereUI.PadGamepadUI() end,
          disabledTooltip = "This option does not work with the Gamepad interface style.",
          getValue = function() return FI.Get("doubleClick") end,
          setValue = function(v)
              SetFish("doubleClick", v)
              EllesmereUI:RefreshPage()
          end }
    ); y = y - h
    local fishBtn
    if not EllesmereUI._prebuilding then
        local refresh
        fishBtn, refresh = EllesmereUI.BuildKeybindButton(keyRow._leftRegion, {
            w = 140, h = 30, font = 13, wheel = true, mouse = true,
            get = function() return FI.Get("fishingKey") end,
            set = function(v) SetKey("fishingKey", v) end,
            tooltip = "Left-click, then press a key or scroll.\nRight-click to unbind.",
        })
        EllesmereUI.PanelPP.Point(fishBtn, "RIGHT", keyRow._leftRegion, "RIGHT", -20, 0)
        EllesmereUI.RegisterWidgetRefresh(refresh)
    end
    if not legacy then
        -- Fishing Mode reels in and puts the pole on itself: these two apply
        -- while the key fishes alone (no toggle key bound).
        local function ModeOwnsKey() return FI.Get("key") ~= nil end
        local MODE_TIP = "This option does not apply while Toggle Fishing Mode is bound."
        local reelRow = fishRow("Reel In With the Key", nil, "reel")
        reelRow.disabled, reelRow.disabledTooltip = ModeOwnsKey, MODE_TIP
        local equipRow = fishRow("Equip Pole", equipTip, "equip")
        equipRow.disabled, equipRow.disabledTooltip = ModeOwnsKey, MODE_TIP
        EllesmereUI.BuildInlineCog(keyRow._leftRegion, {
            title = "Fishing Keybind",
            rows = { reelRow, indicatorRow, equipRow },
            anchorTo = fishBtn,
            disabled = function() return FI.Get("fishingKey") == nil end,
            disabledTooltip = "Fishing Keybind",
        })
    end

    -- Item and set names come from the game: filled again once names load or the sets change.
    local pickers = {}
    local function Picker(fill)
        local values, order = { _noLoc = true }, {}
        local picker = { values = values, order = order }
        function picker.Update()
            local sig = fill(values, order)
            if sig == picker.sig then return end
            picker.sig = sig
            if picker.btn and picker.btn._invalidateMenu then picker.btn._invalidateMenu() end
        end
        picker.Update()
        pickers[#pickers + 1] = picker
        return picker
    end
    local SPECIAL = { best = EllesmereUI.L("Best in Bags"), none = EllesmereUI.L("None") }
    local function Reset(values, order, head)
        wipe(values); wipe(order)
        values._noLoc = true
        for i, key in ipairs(head) do
            values[key] = SPECIAL[key]
            order[i] = key
        end
    end
    local function ItemFill(list, head)
        return function(values, order)
            Reset(values, order, head)
            local sig = {}
            for _, entry in ipairs(list) do
                local item = entry[1]
                local name = C_Item.GetItemNameByID(item)
                if not name then C_Item.RequestLoadItemDataByID(item) end
                values[item] = name or ("item:" .. item)
                order[#order + 1] = item
                sig[#sig + 1] = values[item]
            end
            return table.concat(sig, "\0")
        end
    end
    local lure = Picker(ItemFill(FI.Supplies.lures, { "best", "none" }))
    local food = Picker(ItemFill(FI.Supplies.foods, { "none", "best" }))
    local sets = Picker(function(values, order)
        Reset(values, order, { "none" })
        local sig = {}
        for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs()) do
            local name = C_EquipmentSet.GetEquipmentSetInfo(id)
            if name then
                values[id] = name
                order[#order + 1] = id
                sig[#sig + 1] = id .. "=" .. name
            end
        end
        local saved = (FI.GearState() or {}).fishingSet
        if saved and not values[saved] then
            values[saved] = EllesmereUI.L("Deleted set")
            sig[#sig + 1] = "deleted"
        end
        return table.concat(sig, "\0")
    end)

    local supplyRow, setRow
    supplyRow, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Fishing Lure",
          values = lure.values, order = lure.order,
          getValue = function() return FI.Get("lureChoice") or "best" end,
          setValue = function(v)
              FI.Cfg().noLure = nil
              SetFish("lureChoice", v)
          end },
        { type = "dropdown", text = "Fishing Food",
          values = food.values, order = food.order,
          getValue = function() return FI.Get("foodChoice") or "none" end,
          setValue = function(v) SetFish("foodChoice", v) end }
    ); y = y - h

    setRow, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Fishing Equipment Set",
          values = sets.values, order = sets.order,
          getValue = function() return (FI.GearState() or {}).fishingSet or "none" end,
          setValue = function(v)
              local state = FI.GearState(true)
              state.fishingSet = v ~= "none" and v or nil
              state.fishingSetName = state.fishingSet and C_EquipmentSet.GetEquipmentSetInfo(state.fishingSet) or nil
              FI.Apply()
          end },
        BLANK()
    ); y = y - h

    if not EllesmereUI._prebuilding then
        lure.btn, food.btn = supplyRow._leftRegion._control, supplyRow._rightRegion._control
        sets.btn = setRow._leftRegion._control
        local function RefreshPickers()
            for _, picker in ipairs(pickers) do
                picker.Update()
                if picker.btn and picker.btn._refreshLabel then picker.btn._refreshLabel() end
            end
        end
        EllesmereUI.RegisterWidgetRefresh(RefreshPickers)
        -- Item names that load later and changed sets refill the lists, heard only
        -- while the page shows. One frame, carried over to each build of the page.
        if not fishNames then
            fishNames = CreateFrame("Frame")
            fishNames.wanted = {}
            for _, list in ipairs({ FI.Supplies.lures, FI.Supplies.foods }) do
                for _, entry in ipairs(list) do fishNames.wanted[entry[1]] = true end
            end
            local function Listen(self)
                if self:IsVisible() then
                    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
                    self:RegisterEvent("EQUIPMENT_SETS_CHANGED")
                    self.refresh()
                else
                    self:UnregisterAllEvents()
                end
            end
            fishNames.Listen = Listen
            fishNames:SetScript("OnShow", Listen)
            fishNames:SetScript("OnHide", Listen)
            fishNames:SetScript("OnEvent", function(self, event, itemID)
                if event == "GET_ITEM_INFO_RECEIVED" and not self.wanted[itemID] then return end
                self.refresh()
            end)
        end
        fishNames.refresh = RefreshPickers
        fishNames:SetParent(parent)
        fishNames:Show()
        fishNames:Listen()
    end

    return math.abs(y)
end
