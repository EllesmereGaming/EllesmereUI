if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_ResourceBars_WarriorCharges.lua
-- ERB adapter for the engine-fed Warrior charge fills. The generic multi-host
-- core lives in the PARENT addon (EllesmereUI_WarriorCharges.lua, exported as
-- _G._EWC) so every consumer gets the feed regardless of enabled children;
-- this file only translates the class resource bar's resolved build into host
-- opts. BuildBars calls ns.WC_Sync with the resolved secondary build, the pip
-- painter calls ns.WC_Recolor with its fully resolved color every pass, also
-- before the engine bar is built.

local _, ns = ...
local EllesmereUI = _G.EllesmereUI

local PLAYER_CLASS = select(2, UnitClass("player"))

local function FillTexPath()
    local ERB = ns.ERB
    local p = ERB and ERB.db and ERB.db.profile
    local key = (p and p.general and p.general.barTexture) or "none"
    return EllesmereUI.ResolveTexturePath(_G._ERB_BarTextures, key,
        "Interface\\Buttons\\WHITE8x8")
end

-- Belt only (the painter's stashed color is the primary source): mirrors the
-- pip painter's exact chain -- dark theme > resource color (falls back to
-- class) > power/class color > custom fill. GetPowerColor(powerKey) is what
-- the painter's POWER_COLORS memo resolves for these string keys; class color
-- comes from GetClassColor, the same source as its CLASS_COLORS memo.
local function FillColor(sp, powerKey)
    if sp.darkTheme and EllesmereUI.GetDarkModeFill then
        local r, g, b = EllesmereUI.GetDarkModeFill()
        return r or 1, g or 1, b or 1, 1
    end
    local ERB = ns.ERB
    if sp.resourceColored then
        if ERB and ERB.ResolveSecondaryResourceColor then
            local r, g, b = ERB.ResolveSecondaryResourceColor(powerKey)
            if r then return r, g, b, 1 end
        end
    elseif sp.classColored == false then
        return sp.fillR or 1, sp.fillG or 1, sp.fillB or 1, 1
    else
        local pc = EllesmereUI.GetPowerColor(powerKey)
        if pc then return pc.r, pc.g, pc.b, 1 end
    end
    local cc = EllesmereUI.GetClassColor(PLAYER_CLASS)
    if cc then return cc.r, cc.g, cc.b, 1 end
    return 1, 1, 1, 1
end

function ns.WC_Recolor(powerKey, r, g, b, a, gdir, er, eg, eb)
    local ewc = _G._EWC
    if ewc then ewc.Recolor("erb", powerKey, r, g, b, a, gdir, er, eg, eb) end
end

-- Threshold/band inputs, handed raw each paint pass; the core change-gates
-- with alloc-free compares and renders them as engine-masked range strips.
function ns.WC_Thresholds(powerKey, mode, count, r, g, b, a,
                          bandOn, bands, bandReverse, reverse)
    local ewc = _G._EWC
    if ewc and ewc.Thresholds then
        ewc.Thresholds("erb", powerKey, mode, count, r, g, b, a,
            bandOn, bands, bandReverse, reverse)
    end
end

-- Border on individual pips: the legacy pips' border, on one engine cell.
local function StyleCell(cell, sp, row)
    local border = cell._border
    if not border then
        border = ns._internals.MakePixelBorder(cell, 0, 0, 0, 1, 1)
        cell._border = border
    end
    ns.ERB_StylePipBorder(border, sp)
    local blizz = ns.ERB_BarsBlizz()
    if blizz then ns.ERB_MaskPip(cell, row._blizzBarMask) end
    EllesmereUI.RoundCorners(cell, (not blizz and sp.cornerRadius) or 0, {
        style = sp.borderTexture or "solid", border = border._frame, corners = sp.cornerMask,
    })
end

