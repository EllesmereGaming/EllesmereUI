if EUI_CLIENT_BLOCKED then return end if ... == "SimpleLootCouncil" and SimpleLootCouncil and SimpleLootCouncil.EDITION == "eui" then return end if (select(2, ...)).slcInert then return end



SimpleLootCouncil = SimpleLootCouncil or {}
local addon = SimpleLootCouncil
local T = addon.Locale.Text




addon.SCHEMA_VERSION = 18


local interface = GetBuildInfo and select(4, GetBuildInfo())
local forever = type(interface) == "number" and interface < 20000





addon.defaults = {
    schemaVersion = addon.SCHEMA_VERSION,



    debug = false,


    chatWarnings = true,


    logMaxEntries = 10000,
    logDetail = "quiet",




    lootMaster = nil,


    lootMasterKept = nil,


    council = {},



    councilRanks = {},






    responses = {
        { id = "MAINSPEC", text = T["Mainspec"],  r = 0.20, g = 0.80, b = 0.20, sort = 1 },
        { id = "OFFSPEC",  text = T["Offspec"],   r = 1.00, g = 0.60, b = 0.10, sort = 2 },
        not forever and
            { id = "TRANSMOG", text = T["Transmog"],  r = 0.30, g = 0.75, b = 0.85, sort = 3 }
            or nil,
    },



    noteMaxLength = 64,



    whispers = {
        enabled = true,
    },




    awardReasons = {
        { id = "DISENCHANT", text = "Disenchant", log = true },
        { id = "BANK",       text = "Guild bank", log = true },
        { id = "FREE",       text = "Free",       log = false },
    },


    timer = {
        enabled = false,
        duration = 120,
    },


    autoStart = true,

    autoEnd = true,


    vote = {
        selfVote = true,
        multiVote = true,
        hideVotes = false,
    },



    councilQueue = "off",


    shareCouncilBags = true,


    itemStorage = {},


    bagReadings = {},


    boeSeen = {},


    wonCopies = {},



    owedByOthers = {},


    activeRun = {},


    runCopy = {},



    perfRuns = {},


    funnel = {


        guildGroupOnly = true,


        never = false,



        ignore = {},
    },




    raidPrompt = {
        silence = false,


        neverLead = false,

        autoHandover = false,

        dropPromotionOnLead = false,
    },



    ignoredItems = {},


    suppressTradeWarnings = true,



    announce = {
        awards = true,
        trades = true,
        rolls = true,
    },


    encounterLog = {},


    attendance = { nights = {} },


    recordAttendance = true,


    history = {},
    recordHistory = true,

    shareHistory = true,


    historyPruneDays = 0,


    csvDelimiter = nil,




    historyFilter = {},



    historySnapshots = {},


    imported = {},


    historyArchive = {},


    importMaxDays = 365,


    teamShowAlts = true,


    wishlistEnabled = true,
    wishlistSource = "wowutils",


    autopass = true,
    silentAutopass = false,




    autopassTransmog = true,



    masterAutoLoot = true,


    specs = {},


    raidTeam = {
        ranks = {},
    },


    mains = {},


    windows = {},


    mlCompact = false,


    councilHiddenColumns = {},


    voterCompact = false,



    responseTab = false,


    soundNotifications = { responseFrame = true, responseTab = true },


    windowAlpha = 1,


    windowScale = 1.0,


    minimap = { hide = false, angle = 215 },


    pride = false,



    savedAt = nil,



    deleted = {},
}






