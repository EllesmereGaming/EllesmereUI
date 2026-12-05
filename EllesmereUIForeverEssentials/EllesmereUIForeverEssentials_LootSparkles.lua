if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-- Quest Item Sparkles (WoW Forever only); graphics presets reset the CVar, so it is set again after each.
local _, module = ...

-- was: the CVar's value before the hold (false when it read nil), kept while held.
local F = module.Feature("lootSparkles", { enabled = false })

local CVAR, OWNER = "outlineModeShowLootEffectWhenDisabled", "EllesmereUIForeverEssentials"
local WATCHED = {
    graphicsquality = true,
    raidgraphicsquality = true,
    [CVAR:lower()] = true,
}

local ev = CreateFrame("Frame")

local function Apply()
    local on = F.Enabled()
    if not on and F.Read().was == nil then
        ev:UnregisterEvent("CVAR_UPDATE")
        return
    end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("LootSparkles", Apply)
        return
    end
    local cur = C_CVar.GetCVar(CVAR)
    if on then
        local cfg = F.Cfg()
        if cfg.was == nil then cfg.was = cur or false end
        if cur ~= "1" then EllesmereUI.HoldCVar(CVAR, "1", OWNER) end
        ev:RegisterEvent("CVAR_UPDATE")
    else
        ev:UnregisterEvent("CVAR_UPDATE")
        local cfg = F.Cfg()
        local was = cfg.was
        cfg.was = nil
        if was and cur ~= was then EllesmereUI.ReleaseCVar(CVAR, was, OWNER) end
    end
end

ev:SetScript("OnEvent", function(_, _, name)
    if type(name) == "string" and WATCHED[name:lower()] then Apply() end
end)

EllesmereUI._LootSparkles = {
    Get = F.Get,
    Cfg = F.Cfg,
    Apply = Apply,
}

F.Start(Apply)
