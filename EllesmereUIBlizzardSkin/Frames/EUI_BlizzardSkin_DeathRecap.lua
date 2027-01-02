if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
local WSkin = ns.WSkin

local function SkinEntry(row)
    if not row or row:IsForbidden() then return end
    local spell, damage = row.SpellInfo, row.DamageInfo
    if spell then
        WSkin.Font(spell.Name, 1, 1, 1)
        WSkin.FontFamily(spell.Caster, 0.70, 0.72, 0.75)
        if WSkin.SquareIcon(spell.Icon, spell) and spell.IconBorder then
            spell.IconBorder:SetAlpha(0)
        end
    end
    if damage then
        -- Blizzard switches labels for the largest hit and owns all indicators.
        WSkin.Font(damage.Amount, 1, 0.42, 0.40)
        WSkin.Font(damage.AmountLarge, 1, 0.23, 0.20)
    end
end

local Refresh = WSkin.WindowCallback("deathrecap", function()
    local f = _G.DeathRecapFrame
    if not f or f:IsForbidden() then return end
    WSkin.Font(f.Title, 1, 1, 1)
    WSkin.Font(f.Unavailable, 0.70, 0.72, 0.75)
    if f.CloseButton then WSkin.Font(f.CloseButton:GetFontString(), 1, 1, 1) end
    if f.ScrollBox then f.ScrollBox:ForEachFrame(SkinEntry) end
end)

local function Apply()
    local f = _G.DeathRecapFrame
    if not f or f:IsForbidden() then return end
    local data = WSkin.GetFFD(f)
    if data.recapSkinned then return end

    WSkin.Shell("deathrecap", f)
    WSkin.CloseButton(f.CloseXButton)
    WSkin.Button(f.CloseButton)
    WSkin.WhiteButtonLabel(f.CloseButton)
    WSkin.ScrollBar(f.ScrollBar)
    if f.ScrollBox then
        ScrollUtil.AddInitializedFrameCallback(f.ScrollBox, function(_, row)
            if WSkin.GetStyle("deathrecap") ~= "off" then SkinEntry(row) end
        end, nil, false)
    end
    data.recapSkinned = true
    WSkin.OnLooksChanged(Refresh)
    Refresh()
end

WSkin.RegisterWindow({
    key = "deathrecap",
    addons = { Blizzard_DeathRecap = true },
    apply = WSkin.WindowCallback("deathrecap", Apply),
})
