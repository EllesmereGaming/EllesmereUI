if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_BlizzardSkin_Core.lua
--  Umbrella addon for themed Blizzard UI frames. Hosts the Character Sheet
--  rework (EllesmereUIBlizzardSkin_CharacterSheet.lua) plus the tooltip,
--  context menu and static popup reskinning (EUI_BlizzardSkin_*.lua).
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.NewInternals and EllesmereUI.NewCombatQueue and EllesmereUI.FriendsKit and (EUI_CLIENT_FOREVER ~= true or EllesmereUI.FriendsList) and EllesmereUI.CreateQuantityDialog and EllesmereUI.QuantityDialogHasLayoutControls and EllesmereUI.CreateFlatCheckboxArt and EllesmereUI.SetBorderPixelSampling and EllesmereUI.NewFrameData and EllesmereUI.GetFontFamily and EllesmereUI.SetFontFamily and EllesmereUI.SetFontObjectFace and EllesmereUI.MailContacts and EllesmereUI.MailContacts.IsHidden and EllesmereUI.MailContacts.SetHidden and EllesmereUI.BorderPlacement and EllesmereUI.RoundCorners and EllesmereUI.RoundAuraCorners and EllesmereUI.CropHeight and EllesmereUI.CropTexCoords and EllesmereUI.FitFactionArt and EllesmereUI.SetFactionArt and EllesmereUI.RegisterPxReapply and EllesmereUI.MakeRoundedBorder and EllesmereUI.Chars and EllesmereUI.CharEntry and EllesmereUI.CharGUID and EllesmereUI.ForgetCharField and EllesmereUI.Gradient and EllesmereUI.GetBorderGradientPainter and EllesmereUI.GradientEndColor and EllesmereUI.RoundedStyleOK and EllesmereUI.Motion and EllesmereUI.SquareBorderStyle and EllesmereUI.AttachSmoothScrollbar and EllesmereUI.UnitShownLevel and EllesmereUI.RoundedResized and EllesmereUI._IsItemKnown and EllesmereUI._IsKnownItemTooltip and EllesmereUI._IsKnownItemsTintEnabled and EllesmereUI._KNOWN_ITEM_COLOR and EllesmereUI.CoinString) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard (the vendor's Flag/Hide Owned Items and known-item tint ask the parent's known-item lookup, EllesmereUI_KnownItems.lua): a partially updated install (old parent, new child) goes dormant via the line-1 failsafe instead of erroring (the friends windows read the parent's friends kit and WoW Forever's starts its custom friends list, Merchant Bulk Buy its quantity window; the tooltip lines, chat bubbles, mail alt list, the window packs' names and mail lines and the WoW Forever friends and Looking For Group texts that show other players' writing take the parent's font families, the tooltip skin sizes Blizzard's shared tooltip font objects through its SetFontObjectFace, the mail alt list reads who can be mailed and how far mail reaches them from its MailContacts and keeps its ignored characters through MailContacts.IsHidden and SetHidden, the engine aura tooltip's border takes the parent's border placement, and the Timer Bars reskin rounds its bars with the parent's rounded corners, the tooltip skin's Rounded Corners its outline through MakeRoundedBorder; its per-character data is in the parent's roster: Chars, CharEntry, CharGUID, ForgetCharField; the Skyriding bars' fills and the Timer Bars' background paint their Gradients through the parent's Gradient painter, and the popup, menu, Timer Bars and Loot Window borders theirs through its GetBorderGradientPainter, their End modes through its GradientEndColor; the window skins, the popups and game menu, the Loot Window border and the Skyriding bars round through RoundCorners on the styles RoundedStyleOK names; the window engine's shell windows fade in through the parent's Relaxed Animations engine, Motion; the window and popup buttons square their Pixels border with Rounded Buttons off through SquareBorderStyle; the tooltip level line reads the shown level through UnitShownLevel; a window or popup ring rounded before Blizzard laid it out fits again on a resize through RoundedResized; the Skyriding Whirling Surge icon rounds through RoundAuraCorners and refits after a UI scale change through RegisterPxReapply; the merchant bulk buy cost reads CoinString; the Loss of Control icon crops through CropHeight and CropTexCoords; the capture bars' crests are FitFactionArt and SetFactionArt's)
EllesmereUI._ModuleNS[ADDON_NAME] = ns  -- LOD options files read this module ns via the registry
ns.CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))

-- External weak-keyed lookup table for frame state (prevents tainting Blizzard frames)
local FFD, GetFFD = EllesmereUI.NewFrameData()

