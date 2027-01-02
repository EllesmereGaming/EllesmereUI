if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Spells.lua
--
--  Compare Profiles: the Cooldown Manager: spells, bars, Tracking Bars
--  and Bar Glows.
--  Loads after EUI_Profiles_Compare_Rows.lua; reads ns._compareInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
-- EUI_Profiles_Compare.lua or an earlier part of it failed to load.
if not I or I.broken then return end
I.broken = true

local PP = EllesmereUI.PanelPP
local L = EllesmereUI.L
local ApplyOverrides, BuildCopy, CMP_B, CMP_G = I.ApplyOverrides, I.BuildCopy, I.CMP_B, I.CMP_G
local CMP_R, FS, PS, Registry, S, SameDeep = I.CMP_R, I.FS, I.PS, I.Registry, I.S, I.SameDeep
local AccentRGB, Ghosts, HideCard, HoverTip = I.AccentRGB, I.Ghosts, I.HideCard, I.HoverTip
local PreviewRepaint, ShortName, ShowCard = I.PreviewRepaint, I.ShortName, I.ShowCard
local ShowMark, Take, CDM_FOLDER, CDM_PAGE = I.ShowMark, I.Take, I.CDM_FOLDER, I.CDM_PAGE
local RequestWalk, Spells = I.RequestWalk, I.Spells

