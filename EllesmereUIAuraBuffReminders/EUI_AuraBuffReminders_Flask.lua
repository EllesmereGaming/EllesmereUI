if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
local _, ns = ...
local I = ns._abrInternals
if not I or I.broken then return end
I.broken = true

local EABR = I.EABR
-- WoW Forever only: nothing here is read on retail.
if not EABR.FOREVER then I.broken = false; return end
local AcquireEntry, CachedGetItemCount = I.AcquireEntry, I.CachedGetItemCount
local _dismissedUntilLoad = I._dismissedUntilLoad

local FLASKS = {
    { key = "supremePower", item = 13512, buff = 17628, name = "Flask of Supreme Power" },
    { key = "distilledWisdom", item = 13511, buff = 17627, name = "Flask of Distilled Wisdom" },
    { key = "titans", item = 13510, buff = 17626, name = "Flask of the Titans" },
    { key = "chromaticResistance", item = 13513, buff = 17629, name = "Flask of Chromatic Resistance" },
    { key = "naturalAccuracy", item = 274273, buff = 1293740, name = "Flask of Natural Accuracy" },
    { key = "naturalAggression", item = 274274, buff = 1293741, name = "Flask of Natural Aggression" },
    { key = "naturalPrecision", item = 274275, buff = 1293742, name = "Flask of Natural Precision" },
    { key = "naturalSwiftness", item = 274276, buff = 1293743, name = "Flask of Natural Swiftness" },
}
local BUFFS = {}
for i, f in ipairs(FLASKS) do BUFFS[i] = f.buff end
EABR.FV_FLASKS = FLASKS
EABR.FV_FLASK_BUFFS = BUFFS
_G._EABR_FV_FLASKS = FLASKS

local DISMISS_KEY = "forever:flask"

function EABR.FvFlaskChoice(fo, class)
    local byClass = fo and fo.flaskByClass
    return byClass and byClass[class] or "auto"
end

-- show, expireAt, remaining: shown while no flask buff is up, or Show Below minutes before it runs out.
function EABR.FvFlaskState(fo)
    if _dismissedUntilLoad[DISMISS_KEY] then return false end
    if EllesmereUI.AuraKit.AurasRestricted() and not EABR.FvRanksReadable(BUFFS) then return false end
    local latest, unreadable = EABR.FvLatestAuraExpiration(BUFFS)
    if unreadable then return false end
    if not latest then return true end
    local warnSec = (fo.flaskShowBelow or 0) * 60
    if warnSec > 0 and EABR.ShowUnderThresholdApplies() then
        local remaining = latest - GetTime()
        if remaining > 0 and EABR.FvNeeds(remaining, warnSec) then return true, latest, remaining end
    end
    return false
end

local function Pick(choice)
    if choice == "auto" then
        for _, f in ipairs(FLASKS) do
            if CachedGetItemCount(f.item) > 0 then return f end
        end
        return FLASKS[1]
    end
    for _, f in ipairs(FLASKS) do
        if f.key == choice then return f end
    end
end

function EABR.CollectForeverFlask(missing, fo, class, expireAt, remaining)
    local flask = Pick(EABR.FvFlaskChoice(fo, class))
    if not flask then return end
    local count = CachedGetItemCount(flask.item)
    if count <= 0 and fo.flaskHideNoItem ~= false then return end
    local e = AcquireEntry()
    e.texture = C_Item.GetItemIconByID(flask.item) or I.Tex(flask.buff)
    if count > 0 then
        e.mode = "item"; e.itemID = flask.item
        e.bagCount = count
    else
        e.mode = "texture"
        e.desaturated = true
        e.tooltipItem = flask.item
    end
    e.label = EllesmereUI.L("Flask")
    e.cat = "forever"; e.dismissKey = DISMISS_KEY
    if expireAt then e.expireAt, e.expireTotal = expireAt, remaining end
    missing[#missing+1] = e
end

I.broken = false