-------------------------------------------------------------------------------
--  Per-window skin style ("eui"|"blizzard"|"off"). Enable keys are
--  the on/off source of truth (key false = "off"; a STOCK_WINDOWS key is "off"
--  until it is true); blizzWindowSkinStyles only
--  records WHICH style an enabled window uses (nil = "eui"). "blizzard" is the
--  Blizz Default of the cards that keep a look of their own there (STYLE_CARDS):
--  the Character Sheet's is Blizzard's own sheet with the EllesmereUI stats, slot
--  text and socket panel, the retail Friends List's is Blizzard's window with the
--  class icon, class-colored name and region mark on its rows. "off" leaves
--  either window untouched.
-------------------------------------------------------------------------------
local WINDOW_ENABLE_KEYS = {
    charsheet       = "themedCharacterSheet",
    inspect         = "themedInspectSheet",
    lfg             = "reskinLFGMenu",
    greatvault      = "reskinGreatVault",
    collections     = "reskinCollections",
    playerspells    = "reskinPlayerSpells",
    adventureguide  = "reskinAdventureGuide",
    professionsbook = "reskinProfessionsBook",
    guild           = "reskinGuild",
    calendar        = "reskinCalendar",
    achievements    = "reskinAchievements",
    mail            = "reskinMail",
    catalyst        = "reskinCatalyst",
    socket          = "reskinSocket",
    itemupgrade     = "reskinItemUpgrade",
    loot            = "reskinLoot",
    loottoast       = "reskinLootToast",
    bnettoast       = "reskinBNetToast",
    lootroll        = "reskinLootRoll",
    loothistory     = "reskinLootHistory",
    groupinvite     = "reskinGroupInvite",
    readycheck      = "reskinReadyCheck",
    deathrecap      = "reskinDeathRecap",
    micromenu       = "reskinMicroMenu",
    housing         = "reskinHousing",
    professions     = "reskinProfessions",
    worldmap        = "reskinWorldMap",
    dressup         = "reskinDressUp",
    transmog        = "reskinTransmog",
    merchant        = "reskinMerchant",
    auctionhouse    = "reskinAuctionHouse",
    macros          = "reskinMacros",
    settings        = "reskinSettings",
    gamemenu        = "reskinGameMenu",
    addonlist       = "reskinAddonList",
    craftorders     = "reskinCraftOrders",
    trainer         = "reskinTrainer",
    gossip          = "reskinGossip",
    itemtext        = "reskinItemText",
    quest           = "reskinQuest",
    inspectrecipe   = "reskinInspectRecipe",
    delves          = "reskinDelves",
    socialui        = "reskinSocialUI",
    -- delvepicker is the Delves TIER PICKER, a separate frame from the
    -- companion configuration window that `delves` above covers.
    queuestatus     = "reskinQueueStatus",
    delvepicker     = "reskinDelvePicker",
    playerchoice    = "reskinPlayerChoice",
    trade           = "reskinTrade",
    flagcarrier     = "reskinFlagCarriers",
    flightmap       = "reskinFlightMap",
    pvpscoreboard   = "reskinPVPScoreboard",
}
-- WoW Forever's own windows: the bag bar, Progress Legacy, Pet Stable, keyring and world refresh timer skins exist only there.
if EllesmereUI.IS_FOREVER then
    WINDOW_ENABLE_KEYS.bagbar       = "reskinBagBar"
    WINDOW_ENABLE_KEYS.legacysystem = "reskinLegacySystem"
    WINDOW_ENABLE_KEYS.stable       = "reskinStable"
    WINDOW_ENABLE_KEYS.keyring      = "reskinKeyring"
    WINDOW_ENABLE_KEYS.shardtransfer = "reskinShardTransfer"
end

-- Windows whose skin starts at Blizz Default.
-- Their enable key reads on only when true, where every other
-- window's reads on until it is false, so a fresh install, a module reset, an
-- import from a build before the card and the first visit of every look all
-- leave them off; their card writes true or false. Enable keys are read and
-- written through EnabledValue / OnValue, never `~= false` / `= nil` directly.
local STOCK_WINDOWS = { flagcarrier = true, deathrecap = true }
local function EnabledValue(winKey, v)
    if STOCK_WINDOWS[winKey] then return v == true end
    return v ~= false
end
-- The cards with a Blizz Default style of their own, and the field each one's
-- style takes in a look's slot (SwapWindowSkinStyle).
local STYLE_CARDS = { charsheet = "charsheetStyle" }
if not EllesmereUI.IS_FOREVER then STYLE_CARDS.socialui = "socialuiStyle" end
-- What "on" is stored as: nil (the install default) or, for a stock window, true.
local function OnValue(winKey)
    if STOCK_WINDOWS[winKey] then return true end
    return nil