-- Called from BuildBars with the resolved secondary build in hand (race-free:
-- the frame is created, sized and styled by the time this runs). Any power
-- type other than the two warrior charge buffs, the Buff Stack Bar and (12.2)
-- Soul Fragments parks the overlay (a no-op until a host exists).
function ns.WC_Sync(frame, sp, powerKey, gen)
    local ewc = _G._EWC
    if not ewc then return end
    local buff = powerKey == "BUFF_STACKS"
    -- 12.2 UNTAGGED [C_Spell.GetSpellCastCount]: the game fills the Soul Fragments
    -- row there. The count text stays ours (a text takes the hidden count, 0 too);
    -- with Hide at Zero the row's own takes over, which is gone with the buff.
    local souls = EllesmereUI.IS_122 == true and powerKey == "SOUL_FRAGMENTS_VENGEANCE"
    if not ((buff or souls or (PLAYER_CLASS == "WARRIOR"
             and (powerKey == "WHIRLWIND_STACKS" or powerKey == "SWEEPING_STRIKES")))
            and frame and sp) then
        ewc.Gate("erb")
        return
    end
    -- Global settings (DB().secondary), as the other special bars.
    local bs = buff and ns.ERB.db.profile.secondary
    local noTicks = bs and bs.buffStacksTicks == false or nil
    if bs then ewc.SetBuffStacks(bs.buffStacksSpellID, bs.buffStacksMax or 5) end
    local fr, fg, fb, fa = FillColor(sp, powerKey)
    -- Empty Bar Overlay: the legacy pips painted every empty slot's backdrop
    -- through ERB.PipBgColor (bgR/G/B/A, dark theme -> opaque dark-mode bg,
    -- fill-opacity compositing). The engine fill renders over a transparent
    -- proxy, so without this strip the empty portion fell through to the
    -- near-black _barBg and dark mode lost all deduction contrast.
    local ebR, ebG, ebB, ebA = 0.1, 0.1, 0.1, 0.5
    local emptyAt
    local ERB2 = ns.ERB
    if ERB2 and ERB2.PipBgColor then
        -- Background on individual pips hides the full-bar backdrop: composite.
        local pipBg = ns.ERB_PipBgOn(sp, false)
        ebR, ebG, ebB, ebA = ERB2.PipBgColor(sp, pipBg)
        -- The background Gradient, stepped per cell where the empties carry it.
        if sp.barBgGradientEnabled and not sp.darkTheme and (pipBg or (sp.fillOpacity or 100) < 100) then
            emptyAt = function(t) return ERB2.PipBgColor(sp, pipBg, t) end
        end
    end
    local wantText = sp.showText and true or false
    if wantText and _G._ERB_TextHiddenByForm and ns.ERB and ns.ERB.db
       and _G._ERB_TextHiddenByForm(ns.ERB.db.profile.secondary) then
        wantText = false
    end
    -- "Only if Power Bar Hidden": the rule BuildBars applies to _countText.
    if wantText and sp.showTextOnlyIfNoPower and not ns._internals.IsPowerBarHidden() then
        wantText = false
    end
    if souls and not sp.hideTextAtZero then wantText = false end
    ewc.Sync("erb", frame, powerKey, {
        texPath = FillTexPath(),
        r = fr, g = fg, b = fb, a = fa,
        fillAlpha = ((sp.fillOpacity or 100) < 100) and ((sp.fillOpacity or 100) / 100) or 1,
        ori = sp.pipOrientation or "HORIZONTAL",
        pipOrientation = sp.pipOrientation,
        pipSpacing = sp.pipSpacing,
        gapColorEnabled = sp.gapColorEnabled,
        gapR = sp.gapR, gapG = sp.gapG, gapB = sp.gapB, gapA = sp.gapA,
        darkTheme = sp.darkTheme,
        sep = {
            empty = { r = ebR, g = ebG, b = ebB, a = ebA },
            emptyAt = emptyAt,
            styleCell = sp.borderOnPips and function(cell) StyleCell(cell, sp, frame) end or nil,
        },
        barBgR = sp.barBgR, barBgG = sp.barBgG, barBgB = sp.barBgB, barBgA = sp.barBgA,
        noTicks = noTicks,
        cellCoords = sp.useContinuousTexture and ns._internals.PipTextureHelpers.Coordinates or nil,
        full = bs and bs.buffStacksFullColor and {
            r = bs.buffStacksFullR, g = bs.buffStacksFullG, b = bs.buffStacksFullB, a = bs.buffStacksFullA,
        } or nil,
        dur = bs and {
            shown = bs.buffStacksDurText,
            size = bs.buffStacksDurSize, anchor = bs.buffStacksDurAnchor,
            x = bs.buffStacksDurX, y = bs.buffStacksDurY,
            r = bs.buffStacksDurR, g = bs.buffStacksDurG, b = bs.buffStacksDurB, a = bs.buffStacksDurA,
        } or nil,
        text = {
            fmt = noTicks and ("%d/" .. (bs.buffStacksMax or 5)) or nil,
            fontFrom = frame._countText,
            r = sp.textR, g = sp.textG, b = sp.textB,
            anchor = sp.textAnchor, x = sp.textXOffset, y = sp.textYOffset,
            shown = wantText,
        },
    })
end
