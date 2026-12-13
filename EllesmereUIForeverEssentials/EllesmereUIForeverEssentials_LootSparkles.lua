if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-- Quest Item Sparkles (WoW Forever only); graphics presets reset the CVar, so it is set again after each.
local _, module = ...

local F = module.Feature("lootSparkles", { enabled = false })

local CVAR, OWNER = "outlineModeShowLootEffectWhenDisabled", "EllesmereUIForeverEssentials"
local WATCHED = {
    graphicsquality = true,
    raidgraphicsquality = true,
    [CVAR:lower()] = true,
}

local ev = CreateFrame("Frame")

-- EllesmereUIDB.lootSparklesWas: the CVar before the hold (false: it read nil); not exported.
local function Apply()
    local db = EllesmereUIDB
    if not db then return end
    local on = F.Enabled()
    if not on and db.lootSparklesWas == nil then
        ev:UnregisterEvent("CVAR_UPDATE")
        return
    end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("LootSparkles", Apply)
        return
    end
    local cur = C_CVar.GetCVar(CVAR)
    if on then
        if db.lootSparklesWas == nil then db.lootSparklesWas = cur or false end
        -- a client without the CVar: nothing to write
        if cur and cur ~= "1" then EllesmereUI.HoldCVar(CVAR, "1", OWNER) end
        ev:RegisterEvent("CVAR_UPDATE")
    else
        ev:UnregisterEvent("CVAR_UPDATE")
        local was = db.lootSparklesWas
        db.lootSparklesWas = nil
        if was and cur ~= was then
            EllesmereUI.ReleaseCVar(CVAR, was, OWNER)
        else
            EllesmereUI.DropHold(CVAR, OWNER)
        end
    end
end

ev:SetScript("OnEvent", function(_, _, name)
    if type(name) == "string" and WATCHED[name:lower()] then Apply() end
end)

-- Uninstall EUI: the recorder puts the CVar back; the kept value goes too.
EllesmereUI.OnUninstall(function()
    if EllesmereUIDB then EllesmereUIDB.lootSparklesWas = nil end
end)

EllesmereUI._LootSparkles = {
    Get = F.Get,
    Cfg = F.Cfg,
    Apply = Apply,
}

F.Start(Apply)