-------------------------------------------------------------------------------
--  Cooldown Manager spells: each tracked spell's settings of a CDM bar, from
--  the CDM's own store per profile name and spec (A live, B S.spellB; the
--  current spec). Settings = own entry over the bar's "Apply to Bar" tier,
--  color channels as one row. A count circle and card on the preview
--  icon; each spell counts once in its bar (variants[key].spells).
-------------------------------------------------------------------------------
do
    local GLOW = { [0] = "None", [1] = "Pixel Glow", [2] = "Shape Glow", [3] = "Action Button Glow",
        [4] = "Auto-Cast Shine", [5] = "GCD", [6] = "Modern WoW Glow", [7] = "Classic WoW Glow" }
    local ENUMS = {
        procGlow = GLOW, activeGlow = GLOW, buffGlow = GLOW, frigidGlowStyle = GLOW, maxStacksGlow = GLOW,
        frigidGlow = { always = "Always", instance = "Only in Dungeons and Raids", combat = "Only in Combat" },
        activeSwipeMode = { custom = "CD Swipe Color", class = "CD Swipe Class Colored", none = "Hide Active State" },
        cdStateEffect = { lowerAlphaOnCD = "Lower Alpha (On CD)", hiddenOnCD = "Hidden (On CD)",
            hiddenReady = "Hidden (CD Ready)", hiddenUnusable = "Hidden (Until Usable)",
            hiddenCastable = "Hidden (Until Castable)", hiddenForm = "Hidden (Outside Form/Stance)",
            hiddenOnCDShift = "Hidden on CD (Shift Icons)", hiddenReadyShift = "Hidden CD Ready (Shift Icons)",
            hiddenUnusableShift = "Hidden Until Usable (Shift Icons)",
            hiddenCastableShift = "Hidden Until Castable (Shift Icons)",
            hiddenFormShift = "Hidden Outside Form/Stance (Shift Icons)" },
        hideCDSwipe = { reverse = "Reverse Swipe", hide = "Hide CD Swipe" },
        alwaysShow = { on = "Show", off = "Hide", missing = "Show When Missing" },
        hostedMissingVis = { hidden = "Hidden", hiddenShift = "Hidden (Shift Icons)" },
        glowColor = { class = "Class Color", custom = "Custom" },
        buffGlowColor = { class = "Class Color", custom = "Custom" },
        cdSwipeColor = { class = "Class Color", custom = "Custom", none = "None" },
        showSpecGroup = { [1] = "Primary Only", [2] = "Secondary Only" },
        buffGlowStackOperator = { lt = "Below (<)", lte = "At Most (<=)", eq = "Exactly (=)", gte = "At Least (>=)", gt = "Above (>)" },
    }
    ENUMS.cooldownTextPosition = { bottomright = "Bottom Right", bottom = "Bottom", bottomleft = "Bottom Left", left = "Left",
        topleft = "Top Left", top = "Top", topright = "Top Right", right = "Right", center = "Center" }
    ENUMS.stackCountPosition = ENUMS.cooldownTextPosition
    -- A setting's name as the icon's menu has it (SpellPicker_Options.lua); a
    -- pair is a popup's title and its row. A color goes by its stem.
    local NAMES = {
        procGlow = "Proc Glow", activeGlow = "Active State Glow", maxStacksGlow = "Max Charges Glow",
        buffGlow = "Buff Glow", glowWhenVisible = "Glow When Visible", glowColor = "Glow Effect Color",
        buffGlowColor = "Glow Effect Color", frigidGlow = "Frigid Power Glow",
        frigidGlowStyle = { "Frigid Power Glow", "Glow Style" }, frigidSoundKey = "Frigid Power Audio",
        activeSwipeMode = "Active State", activeSwipeClassColor = "CD Swipe Class Colored", activeSwipe = "CD Swipe Color",
        activeBorderEnabled = { "Active State", "Border Color" }, activeBorder = { "Active State", "Border Color" },
        cdStateEffect = "Cooldown State Effect", desatInactive = "Desaturate Inactive", desatNotActive = "Non Active State",
        noDesatOnCD = "Cooldown Saturation", noResourceTint = "Ignore Resource Cost",
        outOfRangeColoring = "Out of Range Coloring", hideCDSwipe = "Cooldown Swipe", reverseSwipe = "Reverse Swipe",
        cdSwipeColor = "Cooldown Swipe", alwaysShow = "Always Show Buff", missingShowBelow = "Also Show Below",
        hostedMissingVis = "Visibility When Missing", stanceBarHide = "Stance Bar", showSwingTimer = "Swing Timer",
        showBuffStacks = "Buff Stacks", thresholdSeconds = "Threshold Seconds", thresholdDecimals = "Threshold Decimals",
        thresholdColorEnabled = "Threshold Color", thresholdColor = "Threshold Color",
        showCooldownText = { "Duration Text", "Show Duration" }, cooldownFontSize = { "Duration Text", "Size" },
        cooldownText = { "Duration Text", "Color" }, cooldownTextPosition = { "Duration Text", "Position" },
        cooldownTextX = { "Duration Text", "X Offset" }, cooldownTextY = { "Duration Text", "Y Offset" },
        showChargeStackText = { "Stack Text and Glows", "Show Stack Text" }, stackCountSize = { "Stack Text and Glows", "Size" },
        stackCount = { "Stack Text and Glows", "Color" }, stackCountPosition = { "Stack Text and Glows", "Position" },
        stackCountX = { "Stack Text and Glows", "X Offset" }, stackCountY = { "Stack Text and Glows", "Y Offset" },
        buffGlowStackEnabled = { "Stack Text and Glows", "Glow at Stacks" },
        buffGlowStackOperator = { "Stack Text and Glows", "Comparison" },
        buffGlowStackThreshold = { "Stack Text and Glows", "Stack Count" },
        borderSize = { "Border", "Size" }, border = { "Border", "Color" },
        suppressGCD = "Suppress GCD", hideChargeText = "Hide Charge Text",
        chargeHideSwipe = "Hide Swipe (Charges)", hideRechargeEdge = "Hide Recharge Edge",
        chargeHideCdText = "Hide Duration (Charges > 0)",
        chargeHideUntilSpent = "Stay Hidden While Charges Remain",
        cdReadySoundKey = "Audio Effect on CD Ready", buffActiveSoundKey = "Audio on Buff Gain",
        buffLostSoundKey = "Audio on Buff Loss", talentConditions = "Talent Conditions",
        buffSoundOnlyInCombat = { "Buff Audio Conditions", "Only In Combat" },
        buffSoundInstanceType = { "Buff Audio Conditions", "Instance Type" },
        customIcon = "Custom Icon", showSpecGroup = "Talent Spec",
        replaceBuffID = "Replace with Buff", replaceBuffCdID = "Replace with Buff",
    }
    -- translated; a key without a name: "someNewKey" -> "Some New Key"
    local function Human(k)
        local n = NAMES[k]
        if type(n) == "table" then return EllesmereUI.Lf("%1$s: %2$s", L(n[1]), L(n[2])) end
        if n then return L(n) end
        local t = k:gsub("(%l)(%u)", "%1 %2")
        return L((t:gsub("^%l", string.upper)))
    end
    Spells.Label = Human
    local function CDM() return EllesmereUI._ModuleNS[CDM_FOLDER] end
    -- The current spec's entry of a store, by that store's own key (WoW
    -- Forever: S.specA, S.specB). The one a swap hands out (Spells.Scratch):
    -- the CDM resolves its key itself.
    local function Spec(sp)
        if type(sp) ~= "table" then return nil end
        local ns, key = CDM(), nil
        if sp == S.spellB then key = I.SpecKeyB(ns)
        else
            key = sp ~= EllesmereUI._cdmCompareSpecProfiles and S.specA
                or ns and ns.GetActiveSpecKey and ns.GetActiveSpecKey()
        end
        return key and sp[key] or nil
    end
    -- The settings key of a bar list entry, and the family store a hosted buff uses.
    local function EntryKey(ns, id)
        if type(id) ~= "number" then return id end
        local cd = ns.CdClaimMarkerToCdID and ns.CdClaimMarkerToCdID(id)
        if cd then return "c" .. cd end
        local hb = ns.HostedBuffMarkerToSpell and ns.HostedBuffMarkerToSpell(id)
        if hb then return hb, "spellSettingsBuff" end
        return id
    end
    -- Keys the CDM options clear with false where a tier would show through
    -- (SetOwn, SpellPicker_Options.lua): false renders as nil for them.
    local CLEAR = {}
    for k in ("procGlow activeGlow buffGlow frigidGlow activeSwipeMode activeSwipeClassColor alwaysShow"
        .. " reverseSwipe hideCDSwipe showSwingTimer stanceBarHide cdStateGlowStyle"
        .. " frigidGlowStyle glowColor buffGlowColor cdSwipeColor cdReadySoundKey buffActiveSoundKey"
        .. " buffLostSoundKey buffSoundOnlyInCombat buffSoundInstanceType frigidSoundKey desatInactive desatNotActive noDesatOnCD noResourceTint"
        .. " glowWhenVisible maxStacksGlow missingShowBelow suppressGCD hideChargeText chargeHideSwipe"
        .. " hideRechargeEdge chargeHideCdText chargeHideUntilSpent outOfRangeColoring hostedMissingVis activeBorderEnabled"):gmatch("%S+") do
        CLEAR[k] = true
    end
    -- Unset is on for this one: false is its Off, and true stands where a tier's
    -- Off would show through.
    local UNSET_ON = { showBuffStacks = true }
    local CDS = { cdStateEffect = true, cdStateGlow = true, cdStateGlowStyle = true,
        cdStateGlowAlpha = true, cdStateLowerAlpha = true }
    local CDS_GLOW = { pixelGlowReady = "Glow (CD Ready)", pixelGlowReadyUsable = "Glow CD Ready (Resource Aware)",
        glowOnCD = "Glow (On CD)" }
    local function ModProf(isB)
        if isB then
            -- the copy: a stored profile lacks what equals a default, also the keys of its first bars
            if S.copies[CDM_FOLDER] then return S.copies[CDM_FOLDER] end
            local a = S.bRoot and S.bRoot.addons
            return type(a) == "table" and a[CDM_FOLDER] or nil
        end
        for _, db in ipairs(Registry() or {}) do
            if db.folder == CDM_FOLDER then return db.profile end
        end
    end
    local function BarData(ns, barKey, isB)
        local p = ModProf(isB)
        local bars = type(p) == "table" and type(p.cdmBars) == "table" and p.cdmBars.bars
        for _, bd in ipairs(type(bars) == "table" and bars or {}) do
            if type(bd) == "table" and bd.key == barKey then return bd end
        end
    end
    local function OwnOf(ns, store, key)
        if type(store) ~= "table" then return nil end
        local t = store[key]
        if t ~= nil or type(key) ~= "number" or not ns.ResolveVariantValue then return t, key end
        t = ns.ResolveVariantValue(store, key)
        if type(t) ~= "table" then return nil end
        for k, v in pairs(store) do if v == t then return t, k end end
    end
    local function Flat(e)
        local t = {}
        -- an empty slot shows none of the bar's (its own: Talent Conditions)
        local tier = not e.empty
        for _, src in ipairs({ tier and e.all or false, tier and e.bar or false, e.own or false, e.cas or false }) do
            if type(src) == "table" then for k, v in pairs(src) do t[k] = v end end
        end
        for k, v in pairs(t) do
            if (v == false and CLEAR[k]) or (v == true and UNSET_ON[k]) then t[k] = nil end
        end
        return t
    end
    -- A Forever slot: { key = own spell, read = the entry the icon reads }, as
    -- the options open it (B by its stored entries: no live icon of B's).
    function Spells.RankOf(ns, RS, prof, bs, barKey, id, i, isB)
        if type(id) ~= "number" or id <= 0 then return nil end
        local store = type(prof.spellSettingsCD) == "table" and prof.spellSettingsCD or {}
        local ok, st = pcall(RS.Open, barKey, bs, store, id, i, isB and prof or nil)
        return ok and st and { key = st.own, read = st.readKey, listed = id, slot = i } or nil
    end
    -- A buff tracked since B was last used goes into B's stored order, where the
    -- module puts it on the next login; without an order: Spells.BuffOrder.
    -- Only that: the rest stays as stored (as in an order of the player's own),
    -- Spells.BuffOrder sorts both profiles alike.
    local function SettleOrder(ns, kb)
        local pb = S.spellB[kb]
        local bs = type(pb) == "table" and type(pb.barSpells) == "table" and pb.barSpells.buffs
        local order = type(bs) == "table" and bs.buffDisplayOrder
        if type(order) ~= "table" or type(order[1]) ~= "string" or not ns.ReconcileBuffDisplayOrder then return end
        local any, dirty = ns._cdmAnyBuffReplace, ns._spellOrderDirty
        local own = bs._buffDisplayOrderUserModified
        local depth = S.PushBack(function()
            ns._cdmAnyBuffReplace, ns._spellOrderDirty = any, dirty
            bs._buffDisplayOrderUserModified = own
        end)
        ns._cdmAnyBuffReplace = true   -- what it stands for is A's
        bs._buffDisplayOrderUserModified = true
        I.UnderB(ns.ReconcileBuffDisplayOrder)
        S.Unwind(depth)
    end
    -- Spells Blizzard tracks that no bar of B lists show on their default bar;
    -- the game writes them down only while a profile is in use
    -- (ns.ReseedAssignedSpellsFromLiveIcons). B's copy gets those A has written
    -- down, beside A's neighbour. Not where B hides what it does not place: a
    -- fresh import, a list from before the hidden spells.
    function Spells.FillDefaults()
        local ns = CDM()
        if not (ns and S.spellB and ns.GetActiveSpecProfiles and ns.EnumerateCDMViewerSpells and ns.FindVariantIndexInList) then return end
        -- B never used on this spec: the entry the game would start it with
        local kb = I.SpecKeyB(ns)
        if kb and kb ~= "0" and type(S.spellB[kb]) ~= "table" then
            S.spellB[kb] = EllesmereUI.StampSpecProfile({ barSpells = { buffs = {} }, _barFilterModelV6 = true })
        end
        if kb then SettleOrder(ns, kb) end
        local okA, spA = pcall(ns.GetActiveSpecProfiles)
        local pa, pb = okA and Spec(spA), Spec(S.spellB)
        local all = type(pb) == "table" and pb.barSpells
        if type(all) ~= "table" or pb._importGhostMode then return end
        local function List(p, k)
            local bs = type(p) == "table" and type(p.barSpells) == "table" and p.barSpells[k]
            return type(bs) == "table" and type(bs.assignedSpells) == "table" and bs.assignedSpells or {}
        end
        if not pb._barFilterModelV6 and (#List(pb, "cooldowns") > 0 or #List(pb, "utility") > 0) then return end
        -- (one only Bar Glows or Tracking Bars were set up on has no lists yet)
        for _, k in ipairs({ "cooldowns", "utility" }) do
            if type(all[k]) ~= "table" then all[k] = {} end
        end
        local Find = ns.FindVariantIndexInList
        local RankName = EllesmereUI.IS_FOREVER and ns.CDMRankName
        local CV = _G.C_CooldownViewer
        local function Has(p, id)
            local name = RankName and RankName(id)
            for k in pairs(type(p) == "table" and type(p.barSpells) == "table" and p.barSpells or {}) do
                local l = List(p, k)
                if Find(l, id) then return true end
                for _, x in ipairs(name and l or {}) do
                    if type(x) == "number" and x > 0 and RankName(x) == name then return true end
                end
            end
            return false
        end
        local ok, pool = pcall(ns.EnumerateCDMViewerSpells, false)
        for _, e in ipairs(ok and type(pool) == "table" and pool or {}) do
            local key = e.viewerName == "UtilityCooldownViewer" and "utility" or "cooldowns"
            -- a slot can show another spell than its own: listed by either
            local okI, info = pcall(CV and CV.GetCooldownViewerCooldownInfo, e.cdID)
            local own = okI and type(info) == "table" and info.spellID or e.sid
            if (Has(pa, e.sid) or Has(pa, own)) and not (Has(pb, e.sid) or Has(pb, own)) then
                local la, lb = List(pa, key), List(pb, key)
                all[key].assignedSpells = lb
                local at, ia = #lb + 1, Find(la, e.sid) or Find(la, own)
                if ia then
                    at = 1
                    for i = ia - 1, 1, -1 do
                        local x = Find(lb, la[i])
                        if x then at = x + 1; break end
                    end
                end
                table.insert(lb, at, ia and la[ia] or e.sid)
            end
        end
    end
    -- One side of a bar: { order = { key, ... }, eff = { [key] = entry } }.
    local function Side(ns, prof, barKey, isB)
        local out = { order = {}, eff = {} }
        local bs = prof and prof.barSpells and prof.barSpells[barKey]
        if type(bs) ~= "table" then
            if not prof or barKey ~= "buffs" then return out end
            bs = {}
        end
        local fam = ns.SettingsFamilyKey and ns.SettingsFamilyKey(barKey) or "spellSettingsCD"
        local bd = BarData(ns, barKey, isB)
        local mp = ModProf(isB)
        local cas = type(mp) == "table" and type(mp.customActiveStates) == "table" and mp.customActiveStates or nil
        local RS = EllesmereUI.IS_FOREVER and ns.CDMRankName and rawget(ns, "_cdmRankSlot")
        for i, id in ipairs(bs.assignedSpells or {}) do
            if id ~= 0 then
                local key, famOver = EntryKey(ns, id)
                local rk = RS and not famOver and fam == "spellSettingsCD" and Spells.RankOf(ns, RS, prof, bs, barKey, id, i, isB)
                if rk then key = rk.key end
                if out.eff[key] == nil then
                    out.order[#out.order + 1] = key
                    local own, ownKey = OwnOf(ns, prof[famOver or fam], key)
                    if rk then
                        ownKey = rk.read or nil
                        own = ownKey and type(prof[fam]) == "table" and prof[fam][ownKey] or nil
                        if type(own) ~= "table" then own = nil end
                    end
                    local e = { own = own, ownKey = ownKey, fam = famOver or fam, hosted = famOver ~= nil,
                        bar = not famOver and bs.barSettings or nil,
                        all = not famOver and type(bd) == "table" and bd.barSpellSettings or nil,
                        empty = ns.IsEmptySlotMarker and ns.IsEmptySlotMarker(key) or nil,
                        rank = rk and not isB and rk or nil, idx = i, id = id }
                    if type(key) == "number" and (key < 0 or (ns._myRacialsSet and ns._myRacialsSet[key])
                        or (type(bs.customSpellIDs) == "table" and bs.customSpellIDs[key])) then
                        e.casKey = ns.ResolveCustomActiveKey and ns.ResolveCustomActiveKey(key) or key
                        e.cas = cas and cas[e.casKey] or nil
                    end
                    e.flat = Flat(e)
                    out.eff[key] = e
                end
            end
        end
        if barKey == "buffs" then Spells.ViewerSide(ns, prof, bs, bd, out, isB) end
        return out
    end
    -- The default buff bar lists no spells: the buffs it shows (A's, for both
    -- profiles) with their settings, keyed as the icon menu does
    -- (ResolveBuffSettingsKey, SpellPicker_Options.lua). viewer: which of them a
    -- profile shows is the order's matter (Spells.ListSlot), not a spell's.
    -- With the buffs not learned yet, as the preview adds them (30: its MAX_PREVIEW_ICONS).
    -- order (optional): a stored order; a copy with their keys in place comes back.
    function Spells.ViewerBuffs(ns, order)
        local ok, list = pcall(ns.CollectDefaultBuffTrackEntries or function() end)
        list = ok and type(list) == "table" and list or {}
        local keys, byKey = {}, {}
        for i, e in ipairs(list) do keys[i], byKey[e.key] = e.key, e end
        if order then keys = { unpack(order) } end
        if ns.CDMO_AddUnlearnedBuffs then pcall(ns.CDMO_AddUnlearnedBuffs, keys, byKey, list, 30 - #list) end
        if order then return keys end
        local out = {}
        for i, k in ipairs(keys) do out[i] = byKey[k] end
        return out
    end
    function Spells.ViewerSide(ns, prof, bs, bd, out, isB)
        local okA, spA = pcall(ns.GetActiveSpecProfiles)
        local pa = okA and Spec(spA) or {}
        local storeA = type(pa.spellSettingsBuff) == "table" and pa.spellSettingsBuff or {}
        local store = type(prof.spellSettingsBuff) == "table" and prof.spellSettingsBuff or {}
        local held = isB and Spells.HeldBy(ns, prof, true)
        for i, v in ipairs(Spells.ViewerBuffs(ns)) do
            local ck = v.cdID and ("c" .. v.cdID)
            if ck and v.sid and not (held and held(ck)) then
                local twin = ns.IsCollidedBuffSid and ns.IsCollidedBuffSid(v.sid)
                local key = (storeA[ck] ~= nil or twin) and ck or v.sid
                if out.eff[key] == nil then
                    local own, ownKey = store[ck], ck
                    if own == nil and not twin then own, ownKey = OwnOf(ns, store, v.sid) end
                    local e = { own = type(own) == "table" and own or nil, ownKey = ownKey, fam = "spellSettingsBuff",
                        bar = bs.barSettings or nil, all = type(bd) == "table" and bd.barSpellSettings or nil,
                        idx = i, id = v.sid, cd = v.cdID, viewer = true }
                    e.flat = Flat(e)
                    out.order[#out.order + 1], out.eff[key] = key, e
                end
            end
        end
    end
    -- The Cooldown State Effect as it renders (preset icons: their own store only).
    local function CdsTable(e)
        if e.casKey then return type(e.cas) == "table" and e.cas or {} end
        local function C(t)
            local c = {}
            if type(t) == "table" then for k in pairs(CDS) do c[k] = rawget(t, k) end end
            return c
        end
        local o, b = C(e.own), C(e.bar)
        setmetatable(b, { __index = C(e.all) })
        return setmetatable(o, { __index = b })
    end
    local function Cds(ns, t)
        if not (ns.CdStateHideOf and ns.CdStateGlowOf) then return nil end
        local h, g = ns.CdStateHideOf(t), ns.CdStateGlowOf(t)
        local gm = g and ns.CD_STATE_GLOWS and ns.CD_STATE_GLOWS[g] or g
        return { h = h or nil, g = gm or nil,
            st = g and ns.CdReadyGlowStyle and ns.CdReadyGlowStyle(g, t) or nil,
            al = g and t.cdStateGlowAlpha or nil,
            la = h == "lowerAlphaOnCD" and (t.cdStateLowerAlpha or 0.5) or nil }
    end
    local function InstanceText(v)
        local labels = CDM() and CDM().CDMInstanceLabels
        return labels and labels[v or "any"] or v or EllesmereUI.L("Any")
    end
    local function Text(k, v)
        if k == "buffSoundInstanceType" then return InstanceText(v) end
        if k == "buffSoundOnlyInCombat" and not v then return EllesmereUI.L("Off") end
        if k == "replaceBuffID" or k == "replaceBuffCdID" then
            return not v and EllesmereUI.L("None") or k == "replaceBuffID" and Spells.Name(v, true) or Spells.BuffName("c" .. tostring(v), true)
        end
        if v == nil then return k == "showSpecGroup" and EllesmereUI.L("Both") or EllesmereUI.L("Default") end
        local e = ENUMS[k]
        if e and e[v] then return L(e[v]) end
        if type(v) == "string" and k:find("SoundKey$") then
            local names = CDM() and CDM().FOCUSKICK_SOUND_NAMES
            return v == "none" and EllesmereUI.L("None") or type(names) == "table" and names[v] or v
        end
        if k == "showBuffStacks" and v == false then return EllesmereUI.L("Off") end
        if v == true then return EllesmereUI.L("On") elseif v == false then return EllesmereUI.L("Off") end
        if type(v) == "number" then return (string.format("%.2f", v):gsub("%.?0+$", "")) end
        if type(v) == "table" then return EllesmereUI.L("Custom") end
        return tostring(v)
    end
    -- The settings that differ ({ part, a, b, aR.. } as the row card takes).
    -- What a bar's icons show where they set nothing of their own (the icon
    -- menu's valChanged fallbacks, SpellPicker_Options.lua).
    local BASE = { showCooldownText = true, cooldownFontSize = 12, cooldownTextPosition = "center", cooldownTextX = 0,
        cooldownTextY = 0, cooldownTextR = 1, cooldownTextG = 1, cooldownTextB = 1, showChargeStackText = true,
        stackCountSize = 11, stackCountPosition = "bottomright", stackCountX = 0, stackCountY = 0, stackCountR = 1,
        stackCountG = 1, stackCountB = 1, borderSize = 1, borderR = 0, borderG = 0, borderB = 0 }
    local function BaseOf(ns, barKey, isB)
        local copy, bd = S.copies[CDM_FOLDER], nil
        if not isB then bd = BarData(ns, barKey)
        else
            for _, x in ipairs(copy and type(copy.cdmBars) == "table" and copy.cdmBars.bars or {}) do
                if type(x) == "table" and x.key == barKey then bd = x end
            end
        end
        local t = {}
        for k, v in pairs(BASE) do
            local own = bd and bd[k]
            if own == nil then t[k] = v else t[k] = own end
        end
        return t
    end
    -- baseA, baseB (optional): BaseOf each bar. One side set to what the other
    -- shows from its bar is no difference.
    local function Diffs(a, b, baseA, baseB)
        local keys, seen, out = {}, {}, {}
        local function Eff(t, base, k)
            if t[k] == nil and base then return base[k] end
            return t[k]
        end
        for _, t in ipairs({ a, b }) do
            for k in pairs(t) do
                if type(k) == "string" and k:sub(1, 1) ~= "_" and not seen[k] and not CDS[k] then
                    seen[k] = true; keys[#keys + 1] = k
                end
            end
        end
        table.sort(keys)
        local done = {}
        for _, k in ipairs(keys) do
            local stem = k:match("^(.-)[RGBA]$")
            local isColor = stem and stem ~= "" and seen[stem .. "R"] and seen[stem .. "G"] and seen[stem .. "B"]
            if isColor then
                if not done[stem] then
                    done[stem] = true
                    local same = true
                    for _, c in ipairs({ "R", "G", "B", "A" }) do
                        local x, y = Eff(a, baseA, stem .. c), Eff(b, baseB, stem .. c)
                        if not (x == y or (type(x) == "number" and type(y) == "number" and math.abs(x - y) < 0.002)) then
                            same = false
                        end
                    end
                    if not same then
                        local function Hex(t)
                            if t[stem .. "R"] == nil then return EllesmereUI.L("Default") end
                            return string.format("#%02X%02X%02X", (t[stem .. "R"] or 0) * 255 + 0.5,
                                (t[stem .. "G"] or 0) * 255 + 0.5, (t[stem .. "B"] or 0) * 255 + 0.5)
                        end
                        out[#out + 1] = { part = Human(stem), a = Hex(a), b = Hex(b), stem = stem,
                            aR = a[stem .. "R"], aG = a[stem .. "G"], aB = a[stem .. "B"],
                            bR = b[stem .. "R"], bG = b[stem .. "G"], bB = b[stem .. "B"] }
                    end
                end
            elseif k == "replaceBuffCdID" and a.replaceBuffID ~= b.replaceBuffID then
                -- the buff's own line brings its slot along
            elseif not SameDeep(Eff(a, baseA, k), Eff(b, baseB, k)) then
                out[#out + 1] = { part = Human(k), a = Text(k, a[k]), b = Text(k, b[k]), k = k }
            end
        end
        return out
    end

    local function CdsText(t)
        if not (t and (t.h or t.g)) then return EllesmereUI.L("None") end
        local s = t.h and Text("cdStateEffect", t.h) or nil
        if t.g then
            local g = L(CDS_GLOW[t.g] or tostring(t.g))
            if t.st and GLOW[t.st] then g = g .. " (" .. L(GLOW[t.st]) .. ")" end
            s = s and (s .. " + " .. g) or g
        end
        return s
    end

    -- The spell whose picture the preview draws for sid (cd: its Cooldown
    -- Manager entry): what a talent or the spec puts in its place.
    function Spells.Art(sid, cd)
        local env = CDM() and CDM()._CDMO_OptEnv
        local ok, art = pcall(env and env.ResolveIconArt, sid, cd)
        return ok and art or sid
    end
    -- The spell of a Cooldown Manager entry, read as the preview reads it
    -- (raw: the entry's own).
    function Spells.CdSpell(cd, raw)
        local function Id(v) return type(v) == "number" and not (issecretvalue and issecretvalue(v)) and v > 0 and v or nil end
        local clean, CV = CDM() and CDM()._cdmCleanSidByCDID, _G.C_CooldownViewer
        local sid = not raw and Id(clean and clean[cd])
        if sid then return sid end
        local ok, info = pcall(CV and CV.GetCooldownViewerCooldownInfo, cd)
        info = ok and type(info) == "table" and info or {}
        return not raw and Id(info.overrideSpellID) or Id(info.spellID)
    end
    -- Named as its icon shows it. raw: the stored spell's own name (another
    -- spec's list, where this spec's replacements do not hold; Bar Glows).
    -- cd: a buff's Cooldown Manager entry, where its key is the spell.
    local function SpellName(key, raw, cd)
        if type(key) == "string" then return Spells.BuffName(key, raw) end   -- "c<id>": a Cooldown Manager entry, no spell
        if CDM() and CDM().IsEmptySlotMarker and CDM().IsEmptySlotMarker(key) then return EllesmereUI.L("Empty Slot") end
        local id = key
        local name = id and id > 0 and C_Spell and C_Spell.GetSpellName
            and (not raw and C_Spell.GetSpellName(Spells.Art(id, cd)) or C_Spell.GetSpellName(id))
        -- the CDM's item entries: -itemID (<= -100), an equipment slot (-13/-14: the item in it)
        if id and id < 0 and C_Item and C_Item.GetItemNameByID then
            local item = id <= -100 and -id or (GetInventoryItemID and GetInventoryItemID("player", -id))
            name = item and C_Item.GetItemNameByID(item)
            -- not loaded yet: asked for, so the next look has it
            if item and not name then C_Item.RequestLoadItemDataByID(item) end
            name = name or ((id == -13 or id == -14) and _G.INVTYPE_TRINKET or EllesmereUI.L("Item"))
        end
        return name or tostring(key)
    end
    Spells.Name = SpellName

    -- A bar's spells: { [key] = { name, diffs, ea, eb } } for every spell whose
    -- settings differ, or that only one profile tracks (onlyA / onlyB).
    function Spells.Bar(barKey)
        local ns = CDM()
        if not (ns and S.spellB and barKey and ns.GetActiveSpecProfiles) or barKey == Spells.GLOWS then return nil end
        local okA, spA = pcall(ns.GetActiveSpecProfiles)
        if not okA then return nil end
        local A = Side(ns, Spec(spA), barKey, false)
        local B = Side(ns, Spec(S.spellB), barKey, true)
        -- a spell each side keeps under another variant's id (WoW Forever: or
        -- another rank's) is one spell: under A's
        local buff = ns.IsBarBuffFamily and ns.IsBarBuffFamily(barKey)
        local RankName = EllesmereUI.IS_FOREVER and ns.CDMRankName
        local function One(ka, kb)
            if ns.IsVariantOf(ka, kb) then return true end
            local rn = RankName and RankName(ka)
            return rn and rn == RankName(kb) or false
        end
        for i, kb in ipairs(ns.IsVariantOf and not buff and B.order or {}) do
            if A.eff[kb] == nil and type(kb) == "number" and kb > 0 then
                for _, ka in ipairs(A.order) do
                    if type(ka) == "number" and ka > 0 and B.eff[ka] == nil and One(ka, kb) then
                        B.order[i], B.eff[ka], B.eff[kb] = ka, B.eff[kb], nil
                        -- WoW Forever: B's icon reads the own spell's entry first,
                        -- also where the menu keeps it under the bar's rank
                        local eb, st = B.eff[ka], A.eff[ka].rank and (Spec(S.spellB) or {})[B.eff[ka].fam]
                        if type(st) == "table" and type(st[ka]) == "table" then
                            -- only Replace with Buff is read under the bar's rank
                            local bar = type(eb.own) == "table" and eb.own or {}
                            eb.own, eb.ownKey = EllesmereUI.Lite.DeepCopy(st[ka]), ka
                            eb.own.replaceBuffID, eb.own.replaceBuffCdID = rawget(bar, "replaceBuffID"), rawget(bar, "replaceBuffCdID")
                            eb.flat = Flat(eb)
                        end
                        break
                    end
                end
            end
        end
        local res, n = {}, 0
        local baseA, baseB = BaseOf(ns, barKey), BaseOf(ns, barKey, true)
        for i, key in ipairs(A.order) do
            local ea, eb = A.eff[key], B.eff[key]
            if eb == nil then
                if not ea.empty and not ea.viewer then
                    res[key] = { name = SpellName(key), onlyA = true, ord = i, diffs = { { part = EllesmereUI.L("Spell"), cardPart = SpellName(key),
                        a = EllesmereUI.L("Tracked"), b = EllesmereUI.L("None"), bGone = true,
                        only = "a", onlyText = EllesmereUI.Lf("Only in '%1$s'", ShortName(S.aName)) } } }
                    n = n + 1
                end
            else
                local d = Diffs(ea.flat, eb.flat, baseA, baseB)
                local ca, cb = Cds(ns, CdsTable(ea)), Cds(ns, CdsTable(eb))
                if not SameDeep(ca, cb) then
                    d[#d + 1] = { part = EllesmereUI.L("Cooldown State Effect"), a = CdsText(ca), b = CdsText(cb), cds = true }
                end
                if #d > 0 then res[key] = { name = SpellName(key, nil, ea.cd), diffs = d, ea = ea, eb = eb, ord = i }; n = n + 1 end
            end
        end
        for i, key in ipairs(B.order) do
            if A.eff[key] == nil and not B.eff[key].empty and not B.eff[key].viewer then
                res[key] = { name = SpellName(key), onlyB = true, ord = #A.order + i, eb = B.eff[key] }
                n = n + 1
            end
        end
        if barKey == "buffs" then Spells.BuffPlaces(ns, Spec(spA), Spec(S.spellB), A, res) end
        -- a spell that changed place (ListDiff, as the list row): a Position
        -- line, never counted (the list row is).
        if barKey ~= "buffs" and barKey ~= (ns.GHOST_CD_BAR_KEY or "__ghost_cd") then
            local function Tok(side)
                local t = {}
                for i, k in ipairs(side.order) do t[i] = side.eff[k].empty and "E" or tostring(k) end
                return t
            end
            for _, mv in ipairs(Spells.ListDiff(Tok(A), Tok(B)).moved) do
                local key = A.order[mv.a]
                local r, d = res[key], { part = EllesmereUI.L("Position"), a = tostring(mv.a), b = tostring(mv.b), pos = true }
                if r and r.diffs and not r.onlyA then
                    r.diffs[#r.diffs + 1], r.moved = d, mv
                elseif not r then
                    res[key] = { name = SpellName(key), diffs = { d }, ea = A.eff[key], eb = B.eff[key], ord = mv.a,
                        moved = mv, movedOnly = true }
                end
            end
        end
        return res, n
    end

    local function LiveA(barKey, key)
        local ns = CDM()
        local okA, spA = pcall(ns and ns.GetActiveSpecProfiles)
        local prof = okA and Spec(spA)
        if not prof then return nil end
        return Side(ns, prof, barKey, false).eff[key], prof, ns
    end
    -- What an import writes: A's preset entry, or A's own entry chained over the tiers.
    local function Target(barKey, key, toCas)
        local e, prof, ns = LiveA(barKey, key)
        if not e then return nil end
        if toCas then return ns.GetCustomActiveState and ns.GetCustomActiveState(e.casKey, true), e, ns end
        local bs = prof.barSpells and prof.barSpells[barKey]
        if e.rank then
            -- as the options' first write: the entry the icon reads, moved under the own spell
            local RS, store = rawget(ns, "_cdmRankSlot"), ns.GetSpellSettingsStoreForProf(prof, e.fam, true)
            local st = RS and type(bs) == "table" and RS.Open(barKey, bs, store, e.rank.listed, e.rank.slot)
            if not st then return nil end
            local ss = st.readKey and store[st.readKey] or {}
            if ns.ChainSettings and ns.GetBarTierSettings then ns.ChainSettings(ss, ns.GetBarTierSettings(bs, barKey)) end
            st.ss = ss
            RS.Commit(st)
            return ss, e, ns
        end
        if not e.own then
            local store = ns.GetSpellSettingsStoreForProf(prof, e.fam, true)
            e.own = {}
            store[key] = e.own
            if type(key) == "string" and key:byte(1) == 99 and ns.MarkBuffFamHasCdKey then ns.MarkBuffFamHasCdKey() end
        end
        if ns.ChainSettings and not e.hosted and ns.GetBarTierSettings then
            ns.ChainSettings(e.own, ns.GetBarTierSettings(bs, barKey))
        end
        return e.own, e, ns
    end
    -- Many spell settings run only once the game knows that some spell has one
    -- (ns._cdmAny*), looked up once a session in the profile in use. An import
    -- can bring the first, so all of them look again.
    function Spells.Rescan(ns)
        local marks, scans = {}, {}
        for k in pairs(ns) do
            if type(k) == "string" then
                if k:find("^_%a+Scanned$") then marks[#marks + 1] = k
                elseif k:find("^Rescan%a+Flag$") then scans[#scans + 1] = k end
            end
        end
        for _, k in ipairs(marks) do ns[k] = nil end
        for _, k in ipairs(scans) do pcall(ns[k]) end
    end
    -- sync: a write (not its undo), so synced specs follow as after a picker edit;
    -- cas: into a preset's or custom spell's settings, which act by rules of their own;
    -- rank, buff (Replace with Buff): what the route map is built from changed
    function Spells.Touch(barKey, rank, sync, cas, buff)
        local ns = CDM()
        if not ns then return end
        if sync then
            if ns.MaybePropagateRPT then pcall(ns.MaybePropagateRPT) end
            Spells.Rescan(ns)
            if cas and ns.FakeActive_Rearm then pcall(ns.FakeActive_Rearm) end
        end
        ns._cdmResGen = (ns._cdmResGen or 0) + 1
        if rank or buff then
            ns._spellOrderDirty = true
            if ns.RebuildSpellRouteMap then pcall(ns.RebuildSpellRouteMap) end
        end
        if buff and ns.CDMApplyVisibility then pcall(ns.CDMApplyVisibility) end   -- as SetCooldownBuffReplacement
        if ns.RefreshCDMIconSettings then pcall(ns.RefreshCDMIconSettings, barKey) end
        if ns.QueueReanchor then pcall(ns.QueueReanchor) end
        -- custom buffs drawn by an engine container the reanchor never reaches
        if ns.UpdateCustomBuffAuraTracking then pcall(ns.UpdateCustomBuffAuraTracking) end
    end

    -- Import slots as Take.Snap's, one per spell (only: the preview circle's). Never the
    -- single-write path (Apply): undo is the step's root over A's spell store.
    function Spells.Slots(barKey, only)
        if barKey == Spells.GLOWS then return Spells.GlowSlot(only) end
        local res, ns, slots = Spells.Bar(barKey), CDM(), {}
        if not res then return slots end
        local keys = {}
        for key, r in pairs(res) do
            if r.ea and not r.movedOnly and (only == nil or key == only) then keys[#keys + 1] = key end
        end
        table.sort(keys, function(x, y) return res[x].ord < res[y].ord end)
        local DC = EllesmereUI.Lite.DeepCopy
        local blocked = (EllesmereUI.IS_FOREVER and ns.CDMRankName and not rawget(ns, "_cdmRankSlot"))
            and EllesmereUI.L("WoW Forever ranks: not importable yet") or nil
        for _, key in ipairs(keys) do
            local r = res[key]
            local ea, eb = r.ea, r.eb
            -- a preset's settings sit in the module profile (every spec); RPT
            -- sync copies racials, trinkets and potions into the synced specs
            local note = ea.casKey ~= nil and EllesmereUI.L("Applies to every spec of this profile") or EllesmereUI.L("Applies to every bar with this spell")
            if ea.casKey == nil and ns.IsRPTSyncId and ns.HasRPTSync and ns.IsRPTSyncId(key) and ns.HasRPTSync() then
                note = note .. "\n" .. EllesmereUI.L("Synced specs follow this setting")
            end
            local slot = { title = EllesmereUI.Lf("Spell: %1$s", r.name), frame = _G.EllesmereUIFrame, items = {}, note = note }
            local function TierHas(k)
                return (type(ea.bar) == "table" and ea.bar[k] ~= nil) or (type(ea.all) == "table" and ea.all[k] ~= nil)
            end
            local function InCas(k)
                return ea.casKey ~= nil and ((type(ea.cas) == "table" and ea.cas[k] ~= nil)
                    or (type(eb.cas) == "table" and eb.cas[k] ~= nil))
            end
            for _, d in ipairs(r.diffs) do
                if d.pos then break end   -- the Position line (last): the list row imports it
                local buff = d.k == "replaceBuffID" or d.k == "replaceBuffCdID"
                local it = { part = d.part, a = d.a, b = d.b, aR = d.aR, aG = d.aG, aB = d.aB,
                    bR = d.bR, bG = d.bG, bB = d.bB, spell = true, frame = slot.frame, kind = "dropdown",
                    after = function() Spells.Touch(barKey, ea.rank ~= nil, nil, nil, buff) end }
                -- a hosted buff writes its buff-family entry (Target: no bar tiers)
                it.reason = blocked
                local why = EllesmereUI.Lf("Set by Apply to Bar in '%1$s'", S.aName or "?")
                if d.cds then
                    local tb = CdsTable(eb)
                    it.val = { n = 2, Cds(ns, tb), tb.cdStateLowerAlpha }
                    it.get = function()
                        local e = LiveA(barKey, key)
                        if not e then return nil end
                        local t = CdsTable(e)
                        return Cds(ns, t), t.cdStateLowerAlpha
                    end
                    it.set = function(tp, lar)
                        local t = Target(barKey, key, ea.casKey ~= nil)
                        if not (t and tp) then return end
                        ns.CdStateWriteHide(t, tp.h)
                        ns.CdStateWriteGlow(t, tp.g)
                        t.cdStateGlowStyle = tp.g and tp.st or nil
                        t.cdStateGlowAlpha = tp.g and tp.al or nil
                        t.cdStateLowerAlpha = lar
                        Spells.Touch(barKey, nil, true, ea.casKey ~= nil)
                    end
                elseif d.stem then
                    local st, toCas = d.stem, InCas(d.stem .. "R")
                    local fb = eb.flat
                    it.val = { n = 4, fb[st .. "R"], fb[st .. "G"], fb[st .. "B"], fb[st .. "A"] }
                    if fb[st .. "R"] == nil and not toCas and TierHas(st .. "R") then it.reason = it.reason or why end
                    it.get = function()
                        local e = LiveA(barKey, key)
                        local f = e and e.flat or {}
                        return f[st .. "R"], f[st .. "G"], f[st .. "B"], f[st .. "A"]
                    end
                    it.set = function(cr, cg, cb, ca)
                        local t = Target(barKey, key, toCas)
                        if not t then return end
                        t[st .. "R"], t[st .. "G"], t[st .. "B"], t[st .. "A"] = cr, cg, cb, ca
                        Spells.Touch(barKey, nil, true, toCas)
                    end
                else
                    local k = d.k
                    local toCas = InCas(k)
                    it.val = { n = 1, DC(eb.flat[k]) }
                    if eb.flat[k] == nil and not toCas and TierHas(k) and not (CLEAR[k] or UNSET_ON[k]) then
                        it.reason = it.reason or why
                    end
                    it.get = function()
                        local e = LiveA(barKey, key)
                        return e and e.flat[k]
                    end
                    it.set = function(v)
                        local t = Target(barKey, key, toCas)
                        if not t then return end
                        t[k] = DC(v)
                        if v == nil and not toCas and (rawget(t, k) == nil) and t[k] ~= nil then t[k] = UNSET_ON[k] or false end
                        -- as the menu's pick: the buff and its slot together, and
                        -- A's other spells let go of it
                        if buff and not toCas then
                            local sid, cd = eb.flat.replaceBuffID, eb.flat.replaceBuffCdID
                            t.replaceBuffID, t.replaceBuffCdID = sid, cd
                            local pb = Spec(S.spellB)
                            if sid then
                                ns.ReleaseBuffReplacement(ns.GetSpellSettingsStore(barKey), t, sid, cd, pb and pb.spellSettingsCD)
                            end
                        end
                        Spells.Touch(barKey, nil, true, toCas, buff)
                    end
                end
                slot.items[#slot.items + 1] = it
            end
            slots[#slots + 1] = slot
        end
        return slots
    end

    -- A bar's spell list (dialog only): the import replaces A's list with B's, as if
    -- every entry A loses were removed in the picker (RemoveTrackedSpell) and B's
    -- added (AddTrackedSpell).
    Spells.SIDE = { "spellDurations", "customSpellDurations", "customSpellIDs" }
    function Spells.BarName(isB, key)
        local p = ModProf(isB)
        local bars = type(p) == "table" and type(p.cdmBars) == "table" and p.cdmBars.bars
        for _, bd in ipairs(type(bars) == "table" and bars or {}) do
            if type(bd) == "table" and bd.key == key then return bd.name or key end
        end
        return key
    end
    function Spells.BuffName(key, raw)
        local cd = tonumber(tostring(key):match("^c(%d+)$") or "")
        local sid = tonumber(tostring(key):match("^s(%d+)$") or "")
        if cd then sid = Spells.CdSpell(cd, raw) end
        local name = sid and C_Spell and C_Spell.GetSpellName
            and (not raw and C_Spell.GetSpellName(Spells.Art(sid, cd)) or C_Spell.GetSpellName(sid))
        return name or tostring(key)
    end
    -- { [entry] = barKey } over the other bars of one family (ghost and custom_buff bars excepted).
    -- fuzzy: a spell's variants and ranks count as it, as the picker's own move matches them
    -- (FindVariantIndexInList); never an empty slot, whose ids repeat between profiles.
    function Spells.Holders(ns, prof, isB, barKey, buff, fuzzy)
        local out, p, lists = {}, ModProf(isB), {}
        local bars = type(p) == "table" and type(p.cdmBars) == "table" and p.cdmBars.bars
        local bsAll = type(prof) == "table" and type(prof.barSpells) == "table" and prof.barSpells or {}
        for _, bd in ipairs(type(bars) == "table" and bars or {}) do
            local k = type(bd) == "table" and bd.key
            local bs = k and k ~= barKey and not bd.isGhostBar and k ~= ns.GHOST_CD_BAR_KEY
                and bd.barType ~= "custom_buff" and bsAll[k]
            if type(bs) == "table" and (ns.IsBarBuffFamily(bd) and true or false) == buff then
                lists[#lists + 1] = { k, bs.assignedSpells }
                for _, id in ipairs(type(bs.assignedSpells) == "table" and bs.assignedSpells or {}) do
                    if out[id] == nil and not (fuzzy and ns.IsEmptySlotMarker(id)) then out[id] = k end
                end
            end
        end
        if fuzzy and ns.FindVariantIndexInList then
            setmetatable(out, { __index = function(_, id)
                if type(id) ~= "number" or id <= 0 then return nil end
                for _, l in ipairs(lists) do
                    if ns.FindVariantIndexInList(l[2], id) then return l[1] end
                end
            end })
        end
        return out
    end
    -- The bar a default-bar buff key sits on instead (cd claim or hosted marker), or nil.
    function Spells.HeldBy(ns, prof, isB)
        local hb, hc = Spells.Holders(ns, prof, isB, "buffs", true), Spells.Holders(ns, prof, isB, "buffs", false)
        return function(key)
            local cd = tonumber(tostring(key):match("^c(%d+)$") or "")
            if cd and ns.CdClaimMarker then
                local m = ns.CdClaimMarker(cd)
                if hb[m] or hc[m] then return hb[m] or hc[m] end
                local CV = _G.C_CooldownViewer
                local ok, info = pcall(CV and CV.GetCooldownViewerCooldownInfo, cd)
                local sid = ok and type(info) == "table" and info.spellID
                if sid then return hb[sid] or (ns.HostedBuffMarker and hc[ns.HostedBuffMarker(sid)]) end
            end
            return nil
        end
    end
    -- The default bar's order as it renders: B's own order with the flag, else
    -- present keys in Blizzard's order (gaps keep their slots, as the reconcile).
    -- like, more (optional): the other profile's order and its held; without a
    -- stored order the bar shows Blizzard's, which the game stores on first sight.
    function Spells.BuffOrder(ns, bs, held, like, more)
        local out = {}
        for i, k in ipairs(type(bs.buffDisplayOrder) == "table" and bs.buffDisplayOrder or {}) do out[i] = k end
        local fresh = like and not bs._buffDisplayOrderUserModified and type(out[1]) ~= "string"
        if fresh then
            out = {}
            for _, k in ipairs(like) do if not held(k) then out[#out + 1] = k end end
        end
        if bs._buffDisplayOrderUserModified then return out end
        local rank, n = {}, 0
        local ok, pool = pcall(ns.EnumerateCDMViewerSpells, true)
        for _, e in ipairs(ok and type(pool) == "table" and pool or {}) do
            local k = type(e.cdID) == "number" and ("c" .. e.cdID) or (type(e.sid) == "number" and ("s" .. e.sid)) or nil
            if k and rank[k] == nil and not held(k) then
                n = n + 1; rank[k] = n
                if fresh and more(k) then out[#out + 1] = k end
            end
        end
        local pres = {}
        for _, k in ipairs(out) do if rank[k] then pres[#pres + 1] = k end end
        table.sort(pres, function(x, y) return rank[x] < rank[y] end)
        local j = 0
        for i, k in ipairs(out) do if rank[k] then j = j + 1; out[i] = pres[j] end end
        return out
    end
    -- Of a default bar's order, what its preview draws (list: ViewerBuffs).
    function Spells.Drawn(order, list)
        local has, out = {}, {}
        for _, e in ipairs(list) do has[e.key] = true end
        for _, k in ipairs(order) do if has[k] then out[#out + 1] = k end end
        return out
    end
    -- Those of list (ViewerBuffs) the profile in use has elsewhere, by the
    -- module's own look-up: { [key] = the card's line on where }. isB: in UnderB.
    function Spells.Away(ns, prof, isB, list)
        local out, name, held = {}, ShortName(isB and S.bName or S.aName), Spells.HeldBy(ns, prof, isB)
        local ok, look = pcall(ns.DefaultBuffBlockerLookup)
        for _, e in ipairs(ok and look and list or {}) do
            local okL, bd, by, other = pcall(look, e.sid, e.cdID)
            if okL and bd and by then
                out[e.key] = EllesmereUI.Lf("In '%1$s' it replaces '%2$s' on bar '%3$s'", name, SpellName(by), bd.name or bd.key)
            elseif okL and (bd or other) then
                local at = bd and bd.key or held(e.key)
                out[e.key] = at and EllesmereUI.Lf("In '%1$s' it is on bar '%2$s'", name, Spells.BarName(isB, at))
                    or EllesmereUI.Lf("In '%1$s' it is on another bar", name)
            end
        end
        return out
    end
    -- The default buff bar's icons only one profile shows there, and those in
    -- another place: their lines, never counted (the order's row and the other
    -- bar's are). The place is the one in each profile's own preview.
    function Spells.BuffPlaces(ns, pa, pb, A, res)
        local ba = pa and type(pa.barSpells) == "table" and pa.barSpells.buffs
        local bb = pb and type(pb.barSpells) == "table" and pb.barSpells.buffs
        if S.peeking or type(ba) ~= "table" then return end
        local list = Spells.ViewerBuffs(ns)
        local heldA, keyOf = Spells.HeldBy(ns, pa, false), {}
        local raw = Spells.BuffOrder(ns, ba, heldA)
        local order = type(bb) == "table" and Spells.BuffOrder(ns, bb, Spells.HeldBy(ns, pb, true), raw, heldA)
        local away, listB, drawnB = {}, {}, {}
        I.UnderB(function()
            local was = ns._cdmAnyBuffReplace   -- what it stands for is A's
            ns._cdmAnyBuffReplace = true
            pcall(function()
                away, listB = Spells.Away(ns, pb, true, list), Spells.ViewerBuffs(ns)
                drawnB = order and Spells.Drawn(Spells.ViewerBuffs(ns, order), listB) or drawnB
            end)
            ns._cdmAnyBuffReplace = was
        end)
        for i, k in ipairs(A.order) do
            local e = A.eff[k]
            local ok = e.cd and "c" .. e.cd or type(e.id) == "number" and e.id > 0 and "s" .. e.id
            if ok then keyOf[ok] = { k = k, e = e, ord = i } end
        end
        local function Line(at, d, line)
            local x = at and keyOf[at]
            if not x then return end
            d.pos = true
            local r = res[x.k]
            if r and r.onlyA then return end
            if not r then
                r = { name = SpellName(x.k, nil, x.e.cd), diffs = {}, ord = x.ord, movedOnly = true }
                res[x.k] = r
            end
            r.diffs[#r.diffs + 1], r.away = d, line
            if not line then r.moved = true end
        end
        for _, e in ipairs(list) do
            if away[e.key] then
                Line(e.key, { part = EllesmereUI.L("Spell"), cardPart = SpellName(e.sid, nil, e.cdID), a = EllesmereUI.L("Tracked"), b = EllesmereUI.L("None"),
                    bGone = true, only = "a", onlyText = EllesmereUI.Lf("Only in '%1$s'", ShortName(S.aName)) }, away[e.key])
            end
        end
        -- only B shows it there: a pale icon after the last one (Spells.MarkGhosts)
        local awayA = Spells.Away(ns, pa, false, listB)
        for i, e in ipairs(listB) do
            local k = e.key
            if awayA[k] and e.cdID and not keyOf[k] and res[k] == nil then
                res[k] = { name = SpellName(e.sid, nil, e.cdID), onlyB = true, movedOnly = true, ord = #A.order + i,
                    eb = { id = e.sid, cd = e.cdID }, away = awayA[k] }
            end
        end
        if not order then return end
        local oA, oB = Spells.Drawn(Spells.ViewerBuffs(ns, raw), list), Spells.Drawn(Spells.ViewerBuffs(ns, order), list)
        for _, mv in ipairs(Spells.ListDiff(oA, oB).moved) do
            local k, at, both = oB[mv.b], nil, 0
            for i, x in ipairs(drawnB) do
                if keyOf[x] and not at then both = both + 1 end
                if x == k then at = i; break end
            end
            -- the same number, as B has icons of its own before it: counted without them
            if at == mv.a then at = both end
            if at and not away[k] then Line(k, { part = EllesmereUI.L("Position"), a = tostring(mv.a), b = tostring(at) }) end
        end
    end
    -- barKey (a cooldown bar on WoW Forever): a rank reads as its slot's own
    -- spell, so a list the menu moved to the own spell matches B's rank.
    -- ref (a cooldown bar's lists compared with each other share one): a
    -- variant of a spell in it reads as that spell
    function Spells.ListSig(ns, list, barKey, ref)
        local RS = barKey and EllesmereUI.IS_FOREVER and ns.CDMRankName and rawget(ns, "_cdmRankSlot")
        if RS and ns.IsBarBuffFamily(barKey) then RS = nil end
        local t, ids = {}, {}
        for _, id in ipairs(type(list) == "table" and list or {}) do
            if id ~= 0 then
                local k = id
                if RS and type(id) == "number" and id > 0 then
                    local ok, own = pcall(RS.Find, barKey, id)
                    if ok and own and ns.CDMRankName(own) ~= nil then k = own end
                end
                if ref and ns.IsVariantOf and type(k) == "number" and k > 0 then
                    local at
                    for _, x in ipairs(ref) do if ns.IsVariantOf(x, k) then at = x; break end end
                    if at then k = at else ref[#ref + 1] = k end
                end
                t[#t + 1] = ns.IsEmptySlotMarker(id) and "E" or tostring(k)
                ids[#t] = id
            end
        end
        return table.concat(t, ","), #t, t, ids
    end
    -- How token list b differs from a: plus/minus by count ("E" included), add
    -- (b's indices) and rem (a's indices) without "E", and moved: common real
    -- entries outside the longest common subsequence, { a = pos in a, b = pos
    -- in b } by b's order. An empty slot ("E") is never moved, nor is an
    -- entry on the same slot in both (W: those outweigh any longer run).
    function Spells.ListDiff(a, b)
        local function Count(t) local c = {} for _, x in ipairs(t) do c[x] = (c[x] or 0) + 1 end return c end
        local ca, cb = Count(a), Count(b)
        local out = { plus = 0, minus = 0, add = {}, rem = {}, moved = {} }
        local ra, rb = {}, {}
        for i, x in ipairs(a) do
            if (cb[x] or 0) > 0 then
                cb[x] = cb[x] - 1
                if x ~= "E" then ra[#ra + 1] = i end
            else
                out.minus = out.minus + 1
                if x ~= "E" then out.rem[#out.rem + 1] = i end
            end
        end
        for j, x in ipairs(b) do
            if (ca[x] or 0) > 0 then
                ca[x] = ca[x] - 1
                if x ~= "E" then rb[#rb + 1] = j end
            else
                out.plus = out.plus + 1
                if x ~= "E" then out.add[#out.add + 1] = j end
            end
        end
        local n, m, lcs = #ra, #rb, {}
        local function W(i, j) return a[ra[i]] == b[rb[j]] and (ra[i] == rb[j] and n + 1 or 1) or nil end
        for i = n, 0, -1 do
            for j = m, 0, -1 do
                local k = i * (m + 1) + j
                if i == n or j == m then lcs[k] = 0
                else
                    local w = W(i + 1, j + 1)
                    lcs[k] = math.max(lcs[k + m + 1], lcs[k + 1], w and lcs[k + m + 2] + w or 0)
                end
            end
        end
        local inA, inB, i, j = {}, {}, 0, 0
        while i < n and j < m do
            local k = i * (m + 1) + j
            local w = W(i + 1, j + 1)
            if w and lcs[k] == lcs[k + m + 2] + w then inA[i + 1], inB[j + 1] = true, true; i, j = i + 1, j + 1
            elseif lcs[k + m + 1] >= lcs[k + 1] then i = i + 1
            else j = j + 1 end
        end
        local used = {}
        for jj = 1, m do
            if not inB[jj] then
                local x = b[rb[jj]]
                for ii = 1, n do
                    if not inA[ii] and not used[ii] and a[ra[ii]] == x then
                        used[ii] = true
                        out.moved[#out.moved + 1] = { a = ra[ii], b = rb[jj] }
                        break
                    end
                end
            end
        end
        return out
    end
    function Spells.ListTouch(barKey)
        local ns = CDM()
        if not ns then return end
        Spells.Rescan(ns)
        ns._spellOrderDirty = true
        ns._cdmResGen = (ns._cdmResGen or 0) + 1
        local fr = rawget(ns, "cdmBarFrames")
        for _, k in ipairs({ barKey, "buffs", ns.GHOST_CD_BAR_KEY or "__ghost_cd" }) do
            local f = type(fr) == "table" and fr[k]
            if type(f) == "table" then f._blizzCache = nil; f._prevVisibleCount = nil end
        end
        if ns.IsBarBuffFamily and ns.IsBarBuffFamily(barKey) then ns._cdmBuffOrderDirty = true end
        for _, fn in ipairs({ "RebuildSpellRouteMap", "UpdateCustomBuffAuraTracking", "QueueReanchor" }) do
            if ns[fn] then pcall(ns[fn]) end
        end
        if barKey == ns.FOCUSKICK_BAR_KEY and ns.RefreshFocusKickProxies then pcall(ns.RefreshFocusKickProxies) end
        if ns.RefreshCDMIconSettings then pcall(ns.RefreshCDMIconSettings, barKey) end
        -- placed now, as the picker's add does: the preview's redraw lists the
        -- live icons, and the queued pass would leave it the old ones
        if ns.CollectAndReanchor then pcall(ns.CollectAndReanchor) end
    end
    -- What the preview's redraw writes to a list (ids to their base, imported
    -- spells no longer held once Blizzard tracks them), run inside the import's
    -- step: a later write of it would void the step's undo.
    function Spells.ListSettle(barKey)
        local ns = CDM()
        if not ns then return end
        if barKey == "buffs" then
            if ns.ReconcileBuffDisplayOrder then pcall(ns.ReconcileBuffDisplayOrder) end
        elseif ns.CDMO_EnsureAssignedSpells then
            pcall(ns.CDMO_EnsureAssignedSpells, barKey)
        end
    end
    -- Writes B's list (src: B's entries in order, bb: B's bar for its side tables) into A's bar.
    -- quiet: data only, the icons on screen are another spec's (Spells.WriteOther).
    function Spells.WriteList(barKey, src, bb, pb, order, flag, quiet)
        local ns = CDM()
        local okA, spA = pcall(ns and ns.GetActiveSpecProfiles)
        local prof = okA and Spec(spA)
        local all = prof and type(prof.barSpells) == "table" and prof.barSpells
        local ba = all and all[barKey]
        if type(ba) ~= "table" then return end
        local DC = EllesmereUI.Lite.DeepCopy
        local buff = ns.IsBarBuffFamily(barKey) and true or false
        local GK = ns.GHOST_CD_BAR_KEY or "__ghost_cd"
        local ES = ns.IsEmptySlotMarker
        local function Has(t, v) for i, x in ipairs(type(t) == "table" and t or {}) do if x == v then return i end end end
        -- a variant counts as the spell: hidden under one id it hides them all
        local FindVar = ns.FindVariantIndexInList or Has
        local inB, old = {}, {}
        for _, id in ipairs(src) do inB[id] = true end
        -- a spell of B's list on another bar of A's family moves here (one
        -- home), off the hidden spells too, as the picker's add sweeps them
        if barKey ~= "buffs" and ns.RemoveSpellFromBar then
            local pa = ModProf(false)
            local bars = type(pa) == "table" and type(pa.cdmBars) == "table" and pa.cdmBars.bars
            for _, bd in ipairs(type(bars) == "table" and bars or {}) do
                if bd.key and bd.key ~= barKey and bd.barType ~= "custom_buff" and all[bd.key]
                    and (ns.IsBarBuffFamily(bd) and true or false) == buff then
                    for _, id in ipairs(src) do
                        if not ES(id) then pcall(ns.RemoveSpellFromBar, bd.key, id) end
                    end
                end
            end
        end
        for i, id in ipairs(type(ba.assignedSpells) == "table" and ba.assignedSpells or {}) do old[i] = id end
        local store = ns.GetSpellSettingsStoreForProf(prof, "spellSettingsCD", true)
        local function Ghost()
            all[GK] = type(all[GK]) == "table" and all[GK] or { assignedSpells = {} }
            all[GK].assignedSpells = all[GK].assignedSpells or {}
            return all[GK].assignedSpells
        end
        for _, id in ipairs(old) do
            if id ~= 0 and (ES(id) or not inB[id]) then
                local custom = type(ba.customSpellIDs) == "table" and ba.customSpellIDs[id]
                local hosted = ns.HostedBuffMarkerToSpell(id) or (type(ba.hostedBuffSpellIDs) == "table"
                    and ba.hostedBuffSpellIDs[id] and not ns.ListHasHostedMarker(old, id))
                for _, t in ipairs(Spells.SIDE) do if type(ba[t]) == "table" then ba[t][id] = nil end end
                if type(ba.customSpellGroups) == "table" then
                    for v, p in pairs(ba.customSpellGroups) do if p == id then ba.customSpellGroups[v] = nil end end
                end
                if ES(id) and store then store[id] = nil end
                if not buff and ns.NoteItemEntryRemoved then pcall(ns.NoteItemEntryRemoved, ba, id) end
                if not buff and not hosted and not custom and type(id) == "number" and id > 0 then
                    local g = Ghost()
                    if not Has(g, id) and not FindVar(src, id) then g[#g + 1] = id end
                end
            end
        end
        local list, esNext = {}, nil
        local bStore = type(pb) == "table" and type(pb.spellSettingsCD) == "table" and pb.spellSettingsCD or {}
        for _, id in ipairs(src) do
            local nid = id
            if ES(id) then
                -- one scan, then counted down: a fresh id per slot, never reused
                esNext = esNext and (esNext - 1) or ns.NewEmptySlotMarker()
                nid = esNext
                if store and type(bStore[id]) == "table" then store[nid] = DC(bStore[id]) end
            end
            list[#list + 1] = nid
            for _, t in ipairs(Spells.SIDE) do
                local v = type(bb[t]) == "table" and bb[t][id]
                if v ~= nil and v ~= false then
                    ba[t] = type(ba[t]) == "table" and ba[t] or {}
                    ba[t][nid] = DC(v)
                elseif type(ba[t]) == "table" then
                    ba[t][nid] = nil
                end
            end
            if type(ba.removedSpells) == "table" then ba.removedSpells[nid] = nil end
            if type(ba.nativeItems) == "table" and not Has(old, nid) then ba.nativeItems[nid] = nil end
            if not buff and type(all[GK]) == "table" then
                local gl = all[GK].assignedSpells
                local gi = FindVar(gl, nid)
                while gi do table.remove(gl, gi); gi = FindVar(gl, nid) end
            end
        end
        if type(ba.customSpellGroups) == "table" then
            for v, p in pairs(ba.customSpellGroups) do if inB[p] then ba.customSpellGroups[v] = nil end end
        end
        if type(bb.customSpellGroups) == "table" then
            for v, p in pairs(bb.customSpellGroups) do
                if inB[p] then
                    ba.customSpellGroups = type(ba.customSpellGroups) == "table" and ba.customSpellGroups or {}
                    ba.customSpellGroups[v] = p
                end
            end
        end
        ba.assignedSpells = type(ba.assignedSpells) == "table" and ba.assignedSpells or {}
        local al = ba.assignedSpells
        for i = #al, 1, -1 do al[i] = nil end
        for i, id in ipairs(list) do al[i] = id end
        -- hosted buffs: flags follow the markers (B's empty sentinel table kept)
        local want, flip = {}, false
        for _, id in ipairs(list) do
            local hs = ns.HostedBuffMarkerToSpell(id)
            if hs then want[hs] = true
            elseif type(id) == "number" and id > 0 and type(bb.hostedBuffSpellIDs) == "table" and bb.hostedBuffSpellIDs[id] then
                want[id] = true
            end
        end
        if type(ba.hostedBuffSpellIDs) == "table" then
            for k in pairs(ba.hostedBuffSpellIDs) do if not want[k] then ba.hostedBuffSpellIDs[k] = nil; flip = true end end
        end
        if next(want) or type(bb.hostedBuffSpellIDs) == "table" then
            ba.hostedBuffSpellIDs = type(ba.hostedBuffSpellIDs) == "table" and ba.hostedBuffSpellIDs or {}
            for k in pairs(want) do
                if not ba.hostedBuffSpellIDs[k] then ba.hostedBuffSpellIDs[k] = true; flip = true end
            end
        end
        if flip then ns._cdmResGen = (ns._cdmResGen or 0) + 1 end
        -- plain Blizzard ids held through the keep/drop passes, as the profile import
        local keep = prof._importKeep
        for _, id in ipairs(list) do
            local function M(t) return type(ba[t]) == "table" and ba[t][id] end
            if type(id) == "number" and id > 0 and not (M("customSpellIDs") or M("customSpellDurations")
                or M("spellDurations") or M("customSpellGroups")) then
                keep = type(keep) == "table" and keep or {}
                keep[id] = true
            end
        end
        prof._importKeep = keep
        if order then
            local o = {}
            for i, k in ipairs(order) do o[i] = k end
            ba.buffDisplayOrder = o
            ba._buffDisplayOrderUserModified = flag and true or nil
        end
        if quiet then return end
        Spells.ListTouch(barKey)
        if ns.MaybePropagateRPT then pcall(ns.MaybePropagateRPT) end
    end
    -- How many of ids B gives settings of their own on that bar: a list's import
    -- brings the spells, their settings differ from then on.
    function Spells.OwnCount(ns, pb, barKey, ids)
        if #ids == 0 then return 0 end
        local n, eff = 0, Side(ns, pb, barKey, true).eff
        for _, id in ipairs(ids) do
            local e = eff[(EntryKey(ns, id))]
            if e and ((type(e.own) == "table" and next(e.own)) or (type(e.cas) == "table" and next(e.cas))) then n = n + 1 end
        end
        return n
    end
    -- The import slot of a bar's list ("Spells", "Spell order" or "Spells and
    -- order"), or nil when the lists render the same.
    function Spells.ListSlot(barKey)
        local ns = CDM()
        if not (ns and S.spellB and ns.GetActiveSpecProfiles and ns.IsEmptySlotMarker and ns.IsBarBuffFamily
            and ns.HostedBuffMarkerToSpell and ns.GetSpellSettingsStoreForProf) then
            return nil
        end
        if barKey == (ns.GHOST_CD_BAR_KEY or "__ghost_cd") then return nil end
        local okA, spA = pcall(ns.GetActiveSpecProfiles)
        local pa, pb = okA and Spec(spA), Spec(S.spellB)
        local ba = pa and type(pa.barSpells) == "table" and pa.barSpells[barKey]
        local bb = pb and type(pb.barSpells) == "table" and pb.barSpells[barKey]
        if type(ba) ~= "table" or type(bb) ~= "table" then return nil end
        local buff, def = ns.IsBarBuffFamily(barKey) and true or false, barKey == "buffs"
        local holdA = Spells.Holders(ns, pa, false, barKey, buff, not def)
        local src, tips, reason, order, flag = {}, {}, nil, nil, nil
        local moves, givers = {}, {}   -- givers: A's bars a spell comes from, named before the import
        local heldA, heldB
        for _, id in ipairs(type(bb.assignedSpells) == "table" and bb.assignedSpells or {}) do
            if id ~= 0 then
                if holdA[id] and not def then
                    -- moved off A's other bar on import, as the picker's add does
                    local key = EntryKey(ns, id)
                    moves[#moves + 1] = EllesmereUI.Lf("'%1$s' moves from bar '%2$s'", type(key) == "string" and Spells.BuffName(key)
                        or SpellName(key), Spells.BarName(false, holdA[id]))
                    givers[holdA[id]] = true
                end
                if not (def and holdA[id]) then src[#src + 1] = id end
            end
        end
        local ref = not buff and {} or nil
        local sigB, nB, tB, idB = Spells.ListSig(ns, src, barKey, ref)
        local nA
        local function SigA()
            local okL, spL = pcall(ns.GetActiveSpecProfiles)
            local pl = okL and Spec(spL)
            local bl = pl and type(pl.barSpells) == "table" and pl.barSpells[barKey]
            if type(bl) ~= "table" then return nil end
            local s, n, t, ids = Spells.ListSig(ns, bl.assignedSpells, barKey, ref)
            local o, raw
            if def then
                raw = Spells.BuffOrder(ns, bl, Spells.HeldBy(ns, pl, false))
                o = Spells.ViewerBuffs(ns, raw)
                s, n = s .. "|" .. table.concat(o, ",") .. "|" .. (bl._buffDisplayOrderUserModified and "1" or "0"), #o
            end
            return s, n, t, ids, o, bl._buffDisplayOrderUserModified and true or nil, raw
        end
        local sigA, tA, idA, oA, fA, rawA, oB
        sigA, nA, tA, idA, oA, fA, rawA = SigA()
        if def then
            heldA, heldB = Spells.HeldBy(ns, pa, false), Spells.HeldBy(ns, pb, true)
            -- compared with the buffs not learned yet in both; order is what an import writes
            order = Spells.BuffOrder(ns, bb, heldB, rawA, heldA)
            oB = Spells.ViewerBuffs(ns, order)
            flag = bb._buffDisplayOrderUserModified and true or nil
            sigB, nB = sigB .. "|" .. table.concat(oB, ",") .. "|" .. (flag and "1" or "0"), #oB
            for _, k in ipairs(order) do
                local on = heldA(k)
                if on then
                    tips[#tips + 1] = EllesmereUI.Lf("'%1$s' is on bar '%2$s' in '%3$s': import that bar too",
                        Spells.BuffName(k), Spells.BarName(false, on), S.aName or "?")
                end
            end
            for _, k in ipairs(Spells.BuffOrder(ns, ba, heldA)) do
                local on = not heldA(k) and heldB(k)
                if on then
                    tips[#tips + 1] = EllesmereUI.Lf("'%1$s' is on bar '%2$s' in '%3$s': import that bar too",
                        Spells.BuffName(k), Spells.BarName(true, on), S.bName or "?")
                end
            end
        end
        if sigA == nil or sigA == sigB then return nil end
        if ns.HasRPTSync and ns.HasRPTSync() then
            tips[#tips + 1] = EllesmereUI.L("Synced specs follow this bar's racials, trinkets, potions and buff presets")
        end
        -- what differs: other spells (+/-), their order (moved), or on the
        -- default bar its order flag alone; lines after the bar moves
        local function Name(id) local key = EntryKey(ns, id); return type(key) == "string" and Spells.BuffName(key) or SpellName(key) end
        local adds, rems, movs = {}, {}, {}
        local gone = { lead = EllesmereUI.L("Removed from this bar:"), names = {}, texts = {} }
        local plus, minus, nMoved, same = 0, 0, 0, true
        local function Absorb(d, a, b, nameA, nameB, idsA)
            plus, minus, nMoved = plus + d.plus, minus + d.minus, nMoved + #d.moved
            same = same and table.concat(a, ",") == table.concat(b, ",")
            for _, j in ipairs(d.add) do
                local nm = nameB(j)
                if nm then adds[#adds + 1] = EllesmereUI.Lf("'%1$s' is added", nm) end
            end
            -- (the default bar's order only sorts: a buff B's order lacks stays)
            for _, i in ipairs(idsA and d.rem or {}) do
                local nm = nameA(i)
                rems[#rems + 1] = EllesmereUI.Lf("'%1$s' is removed from this bar", nm)
                gone.names[#gone.names + 1] = nm
                gone.texts[#gone.texts + 1] = Spells.IconText(ns, barKey, idsA[i], nm)
            end
            for _, mv in ipairs(d.moved) do
                movs[#movs + 1] = EllesmereUI.Lf("'%1$s' moves from slot %2$d to slot %3$d", nameB(mv.b, true), mv.a, mv.b)
            end
        end
        local diff, added = Spells.ListDiff(tA, tB), {}
        for _, j in ipairs(diff.add) do added[#added + 1] = idB[j] end
        Absorb(diff, tA, tB, function(i) return Name(idA[i]) end,
            function(j, any) return (any or not holdA[idB[j]]) and Name(idB[j]) or nil end, idA)
        if def then
            -- told by the icons the preview draws; places kept for buffs this
            -- character cannot show are part of the order, no spells
            local list = Spells.ViewerBuffs(ns)
            local dA, dB = Spells.Drawn(oA, list), Spells.Drawn(oB, list)
            nA, nB = #dA, #dB
            Absorb(Spells.ListDiff(dA, dB), dA, dB, function(i) return Spells.BuffName(dA[i]) end,
                function(j) return Spells.BuffName(dB[j]) end)
            if fA == flag then same = same and table.concat(oA, ",") == table.concat(oB, ",") end
        end
        local content = plus + minus > 0
        local title, aText, bText = EllesmereUI.L("Spells"), EllesmereUI.Lf("%1$d spells", nA or 0), nil
        if def and not content and same then
            title, aText, bText = EllesmereUI.L("Spell order"), fA and EllesmereUI.L("Custom order") or EllesmereUI.L("Default order"),
                flag and EllesmereUI.L("Custom order") or EllesmereUI.L("Default order")
        elseif not content then
            title, bText = EllesmereUI.L("Spell order"), nMoved > 0 and EllesmereUI.Lf("%1$d moved", nMoved) or EllesmereUI.L("Empty slot moved")
        else
            -- only what there is: "+1", "-1", "1 moved"
            local parts = {}
            if plus > 0 then parts[#parts + 1] = "+" .. plus end
            if minus > 0 then parts[#parts + 1] = "-" .. minus end
            if nMoved > 0 then
                title = EllesmereUI.L("Spells and order")
                parts[#parts + 1] = EllesmereUI.Lf("%1$d moved", nMoved)
            end
            bText = EllesmereUI.Lf("%1$d spells (%2$s)", nB, table.concat(parts, ", "))
        end
        local lines = {}
        for _, set in ipairs({ moves, adds, rems, movs }) do for _, l in ipairs(set) do lines[#lines + 1] = l end end
        if #lines > 8 then
            local more = #lines - 8
            for i = #lines, 9, -1 do lines[i] = nil end
            lines[9] = EllesmereUI.Lf("and %1$d more", more)
        end
        local again = Spells.OwnCount(ns, pb, barKey, added)
        if again > 0 then
            lines[#lines + 1] = EllesmereUI.Lf("New spells with settings of their own in '%1$s': %2$d. Import again for these settings.", S.bName or "?", again)
        end
        local head = content and EllesmereUI.L("Replaces the spell list of this bar") or EllesmereUI.L("Sets the spell order of this bar")
        local slot = { title = title, frame = _G.EllesmereUIFrame, items = {},
            note = head .. (#lines > 0 and ("\n" .. table.concat(lines, "\n")) or ""), tip = #tips > 0 and table.concat(tips, "\n") or nil }
        local rows = Spells.HiddenRows(ns, buff, added, bb)
        if #gone.names > 0 then
            rows = rows or {}
            table.insert(rows, 1, { groups = { gone } })
        end
        -- spells that leave the bar: ticked by hand only
        slot.items[1] = { part = title, a = aText, b = bText, offByDefault = #gone.names > 0 or nil,
            spell = true, list = true, frame = slot.frame, kind = "dropdown", reason = reason,
            rows = rows,
            val = { n = 1, sigB },
            get = function() return (SigA()) end,
            -- runs only with B's list (undo's record and repaint pass other values)
            set = function(v) if v == sigB then Spells.WriteList(barKey, src, bb, pb, order, flag) end end,
            after = function() Spells.ListTouch(barKey) end,
            settle = function()
                Spells.ListSettle(barKey)
                for key in pairs(givers) do Spells.ListSettle(key) end
            end }
        return slot
    end
    function Spells.PageSlots()
        if EllesmereUI:GetActiveModule() == CDM_FOLDER and EllesmereUI:GetActivePage() == Spells.GLOW_PAGE then
            return Spells.GlowSlots()
        end
        if EllesmereUI:GetActiveModule() ~= CDM_FOLDER or EllesmereUI:GetActivePage() ~= CDM_PAGE
            or S.onlyInA or S.peekBuild then
            return {}
        end
        local PV = EllesmereUI.PageVariants
        local v = PV and PV(CDM_FOLDER, CDM_PAGE)
        local key = v and v.currentKey
        local slots = key ~= nil and Spells.Slots(key) or {}
        local ls = key ~= nil and Spells.ListSlot(key)
        if ls then slots[#slots + 1] = ls end
        return slots
    end

    -- Tracking Bars: the groups of both profiles for the current spec and which
    -- of B's is which of A's: the same own name and a bar in common, else A's
    -- only group that holds nothing but bars of B's. The menu, the counts and
    -- the import all go by it. { a, b } = { bars, keys, has (key -> index),
    -- byId, groups = { gid, own (its name), name, keys, set, key, mate, quiet (no
    -- mate, but the other side has every bar of it: nothing to compare) } }.
    function Spells.TbbPairs()
        local ns = CDM()
        if not (S.active and S.spellB and ns and ns._TBBCompareKeys and ns.TBBBarGroupID and ns.GetActiveSpecProfiles) then return nil end
        local over = EllesmereUI._cdmCompareSpecProfiles
        EllesmereUI._cdmCompareSpecProfiles = nil   -- A's store, also inside a swap
        local ok, sp = pcall(ns.GetActiveSpecProfiles)
        EllesmereUI._cdmCompareSpecProfiles = over
        local mpA
        for _, db in ipairs(Registry() or {}) do
            if db.folder == CDM_FOLDER then mpA = S.swapped and S.swapped[db] or db.profile end
        end
        local function Side(p, mp)
            local tb = type(p) == "table" and type(p.trackedBuffBars) == "table" and p.trackedBuffBars or {}
            local bars = type(tb.bars) == "table" and tb.bars or {}
            local x = { bars = bars, keys = ns._TBBCompareKeys(bars), has = {}, byId = {}, groups = {} }
            for i, b in ipairs(bars) do
                local g, k = ns.TBBBarGroupID(b), x.keys[i]
                x.has[k] = i
                if g ~= 0 then
                    local e = x.byId[g]
                    if not e then
                        local own = Spells.TbbGroupVals(ns, p, tb, g, mp).name
                        if own == "" then own = nil end
                        e = { gid = g, own = own, name = own or (EllesmereUI.L("Group") .. " " .. g), keys = {}, set = {} }
                        x.byId[g], x.groups[#x.groups + 1] = e, e
                    end
                    e.keys[#e.keys + 1], e.set[k] = k, true
                end
            end
            for _, e in ipairs(x.groups) do
                local l = {}
                for i, k in ipairs(e.keys) do l[i] = k end
                table.sort(l)
                e.key = "g:" .. table.concat(l, ",")
            end
            return x
        end
        local P = { a = Side(ok and Spec(sp), mpA), b = Side(Spec(S.spellB), ModProf(true)) }
        local function Common(x, y) for k in pairs(x.set) do if y.set[k] then return true end end end
        local function Within(x, y) for k in pairs(x.set) do if not y.set[k] then return false end end return true end
        for _, e in ipairs(P.b.groups) do
            for _, a in ipairs(P.a.groups) do
                if e.own and not e.mate and not a.mate and a.own == e.own and Common(a, e) then e.mate, a.mate = a, e end
            end
        end
        for _, e in ipairs(P.b.groups) do
            local hit, n = nil, 0
            for _, a in ipairs(not e.mate and P.a.groups or {}) do
                if not a.mate and Within(a, e) then hit, n = a, n + 1 end
            end
            if n == 1 then e.mate, hit.mate = hit, e end
        end
        local keys = {}
        for _, a in ipairs(P.a.groups) do keys[a.key] = true end
        for _, e in ipairs(P.b.groups) do
            if e.mate then e.key = e.mate.key
            elseif keys[e.key] then e.key = e.key .. "," end   -- never A's key by chance
        end
        for x, y in pairs({ [P.a] = P.b, [P.b] = P.a }) do
            for _, e in ipairs(x.groups) do
                e.quiet = not e.mate
                for k in pairs(e.set) do if k:sub(1, 2) ~= "n:" and not y.has[k] then e.quiet = false end end
            end
        end
        -- the bars both have, by group and in its order: only told, never counted
        local function Shape(x, y)
            local l = {}
            for _, e in ipairs(x.groups) do
                local t = {}
                for _, k in ipairs(e.keys) do if k:sub(1, 2) ~= "n:" and y.has[k] then t[#t + 1] = k end end
                if #t > 0 then l[#l + 1] = table.concat(t, ",") end
            end
            table.sort(l)
            return table.concat(l, ";")
        end
        P.arranged = Shape(P.a, P.b) ~= Shape(P.b, P.a)
        local aN = ShortName(S.aName)
        P.already, P.allBars = EllesmereUI.Lf("Already in '%1$s'", aN), EllesmereUI.Lf("All bars in '%1$s'", aN)
        P.allWhy = EllesmereUI.Lf("'%1$s' has all these bars, grouped differently.", aN) .. "\n" .. EllesmereUI.L("Nothing to import.")
        return P
    end
    function EllesmereUI.CompareTbbPairs() return Spells.TbbPairs() end
    -- A group's name with a paler "(group)" behind it, in the color r, g, b.
    function EllesmereUI.CompareGroupLabel(name, r, g, b)
        local pre, post = EllesmereUI.Lf("%1$s (group)", "\1"):match("^(.-)\1(.*)$")
        local hex = EllesmereUI.HexColor(r * 0.6, g * 0.6, b * 0.6)
        local function Pale(t) return (t and t:find("%S")) and (t:match("^%s*") .. hex .. t:match("^%s*(.-)%s*$") .. "|r" .. t:match("%s*$")) or "" end
        return Pale(pre) .. (tostring(name):gsub("|", "||")) .. Pale(post)
    end
    -- What the dialog's line of B's group e says (Take.GroupLine): its name,
    -- what becomes of it, its notes, and the bars of it A has elsewhere (gone).
    function Spells.TbbGroupInfo(ns, pb, P, e)
        local aN, bN, mate = ShortName(S.aName), ShortName(S.bName), e.mate
        local g = { mode = mate and "join" or "new", name = e.name, own = e.own ~= nil, miss = 0, have = 0, notes = {}, gone = {} }
        local function Note(text, warn) g.notes[#g.notes + 1] = { text = text, warn = warn } end
        for _, k in ipairs(e.keys) do
            local i = P.a.has[k]
            if k:sub(1, 2) == "n:" then i = nil
            elseif not i then g.miss = g.miss + 1 end
            if i and not (mate and mate.set[k]) then
                local b = P.a.bars[i]
                local at = P.a.byId[ns.TBBBarGroupID(b)]
                g.gone[#g.gone + 1] = { part = ns._TBBCompareLabel and ns._TBBCompareLabel(b) or tostring(b.name), a = "", b = P.already,
                    icon = ns._TBBBarIcon and ns._TBBBarIcon(b) or nil, gone = true,
                    reason = (at and EllesmereUI.Lf("'%1$s' has this bar already, in the group '%2$s'.", aN, at.name)
                        or EllesmereUI.Lf("'%1$s' has this bar already, without a group.", aN)) .. " " .. EllesmereUI.L("It stays where it is.") }
            end
        end
        if mate then
            g.have, g.own = #mate.keys, mate.own ~= nil
            if mate.name ~= e.name then g.from = EllesmereUI.Lf("Group '%1$s' in '%2$s'.", e.name, bN) end
            g.name = mate.name
            g.tip = EllesmereUI.L("Takes width, height, orientation and strata from your group.")
            return g
        end
        g.tip = EllesmereUI.L("Comes with its name, grow direction, spacing and place on screen.")
        local tb = pb.trackedBuffBars
        local raw = type(tb.groups) == "table" and tb.groups[tostring(e.gid)] or nil
        if raw and raw.globalKey then Note(EllesmereUI.Lf("Shared by all specs in '%1$s', here for this spec only", bN)) end
        local same = false
        for _, a in ipairs(P.a.groups) do same = same or (e.own ~= nil and a.own == e.own) end
        if same then Note(EllesmereUI.Lf("'%1$s' has another group of this name", aN), true)
        elseif not e.own and P.a.byId[e.gid] then Note(EllesmereUI.Lf("Gets a new number: '%1$s' has a '%2$s' already", aN, e.name)) end
        return g
    end
    -- B's group values, read raw: a global group's from B's registry.
    function Spells.TbbGroupVals(ns, pb, tb, gB, mp)
        local g = type(tb.groups) == "table" and tb.groups[tostring(gB)] or nil
        mp = mp or ModProf(true)
        local reg = type(mp) == "table" and type(mp.tbbGlobalGroups) == "table" and mp.tbbGlobalGroups or nil
        local e = g and g.globalKey and reg and reg[g.globalKey]
        if type(e) == "table" then return { grow = e.grow or "DOWN", spacing = e.spacing or 2, name = e.name, pos = e.pos } end
        local v = { grow = (g and g.grow) or (gB == 1 and tb.groupGrowDirection) or "DOWN", name = g and g.name }
        if g and g.spacing ~= nil then v.spacing = g.spacing elseif gB == 1 and tb.groupSpacing ~= nil then v.spacing = tb.groupSpacing else v.spacing = 2 end
        for j, b in ipairs(tb.bars) do
            if b.enabled ~= false and ns.TBBBarGroupID(b) == gB then
                v.pos = type(pb.tbbPositions) == "table" and pb.tbbPositions[tostring(j)] or nil
                break
            end
        end
        return v
    end
    -- Tracking Bars: B's bars that A lacks (by the page's keys; none without a
    -- spell), one dialog line each. A copy of B's bar and position goes to the
    -- end of A's list: A's bars, indices and Unlock links stay. Its group: A's
    -- that is B's (Spells.TbbPairs), else a new local one, one for the whole
    -- import (into: B's gid -> A's). Nothing where A has its key by now.
    -- Returns true when the bar was added.
    function Spells.TbbAdd(bi, want, into)
        local ns, DeepCopy = CDM(), EllesmereUI.Lite.DeepCopy
        local pb = Spec(S.spellB)
        local tb = pb and type(pb.trackedBuffBars) == "table" and pb.trackedBuffBars or nil
        local b = tb and type(tb.bars) == "table" and tb.bars[bi]
        if not (ns and DeepCopy and type(b) == "table") then return end
        local t = ns.GetTrackedBuffBars()
        t.bars = t.bars or {}
        local bars = t.bars
        -- by how many of its like each profile has: the second of two like bars
        -- may come first (a group's), and then holds the first's key
        local function Like(list)
            local n, base = 0, want:gsub("#%d+$", "")
            for _, k in ipairs(ns._TBBCompareKeys(list)) do if k:gsub("#%d+$", "") == base then n = n + 1 end end
            return n
        end
        if Like(bars) >= Like(tb.bars) then return end
        local gB = ns.TBBBarGroupID(b)
        local P, gA = gB ~= 0 and Spells.TbbPairs() or nil, nil
        if P then
            local e = P.b.byId[gB]
            gA = into and P.a.byId[into[gB] or false] and into[gB] or e and e.mate and e.mate.gid or nil
        end
        local nb = DeepCopy(b)
        if nb.stylePresetName and not (ns.FindTBBStylePreset and ns.FindTBBStylePreset(nb.stylePresetName)) then nb.stylePresetName = nil end
        local new = gB ~= 0 and not gA
        if new then
            gA = ns.TBBFreeGroupID()
            if into then into[gB] = gA end
        end
        ns.AddTrackedBuffBarCopy(nb, type(pb.tbbPositions) == "table" and pb.tbbPositions[tostring(bi)] or nil,
            gA or 0, new and Spells.TbbGroupVals(ns, pb, tb, gB) or nil)
        if ns.RescanBuffSoundFlag then ns.RescanBuffSoundFlag() end   -- the first bar with a sound
        return true
    end
    function Spells.TbbSlots()
        if EllesmereUI:GetActiveModule() ~= CDM_FOLDER or EllesmereUI:GetActivePage() ~= "Tracking Bars" or S.peekBuild then
            return {}
        end
        local ns = CDM()
        if not (ns and ns._TBBCompareKeys and ns.TBBBarGroupID and ns.GetTrackedBuffBars and S.spellB) then return {} end
        local pb = Spec(S.spellB)
        local tb = pb and type(pb.trackedBuffBars) == "table" and pb.trackedBuffBars or nil
        local okA, ta = pcall(ns.GetTrackedBuffBars)
        if not (tb and type(tb.bars) == "table" and okA and type(ta) == "table") then return {} end
        local aBars = ta.bars or {}
        local aKeys, bKeys = ns._TBBCompareKeys(aBars), ns._TBBCompareKeys(tb.bars)
        local have = {}
        for _, k in ipairs(aKeys) do have[k] = true end
        local slot = { title = EllesmereUI.L("New bars"), frame = _G.EllesmereUIFrame, items = {}, note = EllesmereUI.L("Added to this spec only") }
        -- the groups with their bars first, then the loose bars, as in the menu
        local order, groups, rank, into, P = {}, {}, {}, {}, Spells.TbbPairs()
        local function Has(k)
            local okL, tl = pcall(ns.GetTrackedBuffBars)
            if not (okL and type(tl) == "table") then return false end
            for _, x in ipairs(ns._TBBCompareKeys(tl.bars or {})) do if x == k then return true end end
            return false
        end
        Spells.tbbRoot = Spells.tbbRoot or (EllesmereUI._UndoUnlockRoot and EllesmereUI._UndoUnlockRoot(function() Spells.tbbMain = Spells.tbbMain or {}; return Spells.tbbMain end))
        local function Build() if ns.BuildTrackedBuffBars then ns.BuildTrackedBuffBars() end end
        for bi, b in ipairs(tb.bars) do
            local k = bKeys[bi]
            if not have[k] and k:sub(1, 2) ~= "n:" then
                local gB = ns.TBBBarGroupID(b)
                if gB ~= 0 and not order[gB] then
                    rank[#rank + 1] = gB
                    groups[gB] = P and P.b.byId[gB] and Spells.TbbGroupInfo(ns, pb, P, P.b.byId[gB]) or nil
                    order[gB] = {}
                end
                order[gB] = order[gB] or {}
                order[gB][#order[gB] + 1] = bi
            end
        end
        rank[#rank + 1] = 0
        for _, gB in ipairs(rank) do
            for _, bi in ipairs(order[gB] or {}) do
                local b, k = tb.bars[bi], bKeys[bi]
                local it
                it = { part = ns._TBBCompareLabel and ns._TBBCompareLabel(b) or tostring(b.name),
                    a = EllesmereUI.L("None"), b = EllesmereUI.L("New bar"), grp = groups[gB], icon = ns._TBBBarIcon and ns._TBBBarIcon(b) or nil,
                    tbbKey = k, spell = true, frame = slot.frame, kind = "toggle", val = { n = 1, true },
                    get = function() return Has(k) end,
                    -- runs only with true (undo's record passes false), and
                    -- adds once: the second of two like bars has the first's
                    -- key where A lacks that one, so Has never says yes
                    set = function(v)
                        if v == true and not it.held and Spells.TbbAdd(bi, k, into) then it.held = true end
                    end,
                    deepFn = Spells.tbbRoot,
                    build = Build, after = Build }
                slot.items[#slot.items + 1] = it
            end
        end
        if #slot.items == 0 then return {} end
        return { slot }
    end

    -- CDM Bars: B's bars that A lacks (by key), one dialog line each. The bar
    -- goes to the end of A's list: overrides name a bar by its place there.
    -- A spell lives on one bar of its family, so B's list takes it off A's.
    local CDM_FIXED = { none = true, mouse = true, partyframe = true, playerframe = true }
    function Spells.CdmBars(isB)
        local p = ModProf(isB)
        local bars = type(p) == "table" and type(p.cdmBars) == "table" and p.cdmBars.bars
        return type(bars) == "table" and bars or {}
    end
    function Spells.CdmBarAt(key)
        for i, bd in ipairs(Spells.CdmBars(false)) do
            if type(bd) == "table" and bd.key == key then return i, bd end
        end
    end
    -- How many more custom bars fit (AddCDMBar's count).
    -- How many override values (spec and conditional) name bar i of a profile.
    function Spells.CdmBarOv(prof, i)
        local n, pre = 0, CDM_FOLDER .. FS .. table.concat({ "cdmBars", "bars", tostring(i), "" }, PS)
        for _, store in ipairs({ prof and prof.specOverrides or false, prof and prof.condOverrides or false }) do
            for _, e in ipairs(type(store) == "table" and store or {}) do
                for _, vals in pairs(type(e.values) == "table" and e.values or {}) do
                    for fk in pairs(type(vals) == "table" and vals or {}) do
                        if type(fk) == "string" and fk:sub(1, #pre) == pre then n = n + 1 end
                    end
                end
            end
        end
        return n
    end
    -- The undo root beside profile and spell store: the Unlock links and A's layouts.
    function Spells.CdmRoot()
        Spells.cdmMain = Spells.cdmMain or {}
        local prof = EllesmereUI.GetActiveProfileData()
        Spells.cdmMain.layout = type(prof) == "table" and prof.specUnlockOverrides or nil
        Spells.cdmUndoRoot = Spells.cdmUndoRoot or (EllesmereUI._UndoUnlockRoot
            and EllesmereUI._UndoUnlockRoot(function() return Spells.cdmMain end))
        return Spells.cdmUndoRoot and Spells.cdmUndoRoot() or nil
    end
    -- After the import, its undo and redo: the bars are built from the list; a
    -- bar no longer in it gives up its frame and mover (as RemoveCDMBar).
    Spells.cdmAdded = {}
    function Spells.CdmBarsAfter()
        local ns = CDM()
        if not ns then return end
        for key in pairs(Spells.cdmAdded) do
            local fr = ns.cdmBarFrames and ns.cdmBarFrames[key]
            if fr and not Spells.CdmBarAt(key) then
                EllesmereUI.SetElementVisibility(fr, false)
                ns.cdmBarFrames[key] = nil
                if ns.cdmBarIcons then ns.cdmBarIcons[key] = nil end
                if EllesmereUI.UnregisterUnlockElement then EllesmereUI:UnregisterUnlockElement("CDM_" .. key) end
            end
        end
        Spells.Rescan(ns)
        for _, fn in ipairs({ "BuildAllCDMBars", "RegisterCDMUnlockElements", "RebuildSpellRouteMap", "CollectAndReanchor" }) do
            if ns[fn] then pcall(ns[fn]) end
        end
        -- the page falls back to the last bar, which may be the hidden one
        local PV = EllesmereUI.PageVariants
        local v = PV and PV(CDM_FOLDER, CDM_PAGE)
        local _, bd = Spells.CdmBarAt(v and v.currentKey)
        if bd and bd.isGhostBar and EllesmereUI._setCDMBar then EllesmereUI._setCDMBar("cooldowns") end
    end
    -- What the preview's redraw writes, inside the step: the new bar, the
    -- selected one and every bar that gave up a spell (Spells.ListSettle).
    function Spells.CdmBarsSettle()
        local PV = EllesmereUI.PageVariants
        local v = PV and PV(CDM_FOLDER, CDM_PAGE)
        local keys = Spells.cdmTouched or {}
        -- all bars are there now: an overflow onto one that did not come goes
        for key in pairs(Spells.cdmAdded) do
            local _, bd = Spells.CdmBarAt(key)
            if bd and bd.overflowTarget and not Spells.CdmBarAt(bd.overflowTarget) then bd.overflowTarget = nil end
        end
        if v and v.currentKey then keys[v.currentKey] = true end
        for key in pairs(keys) do Spells.ListSettle(key) end
        Spells.cdmTouched = nil
    end
    -- B's entries for one bar, without gaps.
    function Spells.CdmSrc(prof, key)
        local bs = type(prof) == "table" and type(prof.barSpells) == "table" and prof.barSpells[key]
        local src = {}
        if type(bs) ~= "table" then return src, nil end
        for _, id in ipairs(type(bs.assignedSpells) == "table" and bs.assignedSpells or {}) do
            if id ~= 0 then src[#src + 1] = id end
        end
        return src, bs
    end
    -- Adds B's bar to A unless A has it or is full: its settings as B shows
    -- them without overrides, B's place on screen, and for an enabled bar B's
    -- spells of this spec.
    function Spells.CdmBarAdd(key)
        local ns, DC = CDM(), EllesmereUI.Lite.DeepCopy
        local pa = ModProf(false)
        if not (ns and DC and pa and ns.BuildAllCDMBars) or Spells.CdmBarAt(key) or ns.CustomBarRoom() < 1 then return end
        local copy, def = BuildCopy(CDM_FOLDER), nil
        if copy then ApplyOverrides(CDM_FOLDER, copy, true) end
        for _, bd in ipairs(copy and copy.cdmBars and copy.cdmBars.bars or {}) do
            if type(bd) == "table" and bd.key == key then def = bd; break end
        end
        if not def then return end
        local nb = DC(def)
        nb.visibilityOverride = nil   -- B's override marker; no override comes along
        -- the old Auras type, left where B has the module off (S.login)
        if nb.barType == "custom_buff" then nb.barType = "buffs" end
        -- nb.overflowTarget: maybe a bar of the same import (CdmBarsSettle)
        if type(nb.anchorTo) == "string" and not CDM_FIXED[nb.anchorTo] and nb.anchorTo:sub(1, 4) ~= "erb_" then nb.anchorTo = "none" end
        local pos, grow, layered = Ghosts.BPos(key, copy)
        if layered then nb.growDirection = grow end
        Spells.cdmAdded[key] = true
        Spells.cdmTouched = Spells.cdmTouched or {}
        Spells.cdmTouched[key] = true
        local ba = ns.AddCDMBarCopy(nb, pos)
        local src, bb = Spells.CdmSrc(Spec(S.spellB), key)
        if ba and bb then
            if type(bb.barSettings) == "table" then ba.barSettings = DC(bb.barSettings) end
            if nb.enabled ~= false and #src > 0 then Spells.CdmBarFill(ns, key, src, bb, Spec(S.spellB)) end
        end
        if ns.LayoutCDMBar then pcall(ns.LayoutCDMBar, key) end
        if ns.RegisterCDMUnlockElements then pcall(ns.RegisterCDMUnlockElements) end
    end
    -- B's list into the new bar, and which bars it took spells from.
    function Spells.CdmBarFill(ns, key, src, bb, pb)
        local prof = Spec(ns.GetActiveSpecProfiles())
        local hold = Spells.Holders(ns, prof, false, key, ns.IsBarBuffFamily(key) and true or false, true)
        Spells.cdmTouched = Spells.cdmTouched or {}
        Spells.cdmTouched[key] = true
        for _, id in ipairs(src) do if hold[id] then Spells.cdmTouched[hold[id]] = true end end
        Spells.WriteList(key, src, bb, pb)
    end
    -- The class's other specs B has spells in for this bar and A has a spell
    -- store for (one never played, or still waiting for its first setup after
    -- a profile import, is left alone).
    function Spells.CdmOthers(ns, key, bd)
        local out = {}
        if bd.enabled == false or not ns.GetCDMSpecInfo then return out end
        local ok, info = pcall(ns.GetCDMSpecInfo)
        local okA, spA = pcall(ns.GetActiveSpecProfiles)
        local now = ns.GetActiveSpecKey()
        for _, s in ipairs(ok and okA and type(info) == "table" and info or {}) do
            local prof = s.key ~= now and s.hasData and spA[s.key]
            if type(prof) == "table" and not prof._importGhostMode then
                local src, bb = Spells.CdmSrc(S.spellB[s.key], key)
                if #src > 0 then out[#out + 1] = { key = s.key, name = s.name, prof = prof, src = src, bb = bb, pb = S.spellB[s.key] } end
            end
        end
        return out
    end
    -- B's list of another spec into that spec's store of A: WriteList under a
    -- root where the active spec's key names that store, with the calls that
    -- work on the icons on screen or the active spec's racials left out.
    function Spells.WriteOther(ns, key, o)
        local spA, now = ns.GetActiveSpecProfiles(), ns.GetActiveSpecKey()
        local shim = {}
        for k, v in pairs(spA) do shim[k] = v end
        shim[now], shim[FS] = o.prof, spA[now]   -- still scanned for empty slot ids
        local off = { "SetNativeRacial", "UpdateCustomBuffAuraTracking", "RefreshFocusKickProxies" }
        local kept, was = {}, EllesmereUI._cdmCompareSpecProfiles
        for _, f in ipairs(off) do kept[f] = ns[f] end
        local depth = S.PushBack(function()
            EllesmereUI._cdmCompareSpecProfiles, ns._cdmStoreMemo = was, nil
            for _, f in ipairs(off) do ns[f] = kept[f] end
        end)
        for _, f in ipairs(off) do ns[f] = nil end
        EllesmereUI._cdmCompareSpecProfiles, ns._cdmStoreMemo = shim, nil
        local ok, err = pcall(function()
            local ba = ns.GetBarSpellData(key)
            ba.assignedSpells = {}
            if type(o.bb.barSettings) == "table" then ba.barSettings = EllesmereUI.Lite.DeepCopy(o.bb.barSettings) end
            Spells.WriteList(key, o.src, o.bb, o.pb, nil, nil, true)
        end)
        S.Unwind(depth)
        if not ok then geterrorhandler()(err) end
        local nat = EllesmereUI.CharData("cdmNativeRacials")
        nat = type(nat) == "table" and nat[o.key]
        if type(nat) == "table" then for _, id in ipairs(o.src) do nat[id] = nil end end
    end
    function Spells.CdmHasOther(o, key)
        local bs = type(o.prof.barSpells) == "table" and o.prof.barSpells[key]
        return type(bs) == "table" and type(bs.assignedSpells) == "table" and #bs.assignedSpells > 0
    end
    -- Spells Blizzard's Cooldown Manager keeps in Not Displayed for this spec
    -- ({ [id] = true }): no icon of theirs shows in game. nil: not readable now.
    function Spells.BlizzHidden(ns, buff)
        local st, evc = _G.CooldownViewerSettings, Enum and Enum.CooldownViewerCategory
        if not (st and st.GetDataProvider and evc and ns.CDMGetProviderDisplayData) then return nil end
        local ok, provider = pcall(st.GetDataProvider, st)
        local _, info = ns.CDMGetProviderDisplayData(ok and provider or nil)
        if not info then return nil end
        return Spells.HiddenSet(ns, buff, info)
    end
    -- From Blizzard's entries ({ spellID, overrideSpellID, category }): spell
    -- -> hidden there (true) or shown (false), for one family (buff or not).
    function Spells.HiddenSet(ns, buff, info)
        local evc = Enum.CooldownViewerCategory
        local set, hid = {}, buff and evc.HiddenPassive or evc.HiddenActive
        local function Add(v, h)
            if type(v) ~= "number" or (issecretvalue and issecretvalue(v)) or v <= 0 then return end
            for _, k in ipairs({ v, ns.NormalizeToBase and ns.NormalizeToBase(v) or v }) do
                if set[k] ~= false then set[k] = h end
            end
        end
        for _, x in pairs(info) do
            local h = x.category == hid
            -- the other family's hidden entries say nothing about this one
            if h or (x.category ~= evc.HiddenActive and x.category ~= evc.HiddenPassive) then
                Add(x.spellID, h)
                Add(x.overrideSpellID, h)
            end
        end
        return set
    end
    -- A spell's icon and name in one text, as the dialog lists them.
    function Spells.IconText(ns, barKey, id, name, raw)
        local ok, tex = pcall(Spells.Icon, ns, barKey, id, raw)
        return (ok and tex and ("|T" .. tex .. ":15:15:0:0:64:64:5:59:5:59|t ") or "") .. (tostring(name):gsub("|", "||"))
    end
    -- What a bar's list takes in one spec: groups { from = A's bar name (nil:
    -- on no list, so maybe shown on a default bar), names, texts (icon and
    -- name) }, the number of spells that leave a listed bar, and all spells.
    -- other: not the current spec, its spells go by their own names.
    function Spells.CdmMoves(ns, prof, bd, src, other)
        local buff = ns.IsBarBuffFamily(bd) and true or false
        local hold = Spells.Holders(ns, prof, false, bd.key, buff, true)
        local groups, at, n, all = {}, {}, 0, 0
        for _, id in ipairs(src) do
            if not ns.IsEmptySlotMarker(id) then
                all = all + 1
                local from = hold[id] or false
                local g = at[from]
                if not g then
                    g = { from = from and L(Spells.BarName(false, from)) or nil, names = {}, texts = {}, ids = {} }
                    at[from] = g
                    if from then table.insert(groups, at[false] and #groups or #groups + 1, g) else groups[#groups + 1] = g end
                end
                local k = EntryKey(ns, id)
                local name = SpellName(k, other)
                g.names[#g.names + 1] = name
                g.ids[#g.ids + 1] = id
                g.texts[#g.texts + 1] = Spells.IconText(ns, bd.key, id, name, other)
                if from then n = n + 1 end
            end
        end
        return groups, n, all
    end
    -- The same for another spec of the class, from the layout Blizzard keeps for
    -- it (its order and the player's changes, a default hidden by its flag); nil
    -- where it keeps none with an order (that spec never opened its settings).
    function Spells.BlizzHiddenSpec(ns, buff, specKey)
        local st, evc, CV = _G.CooldownViewerSettings, Enum and Enum.CooldownViewerCategory, _G.C_CooldownViewer
        if not (st and st.GetLayoutManager and evc and CV and CV.GetCooldownViewerCooldownInfo) then return nil end
        local ok, lm = pcall(st.GetLayoutManager, st)
        if not (ok and lm and lm.EnumerateLayouts) then return nil end
        local idx
        for i = 1, (GetNumSpecializations and GetNumSpecializations() or 0) do
            if tostring(C_SpecializationInfo.GetSpecializationInfo(i)) == tostring(specKey) then idx = i end
        end
        local class = select(3, UnitClass("player"))
        if not (idx and class) then return nil end
        local tag, layout = class * 10 + idx, nil
        local okP, id = pcall(lm.GetPreviouslyActiveLayoutIDForSpec, lm, tag)
        if okP and id and id ~= 0 and lm.GetLayout then layout = lm:GetLayout(id) end
        if not layout and not (okP and id == 0) then
            for _, l in lm:EnumerateLayouts() do
                if type(l) == "table" and l.classAndSpecTag == tag then layout = l; break end
            end
        end
        local order = type(layout) == "table" and layout.orderedCooldownIDs
        if type(order) ~= "table" or #order == 0 then return nil end
        local own = type(layout.cooldownInfo) == "table" and layout.cooldownInfo or {}
        local flag = Enum.CooldownSetSpellFlags and Enum.CooldownSetSpellFlags.HideByDefault
        local HIDE = { [evc.Essential or false] = evc.HiddenActive, [evc.Utility or false] = evc.HiddenActive,
            [evc.TrackedBuff or false] = evc.HiddenPassive, [evc.TrackedBar or false] = evc.HiddenPassive }
        local info = {}
        for _, cd in ipairs(order) do
            local okI, x = pcall(CV.GetCooldownViewerCooldownInfo, cd)
            if okI and type(x) == "table" and not (issecretvalue and issecretvalue(cd)) then
                local cat = x.category
                if flag and type(x.flags) == "number" and bit.band(x.flags, flag) ~= 0 then cat = HIDE[cat] or cat end
                local o = type(own[cd]) == "table" and tonumber(own[cd].category)
                info[#info + 1] = { spellID = x.spellID, overrideSpellID = x.overrideSpellID, category = o or cat }
            end
        end
        return Spells.HiddenSet(ns, buff, info)
    end
    -- The names of src's spells a hidden set hides (bb: the bar's own lists in
    -- B: a spell added by its ID draws its own icon).
    function Spells.IsNotShown(ns, set, id, bb)
        if not set then return false end
        local own = ns._myRacialsSet and ns._myRacialsSet[id]
        for _, t in ipairs({ "customSpellIDs", "customSpellDurations", "spellDurations", "customSpellGroups" }) do
            own = own or (type(bb) == "table" and type(bb[t]) == "table" and bb[t][id])
        end
        local h = set[id]
        if h == nil and id > 0 and ns.NormalizeToBase then h = set[ns.NormalizeToBase(id)] end
        return h and not own or false
    end
    -- Such spells in a spec's groups get the warning mark and go first (never cut
    -- by "and N more"); their names, for the line's tooltip.
    function Spells.MarkHidden(ns, groups, set, bb)
        local out = {}
        for _, g in ipairs(groups) do
            local hid, rest = { names = {}, texts = {}, ids = {} }, { names = {}, texts = {}, ids = {} }
            for i, id in ipairs(g.ids or {}) do
                local t = Spells.IsNotShown(ns, set, id, bb) and hid or rest
                if t == hid then out[#out + 1] = g.names[i] end
                t.names[#t.names + 1], t.ids[#t.ids + 1] = g.names[i], id
                t.texts[#t.texts + 1] = g.texts[i] .. (t == hid and (" " .. Take.WarnIcon()) or "")
            end
            for _, k in ipairs({ "names", "texts", "ids" }) do
                for _, v in ipairs(rest[k]) do hid[k][#hid[k] + 1] = v end
                g[k] = hid[k]
            end
        end
        return out
    end
    -- A spec line's tooltip says only what its lines do not: what the tick
    -- does (head), the spells Blizzard hides and what to do, or that its
    -- layout could not be read. A group cut by "and N more" is added by SubLines.
    function Spells.SpecTip(head, names, unread)
        local t
        local function Add(s) t = t and (t .. "\n" .. s) or s end
        if head then Add(Take.TipLine(Take.TIP_NAME, head)) end
        if #names > 0 then
            Add(Take.WarnIcon() .. " " .. Take.TipLine(Take.TIP_WARN, #names > 1
                and EllesmereUI.Lf("%1$s are not displayed in Blizzard CDM. Add them there to show them.", table.concat(names, ", "))
                or EllesmereUI.Lf("%1$s is not displayed in Blizzard CDM. Add it there to show it.", names[1])))
        end
        if unread then Add(Take.TipLine(Take.TIP_DIM, EllesmereUI.L("Spells not displayed in Blizzard CDM will not show"))) end
        return t
    end
    -- The dialog line under a spell list's import: which of the spells it adds
    -- (ids) Blizzard's Cooldown Manager does not display, or that this could not
    -- be read; nil when there is nothing to say.
    function Spells.HiddenRows(ns, buff, ids, bb)
        if #ids == 0 then return nil end
        local set, names = Spells.BlizzHidden(ns, buff), {}
        if not set then return { { text = EllesmereUI.L("Spells not displayed in Blizzard CDM will not show") } } end
        for _, id in ipairs(ids) do
            if not ns.IsEmptySlotMarker(id) and Spells.IsNotShown(ns, set, id, bb) then
                local k = EntryKey(ns, id)
                names[#names + 1] = type(k) == "string" and Spells.BuffName(k) or SpellName(k)
            end
        end
        if #names == 0 then return nil end
        return { { warn = true, text = #names > 1
            and EllesmereUI.Lf("%1$s are not displayed in Blizzard CDM. Add them there to show them.", table.concat(names, ", "))
            or EllesmereUI.Lf("%1$s is not displayed in Blizzard CDM. Add it there to show it.", names[1]) } }
    end
    -- The words before a group's spells (lead: its own), and the whole group for a tooltip.
    function Spells.CdmFrom(g)
        return g.lead or g.from and EllesmereUI.Lf("Moves from CDM Bar '%1$s':", g.from) or EllesmereUI.L("From Blizzard CDM:")
    end
    function Spells.CdmGroupTip(g)
        return Take.TipLine(Take.TIP_DIM, Spells.CdmFrom(g)) .. " " .. Take.TipLine(Take.TIP_NAME, table.concat(g.names, ", "))
    end
    function Spells.CdmBarSlots()
        if EllesmereUI:GetActiveModule() ~= CDM_FOLDER or EllesmereUI:GetActivePage() ~= CDM_PAGE or S.peekBuild then return {} end
        local ns = CDM()
        if not (ns and ns.BuildAllCDMBars and ns.GetBarSpellData and ns.GetActiveSpecProfiles and ns.IsBarBuffFamily
            and ns.IsEmptySlotMarker and S.spellB) then
            return {}
        end
        local names, slot = {}, { title = EllesmereUI.L("New bars"), frame = _G.EllesmereUIFrame, items = {} }
        for _, bd in ipairs(Spells.CdmBars(false)) do if bd.name then names[bd.name] = true end end
        local okA, spA = pcall(ns.GetActiveSpecProfiles)
        local pa, pb = okA and Spec(spA), Spec(S.spellB)
        local specName = "?"
        local okI, info = pcall(ns.GetCDMSpecInfo or function() end)
        for _, x in ipairs(okI and type(info) == "table" and info or {}) do
            if x.key == ns.GetActiveSpecKey() then specName = x.name end
        end
        local room, n, hidden = ns.CustomBarRoom(), 0, {}
        for i, bd in ipairs(Spells.CdmBars(true)) do
            local key = type(bd) == "table" and bd.key
            if key and not bd.isGhostBar and key ~= ns.GHOST_CD_BAR_KEY and key ~= ns.FOCUSKICK_BAR_KEY
                and key ~= "cooldowns" and key ~= "utility" and key ~= "buffs" and not Spells.CdmBarAt(key) then
                n = n + 1
                -- the old Auras type reads as the buff bar CdmBarAdd makes of it
                if bd.barType == "custom_buff" then
                    local v = {}
                    for f, x in pairs(bd) do v[f] = x end
                    v.barType, bd = "buffs", v
                end
                local name, off = L(bd.name or key), bd.enabled == false
                local never = not off and bd.barVisibility == "never"
                local reason = room < 1 and EllesmereUI.Lf("Maximum of %1$d custom bars reached", ns.MAX_CUSTOM_BARS or 20) or nil
                local src, bb = Spells.CdmSrc(pb, key)
                local groups, moves, count = {}, 0, 0
                if not off then groups, moves, count = Spells.CdmMoves(ns, pa, bd, src) end
                local others = Spells.CdmOthers(ns, key, bd)
                -- behind the bar's name, on hover
                local tips = {}
                if names[bd.name or key] then tips[#tips + 1] = EllesmereUI.Lf("'%1$s' has a bar of this name already", S.aName or "?") end
                if Ghosts.BLinked(key) then tips[#tips + 1] = EllesmereUI.L("Comes free-standing: its Unlock Mode link stays behind") end
                if Spells.CdmBarOv(S.bRoot, i) > 0 then
                    tips[#tips + 1] = EllesmereUI.Lf("Comes without the overrides '%1$s' has on it", S.bName or "?")
                end
                if not off and #src > 0 and ns.HasRPTSync and ns.HasRPTSync() then
                    tips[#tips + 1] = EllesmereUI.L("Synced specs follow this bar's racials, trinkets, potions and buff presets")
                end
                local again = not off and pb and Spells.OwnCount(ns, pb, key, src) or 0
                if again > 0 then
                    tips[#tips + 1] = EllesmereUI.Lf("New spells with settings of their own in '%1$s': %2$d. Import again for these settings.", S.bName or "?", again)
                end
                -- the lines under it: warnings, then the current spec's spells
                local rows, unread = {}, false
                if reason then
                    others = {}
                elseif off then
                    if #src > 0 then rows[1] = { warn = true, text = EllesmereUI.L("Arrives disabled and without its spells") } end
                else
                    -- a spell Blizzard hides in a spec: the warning mark after it, the tooltip says why
                    -- (the other specs from Blizzard's layout of each, where it keeps one)
                    local buff = ns.IsBarBuffFamily(bd) and true or false
                    if hidden[buff] == nil then hidden[buff] = Spells.BlizzHidden(ns, buff) or false end
                    unread = not hidden[buff] and count > 0
                    local not_ = Spells.MarkHidden(ns, groups, hidden[buff] or nil, bb)
                    for _, o in ipairs(others) do
                        o.set = Spells.BlizzHiddenSpec(ns, buff, o.key)
                    end
                    rows[#rows + 1] = { spec = #others > 0 and EllesmereUI.Lf("%1$s (current)", specName) or nil, lock = #others > 0, groups = groups,
                        text = count == 0 and EllesmereUI.Lf("No spells on this bar in '%1$s'", S.bName or "?") or nil,
                        tip = Spells.SpecTip(#others > 0 and EllesmereUI.L("The current spec always comes with the bar.") or nil, not_, unread) }
                end
                local at, ov0
                local bar = { part = name, a = EllesmereUI.L("None"),
                    b = off and EllesmereUI.L("Disabled") or EllesmereUI.L("New bar"), bWarn = off or nil,
                    -- hidden by its Visibility: said after the value, the tooltip says what it means
                    bTail = never and (" " .. Take.TipLine(Take.TIP_WARN, "(" .. EllesmereUI.L("Hidden") .. ")")) or nil, bTailText = never and (" (" .. EllesmereUI.L("Hidden") .. ")") or nil,
                    tipWarn = never and EllesmereUI.L("Bar visibility is 'Never': the bar stays hidden until you change it.") or nil,
                    tbbKey = key, cdmBar = true, never = never, moves = moves, count = count, specName = specName,
                    rows = rows, tip = #tips > 0 and table.concat(tips, "\n") or nil,
                    spell = true, frame = slot.frame, kind = "toggle", offByDefault = true, reason = reason,
                    val = { n = 1, true },
                    get = function() return Spells.CdmBarAt(key) ~= nil end,
                    -- runs only with true (undo's record passes false)
                    set = function(v)
                        if v ~= true then return end
                        Spells.CdmBarAdd(key)
                        if not at then
                            at = Spells.CdmBarAt(key)
                            ov0 = at and Spells.CdmBarOv(EllesmereUI.GetActiveProfileData(), at)
                        end
                    end,
                    -- no undo once an override was made on the bar: it names
                    -- the bar by its place, which the undo would free
                    guard = function()
                        return not at or Spells.CdmBarOv(EllesmereUI.GetActiveProfileData(), at) == ov0
                    end,
                    deepFn = Spells.CdmRoot, after = Spells.CdmBarsAfter, settle = Spells.CdmBarsSettle }
                slot.items[#slot.items + 1] = bar
                -- a line per other spec, never ticked for the user: that spec's bars change
                for j, o in ipairs(others) do
                    local og, om, oc = Spells.CdmMoves(ns, o.prof, bd, o.src, true)
                    local oh = Spells.MarkHidden(ns, og, o.set, o.bb)
                    slot.items[#slot.items + 1] = { part = EllesmereUI.Lf("%1$s: %2$s spells", name, o.name), a = EllesmereUI.L("None"), b = "",
                        withBar = key, moves = om, count = oc, specName = o.name,
                        row = { spec = o.name, groups = og,
                            tip = Spells.SpecTip(EllesmereUI.Lf("Ticked: your %1$s bars change too.", o.name), oh, not o.set) },
                        spell = true, frame = slot.frame, kind = "toggle", offByDefault = true, val = { n = 1, true },
                        get = function() return Spells.CdmBarAt(key) ~= nil and Spells.CdmHasOther(o, key) end,
                        set = function(v)
                            if v ~= true then return end
                            bar.set(true)
                            if not Spells.CdmBarAt(key) or Spells.CdmHasOther(o, key) then return end
                            Spells.WriteOther(ns, key, o)
                            if ns.MaybePropagateRPT then pcall(ns.MaybePropagateRPT) end
                        end,
                        guard = bar.guard, deepFn = bar.deepFn, after = bar.after, settle = bar.settle }
                end
            end
        end
        if n == 0 then return {} end
        slot.note = room > 0 and room < n and EllesmereUI.Lf("Room for %1$d more", room) or EllesmereUI.L("Each spell can be on one bar only")
        slot.tip = EllesmereUI.L("Goes to the end of your bar list.") .. "\n" .. EllesmereUI.Lf("Keeps its place on screen from '%1$s'.", S.bName or "?")
            .. "\n" .. EllesmereUI.L("Its spells leave the bars they are on now.")
        slot.tipFoot = EllesmereUI.L("One undo takes everything back.")
        return { slot }
    end
    -- B's bars A lacks, as dialog lines: a module's own (Data Bars:
    -- EllesmereUI._compareBars[folder]() -> { key, text, has, add, after, keep }
    -- or { key, text, why } each), Tracking Bars or CDM Bars, by page.
    function Spells.BarSlots()
        local tiles = Take.TileSlots()
        if tiles then return tiles end
        local own = EllesmereUI._compareBars and EllesmereUI._compareBars[EllesmereUI:GetActiveModule()]
        if own then
            local slot = { title = EllesmereUI.L("New bars"), frame = _G.EllesmereUIFrame, items = {} }
            for _, e in ipairs(not S.peekBuild and own() or {}) do
                slot.items[#slot.items + 1] = { part = e.text, a = EllesmereUI.L("None"), b = EllesmereUI.L("New bar"),
                    tbbKey = e.key, reason = e.why, item = true, spell = true, frame = slot.frame, kind = "toggle",
                    val = { n = 1, true }, get = e.has, after = e.after, keep = e.keep,
                    -- runs only with true (undo's record passes false)
                    set = function(v) if v == true and not e.has() then e.add() end end }
            end
            return #slot.items > 0 and { slot } or {}
        end
        local t = Spells.TbbSlots()
        return #t > 0 and t or Spells.CdmBarSlots()
    end

    -- Labels for the tab tooltip: one per spell.
    function Spells.Count(folder, page, key)
        if folder == CDM_FOLDER and page == Spells.GLOW_PAGE then return Spells.GlowCount() end
        if folder ~= CDM_FOLDER or page ~= CDM_PAGE or key == nil then return 0, nil end
        local res, n = Spells.Bar(key)
        local labels = {}
        for _, e in pairs(res or {}) do
            if not e.movedOnly then
                labels[#labels + 1] = EllesmereUI.Lf("Spell: %1$s", e.name)
                    .. ((e.onlyA or e.onlyB) and (" " .. Take.OnlyTag(e.onlyB)) or "")
            end
        end
        table.sort(labels)
        n = res and n or 0
        -- the bar's spell list (order and members): a dialog line, one count;
        -- a spell that only moved counts in it, not on its own
        local ls = Spells.ListSlot(key)
        if ls then
            n = n + 1
            table.insert(labels, 1, ls.title)   -- first: never cut by "and N more"
        end
        if n == 0 then return 0, nil end
        return n, labels
    end
    -- The menu count's hint: a bar's list is imported by the page's dialog.
    function Take.ListHint(folder, page, key)
        if folder ~= CDM_FOLDER or page ~= CDM_PAGE or not Spells.ListSlot(key) then return nil end
        return EllesmereUI.L("Spell list: select the bar, then Import at the top")
    end

    -- The preview's icons (EllesmereUI._cdmHeaderPreview._previewSlots): a
    -- count circle and a compare-color edge on each icon whose spell differs, its
    -- card on hover. Motion only: clicks reach the icon (its spell menu).
    local marks = setmetatable({}, { __mode = "k" })
    local function SlotKey(ns, slot, bars, barKey)
        local isBuff = ns.IsBarBuffFamily and bars and ns.IsBarBuffFamily(bars)
        local id
        if isBuff then id = slot._previewSpellID end
        if not id then
            local okS, sp = pcall(ns.GetActiveSpecProfiles)
            local prof = okS and Spec(sp) or nil
            local bs = prof and prof.barSpells and prof.barSpells[barKey]
            id = bs and bs.assignedSpells and bs.assignedSpells[slot._slotIdx]
            if (not id or id == 0) and slot._previewSpellID then id = slot._previewSpellID end
        end
        return id and (EntryKey(ns, id))
    end
    local function Mark(slot)
        local m = marks[slot]
        if m then return m end
        m = CreateFrame("Frame", nil, slot)
        m:SetAllPoints()
        m:SetFrameLevel(slot:GetFrameLevel() + 12)
        m:EnableMouse(false)
        -- at rest a 2px line in a 1px black frame at the icon's bottom edge and
        -- a 14px fade above it, on every bar alike, under the icon's texts
        -- (m._low); hovered, a 1px outline 1px outside the
        -- icon and the card docked under it (the slot's own hover and
        -- clicks pass through the gate, as on a row). Physical pixels of the
        -- preview's own scale (UIParent's, not the panel's): m._seat.
        m._low = CreateFrame("Frame", nil, m)
        m._low:SetAllPoints()
        m._low:EnableMouse(false)
        m._edge = m._low:CreateTexture(nil, "OVERLAY", nil, 7)
        m._edge:SetColorTexture(CMP_R, CMP_G, CMP_B, 1)
        m._edgeDark = m._low:CreateTexture(nil, "OVERLAY", nil, 6)
        m._edgeDark:SetColorTexture(0, 0, 0, 1)
        m._fade = m._low:CreateTexture(nil, "OVERLAY", nil, 5)
        -- a spell that only changed place (m._dashed): the line in four dashes
        m._dash = {}
        for i = 1, 4 do
            m._dash[i] = m._low:CreateTexture(nil, "OVERLAY", nil, 7)
            m._dash[i]:SetColorTexture(CMP_R, CMP_G, CMP_B, 1)
        end
        local frame = {}
        -- top, bottom, left, right: two corners each, 2px out (1px gap + line)
        local FRAME_PTS = { { "TOPLEFT", -2, 2, "TOPRIGHT", 2, 2 }, { "BOTTOMLEFT", -2, -2, "BOTTOMRIGHT", 2, -2 },
                            { "TOPLEFT", -2, 2, "BOTTOMLEFT", -2, -2 }, { "TOPRIGHT", 2, 2, "BOTTOMRIGHT", 2, -2 } }
        for i = 1, 4 do
            local t = m:CreateTexture(nil, "OVERLAY", nil, 7)
            t:SetColorTexture(CMP_R, CMP_G, CMP_B, 1)
            t:Hide()
            frame[i] = t
        end
        function m._seat()
            local es, perfect = m:GetEffectiveScale(), EllesmereUI.PP.perfect
            local px = (type(es) == "number" and es > 0 and type(perfect) == "number") and perfect / es or 1
            -- a glow's row (Bar Glows), as wide as the page: at its left edge
            local left = m._vert and m._cmpSpellBar == Spells.GLOWS
            -- under the text overlay and its keybind badge (two levels below it)
            local txt = slot._pvTextOverlay
            m._low:SetFrameLevel(txt and math.max(1, txt:GetFrameLevel() - 3) or m:GetFrameLevel())
            local w, h = m:GetWidth() or 0, m:GetHeight() or 0
            local e, dk, fd = m._edge, m._edgeDark, m._fade
            e:ClearAllPoints(); dk:ClearAllPoints(); fd:ClearAllPoints()
            -- a small icon keeps half of the rest of its picture clear
            local side = math.floor((left and w or h) / px + 0.5)
            local deep = math.max(1, math.min(14, math.floor((side - 4) / 2))) * px
            if left then
                dk:SetPoint("TOPLEFT", m, "TOPLEFT", 0, 0)
                dk:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 0, 0)
                dk:SetWidth(4 * px)
                e:SetPoint("TOPLEFT", m, "TOPLEFT", px, -px)
                e:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", px, px)
                e:SetWidth(2 * px)
                fd:SetPoint("TOPLEFT", m, "TOPLEFT", 4 * px, 0)
                fd:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 4 * px, 0)
                fd:SetWidth(deep)
            else
                dk:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 0, 0)
                dk:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", 0, 0)
                dk:SetHeight(4 * px)
                e:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", px, px)
                e:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", -px, px)
                e:SetHeight(2 * px)
                fd:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", 0, 4 * px)
                fd:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", 0, 4 * px)
                fd:SetHeight(deep)
            end
            if CreateColor and fd.SetGradient then
                fd:SetColorTexture(1, 1, 1, 1)
                fd:SetGradient(left and "HORIZONTAL" or "VERTICAL",
                    CreateColor(CMP_R, CMP_G, CMP_B, 0.95), CreateColor(CMP_R, CMP_G, CMP_B, 0))
            else
                fd:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.4)
            end
            local on = not m._ghost
            dk:SetShown(on); fd:SetShown(on)
            e:SetShown(on and not m._dashed)
            -- the dashes 3px apart, centred in the frame
            local wide = math.floor(w / px + 0.5)
            local len = math.max(1, math.floor((wide - 2 - 9) / 4))
            local x0 = math.max(1, math.floor((wide - 4 * len - 9) / 2))
            for i, t in ipairs(m._dash) do
                t:ClearAllPoints()
                t:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", (x0 + (len + 3) * (i - 1)) * px, px)
                t:SetSize(len * px, 2 * px)
                t:SetShown(on and m._dashed and true or false)
            end
            for i, pt in ipairs(FRAME_PTS) do
                local t = frame[i]
                t:ClearAllPoints()
                t:SetPoint(pt[1], m, pt[1], pt[2] * px, pt[3] * px)
                t:SetPoint(pt[4], m, pt[4], pt[5] * px, pt[6] * px)
                if i <= 2 then t:SetHeight(px) else t:SetWidth(px) end
            end
        end
        local function Framed(on) for i = 1, 4 do frame[i]:SetShown(on) end end
        local hit = CreateFrame("Frame", nil, m)
        hit:SetAllPoints()
        hit:SetFrameLevel(m:GetFrameLevel() + 1)
        hit:SetMouseClickEnabled(false)
        EllesmereUI.PadHint(hit, "nodeignore")
        hit:SetScript("OnEnter", function()
            if not m._diffs then return end
            -- an icon's card has Import all only, no button per line (a lone
            -- importable line gets it too; lines that cannot go together
            -- keep their own buttons)
            local glow = m._cmpSpellBar == Spells.GLOWS
            local acts = glow and Spells.GlowActs(m, hit) or Take.CardActs(m, m._diffs, hit)
            if acts and not glow then
                local n = 0
                for _ in pairs(acts.take) do n = n + 1 end
                if not acts.all and n == 1 then
                    acts.all, acts.allN = function() Take.Badge(m, nil, true) end, 1
                end
                if acts.all then acts.take = nil end
            end
            -- nothing to import on the icon itself (moved, or in one profile only): the
            -- page's dialog, with only the bar's spell list ticked
            if not glow and not (acts and (acts.all or (acts.take and next(acts.take) ~= nil))) and not Take.Why() then
                local res = Spells.Bar(m._cmpSpellBar)
                local r = res and res[m._cmpSpellKey]
                if r and not r.away and (r.movedOnly or r.onlyA or r.onlyB) and Spells.ListSlot(m._cmpSpellBar) then
                    acts = { dock = m, hit = hit, allText = EllesmereUI.L("Open Import"),
                        all = function() HideCard(); Take.OpenDialog({ list = true }) end }
                end
            end
            if glow then
                acts.slim = true   -- as wide as its text: a glow's bar spans the page
                if not m._vert then acts.title = m._title end
            end
            ShowCard(m, m._diffs, Take.WithNote(Take.Footer(m, true, acts and acts.locked), acts), acts or { dock = m, hit = hit })
            Framed(true)
            Take.cardOnHide = function() Framed(false) end
        end)
        hit:SetScript("OnLeave", function()
            if Take.cardDock == m and Take.CardOver() then return end
            if Take.cardOwner == m then HideCard() end
        end)
        hit:SetPropagateMouseClicks(true)
        hit:SetPropagateMouseMotion(true)
        m._hit = hit
        marks[slot] = m
        -- A pooled slot (a rebuild of the header, e.g. after Hold to Peek)
        -- would bury the mark as foreign: it rides on the slot instead.
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Gen and Pool.Gen(slot) then
            Pool.Attach(slot, m, nil, function(h) h:Hide(); h._diffs = nil end)
        end
        return m
    end
    function Spells.ClearMarks()
        for _, m in pairs(marks) do
            if Take.cardOwner == m then HideCard() end
            m:Hide(); m._diffs = nil
        end
        for _, g in ipairs(Spells.ghosts) do g:Hide() end
    end
    -- A's lists of the current spec changed since the last look: a write (the
    -- picker, a drag and a removal tell no one), so every bar counts again.
    function Spells.ListsChanged()
        local ns = CDM()
        local ok, sp = pcall(ns and ns.GetActiveSpecProfiles)
        local prof = ok and Spec(sp)
        local t = {}
        for k, bs in pairs(prof and type(prof.barSpells) == "table" and prof.barSpells or {}) do
            if type(bs) == "table" then
                t[#t + 1] = tostring(k) .. "=" .. table.concat(type(bs.assignedSpells) == "table" and bs.assignedSpells or {}, ",")
                    .. "|" .. table.concat(type(bs.buffDisplayOrder) == "table" and bs.buffDisplayOrder or {}, ",")
            end
        end
        table.sort(t)
        local sig, was = table.concat(t, ";"), S.listSig
        S.listSig = sig
        return was ~= nil and was ~= sig
    end
    -- The preview redrawn (its slots hold other spells now): marked again.
    -- Update is set anew by each build of the header, so it is hooked anew.
    function Spells.Watch(pf)
        if not pf.Update or pf._cmpUpdate == pf.Update then return end
        hooksecurefunc(pf, "Update", function()
            if not S.active or S.peeking or EllesmereUI._prebuilding or EllesmereUI._cdmCompareSpecProfiles then return end
            if Spells.ListsChanged() then EllesmereUI.CompareWrite() else RequestWalk() end
        end)
        pf._cmpUpdate = pf.Update
    end
    -- The icon of a bar list entry, as the preview draws it (raw: SpellName).
    function Spells.Icon(ns, barKey, id, raw)
        if type(id) ~= "number" then return nil end
        local cd = ns.CdClaimMarkerToCdID and ns.CdClaimMarkerToCdID(id)
        local sid = not cd and ns.HostedBuffMarkerToSpell and ns.HostedBuffMarkerToSpell(id) or nil
        if cd then
            sid = Spells.CdSpell(cd, raw)
        elseif not sid and id <= -100 then
            local ok, tex = pcall(ns.ItemEntryPreview, barKey, id)
            return ok and tex or nil
        elseif not sid and id < 0 then
            local item = GetInventoryItemID and GetInventoryItemID("player", -id)
            return item and C_Item.GetItemIconByID(item) or nil
        end
        sid = sid or (id > 0 and id) or nil
        if not (sid and C_Spell and C_Spell.GetSpellTexture) then return nil end
        return C_Spell.GetSpellTexture(raw and sid or Spells.Art(sid, cd or nil)) or C_Spell.GetSpellTexture(sid)
    end
    -- Spells only B has on this bar, in B's order.
    function Spells.OnlyB(res)
        local only = {}
        for key, r in pairs(res or {}) do
            if r.onlyB and r.eb then only[#only + 1] = { key = key, r = r } end
        end
        table.sort(only, function(x, y) return x.r.ord < y.r.ord end)
        return only
    end
    -- Read by the preview's layout (LivePreview_Options.lua): the places it
    -- keeps after the last icon for them, so rows, centring, the add buttons
    -- and the hint follow. None while B itself is drawn.
    function EllesmereUI.CompareExtraIcons(barKey)
        if not S.active or S.peeking or EllesmereUI._prebuilding or EllesmereUI._cdmCompareSpecProfiles then return 0 end
        return #Spells.OnlyB(Spells.Bar(barKey))
    end
    -- Those places' pale icons, with framed corners.
    Spells.ghosts = {}
    function Spells.Ghost(i, origin, level)
        local g = Spells.ghosts[i]
        if not g then
            g = CreateFrame("Frame", nil, origin)
            g:EnableMouse(false)
            g._icon = g:CreateTexture(nil, "ARTWORK")
            g._icon:SetAllPoints()
            g._icon:SetAlpha(0.38)
            g._dash = {}
            Spells.ghosts[i] = g
        end
        if g:GetParent() ~= origin then g:SetParent(origin) end
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Attach and Pool.Gen and Pool.Gen(origin) then
            Pool.Attach(origin, g, nil, function(h) h:Hide() end)
        end
        g:SetFrameLevel(level)
        return g
    end
    -- g's frame: its four corners, arms 8 px long and 1 px wide
    function Spells.GhostFrame(g, w, h)
        local es, perfect = g:GetEffectiveScale(), EllesmereUI.PP.perfect
        local px = (type(es) == "number" and es > 0 and type(perfect) == "number") and perfect / es or 1
        local n = 0
        local function Put(x, y, tw, th)
            n = n + 1
            local t = g._dash[n]
            if not t then
                t = g:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.8)
                g._dash[n] = t
            end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", g, "TOPLEFT", x, -y)
            t:SetSize(tw, th)
            t:Show()
        end
        local l = math.min(8 * px, w / 3, h / 3)
        for _, y in ipairs({ 0, h - px }) do Put(0, y, l, px); Put(w - l, y, l, px) end
        for _, x in ipairs({ 0, w - px }) do Put(x, 0, px, l); Put(x, h - l, px, l) end
        for i = n + 1, #g._dash do g._dash[i]:Hide() end
    end
    function Spells.MarkGhosts(pf, ns, barKey, bd, only, vert)
        local origin, z = pf._gridOrigin, type(bd) == "table" and bd.iconZoom or 0.08
        for n, e in ipairs(origin and only or {}) do
            local slot = pf._previewSlots[(pf._spellCount or 0) + n]
            if not (slot and slot._baseX) then break end
            local g = Spells.Ghost(n, origin, slot:GetFrameLevel())
            local w, h = slot:GetWidth(), slot:GetHeight()
            g:SetSize(w, h)
            g:ClearAllPoints()
            g:SetPoint("TOPLEFT", origin, "TOPLEFT", slot._baseX, slot._baseY)
            g._icon:SetTexture(Spells.Icon(ns, barKey, e.r.eb.id) or 134400)
            g._icon:SetTexCoord(z, 1 - z, z, 1 - z)
            Spells.GhostFrame(g, w, h)
            g:Show()
            Spells.Dress(g, barKey, e.key, e.r.name, { { part = e.r.name, a = EllesmereUI.L("None"), b = EllesmereUI.L("Tracked"), only = "b",
                onlyText = EllesmereUI.Lf("Only in '%1$s'", ShortName(S.bName)) } }, nil, vert, true)
        end
    end
    -- slot's mark for a spell; ghost: its own frame is the sign, no line
    function Spells.Dress(slot, barKey, key, name, diffs, dashed, vert, ghost)
        local m = Mark(slot)
        m._diffs, m._title, m._dashed, m._vert, m._ghost = diffs, name, dashed, vert, ghost
        m._cmpSpellBar, m._cmpSpellKey = barKey, key
        m:SetIgnoreParentAlpha(barKey == Spells.GLOWS)   -- a button without a glow is drawn faded
        m:SetFrameLevel(slot:GetFrameLevel() + 12)
        m._hit:SetFrameLevel(m:GetFrameLevel() + 1)
        m:Show()
        m._seat()
    end
    function Spells.MarkPreview(barKey)
        Spells.ClearMarks()
        local pf = EllesmereUI._cdmHeaderPreview
        local ns = CDM()
        if not (S.active and pf and pf._previewSlots and ns and barKey) then return end
        Spells.Watch(pf)
        if Spells.ListsChanged() and EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end
        local res = Spells.Bar(barKey)
        if not res then return end
        local only = Spells.OnlyB(res)
        -- laid out for another number of them (the compare just started)
        if (pf._extraAsked or 0) ~= #only then
            local repaint = PreviewRepaint(CDM_FOLDER)
            if repaint then pcall(repaint) end
        end
        local bd = ns.barDataByKey and ns.barDataByKey[barKey]
        -- the preview's axis rule: a Centered bar follows Vertical Orientation
        local grow = type(bd) == "table" and bd.growDirection or "CENTER"
        local vert = not (grow == "RIGHT" or grow == "LEFT"
            or (grow == "CENTER" and not (type(bd) == "table" and bd.verticalOrientation)))
        local byIdx = {}
        for k, r in pairs(res) do if r.ea and r.ea.rank then byIdx[r.ea.idx] = k end end
        for _, slot in pairs(pf._previewSlots) do
            if type(slot) == "table" and slot.IsShown and slot:IsShown() and slot._slotIdx then
                local key = byIdx[slot._slotIdx] or SlotKey(ns, slot, bd, barKey)
                if key ~= nil and not res[key] and slot._previewCdID then key = "c" .. slot._previewCdID end
                local e = key ~= nil and res[key]
                if e and e.diffs then
                    Spells.Dress(slot, barKey, key, e.name, e.diffs, e.movedOnly and not e.away or nil, vert)
                end
            end
        end
        Spells.MarkGhosts(pf, ns, barKey, bd, only, vert)
    end

    ---------------------------------------------------------------------------
    --  Bar Glows: the glow lists of the current spec's buttons
    --  (barGlows.assignments[key]), compared button by button and imported as
    --  whole lists. A live, B from S.spellB, where the runtime's own
    --  conversions of old entries run first. Nothing is created in A to read.
    ---------------------------------------------------------------------------
    Spells.GLOW_PAGE, Spells.GLOWS = "Bar Glows", "\31glows"
    function Spells.InitGlows()
        local STATE = { ACTIVE = "Active", MISSING = "Missing", USABLE = "Usable" }
        local OPS = { lt = "Below (<)", lte = "At Most (<=)", eq = "Exactly (=)", gte = "At Least (>=)", gt = "Above (>)" }
        -- not settings: what pairs the glows, the page's own state, the note of
        -- the button's ability, what colorMode replaced
        local SKIP = { spellID = true, collapsed = true, actionSpellID = true, classColor = true }
        local function Off(v) return v or EllesmereUI.L("Off") end
        local function Cond(e)
            local c = e.andMode == "and" and type(e.conditions) == "table" and e.conditions[1]
            return type(c) == "table" and c or nil
        end
        local function Hex(c) return math.floor(c * 255 + 0.5) end
        -- In the page's order: fields, label, and the shown value of an entry
        -- (nil: has no effect there); a color also returns its channels.
        local FIELDS = {
            { { "mode" }, "Glow When", function(e) return L(STATE[e.mode] or STATE.ACTIVE) end },
            { { "andMode", "conditions" }, "And", function(e)
                local c = Cond(e)
                if not (c and tonumber(c.spellID)) then return EllesmereUI.L("Off") end
                return SpellName(c.spellID, true) .. ": " .. L(c.state == "missing" and "Missing" or "Active")
            end },
            { { "swingWindow" }, "Glow Late in Swing", function(e)
                if not EllesmereUI.IS_FOREVER then return nil end
                return Off(tonumber(e.swingWindow) and e.swingWindow .. " s")
            end },
            { { "healthBelow", "healthAbove" }, "Health", function(e)
                local hi, lo = tonumber(e.healthAbove), tonumber(e.healthBelow)
                if hi then return EllesmereUI.L("Above (>)") .. " " .. hi .. "%" end
                return lo and (EllesmereUI.L("Below (<)") .. " " .. lo .. "%") or EllesmereUI.L("Ignore")
            end },
            { { "stackEnabled", "stackOperator", "stackThreshold" }, "At Stacks", function(e)
                if e.mode == "MISSING" or e.mode == "USABLE" then return nil end
                return Off(e.stackEnabled and (L(OPS[e.stackOperator] or OPS.gte) .. " " .. (tonumber(e.stackThreshold) or 2)))
            end },
            { { "requirePower" }, "Require Resource", function(e)
                if e.mode ~= "USABLE" then return nil end
                return Off(e.requirePower and EllesmereUI.L("On"))
            end },
            { { "glowStyle" }, "Glow Type", function(e, x)
                if x.shaped then return nil end
                local st = e.glowStyle or 1
                return tostring(x.names[st] or st)
            end },
            { { "glowAlpha" }, "Opacity", function(e, x)
                if x.shaped or e.glowStyle ~= 8 then return nil end
                return math.floor((e.glowAlpha or 1) * 100 + 0.5) .. "%"
            end },
            { { "onlyInCombat" }, "Only In Combat", function(e) return Off(e.onlyInCombat and EllesmereUI.L("On")) end },
            { { "instanceType" }, "Instance Type", function(e) return InstanceText(e.instanceType) end },
            { { "heroTree" }, "Hero Talent", function(e, x)
                if EllesmereUI.IS_FOREVER then return nil end
                local t = tonumber(e.heroTree)
                return t and (x.trees[t] or ("Hero Tree " .. t)) or EllesmereUI.L("Any")
            end },
            { { "colorMode", "glowColor" }, "Glow Color", function(e)
                if e.colorMode == "class" then return EllesmereUI.L("Class Color") end
                if e.colorMode ~= "custom" or type(e.glowColor) ~= "table" then return EllesmereUI.L("Default") end
                local r, g, b = e.glowColor.r or 1, e.glowColor.g or 0.788, e.glowColor.b or 0.137
                return string.format("#%02X%02X%02X", Hex(r), Hex(g), Hex(b)), r, g, b
            end },
            { { "anyStance" }, "Show Regardless of Form/Stance", function(e)   -- as ns.BarGlowStanceCfg
                local class = EllesmereUI._playerClass
                if not EllesmereUI.IS_FOREVER or e.mode ~= "USABLE" or (class ~= "WARRIOR" and class ~= "DRUID") then return nil end
                return Off(e.anyStance and EllesmereUI.L("On"))
            end },
        }
        local KNOWN = {}
        for _, f in ipairs(FIELDS) do for _, k in ipairs(f[1]) do KNOWN[k] = true end end

        -- A table as text, its keys sorted: equal text, equal content.
        local function AsText(v, skip)
            if type(v) ~= "table" then return type(v) .. ":" .. tostring(v) end
            local t = {}
            for k, x in pairs(v) do
                if not (skip and skip[k]) then t[#t + 1] = tostring(k) .. "=" .. AsText(x) end
            end
            table.sort(t)
            return "{" .. table.concat(t, ";") .. "}"
        end
        local NO_FOLD = { collapsed = true }
        local function ListSig(list)
            local t = {}
            for i, e in ipairs(type(list) == "table" and list or {}) do t[i] = AsText(e, NO_FOLD) end
            return table.concat(t, "|")
        end
        -- An entry as the page shows it: { label, text, r, g, b } per setting in
        -- effect; a field this build does not know counts under its own name.
        local function Shown(e, x)
            local out, sig = {}, {}
            local function Put(label, text, r, g, b)
                out[#out + 1] = { label, text, r, g, b }
                out[label] = out[#out]
                sig[#sig + 1] = label .. "=" .. text
            end
            for _, f in ipairs(FIELDS) do
                local text, r, g, b = f[3](e, x)
                if text then Put(L(f[2]), text, r, g, b) end
            end
            local more = {}
            for k, v in pairs(e) do
                if type(k) == "string" and not KNOWN[k] and not SKIP[k] and v ~= false then more[#more + 1] = k end
            end
            table.sort(more)
            for _, k in ipairs(more) do
                Put(Human(k), type(e[k]) == "table" and AsText(e[k]) or e[k] == true and EllesmereUI.L("On") or tostring(e[k]))
            end
            local usable = e.mode == "USABLE"
            return out, {
                mode = e.mode or "ACTIVE", sid = not usable and tonumber(e.spellID) or 0, sig = table.concat(sig, "|"),
                name = usable and EllesmereUI.L("Glow When Usable") or SpellName(tonumber(e.spellID) or 0, true),
            }
        end
        -- Pairs two lists: equal glows in any place, then the same buff and
        -- state, then the same buff. Returns the card's lines and the lines of
        -- each glow by its place in A's list.
        local function Pair(la, lb, x)
            local a, b, with, used = {}, {}, {}, {}
            for i, e in ipairs(la) do local rows, id = Shown(e, x); id.rows = rows; a[i] = id end
            for j, e in ipairs(lb) do local rows, id = Shown(e, x); id.rows = rows; b[j] = id end
            for round = 1, 3 do
                for i, ea in ipairs(a) do
                    for j, eb in ipairs(b) do
                        if not with[i] and not used[j] and ea.sid == eb.sid
                            and (round == 3 or (round == 2 and ea.mode == eb.mode) or ea.sig == eb.sig) then
                            with[i], used[j] = j, true
                        end
                    end
                end
            end
            -- per glow of each side, for the page built under A or (peek) under B
            local diffs, atA, atB = {}, {}, {}
            for i, ea in ipairs(a) do
                local eb, own = b[with[i] or 0], {}
                if not eb then
                    own[1] = { part = ea.name, a = EllesmereUI.L("Glow"), b = EllesmereUI.L("None"), only = "a",
                        onlyText = EllesmereUI.Lf("Only in '%1$s'", ShortName(S.aName)) }
                elseif ea.sig ~= eb.sig then
                    local OFF = { nil, EllesmereUI.L("Off") }
                    local function Line(label, va, vb)
                        va, vb = va or OFF, vb or OFF
                        if va[2] ~= vb[2] then
                            -- the page's row: "Below (<) 30%" against "50%" is its slider
                            local row = label
                            local cut = va[2]:match("^(.+ )%d+%%$")
                            if cut and cut == vb[2]:match("^(.+ )%d+%%$") then row = label .. " %" end
                            -- two swing windows: its seconds
                            local sec = "^[%d%.]+ s$"
                            if va[2]:match(sec) and vb[2]:match(sec) then row = EllesmereUI.L("Seconds Before Swing") end
                            own[#own + 1] = { part = ea.name .. ": " .. label, a = va[2], b = vb[2],
                                aR = va[3], aG = va[4], aB = va[5], bR = vb[3], bG = vb[4], bB = vb[5],
                                label = label, row = row, glow = i, name = ea.name }
                        end
                    end
                    for _, v in ipairs(ea.rows) do Line(v[1], v, eb.rows[v[1]]) end
                    for _, v in ipairs(eb.rows) do if not ea.rows[v[1]] then Line(v[1], nil, v) end end
                end
                if #own > 0 then atA[i] = own; if eb then atB[with[i]] = own end end
                for _, d in ipairs(own) do diffs[#diffs + 1] = d end
            end
            for j, eb in ipairs(b) do
                if not used[j] then
                    diffs[#diffs + 1] = { part = eb.name, a = EllesmereUI.L("None"), b = EllesmereUI.L("New glow"), only = "b",
                        onlyText = EllesmereUI.Lf("Only in '%1$s'", ShortName(S.bName)) }
                    atB[j] = { diffs[#diffs] }
                end
            end
            return diffs, atA, atB
        end

        -- The glow data of a profile's spec bucket; nil where it has none.
        local function Data(prof)
            local bg = type(prof) == "table" and prof.barGlows
            return type(bg) == "table" and type(bg.assignments) == "table" and bg or nil
        end
        local function DataA()
            local ns = CDM()
            local ok, sp = pcall(ns and ns.GetActiveSpecProfiles)
            return ok and Data(Spec(sp)) or nil
        end
        -- B's, with the old entries converted as a switch to B would.
        local function DataB()
            local ns, bg = CDM(), Data(Spec(S.spellB))
            if bg then
                if ns.BarGlowMigrateColors then pcall(ns.BarGlowMigrateColors, bg) end
                if ns.BarGlowMigrateKeys then pcall(ns.BarGlowMigrateKeys, bg) end
            end
            return bg
        end
        -- The spell a key names; nil for a place on an action bar.
        local function KeySpell(key)
            local id = tonumber(key:match("^spell_(%d+)$"))
            local cd = not id and tonumber(key:match("^cdm_(%d+)$"))
            if cd and C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo then
                local ok, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cd)
                id = ok and type(info) == "table" and info.spellID or nil
                if id and issecretvalue and issecretvalue(id) then id = nil end
            end
            return id
        end

        -- Every button whose glows differ: { list (in the bars' order), byKey,
        -- bars = { { value, label, items } }, off = those on no bar }. Kept in
        -- S.glows; kept true reads the last one (the walk's own count made it).
        function Spells.Glows(kept)
            if kept and S.glows then return S.glows end
            local ns, res = CDM(), { list = {}, byKey = {}, bars = {}, off = {} }
            S.glows = res
            if not (ns and S.spellB and ns.BarGlowCompareTargets) then return res end
            local bgA, bgB = DataA(), DataB()
            local A, B = bgA and bgA.assignments or {}, bgB and bgB.assignments or {}
            local keys = {}
            for _, t in ipairs({ A, B }) do
                for key, list in pairs(t) do
                    -- only what the runtime draws (BindOverlays' three key forms)
                    if type(key) == "string" and type(list) == "table" and #list > 0
                        and (key:find("^cdm_%d+$") or key:find("^spell_%d+$") or key:find("^[1-8]_%d+$")) then
                        keys[key] = true
                    end
                end
            end
            if next(keys) == nil then return res end
            local names = ns.BarGlowStyleNames and ns.BarGlowStyleNames() or {}
            local trees = {}
            for _, t in ipairs(ns.BarGlowHeroTrees and ns.BarGlowHeroTrees() or {}) do trees[t.id] = t.name end
            local okT, targets = pcall(ns.BarGlowCompareTargets)
            targets = okT and targets or {}
            local at = {}
            for _, t in ipairs(targets) do
                for _, key in ipairs(t.keys) do
                    if keys[key] then at[key] = at[key] or {}; table.insert(at[key], t) end
                end
            end
            for key in pairs(keys) do
                -- a custom-shaped bar always draws the shape's own glow
                local shaped = at[key] ~= nil
                for _, t in ipairs(at[key] or {}) do shaped = shaped and t.shaped end
                local la, lb = A[key] or {}, B[key] or {}
                local diffs, atA, atB = Pair(la, lb, { shaped = shaped, names = names, trees = trees })
                if #diffs > 0 then
                    local id = KeySpell(key)
                    local bar, btn = key:match("^(%d)_(%d+)$")
                    res.byKey[key] = { key = key, a = la, b = lb, diffs = diffs, atA = atA, atB = atB,
                        onlyA = #lb == 0, onlyB = #la == 0, icon = id and C_Spell.GetSpellTexture(id) or nil,
                        name = id and SpellName(id) or btn and EllesmereUI.Lf("Bar %1$s, button %2$s", bar, btn) or EllesmereUI.L("Unknown spell") }
                end
            end
            for _, t in ipairs(targets) do
                local e = { value = t.value, label = t.label, items = {} }
                for _, key in ipairs(t.keys) do
                    local r = res.byKey[key]
                    if r then
                        e.items[#e.items + 1] = r
                        if not r.placed then r.placed = true; res.list[#res.list + 1] = r end
                    end
                end
                if #e.items > 0 then res.bars[#res.bars + 1] = e end
            end
            for _, r in pairs(res.byKey) do if not r.placed then r.off = true; res.off[#res.off + 1] = r end end
            table.sort(res.off, function(p, q)
                if p.name ~= q.name then return p.name < q.name end
                return p.key < q.key
            end)
            return res
        end

        local function Label(r)
            return r.name .. ((r.onlyA or r.onlyB) and (" " .. Take.OnlyTag(r.onlyB)) or "")
        end
        function Spells.GlowCount()
            local labels = {}
            local res = Spells.Glows()
            for i, r in ipairs(res.list) do labels[i] = Label(r) end
            -- on no bar: counted too, in a row of their own (the strip, the sidebar)
            for _, r in ipairs(res.off) do labels[#labels + 1] = Label(r) end
            return #labels, labels
        end
        -- Per bar for the page's menu: { [bar] = { n, labels }, order = { { key, text } } }.
        function Take.GlowBars(folder, page)
            if folder ~= CDM_FOLDER or page ~= Spells.GLOW_PAGE then return nil end
            local out = { order = {} }
            for _, e in ipairs(Spells.Glows(true).bars) do
                local labels = {}
                for i, r in ipairs(e.items) do labels[i] = Label(r) end
                out[e.value] = { n = #labels, labels = labels }
                out.order[#out.order + 1] = { key = e.value, text = e.label }
            end
            out.off = #Spells.Glows(true).off
            return out
        end

        -- Closes an open buff menu (it writes the list it was opened with) and
        -- lights the buttons anew.
        local function Touch()
            local ns = CDM()
            if ns.BarGlowClosePicker then pcall(ns.BarGlowClosePicker) end
            if ns.RequestBarGlowUpdate then pcall(ns.RequestBarGlowUpdate) end
        end
        local function Glows(n) return n == 0 and EllesmereUI.L("None") or n == 1 and EllesmereUI.L("1 glow") or EllesmereUI.Lf("%1$d glows", n) end
        -- A button's dialog line: the import replaces its whole list in A.
        -- why a glow on no bar cannot come: its key's kind
        local function OffWhy(key)
            if key:find("^cdm_") then return EllesmereUI.L("Import needs the spell on a CDM bar") end
            if key:find("^spell_") then return EllesmereUI.L("Import needs the spell on an action bar") end
            return EllesmereUI.L("Import needs this button on your action bars")
        end
        local function Item(r, off)
            off = off or r.off
            local key, sigB, d = r.key, ListSig(r.b), #r.b - #r.a
            local b = Glows(#r.b)
            if #r.a > 0 and #r.b > 0 then
                b = d == 0 and EllesmereUI.Lf("%1$s, changed", b) or EllesmereUI.Lf("%1$s (%2$s)", b, (d > 0 and "+" or "") .. d)
            end
            -- per glow its name, then its settings: A -> B in the profiles' colors
            local tips, last = {}, nil
            local ar, ag, ab = AccentRGB()
            local cA = string.format("%02x%02x%02x", Hex(ar), Hex(ag), Hex(ab))
            local cB = string.format("%02x%02x%02x", Hex(CMP_R), Hex(CMP_G), Hex(CMP_B))
            for i, x in ipairs(r.diffs) do
                if i > 8 then tips[#tips + 1] = EllesmereUI.Lf("and %1$d more", #r.diffs - 8); break end
                if x.only then
                    tips[#tips + 1] = Take.TipLine(Take.TIP_NAME, x.part) .. " " .. Take.OnlyTag(x.only == "b")
                else
                    if x.glow ~= last then tips[#tips + 1] = Take.TipLine(Take.TIP_NAME, x.name) end
                    last = x.glow
                    tips[#tips + 1] = Take.TipLine(Take.TIP_DIM, x.label) .. "  " .. Take.TipLine(cA, x.a) .. "  |T"
                        .. EllesmereUI.MEDIA_PATH .. "icons\\eui-arrow-long-right.png:10:10:0:0:20:20:0:20:0:20:140:140:140|t  "
                        .. Take.TipLine(cB, x.b)
                end
            end
            -- never ticked for the user: a removal, a glow that would show nowhere yet
            local wait = (off or r.onlyA) and true or nil
            return { part = r.name, a = Glows(#r.a), b = b, icon = r.icon, tipOwn = table.concat(tips, "\n"),
                tipFoot = r.onlyA and EllesmereUI.L("Ticked, the import removes this button's glows") or nil,
                spell = true, item = true, kind = "dropdown", frame = _G.EllesmereUIFrame,
                reason = off and OffWhy(key) or nil, offByDefault = wait, glowOff = wait, glowKey = key, val = { n = 1, sigB },
                get = function()
                    local bg = DataA()
                    return ListSig(bg and bg.assignments[key])
                end,
                -- runs only with B's list (undo's record passes other values)
                set = function(v)
                    if v ~= sigB then return end
                    local bg = CDM().GetBarGlows()
                    local list = #r.b > 0 and EllesmereUI.Lite.DeepCopy(r.b) or nil
                    for _, e in ipairs(list or {}) do e.collapsed = nil end
                    bg.assignments[key] = list
                    Touch()
                end,
                after = Touch }
        end
        -- The page dialog's lines: one section per bar (a button on two bars
        -- under its first), then the glows on none.
        function Spells.GlowSlots()
            if S.peekBuild then return {} end
            local res, slots, seen = Spells.Glows(), {}, {}
            for _, e in ipairs(res.bars) do
                local s = { title = e.label, frame = _G.EllesmereUIFrame, items = {}, note = EllesmereUI.L("Replaces all glows of the button") }
                for _, r in ipairs(e.items) do
                    if not seen[r.key] then
                        seen[r.key] = true
                        s.items[#s.items + 1] = Item(r)
                    end
                end
                if #s.items > 0 then slots[#slots + 1] = s end
            end
            if #res.off > 0 then
                local s = { title = EllesmereUI.L("Not on your bars"), frame = _G.EllesmereUIFrame, items = {} }
                for i, r in ipairs(res.off) do s.items[i] = Item(r, true) end
                slots[#slots + 1] = s
            end
            return slots
        end
        -- One button's slot, for its card.
        function Spells.GlowSlot(key)
            local r = not S.peekBuild and Spells.Glows().byKey[key]
            return r and { { title = r.name, frame = _G.EllesmereUIFrame, items = { Item(r) } } } or {}
        end
        -- The card's button: the whole list at once; a removal only in the dialog.
        function Spells.GlowActs(m, hit)
            local acts = { dock = m, hit = hit }
            local r = Spells.Glows(true).byKey[m._cmpSpellKey]
            if not r or Take.Why() then return acts end
            if r.off then return acts end   -- the footer says why
            if #r.a > 0 and #r.b > 0 then
                acts.note = (#r.a > 1 or #r.b > 1) and EllesmereUI.L("Replaces all glows of this button") or EllesmereUI.L("Replaces this glow with all its settings")
            end
            if r.onlyA then
                acts.note = EllesmereUI.L("The import removes it")
                acts.allText, acts.all = EllesmereUI.L("Open Import"), function() HideCard(); Take.OpenDialog({ glow = r.key }) end
            else
                acts.allText, acts.all = EllesmereUI.L("Import glows"), function() Take.Badge(m, nil, true) end
            end
            return acts
        end

        -- The preview's buttons and, with one selected, the bars of its glows.
        function Spells.MarkGlows()
            Spells.ClearMarks()
            -- a marked button on the bar shown; marked settings of the open one
            Spells.glowShown, Spells.glowRows = false, false
            local ns = CDM()
            if not (S.active and ns) then return end
            local res = Spells.Glows(true)
            local by = res.byKey
            -- the row under the preview was laid out for another number of them
            if (Spells.glowRowN or 0) ~= #res.off and ns.BarGlowHeaderRedraw then
                Spells.glowRowN = #res.off
                pcall(ns.BarGlowHeaderRedraw)
            end
            for i, g in ipairs(Spells.offIcons) do
                local r = g:IsShown() and res.off[i]
                if r then Spells.glowShown = true; Spells.Dress(g, Spells.GLOWS, r.key, r.name, r.diffs, nil, nil, true) end
            end
            for _, bf in pairs(ns._barGlowButtons or {}) do
                local r = bf._assignKey and by[bf._assignKey]
                if r and bf:IsShown() then
                    Spells.glowShown = true
                    Spells.Dress(bf, Spells.GLOWS, r.key, r.name, r.diffs)
                end
            end
            local r = ns._barGlowKey and by[ns._barGlowKey]
            for _, h in ipairs(r and ns._barGlowHeads or {}) do
                local own = (S.peekBuild and r.atB or r.atA)[h.idx]
                if own and h.bar and h.bar:IsShown() then
                    -- the bar names the glow: its card only the settings
                    local short = {}
                    for i, d in ipairs(own) do
                        short[i] = {}
                        for k, v in pairs(d) do short[i][k] = v end
                        short[i].part = d.label or d.part
                    end
                    Spells.Dress(h.bar, Spells.GLOWS, r.key, r.name, short, nil, true)
                end
                -- its rows (h.rows: region per setting, two may share one)
                local byRow = {}
                for _, d in ipairs(own or {}) do
                    local rgn = d.row and h.rows and (h.rows[d.row] or h.rows[d.label])
                    if rgn then
                        if not byRow[rgn] then byRow[rgn] = {}; byRow[#byRow + 1] = rgn end
                        local one = {}
                        for k, v in pairs(d) do one[k] = v end
                        one.part = d.label
                        table.insert(byRow[rgn], one)
                    end
                end
                for _, rgn in ipairs(byRow) do
                    Spells.glowRows = true
                    -- the card imports the button's whole list, as the bar's card does
                    ShowMark(rgn, byRow[rgn][1].part, byRow[rgn], { bar = Spells.GLOWS, key = r.key, acts = function(hit)
                        local acts = Spells.GlowActs(rgn._euiCmpMark, hit)
                        acts.dock = rgn
                        return acts
                    end })
                end
            end
        end
        -- Under the preview (EUI_CooldownManager_Options.lua, its header): the
        -- glows on none of the bars, pale in a dashed frame, at most 12 and "+N";
        -- the height it takes (0 without any). Kept while Hold to Peek shows B.
        Spells.offIcons = {}
        function EllesmereUI.CompareGlowRow(hf, y, width)
            local row = Spells.offRow
            if row then row:Hide() end
            if not S.active or EllesmereUI._prebuilding or (EllesmereUI._cdmCompareSpecProfiles and not S.peeking) then
                Spells.glowRowN = 0
                return 0
            end
            local off = Spells.Glows(true).off
            Spells.glowRowN = #off
            if #off == 0 then return 0 end
            local SZ, GAP, MAX = 28, 6, 12
            if not row then
                row = CreateFrame("Frame", nil, hf)
                row._lbl = EllesmereUI.MakeFont(row, 11, nil, 1, 1, 1, 0.55)
                row._more = EllesmereUI.MakeFont(row, 12, nil, CMP_R, CMP_G, CMP_B, 1)
                row._moreHit = CreateFrame("Frame", nil, row)
                HoverTip(row._moreHit, function() return row._moreTip end)
                Spells.offRow = row
            end
            row:SetParent(hf)
            row:SetFrameLevel(hf:GetFrameLevel() + 5)
            local Pool = EllesmereUI._Pool
            if Pool and Pool.Attach and Pool.Gen and Pool.Gen(hf) then
                Pool.Attach(hf, row, nil, function(h) h:Hide() end)
            end
            row._lbl:SetText(EllesmereUI.L("Not on your bars"))
            local n = math.min(#off, MAX)
            local more = #off - n
            row._more:SetText(more > 0 and ("+" .. more) or "")
            local lw, mw = row._lbl:GetStringWidth() or 0, more > 0 and (row._more:GetStringWidth() or 0) + GAP or 0
            local total = lw + 10 + n * SZ + (n - 1) * GAP + mw
            local x0 = math.floor(((width or 0) - total) / 2 + 0.5)
            row:ClearAllPoints()
            PP.Point(row, "TOPLEFT", hf, "TOPLEFT", 0, -y)
            PP.Size(row, math.max(1, width or 0), SZ)
            row._lbl:ClearAllPoints()
            row._lbl:SetPoint("LEFT", row, "LEFT", x0, 0)
            local x = x0 + lw + 10
            for i = 1, math.max(n, #Spells.offIcons) do
                local g = Spells.offIcons[i]
                if i <= n then
                    if not g then
                        g = CreateFrame("Frame", nil, row)
                        g._icon = g:CreateTexture(nil, "ARTWORK")
                        g._icon:SetAllPoints()
                        g._icon:SetAlpha(0.38)
                        g._icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                        g._dash = {}
                        Spells.offIcons[i] = g
                    end
                    g:ClearAllPoints()
                    PP.Point(g, "TOPLEFT", row, "TOPLEFT", x, 0)
                    PP.Size(g, SZ, SZ)
                    g._icon:SetTexture(off[i].icon or 134400)
                    Spells.GhostFrame(g, g:GetWidth() or SZ, g:GetHeight() or SZ)
                    g:Show()
                    x = x + SZ + GAP
                elseif g then
                    g:Hide()
                end
            end
            row._more:ClearAllPoints()
            row._more:SetPoint("LEFT", row, "LEFT", x, 0)
            local names = {}
            for i = n + 1, #off do
                if #names == 12 then names[#names + 1] = EllesmereUI.Lf("and %1$d more", #off - n - 12); break end
                names[#names + 1] = off[i].name
            end
            row._moreTip = table.concat(names, "\n")
            row._moreHit:SetShown(more > 0)
            row._moreHit:ClearAllPoints()
            row._moreHit:SetAllPoints(row._more)
            row:Show()
            return SZ + 12
        end
        -- The page drew its preview again without a build (a paged bar, a mount).
        function EllesmereUI.CompareGlowMarks()
            if S.active and EllesmereUI:GetActiveModule() == CDM_FOLDER
                and EllesmereUI:GetActivePage() == Spells.GLOW_PAGE then
                Spells.MarkGlows()
                if Spells.glowRows then Take.FilterNote(false) end
            end
        end
        -- Hold to Peek keeps the bar on screen: the page reads its pick from the
        -- glow data, so B's copy takes A's for the build.
        function Spells.GlowPeek()
            local ns = CDM()
            local key = S.spellB and I.SpecKeyB(ns)
            if not key or EllesmereUI:GetActiveModule() ~= CDM_FOLDER or EllesmereUI:GetActivePage() ~= Spells.GLOW_PAGE then return end
            DataB()
            local prof = S.spellB[key]
            if type(prof) ~= "table" then prof = { barSpells = {} }; S.spellB[key] = prof end
            local bgA = DataA()
            local bar = bgA and bgA.selectedBar or "cooldowns"
            if Data(prof) then prof.barGlows.selectedBar = bar
            else prof.barGlows = { enabled = true, selectedBar = bar, assignments = {} } end
        end
    end
    Spells.InitGlows()
end

I.broken = false
