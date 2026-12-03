if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  EllesmereUI_GoldLedger.lua -- the gold reads shared by Bags and DataBars.
--
--  Nothing about other characters is saved here: their balances come from the
--  Syndicator addon through its public api (Syndicator.API). Without Syndicator
--  the gold summaries are off and only this character's live gold shows.
--
--  EllesmereUIDB.goldLedger = {
--      tracking = false,                 -- only present when switched off
--  }
--  GL.Chars() lists Syndicator's characters by its "Name-Realm" key:
--  { money, name, realm, class }, this character's money read live.
--
--  The ledger owns money events for every module: one switch (IsTracking /
--  SetTracking, account-wide, on only with Syndicator) and one set of money
--  events, registered only while a module is Register()ed. Modules never
--  register PLAYER_MONEY / ACCOUNT_MONEY themselves.
--
--  Built lazily: EllesmereUI.GetGoldLedger() creates it on the first call, and
--  only a module that is actually loading calls it.
--------------------------------------------------------------------------------

local EUI = _G.EllesmereUI
local built

local function Build()
    local GL = {}

    local type, pairs, ipairs = type, pairs, ipairs
    local issecretvalue = issecretvalue

    local function IsUsable(v)
        return type(v) == "number" and not (issecretvalue and issecretvalue(v))
    end

    local function API()
        local s = _G.Syndicator
        return type(s) == "table" and type(s.API) == "table" and s.API or nil
    end
    local function Ready()
        local api = API()
        return api and api.IsReady and api.IsReady() or false
    end

    -- the gold this addon used to save (legacy stores, the roster's gold
    -- field, the warband figure) goes once
    local function DropSaved(db, ledger)
        if ledger.savedDropped then return end
        db.characterGold, db.dataBarsGold, db.warbandGold = nil, nil, nil
        ledger.warband = nil
        EUI.ClearCharField("gold")
        ledger.savedDropped = true
    end

    -- Bags used to keep the tracking switch per profile (addons.EllesmereUIBags.enableGoldTracking).
    -- Absorbed once: a profile that had it off turns it off for the account, and the key goes.
    -- Later sessions skip it, so an imported profile cannot flip the account switch.
    local function AbsorbTrackingSwitch(db, ledger)
        if ledger.trackingMigrated or type(db.profiles) ~= "table" then return end
        for _, pd in pairs(db.profiles) do
            local addons = type(pd) == "table" and pd.addons
            local bags = type(addons) == "table" and addons.EllesmereUIBags
            if type(bags) == "table" and bags.enableGoldTracking ~= nil then
                if bags.enableGoldTracking == false then ledger.tracking = false end
                bags.enableGoldTracking = nil
            end
        end
        ledger.trackingMigrated = true
    end

    --- The ledger table. Never nil; a throwaway table if the account DB is somehow
    --- absent (never assign the global here: a pre-SavedVariables call could
    --- shadow the real table).
    function GL.Data()
        local db = _G.EllesmereUIDB
        if type(db) ~= "table" then return {} end
        local ledger = db.goldLedger
        if type(ledger) ~= "table" then
            ledger = {}
            db.goldLedger = ledger
        end
        DropSaved(db, ledger)
        AbsorbTrackingSwitch(db, ledger)
        return ledger
    end

    --- Syndicator is loaded (the summaries need it).
    function GL.Available() return API() ~= nil end

    --- This character's Syndicator key, or nil without Syndicator.
    function GL.CharKey()
        local api = API()
        return api and api.GetCurrentCharacter and api.GetCurrentCharacter() or nil
    end

    -- The only places the modules touch the money APIs. A secret or non-number
    -- read comes back nil, so no caller ever does arithmetic on one.
    local function LiveMoney()
        local money = GetMoney()
        if IsUsable(money) then return money end
    end

    -- Readable at any time, not only with the warband bank open.
    local function LiveWarband()
        local bank = C_Bank
        if not (bank and bank.FetchDepositedMoney and Enum and Enum.BankType) then return nil end
        local money = bank.FetchDepositedMoney(Enum.BankType.Account)
        if IsUsable(money) then return money end
    end

    local function Source(key)
        local api = API()
        if not (api and api.GetByCharacterFullName and Ready()) then return nil end
        local ok, src = pcall(api.GetByCharacterFullName, key)
        return ok and type(src) == "table" and src or nil
    end

    --- Every character Syndicator knows, those hidden from its gold list left
    --- out: { [key] = { money, name, realm, class } }; empty without Syndicator.
    function GL.Chars()
        local out, api = {}, API()
        if not (api and api.GetAllCharacters and Ready()) then return out end
        local me = GL.CharKey()
        for _, key in ipairs(api.GetAllCharacters() or {}) do
            local src = Source(key)
            local d = src and type(src.details) == "table" and src.details
            local hidden = d and type(d.show) == "table" and d.show.gold == false
            local money = key == me and LiveMoney() or (src and src.money)
            if d and IsUsable(money) and (key == me or not hidden) then
                out[key] = { money = money, name = d.character or key,
                    realm = d.realm or d.realmNormalized, class = d.className }
            end
        end
        return out
    end

    --- The current character's balance, for display: live, Syndicator's when
    --- the live read is unusable, nil if neither.
    function GL.Money()
        local money = LiveMoney()
        if money then return money end
        local key = GL.CharKey()
        local src = key and Source(key)
        if src and IsUsable(src.money) then return src.money end
    end

    --- The warband bank balance, for display: live, Syndicator's when the live
    --- read is unusable, nil if neither.
    function GL.WarbandMoney()
        local money = LiveWarband()
        if money then return money end
        local api = API()
        if not (api and api.GetWarband and Ready()) then return nil end
        local ok, w = pcall(api.GetWarband, 1)
        if ok and type(w) == "table" and IsUsable(w.money) then return w.money end
    end

    --- Account-wide switch for the gold summaries. On by default, and only
    --- with Syndicator loaded; only the off state is stored.
    function GL.IsTracking()
        return GL.Available() and GL.Data().tracking ~= false
    end

    function GL.SetTracking(on)
        local ledger = GL.Data()
        if on == false then
            ledger.tracking = false
        else
            ledger.tracking = nil
        end
        GL.SyncEvents()
    end

    --------------------------------------------------------------------------------
    --  Money events. One frame, registered only while a module is Register()ed:
    --  PLAYER_MONEY, and ACCOUNT_MONEY while the summaries are on (the warbank).
    --  Callbacks run fn(event, money): the live balance for PLAYER_MONEY, nil
    --  for ACCOUNT_MONEY. Display code reads live values.
    --------------------------------------------------------------------------------
    local consumers, consumerCount = {}, 0
    local eventFrame

    function GL.SyncEvents()
        if not eventFrame then return end
        eventFrame:UnregisterAllEvents()
        if consumerCount == 0 then return end
        eventFrame:RegisterEvent("PLAYER_MONEY")
        if GL.IsTracking() then eventFrame:RegisterEvent("ACCOUNT_MONEY") end
    end

    local function OnMoneyEvent(_, event)
        local money
        if event == "PLAYER_MONEY" then money = LiveMoney() end
        for _, fn in pairs(consumers) do
            if fn ~= true then
                local ok, err = pcall(fn, event, money)
                if not ok then geterrorhandler()(err) end
            end
        end
    end

    --- Start money events for `owner` (any unique key). `fn` is optional.
    --- Registering twice for one owner just replaces its callback.
    function GL.Register(owner, fn)
        if consumers[owner] == nil then consumerCount = consumerCount + 1 end
        consumers[owner] = fn or true
        if not eventFrame then
            eventFrame = CreateFrame("Frame")
            eventFrame:SetScript("OnEvent", OnMoneyEvent)
        end
        GL.SyncEvents()
    end

    function GL.Unregister(owner)
        if consumers[owner] == nil then return end
        consumers[owner] = nil
        consumerCount = consumerCount - 1
        GL.SyncEvents()
    end

    return GL
end

function EUI.GetGoldLedger()
    if not built then built = Build() end
    return built
end