end
--- Master PER-PROFILE kill switch for ALL Blizzard window skinning: window engine
--- + every pack, plus CharacterSheet/Inspect, SocketPanel, LFG skins. Lives at
--- profiles[name].disableWindowSkins, resolved live (follows profile switches,
--- rides exports); nil/false = enabled. Per-window enable keys and style picks are
--- PRESERVED while killed. Skins install at load, so crossings need a reload
--- (callers show the popup). Queue Popup and Dragon Riding are not windows and stay untouched.
function EllesmereUI.BlizzWindowSkinsKilled()
    local prof = EllesmereUI.GetActiveProfileData()
    return (prof and prof.disableWindowSkins) and true or false
end

-------------------------------------------------------------------------------
--  One-time style seed for window keys added after the fact: each adopts
--  whichever style (EUI/Modern/off) the user already runs MOST windows with,
--  instead of defaulting ON in EUI. Counts RAW stored state (not GetBlizzWindowStyle)
--  so the kill switch cannot skew the vote; touched keys are left alone; ties fall to
--  EUI. Marker-gated to once per account, at ADDON_LOADED (parent SVs are in by then, before PLAYER_LOGIN apply).
--
--  One BATCH per shipment, each with its OWN marker: a spent marker is never
--  revisited, so a later batch riding the older one would silently skip every
--  account that already ran it.
-------------------------------------------------------------------------------
do
    local BATCHES = {
        { marker = "lootSkinStyleSeeded",  keys = { "lootroll", "loothistory", "groupinvite" } },
        { marker = "readyCheckStyleSeeded", keys = { "readycheck" } },
        { marker = "queueChoiceTradeStyleSeeded",
          keys = { "queuestatus", "delvepicker", "playerchoice", "trade" } },
        { marker = "bnetToastStyleSeeded", keys = { "bnettoast" } },
        { marker = "itemTextStyleSeeded", keys = { "itemtext" } },
        -- The pause menu's card replaced Tooltips & Menus' Enable Blizzard
        -- Pause Menu, whose key it keeps (reskinGameMenu; owner 2026-11-30).
        -- That switch's on (true, which the popup reskin split migration also
        -- wrote) says nothing of the windows' look, so it is cleared and the
        -- card follows the vote; its off stays, the card at Blizz Default.
        { marker = "gameMenuStyleSeeded", keys = { "gamemenu" },
          prep = function(db) if db.reskinGameMenu == true then db.reskinGameMenu = nil end end },
        { marker = "flightMapStyleSeeded", keys = { "flightmap" } },
        { marker = "pvpScoreboardStyleSeeded", keys = { "pvpscoreboard" } },
    }
    -- (The Friends List card takes no vote: friends_list_into_window_skins_v1
    -- in EllesmereUI_Migration.lua sets it from the old Friends List module.)
    if EllesmereUI.IS_FOREVER then
        -- WoW Forever: the shipment where the LFG Menu card began skinning
        -- that client's Looking For Group window.
        BATCHES[#BATCHES + 1] = { marker = "foreverLfgSkinSeeded", keys = { "lfg" } }
        -- WoW Forever: the micro menu and the bag bar began skinning there.
        BATCHES[#BATCHES + 1] = { marker = "foreverMicroBagSkinSeeded", keys = { "micromenu", "bagbar" } }
        -- WoW Forever: the Progress Legacy window began skinning there.
        BATCHES[#BATCHES + 1] = { marker = "foreverLegacySkinSeeded", keys = { "legacysystem" } }
        -- WoW Forever: the Pet Stable window began skinning there.
        BATCHES[#BATCHES + 1] = { marker = "foreverStableSkinSeeded", keys = { "stable" } }
        -- WoW Forever: the keyring window began skinning there.
        BATCHES[#BATCHES + 1] = { marker = "foreverKeyringSkinSeeded", keys = { "keyring" } }
        -- WoW Forever: the world refresh timer toast began skinning there.
        BATCHES[#BATCHES + 1] = { marker = "foreverShardTransferSkinSeeded", keys = { "shardtransfer" } }
    end
    local function SeedBatch(marker, newKeys, prep)
        if EllesmereUIDB[marker] then return end
        EllesmereUIDB[marker] = true
        if prep then prep(EllesmereUIDB) end
        local styles = EllesmereUIDB.blizzWindowSkinStyles
        local isNew = {}
        for _, k in ipairs(newKeys) do isNew[k] = true end
        local off, modern, eui = 0, 0, 0
        for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
            -- A window that starts at Blizz Default says nothing of the
            -- player's taste.
            if not isNew[winKey] and not STOCK_WINDOWS[winKey] then
                -- A Blizz Default style keeps Blizzard's look.
                if EllesmereUIDB[ek] == false or (styles and styles[winKey] == "blizzard") then
                    off = off + 1
                elseif styles and styles[winKey] == "modern" then
                    modern = modern + 1
                else
                    eui = eui + 1
                end
            end
        end
        for _, winKey in ipairs(newKeys) do
            local ek = WINDOW_ENABLE_KEYS[winKey]
            local touched = EllesmereUIDB[ek] ~= nil
                or (styles and styles[winKey] ~= nil)
            if not touched then
                if off > eui and off > modern then
                    EllesmereUIDB[ek] = false
                elseif modern > eui and modern >= off then
                    if not styles then
                        styles = {}
                        EllesmereUIDB.blizzWindowSkinStyles = styles
                    end
                    styles[winKey] = "modern"
                end
                -- EUI majority (or tie): nil already means EUI-on.
            end
        end
    end
    -- The font look record a whole-UI style switch writes beside the window
    -- swap (fonts._styleSlots.active); the active profile's lives in the live
    -- font store, every other profile's in its own snapshot.
    local function FontLookOf(db, name, prof)
        local fonts = (name == (db.activeProfile or "Default")) and db.fonts or prof.fonts
        local fs = type(fonts) == "table" and fonts._styleSlots
        local look = type(fs) == "table" and fs.active
        if look == "eui" or look == "blizzard" or look == "classic" then return look end
        return nil
    end

    -- Once per account: windows on a stock look with NO profile recording a
    -- look (no windowSkinLook, no font look record -- a glyph-fallback locale
    -- never writes the latter) -- the active profile adopts the look its
    -- windows are on, so nothing moves.
    local function AdoptLegacyWindowLook(db)
        if db.windowLookPerProfile then return end
        db.windowLookPerProfile = true
        local slots = db.windowSkinStyleSlots
        local live = type(slots) == "table" and slots.active
        if not live or live == "eui" or type(db.profiles) ~= "table" then return end
        for name, p in pairs(db.profiles) do
            if type(p) == "table" and (p.windowSkinLook or FontLookOf(db, name, p)) then return end
        end
        local p = db.profiles[db.activeProfile or "Default"]
        if type(p) == "table" then p.windowSkinLook = live end
    end

    -- Once per account: the Character Sheet's Blizz Default used to be the
    -- Style page's Character Sheet row (profile-root flags; copies an older
    -- build left on the account root count too). The profile the live
    -- windows belong to hands its choice to the sheet's card, and the look
    -- slots give every other look its own default. A WoW Forever profile
    -- from before that row existed there follows its stock look, as the
    -- row's own adoption did. When the live look is a stock one, the skin the
    -- sheet wore before (EllesmereUI or Modern) is kept for the EllesmereUI
    -- look.
    local function AdoptCharSheetCardStyle(db)
        if db.charSheetCardStyleAdopted then return end
        db.charSheetCardStyleAdopted = true
        local name = db.activeProfile or "Default"
        local p = type(db.profiles) == "table" and db.profiles[name]
        if type(p) ~= "table" then p = nil end
        local stock = db.charSheetUseBlizzardStyle or db.charSheetUseClassicStyle
            or (p and (p.charSheetUseBlizzardStyle or p.charSheetUseClassicStyle))
        if not stock and p and EllesmereUI.IS_FOREVER and not db.foreverCharSheetStyleAdopted
           and p.charSheetUseBlizzardStyle == nil and p.charSheetUseClassicStyle == nil then
            local look = p.windowSkinLook or FontLookOf(db, name, p)
            stock = look == "blizzard" or look == "classic"
        end
        if not stock then return end
        local styles = db.blizzWindowSkinStyles
        if type(styles) ~= "table" then
            styles = {}
            db.blizzWindowSkinStyles = styles
        end
        local slots = db.windowSkinStyleSlots
        if type(slots) == "table" and slots.active and slots.active ~= "eui"
           and type(slots.eui) == "table" and slots.eui.charsheetStyle == nil then
            slots.eui.charsheetStyle = styles.charsheet or "eui"
        end
        styles.charsheet = "blizzard"
    end

    -- Retail, one time (friendsListOnly, EllesmereUI_FriendsMove.lua): this
    -- module was off on every character and is on now for its Friends List card
    -- alone, so every other part starts off: each window, the tooltips, popups
    -- and menus, the queue popup, the widget bars, other addons' skins, the HUD
    -- reskins, the card extras that run without their card, the Skyriding HUD and
    -- the chat bubbles. Detailed tooltips stay as the game has them. A whole-UI
    -- look the player is on keeps its record; the others start from this.
    -- Turned on by the player while the request is still "pending", it comes up whole.
    local function KeepFriendsListAlone(db)
        local alone = db.friendsListOnly == true
        db.friendsListOnly = nil
        if not alone then return end
        local off = {}
        for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
            if winKey ~= "socialui" then
                db[ek] = false
                if winKey ~= "charsheet" and winKey ~= "inspect" then off[ek] = false end
            end
        end
        db.customTooltips, db.reskinPopupsMenus = false, false
        db.reskinQueuePopup, db.reskinWidgetBars = false, false
        db.thirdPartySkinsOff = true
        for _, k in ipairs({ "reskinTimerBars", "reskinExtraActionButton", "reskinVehicleLeaveButton",
                             "reskinQueueButton", "reskinLossOfControl", "reskinGhostFrame",
                             "reskinCaptureBars", "mailAltList", "merchantBulkBuy", "lfgRememberRoles" }) do
            db[k] = nil
        end
        db.uberTooltipsManual = true
        db.uberTooltips = C_CVar.GetCVar("UberTooltips") == "1"
        for _, p in pairs(type(db.profiles) == "table" and db.profiles or {}) do
            if type(p) == "table" then
                p.disableWindowSkins = nil  -- would take the card down too
                if type(p.chatBubbles) == "table" then p.chatBubbles.enabled = false end
                local hud = type(p.addons) == "table" and p.addons.EllesmereUIDragonRiding
                if type(hud) == "table" then hud.enabled = false end
            end
        end
        local look = EllesmereUI.ProfileWindowSkinLook(EllesmereUI.GetActiveProfileData(), db.fonts)
        db.windowSkinsStockSeeded = nil
        db.windowSkinStyleSlots = look and look ~= "eui" and { active = look, eui = off } or nil
    end

    local seedFrame = CreateFrame("Frame")
    seedFrame:RegisterEvent("ADDON_LOADED")
    -- Registered here, first among this addon's frames, so the login pass
    -- runs after the spec profile pre-seed and before any window skin or
    -- character sheet reads its settings.
    seedFrame:RegisterEvent("PLAYER_LOGIN")
    seedFrame:SetScript("OnEvent", function(self, event, name)
        if event == "PLAYER_LOGIN" then
            self:UnregisterEvent("PLAYER_LOGIN")
            EllesmereUI.ReconcileWindowSkinLook()
            return
        end
        if name ~= ADDON_NAME then return end
        self:UnregisterEvent("ADDON_LOADED")
        if not EllesmereUIDB then EllesmereUIDB = {} end
        KeepFriendsListAlone(EllesmereUIDB)
        for _, batch in ipairs(BATCHES) do SeedBatch(batch.marker, batch.keys, batch.prep) end
        AdoptLegacyWindowLook(EllesmereUIDB)
        AdoptCharSheetCardStyle(EllesmereUIDB)
        EllesmereUI.ReconcileWindowSkinLook()
    end)
end

function EllesmereUI.GetBlizzWindowStyle(winKey)
    -- Third-party skins have their own enable switches and share the window background.
    if type(winKey) == "string" and winKey:sub(1, 3) == "tp:" then
        return EllesmereUI.GetThirdPartySkinStyle()
    end
    if EllesmereUI.BlizzWindowSkinsKilled() then return "off" end
    local ek = WINDOW_ENABLE_KEYS[winKey]
    if ek and not EnabledValue(winKey, EllesmereUIDB and EllesmereUIDB[ek]) then return "off" end
    local styles = EllesmereUIDB and EllesmereUIDB.blizzWindowSkinStyles
    local s = styles and styles[winKey]
    if s == "blizzard" then
        -- WoW Forever's Friends List card has no such style: a retail pick that
        -- came with a profile string is its Blizz Default, "off".
        if winKey == "socialui" and not STYLE_CARDS.socialui then return "off" end
        return s
    end
    return "eui"
end

-- The pause menu's skin, its Window Skins card (gamemenu, owner 2026-11-30):
-- "eui" while the card reads EllesmereUI (a saved Modern included), "off" at
-- Blizz Default or under the kill switch. Read once at login by the pause
-- menu's pack and the parent's two menu buttons: a change applies at the
-- next reload, as every card's does.
function EllesmereUI.GameMenuWindowStyle()
    return EllesmereUI.GetBlizzWindowStyle("gamemenu") == "eui" and "eui" or "off"
end

function EllesmereUI.BlizzWindowCustomBackground(winKey)
    local db = EllesmereUIDB
    if not db then return false end
    if winKey == "inspect" then winKey = "charsheet" end
    if db.blizzWindowBackground == nil then
        local styles = db.blizzWindowSkinStyles
        return styles ~= nil and styles[winKey] == "modern"
    end
    if db.blizzWindowBackground ~= "custom" then return false end
    local legacy = db.blizzWindowLegacyBackgrounds
    return not legacy or legacy[winKey] ~= false
end

-- Third-party skins follow Background. Migrated mixes keep the old majority vote.
function EllesmereUI.GetThirdPartySkinStyle()
    if not EllesmereUIDB then return "eui" end
    if not EllesmereUIDB.blizzWindowLegacyBackgrounds and
        (EllesmereUIDB.blizzWindowBackground or not EllesmereUIDB.blizzWindowSkinStyles) then
        return EllesmereUI.BlizzWindowCustomBackground() and "modern" or "eui"
    end
    local eui, modern = 0, 0
    -- Under a stock look (windowSkinStyleSlots.active) a window still votes
    -- as it stands in the EllesmereUI look's slot, so switching the whole UI
    -- leaves the vote where it was.
    local slots = EllesmereUIDB and EllesmereUIDB.windowSkinStyleSlots
    local euiSlot = type(slots) == "table" and slots.active and slots.active ~= "eui"
        and type(slots.eui) == "table" and slots.eui or nil
    local killed = EllesmereUI.BlizzWindowSkinsKilled()
    for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
        -- The inspect sheet renders in the character sheet's style: one vote.
        if winKey ~= "inspect" then
            local s = EllesmereUI.GetBlizzWindowStyle(winKey)
            -- A card on its Blizz Default style wears no skin: it votes like
            -- a window that is off.
            if s == "blizzard" then s = "off" end
            if s == "off" and not killed and euiSlot and EnabledValue(winKey, euiSlot[ek]) then
                s = "eui"
            end
            if s == "eui" then
                if EllesmereUI.BlizzWindowCustomBackground(winKey) then modern = modern + 1
                else eui = eui + 1 end
            end
        end
    end
    return (modern > eui) and "modern" or "eui"
end

-- Windows of ours with no card of their own (Simple Loot Council's) follow the
-- window skins as a whole: "off" under the kill switch or while more cards
-- stand at Blizz Default or off than wear a skin (Blizzard Style and Classic
-- WoW UI put every card there), else the shared background third-party skins
-- take ("eui" or "modern"). A card that starts at Blizz Default casts no vote.
-- Defined only while this module loads: callers test for it.
function EllesmereUI.CardlessWindowStyle()
    if EllesmereUI.BlizzWindowSkinsKilled() then return "off" end
    local off, on = 0, 0
    for winKey in pairs(WINDOW_ENABLE_KEYS) do
        if winKey ~= "inspect" and not STOCK_WINDOWS[winKey] then
            if EllesmereUI.GetBlizzWindowStyle(winKey) == "eui" then on = on + 1 else off = off + 1 end
        end
    end
    if off > on then return "off" end
    return EllesmereUI.GetThirdPartySkinStyle()
end

-- Turn off every window reskin at once (feature-intro popup's "Disable"). Writes explicit
-- false to each enable key (GetBlizzWindowStyle -> "off"); blizzWindowSkinStyles is left intact so re-enable restores styles. Reskins install at load, so the caller must reload.
function EllesmereUI.DisableAllBlizzWindowSkins()
    if not EllesmereUIDB then EllesmereUIDB = {} end
    for _, ek in pairs(WINDOW_ENABLE_KEYS) do
        EllesmereUIDB[ek] = false
    end
end

-- A style chosen for the whole UI (the first-install picker, the Style page's
-- Apply to All) swaps the window skins through per-style slots:
-- EllesmereUIDB.windowSkinStyleSlots = { active = the look whose windows are
-- live, eui/blizzard/classic/forever = that look's enable keys }. Leaving a
-- look saves its windows into its slot; entering one loads its slot, so each
-- look comes back as it was left, per-window picks included. First visit:
-- Blizzard Style and Classic WoW UI keep Blizzard's own windows, every one at
-- Blizz Default; the EllesmereUI look and WoW Forever put every one back to
-- its default (on), the character sheet on its EllesmereUI skin -- except
-- that WoW Forever keeps the micro menu and the bag bar at Blizz Default, and
-- no look turns on a window that starts there (STOCK_WINDOWS). A slot holds on/off booleans; a window a slot never recorded (one
-- added later) takes the look's first-visit value. Styles
-- (blizzWindowSkinStyles) are never touched, so a window turned back on keeps
-- its skin -- except the character sheet's and the retail Friends List's,
-- which the slots carry as `charsheetStyle` and `socialuiStyle`: Blizz Default
-- is a style there (Blizzard Style's and Classic WoW UI's first visit), and
-- their Off (with the inspect sheet riding the character sheet's) stays out of
-- the slots, so such a window turned off stays off in every look. A one-way seed record from before the slots
-- (windowSkinsStockSeeded) converts on the first swap: its windows were on
-- under the EllesmereUI look, and legacyStock names the look it belongs to.
-- dryRun: only report whether the whole UI's window look would change.
local function WindowInSlots(winKey)
    return not STYLE_CARDS[winKey] and winKey ~= "inspect"
end
-- The looks whose first visit skins the windows (winKey nil: the look as a
-- whole). WoW Forever leaves the micro menu and the bag bar at Blizz Default,
-- every look a window that starts there.
local FOREVER_STOCK = { micromenu = true, bagbar = true }
local function LookSkinsWindows(look, winKey)
    if winKey and STOCK_WINDOWS[winKey] then return false end
    if look == "forever" then return not (winKey and FOREVER_STOCK[winKey]) end
    return look == "eui"
end
function EllesmereUI.SwapWindowSkinStyle(to, dryRun, legacyStock)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    local slots = EllesmereUIDB.windowSkinStyleSlots
    if type(slots) ~= "table" then slots = nil end
    local rec = EllesmereUIDB.windowSkinsStockSeeded
    local from = (slots and slots.active)
        or (type(rec) == "table" and (legacyStock or "blizzard")) or "eui"
    if from == to then return false end
    if dryRun then return true end
    if not slots then
        slots = {}
        if type(rec) == "table" then
            local eui = {}
            for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
                if WindowInSlots(winKey) then
                    eui[ek] = rec[winKey] and true or EnabledValue(winKey, EllesmereUIDB[ek])
                end
            end
            slots.eui = eui
        end
        EllesmereUIDB.windowSkinStyleSlots = slots
    end
    EllesmereUIDB.windowSkinsStockSeeded = nil
    local styles = EllesmereUIDB.blizzWindowSkinStyles
    if type(styles) ~= "table" then styles = nil end
    local out = {}
    for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
        if WindowInSlots(winKey) then out[ek] = EnabledValue(winKey, EllesmereUIDB[ek]) end
    end
    for winKey, field in pairs(STYLE_CARDS) do
        out[field] = (styles and styles[winKey]) or "eui"
    end
    slots[from] = out
    local saved = slots[to]
    if type(saved) ~= "table" then saved = nil end
    for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
        if WindowInSlots(winKey) then
            local v = saved and saved[ek]
            if v == nil then v = LookSkinsWindows(to, winKey) end
            -- On = OnValue (nil, the install default, or true for a stock
            -- window), off = false. An explicit branch: `x and false or nil`
            -- can only ever yield nil.
            if v then EllesmereUIDB[ek] = OnValue(winKey) else EllesmereUIDB[ek] = false end
        end
    end
    -- The style cards. A look's first visit (or a slot saved before the card
    -- rode them): Blizz Default on Blizzard Style and Classic WoW UI; on the
    -- EllesmereUI look and WoW Forever a Blizz Default goes back to the
    -- EllesmereUI skin and any other pick stays.
    local legacy = EllesmereUIDB.blizzWindowLegacyBackgrounds
    if legacy then
        legacy.sheetLooks = legacy.sheetLooks or {}
        legacy.sheetLooks[from] = legacy.charsheet
        if saved and saved.charsheetStyle then
            legacy.charsheet = legacy.sheetLooks[to] == true
        elseif not LookSkinsWindows(to) or (styles and styles.charsheet == "blizzard") then
            legacy.charsheet = false
        end
    end
    for winKey, field in pairs(STYLE_CARDS) do
        local pick = saved and saved[field]
        if pick == nil then
            if not LookSkinsWindows(to) then
                pick = "blizzard"
            elseif styles and styles[winKey] == "blizzard" then
                pick = "eui"
            end
        end
        if pick == "eui" then
            if styles then styles[winKey] = nil end
        elseif pick then
            if not styles then
                styles = {}
                EllesmereUIDB.blizzWindowSkinStyles = styles
            end
            styles[winKey] = pick
        end
    end
    slots.active = to
    return true
end

-- Every window card at once (the setup wizard's window step,
-- EllesmereUI_SetupWizard_Windows.lua, runs it after its style pick has
-- swapped the windows to that look). on: every window as the look's own
-- first visit skins it -- the EllesmereUI look's, or under the WoW Forever
-- look that look's, which leaves the micro menu and the bag bar at Blizz
-- Default (FOREVER_STOCK) -- with the style cards (STYLE_CARDS) and the inspect
-- sheet on their EllesmereUI skin. off: every card at Blizz Default, as a stock
-- look's first visit leaves it: a style card on its Blizz Default style, its
-- own On/Off untouched. A window
-- that starts at Blizz Default (STOCK_WINDOWS) is left as it is
-- by on and set to Blizz Default by off. A key is written only when its
-- window's on/off changes, and only the enable keys and the style cards'
-- styles are written, so the pick belongs to the look in use and banks into
-- its slot at the next whole-UI switch (SwapWindowSkinStyle); nothing new is
-- saved. Skins install at load: the caller reloads. Returns true when
-- anything changed.
function EllesmereUI.SetAllBlizzWindowSkins(on)
    on = on and true or false
    if not EllesmereUIDB then EllesmereUIDB = {} end
    local db = EllesmereUIDB
    local slots = db.windowSkinStyleSlots
    local look = (type(slots) == "table" and slots.active == "forever") and "forever" or "eui"
    local changed = false
    local function Set(winKey, ek, want)
        if EnabledValue(winKey, db[ek]) == want then return end
        -- On = OnValue (nil, or true for a stock window), off = false. An
        -- explicit branch: `x and OnValue(k) or false` can only give false.
        if want then db[ek] = OnValue(winKey) else db[ek] = false end
        changed = true
    end
    for winKey, ek in pairs(WINDOW_ENABLE_KEYS) do
        if not WindowInSlots(winKey) then
            -- The style cards and the inspect sheet: on with every other window;
            -- off keeps their On/Off (their Blizz Default is a style).
            if on then Set(winKey, ek, true) end
        elseif not (on and STOCK_WINDOWS[winKey]) then
            Set(winKey, ek, on and LookSkinsWindows(look, winKey))
        end
    end
    local styles = db.blizzWindowSkinStyles
    if type(styles) ~= "table" then styles = nil end
    for winKey in pairs(STYLE_CARDS) do
        local stock = styles ~= nil and styles[winKey] == "blizzard"
        if on and stock then
            styles[winKey] = nil
            changed = true
        elseif not on and not stock then
            if not styles then
                styles = {}
                db.blizzWindowSkinStyles = styles
            end
            styles[winKey] = "blizzard"
            changed = true
        end
    end
    return changed
end

-- The whole-UI window look belongs to a PROFILE: the look the whole-UI
-- switch last gave it (profile-root windowSkinLook; a profile from before
-- that key falls back to its font look record, written by the same switch).
-- A profile no whole-UI switch ever touched is on the EllesmereUI look --
-- once the account's windows have been switched at all; before that there
-- is nothing to follow (nil). liveFonts: the live font store, for the
-- active profile (its own snapshot is stale until the next switch).
function EllesmereUI.ProfileWindowSkinLook(prof, liveFonts)
    if type(prof) ~= "table" then return nil end
    local look = prof.windowSkinLook
    -- WoW Forever's own window look; a Forever profile imported on retail
    -- renders Blizzard Style there, so it takes that look's windows.
    if look == "forever" then return EllesmereUI.IS_FOREVER and "forever" or "blizzard" end
    if look == "eui" or look == "blizzard" or look == "classic" then return look end
    local fonts = liveFonts or prof.fonts
    local fs = type(fonts) == "table" and fonts._styleSlots
    look = type(fs) == "table" and fs.active
    if look == "eui" or look == "blizzard" or look == "classic" then return look end
    if EllesmereUIDB and type(EllesmereUIDB.windowSkinStyleSlots) == "table" then return "eui" end
    return nil
end

-- Swap the account-wide window skins to the active profile's look (a no-op
-- when they are on it already). Runs at this addon's load, at login after the
-- spec profile pre-seed, and on every profile switch (RepointAllDBs), so each
-- profile keeps its own window look and a per-window pick always banks into
-- the look it was made under. Skins install at load: a switch that changes
-- the look offers the reload (ProfileChangesWindowSkins).
function EllesmereUI.ReconcileWindowSkinLook()
    local db = EllesmereUIDB
    if type(db) ~= "table" then return end
    local prof = EllesmereUI.GetActiveProfileData()
    local look = EllesmereUI.ProfileWindowSkinLook(prof, db.fonts)
    if look then EllesmereUI.SwapWindowSkinStyle(look, false, look ~= "eui" and look or nil) end
end

-- Standalone builds only: a brand-new WoW Forever account starts on the windows
-- the setup wizard's preselected style gives that client, WoW Forever's own look:
-- every window skinned but the micro menu and the bag bar (FOREVER_STOCK). The
-- look is recorded in the profile, so the Style page and a switch there find it.
if EllesmereUI._IS_STANDALONE and EllesmereUI.IS_FOREVER and not EllesmereUI._FRIENDS_ONLY then
    EllesmereUI.OnFreshStandalone(function(Module)
        Module(ADDON_NAME)   -- makes the active profile
        EllesmereUI.GetActiveProfileData().windowSkinLook = "forever"
        EllesmereUI.SwapWindowSkinStyle("forever")
    end)
end

-- Main-chunk locals the EUI_BlizzardSkin_*.lua files re-import by name.
-- last: the file of the chain that most recently loaded to its end. Every
-- EUI_BlizzardSkin_*.lua file returns at its first lines unless the file
-- before it got there, so one that errors, does not compile or is missing
-- stops the files behind it.
EllesmereUI.NewInternals(ns, "_internals", {
    FFD = FFD, GetFFD = GetFFD,
    last = "main",
})