addon.migrations = addon.Locale.Texts{
    {
        version = 2,
        name = "de-duplicate history and the item ledger",
        notify = T["Duplicate award history entries have been merged. They were caused by a bug that recorded every award twice."],
        func = function(db)


            local WINDOW = 3

            if type(db.history) == "table" then
                local seen, removed = {}, 0


                local ids = {}
                for id in pairs(db.history) do ids[#ids + 1] = id end
                table.sort(ids, function(a, b)
                    local ea = tonumber(db.history[a] and db.history[a].epoch) or 0
                    local eb = tonumber(db.history[b] and db.history[b].epoch) or 0
                    if ea ~= eb then return ea < eb end
                    return tostring(a) < tostring(b)
                end)

                for _, id in ipairs(ids) do
                    local entry = db.history[id]
                    if type(entry) == "table" then
                        local key = table.concat({
                            tostring(entry.link), tostring(entry.winner),
                            tostring(entry.owner), tostring(entry.responseText),
                        }, "\0")
                        local previous = seen[key]
                        local epoch = tonumber(entry.epoch) or 0
                        if previous and math.abs(epoch - previous) <= WINDOW then
                            db.history[id] = nil
                            removed = removed + 1
                        else
                            seen[key] = epoch
                        end
                    end
                end
                db.migrationRemovedHistory = removed
            end


            if type(db.itemStorage) == "table" then
                local seen, kept = {}, {}
                for _, entry in ipairs(db.itemStorage) do
                    local args = entry.args or {}
                    local key = table.concat({
                        tostring(entry.link), tostring(entry.category),
                        tostring(args.recipient), tostring(args.session),
                    }, "\0")
                    if not seen[key] then
                        seen[key] = true
                        kept[#kept + 1] = entry
                    end
                end
                db.itemStorage = kept
            end
        end,
    },
    {
        version = 3,
        name = "clear table-valued boss fields from history",
        func = function(db)



            local cleared = 0
            for _, store in ipairs({ db.history, db.imported }) do
                if type(store) == "table" then
                    for _, entry in pairs(store) do
                        if type(entry) == "table" and entry.boss ~= nil
                            and type(entry.boss) ~= "string" then
                            entry.boss = nil
                            cleared = cleared + 1
                        end
                    end
                end
            end
            db.migrationClearedBoss = cleared
        end,
    },
    {
        version = 4,
        name = "initialise active-run persistence",
        func = function(db)

            if db.activeRun ~= nil and type(db.activeRun) ~= "table" then
                db.activeRun = nil
            end
        end,
    },
    {
        version = 5,
        name = "keep award history by default",
        func = function(db)


            if db.historyPruneDays == 180 then db.historyPruneDays = 0 end
        end,
    },
    {
        version = 6,
        name = "keep a longer diagnostic log",
        func = function(db)

            if db.logMaxEntries == 2000 then db.logMaxEntries = 10000 end
        end,
    },
    {
        version = 7,
        name = "funnel with SLC; guild loot funnel guard off",
        notify = T["The group-loot funnel now runs whenever Simple Loot Council is active, so its switch is gone. The guild loot funnel guard is now off; switch it on in Settings to be asked before your loot is passed outside your guild."],
        func = function(db)

            if type(db.funnel) ~= "table" then return false end
            db.funnel.enabled = nil
            db.funnel.guildGroupOnly = false
        end,
    },
    {
        version = 9,
        name = "guild loot funnel guard on",
        notify = T["The loot funnel now runs in guild groups only by default: you are asked before your loot is passed outside your guild. Set \"Loot funnel in which groups?\" to All Groups in Settings if you would rather not be asked."],
        func = function(db)

            if type(db.funnel) ~= "table" or db.funnel.guildGroupOnly == true then return false end
            db.funnel.guildGroupOnly = true
        end,
    },
    {
        version = 10,
        name = "history archive",
        func = function(db)

            if db.historyArchive ~= nil and type(db.historyArchive) ~= "table" then
                db.historyArchive = nil
            end
            return false
        end,
    },
    {
        version = 11,
        name = "settings back to defaults",
        supersedes = { 7, 9 },
        notify = T["Your Simple Loot Council settings were reset to their new defaults. Your councils, alts, response buttons, raid team and history were kept."],
        func = function(db)

            local settings = {
                "debug", "chatWarnings", "logMaxEntries", "logDetail", "noteMaxLength",
                "whispers", "awardReasons", "boeRoute", "timer", "vote", "allowStartRequests",
                "councilMayStartRuns", "shareCouncilBags", "funnel", "raidPrompt", "ignoredItems",
                "suppressTradeWarnings", "announce", "recordAttendance", "recordHistory",
                "shareHistory", "historyPruneDays", "csvDelimiter", "historyFilter", "importMaxDays",
                "showMoreInfo", "teamShowAlts", "sessionFrame", "wishlistEnabled", "wishlistSource",
                "autopass", "silentAutopass", "autopassTransmog", "masterAutoLoot", "autoOpenQueue",
                "autoAddBags", "mlCompact", "voterCompact", "windowAlpha",
            }
            for _, key in ipairs(settings) do db[key] = nil end
        end,
    },
    {
        version = 12,
        name = "shipped response names translated (retired)",
        func = function()


            return false
        end,
    },
    {
        version = 13,
        name = "council queue mode from the two start switches",
        func = function(db)


            if db.allowStartRequests == true then
                db.councilQueue = db.councilMayStartRuns == true and "start" or "request"
            end
            db.allowStartRequests, db.councilMayStartRuns = nil, nil
        end,
    },
    {
        version = 14,
        name = "response buttons in the client's language (retired)",
        func = function()


            return false
        end,
    },
    {
        version = 15,
        name = "untouched response buttons in the client's language",
        notify = T["Your untouched response buttons now read in your language. Buttons you renamed, recoloured or added were kept."],
        func = function(db)

            if type(db.responses) ~= "table" then return false end
            local function near(a, b) return a == nil or (type(a) == "number" and math.abs(a - b) < 0.001) end
            local changed = false
            for _, default in ipairs(addon.defaults.responses) do
                local english = default.id:sub(1, 1) .. default.id:sub(2):lower()
                if default.text ~= english then
                    for _, stored in ipairs(db.responses) do
                        if type(stored) == "table" and stored.id == default.id and stored.text == english
                            and stored.whisper == nil and near(stored.r, default.r)
                            and near(stored.g, default.g) and near(stored.b, default.b) then
                            stored.text = default.text
                            changed = true
                        end
                    end
                end
            end
            if not changed then return false end
        end,
    },
    {
        version = 16,
        name = "loot response tab off",
        notify = T["The loot response tab in the Loot Council window is now off by default, so your response window opens on its own again. You can switch it back on in Settings."],
        func = function(db)

            if db.responseTab ~= true then return false end
            db.responseTab = false
        end,
    },
    {
        version = 17,
        name = "drop-promotion-on-lead setting renamed",
        func = function(db)

            local prompt = db.raidPrompt
            if type(prompt) ~= "table" or prompt.dropDelegationOnLead == nil then return false end
            prompt.dropPromotionOnLead = prompt.dropDelegationOnLead
            prompt.dropDelegationOnLead = nil
        end,
    },
    {
        version = 18,
        name = "start a session on a boss kill by default",
        notify = T["A boss kill now starts a loot session automatically when you are the Loot Master. You can switch \"Automatically start session on boss kill\" off in Settings."],
        func = function(db)

            if db.autoStart ~= false then return false end
            db.autoStart = true
        end,
    },
}







function addon.ApplyDefaults(db, src)
    for k, v in pairs(src) do
        if db[k] == nil then
            db[k] = (type(v) == "table") and CopyTable(v) or v
        elseif type(v) == "table" and #v == 0 and type(db[k]) == "table" then


            addon.ApplyDefaults(db[k], v)
        end
    end
    return db
end



function addon.RunMigrations(db)
    local notices = {}



    local from = db.schemaVersion
    if from == nil then
        db.schemaVersion = addon.SCHEMA_VERSION
        return notices
    end

    from = tonumber(from)
    if not from or from ~= from then
        if addon.Log then addon.Log:W("Saved", "schemaVersion is not a number; taken as current") end
        from = addon.SCHEMA_VERSION
        db.schemaVersion = from
    end
    if from >= addon.SCHEMA_VERSION then
        return notices
    end

    local pending, superseded = {}, {}
    for _, m in ipairs(addon.migrations) do
        if from < m.version then
            local ok, err = pcall(m.func, db)
            if ok then

                if m.notify and err ~= false then
                    pending[#pending + 1] = { version = m.version, text = m.notify }
                    for _, v in ipairs(m.supersedes or {}) do superseded[v] = true end
                end
            else
                pending[#pending + 1] = { text =
                    addon.Locale.Format(T["Migration %q failed: %s"],
                        tostring(m.name), tostring(err)) }
            end
        end
    end

    for _, p in ipairs(pending) do
        if not (p.version and superseded[p.version]) then notices[#notices + 1] = p.text end
    end

    db.schemaVersion = addon.SCHEMA_VERSION
    db.migratedFrom = from
    return notices
end
