if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  EllesmereUI_Migration.lua -- loaded after EllesmereUI_Lite.lua, before
--  EllesmereUI_Profiles.lua; runs at ADDON_LOADED for "EllesmereUI" (before
--  child addons init). Legacy migrations removed: the beta-exit wipe (reset
--  version 5) guarantees a clean slate for every user.
--------------------------------------------------------------------------------

local floor = math.floor
-- A standalone build: one module as an addon of its own (the build never renames the word).
local STANDALONE = type((...)) == "string" and (...):find("Standalone") ~= nil

--------------------------------------------------------------------------------
--  ONE-TIME MIGRATION RUNNER
--
--  RegisterMigration({id, scope, description, body}) runs a one-time migration
--  reliably across upgrades/characters/profiles/specs. scope picks ctx + flag
--  host: "global" -> ctx.db=EllesmereUIDB (flag on EllesmereUIDB); "profile" ->
--  ctx.profile/profileName (flag on profileData); "specProfile" ->
--  ctx.specProfile/specKey (flag on specProfData) -- all under ._migrations[id].
--  Runner walks ALL profiles/spec profiles each pass. Bodies run in pcall; flag
--  stamps only on success so a failed body retries next session. Only the
--  "early" phase exists (parent ADDON_LOADED, before child addons init).
--
--  RULES: (1) IDs are forever, never change one -- register a new id instead.
--  (2) Bodies must be idempotent (predicate-gated) even with the flag. (3)
--  Don't iterate profiles/specs inside a body, the runner does that. (4) No
--  live game APIs (UnitClass, GetSpecialization, C_CooldownViewer) -- unreliable
--  at "early" phase. (5) Walk raw ctx.profile/ctx.specProfile, never
--  child.db.profile: child addons haven't initialized.
--------------------------------------------------------------------------------

local _migrations = {}              -- ordered registration list (1..N)
local _migrationsById = {}          -- id -> spec, for dedup + lookup
local _migrationErrors = {}         -- session-only error buffer for /eui migrations
EllesmereUI._migrationErrors = _migrationErrors
-- One-time account steps outside the runner (the WoW Forever blocks at the end of
-- this file): flag in EllesmereUIDB._migrations -> what the step does to one profile.
local _accountSteps = {}

local VALID_SCOPES = { global = true, profile = true, specProfile = true }

function EllesmereUI.RegisterMigration(spec)
    if type(spec) ~= "table" then
        error("RegisterMigration: spec must be a table", 2)
    end
    if type(spec.id) ~= "string" or spec.id == "" then
        error("RegisterMigration: spec.id must be a non-empty string", 2)
    end
    if type(spec.body) ~= "function" then
        error("RegisterMigration: spec.body must be a function", 2)
    end
    if not VALID_SCOPES[spec.scope] then
        error("RegisterMigration: spec.scope must be 'global', 'profile', or 'specProfile' (got '" .. tostring(spec.scope) .. "')", 2)
    end
    if _migrationsById[spec.id] then
        error("RegisterMigration: duplicate migration id '" .. spec.id .. "'", 2)
    end
    _migrations[#_migrations + 1] = spec
    _migrationsById[spec.id] = spec
end

-- Get (and lazily create) the per-scope flag table on the host table.
local function GetFlagTable(host)
    if not host._migrations then host._migrations = {} end
    return host._migrations
end

-- Run a single migration body, stamp the flag on success, log on error.
local function RunOne(spec, ctx, flagHost)
    local flags = GetFlagTable(flagHost)
    if flags[spec.id] then return end
    local ok, err = pcall(spec.body, ctx)
    if ok then
        flags[spec.id] = true
    else
        _migrationErrors[#_migrationErrors + 1] = {
            id    = spec.id,
            scope = spec.scope,
            err   = tostring(err),
            time  = GetTime(),
        }
    end
end

-- Iterate one migration across the appropriate set of targets for its scope.
local function RunMigration(spec)
    if spec.scope == "global" then
        RunOne(spec, { db = EllesmereUIDB }, EllesmereUIDB)

    elseif spec.scope == "profile" then
        if EllesmereUIDB.profiles then
            for profName, profData in pairs(EllesmereUIDB.profiles) do
                if type(profData) == "table" then
                    RunOne(spec, {
                        profile     = profData,
                        profileName = profName,
                    }, profData)
                end
            end
        end

    elseif spec.scope == "specProfile" then
        -- Per-profile store: spellAssignments.profiles[name].specProfiles, seeded
        -- from the legacy flat store by cdm_per_profile_spell_store_v1 (registered
        -- first). Flags ride on each specProfData._migrations, carried by seeding.
        local sa = EllesmereUIDB.spellAssignments
        local profiles = sa and sa.profiles
        if profiles then
            for profName, bucket in pairs(profiles) do
                local sp = type(bucket) == "table" and bucket.specProfiles
                if type(sp) == "table" then
                    for specKey, specProfData in pairs(sp) do
                        if type(specProfData) == "table" then
                            RunOne(spec, {
                                specProfile = specProfData,
                                specKey     = specKey,
                                profileName = profName,
                            }, specProfData)
                        end
                    end
                end
            end
        end
    end
end

-- Public: run all migrations. Called once from the parent ADDON_LOADED handler.
function EllesmereUI.RunRegisteredMigrations()
    if not EllesmereUIDB then EllesmereUIDB = {} end
    if not (EllesmereUIDB.profiles and next(EllesmereUIDB.profiles)) then
        -- Fresh install (no SavedVariables yet) or the Reset All wipe (a table
        -- with no profiles: a few preserved keys, nothing to migrate). Must
        -- stamp globals now, not skip -- an unstamped catalog would run the
        -- whole chain at next load against whatever exists by then (e.g. an
        -- imported profile), treating current-format data as legacy
        -- (concretely: CDM consolidate/detach would rebuild an imported spell
        -- store, pixel-rounding would floor imported positions/sizes, the
        -- colors seed would replace imported palettes) -- and, on the reset
        -- table, every "preserve the old default for veterans" migration would
        -- hand a reset user the OLD default. Profile-scoped stamps live inside
        -- each profile (and ride exports): a new profile takes them as it is
        -- made (StampNewProfile).
        local flags = GetFlagTable(EllesmereUIDB)
        for _, spec in ipairs(_migrations) do
            if spec.scope == "global" then
                flags[spec.id] = true
            end
        end
        return
    end
    for _, profData in pairs(EllesmereUIDB.profiles) do
        local flags = type(profData) == "table" and profData._migrations
        if flags then flags._new = nil end
    end
    for _, spec in ipairs(_migrations) do
        RunMigration(spec)
    end
end

-- A spec's Cooldown Manager data made this session is born in the current
-- format: it carries every specProfile migration's flag from the start.
-- Without them the next load would run each conversion of older data on what
-- the player put in it since (custom buffs on the default Buffs bar, items and
-- claim markers on buff bars, a Bloodlust preset or Tracking Bar are data
-- those conversions take out). Returns prof.
function EllesmereUI.StampSpecProfile(prof)
    if type(prof) ~= "table" then return prof end
    local flags = GetFlagTable(prof)
    for _, spec in ipairs(_migrations) do
        if spec.scope == "specProfile" then flags[spec.id] = true end
    end
    return prof
end

-- A new profile is born in the current format too: it carries every profile
-- migration's flag from the start. Its settings are saved without the ones at
-- their default, so without the flags the next load would read those as an old
-- profile's and write the OLD defaults into it. A migration a later version
-- adds has no flag here and runs. "_new" lasts until the next load: an import
-- of an older string on top of this profile must not inherit the flags
-- (ImportProfile). Returns prof.
function EllesmereUI.StampNewProfile(prof)
    local flags = GetFlagTable(prof)
    for _, spec in ipairs(_migrations) do
        if spec.scope == "profile" then flags[spec.id] = true end
    end
    flags._new = true
    return prof
end

-- Runs fn with db in the account's place: migration bodies also read
-- EllesmereUIDB itself.
local function WithAccount(db, fn)
    local own = EllesmereUIDB
    EllesmereUIDB = db
    local ok, err = pcall(fn)
    EllesmereUIDB = own
    if not ok then error(err, 0) end
end

-- STANDALONE BUILDS ONLY (_adopt stays nil in the suite). A standalone's older
-- data holds settings its current code already reads and writes, but no marks:
-- run on it, these migrations would write old defaults over the player's
-- choices. So each one named here is marked done on such data and never run;
-- one added later has no mark and runs. The list is frozen: never add to it.
local _adopt
if STANDALONE then
    local OLD = {}
    for id in ([[
        clickcast_macro_hover_reaction_v1 clickcast_frame_spell_reaction_v1 spec_overrides_fresh_start_v1
        rb_adv_remigrate_after_wipe_v1 cdm_bars_capture_reset_v1 specov_strip_dragonriding_fkeys_v1
        cdm_per_profile_spell_store_v1 cdm_consolidate_profile_layouts_v1 cdm_detach_spell_layouts_v1
        quest_tracker_blizzard_skin_rebuild_v1 friend_notes_wipe_v1 pixel_perfect_comprehensive_v11
        pixel_perfect_profile_v1 rf_targeted_spells_bool_to_mode_v1 nameplates_miniboss_boss_color_split_v1
        uf_power_border_size_zero_v1 cdm_pandemic_glow_color_table cdm_repair_bar_keys_v1 cdm_remove_misc_bars
        cdm_active_state_anim_none_to_hideactive cdm_mouseover_visibility_to_always cdm_strip_tbb_linked_frames
        cdm_removed_spells_to_ghost_cd_bar cdm_ghost_cd_bar_cleanup_v3 cdm_ghost_strip_racials_v1
        cdm_strip_legacy_spell_keys cdm_consolidate_buff_bars cdm_wipe_legacy_glows_tbb_locations
        cdm_strip_position_based_glow_keys cdm_remove_discontinued_presets cdm_strip_buff_bar_item_ids_v1
        cdm_unanchor_buff_bars cdm_active_state_per_bar_to_per_icon cdm_buff_assignedspells_reseed_v1
        v67_bar_texture_global qt_minimap_ensure_enabled_v2 mt_bestruns_wipe_v1 power_color_defaults_v5
        power_color_fury_to_classcolor_v1 chat_mouseover_to_always_v1 chat_bubbles_to_blizzskin_v1
        np_border_ellesmere_to_simple_v3 np_border_v5 uf_absorb_style_dropdown_v1 uf_absorb_style_boolean_sweep_v1
        cdm_remove_ghost_buff_bar_v1 cdm_remove_ghost_buff_bar_v2 cdm_remove_ghost_buff_spelldata_v1
        rf_split_absorb_edge_mode_v1 uf_castbar_standalone_v1 mythic_timer_default_pos_to_otf_v2
        np_stacking_spacing_50_to_75_v2 break_blizz_owned_anchors_v1 ab_queuestatus_reset_visibility_v1
        uf_per_unit_portrait_style_v1 uf_split_totpet_into_tot_focus_v1 uf_boss_simple_text_seed_v1
        charsheet_default_enabled_v1 unlock_grow_independent_v1 cdm_clear_stale_growedge_v1
        cdm_row_grow_direction_v1 resource_bars_threshold_specs_v1 resource_bars_power_threshold_specs_v1
        resource_bars_health_threshold_specs_v1 ab_default_grow_to_center_v1 ab_advanced_fade_conditions_v1
        enhance_five_bar_off_existing_v1 auto_open_containers_preserve_v1 bags_to_profile_v1
        bags_default_bag_type_v1 bags_mail_close_to_auto_close_v1 bags_hide_pinned_existing_off_v1
        bags_forever_defaults_existing_v1 chat_sidebar_icon_defaults_existing_v1
        rf_heal_prediction_forever_existing_v1 resourcebars_guardian_ironfur_existing_off_v1
        resourcebars_protwar_ignorepain_existing_off_v1 groupfinder_name_colors_existing_on_v1
        uf_castbar_icon_in_width_existing_off_v1 rf_borderless_highlight_existing_off_v1 np_dispel_abg_color_gold_v1
        sync_reset_for_mirror_groups_v2 global_colors_per_profile_seed_v1 qol_secondary_stats_fps_per_profile_v1
        qol_tertiary_stats_checklist_v1 fonts_slug_iconoutline_per_profile_v1 blizzskin_reskin_master_split_v1
        blizzskin_widget_bars_seed_v1 texture_kringel_diamonds_to_blinkii_v1 purge_anchor_debug_log_v1
        minimap_coords_mode_position_v1 minimap_clock_location_mode_v2 minimap_omnium_folio_mode_v1
        cdm_spell_settings_tiers_v1 cdm_hosted_buff_settings_v1 cdm_threshold_text_v1 cdm_buff_order_user_flag_v1
        mythictimer_split_forces_bar_texture_v1 uf_clear_stale_attached_power_border_v1 cdm_buff_cd_claim_markers
        qol_movement_alert_precision_normalize_v2 qol_loot_rolls_hide_row_v1 abr_talent_reminders_per_spec_v1
        abr_forever_self_buffs_split_v1 per_character_data_account_wide_v1 char_roster_v1
        panel_scale_highdpi_reset_v3 uf_player_cast_target_none_v1 rf_dispellable_debuff_party_section_v1
        rf_threat_border_party_section_v2 rf_role_on_name_bar_party_section_v1 ru_cyrillic_font_optin_v1
        erb_power_form_mode_moonkin_bucket_v1 erb_moonkin_form_bucket_v1 rf_merge_groups_growth_axis_v1
        np_important_cast_glow_style_reindex_v1 uf_debuff_filter_tracked_only_v1 uf_visibility_never_keeps_frame_v1
        dm_bar_height_ui_units_v1 swing_timer_visibility_in_combat_v1 swing_timer_indicators_v1
        swing_timer_style_slots_v1 spellid_default_on_v1 bags_category_tip_existing_seen_v1
        junk_items_quality_settings_v1 qt_quest_click_open_log_v1 rf_show_groups_78_forever_v1
        cdm_forever_drop_shadowing_spec_v1 cdm_forever_ghost_rank_aliases_v1 cdm_forever_arcane_blast_bar_v1
        cdm_forever_arcane_blast_icon_v1 pab_shaped_icon_zoom_v1 rf_bm_overwritten_defensives_v1
    ]]):gmatch("%S+") do OLD[id] = true end
    -- On the account, once every older host has its marks.
    local FLAG = "standalone_migrations_baseline_v1"

    -- host = the account, a profile or a spec profile. One that carries marks
    -- of its own came from a suite string or was made here: what it lacks still
    -- runs, unless force says the data is a standalone's own.
    local function Mark(host, scope, force)
        local flags = type(host._migrations) == "table" and host._migrations
        if flags and not force and not flags._new then
            for _, spec in ipairs(_migrations) do
                if spec.scope == scope and OLD[spec.id] and flags[spec.id] then return end
            end
        end
        if not flags then flags = {}; host._migrations = flags end
        for _, spec in ipairs(_migrations) do
            if spec.scope == scope and OLD[spec.id] then flags[spec.id] = true end
        end
    end
    local function MarkSpecs(specProfiles, force)
        if type(specProfiles) ~= "table" then return end
        for _, sp in pairs(specProfiles) do
            if type(sp) == "table" then Mark(sp, "specProfile", force) end
        end
    end
    local function MarkAccount(db, force)
        Mark(db, "global", force)
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" then Mark(prof, "profile", force) end
        end
        local sa = db.spellAssignments
        if type(sa) == "table" and type(sa.profiles) == "table" then
            for _, bucket in pairs(sa.profiles) do
                if type(bucket) == "table" then MarkSpecs(bucket.specProfiles, force) end
            end
        end
    end

    _adopt = {
        -- A profile string's data (MigrateImportedProfile).
        profile = function(data, own)
            local force = own or type(data._migrations) == "table" and data._migrations._new
            Mark(data, "profile", force)
            MarkSpecs(data.cdmSpells, force)
        end,
        -- A full account's (MigrateImportedAccount). An account with no mark
        -- for any of these is a standalone's: a suite account has them all.
        account = function(data, own)
            local flags, force = data._migrations, true
            if type(flags) == "table" and not own then
                for _, spec in ipairs(_migrations) do
                    if spec.scope == "global" and OLD[spec.id] and flags[spec.id] then force = false; break end
                end
            end
            MarkAccount(data, force)
        end,
    }

    -- The boot pass, called by EllesmereUI_Lite.lua as the saved data loads:
    -- after every OnSavedVariablesLoaded step (the version backup copies the
    -- data first), before any defaults are merged. The first one marks every
    -- host the account holds; later ones only what arrived with no mark (a file
    -- put back by hand has no FLAG and counts as the first).
    function EllesmereUI._RunStandaloneMigrations()
        local db = EllesmereUIDB
        if EllesmereUI.Lite.StoreFromBeforeLoad() then
            -- A new account whose module opened its db while its file loaded:
            -- its profile is stamped already, the account is not.
            local flags = GetFlagTable(db)
            for _, spec in ipairs(_migrations) do
                if spec.scope == "global" then flags[spec.id] = true end
            end
        else
            if type(db) == "table" and type(db.profiles) == "table" and next(db.profiles) then
                local flags = db._migrations
                MarkAccount(db, not (type(flags) == "table" and flags[FLAG]))
            end
            EllesmereUI.RunRegisteredMigrations()
        end
        GetFlagTable(EllesmereUIDB)[FLAG] = true
    end
end

-- A profile string is merged over the recipient's profile, and one list of
-- flags cannot describe data of two ages. So the profile migrations the string
-- has not seen run on its data alone, before the merge (ImportProfile). data is
-- shaped like a profile root and carries its own flags. What a migration sets up
-- for a module the string does not hold is dropped: the recipient's stands.
-- ownBackup (a standalone reads it): the player's own backup.
function EllesmereUI.MigrateImportedProfile(data, profileName, ownBackup)
    if _adopt then _adopt.profile(data, ownBackup) end
    local addons, carried = data.addons, {}
    for folder in pairs(addons or {}) do carried[folder] = true end
    local own, layout = EllesmereUIDB, data.unlockLayout
    WithAccount({
        profiles          = { [profileName] = data },
        spellAssignments  = { profiles = { [profileName] = { specProfiles = data.cdmSpells } } },
        unlockAnchors     = layout and layout.anchors or EllesmereUI.Lite.DeepCopy(own.unlockAnchors),
        ppUIScale         = data.uiScale or own.ppUIScale,
        showTertiaryStats = own.showTertiaryStats,
    }, function()
        for _, spec in ipairs(_migrations) do
            if spec.scope == "profile" then RunMigration(spec) end
        end
    end)
    for folder in pairs(data.addons or {}) do
        if not carried[folder] then data.addons[folder] = nil end
    end
    if not addons then data.addons = nil end
end

-- The same for a full account string (ImportFullAccountData): data is shaped like
-- EllesmereUIDB and carries the account's own flags, and what those flags do not
-- name runs on it as if that account had logged in here. The recipient's account
-- and other profiles are never touched; a setting the string did not carry is
-- only filled in where the recipient has none.
function EllesmereUI.MigrateImportedAccount(data, ownBackup)
    if _adopt and type(data.profiles) == "table" then _adopt.account(data, ownBackup) end
    local flags = data._migrations
    if type(flags) ~= "table" or type(data.profiles) ~= "table" then return end
    local carried = {}
    for k in pairs(data) do carried[k] = true end
    WithAccount(data, function()
        for flag, step in pairs(_accountSteps) do
            if not flags[flag] then
                for _, prof in pairs(data.profiles) do step(prof) end
            end
        end
        for _, spec in ipairs(_migrations) do RunMigration(spec) end
    end)
    for k in pairs(data) do
        if not carried[k] and EllesmereUIDB[k] ~= nil then data[k] = nil end
    end
end

--------------------------------------------------------------------------------
--  Registered migrations
--------------------------------------------------------------------------------

-- Hovercast macro bindings ignored their Friendly/Enemy toggles (filter applied
-- only to spell bindings). Now honored: creation defaults (hoverFriendly=true,
-- hoverEnemy=false) would silently break enemy macros, so seed both flags true
-- on existing bindings to stay unfiltered; toggles apply going forward.
EllesmereUI.RegisterMigration({
    id          = "clickcast_macro_hover_reaction_v1",
    scope       = "profile",
    description = "Keep existing hovercast macro bindings unfiltered now that Friendly/Enemy applies to them",
    body        = function(ctx)
        local rf = ctx.profile.addons and ctx.profile.addons.EllesmereUIRaidFrames
        local cc = rf and rf.clickCast
        if type(cc) ~= "table" then return end
        local function seed(list)
            if type(list) ~= "table" then return end
            for _, b in ipairs(list) do
                if type(b) == "table" and b.type == "macro" and b.hovercast then
                    b.hoverFriendly = true
                    b.hoverEnemy    = true
                end
            end
        end
        seed(cc.globals)
        if type(cc.specs) == "table" then
            for _, list in pairs(cc.specs) do seed(list) end
        end
    end,
})

-- The Friendly/Enemy toggles now gate every reaction binding (frame + hover
-- spells, items, hover macros) and "both off" means disabled; an UNSET pair
-- now reads as friendly-only. Legacy semantics were: frame spells/items and
-- hover items ignored the flags (unrestricted); hover spells/macros were
-- help-only iff (friendly and not enemy), harm-only iff (enemy and not
-- friendly), otherwise unrestricted -- including nil/nil and false/false.
-- Seed every reaction binding to booleans reproducing exactly that, and split
-- legacy "Frames + Hovercast" bindings so each path keeps its own behavior.
-- Marker `reactionSeeded` keeps the pass idempotent (a post-migration
-- false/false is a real user disable and must never be re-enabled).
EllesmereUI.RegisterMigration({
    id          = "clickcast_frame_spell_reaction_v1",
    scope       = "global",
    description = "Preserve legacy click-cast reaction behavior when the Friendly/Enemy toggles become active for all reaction bindings",
    body        = function(ctx)
        local cc = ctx.db.clickCast
        if type(cc) ~= "table" then return end
        local function LegacyHover(b)
            local f, e = b.hoverFriendly, b.hoverEnemy
            if f and not e then return true, false end
            if e and not f then return false, true end
            return true, true
        end
        local function migrate(list)
            if type(list) ~= "table" then return end
            local count = #list
            for i = 1, count do
                local b = list[i]
                if type(b) == "table" and not b.reactionSeeded
                   and (b.type == "spell" or b.type == "item"
                        or (b.type == "macro" and b.hovercast)) then
                    if b.hovercast == "both" then
                        -- Frame copy: flags were ignored on the frame path.
                        local frameBinding = {}
                        for key, value in pairs(b) do frameBinding[key] = value end
                        frameBinding.hovercast = false
                        frameBinding.hoverFriendly = true
                        frameBinding.hoverEnemy = true
                        frameBinding.reactionSeeded = true
                        list[#list + 1] = frameBinding
                        b.hovercast = true
                    end
                    if not b.hovercast or b.type == "item" then
                        -- Frame path (any type) and hover items ignored the flags.
                        b.hoverFriendly, b.hoverEnemy = true, true
                    else
                        -- Hover spells / macros: reproduce the old conditional.
                        b.hoverFriendly, b.hoverEnemy = LegacyHover(b)
                    end
                    b.reactionSeeded = true
                end
            end
        end
        migrate(cc.globals)
        if type(cc.specs) == "table" then
            for _, list in pairs(cc.specs) do migrate(list) end
        end
    end,
})

--------------------------------------------------------------------------------
--  Position snap helpers
--  Used by position_snap_v3 and exposed as EllesmereUI.SnapProfilePositions for
--  profile import. MakeSnappers reads EllesmereUIDB.ppUIScale and
--  GetPhysicalScreenSize() at CALL time (once SavedVariables + screen API are up).
--------------------------------------------------------------------------------

local function MakeSnappers()
    local physH = select(2, GetPhysicalScreenSize())
    local perfect = physH and physH > 0 and (768 / physH) or 1
    local uiScale = EllesmereUIDB and EllesmereUIDB.ppUIScale or perfect
    if uiScale <= 0 then uiScale = perfect end
    local onePixel = perfect / uiScale

    local function snap(v)
        if type(v) ~= "number" or v == 0 then return v end
        -- Epsilon-guarded round (matches PP.SnapForES): values a hair off a
        -- half-pixel boundary must snap as at runtime, or frames shift 1px.
        local result = floor(v / onePixel + 0.5 + 0.001) * onePixel
        -- Clean floating point dust
        local rounded = floor(result + 0.5)
        if math.abs(result - rounded) < 0.001 then result = rounded end
        return result
    end
    local function snapPos(tbl)
        if type(tbl) ~= "table" then return end
        if tbl.x then tbl.x = snap(tbl.x) end
        if tbl.y then tbl.y = snap(tbl.y) end
    end
    local function snapPosMap(map)
        if type(map) ~= "table" then return end
        for _, pos in pairs(map) do snapPos(pos) end
    end
    local function snapAnchors(anchors)
        if type(anchors) ~= "table" then return end
        for _, info in pairs(anchors) do
            if type(info) == "table" then
                if info.offsetX then info.offsetX = snap(info.offsetX) end
                if info.offsetY then info.offsetY = snap(info.offsetY) end
            end
        end
    end
    return snapPos, snapPosMap, snapAnchors, snap
end

-- Snap all positions in a single profile data table. Called per profile by the
-- position_snap_v3 migration, and once by profile import.
local function SnapProfilePositions(profData)
    if type(profData) ~= "table" then return end
    local snapPos, snapPosMap, snapAnchors = MakeSnappers()

    local ul = profData.unlockLayout
    if ul then snapAnchors(ul.anchors) end

    local addons = profData.addons
    if type(addons) ~= "table" then return end

    local uf = addons.EllesmereUIUnitFrames
    if uf then snapPosMap(uf.positions) end

    local eab = addons.EllesmereUIActionBars
    if eab then snapPosMap(eab.barPositions) end

    local cdm = addons.EllesmereUICooldownManager
    if cdm then snapPosMap(cdm.cdmBarPositions) end

    local erb = addons.EllesmereUIResourceBars
    if type(erb) == "table" then
        for _, section in pairs(erb) do
            if type(section) == "table" and section.unlockPos then
                snapPos(section.unlockPos)
            end
        end
    end

    local abr = addons.EllesmereUIAuraBuffReminders
    if type(abr) == "table" and abr.unlockPos then
        snapPos(abr.unlockPos)
    end

    local cursor = addons.EllesmereUICursor
    if type(cursor) == "table" then
        if cursor.gcd then snapPos(cursor.gcd.pos) end
        if cursor.cast then snapPos(cursor.cast.pos) end
    end
end

-- Expose for profile import
EllesmereUI.SnapProfilePositions = SnapProfilePositions

-- Flattens every per-profile spec-profile table into one array. After seeding
-- (cdm_per_profile_spell_store_v1), CDM data lives at profiles[name].specProfiles,
-- not the flat legacy store -- global-scope bodies call this for LIVE data.
local function CollectSpecProfiles(sa)
    local out = {}
    if type(sa) ~= "table" then return out end
    local profiles = sa.profiles
    if type(profiles) == "table" then
        for _, bucket in pairs(profiles) do
            local sp = type(bucket) == "table" and bucket.specProfiles
            if type(sp) == "table" then
                for _, specProfData in pairs(sp) do
                    if type(specProfData) == "table" then
                        out[#out + 1] = specProfData
                    end
                end
            end
        end
    end
    return out
end

--------------------------------------------------------------------------------
--  Registered migrations -- one-time transforms gated by the runner's per-scope
--  flag; bodies must be idempotent. Legacy flag checks bridge old inline
--  migrations and can be dropped once all users have passed through.
--------------------------------------------------------------------------------

-- Registered FIRST (precedes all specProfile migrations). Forks the legacy account-wide
-- CDM store (spellAssignments.specProfiles, shared per spec) into per-profile stores
-- (profiles[name].specProfiles), DeepCopied into every profile so copies own
-- independent CDM data (else deleting a bar in one mutates the shared bucket and wipes
-- the origin). DeepCopy keeps _migrations flags, so specProfile migrations already run
-- don't re-run. Legacy flat table stays as a dormant, unread backup -- distinct from
-- EllesmereUIDB.specProfiles (the spec-to-profile auto-switch map).
--
-- Below: Spec Overrides fresh start wipes groups/value entries/unlock overrides
-- (backend moved to whole-layout LAYERS). RB Advanced output lives there, so an
-- already-migrated profile is RE-ARMED first (restored from
-- rb.advancedSpecsBackup, flag cleared) so RB init rebuilds cards into the clean
-- store same login. Re-running MergeThresholds converges: first-run inserts are
-- spec-only and get stripped before identical re-insertion.
do
    local function RearmRBAdvancedMigration(prof)
        local rb = prof and prof.addons and prof.addons.EllesmereUIResourceBars
        if type(rb) ~= "table" or not rb._rbAdvMigrated then return end
        local backup = rb.advancedSpecsBackup
        if type(backup) == "table" then
            rb.advancedSpecs = backup.advancedSpecs
            if type(backup.disabledSpecs) == "table" then
                for secKey, ds in pairs(backup.disabledSpecs) do
                    if type(rb[secKey]) == "table" then
                        rb[secKey].disabledSpecs = ds
                    end
                end
            end
            rb.advancedSpecsBackup = nil
        end
        rb._rbAdvMigrated = nil
    end

    EllesmereUI.RegisterMigration({
        id          = "spec_overrides_fresh_start_v1",
        scope       = "profile",
        description = "Wipe all spec override data (groups, value entries, unlock overrides) for the layer-model fresh start.",
        body        = function(ctx)
            local prof = ctx.profile
            if not prof then return end
            RearmRBAdvancedMigration(prof)
            prof.specOverrideGroups = nil
            prof.specOverrides = nil
            prof.specUnlockOverrides = nil
        end,
    })

    -- Recovery for profiles wiped WITHOUT the re-arm above: cards are gone but the
    -- source sits in rb.advancedSpecsBackup, so re-arm once and RB's init
    -- re-creates them. Guard: only re-arm when the store holds no RB-module
    -- entries, since cards created AFTER the wipe (early runner precedes RB
    -- init) would otherwise get duplicates.
    EllesmereUI.RegisterMigration({
        id          = "rb_adv_remigrate_after_wipe_v1",
        scope       = "profile",
        description = "Re-run the RB Advanced migration for profiles whose migrated spec override cards were wiped by the fresh start.",
        body        = function(ctx)
            local prof = ctx.profile
            if not prof then return end
            if type(prof.specOverrides) == "table" then
                for _, e in ipairs(prof.specOverrides) do
                    if type(e) == "table" and e.module == "EllesmereUIResourceBars" then
                        return
                    end
                end
            end
            RearmRBAdvancedMigration(prof)
        end,
    })
end

-- Captures made before numeric-segment path walkers existed banked NIL sentinels
-- (reads missed numeric bars[i] keys); applying via the FIXED walkers would null
-- live CDM settings on the next spec swap. Drop every CDM-bars capture from both stores.
EllesmereUI.RegisterMigration({
    id          = "cdm_bars_capture_reset_v1",
    scope       = "profile",
    description = "Drop corrupt CDM bar captures recorded by the pre-numeric-walker override builds.",
    body        = function(ctx)
        local prof = ctx.profile
        if not prof then return end
        local PREFIX = "EllesmereUICooldownManager\31cdmBars\30bars\30"
        local function sweep(store)
            if type(store) ~= "table" then return end
            for i = #store, 1, -1 do
                local e = store[i]
                local def = type(e) == "table" and e.values and e.values.default
                if type(def) == "table" then
                    for fkey in pairs(def) do
                        if type(fkey) == "string" and fkey:sub(1, #PREFIX) == PREFIX then
                            table.remove(store, i)
                            break
                        end
                    end
                end
            end
        end
        sweep(prof.specOverrides)
        sweep(prof.condOverrides)
    end,
})

-- The Skyriding HUD sub-DB registers its own folder (EllesmereUIDragonRiding),
-- dodging the BlizzardSkin capture blacklist, so a width-match write could be
-- auto-captured into an unrelated entry; applying it hits a folder with no
-- targeted refresher, so the unmapped-folder fallback escalates every apply
-- into a full RefreshAllAddons (minutes of refresh under spec-change traffic).
-- Folder is now blacklisted; strip its keys from both stores (empty default map = drop whole).
EllesmereUI.RegisterMigration({
    id          = "specov_strip_dragonriding_fkeys_v1",
    scope       = "profile",
    description = "Strip stowaway Dragon Riding fkeys from spec/conditional override stores (unmapped-folder RefreshAllAddons storm).",
    body        = function(ctx)
        local prof = ctx.profile
        if not prof then return end
        local PREFIX = "EllesmereUIDragonRiding\31"
        local function strip(store)
            if type(store) ~= "table" then return end
            for i = #store, 1, -1 do
                local e = store[i]
                local vals = type(e) == "table" and e.values
                if type(vals) == "table" then
                    for _, m in pairs(vals) do
                        if type(m) == "table" then
                            for fkey in pairs(m) do
                                if type(fkey) == "string" and fkey:sub(1, #PREFIX) == PREFIX then
                                    m[fkey] = nil
                                end
                            end
                        end
                    end
                    if type(vals.default) ~= "table" or next(vals.default) == nil then
                        table.remove(store, i)
                    end
                end
            end
        end
        strip(prof.specOverrides)
        strip(prof.condOverrides)
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_per_profile_spell_store_v1",
    scope       = "global",
    description = "Fork the shared per-spec CDM spell store into every profile so profile copies own independent CDM data.",
    body        = function(ctx)
        local db = ctx.db
        local sa = db and db.spellAssignments
        if not sa then return end               -- fresh install: nothing stored yet
        if sa._perProfileSeeded then return end -- already converted
        local legacy = sa.specProfiles          -- old account-wide per-spec store
        if not sa.profiles then sa.profiles = {} end
        local DeepCopy = EllesmereUI._DeepCopy or (EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy)
        local function seed(name)
            if not name then return end
            if sa.profiles[name] then return end -- idempotent: never clobber an existing bucket
            local sp = {}
            if legacy and DeepCopy then sp = DeepCopy(legacy) end
            sa.profiles[name] = { specProfiles = sp }
        end
        if db.profiles then
            for name, pd in pairs(db.profiles) do
                if type(pd) == "table" then seed(name) end
            end
        end
        -- Ensure the active/Default profile has a bucket even when db.profiles
        -- lacks it (very early / minimal-state installs).
        seed(db.activeProfile or "Default")
        sa._perProfileSeeded = true
    end,
})

-- Consolidates auto-seeded per-profile CDM buckets into spell LAYOUTS: collapses
-- identical duplicates into one, keeps distinct setups as their own layouts,
-- backs up originals (seeding copied one CDM setup into every profile, else
-- users would see a redundant layout each). Only auto-seeded buckets (no
-- `meta`) are touched; user-created/imported layouts are left alone.
EllesmereUI.RegisterMigration({
    id          = "cdm_consolidate_profile_layouts_v1",
    scope       = "global",
    description = "Collapse identical auto-seeded per-profile CDM buckets into single spell layouts; keep distinct ones; dormant backup at spellAssignments._preConsolidateBackup.",
    body        = function(ctx)
        local db = ctx.db
        local sa = db and db.spellAssignments
        if not sa or type(sa.profiles) ~= "table" then return end
        local DeepCopy = EllesmereUI._DeepCopy or (EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy)

        -- Deep value-equality IGNORING "_"-prefixed bookkeeping keys (e.g.
        -- _migrations), so copies differing only in flags count as identical.
        local function ContentEqual(a, b)
            if type(a) ~= type(b) then return false end
            if type(a) ~= "table" then return a == b end
            for k, v in pairs(a) do
                if not (type(k) == "string" and k:sub(1, 1) == "_") then
                    if not ContentEqual(v, b[k]) then return false end
                end
            end
            for k in pairs(b) do
                if not (type(k) == "string" and k:sub(1, 1) == "_") then
                    if a[k] == nil then return false end
                end
            end
            return true
        end

        -- Auto-seeded buckets have no `meta`; only they are consolidation candidates.
        local seeded = {}
        for name, bucket in pairs(sa.profiles) do
            if type(bucket) == "table" and not bucket.meta then
                seeded[#seeded + 1] = name
            end
        end
        if #seeded <= 1 then return end  -- nothing to collapse

        -- One-time dormant backup of every bucket (safety net; recoverable).
        if DeepCopy and not sa._preConsolidateBackup then
            sa._preConsolidateBackup = DeepCopy(sa.profiles)
        end

        -- Active profile first so its name is the kept representative for the live
        -- setup; the rest alphabetically for determinism.
        local activeName = db.activeProfile or "Default"
        table.sort(seeded)
        local ordered = {}
        if sa.profiles[activeName] and not sa.profiles[activeName].meta then
            ordered[#ordered + 1] = activeName
        end
        for _, n in ipairs(seeded) do
            if n ~= activeName then ordered[#ordered + 1] = n end
        end

        local kept = {}
        local repOf = {}   -- every processed seeded name -> its surviving layout
        for _, name in ipairs(ordered) do
            local bucket = sa.profiles[name]
            local rep
            for _, kn in ipairs(kept) do
                if ContentEqual(sa.profiles[kn].specProfiles or {}, bucket.specProfiles or {}) then
                    rep = kn; break
                end
            end
            if rep then
                sa.profiles[name] = nil   -- identical duplicate: drop it
                repOf[name] = rep
            else
                kept[#kept + 1] = name
                repOf[name] = name
            end
        end

        -- Active layout is remembered PER EUI PROFILE: point each profile at the
        -- surviving layout holding its own pre-consolidation CDM, so a profile
        -- switch loads that setup. Never clobber a user-set pointer.
        sa.activeLayoutByProfile = sa.activeLayoutByProfile or {}
        if db.profiles then
            for pname in pairs(db.profiles) do
                if not sa.activeLayoutByProfile[pname] and repOf[pname] then
                    sa.activeLayoutByProfile[pname] = repOf[pname]
                end
            end
        end
        local activeRep = repOf[activeName] or kept[1] or activeName
        if not sa.activeLayoutByProfile[activeName] then
            sa.activeLayoutByProfile[activeName] = activeRep
        end
        -- Global last-active = default for any profile without a pointer yet.
        if not sa.activeLayout or not sa.profiles[sa.activeLayout] then
            sa.activeLayout = activeRep
        end
    end,
})

-- Detaches CDM spell layouts from profiles: the implicit per-profile active-layout
-- map (activeLayoutByProfile) becomes OPT-IN bindings (profileBindings) plus one
-- account-wide active layout. Behavior-identical (profiles stay bound to the
-- layout they used; user detaches by removing bindings). Runs AFTER
-- cdm_consolidate_profile_layouts_v1, inheriting deduped layouts+pointers.
EllesmereUI.RegisterMigration({
    id          = "cdm_detach_spell_layouts_v1",
    scope       = "global",
    description = "Convert per-profile active CDM spell layouts (activeLayoutByProfile) into opt-in profile bindings + a single account-wide active layout. Zero behavior change.",
    body = function(ctx)
        local db = ctx.db
        local sa = db and db.spellAssignments
        if type(sa) ~= "table" then return end
        local byProfile = sa.activeLayoutByProfile
        sa.profileBindings = sa.profileBindings or {}
        if type(byProfile) == "table" then
            for prof, layout in pairs(byProfile) do
                if type(prof) == "string" and type(layout) == "string"
                   and type(sa.profiles) == "table" and type(sa.profiles[layout]) == "table" then
                    -- Don't clobber a binding the user may already have set.
                    if sa.profileBindings[prof] == nil then
                        sa.profileBindings[prof] = layout
                    end
                end
            end
        end
        -- Account-wide active = current profile's layout, so the live CDM is
        -- byte-for-byte unchanged here. Fall back to the old global pointer,
        -- then any valid layout.
        local cur = db.activeProfile or "Default"
        local active = sa.profileBindings[cur]
        if type(active) ~= "string" or not (sa.profiles and sa.profiles[active]) then
            if type(sa.activeLayout) == "string" and sa.profiles and sa.profiles[sa.activeLayout] then
                active = sa.activeLayout
            else
                active = nil
                if type(sa.profiles) == "table" then
                    for n, v in pairs(sa.profiles) do if type(v) == "table" then active = n; break end end
                end
            end
        end
        sa.activeLayout = active
        -- Retire the old per-profile resolution table (back up first, then clear).
        if byProfile then
            sa._preDetachBackup = byProfile
            sa.activeLayoutByProfile = nil
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "quest_tracker_blizzard_skin_rebuild_v1",
    scope       = "global",
    description = "Archive obsolete custom-tracker keys (width/height/alignment/bg/font/color/zone/world/prey/topLine) into _legacy so they stop polluting questTracker defaults after the rebuild to a skin+QoL layer.",
    body = function()
        local sv = _G.EllesmereUIQuestTrackerDB
        if type(sv) ~= "table" then return end
        local profiles = sv.profiles
        if type(profiles) ~= "table" then return end

        local OBSOLETE = {
            "width", "height", "alignment",
            "bgR", "bgG", "bgB", "bgAlpha",
            "showTopLine",
            "showZoneQuests", "showWorldQuests", "showPreyQuests",
            "showQuestItems", "questItemSize",
            "zoneCollapsed", "worldCollapsed", "preyCollapsed",
            "delveCollapsed", "questsCollapsed", "achievementsCollapsed",
            "titleFontSize", "objFontSize", "completedFontSize",
            "secFontSize", "focusedFontSize",
            "titleColor", "objColor", "completedColor", "secColor", "focusedColor",
            "secColorUseAccent",
            "focusBgOpacity",
            "hideBlizzardTracker",
        }

        for _, prof in pairs(profiles) do
            if type(prof) == "table" and type(prof.questTracker) == "table" then
                local qt = prof.questTracker
                local legacy = qt._legacy or {}
                local moved = false
                for _, k in ipairs(OBSOLETE) do
                    if qt[k] ~= nil then
                        legacy[k] = qt[k]
                        qt[k] = nil
                        moved = true
                    end
                end
                if moved then qt._legacy = legacy end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "friend_notes_wipe_v1",
    scope       = "global",
    description = "Wipe legacy bnetAccountID-keyed friendAssignments and friendNotes (sessions 15-17 rebuild).",
    body = function(ctx)
        -- DESTRUCTIVE (wipes global.friendAssignments + .friendNotes): the
        -- _friendNotesMigrated bridge is critical, a re-run destroys data since.
        if EllesmereUIDB and EllesmereUIDB.global
           and EllesmereUIDB.global._friendNotesMigrated then return end

        local g = ctx.db.global
        if not g then return end

        -- One-time popup flag only if the user actually had group assignments
        -- pre-wipe, so users who never used the feature see no "reset" popup.
        local hadAssignments = false
        if g.friendAssignments then
            for _ in pairs(g.friendAssignments) do
                hadAssignments = true
                break
            end
        end
        if hadAssignments then
            g._friendGroupReassignPopup = true
        end

        g.friendAssignments = {}
        g.friendNotes = {}
    end,
})

-- Pixel-perfect snapping splits global (unlock anchors, spec profiles) from
-- per-profile (positions+sizes). Per-profile half runs on every profile incl.
-- future imports; global half keeps its original flag so existing users skip it.
EllesmereUI.RegisterMigration({
    id          = "pixel_perfect_comprehensive_v11",
    scope       = "global",
    description = "Snap global unlock anchors and spec-profile TBB positions/sizes to the physical pixel grid.",
    body = function(ctx)
        local snapPos, snapPosMap, snapAnchors, snapVal = MakeSnappers()
        local function roundFields(tbl, keys)
            if not tbl then return end
            for _, key in ipairs(keys) do
                if type(tbl[key]) == "number" then
                    tbl[key] = snapVal(tbl[key])
                end
            end
        end

        snapAnchors(ctx.db.unlockAnchors)

        -- Spec profiles (per-profile store): TBB positions + bar sizes
        for _, specData in ipairs(CollectSpecProfiles(ctx.db.spellAssignments)) do
            local tbbPos = specData.tbbPositions
            if tbbPos then
                for _, pos in pairs(tbbPos) do
                    if type(pos) == "table" then snapPos(pos) end
                end
            end
            local tbb = specData.trackedBuffBars
            local tbbBars = tbb and tbb.bars
            if tbbBars then
                for _, bar in ipairs(tbbBars) do
                    if type(bar) == "table" then
                        roundFields(bar, { "width", "height" })
                    end
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "pixel_perfect_profile_v1",
    scope       = "profile",
    description = "Snap all per-profile positions and sizes to the physical pixel grid. Runs on each profile individually so imported profiles are covered.",
    body = function(ctx)
        local snapPos, snapPosMap, _, snapVal = MakeSnappers()
        local function roundFields(tbl, keys)
            if not tbl then return end
            for _, key in ipairs(keys) do
                if type(tbl[key]) == "number" then
                    tbl[key] = snapVal(tbl[key])
                end
            end
        end
        local function snapSection(section, sizeKeys)
            if not section then return end
            roundFields(section, sizeKeys)
            snapPos(section.unlockPos)
        end

        local addons = ctx.profile.addons
        if type(addons) ~= "table" then return end

        local eab = addons.EllesmereUIActionBars
        if eab then
            snapPosMap(eab.barPositions)
            if eab.bars then
                for _, bs in pairs(eab.bars) do
                    if type(bs) == "table" then
                        roundFields(bs, { "buttonWidth", "buttonHeight", "width", "height" })
                    end
                end
            end
        end

        local erb = addons.EllesmereUIResourceBars
        if erb then
            local erbSizeKeys = { "width", "height", "pipWidth", "pipHeight" }
            snapSection(erb.primary, erbSizeKeys)
            snapSection(erb.secondary, erbSizeKeys)
            snapSection(erb.health, erbSizeKeys)
            snapSection(erb.castBar or erb.castbar, erbSizeKeys)
        end

        local uf = addons.EllesmereUIUnitFrames
        if uf then
            snapPosMap(uf.unlockPositions or uf.positions)
            local ufSizeKeys = { "frameWidth", "healthHeight", "powerHeight",
                "castbarWidth", "castbarHeight", "playerCastbarWidth", "playerCastbarHeight",
                "bottomTextBarHeight" }
            for _, unitKey in ipairs({ "player", "target", "focus", "boss" }) do
                if uf[unitKey] then
                    roundFields(uf[unitKey], ufSizeKeys)
                end
            end
        end

        local cdm = addons.EllesmereUICooldownManager
        if cdm then
            snapPosMap(cdm.cdmBarPositions)
            if cdm.cdmBars and cdm.cdmBars.bars then
                for _, bd in ipairs(cdm.cdmBars.bars) do
                    roundFields(bd, { "iconSize", "spacing", "width", "height" })
                end
            end
        end

        local dm = addons.EllesmereUIDamageMeters
        if dm then
            snapPos(dm.unlockPos)
            roundFields(dm, { "dmWidth", "dmHeight" })
        end

        local chat = addons.EllesmereUIChat
        if chat then
            snapPos(chat.unlockPos)
            roundFields(chat, { "chatWidth", "chatHeight" })
        end

        local abr = addons.EllesmereUIAuraBuffReminders
        if abr and abr.display then
            snapPos(abr.display.unlockPos)
            roundFields(abr.display, { "iconSize", "iconSpacing" })
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "rf_targeted_spells_bool_to_mode_v1",
    scope       = "profile",
    description = "Convert RaidFrames PARTY Targeted Spells tsEnabled boolean to tsMode (false->never, true->whenHealing; nil leaves the default). Raid is NOT migrated -- it hard-defaults to never.",
    body = function(ctx)
        local rf = ctx.profile.addons and ctx.profile.addons.EllesmereUIRaidFrames
        if type(rf) ~= "table" then return end
        -- Self-gating on the new key: idempotent, never clobbers a user choice.
        if rf.tsMode == nil then
            if rf.tsEnabled == false then rf.tsMode = "never"
            elseif rf.tsEnabled == true then rf.tsMode = "whenHealing" end
            -- tsEnabled == nil: leave unset so DeepMergeDefaults applies the default.
        end
        -- Raid intentionally NOT migrated: tsRaidEnabled ignored, tsRaidMode left
        -- unset so DeepMergeDefaults applies the "never" default.
    end,
})

EllesmereUI.RegisterMigration({
    id          = "nameplates_miniboss_boss_color_split_v1",
    scope       = "profile",
    description = "Split nameplate mini-boss/boss colors: seed the new 'boss' color from the user's existing 'miniboss' color so bosses keep their current color until changed.",
    body = function(ctx)
        -- Self-gating on boss == nil: idempotent, never clobbers a user choice.
        -- Copies only a customized miniboss; unset leaves both to default via
        -- DeepMergeDefaults. Import forward-copies in ApplyProfileData.
        local np = ctx.profile.addons and ctx.profile.addons.EllesmereUINameplates
        if type(np) ~= "table" then return end
        if np.boss == nil and type(np.miniboss) == "table" then
            np.boss = { r = np.miniboss.r, g = np.miniboss.g, b = np.miniboss.b }
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_power_border_size_zero_v1",
    scope       = "profile",
    description = "Zero out Unit Frames per-unit powerBorderSize. The detached power bar border size only became functional this build; older non-zero values were set while the control did nothing, so clear them so each UI stays visually identical. Users can re-enable a border afterward.",
    body = function(ctx)
        -- Self-gating: powerBorderSize of 0 (or absent) is skipped, so this runs
        -- once per profile and never touches a border set after the flag stamps.
        -- Scoped STRICTLY to EllesmereUIUnitFrames -- RaidFrames' own unrelated
        -- powerBorderSize (border already worked) must NOT be zeroed here.
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if type(uf) ~= "table" then return end
        local UNIT_KEYS = { "player", "target", "focus", "targettarget", "focustarget", "pet", "boss" }
        for _, unitKey in ipairs(UNIT_KEYS) do
            local u = uf[unitKey]
            if type(u) == "table" and type(u.powerBorderSize) == "number" and u.powerBorderSize ~= 0 then
                u.powerBorderSize = 0
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_pandemic_glow_color_table",
    scope       = "profile",
    description = "Migrate CDM bar flat pandemicR/G/B keys into a pandemicGlowColor table, plus default pandemicGlowStyle.",
    body = function(ctx)
        -- No legacy flag to bridge. Idempotent by predicate: fires only when the
        -- legacy flat keys exist AND pandemicGlowColor is missing.
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars
        local bars = cdmBars and cdmBars.bars
        if type(bars) ~= "table" then return end

        for _, barData in ipairs(bars) do
            if type(barData) == "table"
               and barData.pandemicR
               and not barData.pandemicGlowColor then
                barData.pandemicGlowColor = {
                    r = barData.pandemicR or 1,
                    g = barData.pandemicG or 1,
                    b = barData.pandemicB or 0,
                }
                barData.pandemicGlowStyle = barData.pandemicGlowStyle or 1
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_repair_bar_keys_v1",
    scope       = "profile",
    description = "Repair CDM bars that lost their `key` field via Lite DB delta-strip. Assigns missing core keys (cooldowns, utility, buffs) in order.",
    body = function(ctx)
        -- Self-gating via `if not bd.key` -- no-op once every bar has a key. The
        -- round-trip (StripDefaults -> save -> load -> DeepMergeDefaults) restores
        -- identity fields in every normal path (profile switch, import); this pass
        -- is purely one-time recovery for already-broken data.
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars
        local bars = cdmBars and cdmBars.bars
        if type(bars) ~= "table" then return end

        local CORE_KEYS = { "cooldowns", "utility", "buffs" }
        local CORE_NAMES = { cooldowns = "Cooldowns", utility = "Utility", buffs = "Buffs" }

        local present = {}
        for _, bd in ipairs(bars) do
            if bd.key then present[bd.key] = true end
        end
        local missing = {}
        for _, ck in ipairs(CORE_KEYS) do
            if not present[ck] then missing[#missing + 1] = ck end
        end
        if #missing == 0 then return end

        local mi = 1
        for _, bd in ipairs(bars) do
            if not bd.key and mi <= #missing then
                bd.key = missing[mi]
                bd.name = bd.name or CORE_NAMES[missing[mi]]
                if bd.enabled == nil then bd.enabled = true end
                mi = mi + 1
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_remove_misc_bars",
    scope       = "profile",
    description = "Remove obsolete CDM bars with barType=='misc' and clear anchorTo references that pointed at them.",
    body = function(ctx)
        -- Self-gating via the barType check: a no-op once misc bars are gone.
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars
        local bars = cdmBars and cdmBars.bars
        if type(bars) ~= "table" then return end

        -- Pass 1: remove misc bars (reverse iteration keeps indices valid).
        local miscKeys = {}
        for i = #bars, 1, -1 do
            if bars[i].barType == "misc" then
                miscKeys[bars[i].key] = true
                table.remove(bars, i)
            end
        end

        -- Pass 2: clear anchorTo on bars that referenced a removed misc bar.
        if next(miscKeys) then
            for _, bd in ipairs(bars) do
                if bd.anchorTo and miscKeys[bd.anchorTo] then
                    bd.anchorTo = "none"
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_active_state_anim_none_to_hideactive",
    scope       = "profile",
    description = "Rename CDM bar activeStateAnim value 'none' (No Animation) to 'hideActive' (Hide Active State).",
    body = function(ctx)
        -- Self-gating: no-op once no bar holds 'none'. MUST register before
        -- cdm_active_state_per_bar_to_per_icon, which depends on the post-rename
        -- 'hideActive' value.
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars
        local bars = cdmBars and cdmBars.bars
        if type(bars) ~= "table" then return end

        for _, bd in ipairs(bars) do
            if bd.activeStateAnim == "none" then
                bd.activeStateAnim = "hideActive"
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_mouseover_visibility_to_always",
    scope       = "profile",
    description = "Rewrite CDM bar barVisibility 'mouseover' to 'always' (mouseover mode was removed).",
    body = function(ctx)
        -- Self-gating: a no-op once no bar carries 'mouseover'.
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars
        local bars = cdmBars and cdmBars.bars
        if type(bars) ~= "table" then return end

        for _, bd in ipairs(bars) do
            if bd.barVisibility == "mouseover" then
                bd.barVisibility = "always"
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_strip_tbb_linked_frames",
    scope       = "specProfile",
    description = "Strip stale _linkedFrame/_linkedCdID/_linkedGen fields from Tracked Buff Bar configs (legacy bloat from removed frame-tree serialization).",
    body = function(ctx)
        -- Idempotent: nil to nil. Pure legacy cleanup -- frame-tree serialization
        -- into TBB configs is gone, so no live code writes these fields.
        local tbb = ctx.specProfile.trackedBuffBars
        local tbbBars = tbb and tbb.bars
        if type(tbbBars) ~= "table" then return end

        for _, barCfg in ipairs(tbbBars) do
            barCfg._linkedFrame = nil
            barCfg._linkedCdID = nil
            barCfg._linkedGen = nil
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_removed_spells_to_ghost_cd_bar",
    scope       = "specProfile",
    description = "Move per-bar removedSpells (legacy filter mechanic) into the ghost CD bar's assignedSpells. The ghost bar replaced the per-bar removedSpells filter.",
    body = function(ctx)
        -- Idempotent: removedSpells wiped after run. Skips entirely when no bar has
        -- removedSpells, so cold specs get no empty ghost bar entry -- the runtime
        -- getter creates it on first real write.
        local barSpells = ctx.specProfile.barSpells
        if type(barSpells) ~= "table" then return end

        local GHOST_CD   = "__ghost_cd"
        local GHOST_BUFF = "__ghost_buffs"

        -- First pass: is there anything to migrate?
        local hasWork = false
        for barKey, bs in pairs(barSpells) do
            if barKey ~= GHOST_CD and barKey ~= GHOST_BUFF
               and type(bs) == "table"
               and bs.removedSpells and next(bs.removedSpells) then
                hasWork = true
                break
            end
        end
        if not hasWork then return end

        local ghostBS = barSpells[GHOST_CD]
        if not ghostBS then
            ghostBS = {}
            barSpells[GHOST_CD] = ghostBS
        end
        if not ghostBS.assignedSpells then ghostBS.assignedSpells = {} end

        local existing = {}   -- dedupe against spells already on the ghost bar
        for _, sid in ipairs(ghostBS.assignedSpells) do existing[sid] = true end

        -- Second pass: migrate and wipe.
        for barKey, bs in pairs(barSpells) do
            if barKey ~= GHOST_CD and barKey ~= GHOST_BUFF
               and type(bs) == "table"
               and bs.removedSpells and next(bs.removedSpells) then
                for sid in pairs(bs.removedSpells) do
                    if not existing[sid] then
                        existing[sid] = true
                        ghostBS.assignedSpells[#ghostBS.assignedSpells + 1] = sid
                    end
                end
                wipe(bs.removedSpells)
            end
        end
    end,
})

-- Inline copy of every race's racial spell IDs (mirrors RACE_RACIALS in the CDM
-- addon). Ghost CD bar cleanup needs this without depending on the CDM child
-- addon (loads after this runner) or per-character _myRacialsSet. New race =
-- update both.
local CDM_ALL_RACIAL_SPELL_IDS = {
    [7744]    = true, [20549]   = true,
    [20572]   = true, [33697]   = true, [33702]   = true,
    [202719]  = true, [50613]   = true, [25046]   = true, [69179]   = true,
    [80483]   = true, [155145]  = true, [129597]  = true, [232633]  = true, [28730]   = true,
    [20594]   = true, [26297]   = true,
    [28880]   = true, [59543]   = true, [59545]   = true, [121093]  = true,
    [59544]   = true, [370626]  = true, [59547]   = true, [59548]   = true, [59542]   = true, [416250]  = true,
    [58984]   = true, [59752]   = true,
    [265221]  = true, [20589]   = true, [69041]   = true, [68992]   = true, [69070]   = true,
    [107079]  = true, [274738]  = true, [255647]  = true, [256948]  = true, [287712]  = true,
    [291944]  = true, [312411]  = true, [312924]  = true,
    [357214]  = true, [368970]  = true,
    [436344]  = true, [1287685] = true,
}

EllesmereUI.RegisterMigration({
    id          = "cdm_ghost_cd_bar_cleanup_v3",
    scope       = "specProfile",
    description = "Strip junk entries from the ghost CD bar: negative IDs (presets/trinkets), racials, customs (best-effort), and duplicates of spells already on a real bar.",
    body = function(ctx)
        -- Idempotent: junk entries gone after first run. Customs detection is
        -- best-effort -- customs predating bs.customSpellIDs stamping, or tracked
        -- via the now-wiped legacy bs.customSpells, are undetectable and stay on
        -- the hidden ghost bar (cosmetic-only impact).
        local barSpells = ctx.specProfile.barSpells
        if type(barSpells) ~= "table" then return end

        local GHOST_CD   = "__ghost_cd"
        local GHOST_BUFF = "__ghost_buffs"

        local ghostBS = barSpells[GHOST_CD]
        if not (ghostBS and ghostBS.assignedSpells) then return end

        -- Spells currently on real bars + currently stamped as custom.
        local realBarSpells = {}
        local customSet = {}
        for bk, bs in pairs(barSpells) do
            if bk ~= GHOST_CD and bk ~= GHOST_BUFF and type(bs) == "table" then
                if bs.assignedSpells then
                    for _, sid in ipairs(bs.assignedSpells) do
                        if sid and sid > 0 then realBarSpells[sid] = true end
                    end
                end
                if bs.customSpellIDs then
                    for sid in pairs(bs.customSpellIDs) do
                        customSet[sid] = true
                    end
                end
            end
        end

        for i = #ghostBS.assignedSpells, 1, -1 do
            local sid = ghostBS.assignedSpells[i]
            if sid and (
                sid <= 0
                or customSet[sid]
                or CDM_ALL_RACIAL_SPELL_IDS[sid]
                or realBarSpells[sid]
            ) then
                table.remove(ghostBS.assignedSpells, i)
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_ghost_strip_racials_v1",
    scope       = "specProfile",
    description = "Remove racial spells from ghost CD bar (racials should never be ghosted)",
    body = function(ctx)
        local barSpells = ctx.specProfile.barSpells
        if type(barSpells) ~= "table" then return end
        local ghostBS = barSpells["__ghost_cd"]
        if not (ghostBS and ghostBS.assignedSpells) then return end
        for i = #ghostBS.assignedSpells, 1, -1 do
            local sid = ghostBS.assignedSpells[i]
            if sid and CDM_ALL_RACIAL_SPELL_IDS[sid] then
                table.remove(ghostBS.assignedSpells, i)
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_strip_legacy_spell_keys",
    scope       = "specProfile",
    description = "Strip legacy trackedSpells/customSpells keys from CDM bar data. The current shape is bs.assignedSpells; legacy keys are no longer written by any code path.",
    body = function(ctx)
        -- Idempotent (nil to nil). Cold profiles with legacy data LOSE those entries
        -- rather than being auto-ported -- schema has drifted too far for porting to
        -- produce valid entries. Bar comes up with assignedSpells == nil, which
        -- new-spec auto-population fills with defaults.
        local barSpells = ctx.specProfile.barSpells
        if type(barSpells) ~= "table" then return end

        for _, bs in pairs(barSpells) do
            if type(bs) == "table" then
                bs.trackedSpells = nil
                bs.customSpells  = nil
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_consolidate_buff_bars",
    scope       = "global",
    description = "Remove all extra (custom) buff bars across every parent profile, nil stale assignedSpells on the main buffs bar across every spec profile, and prune orphaned spell data for the deleted bars. Replaces the old _buffBarMigrationV2Done and _buffsBarCleanupV2 inline migrations.",
    body = function(ctx)
        -- Idempotent: no-op once extra buff bars are gone and main-buffs
        -- assignedSpells is nil. Main "buffs" bar is Blizzard-owned/auto-populated
        -- from the CDM viewer, so it must never carry manual assignedSpells;
        -- extra/custom buff bars (custom_5_1234 etc.) are removed entirely --
        -- list entries AND spell data both go.
        local removedBuffBarKeys = {}

        -- 1. Walk every parent profile, drop extra buff bars from the
        -- bar list, and remember their keys for the spell-data prune.
        if ctx.db.profiles then
            for _, profData in pairs(ctx.db.profiles) do
                local cdm = profData.addons and profData.addons.EllesmereUICooldownManager
                local cdmBars = cdm and cdm.cdmBars
                local bars = cdmBars and cdmBars.bars
                if type(bars) == "table" then
                    local kept = {}
                    for _, bd in ipairs(bars) do
                        if bd.barType == "buffs" and bd.key ~= "buffs" then
                            removedBuffBarKeys[bd.key] = true
                        else
                            kept[#kept + 1] = bd
                        end
                    end
                    cdmBars.bars = kept
                end
            end
        end

        -- 2. Walk every spec profile: nil stale main-buffs assignedSpells and
        -- prune orphaned spell data for the deleted extra bars.
        for _, specProf in ipairs(CollectSpecProfiles(ctx.db.spellAssignments)) do
            local barSpells = specProf.barSpells
            if type(barSpells) == "table" then
                if barSpells["buffs"] then
                    barSpells["buffs"].assignedSpells = nil
                end
                for removedKey in pairs(removedBuffBarKeys) do
                    barSpells[removedKey] = nil
                end
            end
        end

        -- 3. Wipe the old manual flag bytes: the runner's flag replaces them.
        ctx.db._buffBarMigrationV2Done = nil
        ctx.db._buffsBarCleanupV2      = nil
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_wipe_legacy_glows_tbb_locations",
    scope       = "global",
    description = "Wipe legacy bar glows / TBB / tbbPositions storage locations. The data was moved to per-spec storage in v5.5.7. No live code writes to these locations anymore -- they are dead bytes that the previous inline migration was still trying to copy out.",
    body = function(ctx)
        -- Idempotent (nil=nil). Anything remaining belongs to cold profiles/specs;
        -- active users already ported to per-spec storage. Discriminator is
        -- LOCATION not content: top-level spellAssignments.barGlows and the parent
        -- profile's CDM block are legacy by definition -- live code writes only to
        -- spellAssignments.specProfiles[specKey].X.

        local sa = ctx.db.spellAssignments
        if sa then
            sa.barGlows = nil
        end

        if ctx.db.profiles then
            for _, profData in pairs(ctx.db.profiles) do
                local cdm = profData.addons and profData.addons.EllesmereUICooldownManager
                if cdm then
                    cdm.trackedBuffBars = nil
                    cdm.tbbPositions    = nil
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_strip_position_based_glow_keys",
    scope       = "specProfile",
    description = "Strip old position-based CDM bar glow assignment keys (101_*, 102_*) from barGlows.assignments. These were tied to bar index + button index and broke when CDM icons reordered during reanchor. The new format keys are cdm_<cooldownID>.",
    body = function(ctx)
        -- Idempotent: after the first run no 10[12]_ keys remain. Action bar keys
        -- (1_* through 8_*) and the new cdm_<id> format keys are left alone.
        local bg = ctx.specProfile.barGlows
        local assignments = bg and bg.assignments
        if type(assignments) ~= "table" then return end

        for key in pairs(assignments) do
            if type(key) == "string" and key:match("^10[12]_") then
                assignments[key] = nil
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_remove_discontinued_presets",
    scope       = "specProfile",
    description = "Remove preset versions of discontinued spells (Bloodlust + variants, Time Spiral, warlock pets) from CDM bars and TBB bars. These presets were removed from the picker because they can't be tracked via cooldown detection.",
    body = function(ctx)
        -- Idempotent: IDs/TBB bars gone after first run. customSpellDurations is the
        -- safety guard: a real class spell sharing an ID (e.g. Shaman Heroism 32182)
        -- never carries this stamp since it came from the regular picker, not the
        -- preset adder, so real spells are never collateral. presetVariants wipe is
        -- separate stale-field cleanup; nothing reads it.
        local removedPresets = { [2825] = true, [32182] = true, [80353] = true,
            [264667] = true, [390386] = true, [381301] = true, [444062] = true, [444257] = true, -- Bloodlust variants
            [104316] = true, [265187] = true, [264119] = true, [111898] = true, -- Warlock pets
        }
        local removedPopularKeys = { bloodlust = true, time_spiral = true,
            call_dreadstalkers = true, demonic_tyrant = true,
            summon_vilefiend = true, grimoire_felguard = true }

        local barSpells = ctx.specProfile.barSpells
        if type(barSpells) == "table" then
            for _, bs in pairs(barSpells) do
                if type(bs) == "table" then
                    if bs.assignedSpells and bs.customSpellDurations then
                        for i = #bs.assignedSpells, 1, -1 do
                            local sid = bs.assignedSpells[i]
                            if removedPresets[sid] and bs.customSpellDurations[sid] then
                                table.remove(bs.assignedSpells, i)
                                bs.customSpellDurations[sid] = nil
                            end
                        end
                    end
                    bs.presetVariants = nil
                end
            end
        end

        -- Clean removed presets from TBB. Other popular presets (potions etc.) are kept.
        local tbb = ctx.specProfile.trackedBuffBars
        if tbb and type(tbb.bars) == "table" then
            for i = #tbb.bars, 1, -1 do
                local bar = tbb.bars[i]
                if bar.popularKey and removedPopularKeys[bar.popularKey] then
                    table.remove(tbb.bars, i)
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_strip_buff_bar_item_ids_v1",
    scope       = "specProfile",
    description = "Remove item-ID (negative -itemID) entries from CDM buff bars. Buff bars track auras only (positive spell IDs); items can no longer be placed on them. CD/utility bars (which legitimately hold trinkets/potions) are left untouched.",
    body = function(ctx)
        -- Idempotent: only NEGATIVE ids are removed, so a re-run finds none.
        local sp = ctx.specProfile
        local barSpells = sp and sp.barSpells
        if type(barSpells) ~= "table" then return end

        -- Resolves BUFF bar keys from this profile's bar config (barType); "buffs"
        -- is always seeded even if config is absent. Only buff bars are stripped --
        -- cooldown/utility bars keep legitimate trinket/potion markers.
        local buffKeys = { buffs = true }
        local prof = EllesmereUIDB.profiles and EllesmereUIDB.profiles[ctx.profileName]
        local cdm = prof and prof.addons and prof.addons.EllesmereUICooldownManager
        local bars = cdm and cdm.cdmBars and cdm.cdmBars.bars
        if type(bars) == "table" then
            for _, b in ipairs(bars) do
                if type(b) == "table" and b.barType == "buffs" and type(b.key) == "string" then
                    buffKeys[b.key] = true
                end
            end
        end

        for barKey, bs in pairs(barSpells) do
            if buffKeys[barKey] and type(bs) == "table" and type(bs.assignedSpells) == "table" then
                local as = bs.assignedSpells
                for i = #as, 1, -1 do
                    local id = as[i]
                    -- Negative ids are item markers (-itemID / trinket slots);
                    -- positive ids are real buff spell IDs and are kept verbatim.
                    if type(id) == "number" and id < 0 then
                        table.remove(as, i)
                        -- Drop any per-id side data so nothing dangles.
                        if type(bs.spellSettings) == "table" then bs.spellSettings[id] = nil end
                        if type(bs.spellDurations) == "table" then bs.spellDurations[id] = nil end
                        if type(bs.customSpellDurations) == "table" then bs.customSpellDurations[id] = nil end
                    end
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_unanchor_buff_bars",
    scope       = "global",
    description = "Clear unlock anchors that target CDM buff/custom_buff bars or the AuraBuff Reminders frame. Dynamic bars (resize with auras) cause cascading position shifts when used as anchor targets.",
    body = function(ctx)
        -- Self-gating: predicate false once targeting anchors are cleared. Buff key
        -- set unions ALL profiles, so inactive-profile buff bars count too.
        local anchors = ctx.db.unlockAnchors
        if not anchors then return end

        local buffKeys = {}
        if ctx.db.profiles then
            for _, profData in pairs(ctx.db.profiles) do
                local cdm = profData.addons and profData.addons.EllesmereUICooldownManager
                local bars = cdm and cdm.cdmBars and cdm.cdmBars.bars
                if type(bars) == "table" then
                    for _, bd in ipairs(bars) do
                        if bd.barType == "buffs" or bd.key == "buffs" or bd.barType == "custom_buff" then
                            buffKeys["CDM_" .. bd.key] = true
                        end
                    end
                end
            end
        end
        -- AuraBuff Reminders is also dynamic regardless of profile.
        buffKeys["EABR_Reminders"] = true

        for childKey, info in pairs(anchors) do
            if info.target and buffKeys[info.target] then
                anchors[childKey] = nil
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_active_state_per_bar_to_per_icon",
    scope       = "profile",
    description = "Promote per-bar activeStateAnim='hideActive' to per-icon activeSwipeMode='none' across every spec profile, then reset the bar-level value to 'blizzard'.",
    body = function(ctx)
        -- Mixed scope: outer walk is per-profile (cdmBars.bars, gated by the
        -- runner's per-profile flag); inner per-spec-profile walk
        -- (barSpells/spellSettings) is done by the body itself, self-gating via
        -- bd.activeStateAnim="blizzard" after migrating. REQUIRES
        -- cdm_active_state_anim_none_to_hideactive first (renames legacy 'none' to
        -- 'hideActive', which this body matches).
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars
        local bars = cdmBars and cdmBars.bars
        if type(bars) ~= "table" then return end

        -- Spell store is per-profile (spellAssignments.profiles[name].specProfiles).
        -- Collect buckets directly, not via ns.GetSpecProfiles: CDM hasn't
        -- initialized at early phase, but seeding already ran so buckets exist.
        local specProfs = CollectSpecProfiles(EllesmereUIDB and EllesmereUIDB.spellAssignments)

        for _, bd in ipairs(bars) do
            if bd.activeStateAnim == "hideActive" and not bd.isGhostBar then
                for _, prof in ipairs(specProfs) do
                    local barSpells = prof and prof.barSpells
                    local bs = barSpells and barSpells[bd.key]
                    if bs and bs.assignedSpells then
                        if not bs.spellSettings then bs.spellSettings = {} end
                        for _, sid in ipairs(bs.assignedSpells) do
                            if sid and sid > 0 then
                                if not bs.spellSettings[sid] then bs.spellSettings[sid] = {} end
                                local ss = bs.spellSettings[sid]
                                -- Skip icons with an explicit per-icon active state already set.
                                if not ss.activeSwipeMode and not ss.activeSwipeR then
                                    ss.activeSwipeMode = "none"
                                end
                            end
                        end
                    end
                end
                -- Clear the per-bar setting so re-runs find nothing.
                bd.activeStateAnim = "blizzard"
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "cdm_buff_assignedspells_reseed_v1",
    scope       = "specProfile",
    description = "Clear buffs.assignedSpells so the unified model re-seeds from live icons (buff/CD unification).",
    body = function(ctx)
        -- Under the unified model EnsureAssignedSpells lazily seeds the buff bar
        -- from live icons, so stale stored data must be cleared to re-seed clean.
        local bs = ctx.specProfile.barSpells
        if not bs then return end
        local buffData = bs["buffs"]
        if buffData and buffData.assignedSpells then
            buffData.assignedSpells = nil
        end
    end,
})

--------------------------------------------------------------------------------
--  Bar Texture -> global setting
--  Bar Texture dropdown writes db.profile.healthBarTexture instead of per-unit
--  keys. Promote first non-"none" texture among player/target/focus (in order)
--  to the global key, then strip per-unit overrides so none shadows it.
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "v67_bar_texture_global",
    scope       = "profile",
    description = "Promote per-unit healthBarTexture to a single global profile key.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if type(uf) ~= "table" then return end

        local winner   -- first non-"none" override, in canonical order
        for _, unit in ipairs({ "player", "target", "focus" }) do
            local s = uf[unit]
            local v = type(s) == "table" and s.healthBarTexture
            if type(v) == "string" and v ~= "" and v ~= "none" then
                winner = v; break
            end
        end

        if winner and (uf.healthBarTexture == nil or uf.healthBarTexture == "none") then
            uf.healthBarTexture = winner
        end

        -- Strip per-unit overrides so the global value is the single source.
        for _, unit in ipairs({ "player", "target", "focus", "pet", "totPet", "boss" }) do
            local s = uf[unit]
            if type(s) == "table" then s.healthBarTexture = nil end
        end
    end,
})

--------------------------------------------------------------------------------
--  Quest Tracker: reset stale enabled=false inherited from Basics.
--  v66_basics_split_data copied the whole questTracker table across; old
--  "enabled" meant "disable the custom overlay" (Blizzard's tracker still
--  showed), but new QT's EvalVisibility reads it as "completely hide the
--  tracker" -- an inherited false hid it with no way back (not exposed).
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "qt_minimap_ensure_enabled_v2",
    scope       = "profile",
    description = "Ensure quest tracker / minimap have enabled=true and visibility=always when missing or false.",
    body = function(ctx)
        local addons = ctx.profile.addons
        if type(addons) ~= "table" then return end
        local qt = addons.EllesmereUIQuestTracker
            and addons.EllesmereUIQuestTracker.questTracker
        if type(qt) == "table" then
            if not qt.enabled then qt.enabled = true end
            if not qt.visibility then qt.visibility = "always" end
        end
        local mm = addons.EllesmereUIMinimap
            and addons.EllesmereUIMinimap.minimap
        if type(mm) == "table" then
            if not mm.enabled then mm.enabled = true end
            if not mm.visibility then mm.visibility = "always" end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "mt_bestruns_wipe_v1",
    scope       = "global",
    description = "Wipe obsolete Mythic+ bestRuns data (feature removed). Clears EllesmereUIDB.global.bestRuns and every profile's addons.EllesmereUIMythicTimer.bestRuns.",
    body = function(ctx)
        if ctx.db.global then ctx.db.global.bestRuns = nil end

        local profiles = ctx.db.profiles
        if type(profiles) == "table" then
            for _, profData in pairs(profiles) do
                local mt = profData and profData.addons and profData.addons.EllesmereUIMythicTimer
                if type(mt) == "table" then mt.bestRuns = nil end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "power_color_defaults_v5",
    scope       = "global",
    description = "Migrate users on old power color defaults (Mana/Rage/Focus/Energy) to new defaults",
    body = function(ctx)
        local cc = ctx.db.customColors
        if not cc or not cc.power then return end
        -- Old defaults that shipped before this migration
        local function near(a, b) return math.abs(a - b) < 0.01 end
        local function matchesOld(cur, old)
            return cur and near(cur.r, old.r) and near(cur.g, old.g) and near(cur.b, old.b)
        end
        local OLD = {
            MANA   = { { r = 0x33/255, g = 0x59/255, b = 0xD9/255 } },
            RAGE   = { { r = 1.000, g = 0.000, b = 0.000 } },
            FOCUS  = { { r = 1.000, g = 0.500, b = 0.250 }, { r = 0.770, g = 0.530, b = 0.240 } },
            ENERGY = { { r = 1.000, g = 1.000, b = 0.000 } },
            RUNIC_POWER = { { r = 0.000, g = 0.820, b = 1.000 } },
            LUNAR_POWER = { { r = 0.300, g = 0.520, b = 0.900 } },
            MAELSTROM   = { { r = 0.000, g = 0.500, b = 1.000 } },
        }
        for key, oldList in pairs(OLD) do
            local cur = cc.power[key]
            for _, old in ipairs(oldList) do
                if matchesOld(cur, old) then
                    cc.power[key] = nil
                    break
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "power_color_fury_to_classcolor_v1",
    scope       = "global",
    description = "Migrate Fury (DH) power color from old purple default to DH class color (A330C9).",
    body = function(ctx)
        local cc = ctx.db.customColors
        if not cc or not cc.power then return end
        local cur = cc.power.FURY
        if not cur then return end
        local function near(a, b) return math.abs(a - b) < 0.01 end
        if near(cur.r, 0.788) and near(cur.g, 0.259) and near(cur.b, 0.992) then
            cc.power.FURY = nil
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "chat_mouseover_to_always_v1",
    scope       = "global",
    description = "Migrate chat visibility from 'mouseover' to 'always' (mouseover removed, idle fade replaces it).",
    body = function(ctx)
        local chatDB = _G.EllesmereUIChatDB
        if not chatDB or not chatDB.profiles then return end
        for _, profile in pairs(chatDB.profiles) do
            if profile.chat and profile.chat.visibility == "mouseover" then
                profile.chat.visibility = "always"
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "chat_bubbles_to_blizzskin_v1",
    scope       = "profile",
    description = "Move Chat Bubbles settings from the Chat module profile to the profile root (Blizz UI Enhanced).",
    body = function(ctx)
        local chat = ctx.profile.addons and ctx.profile.addons.EllesmereUIChat
        if not chat or type(chat.chatBubbles) ~= "table" then return end
        if ctx.profile.chatBubbles == nil then
            ctx.profile.chatBubbles = chat.chatBubbles
        end
        chat.chatBubbles = nil
    end,
})

EllesmereUI.RegisterMigration({
    id          = "np_border_ellesmere_to_simple_v3",
    scope       = "profile",
    description = "No-op (superseded by np_border_v5).",
    body = function() end,
})

EllesmereUI.RegisterMigration({
    id          = "np_border_v5",
    scope       = "profile",
    description = "Migrate borderStyle/simpleBorderSize to showBorder/borderSize. 'none' -> showBorder=false, everything else -> showBorder=true, borderSize=1.",
    body = function(ctx)
        local np = ctx.profile.addons and ctx.profile.addons.EllesmereUINameplates
        if not np then return end
        local oldStyle = np.borderStyle
        if oldStyle == "none" then
            np.showBorder = false
        else
            np.showBorder = true
        end
        np.borderSize = 1
        np.borderStyle = nil
        np.simpleBorderSize = nil
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_absorb_style_dropdown_v1",
    scope       = "profile",
    description = "Migrate showPlayerAbsorb from boolean toggle to style string dropdown. true -> 'striped', false/nil -> 'none'.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if not uf then return end
        for _, unitKey in ipairs({ "player", "target", "playerTarget", "focus" }) do
            local unitCfg = uf[unitKey]
            if unitCfg then
                local v = unitCfg.showPlayerAbsorb
                if v == true then
                    unitCfg.showPlayerAbsorb = "striped"
                elseif v == false or v == nil then
                    unitCfg.showPlayerAbsorb = "none"
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_absorb_style_boolean_sweep_v1",
    scope       = "profile",
    description = "Normalise any remaining boolean showPlayerAbsorb to a style string. uf_absorb_style_dropdown_v1 walked a fixed unit list and stamps per profile, so a profile that arrived AFTER it ran -- an import or a preset, both of which inherit the recipient's migration flags -- kept the legacy boolean.",
    body = function(ctx)
        -- Walk every table in the UF blob, not a fixed unit list: the earlier pass
        -- missed unnamed units, and any unit's bad value causes the crash.
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if type(uf) ~= "table" then return end
        for _, unitCfg in pairs(uf) do
            if type(unitCfg) == "table" then
                local v = unitCfg.showPlayerAbsorb
                if v == true then
                    unitCfg.showPlayerAbsorb = "striped"   -- v1's mapping for true
                elseif v ~= nil and type(v) ~= "string" then
                    unitCfg.showPlayerAbsorb = "none"
                end
            end
        end
    end,
})

-- Remove the ghost buff bar (buff visibility is managed by Blizzard CDM settings): drop
-- the bar entry from all profiles and the spell data from all spec profiles.
EllesmereUI.RegisterMigration({
    id          = "cdm_remove_ghost_buff_bar_v1",
    scope       = "profile",
    description = "Remove __ghost_buffs bar entry from cdmBars.bars array (original, wrong path).",
    body = function() end,
})
EllesmereUI.RegisterMigration({
    id          = "cdm_remove_ghost_buff_bar_v2",
    scope       = "profile",
    description = "Remove __ghost_buffs bar entry from cdmBars.bars array (correct path).",
    body = function(ctx)
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local bars = cdm and cdm.cdmBars and cdm.cdmBars.bars
        if not bars then return end
        for i = #bars, 1, -1 do
            if bars[i].key == "__ghost_buffs" then
                table.remove(bars, i)
            end
        end
    end,
})
EllesmereUI.RegisterMigration({
    id          = "cdm_remove_ghost_buff_spelldata_v1",
    scope       = "global",
    description = "Remove __ghost_buffs spell data from all spec profiles.",
    body = function(ctx)
        for _, specData in ipairs(CollectSpecProfiles(ctx.db and ctx.db.spellAssignments)) do
            if specData.barSpells then
                specData.barSpells["__ghost_buffs"] = nil
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "rf_split_absorb_edge_mode_v1",
    scope       = "profile",
    description = "Split the shared Raid Frames absorbFromRightEdge toggle into independent absorbEdgeMode / healAbsorbEdgeMode (overlay/right/left) per bar.",
    body        = function(ctx)
        local rf = ctx.profile.addons and ctx.profile.addons.EllesmereUIRaidFrames
        if type(rf) ~= "table" then return end
        -- Existing users with the old toggle ON get both bars set to "right" (look
        -- unchanged); false/absent -> "overlay" default. Idempotent: unset keys only.
        local function split(oldKey, absKey, healKey)
            local old = rf[oldKey]
            if old == nil then return end
            local mode = (old == true) and "right" or "overlay"
            if rf[absKey]  == nil then rf[absKey]  = mode end
            if rf[healKey] == nil then rf[healKey] = mode end
        end
        split("absorbFromRightEdge",       "absorbEdgeMode",       "healAbsorbEdgeMode")
        split("party_absorbFromRightEdge", "party_absorbEdgeMode", "party_healAbsorbEdgeMode")
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_castbar_standalone_v1",
    scope       = "profile",
    description = "Resolve castbar width=0 to real frame width and set default unlock anchors for standalone cast bars.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if not uf then return end
        local positions = uf.positions or uf.unlockPositions
        local anchors = EllesmereUIDB and EllesmereUIDB.unlockAnchors

        local playerS = uf.player
        if playerS then
            local pw = playerS.playerCastbarWidth or 0
            if pw == 0 then
                playerS.playerCastbarWidth = playerS.frameWidth or 181
            end
            local ph = playerS.playerCastbarHeight or 0
            if ph == 0 then
                playerS.playerCastbarHeight = playerS.castbarHeight or 14
            end
        end

        for _, unitKey in ipairs({ "target", "focus" }) do
            local s = uf[unitKey]
            if s then
                local cw = s.castbarWidth or 0
                if cw == 0 then
                    s.castbarWidth = s.frameWidth or 181
                end
            end
        end

        -- Default unlock anchors only for cast bars with no position and no anchor.
        if anchors then
            local CASTBAR_DEFAULTS = {
                { key = "playerCastbar", target = "player" },
                { key = "targetCastbar", target = "target" },
                { key = "focusCastbar",  target = "focus" },
            }
            for _, def in ipairs(CASTBAR_DEFAULTS) do
                local hasPos = positions and positions[def.key]
                local hasAnchor = anchors[def.key]
                if not hasPos and not hasAnchor then
                    anchors[def.key] = {
                        target = def.target,
                        side = "BOTTOM",
                        offsetX = 0,
                        offsetY = 0,
                    }
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "mythic_timer_default_pos_to_otf_v2",
    scope       = "profile",
    description = "Wipe M+ Timer position if it matches the old hardcoded default (0,0) so the new OTF-based default kicks in.",
    body = function(ctx)
        local emt = ctx.profile.addons and ctx.profile.addons.EllesmereUIMythicTimer
        if not emt then return end
        local pos = emt.standalonePos
        if not pos then return end
        if pos.centerX and pos.centerY
           and math.abs(pos.centerX) < 3 and math.abs(pos.centerY) < 3 then
            emt.standalonePos = nil
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "np_stacking_spacing_50_to_75_v2",
    scope       = "profile",
    description = "Bump nameplate stacking spacing from old default 50 to 75 for better separation.",
    body = function(ctx)
        local np = ctx.profile.addons and ctx.profile.addons.EllesmereUINameplates
        if not np then np = {}; ctx.profile.addons = ctx.profile.addons or {}; ctx.profile.addons.EllesmereUINameplates = np end
        local cur = np.stackSpacingScale
        if not cur or cur == 50 then
            np.stackSpacingScale = 90
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "break_blizz_owned_anchors_v1",
    scope       = "global",
    description = "Remove anchor relationships involving MicroBar, BagBar, and QueueStatus (Blizzard-owned frames that cannot participate in anchor chains).",
    body = function(ctx)
        local anchors = ctx.db.unlockAnchors
        if not anchors then return end
        local BLIZZ_OWNED = { MicroBar = true, BagBar = true, QueueStatus = true }
        for childKey, info in pairs(anchors) do
            if BLIZZ_OWNED[childKey] or (info.target and BLIZZ_OWNED[info.target]) then
                anchors[childKey] = nil
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "ab_queuestatus_reset_visibility_v1",
    scope       = "profile",
    description = "Reset stale QueueStatus (LFG eye) visibility/mouseover settings to neutral. EUI used to control the eye's visibility but now only controls its position; old saved values (e.g. barVisibility 'mouseover' with mouseoverAlpha 0) could leave the eye permanently invisible with no UI left to restore it.",
    body = function(ctx)
        local ab = ctx.profile.addons and ctx.profile.addons.EllesmereUIActionBars
        local qs = ab and ab.bars and ab.bars.QueueStatus
        if type(qs) ~= "table" then return end
        -- Neutral defaults (matches the EXTRA_BARS defaults): always-visible, no
        -- mouseover fade, no combat/housing/instance hiding.
        qs.barVisibility      = "always"
        qs.alwaysHidden       = false
        qs.mouseoverEnabled   = false
        qs.mouseoverAlpha     = 1
        qs._savedBarAlpha     = nil
        qs.combatHideEnabled  = false
        qs.combatShowEnabled  = false
        qs.housingHideEnabled = false
        qs.visHideHousing     = false
        qs.visOnlyInstances   = false
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_per_unit_portrait_style_v1",
    scope       = "profile",
    description = "Copy global portraitStyle into player/target/focus per-unit tables.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if not uf then return end
        local global = uf.portraitStyle or "attached"
        for _, unitKey in ipairs({ "player", "target", "focus" }) do
            local s = uf[unitKey]
            if s and s.portraitStyle == nil then
                s.portraitStyle = global
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_split_totpet_into_tot_focus_v1",
    scope       = "profile",
    description = "Split shared totPet unit-frame settings into independent targettarget and focustarget tables.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if type(uf) ~= "table" then return end
        local tp = uf.totPet
        if type(tp) ~= "table" then return end
        -- Self-contained deep copy (do not depend on an external helper).
        local function DCopy(t)
            if type(t) ~= "table" then return t end
            local c = {}
            for k, v in pairs(t) do c[k] = DCopy(v) end
            return c
        end
        -- Copies old shared overrides into BOTH new tables so each mini renders
        -- identically. Overwrites unconditionally: totPet only exists pre-split, so
        -- any targettarget/focustarget present are default-merge artifacts (e.g.
        -- an import's DeepMergeDefaults), never user-authored. Deleting totPet
        -- after makes re-runs a no-op regardless of the flag.
        uf.targettarget = DCopy(tp)
        uf.focustarget  = DCopy(tp)
        uf.totPet = nil
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_boss_simple_text_seed_v1",
    scope       = "profile",
    description = "Seed boss simple-display cooldown-text show/size from customized regular keys so old profiles keep their text settings under the default-on Simple Display.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        local b = type(uf) == "table" and uf.boss
        if type(b) ~= "table" then return end
        -- Simple Debuff Display defaults ON ("left"); renderer reads simple* text
        -- keys, which DeepMergeDefaults fills false/14 on profiles predating them,
        -- so a customized regular size stays stored but unread. Seed simple keys
        -- from regular ones before the merge masks them -- regular defaults
        -- (10/false) are the "was it customized" sentinels, since StripDefaults
        -- nils default-equal values.
        if b.simpleDebuffCooldownTextSize == nil
            and type(b.debuffCooldownTextSize) == "number" and b.debuffCooldownTextSize ~= 10 then
            b.simpleDebuffCooldownTextSize = b.debuffCooldownTextSize
        end
        if b.simpleDebuffShowCooldownText == nil and b.debuffShowCooldownText == true then
            b.simpleDebuffShowCooldownText = true
        end
        if b.simpleBuffCooldownTextSize == nil
            and type(b.buffCooldownTextSize) == "number" and b.buffCooldownTextSize ~= 10 then
            b.simpleBuffCooldownTextSize = b.buffCooldownTextSize
        end
        if b.simpleBuffShowCooldownText == nil and b.buffShowCooldownText == true then
            b.simpleBuffShowCooldownText = true
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "charsheet_default_enabled_v1",
    scope       = "global",
    description = "Preserve disabled default for existing users when flipping themedCharacterSheet to default-on.",
    body = function(ctx)
        -- Veterans only: a database with no profiles is a fresh install or a
        -- reset, and it must take the new default, not the preserved old one.
        if not (ctx.db.profiles and next(ctx.db.profiles)) then return end
        -- nil = never touched (old default = disabled): stamp false so the new
        -- nil-means-enabled logic can't flip them on. Explicit values are kept.
        if ctx.db.themedCharacterSheet == nil then
            ctx.db.themedCharacterSheet = false
        end
    end,
})

-------------------------------------------------------------------------------
--  Growth direction independent of anchoring
--  Anchoring no longer clears growDirection; stamp an explicit value on every
--  anchored CDM/AB bar so existing layouts stay visually identical. Anchor side
--  -> growth direction mapping is orientation-aware:
--    Horizontal: LEFT->LEFT, RIGHT->RIGHT, TOP->CENTER, BOTTOM->CENTER
--    Vertical:   TOP->UP, BOTTOM->DOWN, LEFT->CENTER, RIGHT->CENTER
-------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "unlock_grow_independent_v1",
    scope       = "profile",
    description = "Set explicit growDirection on anchored CDM/AB bars to match their anchor side.",
    body = function(ctx)
        local anchors = EllesmereUIDB and EllesmereUIDB.unlockAnchors
        if not anchors then return end

        local HORIZ_MAP = { LEFT = "LEFT", RIGHT = "RIGHT", TOP = "CENTER", BOTTOM = "CENTER" }
        local VERT_MAP  = { TOP = "UP", BOTTOM = "DOWN", LEFT = "CENTER", RIGHT = "CENTER" }

        -- CDM bars: always CENTER (nil meant CENTER for CDM), so the explicit stamp
        -- preserves behavior and avoids edge preservation on bars with no growEdge.
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmBars = cdm and cdm.cdmBars and cdm.cdmBars.bars
        if cdmBars then
            for _, bar in ipairs(cdmBars) do
                local anchorKey = "CDM_" .. bar.key
                local ai = anchors[anchorKey]
                if ai and ai.side and not bar.growDirection then
                    bar.growDirection = "CENTER"
                end
            end
        end
        -- growEdge promotion is handled by cdm_clear_stale_growedge_v1, run after.

        -- Action bars
        local ab = ctx.profile.addons and ctx.profile.addons.EllesmereUIActionBars
        local abBars = ab and ab.bars
        if abBars then
            local AB_KEYS = {
                MainBar = true, Bar2 = true, Bar3 = true, Bar4 = true,
                Bar5 = true, Bar6 = true, Bar7 = true, Bar8 = true,
            }
            for barKey, cfg in pairs(abBars) do
                if AB_KEYS[barKey] then
                    local ai = anchors[barKey]
                    if ai and ai.side then
                        local cur = cfg.growDirection
                        -- Only migrate bars at default ("up" or nil)
                        if not cur or cur == "up" then
                            local isVert = (cfg.orientation == "vertical")
                            local map = isVert and VERT_MAP or HORIZ_MAP
                            cfg.growDirection = (map[ai.side] or "CENTER"):lower()
                        end
                    end
                end
            end
        end
    end,
})

-------------------------------------------------------------------------------
-- Converts CDM bar positions from CENTER+growEdge to direct edge format:
-- positions store the growth-edge anchor directly (LEFT for RIGHT-grow etc.) so
-- SetSize preserves the fixed edge with no re-anchoring; growEdge is promoted
-- into the primary fields, everything else stays as-is.
-------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "cdm_clear_stale_growedge_v1",
    scope       = "profile",
    description = "Convert CDM bar positions to direct edge-anchor format.",
    body = function(ctx)
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local cdmPositions = cdm and cdm.cdmBarPositions
        if not cdmPositions then return end
        for _, pos in pairs(cdmPositions) do
            local ge = pos.growEdge
            if ge and ge.anchor and ge.x and ge.y then
                pos.point = ge.anchor
                pos.x = ge.x
                pos.y = ge.y
                pos.growEdge = nil
            elseif ge then
                pos.growEdge = nil   -- incomplete: drop it
            end
        end
    end,
})

-------------------------------------------------------------------------------
-- Replaces the CDM "Anchor First Row" boolean with the rowGrowDirection enum.
-- anchorFirstRow pinned the leading perpendicular edge (TOP horizontal, LEFT
-- vertical), equivalent to "DOWN"/"RIGHT"; unset stays unset (centered growth default).
-------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "cdm_row_grow_direction_v1",
    scope       = "profile",
    description = "Migrate CDM anchorFirstRow booleans to the rowGrowDirection enum.",
    body = function(ctx)
        local cdm = ctx.profile.addons and ctx.profile.addons.EllesmereUICooldownManager
        local bars = cdm and cdm.cdmBars and cdm.cdmBars.bars
        if not bars then return end
        for _, bar in ipairs(bars) do
            if bar.anchorFirstRow then
                if bar.rowGrowDirection == nil then
                    bar.rowGrowDirection = bar.verticalOrientation and "RIGHT" or "DOWN"
                end
                bar.anchorFirstRow = nil
            end
        end
    end,
})

-------------------------------------------------------------------------------
-- Migrates per-profile secondary threshold settings into thresholdSpecs:
-- thresholdEnabled becomes an "All Specs" entry carrying existing values; disabled leaves array empty.
-------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "resource_bars_threshold_specs_v1",
    scope       = "profile",
    description = "Migrate secondary threshold settings into per-spec thresholdSpecs entries.",
    body = function(ctx)
        local erb = ctx.profile.addons and ctx.profile.addons.EllesmereUIResourceBars
        local sec = erb and erb.secondary
        if not sec then return end
        if sec.thresholdSpecs then return end   -- already migrated
        if sec.thresholdEnabled then
            sec.thresholdSpecs = {
                {
                    specIDs = { 0 },  -- All Specs
                    hashValues = sec.tickValues or "",
                    thresholdCount = sec.thresholdCount or 3,
                    thresholdPartialOnly = sec.thresholdPartialOnly or false,
                },
            }
        else
            sec.thresholdSpecs = {}
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "resource_bars_power_threshold_specs_v1",
    scope       = "profile",
    description = "Migrate power bar threshold settings into per-spec thresholdSpecs entries.",
    body = function(ctx)
        local erb = ctx.profile.addons and ctx.profile.addons.EllesmereUIResourceBars
        local pri = erb and erb.primary
        if not pri then return end
        if pri.thresholdSpecs then return end
        if pri.thresholdEnabled then
            pri.thresholdSpecs = {
                {
                    specIDs = { 0 },
                    thresholdEnabled = true,
                    thresholdPct = pri.thresholdPct or 30,
                    thresholdPartialOnly = pri.thresholdPartialOnly or false,
                    thresholdR = pri.thresholdR or 1.0,
                    thresholdG = pri.thresholdG or 0.2,
                    thresholdB = pri.thresholdB or 0.2,
                    thresholdA = pri.thresholdA or 1,
                },
            }
        else
            pri.thresholdSpecs = {}
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "resource_bars_health_threshold_specs_v1",
    scope       = "profile",
    description = "Migrate health bar threshold settings into per-spec thresholdSpecs entries.",
    body = function(ctx)
        local erb = ctx.profile.addons and ctx.profile.addons.EllesmereUIResourceBars
        local hp = erb and erb.health
        if not hp then return end
        if hp.thresholdSpecs then return end
        if hp.thresholdEnabled then
            hp.thresholdSpecs = {
                {
                    specIDs = { 0 },
                    thresholdEnabled = true,
                    thresholdPct = hp.thresholdPct or 30,
                    thresholdR = hp.thresholdR or 1.0,
                    thresholdG = hp.thresholdG or 0.2,
                    thresholdB = hp.thresholdB or 0.2,
                    thresholdA = hp.thresholdA or 1,
                },
            }
        else
            hp.thresholdSpecs = {}
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "ab_default_grow_to_center_v1",
    scope       = "profile",
    description = "Convert AB bars with default UP growth to CENTER (UP now has real edge preservation).",
    body = function(ctx)
        local ab = ctx.profile.addons and ctx.profile.addons.EllesmereUIActionBars
        local abBars = ab and ab.bars
        if not abBars then return end
        for barKey, cfg in pairs(abBars) do
            if not cfg.growDirection or cfg.growDirection == "up" then
                cfg.growDirection = "center"
            end
        end
    end,
})

-- Action Bars Advanced Fade lost its on/off switch (advancedFadeEnabled): a bar
-- is on while one of its conditions is checked, and the conditions moved to a
-- key of their own (advancedFadeConditions) so this pass can tell old data from
-- new. A bar whose switch was on keeps its conditions; a bar whose switch was
-- off (its conditions left over from before) starts with none, off as before.
-- Both old keys go, so a second pass, or a profile born after the change (a
-- fresh install's first profile reaches this pass unstamped), finds nothing.
EllesmereUI.RegisterMigration({
    id          = "ab_advanced_fade_conditions_v1",
    scope       = "profile",
    description = "Advanced Fade is on while a condition is checked: carry the conditions of bars whose switch was on to advancedFadeConditions and drop the switch and the old conditions key.",
    body = function(ctx)
        local ab = ctx.profile.addons and ctx.profile.addons.EllesmereUIActionBars
        local abBars = ab and ab.bars
        if type(abBars) ~= "table" then return end
        for _, cfg in pairs(abBars) do
            if type(cfg) == "table" and (cfg.advancedFadeEnabled ~= nil or cfg.fadeConditions ~= nil) then
                local old = cfg.fadeConditions
                if cfg.advancedFadeEnabled == true and type(old) == "table" then
                    local out
                    for k, v in pairs(old) do
                        if v then
                            out = out or {}
                            out[k] = true
                        end
                    end
                    if out then cfg.advancedFadeConditions = out end
                end
                cfg.advancedFadeEnabled = nil
                cfg.fadeConditions = nil
            end
        end
    end,
})


EllesmereUI.RegisterMigration({
    id          = "enhance_five_bar_off_existing_v1",
    scope       = "profile",
    description = "Existing profiles default enhanceFiveBar to false; new installs get true from defaults.",
    body = function(ctx)
        local erb = ctx.profile.addons and ctx.profile.addons.EllesmereUIResourceBars
        local sec = erb and erb.secondary
        if sec and sec.enhanceFiveBar == nil then
            sec.enhanceFiveBar = false
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "auto_open_containers_preserve_v1",
    scope       = "global",
    description = "Preserve autoOpenContainers for existing users after default changed from on to off.",
    body = function(ctx)
        local db = ctx.db
        -- Existing users ONLY: on fresh install/factory reset no profiles exist yet
        -- at early-migration time, so nil here means NEW not "predates the flip" --
        -- without this gate a first install would get Auto Open Containers turned ON.
        if not (db.profiles and next(db.profiles)) then return end
        if db.autoOpenContainers == nil then
            db.autoOpenContainers = true
        end
    end,
})

-------------------------------------------------------------------------------
--  Bags profile migration: copy flat EllesmereUIDB root keys into each
--  profile's addons.EllesmereUIBags so the Bags module can use NewDB().
-------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "bags_to_profile_v1",
    scope       = "global",
    description = "Migrate Bags settings from EllesmereUIDB root to per-profile storage.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end

        local function DCopy(t)
            if type(t) ~= "table" then return t end
            local c = {}
            for k, v in pairs(t) do c[k] = DCopy(v) end
            return c
        end

        local PROFILE_KEYS = {
            "bagScale", "bagColumns", "bagCatTitleSize", "bagCountFontSize",
            "itemlevelFontSize", "showItemlevelInBags", "showUpgradeIndicator",
            "bagShowTrackRank", "itemlevelUseCustomColor", "itemlevelCustomColor",
            "bagHideEmptyCategories", "bagSidebarCollapsed", "bankSidebarCollapsed",
            "bagShowPinnedItems", "bagShowRecentItems", "bagPinnedInOneBag",
            "bagRecentInOneBag", "bagShowPinRecentTips", "bagShowSortIcon",
            "bagHideRandomize", "bagDefaultOneBag", "bagNestByExpansion", "bagArmoryGroupBySlot",
            "bagCompactArmorySlotGroups",
            "bagHideOneBagWarning", "bagHideAddCategory", "bagMoveNoShift",
            "enableGoldTracking", "detachReagentBag", "enhancedBags",
            "bagCategoryState", "bagCategoryOrder", "bagDisabledCategories",
            "bagUserCategories", "bagsPosition", "bankPosition",
            "bagVisualOrder", "bagHiddenInAllItems", "currencyOrder",
        }

        for profName, profData in pairs(db.profiles) do
            if type(profData) == "table" then
                if not profData.addons then profData.addons = {} end
                if not profData.addons.EllesmereUIBags then
                    local bags = {}
                    for _, k in ipairs(PROFILE_KEYS) do
                        local v = db[k]
                        if v ~= nil then
                            bags[k] = DCopy(v)
                        end
                    end
                    if next(bags) then
                        profData.addons.EllesmereUIBags = bags
                    end
                end
            end
        end

        -- The Bags sync enable lives in the mirror-group reset migration below,
        -- which seeds the Bags group after wiping the old-format sync links.
    end,
})

-- The Bags "Default Open to OneBag" boolean became a three-way "Default Bag Type"
-- dropdown (all / onebag / multibag): seed the new key from the legacy boolean,
-- then drop it. Runs AFTER bags_to_profile_v1 so the legacy key already lives in
-- the per-profile bags table. Imported profiles inherit migration flags and skip
-- this, so ApplyProfileData (EllesmereUI_Profiles.lua) forward-copies the legacy
-- key before DeepMergeDefaults.
EllesmereUI.RegisterMigration({
    id          = "bags_default_bag_type_v1",
    scope       = "profile",
    description = "Convert legacy bagDefaultOneBag boolean into the bagDefaultBagType string (all/onebag/multibag).",
    body = function(ctx)
        local bags = ctx.profile.addons and ctx.profile.addons.EllesmereUIBags
        if not bags then return end                       -- fresh profile: defaults handle it
        if bags.bagDefaultBagType ~= nil then return end  -- already migrated (idempotent)
        bags.bagDefaultBagType = (bags.bagDefaultOneBag == true) and "onebag" or "all"
        bags.bagDefaultOneBag = nil                       -- drop the legacy key
    end,
})

-- Close Bags on Mail Close became the Mailbox row of Auto Close Bags.
EllesmereUI.RegisterMigration({
    id          = "bags_mail_close_to_auto_close_v1",
    scope       = "global",
    description = "Move the retired Close Bags on Mail Close off state into every profile's Auto Close Bags.",
    body = function(ctx)
        local db = ctx.db
        if db.mailCloseBags == false and db.profiles then
            for _, profData in pairs(db.profiles) do
                -- Skip empty/stub profiles: bags_hide_pinned_existing_off_v1 reads
                -- any addons entry as an existing user's profile.
                if type(profData) == "table" and type(profData.addons) == "table"
                   and next(profData.addons) then
                    local bags = profData.addons.EllesmereUIBags
                    if not bags then bags = {}; profData.addons.EllesmereUIBags = bags end
                    if not bags.bagAutoCloseWindows then bags.bagAutoCloseWindows = {} end
                    bags.bagAutoCloseWindows.mail = false
                end
            end
        end
        db.mailCloseBags = nil
    end,
})

-- Bags' Hide Items in Their Categories (pinned items) defaults on for fresh
-- installs and future profiles; every already-existing profile keeps it off
-- unless its user had turned it on. Same mechanism as the Guardian Ironfur
-- migration below.
EllesmereUI.RegisterMigration({
    id          = "bags_hide_pinned_existing_off_v1",
    scope       = "global",
    description = "Pin Bags' Hide Items in Their Categories OFF for existing users' profiles; fresh installs and future profiles inherit the new ON default.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local bags = profData.addons.EllesmereUIBags
                if type(bags) ~= "table" then
                    bags = {}
                    profData.addons.EllesmereUIBags = bags
                end
                if bags.bagHidePinnedInCategories == nil then
                    bags.bagHidePinnedInCategories = false
                end
            end
        end
    end,
})

-- WoW Forever: fresh installs and future profiles open the bags to MultiBag and
-- start with Recent Items off; every already-existing profile keeps All Items and
-- Recent Items on unless its user had changed them. Registered on the Forever
-- client only, the one whose defaults changed.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "bags_forever_defaults_existing_v1",
    scope       = "global",
    description = "Pin Bags' Default Selected Bag to All Items and Show Recent Items ON for existing WoW Forever profiles; fresh installs and future profiles inherit MultiBag and Recent Items off.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local bags = profData.addons.EllesmereUIBags
                if type(bags) ~= "table" then
                    bags = {}
                    profData.addons.EllesmereUIBags = bags
                end
                if bags.bagShowRecentItems == nil then bags.bagShowRecentItems = true end
                if bags.bagDefaultBagType == nil then bags.bagDefaultBagType = "all" end
            end
        end
    end,
})
end

-- Chat's sidebar icons: fresh installs and future profiles start with Friends,
-- Copy Chat, M+ Portals (retail) or Durability (WoW Forever) and Chat Menu;
-- every already-existing profile keeps Settings on and Chat Menu off, and on
-- WoW Forever Durability off, unless its user had changed them.
EllesmereUI.RegisterMigration({
    id          = "chat_sidebar_icon_defaults_existing_v1",
    scope       = "global",
    description = "Pin Chat's Settings icon ON and Chat Menu icon OFF (and on WoW Forever the Durability icon OFF) for existing profiles; fresh installs and future profiles inherit the new sidebar icon defaults.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        local forever = EllesmereUI.IS_FOREVER == true
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local mod = profData.addons.EllesmereUIChat
                if type(mod) ~= "table" then
                    mod = {}
                    profData.addons.EllesmereUIChat = mod
                end
                if type(mod.chat) ~= "table" then mod.chat = {} end
                local chat = mod.chat
                if chat.showSettings == nil then chat.showSettings = true end
                if chat.showChatMenu == nil then chat.showChatMenu = false end
                if forever and chat.showDurability == nil then chat.showDurability = false end
            end
        end
    end,
})

-- WoW Forever: Raid & Party Frames' Heal Prediction is on for fresh installs and
-- future profiles; every already-existing profile keeps it off unless its user
-- had turned it on. Registered on the Forever client only, the one whose
-- default changed.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "rf_heal_prediction_forever_existing_v1",
    scope       = "global",
    description = "Pin Raid & Party Frames' Heal Prediction OFF for existing WoW Forever profiles; fresh installs and future profiles inherit the new ON default.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local rf = profData.addons.EllesmereUIRaidFrames
                if type(rf) ~= "table" then
                    rf = {}
                    profData.addons.EllesmereUIRaidFrames = rf
                end
                if rf.healPrediction == nil then rf.healPrediction = false end
            end
        end
    end,
})
end

-- Guardian Druid Ironfur bar ships ON (DEFAULTS.secondary.guardianIronfurBar=true)
-- for new installs; existing users expect no class resource bar, so pin every
-- already-existing profile OFF. Runs at parent ADDON_LOADED BEFORE any child NewDB
-- populates EllesmereUIDB.profiles, so only SavedVariables profiles (existing
-- users) are present; fresh installs have none and inherit ON (global scope runs once).
EllesmereUI.RegisterMigration({
    id          = "resourcebars_guardian_ironfur_existing_off_v1",
    scope       = "global",
    description = "Pin the Guardian Druid Ironfur bar OFF for existing users' profiles; fresh installs and future profiles inherit the new ON default.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local rb = profData.addons.EllesmereUIResourceBars
                if type(rb) ~= "table" then
                    rb = {}
                    profData.addons.EllesmereUIResourceBars = rb
                end
                if type(rb.secondary) ~= "table" then rb.secondary = {} end
                if rb.secondary.guardianIronfurBar == nil then
                    rb.secondary.guardianIronfurBar = false
                end
            end
        end
    end,
})

-- Prot Warrior Ignore Pain bar ships ON (DEFAULTS.secondary.protIgnorePainBar=true)
-- for new installs; existing users expect no class resource bar, so pin every
-- already-existing profile OFF. Same mechanism as the Guardian Ironfur migration above.
EllesmereUI.RegisterMigration({
    id          = "resourcebars_protwar_ignorepain_existing_off_v1",
    scope       = "global",
    description = "Pin the Prot Warrior Ignore Pain bar OFF for existing users' profiles; fresh installs and future profiles inherit the new ON default.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local rb = profData.addons.EllesmereUIResourceBars
                if type(rb) ~= "table" then
                    rb = {}
                    profData.addons.EllesmereUIResourceBars = rb
                end
                if type(rb.secondary) ~= "table" then rb.secondary = {} end
                if rb.secondary.protIgnorePainBar == nil then
                    rb.secondary.protIgnorePainBar = false
                end
            end
        end
    end,
})

-- Group Finder's Colored Group Names (search.nameColors) defaults off for fresh
-- installs and future profiles; every already-existing profile keeps it on unless
-- its user had turned it off. Same mechanism as the Guardian Ironfur migration.
EllesmereUI.RegisterMigration({
    id          = "groupfinder_name_colors_existing_on_v1",
    scope       = "global",
    description = "Pin Group Finder's Colored Group Names ON for existing users' profiles; fresh installs and future profiles inherit the new OFF default.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local gf = profData.addons.EllesmereUIGroupFinder
                if type(gf) ~= "table" then
                    gf = {}
                    profData.addons.EllesmereUIGroupFinder = gf
                end
                if type(gf.search) ~= "table" then gf.search = {} end
                if gf.search.nameColors == nil then
                    gf.search.nameColors = true
                end
            end
        end
    end,
})

-- Unit Frame cast bars count the spell icon as part of the bar's width by default
-- (*.castbarIconInWidth = true). Existing users expect the icon OUTSIDE the width
-- (to the LEFT), so pin every already-existing profile OFF, same mechanism as the
-- Guardian Ironfur migration. Nameplates have their own setting, NOT touched.
EllesmereUI.RegisterMigration({
    id          = "uf_castbar_icon_in_width_existing_off_v1",
    scope       = "global",
    description = "Pin cast-bar icon-in-width OFF for existing users' Unit Frames profiles; fresh installs and future profiles inherit the new ON default. Nameplates unaffected.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local uf = profData.addons.EllesmereUIUnitFrames
                if type(uf) ~= "table" then
                    uf = {}
                    profData.addons.EllesmereUIUnitFrames = uf
                end
                if type(uf.player) ~= "table" then uf.player = {} end
                if uf.player.playerCastbarIconInWidth == nil then
                    uf.player.playerCastbarIconInWidth = false
                end
                for _, unitKey in ipairs({ "target", "focus", "boss" }) do
                    if type(uf[unitKey]) ~= "table" then uf[unitKey] = {} end
                    if uf[unitKey].castbarIconInWidth == nil then
                        uf[unitKey].castbarIconInWidth = false
                    end
                end
            end
        end
    end,
})

-- The borderless hover/target highlight draws its own outline at Border Size 0,
-- where the Hover/Target Border ticks were previously inert. Existing
-- borderless profiles overwhelmingly kept those ticks ON (they did nothing),
-- so without a pin the upgrade makes highlights appear unrequested. Pin BOTH
-- enables OFF for every existing profile whose border size is 0 --
-- UNCONDITIONALLY, not nil-guarded like the sibling migrations: an explicit
-- true stored while the setting was inert cannot represent informed intent
-- for the new behavior, and borderless veterans must see no change. The ticks
-- are the opt-in. Border'd profiles untouched (the highlight path is
-- unreachable there, so their recolor behavior is identical either way). A
-- profile with NO RaidFrames bucket never stored borderSize, defaults to 1,
-- and is skipped -- no bucket creation needed. Party frames share these keys
-- (no party_ border section exists); per-spec overrides are out of scope,
-- matching the sibling existing-off migrations.
EllesmereUI.RegisterMigration({
    id          = "rf_borderless_highlight_existing_off_v1",
    scope       = "global",
    description = "Pin Raid Frames Hover/Target Border OFF for existing profiles running Border Size 0, so the new borderless highlight stays opt-in for veterans; fresh installs and border'd profiles inherit the live defaults.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local rf = profData.addons.EllesmereUIRaidFrames
                if type(rf) == "table" and (rf.borderSize or 1) <= 0 then
                    rf.hoverBorderEnabled = false
                    rf.targetBorderEnabled = false
                end
            end
        end
    end,
})

-- The Nameplates dispel glow's Action Button Glow substitute gained real-ABG
-- anatomy (white ants, the color riding the soft halo, stock gold when no
-- color is set). A color stored under the OLD rendering was chosen to tint
-- bare ants; carrying it forward would tint the new halo instead -- a look
-- the user never picked. Clear it once for profiles running the ABG style so
-- they land on the stock gold; stored colors on every other style (and the
-- per-type color toggle) are untouched, and any color picked after this
-- migration is honored as usual.
EllesmereUI.RegisterMigration({
    id          = "np_dispel_abg_color_gold_v1",
    scope       = "global",
    description = "Reset stored Dispel Glow colors to the stock gold for profiles using the Action Button Glow style, since the color now tints the new halo rather than the old bare ants.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            -- Only profiles with real child-addon data: an empty/stub profile
            -- isn't an existing user's.
            if type(profData) == "table" and type(profData.addons) == "table"
               and next(profData.addons) then
                local np = profData.addons.EllesmereUINameplates
                -- Style 2 = Action Button Glow; a missing key means the same
                -- via defaults. Cleared color = the engines' gold default.
                if type(np) == "table"
                   and (np.dispelGlowStyle == nil or np.dispelGlowStyle == 2)
                   and np.dispelGlowColor ~= nil then
                    np.dispelGlowColor = nil
                end
            end
        end
    end,
})

-- Profile sync is now two-way mirror groups: a module's sync set is a membership group
-- (configuring profile is written into it) and only members push at logout/switch. Old
-- sets stored receivers only with no record of the sender, so they can't translate
-- reliably and any active profile pushed into them, silently overwriting an unrelated
-- profile. Reset every sync link (profile data untouched); users re-enable via the
-- sidebar sync icons, which write the new format. EXCEPTION: Bags keeps syncing, but
-- ONLY for profiles in the old Bags set -- they already received bags pushes every
-- logout, so mirroring exactly them adds zero new overwrite exposure, while profiles
-- outside it may hold deliberately divergent data. Registered LAST so it runs after the
-- older Bags data-move migration, landing multi-version jumps in the new shape.
EllesmereUI.RegisterMigration({
    id          = "sync_reset_for_mirror_groups_v2",
    scope       = "global",
    description = "Reset all profile sync links for the mirror-group rework (profile data untouched; sync is re-enabled via the module sync icons). The Bags group carries over its previous members only.",
    body = function(ctx)
        local db = ctx.db
        if not db then return end
        -- Capture old Bags membership before wiping; the legacy boolean format
        -- (pre per-profile sets) meant "all profiles".
        local oldBags = db.syncedModules and db.syncedModules.EllesmereUIBags
        local carried, count = {}, 0
        if db.profiles then
            if oldBags == true then
                for profName in pairs(db.profiles) do
                    carried[profName] = true
                    count = count + 1
                end
            elseif type(oldBags) == "table" then
                for profName, v in pairs(oldBags) do
                    if v and db.profiles[profName] then
                        carried[profName] = true
                        count = count + 1
                    end
                end
            end
        end
        db.syncedModules = {}
        if count >= 2 then
            db.syncedModules.EllesmereUIBags = carried
        end
    end,
})

-- Seeds every profile's customColors from the account-wide table so the opt-in
-- "Save Colors Per Profile" mode starts identical everywhere. Global
-- EllesmereUIDB.customColors stays the source of truth while the mode is off.
-- One-time overwrite: prior per-profile snapshots were inert, nothing is lost.
EllesmereUI.RegisterMigration({
    id          = "global_colors_per_profile_seed_v1",
    scope       = "global",
    description = "Seed every profile's customColors from the global table for the opt-in per-profile colors mode.",
    body        = function(ctx)
        local db = ctx.db
        if not db or type(db.customColors) ~= "table" or type(db.profiles) ~= "table" then return end
        local DeepCopy = EllesmereUI._DeepCopy or (EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy)
        if not DeepCopy then return end
        for _, pd in pairs(db.profiles) do
            if type(pd) == "table" then
                pd.customColors = DeepCopy(db.customColors)
            end
        end
    end,
})

-- Secondary Stats + FPS counter moved from the account-wide EllesmereUIDB root
-- into the per-profile QoL blob (EllesmereUIQoL) so they travel with profiles,
-- export/import and module sync (see EllesmereUI.QoLExtrasGet/Set in
-- EllesmereUIQoL.lua). Seeds EVERY existing profile from the old
-- values, DeepCopy so each owns independent color/position tables. Root keys
-- stay as the read-time fallback + dormant backup; per-key nil guard = re-run safe.
EllesmereUI.RegisterMigration({
    id          = "qol_secondary_stats_fps_per_profile_v1",
    scope       = "global",
    description = "Seed every profile's QoL data with the formerly account-wide Secondary Stats + FPS settings.",
    body        = function(ctx)
        local db = ctx.db
        if not db or type(db.profiles) ~= "table" then return end
        local DeepCopy = EllesmereUI._DeepCopy or (EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy)
        if not DeepCopy then return end
        local KEYS = {
            "showSecondaryStats", "secondaryStatsColor", "showTertiaryStats",
            "tertiaryStatsColor", "secondaryStatsPos",
            "showFPS", "fpsTextSize", "fpsColor",
            "fpsShowWorldMS", "fpsShowLocalMS", "fpsHideLabel", "fpsPos",
        }
        for _, pd in pairs(db.profiles) do
            if type(pd) == "table" then
                if type(pd.addons) ~= "table" then pd.addons = {} end
                local q = pd.addons.EllesmereUIQoL
                if type(q) ~= "table" then q = {}; pd.addons.EllesmereUIQoL = q end
                for _, k in ipairs(KEYS) do
                    local v = db[k]
                    if v ~= nil and q[k] == nil then
                        if type(v) == "table" then
                            q[k] = DeepCopy(v)
                        else
                            q[k] = v
                        end
                    end
                end
            end
        end
    end,
})

-- Tertiary visibility now lives entirely in the reorderable Stats to Show
-- checklist. Preserve the removed toggle's effective state for every profile:
-- checked enables all three tertiary rows; unchecked leaves all three hidden.
EllesmereUI.RegisterMigration({
    id          = "qol_tertiary_stats_checklist_v1",
    scope       = "profile",
    description = "Convert Show Tertiary Stats into the per-stat visibility checklist.",
    body        = function(ctx)
        local profile = ctx.profile
        if type(profile.addons) ~= "table" then profile.addons = {} end
        local qol = profile.addons.EllesmereUIQoL
        if type(qol) ~= "table" then
            qol = {}
            profile.addons.EllesmereUIQoL = qol
        end

        local enabled = qol.showTertiaryStats
        if enabled == nil then
            enabled = EllesmereUIDB and EllesmereUIDB.showTertiaryStats
        end
        if type(qol.secondaryStatsHidden) ~= "table" then
            qol.secondaryStatsHidden = {}
        end
        local hidden = enabled ~= true
        qol.secondaryStatsHidden.leech = hidden
        qol.secondaryStatsHidden.avoidance = hidden
        qol.secondaryStatsHidden.speed = hidden
        qol.showTertiaryStats = nil
    end,
})

-- "Disable Slug Outline" (neverShowSlug) and "Outline Icon Text" (outlineIconText)
-- moved from account-wide root into the per-profile fonts DB for export/import +
-- module sync. Seeds the live working fonts table (active profile) AND every
-- EXISTING profile fonts snapshot; profiles with NO snapshot are left untouched
-- (a partial one would reset global font/outline mode next switch; getter
-- fallback covers reads). Root keys stay as that fallback (getters in
-- EllesmereUI.lua) + dormant backup; nil guard = re-run safe.
EllesmereUI.RegisterMigration({
    id          = "fonts_slug_iconoutline_per_profile_v1",
    scope       = "global",
    description = "Seed every profile's fonts DB with the formerly account-wide Disable Slug Outline + Outline Icon Text settings.",
    body        = function(ctx)
        local db = ctx.db
        if not db then return end
        local slug = db.neverShowSlug
        local oit  = db.outlineIconText
        if slug == nil and type(oit) ~= "table" then return end
        local function seed(fonts)
            if type(fonts) ~= "table" then return end
            if fonts.neverShowSlug == nil and slug ~= nil then
                fonts.neverShowSlug = slug and true or false
            end
            if fonts.outlineIconText == nil and type(oit) == "table" then
                local t = {}
                for k, v in pairs(oit) do t[k] = v end
                fonts.outlineIconText = t
            end
        end
        -- Live working copy = what a full export snapshots via DeepCopy(GetFontsDB()).
        seed(db.fonts)
        -- Existing stored snapshots = so exporting a non-active profile carries it.
        if type(db.profiles) == "table" then
            for _, pd in pairs(db.profiles) do
                if type(pd) == "table" then seed(pd.fonts) end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "blizzskin_reskin_master_split_v1",
    scope       = "global",
    description = "Split the old 'Reskin Blizzard Elements' master (customTooltips) into independent Reskin Popups and Menus + per-window reskins, seeding each from the old master value once so what is reskinned stays exactly the same.",
    body        = function(ctx)
        local db = ctx.db
        if not db then return end
        -- customTooltips is now tooltip-only, but at migration time still holds the
        -- OLD combined-master value, so seed the split-out keys from it once.
        local master = (db.customTooltips ~= false)
        -- Old game-menu/group-finder defaults ANDed in queue-popup state (nil
        -- queue popup counted as on), matching the live default formula.
        local queueNotFalse = (db.reskinQueuePopup ~= false)
        if db.reskinPopupsMenus == nil then db.reskinPopupsMenus = master end
        if db.reskinQueuePopup  == nil then db.reskinQueuePopup  = master end
        if db.reskinGreatVault  == nil then db.reskinGreatVault  = master end
        if db.reskinGameMenu    == nil then db.reskinGameMenu    = master and queueNotFalse end
        if db.reskinLFGMenu     == nil then db.reskinLFGMenu     = master and queueNotFalse end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "blizzskin_widget_bars_seed_v1",
    scope       = "global",
    description = "Seed the new Reskin Widget Bars toggle from existing chrome preferences: on only when Reskin Tooltips AND Reskin Popups and Menus are both on, so accounts that turned those off do not get newly skinned HUD bars.",
    body        = function(ctx)
        local db = ctx.db
        if not db then return end
        -- Registered AFTER the master-split migration on purpose: an account
        -- jumping many versions gets reskinPopupsMenus seeded first in the
        -- same pass, so this reads the settled value. Writes an explicit
        -- boolean both ways; the key is independent from here on (same
        -- contract as reskinPopupsMenus itself). Fresh installs never run
        -- this (genesis stamp) and keep nil = on, which matches both masters
        -- defaulting on.
        if db.reskinWidgetBars == nil then
            db.reskinWidgetBars = (db.customTooltips ~= false)
                and (db.reskinPopupsMenus ~= false)
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "texture_kringel_diamonds_to_blinkii_v1",
    scope       = "profile",
    description = "Rename the saved 'kringel-diamonds' bar texture value to its replacement 'blinkii-diamonds' across Unit Frames, Raid Frames, Nameplates, Resource Bars, and Damage Meters.",
    body = function(ctx)
        -- Dropdown value is the texture KEY string, stored under different fields
        -- per module (healthBarTexture, general.barTexture, castBar.texture, etc).
        -- "kringel-diamonds" appears only as a texture value, so a recursive swap
        -- catches every location.
        local addons = ctx.profile.addons
        if type(addons) ~= "table" then return end

        local function swap(t, depth)
            if type(t) ~= "table" or depth > 8 then return end
            for k, v in pairs(t) do
                if v == "kringel-diamonds" then
                    t[k] = "blinkii-diamonds"
                elseif type(v) == "table" then
                    swap(v, depth + 1)
                end
            end
        end

        local MODULES = {
            "EllesmereUIUnitFrames", "EllesmereUIRaidFrames", "EllesmereUINameplates",
            "EllesmereUIResourceBars", "EllesmereUIDamageMeters",
        }
        for _, name in ipairs(MODULES) do
            swap(addons[name], 1)
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "purge_anchor_debug_log_v1",
    scope       = "global",
    description = "Remove the temporary _anchorDebugLog table left in the central DB by the combat-reload anchor diagnostics.",
    body = function()
        if EllesmereUIDB then
            EllesmereUIDB._anchorDebugLog = nil
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "minimap_coords_mode_position_v1",
    scope       = "profile",
    description = "Convert the minimap 'Show Coordinates Below Map' toggle into coordsMode/coordsPosition dropdown values, preserving each user's current coordinate behavior.",
    body = function(ctx)
        -- Only profiles that have used the Minimap module migrate; fresh installs
        -- take the new defaults (always/topLeft). The addons key survives the
        -- logout default-strip even when every setting is default, so an
        -- all-default existing user still lands on hover (old behavior). Runs
        -- AFTER v66_basics_split_data, so pre-split data already lives here.
        local emm = ctx.profile.addons and ctx.profile.addons.EllesmereUIMinimap
        if type(emm) ~= "table" then return end
        local mm = emm.minimap
        if type(mm) ~= "table" then
            mm = {}
            emm.minimap = mm
        end
        if mm.coordsMode ~= nil then return end  -- already on the new keys
        if mm.coordsBelow then
            mm.coordsMode = "always"
            mm.coordsPosition = "belowMap"
        else
            mm.coordsMode = "hover"
            mm.coordsPosition = "topLeft"
            -- The X/Y nudge only applied in below-map mode; clear leftovers so
            -- they don't shift the newly position-aware hover coordinates.
            mm.coordsBelowOffsetX = nil
            mm.coordsBelowOffsetY = nil
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "minimap_clock_location_mode_v2",
    scope       = "profile",
    description = "Convert the minimap Clock Inside / Zone Inside toggles into clockMode/locationMode dropdown values (none/inside/edge). Elements hidden via the removed Show Blizzard Elements Zone/Clock checkboxes become 'none'. Replaces the never-shipped _v1 (deleted).",
    body = function(ctx)
        -- Same gate as minimap_coords_mode_position_v1; fresh installs take the new
        -- defaults (inside/inside). Data is default-stripped, so absent keys mean
        -- old defaults: showClock ON, hideZoneText OFF, clockInside ON, zoneInside OFF.
        local emm = ctx.profile.addons and ctx.profile.addons.EllesmereUIMinimap
        if type(emm) ~= "table" then return end
        local mm = emm.minimap
        if type(mm) ~= "table" then
            mm = {}
            emm.minimap = mm
        end
        -- Hidden via the removed Show Blizzard Elements checkboxes wins over any
        -- already-stamped mode.
        if mm.showClock == false then
            mm.clockMode = "none"
        elseif mm.clockMode == nil then
            mm.clockMode = (mm.clockInside == false) and "edge" or "inside"
        end
        if mm.hideZoneText == true then
            mm.locationMode = "none"
        elseif mm.locationMode == nil then
            mm.locationMode = mm.zoneInside and "inside" or "edge"
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "minimap_omnium_folio_mode_v1",
    scope       = "profile",
    description = "Convert the minimap Show Omnium Folio toggle into the omniumFolioMode dropdown (never/hover/always), preserving each user's current visibility.",
    body = function(ctx)
        -- Same gate as the other minimap mode migrations; fresh installs take the
        -- new default (always). Data is default-stripped, so only an explicit
        -- showOmniumFolio == false is ever present (default was ON).
        local emm = ctx.profile.addons and ctx.profile.addons.EllesmereUIMinimap
        if type(emm) ~= "table" then return end
        local mm = emm.minimap
        if type(mm) ~= "table" then
            mm = {}
            emm.minimap = mm
        end
        if mm.omniumFolioMode == nil then
            mm.omniumFolioMode = (mm.showOmniumFolio == false) and "never" or "always"
        end
    end,
})

-------------------------------------------------------------------------------
--  CDM per-spell settings: tiered-store shape transform
--
--  OLD: barSpells[barKey].spellSettings[sid], bar-scoped -- a spell moved to
--  another bar lost its settings and left an orphan; plus
--  barSpells[barKey]._syncIconSettings (Sync All Bar Buttons stamped one spell's
--  block onto every other spell on the bar).
--
--  NEW: specProf.spellSettingsCD[sid]/.spellSettingsBuff[sid] are per-spell,
--  family-scoped, travel with the spell across bars; barSpells[barKey].barSettings
--  is the per-spec "Apply to Bar" tier (seeded from synced bars); bd.barSpellSettings
--  (profile-level, NOT written here) is "Apply to Bar (All Specs)" and starts empty.
--
--  Faithfulness (nothing changes visually): entries move only when the spell is
--  CURRENTLY assigned to the bar the entry lives on, or not visibly assigned
--  anywhere (hidden spells keep styling for their return); orphans for spells now
--  owned by a DIFFERENT bar are dropped (that spell renders default today, so
--  adopting the orphan would change it); synced bars promote their uniform block
--  to barSettings and drop matching per-spell copies, while a divergent copy is
--  kept as an override with explicit `false` fillers for any seed key it lacks
--  (false is render-equivalent to nil) so the bar tier can't bleed through.
--
--  Shared with profile import so old-format strings transform immediately; the
--  registered migration also covers them next reload (both idempotent).
-------------------------------------------------------------------------------
local function CdmFlatSettingsEqual(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k, v in pairs(b) do if a[k] ~= v then return false end end
    return true
end

-- Classifies a barSpells bucket key into its settings-family store key.
-- Mirrors the runtime rule (ns.SettingsFamilyKey): only barType "buffs" (and the
-- default "buffs" bar) are buff-family; custom_buff and the ghost bar are not.
-- Stale buckets for deleted bars fall back to a key heuristic -- a miss is inert
-- (entries are orphan candidates at most).
local function CdmBarFamilyKey(barKey, barsCfg)
    if barKey == "buffs" then return "spellSettingsBuff" end
    if barKey == "__ghost_cd" then return "spellSettingsCD" end
    if type(barsCfg) == "table" then
        for _, b in ipairs(barsCfg) do
            if type(b) == "table" and b.key == barKey then
                return (b.barType == "buffs") and "spellSettingsBuff" or "spellSettingsCD"
            end
        end
    end
    if type(barKey) == "string" and barKey:find("buff", 1, true) then
        return "spellSettingsBuff"
    end
    return "spellSettingsCD"
end

function EllesmereUI.MigrateCdmSpellSettingsShape(specProf, barsCfg)
    if type(specProf) ~= "table" then return end
    local barSpells = specProf.barSpells
    if type(barSpells) ~= "table" then return end

    -- Pass 0: visible assignment map per family. Ghost-bar assignments do NOT
    -- count as visible, so a hidden spell's orphaned entry still migrates and
    -- un-hiding restores its styling on any bar.
    local visibleAssign = { spellSettingsCD = {}, spellSettingsBuff = {} }
    for barKey, bs in pairs(barSpells) do
        if barKey ~= "__ghost_cd" and type(bs) == "table"
           and type(bs.assignedSpells) == "table" then
            local famKey = CdmBarFamilyKey(barKey, barsCfg)
            for _, sid in ipairs(bs.assignedSpells) do
                if type(sid) == "number" and sid ~= 0 then
                    visibleAssign[famKey][sid] = barKey
                end
            end
        end
    end

    -- Pass 1: relocate entries whose spell is assigned to the bar the entry
    -- lives on. Pass 2: adopt entries for spells not visibly assigned anywhere.
    for pass = 1, 2 do
        for barKey, bs in pairs(barSpells) do
            local old = type(bs) == "table" and bs.spellSettings
            if type(old) == "table" then
                local famKey = CdmBarFamilyKey(barKey, barsCfg)
                local assign = visibleAssign[famKey]
                for sid, entry in pairs(old) do
                    if type(entry) ~= "table" or next(entry) == nil then
                        old[sid] = nil
                    else
                        local takeIt
                        if pass == 1 then
                            takeIt = (assign[sid] == barKey)
                        else
                            takeIt = (assign[sid] == nil)
                        end
                        if takeIt then
                            local store = specProf[famKey]
                            if not store then store = {}; specProf[famKey] = store end
                            if store[sid] == nil then store[sid] = entry end
                            old[sid] = nil
                        end
                    end
                end
            end
        end
    end

    -- Pass 3: promote synced bars to the bar tier, then clear the flag and
    -- drop whatever old-shape residue remains (stale different-bar orphans).
    for barKey, bs in pairs(barSpells) do
        if type(bs) == "table" then
            if bs._syncIconSettings == true and type(bs.assignedSpells) == "table"
               and type(bs.barSettings) ~= "table" then
                local famKey = CdmBarFamilyKey(barKey, barsCfg)
                local store = specProf[famKey]
                local seed
                if store then
                    for _, sid in ipairs(bs.assignedSpells) do
                        local e = store[sid]
                        if type(e) == "table" and next(e) ~= nil then seed = e; break end
                    end
                end
                if seed then
                    local copy = {}
                    for k, v in pairs(seed) do copy[k] = v end
                    bs.barSettings = copy
                    for _, sid in ipairs(bs.assignedSpells) do
                        local e = store[sid]
                        if type(e) == "table" then
                            if CdmFlatSettingsEqual(e, copy) then
                                store[sid] = nil
                            else
                                -- Divergent override: block seed keys it lacks
                                -- so the new bar tier can't bleed through.
                                for k in pairs(copy) do
                                    if e[k] == nil then e[k] = false end
                                end
                            end
                        end
                    end
                end
            end
            bs._syncIconSettings = nil
            if type(bs.spellSettings) == "table" then
                bs.spellSettings = nil
            end
        end
    end
end

EllesmereUI.RegisterMigration({
    id          = "cdm_spell_settings_tiers_v1",
    scope       = "specProfile",
    description = "Move CDM per-spell icon settings from per-bar spellSettings into per-spec family stores (settings now travel with the spell across bars), and promote Sync All Bar Buttons bars into bar-level Apply-to-Bar settings.",
    body = function(ctx)
        local prof = EllesmereUIDB.profiles and EllesmereUIDB.profiles[ctx.profileName]
        local cdm = prof and prof.addons and prof.addons.EllesmereUICooldownManager
        local barsCfg = cdm and cdm.cdmBars and cdm.cdmBars.bars
        EllesmereUI.MigrateCdmSpellSettingsShape(ctx.specProfile, barsCfg)
    end,
})

-- Relocates HOSTED-buff per-spell settings from the CD family store to the BUFF family
-- store. Hosted buffs (a buff on a CD/utility bar) used to resolve settings through the
-- host bar's family key (CD); they now resolve the frame-keyed BUFF store, so the same
-- spellID's cooldown icon holds independent settings -- without the move, hosted-buff
-- settings silently stop applying. Idempotent: moves only while a CD-store entry exists
-- for a flagged id, never overwriting keys already in the BUFF entry (a cooldown twin
-- under the same id moves too: unsplittable in the old shared-entry shape).
-- assignedSpells conversion (plain id -> hosted marker) is NOT done here: it needs live
-- viewer/catalog data to tell buff and cooldown forms apart, so the options panel
-- normalizes it lazily (EnsureAssignedSpells).
function EllesmereUI.MigrateCdmHostedBuffSettings(specProf)
    if type(specProf) ~= "table" or type(specProf.barSpells) ~= "table" then return end
    local stCD = specProf.spellSettingsCD
    if type(stCD) ~= "table" then return end
    for _, sd in pairs(specProf.barSpells) do
        local hosted = type(sd) == "table" and sd.hostedBuffSpellIDs
        if type(hosted) == "table" then
            for hsid in pairs(hosted) do
                local e = stCD[hsid]
                if type(e) == "table" then
                    local stBuff = specProf.spellSettingsBuff
                    if type(stBuff) ~= "table" then
                        stBuff = {}
                        specProf.spellSettingsBuff = stBuff
                    end
                    local tgt = stBuff[hsid]
                    if type(tgt) ~= "table" then
                        stBuff[hsid] = e
                    else
                        for k, v in pairs(e) do
                            if tgt[k] == nil then tgt[k] = v end
                        end
                    end
                    stCD[hsid] = nil
                end
            end
        end
    end
end

EllesmereUI.RegisterMigration({
    id          = "cdm_hosted_buff_settings_v1",
    scope       = "specProfile",
    description = "Move hosted-buff per-spell icon settings from the CD family store to the BUFF family store (hosted buffs now share the buff-family settings entry with the buffs bar, independent of the same spell's cooldown icon).",
    body = function(ctx)
        EllesmereUI.MigrateCdmHostedBuffSettings(ctx.specProfile)
    end,
})

-- Converts the per-bar "Custom Active State Decimals" (bd.faDecimals*) into the
-- per-spell Threshold Text settings that replaced it: old toggle drove a
-- 1-decimal countdown (+ optional color) on custom/preset icons' hardcoded
-- timers; new model stores Threshold Seconds/Decimals/Color per spell. Every
-- custom spell/item on an opted-in bar is stamped to render as before:
--  * cd/utility bars: item presets and custom/racial spells stamp the
--    profile-level customActiveStates entry (menu + Fake-Active engine read it).
--    Trinket SLOT presets key off the EQUIPPED item at runtime, stamped only
--    when the inventory API already answers (best effort).
--  * buff-family bars: custom buffs (cast-timer entries / tagged custom ids)
--    stamp the spec BUFF family store; Blizzard-tracked buffs are not stamped
--    (never covered by the old toggle).
-- Old bd.faDecimals* keys are consumed in the same pass. Shared with profile
-- import so old-format strings transform immediately.
function EllesmereUI.MigrateCdmThresholdText(cdm, specProfiles)
    local barsCfg = cdm and cdm.cdmBars and cdm.cdmBars.bars
    if type(barsCfg) ~= "table" then return end
    for _, bd in ipairs(barsCfg) do
        if type(bd) == "table" then
            local thr = tonumber(bd.faDecimalsThreshold) or 5
            if thr > 59 then thr = 59 end
            if bd.faDecimals == true and thr > 0 and bd.key then
                local colorOn = bd.faDecimalsColorEnabled == true
                local cr = bd.faDecimalsColorR or 1
                local cg = bd.faDecimalsColorG or 0.2
                local cb = bd.faDecimalsColorB or 0.2
                local isBuffFam = (bd.barType == "buffs") or (bd.key == "buffs")
                local function Stamp(e)
                    if type(e) ~= "table" then return end
                    e.thresholdSeconds = thr
                    e.thresholdDecimals = true
                    if colorOn then
                        e.thresholdColorEnabled = true
                        e.thresholdColorR = cr
                        e.thresholdColorG = cg
                        e.thresholdColorB = cb
                    end
                end
                local function StampCas(key)
                    if type(cdm.customActiveStates) ~= "table" then
                        cdm.customActiveStates = {}
                    end
                    local e = cdm.customActiveStates[key]
                    if type(e) ~= "table" then
                        e = {}
                        cdm.customActiveStates[key] = e
                    end
                    Stamp(e)
                end
                if type(specProfiles) == "table" then
                    for _, specProf in pairs(specProfiles) do
                        local bs = type(specProf) == "table"
                            and type(specProf.barSpells) == "table"
                            and specProf.barSpells[bd.key]
                        local assigned = type(bs) == "table" and bs.assignedSpells
                        if type(assigned) == "table" then
                            for _, sid in ipairs(assigned) do
                                if type(sid) == "number" then
                                    if isBuffFam then
                                        -- Custom buffs: cast-timer entries (stored
                                        -- duration) and tagged custom ids.
                                        if sid > 0 and ((type(bs.spellDurations) == "table"
                                                and (tonumber(bs.spellDurations[sid]) or 0) > 0)
                                            or (type(bs.customSpellIDs) == "table"
                                                and bs.customSpellIDs[sid])) then
                                            local st = specProf.spellSettingsBuff
                                            if type(st) ~= "table" then
                                                st = {}
                                                specProf.spellSettingsBuff = st
                                            end
                                            local e = st[sid]
                                            if type(e) ~= "table" then
                                                e = {}
                                                st[sid] = e
                                            end
                                            Stamp(e)
                                        end
                                    elseif sid <= -2000000000 then
                                        -- Hosted-buff marker: a real Blizzard buff,
                                        -- never covered by the old toggle.
                                    elseif sid == -13 or sid == -14 then
                                        local ok, itemID = pcall(GetInventoryItemID, "player", -sid)
                                        if ok and itemID then StampCas(-itemID) end
                                    elseif sid < 0 then
                                        StampCas(sid)
                                    elseif (type(bs.customSpellIDs) == "table" and bs.customSpellIDs[sid])
                                        or (type(cdm.customActiveStates) == "table"
                                            and type(cdm.customActiveStates[sid]) == "table"
                                            and (tonumber(cdm.customActiveStates[sid].duration) or 0) > 0) then
                                        -- Tagged custom ids, plus racials/injected
                                        -- spells already carrying a user-defined
                                        -- active state.
                                        StampCas(sid)
                                    end
                                end
                            end
                        end
                    end
                end
            end
            bd.faDecimals = nil
            bd.faDecimalsThreshold = nil
            bd.faDecimalsColorEnabled = nil
            bd.faDecimalsColorR = nil
            bd.faDecimalsColorG = nil
            bd.faDecimalsColorB = nil
        end
    end
end

EllesmereUI.RegisterMigration({
    id          = "cdm_threshold_text_v1",
    scope       = "global",
    description = "Replace the per-bar Custom Active State Decimals with per-spell Threshold Text: opted-in bars' custom spell/item members get per-spell Threshold Seconds/Decimals (+ Color) stamps, and the old bar keys are removed.",
    body = function(ctx)
        local db = ctx.db
        if not db or type(db.profiles) ~= "table" then return end
        local saProfiles = db.spellAssignments and db.spellAssignments.profiles
        for profName, profData in pairs(db.profiles) do
            local cdm = type(profData) == "table" and type(profData.addons) == "table"
                and profData.addons.EllesmereUICooldownManager
            if type(cdm) == "table" then
                local bucket = type(saProfiles) == "table" and saProfiles[profName]
                local sp = type(bucket) == "table" and bucket.specProfiles or nil
                EllesmereUI.MigrateCdmThresholdText(cdm, sp)
            end
        end
    end,
})

-- ReconcileBuffDisplayOrder auto-resyncs the default buffs bar's displayed order
-- (sd.buffDisplayOrder) to Blizzard's current viewer order unless
-- sd._buffDisplayOrderUserModified is set (only options drag-reorder writes that
-- flag). Before the flag existed, buffDisplayOrder was created solely by a
-- manual drag, so every pre-existing stable-key array IS hand-arranged: stamp
-- the flag so the first live reconcile preserves it instead of Blizzard-sorting.
-- Numeric-format legacy arrays are skipped -- reconcile discards that format
-- outright, so there's no order to preserve. Shared with profile import so
-- orders exported from older builds stay protected.
function EllesmereUI.MigrateCdmBuffOrderUserFlag(specProf)
    local bs = type(specProf) == "table" and type(specProf.barSpells) == "table"
        and specProf.barSpells.buffs
    if type(bs) ~= "table" then return end
    if type(bs.buffDisplayOrder) == "table" and type(bs.buffDisplayOrder[1]) == "string" then
        bs._buffDisplayOrderUserModified = true
    end
end

EllesmereUI.RegisterMigration({
    id          = "cdm_buff_order_user_flag_v1",
    scope       = "specProfile",
    description = "Protect pre-existing manually-arranged Tracked Buffs orders from the live-path Blizzard-order resync by stamping _buffDisplayOrderUserModified on every stable-key buffDisplayOrder.",
    body = function(ctx)
        EllesmereUI.MigrateCdmBuffOrderUserFlag(ctx.specProfile)
    end,
})

-- M+ Timer Enemy Forces bar shared barTexture/barBgTexture with the main timer
-- bar; it now has its own enemyBarTexture/enemyBarBgTexture. Seeds the new keys
-- from the old shared ones on every existing profile so Forces looks unchanged;
-- fresh installs inherit the "none" default. Runs once, only seeds when the new
-- key is unset, so a later reset is respected.
EllesmereUI.RegisterMigration({
    id          = "mythictimer_split_forces_bar_texture_v1",
    scope       = "global",
    description = "Give the M+ Timer Forces bar its own texture keys, seeded from the shared bar texture so existing users' Forces bar is unchanged.",
    body = function(ctx)
        local db = ctx.db
        if not db or not db.profiles then return end
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" and type(profData.addons) == "table" then
                local mt = profData.addons.EllesmereUIMythicTimer
                if type(mt) == "table" then
                    if mt.enemyBarTexture == nil and mt.barTexture ~= nil then
                        mt.enemyBarTexture = mt.barTexture
                    end
                    if mt.enemyBarBgTexture == nil and mt.barBgTexture ~= nil then
                        mt.enemyBarBgTexture = mt.barBgTexture
                    end
                end
            end
        end
    end,
})

EllesmereUI.RegisterMigration({
    id          = "uf_clear_stale_attached_power_border_v1",
    scope       = "profile",
    description = "Zero stale powerBorderSize on attached power bars so the new attached divider does not appear uninvited for users who set a border size while detached and later reattached.",
    body = function(ctx)
        -- Border Size slider was disabled while attached, so a stored size > 0 with
        -- an attached position is always a leftover from a detached phase, never a
        -- divider the user asked for; clear to default (0=off). Positions other
        -- than above/below are untouched (detached keeps its full border; "none"
        -- renders nothing either way).
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if type(uf) ~= "table" then return end
        -- Units whose powerPosition DEFAULT is attached ("below"): a missing key
        -- still means attached. Mini frames default to "none" (missing = no border).
        local attachedDefault = { player = true, target = true, focus = true, boss = true }
        for unitKey, s in pairs(uf) do
            if type(s) == "table"
                and type(s.powerBorderSize) == "number" and s.powerBorderSize > 0 then
                local pos = s.powerPosition
                if pos == nil and attachedDefault[unitKey] then pos = "below" end
                if pos == "above" or pos == "below" then
                    s.powerBorderSize = nil
                end
            end
        end
    end,
})

-- Shared body: converts collided-buff cooldownID claims (bs.assignedBuffCdIDs, an
-- unordered side-table) into cd-claim markers inside assignedSpells. Idempotent:
-- assignedBuffCdIDs cleared after migrating. Also called at profile-import time
-- so old export strings keep their claims. Mirrors ns.CD_CLAIM_MARKER_BASE /
-- ns.CdClaimMarker in the CDM addon (-(3000000000 + cooldownID)); inlined rather
-- than called because CDM loads AFTER the login migration runs.
function EllesmereUI.MigrateCdmBuffCdClaims(specProf)
    local CD_CLAIM_MARKER_BASE = 3000000000
    local barSpells = type(specProf) == "table" and specProf.barSpells
    if type(barSpells) ~= "table" then return end
    for _, bs in pairs(barSpells) do
        if type(bs) == "table" and type(bs.assignedBuffCdIDs) == "table"
           and next(bs.assignedBuffCdIDs) then
            if not bs.assignedSpells then bs.assignedSpells = {} end
            -- Dedup against any marker already present (e.g. an interrupted run).
            local present = {}
            for _, id in ipairs(bs.assignedSpells) do
                if type(id) == "number" and id <= -CD_CLAIM_MARKER_BASE then
                    present[-id - CD_CLAIM_MARKER_BASE] = true
                end
            end
            for cdID in pairs(bs.assignedBuffCdIDs) do
                if type(cdID) == "number" and not present[cdID] then
                    bs.assignedSpells[#bs.assignedSpells + 1] = -(CD_CLAIM_MARKER_BASE + cdID)
                end
            end
            bs.assignedBuffCdIDs = nil
        end
    end
end

EllesmereUI.RegisterMigration({
    id          = "cdm_buff_cd_claim_markers",
    scope       = "specProfile",
    description = "Convert collided-buff cooldownID claims (bs.assignedBuffCdIDs, a side-table with no order) into cd-claim markers stored inside assignedSpells, so a claimed slot gets a real position and can be drag-reordered like any other tracked buff.",
    body = function(ctx)
        EllesmereUI.MigrateCdmBuffCdClaims(ctx.specProfile)
    end,
})

EllesmereUI.RegisterMigration({
    id          = "qol_movement_alert_precision_normalize_v2",
    scope       = "profile",
    description = "Normalize Movement Alert precision to a clean 0 or 1. A legacy numeric-input control could leave a non-binary value -- the string \"1\", or a stored -0 -- that the Show Decimal toggle mishandled and that built an invalid \"%.-0f\" format string. Normalized unconditionally (no type guard) because -0 is a number, so the earlier number-only guard skipped it. Positive -> 1 (decimals on); zero/negative/garbage -> 0 (off).",
    body = function(ctx)
        local qol = ctx.profile.addons and ctx.profile.addons.EllesmereUIQoL
        local ma = qol and qol.movementAlert
        if type(ma) ~= "table" or ma.precision == nil then return end
        ma.precision = (tonumber(ma.precision) or 1) > 0 and 1 or 0
    end,
})

-- Loot Roll Frame: a rolled row used to stay for its result only while Show
-- Winner or Show Roll List was on. Hide Row decides that now, and stays
-- until the roll ends by default. A profile with both results off keeps its
-- rows hiding as soon as you pick. GLOBAL with per-profile stamps: the
-- default After the Roll Ends is stripped at logout, so a profile run later
-- (a fresh install's first one) would read a deliberate choice as unset. A
-- fresh install stamps and never runs it. Nor does a profile imported
-- later: an older string with both results off gets After the Roll Ends.
EllesmereUI.RegisterMigration({
    id          = "qol_loot_rolls_hide_row_v1",
    scope       = "global",
    description = "Set the Loot Roll Frame's Hide Row to On Any Pick where Show Winner and Show Roll List are both off, so rolled rows still hide at once.",
    body        = function(ctx)
        local ID = "qol_loot_rolls_hide_row_v1"
        local db = ctx.db
        if not (db and type(db.profiles) == "table" and next(db.profiles)) then return end
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" then
                local stamps = profData._migrations
                if type(stamps) ~= "table" then
                    stamps = {}
                    profData._migrations = stamps
                end
                if not stamps[ID] then
                    local qol = type(profData.addons) == "table" and profData.addons.EllesmereUIQoL
                    local lr = type(qol) == "table" and qol.lootRolls
                    if type(lr) == "table" and lr.hideRow == nil
                       and lr.showWinner == false and lr.showRollList == false then
                        lr.hideRow = "pick"
                    end
                    stamps[ID] = true
                end
            end
        end
    end,
})

--------------------------------------------------------------------------------
--  AuraBuff Reminders: Talent Reminders are kept per spec (owner 2026-11-17).
--  A reminder that names its class but no spec (a class-tree talent, or one
--  saved before its tree was known) applied to every spec of its class:
--  SplitTalentReminders puts one copy per retail spec of that class in its
--  place, so every spec keeps the reminder it had. A copy the list already
--  holds (same spec, talent, zones and Not Needed choice) is not added twice.
--  A reminder with no class (saved before reminders knew their class) stays:
--  the runtime names its class once a character knows the talent, then splits
--  it. Copies carry talentSource = "spec", which an older version reads too.
--  Static spec data only (EllesmereUI._SPEC_DATA): migrations run before the
--  game's spec APIs can be trusted. Called by the migration below and by the
--  Talent Reminders runtime (listed in the AuraBuff Reminders guard).
--------------------------------------------------------------------------------
do
    local specsOf
    local function SpecsOf(class)
        if not specsOf then
            specsOf = {}
            for _, c in ipairs(EllesmereUI._SPEC_DATA or {}) do
                local ids = {}
                for j = 1, #c.specs do ids[j] = c.specs[j].id end
                specsOf[c.class] = ids
            end
        end
        return specsOf[class]
    end

    -- A set's keys, sorted and joined (an activity set of a reminder).
    local function SetText(set)
        local ks = {}
        if type(set) == "table" then
            for k, v in pairs(set) do
                if v then ks[#ks + 1] = tostring(k) end
            end
        end
        table.sort(ks)
        return table.concat(ks, ",")
    end
    local function CopySet(set)
        local c = {}
        for k, v in pairs(set) do c[k] = v end
        return c
    end

    -- A reminder's identity for one spec: talent, zones (in any order), its
    -- activities, and where its Not Needed reminder shows (the old checkbox
    -- read as the runtime does, or its activities).
    local function Key(r, specID)
        local zs = {}
        if type(r.zoneNames) == "table" and #r.zoneNames > 0 then
            for i = 1, #r.zoneNames do zs[i] = tostring(r.zoneNames[i]) end
        elseif r.zoneName then
            zs[1] = tostring(r.zoneName)
        end
        table.sort(zs)
        local mode = r.notNeededMode or (r.showNotNeeded and "season" or "never")
        return tostring(specID) .. "|" .. tostring(r.spellID) .. "|" .. tostring(mode) .. "|" .. table.concat(zs, ",")
            .. "|" .. SetText(r.acts) .. "|" .. SetText(r.notNeededActs)
    end

    --- Splits every class-wide reminder of `list` in place into one reminder
    --- per spec of its class. Returns true when the list changed.
    function EllesmereUI.SplitTalentReminders(list)
        if type(list) ~= "table" then return false end
        local seen = {}
        for _, r in ipairs(list) do
            if type(r) == "table" and r.specID then seen[Key(r, r.specID)] = true end
        end
        local out, changed = {}, false
        for _, r in ipairs(list) do
            local specs = type(r) == "table" and r.specID == nil and type(r.class) == "string" and SpecsOf(r.class)
            if specs and #specs > 0 then
                changed = true
                for _, specID in ipairs(specs) do
                    local k = Key(r, specID)
                    if not seen[k] then
                        seen[k] = true
                        local c = {}
                        for f, v in pairs(r) do c[f] = v end
                        if type(r.zoneNames) == "table" then
                            local zs = {}
                            for i = 1, #r.zoneNames do zs[i] = r.zoneNames[i] end
                            c.zoneNames = zs
                        end
                        -- Each copy its own sets: an edit of one spec's reminder
                        -- must not change another's.
                        if type(r.acts) == "table" then c.acts = CopySet(r.acts) end
                        if type(r.notNeededActs) == "table" then c.notNeededActs = CopySet(r.notNeededActs) end
                        c.specID = specID
                        c.talentSource = "spec"
                        out[#out + 1] = c
                    end
                end
            else
                out[#out + 1] = r
            end
        end
        if changed then
            for i = #list, 1, -1 do list[i] = nil end
            for i = 1, #out do list[i] = out[i] end
        end
        return changed
    end
end

EllesmereUI.RegisterMigration({
    id          = "abr_talent_reminders_per_spec_v1",
    scope       = "profile",
    description = "AuraBuff Reminders: every Talent Reminder saved for a whole class becomes one reminder per spec of that class, so each spec keeps what it had (owner 2026-11-17).",
    body = function(ctx)
        -- Idempotent: a split list holds no class-wide reminder.
        local abr = ctx.profile.addons and ctx.profile.addons.EllesmereUIAuraBuffReminders
        if type(abr) ~= "table" then return end
        EllesmereUI.SplitTalentReminders(abr.talentReminders)
    end,
})

-- WoW Forever Self Buffs got their own Where to Show, sound and imbue toggle, seeded from the shared ones.
-- Once only: data that already has selfWhereToShow was split, by this or by the page (its Where to Show
-- dropdown writes it on build), so a first-session edit is never overwritten.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "abr_forever_self_buffs_split_v1",
    scope       = "profile",
    description = "AuraBuff Reminders (WoW Forever): Self Buffs start with the Where to Show and sound the Forever section had, and Weapon Imbues with its weapon toggle.",
    body = function(ctx)
        local abr = ctx.profile.addons and ctx.profile.addons.EllesmereUIAuraBuffReminders
        local fo = type(abr) == "table" and abr.forever
        if type(fo) ~= "table" then return end
        if fo.selfWhereToShow ~= nil then return end
        fo.selfWhereToShow = type(fo.whereToShow) == "table" and CopyTable(fo.whereToShow) or {}
        if fo.selfSound == nil then fo.selfSound = fo.sectionSound end
        if fo.weaponImbue == nil then fo.weaponImbue = fo.weapon == true end
    end,
})
end

-- Not in a standalone build: EllesmereUI_Lite.lua runs its pass (_RunStandaloneMigrations
-- above), and the two repairs below, which run at every login, are not for its data.
local migrationFrame = CreateFrame("Frame")
if not STANDALONE then migrationFrame:RegisterEvent("ADDON_LOADED") end
migrationFrame:SetScript("OnEvent", function(self, event, addonName)
    if addonName ~= "EllesmereUI" then return end
    self:UnregisterEvent("ADDON_LOADED")

    ---------------------------------------------------------------------------
    --  Boot sequence (runs at parent ADDON_LOADED, before child addons init).
    --  RunRegisteredMigrations walks every registered migration, iterating the
    --  right scope (global/profile/specProfile), pcall-wrapping each body and
    --  stamping per-scope flags on success.
    ---------------------------------------------------------------------------
    EllesmereUI.RunRegisteredMigrations()

    -- DM fontSize split into leftFontSize + rightFontSize. DeepMergeDefaults fills
    -- the new keys with 11 before the runtime fallback (c.leftFontSize or
    -- c.fontSize or 11) can reach the old value, losing a changed fontSize: copy
    -- it forward before the defaults merge overwrites it.
    if EllesmereUIDB and EllesmereUIDB.profiles then
        for _, profData in pairs(EllesmereUIDB.profiles) do
            local dm = profData.addons
                and profData.addons.EllesmereUIDamageMeters
                and profData.addons.EllesmereUIDamageMeters.dm
            if dm and dm.fontSize and dm.fontSize ~= 11 then
                if dm.leftFontSize == nil then dm.leftFontSize = dm.fontSize end
                if dm.rightFontSize == nil then dm.rightFontSize = dm.fontSize end
            end
        end
    end

    -- Unconditional ghost buff purge: catches imported profiles that
    -- bypass migration flags. Cheap scan, runs once at login.
    if EllesmereUIDB and EllesmereUIDB.profiles then
        for _, profData in pairs(EllesmereUIDB.profiles) do
            local bars = profData.addons
                and profData.addons.EllesmereUICooldownManager
                and profData.addons.EllesmereUICooldownManager.cdmBars
                and profData.addons.EllesmereUICooldownManager.cdmBars.bars
            if bars then
                for i = #bars, 1, -1 do
                    if bars[i].key == "__ghost_buffs" then
                        table.remove(bars, i)
                    end
                end
            end
        end
        for _, specData in ipairs(CollectSpecProfiles(EllesmereUIDB.spellAssignments)) do
            if specData.barSpells then
                specData.barSpells["__ghost_buffs"] = nil
            end
        end
    end

end)

--------------------------------------------------------------------------------
--  RESOURCE BARS: Simple/Advanced -> Spec Overrides migration
--
--  Retires the RB Advanced per-spec mode (advancedSpecs copy-on-unsync sections)
--  and per-spec bar enables (health/primary/secondary .disabledSpecs), turning
--  them into Spec Overrides groups + entries: one card per advanced spec (spec
--  name, class icon) holding one entry per section whose copy DIFFERS from
--  Simple (only differing leaf keys become overrides), plus one card per
--  per-spec enable ("Class Resource"/"Power Bar"/"Health Bar") for specs
--  disabled via the Simple disabledSpecs picker. Threshold data (thresholdSpecs/
--  tickValues/thresholdFormMode) is NEVER diffed into overrides: differing
--  threshold entries are retargeted to the spec and merged into the Simple list
--  instead (natively per-spec via entry.specIDs), preserving resolution
--  behavior. Raw advanced data survives in rb.advancedSpecsBackup for cleanup.
--
--  CRITICAL BASIS: stored profile tables are SPARSE (Lite defaults merge at
--  NewDB time, not persisted) while unsync copies are FAT snapshots of the
--  merged runtime table, so ALL comparisons run over DEFAULTS-MERGED effective
--  values -- raw-table diffs would mis-classify real edits as drift and strip
--  runtime-injected defaults. That needs the RB DEFAULTS table, so this runs
--  from Resource Bars' OnInitialize (exports EllesmereUI._RBSectionDefaults,
--  then walks every stored profile) AND directly on imported profile data, both
--  self-guarded by a flag on the RB profile table (idempotent). With no
--  defaults available (RB disabled) it's a no-op WITHOUT stamping the flag, so
--  it runs when RB loads.
--------------------------------------------------------------------------------
do
    local PS, FS = "\30", "\31"
    local NIL_SENT = "__SPECOV_NIL__"
    local RB_FOLDER = "EllesmereUIResourceBars"
    local RB_PAGE = "Class, Power and Health Bars"

    -- Static spec map: migration bodies must not call live game APIs.
    local SPEC_INFO = {
        [62]={"Arcane","MAGE"},[63]={"Fire","MAGE"},[64]={"Frost","MAGE"},
        [65]={"Holy","PALADIN"},[66]={"Protection","PALADIN"},[70]={"Retribution","PALADIN"},
        [71]={"Arms","WARRIOR"},[72]={"Fury","WARRIOR"},[73]={"Protection","WARRIOR"},
        [102]={"Balance","DRUID"},[103]={"Feral","DRUID"},[104]={"Guardian","DRUID"},[105]={"Restoration","DRUID"},
        [250]={"Blood","DEATHKNIGHT"},[251]={"Frost","DEATHKNIGHT"},[252]={"Unholy","DEATHKNIGHT"},
        [253]={"Beast Mastery","HUNTER"},[254]={"Marksmanship","HUNTER"},[255]={"Survival","HUNTER"},
        [256]={"Discipline","PRIEST"},[257]={"Holy","PRIEST"},[258]={"Shadow","PRIEST"},
        [259]={"Assassination","ROGUE"},[260]={"Outlaw","ROGUE"},[261]={"Subtlety","ROGUE"},
        [262]={"Elemental","SHAMAN"},[263]={"Enhancement","SHAMAN"},[264]={"Restoration","SHAMAN"},
        [265]={"Affliction","WARLOCK"},[266]={"Demonology","WARLOCK"},[267]={"Destruction","WARLOCK"},
        [268]={"Brewmaster","MONK"},[269]={"Windwalker","MONK"},[270]={"Mistweaver","MONK"},
        [577]={"Havoc","DEMONHUNTER"},[581]={"Vengeance","DEMONHUNTER"},[1480]={"Devourer","DEMONHUNTER"},
        [1467]={"Devastation","EVOKER"},[1468]={"Preservation","EVOKER"},[1473]={"Augmentation","EVOKER"},
    }
    local CLASS_TITLE = {
        WARRIOR="Warrior", PALADIN="Paladin", HUNTER="Hunter", ROGUE="Rogue",
        PRIEST="Priest", DEATHKNIGHT="Death Knight", SHAMAN="Shaman", MAGE="Mage",
        WARLOCK="Warlock", MONK="Monk", DRUID="Druid", DEMONHUNTER="Demon Hunter",
        EVOKER="Evoker",
    }

    local RB_SECTIONS = {
        { key = "secondary", label = "Class Resource", enableLabel = "Show Class Resource" },
        { key = "primary",   label = "Power Bar",      enableLabel = "Show Power Bar" },
        -- health is OPT-IN at runtime (`hp.enabled and ...`; nil = hidden),
        -- unlike power/secondary (`enabled ~= false`; nil = shown).
        { key = "health",    label = "Health Bar",     enableLabel = "Show Health Bar", optIn = true },
    }

    -- Effective "is this section's bar shown" for a config table, matching
    -- each section's runtime truthiness over the DEFAULTS-MERGED value, with
    -- the per-spec disabledSpecs filter folded in when a spec is given.
    local function SectionEff(sec, t, defs, specID)
        local en = t.enabled
        if en == nil then en = defs and defs.enabled end
        local eff
        if sec.optIn then
            eff = en and true or false
        else
            eff = en ~= false
        end
        if eff and specID and type(t.disabledSpecs) == "table" and t.disabledSpecs[specID] then
            eff = false
        end
        return eff
    end

    -- Threshold-system keys are never diffed into overrides; disabledSpecs
    -- and enabled are folded into effective enables (SectionEff) instead.
    local RB_SKIP_KEYS = {
        thresholdSpecs = true, tickValues = true, thresholdFormMode = true,
        disabledSpecs = true, enabled = true,
    }

    local DeepCopyT = EllesmereUI.Lite.DeepCopy

    local function DeepEq(a, b)
        if a == b then return true end
        if type(a) ~= "table" or type(b) ~= "table" then return false end
        for k, v in pairs(a) do
            if not DeepEq(v, b[k]) then return false end
        end
        for k in pairs(b) do
            if a[k] == nil then return false end
        end
        return true
    end

    -- Walk a section table by a PS-joined relative path, falling back to the
    -- defaults subtree wherever the table side runs out (effective value).
    local function GetPathEff(t, defs, path)
        for seg in string.gmatch(path, "[^\30]+") do
            local tv = (type(t) == "table") and t[seg] or nil
            local dv = (type(defs) == "table") and defs[seg] or nil
            t, defs = tv, dv
            if t == nil and defs == nil then return nil end
        end
        if t ~= nil then return t end
        return defs
    end

    -- Union of differing leaf paths between a Simple section and an advanced copy,
    -- compared over DEFAULTS-MERGED effective values on both sides (stored Simple
    -- is sparse, copies are fat merged snapshots; raw comparison would mis-read
    -- defaults as edits). Skips threshold/disabledSpecs/enabled/numeric keys and
    -- table-shape mismatches; an emitted leaf involves nil only when neither side
    -- nor defaults define it (renderers already tolerate that as absent).
    local function DiffSection(simple, copy, defs, prefix, out)
        simple = type(simple) == "table" and simple or {}
        copy = type(copy) == "table" and copy or {}
        defs = type(defs) == "table" and defs or {}
        local keys = {}
        for k in pairs(simple) do keys[k] = true end
        for k in pairs(copy) do keys[k] = true end
        for k in pairs(defs) do keys[k] = true end
        for k in pairs(keys) do
            if type(k) ~= "number" and not RB_SKIP_KEYS[k] then
                local sv, cv, dv = simple[k], copy[k], defs[k]
                local effS = (sv == nil) and dv or sv
                local effC = (cv == nil) and dv or cv
                local path = prefix and (prefix .. PS .. tostring(k)) or tostring(k)
                if type(effS) == "table" and type(effC) == "table" then
                    DiffSection(
                        type(sv) == "table" and sv or nil,
                        type(cv) == "table" and cv or nil,
                        type(dv) == "table" and dv or nil,
                        path, out)
                elseif type(effS) ~= "table" and type(effC) ~= "table"
                   and effS ~= effC then
                    out[path] = true
                end
            end
        end
    end

    -- Threshold merge: makes the spec resolve in the SIMPLE list exactly as it did
    -- in the advanced copy. Copy entries matching the spec (explicit or All-Specs)
    -- are retargeted to specIDs={spec} and front-inserted in resolver tier order
    -- (spec+talent, spec plain, all+talent, all plain); the spec is stripped from
    -- pre-existing Simple entries so nothing else can match it.
    local function MergeThresholds(simpleSec, copySec, specID, backup)
        local cList = copySec.thresholdSpecs
        if type(cList) ~= "table" or #cList == 0 then return end
        if DeepEq(cList, simpleSec.thresholdSpecs) then return end
        if copySec.thresholdFormMode or simpleSec.thresholdFormMode then
            -- Form-mode thresholds resolve by druid form, not spec; a per-spec
            -- retarget cannot represent them. Keep them in the backup only.
            backup.thresholdFormMergeSkipped = true
            return
        end
        local specTalent, specPlain, allTalent, allPlain = {}, {}, {}, {}
        for _, entry in ipairs(cList) do
            if type(entry) == "table" and type(entry.specIDs) == "table" then
                local mSpec, mAll = false, false
                for _, sid in ipairs(entry.specIDs) do
                    if sid == specID then mSpec = true end
                    if sid == 0 then mAll = true end
                end
                if mSpec or mAll then
                    local cp = DeepCopyT(entry)
                    cp.specIDs = { specID }
                    local bucket
                    if entry.talentSpellID then
                        bucket = mSpec and specTalent or allTalent
                    else
                        bucket = mSpec and specPlain or allPlain
                    end
                    bucket[#bucket + 1] = cp
                end
            end
        end
        simpleSec.thresholdSpecs = simpleSec.thresholdSpecs or {}
        local target = simpleSec.thresholdSpecs
        -- Strip this spec from pre-existing Simple entries (dropping any that
        -- served only it).
        for i = #target, 1, -1 do
            local entry = target[i]
            if type(entry) == "table" and type(entry.specIDs) == "table" then
                local changed = false
                for j = #entry.specIDs, 1, -1 do
                    if entry.specIDs[j] == specID then
                        table.remove(entry.specIDs, j)
                        changed = true
                    end
                end
                if changed and #entry.specIDs == 0 then table.remove(target, i) end
            end
        end
        -- Front-insert retargeted entries in tier order.
        local merged = {}
        for _, bucket in ipairs({ specTalent, specPlain, allTalent, allPlain }) do
            for _, entry in ipairs(bucket) do merged[#merged + 1] = entry end
        end
        for i = #merged, 1, -1 do
            table.insert(target, 1, merged[i])
        end
    end

    --- Migrates one profile root table (EllesmereUIDB.profiles[name] shape:
    --- .addons.EllesmereUIResourceBars + spec-override tables at root).
    function EllesmereUI.MigrateRBAdvancedProfile(prof)
        if type(prof) ~= "table" then return end
        local rb = prof.addons and prof.addons.EllesmereUIResourceBars
        if type(rb) ~= "table" then return end
        if rb._rbAdvMigrated then return end
        -- Defaults are mandatory for effective-value comparison: without them (RB
        -- not loaded) do nothing and leave the flag unset so it runs when RB inits.
        local DEFS = EllesmereUI._RBSectionDefaults
        if type(DEFS) ~= "table" then return end
        rb._rbAdvMigrated = true

        local adv = rb.advancedSpecs
        local activeAdv = {}
        if type(adv) == "table" then
            for _, e in ipairs(adv) do
                if type(e) == "table" and type(e.specID) == "number" and e.enabled ~= false then
                    activeAdv[#activeAdv + 1] = e
                end
            end
        end
        local hasDisabled = false
        for _, sec in ipairs(RB_SECTIONS) do
            local s = rb[sec.key]
            if type(s) == "table" and type(s.disabledSpecs) == "table" and next(s.disabledSpecs) then
                hasDisabled = true
                break
            end
        end
        if #activeAdv == 0 and not hasDisabled and not (type(adv) == "table" and #adv > 0) then
            return   -- nothing to migrate
        end

        prof.specOverrides = prof.specOverrides or {}
        prof.specOverrideGroups = prof.specOverrideGroups or {}
        local store, groups = prof.specOverrides, prof.specOverrideGroups
        local function nextId()
            local id = (prof.specOverrideNextId or 0) + 1
            prof.specOverrideNextId = id
            return id
        end

        local backup = { advancedSpecs = adv, disabledSpecs = {} }

        -- One card per advanced spec (created lazily).
        local specCards = {}
        local function SpecCard(specID)
            local g = specCards[specID]
            if not g then
                local info = SPEC_INFO[specID]
                local name
                if info then
                    name = info[1] .. " - " .. (CLASS_TITLE[info[2]] or info[2])
                else
                    name = "Spec " .. tostring(specID)
                end
                g = {
                    id = nextId(),
                    name = name,
                    icon = info and { kind = "class", key = info[2] } or nil,
                    specs = { specID },
                }
                specCards[specID] = g
                groups[#groups + 1] = g
            end
            return g
        end

        for _, sec in ipairs(RB_SECTIONS) do
            local simple = rb[sec.key]
            if type(simple) == "table" then
                local defs = type(DEFS[sec.key]) == "table" and DEFS[sec.key] or {}
                local enabledFkey = RB_FOLDER .. FS .. sec.key .. PS .. "enabled"
                local simpleEff = SectionEff(sec, simple, defs)

                -- 1) Threshold merges + per-spec diffs (defaults-merged)
                local union = {}
                local copyBySpec = {}
                local specsWithDiffs = {}
                for _, e in ipairs(activeAdv) do
                    local copy = e[sec.key]
                    if type(copy) == "table" then
                        MergeThresholds(simple, copy, e.specID, backup)
                        copyBySpec[e.specID] = copy
                        local out = {}
                        DiffSection(simple, copy, defs, nil, out)
                        for path in pairs(out) do
                            union[path] = true
                            specsWithDiffs[e.specID] = true
                        end
                    end
                end

                -- 2) Effective enables: advanced copies fold their own enabled
                --    + disabledSpecs; Simple disabledSpecs cover non-copy specs.
                local effEnable = {}
                for specID, copy in pairs(copyBySpec) do
                    local eff = SectionEff(sec, copy, defs, specID)
                    if eff ~= simpleEff then
                        effEnable[specID] = eff
                        specsWithDiffs[specID] = true
                    end
                end
                local dsSpecs = {}
                local ds = simple.disabledSpecs
                backup.disabledSpecs[sec.key] = ds
                if type(ds) == "table" then
                    for specID, on in pairs(ds) do
                        if on and type(specID) == "number" and not copyBySpec[specID] and simpleEff then
                            effEnable[specID] = false
                            dsSpecs[#dsSpecs + 1] = specID
                        end
                    end
                end
                table.sort(dsSpecs)
                if next(effEnable) then union["enabled"] = true end

                -- 3) Spec-card entries: full union, values for EVERY copy-
                --    holding spec (order-independent for shared keys), plus
                --    partial enabled-only maps for enable-card specs.
                if next(union) then
                    local default = {}
                    for path in pairs(union) do
                        local v = GetPathEff(simple, defs, path)
                        local fkey = RB_FOLDER .. FS .. sec.key .. PS .. path
                        default[fkey] = (v == nil or type(v) == "table") and NIL_SENT or v
                    end
                    local valuesBySpec = {}
                    for specID, copy in pairs(copyBySpec) do
                        local m = {}
                        for path in pairs(union) do
                            local v = GetPathEff(copy, defs, path)
                            local fkey = RB_FOLDER .. FS .. sec.key .. PS .. path
                            m[fkey] = (v == nil or type(v) == "table") and NIL_SENT or v
                        end
                        if union["enabled"] then
                            -- effective enable (section truthiness + the
                            -- copy's own disabledSpecs folded in)
                            m[enabledFkey] = SectionEff(sec, copy, defs, specID)
                        end
                        valuesBySpec[specID] = m
                    end
                    for _, specID in ipairs(dsSpecs) do
                        valuesBySpec[specID] = { [enabledFkey] = false }
                    end

                    for specID in pairs(specsWithDiffs) do
                        if copyBySpec[specID] then
                            local g = SpecCard(specID)
                            local entry = {
                                label = sec.label,
                                crumb = "Resource Bars  >  " .. RB_PAGE,
                                module = RB_FOLDER,
                                page = RB_PAGE,
                                group = g.id,
                                values = { default = DeepCopyT(default) },
                            }
                            for sID, m in pairs(valuesBySpec) do
                                entry.values[sID] = DeepCopyT(m)
                            end
                            store[#store + 1] = entry
                        end
                    end

                    -- 4) Enable card for Simple disabledSpecs specs.
                    if #dsSpecs > 0 then
                        local g = {
                            id = nextId(),
                            name = sec.label,
                            icon = { kind = "multi" },
                            specs = dsSpecs,
                        }
                        groups[#groups + 1] = g
                        local entry = {
                            label = sec.enableLabel,
                            crumb = "Resource Bars  >  " .. RB_PAGE,
                            module = RB_FOLDER,
                            page = RB_PAGE,
                            group = g.id,
                            values = { default = { [enabledFkey] = default[enabledFkey] } },
                        }
                        -- every diverging spec gets its effective value so
                        -- apply order over the shared key can never clobber
                        for specID, eff in pairs(effEnable) do
                            entry.values[specID] = { [enabledFkey] = eff }
                        end
                        store[#store + 1] = entry
                    end
                end

                simple.disabledSpecs = nil
            end
        end

        -- 5) Backup + strip the retired mechanisms.
        rb.advancedSpecsBackup = backup
        rb.advancedSpecs = nil
        rb.advancedSelectedSpec = nil
        rb.barDisplayMode = nil
    end
end

-- Deliberately NOT registered with the early migration runner: comparison needs
-- RB's DEFAULTS table, which exists only once the RB addon loads. RB's
-- OnInitialize exports EllesmereUI._RBSectionDefaults then invokes
-- MigrateRBAdvancedProfile per stored profile; import paths call it direct.

-- Per-character data leaked through shared profiles: the DataBars cross-character gold
-- ledger (addons.EllesmereUIDataBars.characters) and the QoL upgrade calculator's
-- per-character scan state (addons.EllesmereUIQoL.chars) sat at profile scope, so
-- exported profiles carried the sharer's character names, realms and gold. Both stores
-- are account-wide now (EllesmereUIDB.goldLedger, which absorbed .dataBarsGold, / .qolUpgradeCalcChars); module init
-- drops the keys from the ACTIVE profile, this sweep drops them from every stored
-- profile (cleanup, not the safety line -- string export paths strip them too).
-- Deliberately DROP rather than merge into the account stores: any profile may be an
-- import with no durable record of that, so merging could copy a stranger's characters
-- into permanent account-wide storage; nothing is lost since each character re-records
-- on login/next scan. Folder literals contain "EllesmereUI", which the standalone
-- packager renames to the build token, matching each build's stored profile keys.
EllesmereUI.RegisterMigration({
    id          = "per_character_data_account_wide_v1",
    scope       = "global",
    description = "Drop leaked per-character data (DataBars gold ledger, QoL upgrade-calc state) from every stored profile; both are account-wide now.",
    body        = function(ctx)
        local db = ctx.db
        if not db or type(db.profiles) ~= "table" then return end
        for _, pd in pairs(db.profiles) do
            local addons = type(pd) == "table" and type(pd.addons) == "table"
                and pd.addons or nil
            if addons then
                local dbars = addons["EllesmereUIDataBars"]
                if type(dbars) == "table" then dbars.characters = nil end
                local qol = addons["EllesmereUIQoL"]
                if type(qol) == "table" then qol.chars = nil end
            end
        end
    end,
})

-- Per-character stores, each its own map of characters, fold into one roster:
-- EllesmereUIDB.chars[guid][field]. A GUID key moves as is; a name key
-- ("Name-Realm", "Name - Realm") moves as "Name-Realm" and EllesmereUI.Chars()
-- ties it to the GUID when that character next logs in. A field the roster
-- already holds wins. get turns a store's entry into the field's value. Then
-- who each character is (name, realm, class, ...) moves out of the feature
-- tables that kept a copy onto the entry itself (EllesmereUI.lua writes it
-- from then on); the Mail card's roster entry was only that, so it goes.
-- An older build's realm is its RealmGroupName already: realm, or ruleset.
local CHAR_ROSTER_STORES = {
    { "lastSpecByChar",       "lastSpec" },
    { "qolUpgradeCalcChars",  "upgradeCalc", function(v) return type(v) == "table" and v.upgradeCalc or nil end },
    { "xpBarChars",           "xpBar" },
    { "timePlayedChars",      "timePlayed" },
    { "travelHearths",        "travelHearth" },
    { "questWatchChars",      "questWatch" },
    { "questTrackerChars",    "questTracker" },
    { "mailAltRoster",        "mailAlt" },
    { "mailAltHidden",        "mailAltHidden" },
    { "raidHoroscope",        "horoscope" },
    { "cdmCachedBarSizes",    "cdmBarSizes" },
    { "cdmRepopulatePending", "cdmRepopulatePending" },
    { "cdmRepopulateDone",    "cdmRepopulateDone" },
    { "bagCurrencyByChar",    "bagCurrency" },
    { "bagPinnedByChar",      "bagPinned" },
    { "mageArmorByChar",      "mageArmor" },
    { "classBuffByChar",      "classBuff" },
    { "spellUprankChars",     "spellUprank" },
    { "lootFeedHistory",      "lootFeedHistory" },
}

local CHAR_IDENTITY = { "name", "realm", "realmKey", "class", "race", "level", "faction", "seen" }
-- Sources most complete first; keep: fields the source still needs itself.
local CHAR_IDENTITY_FROM = {
    { field = "mailAlt", drop = true },
    { field = "timePlayed", keep = { level = true } },
    { field = "gold" },
    { field = "travelHearth" },
}

local function LiftIdentity(c)
    for _, src in ipairs(CHAR_IDENTITY_FROM) do
        local t = c[src.field]
        if type(t) == "table" then
            -- the Mail card kept a WoW Forever surname apart; the roster's name has it
            if type(t.name) == "string" and type(t.surname) == "string" then
                t.name, t.surname = t.name .. " " .. t.surname, nil
            end
            for _, f in ipairs(CHAR_IDENTITY) do
                if c[f] == nil then c[f] = t[f] end
                if not (src.keep and src.keep[f]) then t[f] = nil end
            end
            if src.drop then c[src.field] = nil end
        end
    end
    -- WoW Forever mails within a ruleset: its realm is the mail key there
    if EllesmereUI.IS_FOREVER and c.realmKey == nil then c.realmKey = c.realm end
end

local function RosterKey(key)
    if type(key) ~= "string" or key == "Unknown-Unknown" then return nil end
    local name, realm = key:match("^(.-) %- (.+)$")
    if name then return name .. "-" .. realm end
    return key
end

local function FoldIntoRoster(chars, store, field, get)
    if type(store) ~= "table" then return end
    for key, v in pairs(store) do
        local rk = RosterKey(key)
        if get then v = get(v) end
        if rk and v ~= nil then
            local c = chars[rk]
            if type(c) ~= "table" then c = {}; chars[rk] = c end
            if c[field] == nil then c[field] = v end
        end
    end
end

EllesmereUI.RegisterMigration({
    id          = "char_roster_v1",
    scope       = "global",
    description = "Fold every per-character store into EllesmereUIDB.chars[guid].",
    body        = function(ctx)
        local db = ctx.db
        if type(db) ~= "table" then return end
        local chars = type(db.chars) == "table" and db.chars or {}
        db.chars = chars
        for _, s in ipairs(CHAR_ROSTER_STORES) do
            FoldIntoRoster(chars, db[s[1]], s[2], s[3])
            db[s[1]] = nil
        end
        local gl = db.goldLedger
        if type(gl) == "table" then
            FoldIntoRoster(chars, gl.chars, "gold")
            gl.chars = nil
        end
        local pet = db.petSummon
        if type(pet) == "table" then
            FoldIntoRoster(chars, pet.chars, "petSummon")
            pet.chars = nil
        end
        local gf = type(db.groupFinderApps) == "table" and db.groupFinderApps.dungeon
        if type(gf) == "table" then
            FoldIntoRoster(chars, gf.chars, "groupFinderApps")
            gf.chars = nil
        end
        for _, c in pairs(chars) do
            if type(c) == "table" then LiftIdentity(c) end
        end
    end,
})

-- The options panel is pinned to physical pixels (baseScale =
-- GetScreenWidth()/physW), holding a constant physical size that does NOT follow
-- the UI Scale slider. Fine at 1080p, but above it the same pixel count covers
-- far less screen: the panel arrives small and the slider appears to do nothing.
-- New installs seed panelScale from display height in EllesmereUI_Startup.lua;
-- this brings existing displays onto the same value. 1440p is the reference: a
-- panel of H units covers H*panelScale/physH of the screen, so physH/1440
-- reproduces 1440p's screen fraction anywhere (4K seeds 1.5, reads like a 2K
-- monitor). The two halves are deliberately asymmetric:
--   ABOVE 1440p -- ONE-TIME RESET overwriting whatever is stored. The old default
--   (1.0) rendered the panel undersized there, so a raised stored value is a
--   WORKAROUND for that bug, not a preference, and would now be an oversized
--   stale compensation (popups no longer scale quadratically with it).
--   Migrations stamp done and never re-run, so this fires exactly once; anything
--   chosen afterward is kept forever.
--   AT OR BELOW 1440p -- nothing was broken, seed is 1.0 anyway, so a stored
--   value can only be a genuine preference. Left alone, except v1-seed residue
--   (physH/1080): a value matching v1's output ON a save carrying v1's stamp.
EllesmereUI.RegisterMigration({
    id          = "panel_scale_highdpi_reset_v3",
    scope       = "global",
    description = "Reset the options-panel scale on displays above 1440p to the corrected default, and seed it elsewhere.",
    body        = function(ctx)
        local db = ctx.db
        if not db then return end
        local _, physH = GetPhysicalScreenSize()
        if type(physH) ~= "number" or physH <= 0 then return end
        -- Snap BEFORE the reset test: the Window Scale slider moves in 5% steps,
        -- so an off-step seed (1600p lands on 1.111) would read differently from
        -- what the panel renders at. Testing the SNAPPED value keeps the reset
        -- honest: a display rounding back to 1.00 has nothing to correct and must
        -- not fire the overwrite branch.
        local seeded = math.max(1, math.min(physH / 1440, 2))
        if EllesmereUI.SnapPanelScale then seeded = EllesmereUI.SnapPanelScale(seeded) end

        if seeded > 1 then
            -- Above the reference: one-time reset (see above).
            db.panelScale = seeded
            return
        end

        -- At or below the reference: only fill in an unset/default value, or
        -- clear v1 residue.
        local cur = db.panelScale
        local isDefault = (cur == nil or cur == 1.0)
        local v1Ran = db._migrations and db._migrations.panel_scale_highdpi_seed_v1
        local oldSeed = math.max(1, math.min(physH / 1080, 2))
        local isV1Residue = v1Ran and cur ~= nil and math.abs(cur - oldSeed) < 0.001
        if not isDefault and not isV1Residue then return end
        if seeded ~= (cur or 1.0) then db.panelScale = seeded end
    end,
})

--------------------------------------------------------------------------------
--  Player castbar spell target -> None. The player castbar never rendered the
--  spell target before the display fix (an "and ownerUnit ~= 'player'" guard
--  swallowed it), so any inherited or explicitly-set side would make the text
--  pop in on update. Pin existing profiles to None; the player default is now
--  false too, so only users who opt back in see it.
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "uf_player_cast_target_none_v1",
    scope       = "profile",
    description = "Pin the player castbar spell target to None (it never displayed before the fix).",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        local p = uf and uf.player
        if type(p) == "table" then p.showCastTarget = false end
    end,
})

--------------------------------------------------------------------------------
--  Raid Frames: dispellableDebuff* keys moved party-sync sections
--
--  Their controls are drawn under the DISPELS header but the keys were filed
--  under "debuffDisplay", so on the Party tab they were editable whenever
--  Dispels was unsynced while the write routed through Debuff Display. They now
--  file under "dispels".
--
--  Writing one required BOTH sections custom, but re-syncing DISPELS afterwards
--  only deleted keys mapped to "dispels", so these could survive as a live
--  override under a custom Debuff Display with Dispels synced. Under the new
--  mapping that value would go dormant; the mirror case (dormant under a synced
--  Debuff Display, live once Dispels is custom) would switch on.
--
--  Clear the override whenever its live/dormant state would flip. In the
--  flip-to-live case that preserves exactly what the party renders today; in
--  the flip-to-dormant case the party inherits raid either way, and clearing
--  stops the value reviving later. An override live in BOTH mappings (both
--  sections custom, the normal case) is left untouched.
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "rf_dispellable_debuff_party_section_v1",
    scope       = "profile",
    description = "Clear dispellableDebuff* party overrides whose live/dormant state would flip when the keys moved to the Dispels sync section.",
    body = function(ctx)
        local rf = ctx.profile.addons and ctx.profile.addons.EllesmereUIRaidFrames
        if type(rf) ~= "table" then return end
        local ss = type(rf.partySyncSections) == "table" and rf.partySyncSections or nil
        local wasLive    = (ss and ss.debuffDisplay == false) and true or false
        local willBeLive = (ss and ss.dispels       == false) and true or false
        if wasLive == willBeLive then return end
        rf.party_dispellableDebuffLocation      = nil
        rf.party_dispellableDebuffGrowDirection = nil
        rf.party_dispellableDebuffOffsetX       = nil
        rf.party_dispellableDebuffOffsetY       = nil
        rf.party_dispellableDebuffSize          = nil
    end,
})

--------------------------------------------------------------------------------
--  Raid Frames: threatBorderSize moved party-sync sections
--
--  The "Threat Borders" slider is drawn on the Health Bar row but the key was
--  filed under the Indicators party-sync section, so editing it on the Party
--  tab wrote the shared raid value. The key now files under "healthBar", which
--  matches where its control lives.
--
--  Writing party_threatBorderSize through the UI required both sections custom,
--  but the legacy showThreat -> slider conversion writes it directly, bypassing
--  that gate. So the override can be live under one mapping and dormant under
--  the other, in either direction. Clear it whenever that state would flip: in
--  the flip-to-live case that preserves exactly what party renders today, and
--  in the flip-to-dormant case party inherits raid either way while clearing
--  stops the value reviving later. An override live under BOTH mappings (the
--  normal both-custom case) is left untouched.
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "rf_threat_border_party_section_v2",
    scope       = "profile",
    description = "Clear a party threat border override whose live/dormant state would flip when threatBorderSize moved to the Health Bar sync section.",
    body = function(ctx)
        local rf = ctx.profile.addons and ctx.profile.addons.EllesmereUIRaidFrames
        if type(rf) ~= "table" then return end
        -- Consume the legacy party conversion HERE. ERF:OnInitialize performs
        -- the same rewrite, but child addons initialize after the parent's
        -- ADDON_LOADED, so deferring to it would let a dormant 0 land after
        -- this body had already decided and stamped. Clearing the flag makes
        -- that later block a no-op; the raid showThreat key is untouched.
        if rf.party_showThreat ~= nil then
            if rf.party_showThreat == false then rf.party_threatBorderSize = 0 end
            rf.party_showThreat = nil
        end
        if rf.party_threatBorderSize == nil then return end
        local ss = type(rf.partySyncSections) == "table" and rf.partySyncSections or nil
        local wasLive    = (ss and ss.indicators == false) and true or false
        local willBeLive = (ss and ss.healthBar  == false) and true or false
        if wasLive ~= willBeLive then
            rf.party_threatBorderSize = nil
        end
    end,
})

--------------------------------------------------------------------------------
--  Raid Frames: Attach Role Icons moved party-sync sections
--
--  Attach Role Icons and its position cog are drawn in the TOP NAME BAR section
--  but their keys were filed under Indicators, so a party with a Top Name Bar of
--  its own wrote the shared raid value. They now file under "topNameBar".
--
--  Where only one of the two sections is custom, what the party shows is kept:
--  * Indicators custom, Top Name Bar synced: the party's own values were in
--    effect. The Top Name Bar becomes custom with none of its own settings set,
--    so the bar keeps following the raid and the role icons stay as they are.
--  * Top Name Bar custom, Indicators synced: the raid's values were in effect.
--    A party value left over from before is dropped, so it can't come up now.
--  Both read the Spec and Conditional Override stores too: a value only an
--  override holds counts, and goes, like the profile's own. A profile whose
--  overrides hold one of the two sync states has no one answer and is left.
--------------------------------------------------------------------------------
do
    local RF = "EllesmereUIRaidFrames"
    local ROLE = { roleIconOnNameBar = true, roleNameBarPosition = true,
        roleNameBarOffsetX = true, roleNameBarOffsetY = true }
    local function IsRole(name) return ROLE[name] end
    local function IsBar(name) return name:find("^topNameBar") end
    local function IsSync(name)
        return name == "SyncSections" or name == "SyncSections\30indicators" or name == "SyncSections\30topNameBar"
    end

    -- Whether t stores a key named pre .. <a name isKey takes>; drop removes them.
    local function InTable(t, pre, isKey, drop)
        local found = false
        for k in pairs(t) do
            if type(k) == "string" and k:sub(1, #pre) == pre and isKey(k:sub(#pre + 1)) then
                found = true
                if drop then t[k] = nil end
            end
        end
        return found
    end
    -- The same over every value map of the override stores; an entry left empty goes.
    local function InOverrides(prof, pre, isKey, drop)
        local found = false
        for _, name in ipairs({ "specOverrides", "condOverrides" }) do
            local store = type(prof[name]) == "table" and prof[name] or {}
            for i = #store, 1, -1 do
                local vals = type(store[i]) == "table" and store[i].values
                if type(vals) == "table" then
                    local here = false
                    for _, m in pairs(vals) do
                        if type(m) == "table" and InTable(m, RF .. "\31" .. pre, isKey, drop) then here = true end
                    end
                    if here then
                        found = true
                        if drop and (type(vals.default) ~= "table" or next(vals.default) == nil) then
                            table.remove(store, i)
                        end
                    end
                end
            end
        end
        return found
    end

    EllesmereUI.RegisterMigration({
        id          = "rf_role_on_name_bar_party_section_v1",
        scope       = "profile",
        description = "Keep the party's role icons where they are now that Attach Role Icons follows the Top Name Bar sync section.",
        body = function(ctx)
            local prof = ctx.profile
            local rf = prof.addons and prof.addons[RF]
            if type(rf) ~= "table" then return end
            local ss = type(rf.partySyncSections) == "table" and rf.partySyncSections or nil
            local wasLive    = (ss and ss.indicators == false) and true or false
            local willBeLive = (ss and ss.topNameBar == false) and true or false
            if wasLive == willBeLive or InOverrides(prof, "party", IsSync) then return end
            local function Party(isKey, drop)
                local own = InTable(rf, "party_", isKey, drop)
                return InOverrides(prof, "party_", isKey, drop) or own
            end
            if wasLive and Party(IsRole) then
                Party(IsBar, true)
                ss.topNameBar = false
            else
                Party(IsRole, true)
            end
        end,
    })
end

--------------------------------------------------------------------------------
--  Cyrillic locales gained real font choice: several bundled faces carry the
--  full Cyrillic block (EllesmereUI.FONT_CYRILLIC) and ResolveFontName now
--  honours them instead of forcing the system glyph font. That must not change
--  what anyone already sees, so existing installs are pinned to System Default
--  and the new faces stay an opt-in pick.
--
--  Detecting "untouched" is exact here: before this change the ruRU picker could
--  only ever store the __system sentinel, the __expressway sentinel, or an
--  external SharedMedia name. Plain "Expressway" was unreachable as a choice, so
--  it can only be the seeded default -- rewriting just that value leaves every
--  deliberate pick alone. Fresh installs never reach this body; GetFontsDB seeds
--  the correct default for them directly.
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "ru_cyrillic_font_optin_v1",
    scope       = "global",
    description = "Pin existing Cyrillic-locale installs to the system glyph font so the newly selectable bundled Cyrillic faces stay opt-in.",
    body        = function(ctx)
        if EllesmereUI.LOCALE_SCRIPT ~= "cyrillic" then return end
        local fonts = ctx.db and ctx.db.fonts
        if not fonts then return end            -- fresh install: GetFontsDB seeds it
        if fonts.global == "Expressway" then
            fonts.global = EllesmereUI.SYSTEM_FONT_KEY
        end
    end,
})

--------------------------------------------------------------------------------
--  Power Bar's per-form threshold mode used to resolve Moonkin into the same
--  "mana" entry as Caster (both report PT.MANA from GetPrimaryPowerType()).
--  Now that Moonkin is checked by form ID and gets its own "moonkin" bucket,
--  seed it as a copy of the existing "mana" entry so upgrading users see the
--  same threshold behavior in Moonkin they had before, with a separate entry
--  to customize going forward.
--------------------------------------------------------------------------------
EllesmereUI.RegisterMigration({
    id          = "erb_power_form_mode_moonkin_bucket_v1",
    scope       = "profile",
    description = "Give the Power Bar's per-form threshold mode its own Moonkin entry instead of sharing Caster's.",
    body        = function(ctx)
        local erb = ctx.profile.addons and ctx.profile.addons.EllesmereUIResourceBars
        local pri = erb and erb.primary
        if not pri or not pri.thresholdFormMode then return end
        local entries = pri.thresholdSpecs
        if type(entries) ~= "table" or #entries == 0 then return end
        local manaEntry
        for _, entry in ipairs(entries) do
            if type(entry) == "table" then
                if entry.formKey == "moonkin" then return end  -- already migrated
                if entry.formKey == "mana" then manaEntry = entry end
            end
        end
        if not manaEntry then return end
        local moonkinEntry = EllesmereUI.Lite.DeepCopy(manaEntry)
        moonkinEntry.formKey = "moonkin"
        entries[#entries + 1] = moonkinEntry
    end,
})

-- Same split for the Health/Power "hide bar/text per form" popups: Moonkin
-- used to share the "mana"/Caster bucket, so disabling Caster there also hid
-- Moonkin. Seed moonkin=true wherever mana=true so that choice survives.
-- Class Resource is skipped: its Caster choice never applied in Moonkin Form.
EllesmereUI.RegisterMigration({
    id          = "erb_moonkin_form_bucket_v1",
    scope       = "profile",
    description = "Preserve existing Moonkin bar/text visibility now that Moonkin has its own per-form bucket separate from Caster.",
    body        = function(ctx)
        local erb = ctx.profile.addons and ctx.profile.addons.EllesmereUIResourceBars
        if not erb then return end
        local function SeedMoonkin(sectionKey)
            local sec = erb[sectionKey]
            if not sec then return end
            for _, field in ipairs({ "textDisabledForms", "barDisabledForms" }) do
                local df = sec[field]
                if type(df) == "table" and df.mana and df.moonkin == nil then
                    df.moonkin = true
                end
            end
        end
        SeedMoonkin("health")
        SeedMoonkin("primary")
    end,
})

-- Merge Groups renders through one Blizzard flat SecureGroupHeader, whose column
-- axis can only run perpendicular to Unit Growth -- a same-axis pair has no valid
-- column direction, so the runtime silently substitutes one instead of honoring
-- Group Growth. The options UI now prevents new conflicting pairs; this fixes up
-- profiles that already saved one.
EllesmereUI.RegisterMigration({
    id          = "rf_merge_groups_growth_axis_v1",
    scope       = "profile",
    description = "For Raid Frames profiles with Merge Groups on, bump Unit Growth off Group Growth's axis (base and per-tier overrides) so the merged flat header has a valid column direction.",
    body = function(ctx)
        local rf = ctx.profile.addons and ctx.profile.addons.EllesmereUIRaidFrames
        if type(rf) ~= "table" then return end
        if not rf.mergeGroups then return end
        local function isVert(g) return g == "UP" or g == "DOWN" end
        local gg, ug = rf.groupGrowth or "RIGHT", rf.unitGrowth or "DOWN"
        if isVert(gg) == isVert(ug) then
            ug = isVert(gg) and "RIGHT" or "DOWN"
            rf.unitGrowth = ug
        end
        local overrides = rf.raidSizeOverrides
        if type(overrides) ~= "table" then return end
        for _, ov in pairs(overrides) do
            if type(ov) == "table" then
                local ogg = ov.groupGrowth or gg
                local oug = ov.unitGrowth or ug
                if isVert(ogg) == isVert(oug) then
                    ov.unitGrowth = isVert(ogg) and "RIGHT" or "DOWN"
                end
            end
        end
    end,
})

-- The Important Cast Glow menu used to offer exactly two engines under an ad-hoc
-- numbering: 1 = Pixel Glow, 4 = Auto-Cast Shine. It now offers the whole
-- PANDEMIC_GLOW_STYLES list, where 3 is Auto-Cast Shine and 4 is GCD -- so a saved
-- 4 would silently become a different glow. Re-point it.
--
-- 4 is the only value that can be stale: 1 means Pixel Glow in both numberings and
-- nothing else was reachable from the old menu. Runs per profile and the flag rides
-- on the profile data, so a profile IMPORTED from an older build is fixed up as it
-- is imported rather than staying wrong forever.
EllesmereUI.RegisterMigration({
    id          = "np_important_cast_glow_style_reindex_v1",
    scope       = "profile",
    description = "Re-point the saved Important Cast Glow style from the old two-entry numbering (4 = Auto-Cast Shine) onto the PANDEMIC_GLOW_STYLES index (3).",
    body = function(ctx)
        local np = ctx.profile.addons and ctx.profile.addons.EllesmereUINameplates
        if type(np) ~= "table" then return end
        if np.importantCastGlowStyle == 4 then
            np.importantCastGlowStyle = 3
        end
    end,
})

-- The target/focus/boss Debuff Filter became a single-select mode. Before it, a
-- frame with NOTHING checked (Own Only off, Important off) that carried Tracked
-- Auras rendered ONLY those spells -- the include link was the whole chain. The
-- mode model treats Tracked Auras as additional in every mode and derives such
-- a frame as Show All, so pin those frames to Only Tracked Auras once. Every
-- other combination derives its old display from the untouched legacy keys
-- (ns.UF_DebuffFilterMode in EUI_UnitFrames_AuraContainers.lua). An explicit
-- mode is never touched, so a re-run is a no-op.
EllesmereUI.RegisterMigration({
    id          = "uf_debuff_filter_tracked_only_v1",
    scope       = "profile",
    description = "Pin target/focus/boss Debuff Filters that had nothing checked but carried Tracked Auras (they rendered only those spells) to the Only Tracked Auras mode.",
    body = function(ctx)
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        if type(uf) ~= "table" then return end
        for _, unitKey in ipairs({ "target", "focus", "boss" }) do
            local s = uf[unitKey]
            if type(s) == "table" and s.debuffFilterMode == nil
                and s.onlyPlayerDebuffs ~= true and s.debuffPriorityAura ~= true
                and type(s.debuffInclude) == "table" then
                for _, on in pairs(s.debuffInclude) do
                    if on then
                        s.debuffFilterMode = "tracked"
                        break
                    end
                end
            end
        end
    end,
})

-- Visibility "Never" used to write enabledFrames[unit] = false, and that key decides
-- whether the frame is BUILT, once, at login -- so a Spec Override carrying it left
-- the frame uncreated for the whole session with no way back but a /reload.
-- Visibility no longer touches it and the visibility pass hides the frame at runtime
-- instead, so clear the flag the old pairing left behind. player/target/focus have no
-- Enable toggle of their own, so a stored false there can only have come from it.
EllesmereUI.RegisterMigration({
    id          = "uf_visibility_never_keeps_frame_v1",
    scope       = "profile",
    description = "Clear the enabledFrames flag Visibility \"Never\" used to write for player/target/focus, so the frame is built and a Spec Override can lift the hide without a reload.",
    body = function(ctx)
        local UNITS = { "player", "target", "focus" }
        local uf = ctx.profile.addons and ctx.profile.addons.EllesmereUIUnitFrames
        local ef = uf and uf.enabledFrames
        if type(ef) == "table" then
            for _, unitKey in ipairs(UNITS) do
                if ef[unitKey] == false then ef[unitKey] = nil end
            end
        end
        -- Auto-capture banked the key alongside barVisibility while the two were
        -- written together, and nothing blacklists it -- left in place, the next
        -- spec apply writes false back and the frame goes missing again at the
        -- following login. Other units keep theirs: their Enable toggles own it.
        local stale = {}
        for _, unitKey in ipairs(UNITS) do
            stale["EllesmereUIUnitFrames\31enabledFrames\30" .. unitKey] = true
        end
        local function strip(store)
            if type(store) ~= "table" then return end
            for i = #store, 1, -1 do
                local e = store[i]
                local vals = type(e) == "table" and e.values
                if type(vals) == "table" then
                    for _, m in pairs(vals) do
                        if type(m) == "table" then
                            for fkey in pairs(m) do
                                if stale[fkey] then m[fkey] = nil end
                            end
                        end
                    end
                    if type(vals.default) ~= "table" or next(vals.default) == nil then
                        table.remove(store, i)
                    end
                end
            end
        end
        strip(ctx.profile.specOverrides)
        strip(ctx.profile.condOverrides)
    end,
})

-- Damage Meters barHeight and Spell History shBarHeight/iconSize now render in UI
-- units instead of physical pixels (value * perfect / ppUIScale, UIParent-parented
-- frames). Multiply by that factor once so existing profiles keep their exact size.
-- GLOBAL on purpose: a profile stamp rides exports, so an old string would get the
-- RECIPIENT's factor frozen in; imports after this ran are read as UI units.
-- Per-profile stamps keep it idempotent if it is ever run again.
EllesmereUI.RegisterMigration({
    id          = "dm_bar_height_ui_units_v1",
    scope       = "global",
    description = "Convert Damage Meters bar height and Spell History bar height/icon size from physical pixels to UI units, keeping every existing profile's rendered size.",
    body        = function(ctx)
        local ID = "dm_bar_height_ui_units_v1"
        local db = ctx.db
        if not db or type(db.profiles) ~= "table" then return end
        -- No stamp without the real factor: an error retries next session
        -- (Startup seeds ppUIScale at login).
        local _, physH = GetPhysicalScreenSize()
        if type(physH) ~= "number" or physH <= 0 then error("physical screen size not available") end
        local uiScale = db.ppUIScale
        if type(uiScale) ~= "number" or uiScale <= 0 then error("ppUIScale not set yet") end
        -- Same legacy normalization EllesmereUI_Startup applies before SetScale.
        if uiScale == 0.53 then uiScale = 0.5333333333
        elseif uiScale == 0.71 then uiScale = 0.7111111111 end
        local factor = (768 / physH) / uiScale
        -- Within 1% the 40px slider maximum moves by under half a pixel, so the
        -- snapped size is identical: pixel-perfect setups keep their values as-is.
        local convert = math.abs(factor - 1) > 0.01
        local function conv(v, default)
            local n = type(v) == "number" and v or default
            return floor(n * factor * 10000 + 0.5) / 10000
        end
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" then
                local stamps = profData._migrations
                if type(stamps) ~= "table" then
                    stamps = {}
                    profData._migrations = stamps
                end
                if not stamps[ID] then
                    -- Folder present = DM ran in this profile; dm itself is
                    -- missing when every value was a stripped default.
                    local addon = convert and type(profData.addons) == "table"
                        and profData.addons.EllesmereUIDamageMeters
                    if type(addon) == "table" then
                        if type(addon.dm) ~= "table" then addon.dm = {} end
                        local dm = addon.dm
                        dm.barHeight = conv(dm.barHeight, 18)
                        local sh = dm.spellHistory
                        if type(sh) == "table" then
                            sh.shBarHeight = conv(sh.shBarHeight, 20)
                            sh.iconSize    = conv(sh.iconSize, 36)
                        end
                    end
                    stamps[ID] = true
                end
            end
        end
    end,
})

-- The Swing Timer's default visibility is In Combat (was Always). A profile left
-- on the old default stores nothing (Lite strips defaults at logout) and follows
-- the new default by itself; this moves the ones that carry an explicit plain
-- "always" (no conditions, no hide lanes) as well. GLOBAL with per-profile stamps,
-- gated on existing profiles: a fresh install stamps and never runs it, so a new
-- user's deliberate Always choice is never flipped, and a stamped profile keeps
-- its stamp through exports.
EllesmereUI.RegisterMigration({
    id          = "swing_timer_visibility_in_combat_v1",
    scope       = "global",
    description = "Move the Swing Timer's visibility from Always to In Combat, the new default.",
    body        = function(ctx)
        local ID = "swing_timer_visibility_in_combat_v1"
        local db = ctx.db
        if not (db and type(db.profiles) == "table" and next(db.profiles)) then return end
        for _, profData in pairs(db.profiles) do
            if type(profData) == "table" then
                local stamps = profData._migrations
                if type(stamps) ~= "table" then
                    stamps = {}
                    profData._migrations = stamps
                end
                if not stamps[ID] then
                    local erb = type(profData.addons) == "table" and profData.addons.EllesmereUIResourceBars
                    local st = type(erb) == "table" and erb.swingTimer
                    if type(st) == "table" and st.visibility == "always" and st.visibilityModes == nil then
                        st.visibility = "in_combat"
                    end
                    stamps[ID] = true
                end
            end
        end
    end,
})

-- The Swing Timer's indicator toggles became two settings: Attack State (Off /
-- Queued Only / Full) replaces Highlight Queued Attacks, Highlight Active Attack
-- and Show Shot Pending; Movement Guide (Off / Segments / Wind-Up Bar) replaces
-- Latency Overlay and Smooth Swing Timing. Only explicit values
-- move (defaults are stripped at logout); the color keys keep their names, and
-- the latency zone keeps its old red where no color was stored (GO's default
-- is white). Per profile: no current setting writes the old keys, so a profile
-- imported later from an older string migrates as it is imported.
EllesmereUI.RegisterMigration({
    id          = "swing_timer_indicators_v1",
    scope       = "profile",
    description = "Move the Swing Timer's indicator toggles into Attack State and Movement Guide.",
    body        = function(ctx)
        local profData = ctx.profile
        local erb = type(profData.addons) == "table" and profData.addons.EllesmereUIResourceBars
        local st = type(erb) == "table" and erb.swingTimer
        if type(st) ~= "table" then return end
        if st.activeHighlight or st.pendingEnabled then
            st.attackState = "full"
        elseif st.queueHighlight == false then
            st.attackState = "off"
        end
        if st.latencyEnabled then
            st.moveGuide = "segments"
            if st.latencyR == nil then
                st.latencyR, st.latencyG, st.latencyB, st.latencyA = 0.835, 0.290, 0.290, 1
            end
        end
        st.queueHighlight, st.activeHighlight, st.pendingEnabled = nil, nil, nil
        st.latencyEnabled, st.smoothTiming = nil, nil
    end,
})

-- WoW Forever: the Swing Timer follows the Resource Bars row of Global
-- Settings > Style, and its texture rides that row's style slots. Slots saved
-- before then take the texture it has now, so switching styles later brings a
-- custom texture back (also after the Classic seed's Plating, which a profile
-- already on Classic gets at its first load with this build); a slot without
-- it restores the default. Existing accounts only: a fresh install stamps it
-- without running.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "swing_timer_style_slots_v1",
    scope       = "global",
    description = "Save the Swing Timer's texture into the Resource Bars style slots saved before it joined them.",
    body        = function(ctx)
        local profiles = ctx.db and ctx.db.profiles
        if type(profiles) ~= "table" then return end
        for _, profData in pairs(profiles) do
            local erb = type(profData) == "table" and type(profData.addons) == "table"
                and profData.addons.EllesmereUIResourceBars
            local st = type(erb) == "table" and erb.swingTimer
            local tex = type(st) == "table" and st.texture or nil
            local slots = tex ~= nil and erb._styleSlots
            if type(slots) == "table" then
                for _, slot in pairs(slots) do
                    if type(slot) == "table" and slot["swingTimer.texture"] == nil then
                        slot["swingTimer.texture"] = tex
                    end
                end
            end
        end
    end,
})
end

-- Spell ID on Tooltip became on by default (an unset showSpellID reads as on,
-- EllesmereUI.SpellIDOn). An account from before keeps it off: its unset value
-- is written off. Existing users ONLY: a fresh install or Reset ALL has no
-- profiles yet, is genesis-stamped, and takes the new default.
EllesmereUI.RegisterMigration({
    id          = "spellid_default_on_v1",
    scope       = "global",
    description = "Keep Spell ID on Tooltip off for existing users after its default changed from off to on.",
    body = function(ctx)
        local db = ctx.db
        if not (db.profiles and next(db.profiles)) then return end
        if db.showSpellID == nil then
            db.showSpellID = false
        end
    end,
})

-- Standalone builds only: the setup wizard's new-user seeds (SEEDS in
-- EllesmereUI_SetupWizard.lua, which a standalone leaves out) for this build's
-- own module, in a brand-new account (EllesmereUI.OnFreshStandalone). CO-MAINTAIN:
-- the same values as there; test_standalone_fresh_start.lua compares the two.
-- The seeds that follow a pick on the wizard's Style step have no pick here, but
-- for the Quest Tracker's: on WoW Forever it starts on that client's preselected look.
if STANDALONE then
    local SEEDS = {
        EllesmereUIQoL = function(Module) Module("EllesmereUIQoL", "cursor").enabled = false end,
        EllesmereUIQuestTracker = function(Module)
            local q = Module("EllesmereUIQuestTracker", "questTracker")
            q.topLinePos = "below"
            q.lineAlpha = 50
            if EllesmereUI.IS_FOREVER then
                q.bgAlpha = 0
                q.bgBorderSize = 0
                q.showTopLine = false
            else
                q.bgBorderSize = 1
                q.cleanBorderSize = 1
            end
        end,
        EllesmereUIUnitFrames = function(Module)
            local r = Module("EllesmereUIUnitFrames", "restedIndicator")
            r.showRestedIndicator = true
            r.restedIndicatorAnimated = true
            r.restedIndicatorYOffset = 10
        end,
        -- Corner Radius 6 on the Appearance Windows tab, whose rows write these keys
        -- for tooltips, popups and window skins (Chat Bubbles start off).
        EllesmereUIBlizzardSkin = function()
            EllesmereUIDB.tooltipRoundedCorners = 6
            EllesmereUIDB.popupMenuBorderCornerRadius = 6
            EllesmereUIDB.blizzWinCornerRadius = 6
        end,
    }
    local own = SEEDS[(...)]
    if own then EllesmereUI.OnFreshStandalone(own) end
    -- No NEW badge on Appearance: nothing in it is new to this account.
    EllesmereUI.OnFreshStandalone(function() EllesmereUIDB.appearanceNewSeen = true end)
end

-- Standalone builds only: Spell ID on Tooltip is off by default there
-- (EllesmereUI.SpellIDOn), and every existing user starts over on that default
-- once. The key is cleared, not written off, so an exported string never
-- carries a choice the player did not make. Not a registered migration: this
-- step has to run on the older data whose registered ones are only marked done.
if STANDALONE then
    EllesmereUI.Lite.OnSavedVariablesLoaded(function()
        local FLAG = "standalone_spellid_default_off_v1"
        local function Mark(db)
            if type(db._migrations) ~= "table" then db._migrations = {} end
            db._migrations[FLAG] = true
        end
        local db = EllesmereUIDB
        if type(db) ~= "table" then
            -- A brand-new account: nothing to clear. Marked at login, so its
            -- own first session's choice stands at the next one.
            local f = CreateFrame("Frame")
            f:RegisterEvent("PLAYER_LOGIN")
            f:SetScript("OnEvent", function(self)
                self:UnregisterAllEvents()
                if type(EllesmereUIDB) == "table" then Mark(EllesmereUIDB) end
            end)
            return
        end
        if type(db._migrations) == "table" and db._migrations[FLAG] then return end
        db.showSpellID = nil
        Mark(db)
    end)
end

-- The Bags sidebar's one-time "categories can be dragged" tip is for new
-- users: an account that already ran Bags (it seeds its default category
-- groups at its first login) starts with it seen. A fresh install or Reset ALL
-- is genesis-stamped and sees it, and so does an account that turns Bags on
-- for the first time later.
EllesmereUI.RegisterMigration({
    id          = "bags_category_tip_existing_seen_v1",
    scope       = "global",
    description = "Mark the Bags category drag tip as seen for existing Bags users, so only new users see it.",
    body = function(ctx)
        local db = ctx.db
        if db.bagCategoryTipSeen == nil and db.bagDefaultGroupsSeeded then
            db.bagCategoryTipSeen = true
        end
    end,
})

-- WoW Forever Junk Items: Include White Items became Maximum Quality and Skip
-- Confirmation for White Items became Delete Without Confirming. An account
-- with either on keeps it as Common; both old keys go. Registered on the
-- Forever client only, where Junk Items exists.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "junk_items_quality_settings_v1",
    scope       = "global",
    description = "Move the Junk Items white-item toggles into Maximum Quality and Delete Without Confirming.",
    body = function(ctx)
        local c = ctx.db.junkList
        if type(c) ~= "table" then return end
        local COMMON = Enum.ItemQuality.Common
        if c.includeWhite and c.maxQuality == nil then c.maxQuality = COMMON end
        if c.skipWhiteConfirm and c.oneClickQuality == nil then c.oneClickQuality = COMMON end
        c.includeWhite, c.skipWhiteConfirm = nil, nil
    end,
})
end

-- WoW Forever EUI Quest Tracker: Quest Click Behavior became Open Quest Log by
-- default (owner 2026-12-01, "create a one time migration to force everyone to
-- that setting once"), so every profile's saved pick is cleared once and reads
-- the new default; a pick made afterwards stays. Registered on the Forever
-- client only, where the EUI Quest Tracker exists.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "qt_quest_click_open_log_v1",
    scope       = "profile",
    description = "Put the EUI Quest Tracker's Quest Click Behavior on Open Quest Log once.",
    body = function(ctx)
        local mod = ctx.profile.addons and ctx.profile.addons.EllesmereUIQuestTracker
        local qt = type(mod) == "table" and mod.questTracker
        if type(qt) == "table" then qt.customQuestClick = nil end
    end,
})
end

-- WoW Forever Raid & Party Frames: Show Groups shows groups 7 and 8 by default
-- (owner 2026-12-10, "default groups 7&8 to on, and do a one time migration to
-- enable it for everyone"), so a profile that saved them off has those two
-- entries cleared once and reads the new default. Global scope: it runs once,
-- before anything is picked on this build, so a profile made later keeps its
-- owner's pick (a profile-scope pass would reach it at its next load).
-- Registered on the Forever client only, the one whose default changed.
if EllesmereUI.IS_FOREVER == true then
EllesmereUI.RegisterMigration({
    id          = "rf_show_groups_78_forever_v1",
    scope       = "global",
    description = "Show groups 7 and 8 on Raid & Party Frames once in every WoW Forever profile.",
    body = function(ctx)
        local profiles = ctx.db and ctx.db.profiles
        if type(profiles) ~= "table" then return end
        for _, profData in pairs(profiles) do
            local addons = type(profData) == "table" and profData.addons
            local rf = type(addons) == "table" and addons.EllesmereUIRaidFrames
            local vg = type(rf) == "table" and rf.visibleGroups
            if type(vg) == "table" then vg[7], vg[8] = nil, nil end
        end
    end,
})
end

-- WoW Forever CDM spell store repairs for imported and switched profiles.
if EllesmereUI.IS_FOREVER == true then
    local GHOST_CD = "__ghost_cd"
    local DEFAULT_BARS = {
        { key = "cooldowns", barType = "cooldowns" },
        { key = "utility", barType = "utility" },
        { key = "buffs", barType = "buffs" },
    }

    local function HoldsLayout(prof)
        if type(prof) ~= "table" then return false end
        if type(prof.barSpells) == "table" then
            for bk, bs in pairs(prof.barSpells) do
                if bk ~= GHOST_CD and type(bs) == "table" and type(bs.assignedSpells) == "table"
                   and #bs.assignedSpells > 0 then
                    return true
                end
            end
        end
        local tbb = prof.trackedBuffBars
        return type(tbb) == "table" and type(tbb.bars) == "table" and #tbb.bars > 0
    end

    local function HasEntries(t) return type(t) == "table" and next(t) ~= nil end

    -- The reseed and a Repopulate write only Blizzard spell IDs on Cooldowns and
    -- Utility, plus the item rows they mark in nativeItems. Anything else in the
    -- bucket was placed or set by the player.
    local function HoldsPlayerEdits(prof)
        if HasEntries(prof.spellSettingsCD) or HasEntries(prof.spellSettingsBuff) then return true end
        local tbb = prof.trackedBuffBars
        if type(tbb) == "table" and HasEntries(tbb.bars) then return true end
        local glows = prof.barGlows
        if type(glows) == "table" and type(glows.assignments) == "table" then
            for _, list in pairs(glows.assignments) do
                if HasEntries(list) then return true end
            end
        end
        if type(prof.barSpells) ~= "table" then return false end
        for bk, bs in pairs(prof.barSpells) do
            if type(bs) == "table" then
                if HasEntries(bs.customSpellIDs) or HasEntries(bs.customSpellDurations)
                   or HasEntries(bs.spellDurations) or HasEntries(bs.spellSettings)
                   or HasEntries(bs.barSettings) or HasEntries(bs.hostedBuffSpellIDs)
                   or bs._buffDisplayOrderUserModified then
                    return true
                end
                local list = bs.assignedSpells
                if type(list) == "table" then
                    if #list > 0 and bk ~= "cooldowns" and bk ~= "utility" then return true end
                    for _, sid in ipairs(list) do
                        if type(sid) == "number" and sid < 0
                           and not (bs.nativeItems and bs.nativeItems[sid]) then
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    -- A class reads its Forever spec key before its retail keys (SpecFor), so a
    -- bucket under the Forever key hides a retail-keyed layout of the class. A
    -- profile apply created one, empty, which EUI then filled with Blizzard's
    -- default layout at the next login. Drop it only while it holds no more
    -- than that, and only when the key the class reads next holds a layout.
    -- An imported bucket stays: it is the sharer's, its Hidden CDs stripped.
    EllesmereUI.RegisterMigration({
        id          = "cdm_forever_drop_shadowing_spec_v1",
        scope       = "specProfile",
        description = "Drop a Forever spec key CDM bucket holding only Blizzard's layout that hides a retail-keyed layout of the same class.",
        body = function(ctx)
            local id = tonumber(ctx.specKey)
            local cls = id and EllesmereUI.SpecClassOf(id)
            if not cls or EllesmereUI.FOREVER_CLASS_SPEC[cls] ~= id then return end
            if ctx.specProfile._importGhostMode or HoldsPlayerEdits(ctx.specProfile) then return end
            local sp = EllesmereUIDB.spellAssignments.profiles[ctx.profileName].specProfiles
            local nextKey = EllesmereUI.ForeverClassSpec(cls, EllesmereUI.SpecHasStringEntry, sp)
            if HoldsLayout(sp[tostring(nextKey)]) then sp[ctx.specKey] = nil end
        end,
    })

    -- GetSpellName is nil for a spell that does not exist. One that exists but
    -- has no name this early fails the body, so the runner retries next load.
    local function SpellName(sid)
        local n = C_Spell.GetSpellName(sid)
        if not n and C_Spell.DoesSpellExist(sid) then error("no name yet for spell " .. sid) end
        return n
    end

    -- Each rank of a spell is its own spell ID, and a bar lists a spell once
    -- under any rank. Import ghosting compared IDs only, so it hid the rank a
    -- frame showed when the layout listed another rank of the spell on a
    -- visible cooldown bar.
    EllesmereUI.RegisterMigration({
        id          = "cdm_forever_ghost_rank_aliases_v1",
        scope       = "specProfile",
        description = "Unhide spells the ghost CD bar holds under another rank of a spell placed on a visible cooldown bar.",
        body = function(ctx)
            local barSpells = ctx.specProfile.barSpells
            local ghost = type(barSpells) == "table" and barSpells[GHOST_CD]
            local list = type(ghost) == "table" and ghost.assignedSpells
            if type(list) ~= "table" or #list == 0 then return end
            local prof = EllesmereUIDB.profiles and EllesmereUIDB.profiles[ctx.profileName]
            local cdm = type(prof) == "table" and prof.addons and prof.addons.EllesmereUICooldownManager
            local bars = cdm and cdm.cdmBars and cdm.cdmBars.bars
            if type(bars) ~= "table" then bars = DEFAULT_BARS end

            -- Saved bars drop fields equal to the defaults, which list the
            -- Cooldowns, Utility and Buffs bars first.
            local placedNames, placedIds = {}, {}
            for i, bd in ipairs(bars) do
                local def = DEFAULT_BARS[i]
                local key = bd.key or (def and def.key)
                local barType = bd.barType or (def and def.barType)
                local enabled = bd.enabled
                if enabled == nil and def then enabled = true end
                local bs = key and enabled and not bd.isGhostBar
                    and barType ~= "buffs" and barType ~= "custom_buff"
                    and barSpells[key]
                if type(bs) == "table" and type(bs.assignedSpells) == "table" then
                    for _, sid in ipairs(bs.assignedSpells) do
                        if type(sid) == "number" and sid > 0
                           and not (bs.customSpellIDs and bs.customSpellIDs[sid]) then
                            placedIds[sid] = true
                            local n = SpellName(sid)
                            if n then placedNames[n] = true end
                        end
                    end
                end
            end

            -- An entry hidden under the placed ID itself stays hidden.
            for i = #list, 1, -1 do
                local sid = list[i]
                if type(sid) == "number" and sid > 0 and not placedIds[sid] then
                    local n = SpellName(sid)
                    if n and placedNames[n] then table.remove(list, i) end
                end
            end
        end,
    })

    -- Blizzard moved its Arcane Blast entry from the spell (400574) to its aura
    -- (400573), so a Tracking Bar saved under the spell matched no entry.
    EllesmereUI.RegisterMigration({
        id          = "cdm_forever_arcane_blast_bar_v1",
        scope       = "specProfile",
        description = "Move Arcane Blast Tracking Bars to the spell ID Blizzard's Cooldown Manager lists the buff under.",
        body = function(ctx)
            local SPELL, AURA = 400574, 400573
            local tbb = ctx.specProfile.trackedBuffBars
            local bars = type(tbb) == "table" and tbb.bars
            if type(bars) ~= "table" then return end
            -- One entry feeds one bar: a bar already made for the aura keeps it.
            for _, b in ipairs(bars) do
                if b.trackType ~= "cooldown" and b.spellID == AURA then return end
            end
            for _, b in ipairs(bars) do
                if b.trackType ~= "cooldown" and not b.popularKey then
                    if b.spellID == SPELL then
                        b.spellID, b.baseSpellID = AURA, nil
                    elseif b.baseSpellID == SPELL then
                        b.baseSpellID = AURA
                    end
                end
            end
        end,
    })

    -- The same move for the buff's icon: its settings, the bars listing it and
    -- the Bar Glows watching it. A 400574 typed in on a bar is the cast: it stays.
    EllesmereUI.RegisterMigration({
        id          = "cdm_forever_arcane_blast_icon_v1",
        scope       = "specProfile",
        description = "Move the Arcane Blast buff icon's settings, places and Bar Glows to the spell ID Blizzard's Cooldown Manager lists the buff under.",
        body = function(ctx)
            local SPELL, AURA = 400574, 400573
            local prof = ctx.specProfile
            local typedAny = false
            for _, bs in pairs(type(prof.barSpells) == "table" and prof.barSpells or {}) do
                if type(bs) == "table" then
                    local typed = (type(bs.customSpellIDs) == "table" and bs.customSpellIDs[SPELL])
                        or (type(bs.customSpellDurations) == "table" and bs.customSpellDurations[SPELL])
                        or (type(bs.spellDurations) == "table" and bs.spellDurations[SPELL])
                    if typed then typedAny = true end
                    local hosted = bs.hostedBuffSpellIDs
                    if type(hosted) == "table" and hosted[SPELL] ~= nil then
                        if hosted[AURA] == nil then hosted[AURA] = hosted[SPELL] end
                        hosted[SPELL] = nil
                    end
                    local list = bs.assignedSpells
                    if type(list) == "table" then
                        local MARK = -2000000000   -- a buff shown on a cooldown bar: MARK - its spell ID
                        local has, hasMark = false, false
                        for i = 1, #list do
                            has = has or list[i] == AURA
                            hasMark = hasMark or list[i] == MARK - AURA
                        end
                        for i = 1, #list do
                            if list[i] == SPELL and not typed and not has then list[i] = AURA
                            elseif list[i] == MARK - SPELL and not hasMark then list[i] = MARK - AURA end
                        end
                    end
                end
            end
            local set = prof.spellSettingsBuff
            if type(set) == "table" and set[SPELL] ~= nil and set[AURA] == nil then
                set[AURA] = typedAny and type(set[SPELL]) == "table" and CopyTable(set[SPELL]) or set[SPELL]
                if not typedAny then set[SPELL] = nil end
            end
            local glows = type(prof.barGlows) == "table" and prof.barGlows.assignments
            for _, list in pairs(type(glows) == "table" and glows or {}) do
                for _, e in ipairs(list) do
                    if e.spellID == SPELL then e.spellID = AURA end
                    local c = type(e.conditions) == "table" and e.conditions[1]
                    if type(c) == "table" and tonumber(c.spellID) == SPELL then c.spellID = AURA end
                end
            end
        end,
    })
end

-- Player Aura Bars icons with a custom Icon Shape used to zoom the spell art far
-- past their Icon Zoom (the shaped icon grew past its button and still took the
-- zoom crop), so most players with a shape dragged Icon Zoom down to 0. Shaped
-- icons now take the crop an unshaped icon takes at the same zoom, where 0 shows
-- the whole art, its dark edge included. Every bar with a custom shape still at 0
-- moves to 6 (an unset zoom reads 5.5): the profile's own bars and every Spec
-- Override or Condition value stored for one, each entry's banked default
-- included, or leaving an override would write the 0 back. Unshaped bars never
-- zoomed wrong and keep their zoom. PROFILE scope on purpose: an export string
-- from before carries no stamp and is fixed as it is imported, while a profile
-- made from a fixed one inherits its stamp.
do
    local ZOOM = 0.06
    local UF = "EllesmereUIUnitFrames"
    local PAB_ROOT = UF .. "\31playerAuraBars"
    local PAB_PREFIX = PAB_ROOT .. "\30"
    local ZOOM_LEAF, SHAPE_LEAF = "\30iconZoom", "\30iconShape"
    local NIL_SENT = "__SPECOV_NIL__"   -- a stored "key removed" override value
    local OV_STORES = { "specOverrides", "condOverrides" }

    -- Player Aura Bars' own test (PabShapeActive): any shape but "none".
    local function Shaped(shape)
        return type(shape) == "string" and shape ~= "none"
    end

    -- Every bar table under t. Only a bar carries iconShape and iconZoom, so the
    -- walk needs no map of where bars live (the default bars, the custom lists,
    -- the per-spec buckets).
    local function FixTree(t, depth)
        if t.iconZoom == 0 and Shaped(t.iconShape) then t.iconZoom = ZOOM end
        if depth < 6 then
            for _, v in pairs(t) do
                if type(v) == "table" then FixTree(v, depth + 1) end
            end
        end
    end

    -- The bar table an override path names inside playerAuraBars (list indexes
    -- are stored as strings, as the override engine writes them).
    local function BarAt(pab, rel)
        local t = pab
        for seg in rel:gmatch("[^\30]+") do
            if type(t) ~= "table" then return nil end
            local v = t[seg]
            if v == nil then
                local n = tonumber(seg)
                if n then v = t[n] end
            end
            t = v
        end
        return type(t) == "table" and t or nil
    end

    -- One stored override value map: a whole subtree is walked like the
    -- profile's own bars; a lone zoom of 0 takes the shape this layer gives its
    -- bar (the layer's own value, else the profile's bar).
    local function FixMap(map, pab)
        for fkey, v in pairs(map) do
            if type(fkey) == "string"
                and (fkey == PAB_ROOT or fkey:sub(1, #PAB_PREFIX) == PAB_PREFIX) then
                if type(v) == "table" then
                    FixTree(v, 0)
                elseif v == 0 and fkey:sub(-#ZOOM_LEAF) == ZOOM_LEAF then
                    local bar = fkey:sub(1, -#ZOOM_LEAF - 1)
                    local shape = map[bar .. SHAPE_LEAF]
                    if shape == nil and pab then
                        local t = BarAt(pab, bar:sub(#PAB_PREFIX + 1))
                        shape = t and t.iconShape
                    end
                    if shape ~= NIL_SENT and Shaped(shape) then map[fkey] = ZOOM end
                end
            end
        end
    end

    EllesmereUI.RegisterMigration({
        id          = "pab_shaped_icon_zoom_v1",
        scope       = "profile",
        description = "Player Aura Bars: Icon Zoom 6 on bars with a custom Icon Shape left at 0 by the old shaped-icon over-zoom.",
        body = function(ctx)
            local prof = ctx.profile
            local addons = prof.addons
            local uf = type(addons) == "table" and addons[UF] or nil
            local pab = type(uf) == "table" and uf.playerAuraBars or nil
            if type(pab) ~= "table" then pab = nil end
            -- Overrides first: their shape test reads the profile's bars, which
            -- the pass below never changes the shape of anyway.
            for si = 1, #OV_STORES do
                local store = prof[OV_STORES[si]]
                if type(store) == "table" then
                    for _, entry in pairs(store) do
                        local values = type(entry) == "table" and entry.values
                        if type(values) == "table" then
                            for _, map in pairs(values) do
                                if type(map) == "table" then FixMap(map, pab) end
                            end
                        end
                    end
                end
            end
            if pab then FixTree(pab, 0) end
        end,
    })
end

--------------------------------------------------------------------------------
--  RAID FRAMES: THE BUFF MANAGER'S OVERWRITTEN DEFENSIVES FILTER
--
--  The Buff Manager page could overwrite the first filter of a profile's library
--  (Defensives, id 1) with a second, default Consumables filter under a new id.
--  Defensives was then added again at the end, at its defaults and under another
--  id, and every indicator that named id 1 lost it. A library holds one preset
--  twice in no other way (presets are added only when missing, never deleted),
--  and id 1 is always the first preset's.
--  Defensives goes back to id 1 and the first place, in the state it has now; an
--  assignment made to it since moves along. The second Consumables goes, its
--  assignments to the first one, unless the player changed it.
--------------------------------------------------------------------------------
do
    local function Changed(f)
        if (f.custom and next(f.custom)) or f.exact or f.foreverRanks then return true end
        -- A standalone build without the presets cannot tell: the player's filter stays.
        local presets = EllesmereUI.BUFF_PRESETS
        if not presets then return true end
        local curated = presets.spells[f.preset]
        for id, on in pairs(f.spells or {}) do
            local info = curated and curated[id]
            if info and on ~= not info.disabled then return true end
        end
        return false
    end

    -- One indicator: the assignment to filter id `from` becomes one to `to`. It is
    -- the later choice, so it wins over what the indicator says about `to`.
    local function Move(ind, from, to)
        local shown, hid, colors = ind.filters, ind.negFilters, ind.filterColors
        if shown and shown[from] then
            shown[from], shown[to] = nil, true
            if hid then hid[to] = nil end
        elseif hid and hid[from] then
            hid[from], hid[to] = nil, true
            if shown then shown[to] = nil end
        end
        if hid and not next(hid) then ind.negFilters = nil end
        if colors and colors[from] then colors[from], colors[to] = nil, colors[from] end
    end

    local function MoveAll(pay, moves)
        local specs = type(pay) == "table" and pay.specs
        if type(specs) ~= "table" then return end
        for _, bucket in pairs(specs) do
            local inds = type(bucket) == "table" and bucket.inds
            if type(inds) == "table" then
                for _, ind in pairs(inds) do
                    if type(ind) == "table" then
                        for from, to in pairs(moves) do Move(ind, from, to) end
                    end
                end
            end
        end
    end

    EllesmereUI.RegisterMigration({
        id          = "rf_bm_overwritten_defensives_v1",
        scope       = "profile",
        description = "Buff Manager: put back a Defensives filter the page overwrote with a second Consumables filter.",
        body = function(ctx)
            local prof = ctx.profile
            local rf = type(prof.addons) == "table" and prof.addons.EllesmereUIRaidFrames
            local b = type(rf) == "table" and rf.bm2
            local list = type(b) == "table" and type(b.filters) == "table" and b.filters.list
            local second = type(list) == "table" and list[1]
            if type(second) ~= "table" or second.preset ~= "consumables" or second.id == 1 then return end
            local first, def, defAt
            for i = 2, #list do
                local f = list[i]
                if f.id == 1 then return end
                if f.preset == "consumables" then first = first or f
                elseif f.preset == "defensives" then def, defAt = f, i end
            end
            if not first then return end

            local moves = {}
            if def then
                table.remove(list, defAt)
                moves[def.id] = 1
                def.id = 1
            else
                def = { id = 1, name = "Defensives", preset = "defensives", spells = {}, custom = {} }
            end
            if Changed(second) then
                table.insert(list, 1, def)
            else
                list[1] = def
                moves[second.id] = first.id
            end

            -- The live indicators and every override layout that holds its own.
            MoveAll(b, moves)
            local spec, cond = prof.specBmOverrides, prof.condBmOverrides
            for _, store in pairs({ spec, cond }) do
                if type(store) == "table" and type(store.layouts) == "table" then
                    for _, layer in pairs(store.layouts) do
                        MoveAll(type(layer) == "table" and layer.bm2, moves)
                    end
                end
            end
            local baseline = type(spec) == "table" and spec.baselineLayout
            MoveAll(type(baseline) == "table" and baseline.bm2, moves)
        end,
    })
end

--------------------------------------------------------------------------------
--  FRIENDS LIST -> BLIZZARD SKINS+
--
--  Retail's Friends List was a module of its own; it is the Window Skins
--  "Friends List" card now. The card's settings are account-wide, the module's
--  were per profile, so the active profile's become the card's: its tile settings
--  and auto-accept, and its look (a stock style = Blizz Default, else
--  EllesmereUI). A Friends List that was off on every character leaves the card
--  Off. The profile's own data stays.
--  For the characters whose Blizzard Skins+ is off (EllesmereUI_FriendsMove.lua,
--  suite only), unless it is on for all of them: friendsListMoved marks the
--  character of this login and chars[..].friendsMove every other one on file,
--  until the account's one popup; and friendsListOnly = "pending" says the
--  module was off on every character. That file makes it true as it turns the
--  module on, which then comes up with every other part off
--  (EUI_BlizzardSkin_Core.lua).
--  In the standalone Friends List the old data sits under the build's own module.
--------------------------------------------------------------------------------
if EUI_CLIENT_FOREVER ~= true then
    EllesmereUI.RegisterMigration({
        id          = "friends_list_into_window_skins_v1",
        scope       = "global",
        description = "Friends List: its settings move onto the Blizzard Skins+ Friends List card.",
        body = function(ctx)
            local db = ctx.db
            local prof = type(db.profiles) == "table" and db.profiles[db.activeProfile or "Default"]
            local addons = type(prof) == "table" and prof.addons
            local old = type(addons) == "table" and addons[STANDALONE and "EllesmereUIBlizzardSkin" or "EllesmereUIFriends"]
            local f = type(old) == "table" and type(old.friends) == "table" and old.friends
            -- A WoW Forever account's string never had the module: its card is its own.
            if not f and (STANDALONE or db.foreverLfgSkinSeeded) then return end
            if f then
                local card = type(db.friendsListCard) == "table" and db.friendsListCard or {}
                db.friendsListCard = card
                for _, k in ipairs({ "iconStyle", "classColorNames", "factionBanners", "showRegionIcons",
                                     "accentColors", "autoAcceptFriendInvites", "autoAcceptGuildInvites" }) do
                    card[k] = f[k]
                end
            end
            -- A folder that is not there reads as on.
            local function OffEverywhere(name)
                return not STANDALONE and C_AddOns.DoesAddOnExist(name) and C_AddOns.GetAddOnEnableState(name) == 0
            end
            if OffEverywhere("EllesmereUIFriends") then
                local card = db.friendsListCard
                if card then card.autoAcceptFriendInvites, card.autoAcceptGuildInvites = nil, nil end
                db.reskinSocialUI = false
                return
            end
            db.reskinSocialUI = nil
            local styles = type(db.blizzWindowSkinStyles) == "table" and db.blizzWindowSkinStyles or nil
            if f and (f.useBlizzardStyle or f.useClassicStyle) then
                if not styles then styles = {}; db.blizzWindowSkinStyles = styles end
                styles.socialui = "blizzard"
            elseif styles and styles.socialui == "blizzard" then
                styles.socialui = nil
            end
            -- 2: on for every character, so nobody loses the list.
            if STANDALONE or C_AddOns.GetAddOnEnableState("EllesmereUIBlizzardSkin") == 2 then return end
            db.friendsListMoved = true
            if type(db.chars) == "table" then
                for _, c in pairs(db.chars) do
                    if type(c) == "table" then c.friendsMove = true end
                end
            end
            if OffEverywhere("EllesmereUIBlizzardSkin") then db.friendsListOnly = "pending" end
        end,
    })
end

--------------------------------------------------------------------------------
--  WOW FOREVER: ONE-TIME BUFF CLEAR
--
--  On WoW Forever only, each piece of buff data is cleared once:
--    * Raid Frames Buff Manager (live store and override forks): left with no
--      indicator groups in any bucket. Its filter library, its icon zoom, the
--      Debuff Manager and every other Raid Frames setting stay.
--    * Player Aura Bars, buff side: back to a new profile's state (the Buffs
--      bar on All Buffs, custom buff bars gone, the module re-seeds its own
--      disabled External Defensives bar). Debuff bars, both filter libraries,
--      layout and style stay.
--  Every write lives in this block and re-checks the client at the moment it
--  writes. Hook sites only call EllesmereUI.FvBW, which stays nil on every
--  other client (the block defines nothing there).
--
--  CONTRACT: the key "fvBuffWipe" marks data that went through the clear (or
--  was born on WoW Forever after it). It sits INSIDE the data it certifies, so
--  every path that moves the data moves the mark:
--    bm2.fvBuffWipe                   Raid Frames live store
--    specBmOverrides.fvBuffWipe and   Buff Manager fork stores (profile root):
--    condBmOverrides.fvBuffWipe       one unit, marked when either root has it
--    playerAuraBars.fvBuffWipe        Unit Frames
--  PRESENCE = cleared; the value is never compared. The name is frozen saved
--  data: a second clear must use a NEW key. It is in no defaults table (a
--  default would stamp data without clearing it).
--  Imports: fork stores that arrive in the same string as a marked live store
--  were banked from cleared data, so they take the mark as they are.
--  The account flag "forever_buff_wipe_sweep_v1" (EllesmereUIDB._migrations)
--  records the one login that also strips Player Aura Bars buff overrides from
--  profiles holding no Player Aura Bars table (data older than this block).
--
--  WOW FOREVER: BUFF MANAGER STARTER SEED
--
--  Retail's per-bucket starter groups never seed on WoW Forever. Instead the
--  Raid Frames Buff Manager gets two All Specs groups, once per store, when
--  the profile holds no indicator group anywhere (the live store and every
--  override fork layer, each after its clear above):
--    * "Defensives & Consumables": icons at the center growing both ways, any
--      caster, the Defensives, Externals and Consumables filters.
--    * "Core Healing Buffs": icons at the top right growing left, own casts
--      only, the Core Healing Buffs filter.
--  Both go into the base Buff Manager only: the live store while it holds the
--  base (no fork live), and the banked baseline layer whenever one exists, so
--  a repaint of the base keeps them. Fork layers are never seeded. It is
--  decided only while the live store holds the layer the spec root's pointer
--  names: never between a layer paint and the pointer's move, never during an
--  editing session.
--  CONTRACT: the key "fvBmSeed" (bm2.fvBmSeed, beside the clear's mark) marks
--  a store whose seed was decided: seeded, or passed over because a group
--  already existed. Same rules as "fvBuffWipe": presence only, frozen name, in
--  no defaults table, and it travels with the data, so a store that arrives
--  marked is never seeded.
--------------------------------------------------------------------------------
do
    local ADDON_NAME = ...

    -- The interface number, read directly: WoW Forever reports 16000-19999
    -- (the client gate's own band); retail and the PTR report 120100+.
    local function TocForever()
        local toc = select(4, GetBuildInfo())
        return type(toc) == "number" and toc >= 16000 and toc < 20000
    end
    -- Two independent client checks: the suite's flag and the raw interface
    -- number. Tested here and again inside every function that writes.
    local function ClientOK()
        return EllesmereUI ~= nil and EllesmereUI.IS_FOREVER == true and TocForever()
    end

    if ClientOK() then
        local KEY = "fvBuffWipe"
        local SWEEP_ID = "forever_buff_wipe_sweep_v1"
        local UF, RF = "EllesmereUIUnitFrames", "EllesmereUIRaidFrames"
        local PS = "\30"
        local OV_STORES = { "specOverrides", "condOverrides" }

        -- Default Buffs bar CONTENT fields (what it shows); layout and style stay.
        local BUFF_CONTENT = { "showAllBuffs", "hasDuration", "filters", "negFilters",
            "spells", "blacklist", "ownOnlySpells", "enabled" }

        -- Unit Frames setting paths the clear empties (an override entry on one,
        -- or under one, would re-apply cleared content), plus the mark's own.
        local PAB_PATH = "playerAuraBars" .. PS
        local MARK_PATH = PAB_PATH .. KEY
        local CLEARED_PATHS = { PAB_PATH .. "customBuffBars",
            PAB_PATH .. "defaultExternalDefensives", PAB_PATH .. "extDefPos",
            PAB_PATH .. "pabExtDefSeeded", MARK_PATH, "externalDefensives" }
        for i = 1, #BUFF_CONTENT do
            CLEARED_PATHS[#CLEARED_PATHS + 1] = PAB_PATH .. "defaultBuffs" .. PS .. BUFF_CONTENT[i]
        end

        -- Failures go to the migration error log, read at failure time; nothing
        -- is printed.
        local function Log(err)
            local t = EllesmereUI._migrationErrors
            if type(t) == "table" then
                t[#t + 1] = { id = "forever_buff_wipe", scope = "profile",
                    err = tostring(err), time = GetTime() }
            end
        end

        -- A blank Buff Manager payload: Raid Frames' own "empty" preset (every key
        -- that would seed content is pre-seeded EMPTY, so the data also reads
        -- blank on retail), else plain empty maps. Fresh tables on every call.
        local function BlankFork()
            local fn = _G._ERF_BM2PresetFork
            if type(fn) == "function" then
                local ok, f = pcall(fn, "empty")
                if ok and type(f) == "table" and type(f.specs) == "table"
                    and type(f.seeded) == "table" then
                    return f
                end
                Log(ok and "blank payload without specs/seeded maps" or f)
            end
            return { specs = {}, seeded = {} }
        end

        -- Planned writes: (table, key, value) triples plus array removals (in
        -- descending index order per array), built without writing and then
        -- committed as plain assignments, so a commit cannot stop halfway.
        local function Put(plan, t, k, v)
            local n = plan.n + 1
            plan.n = n
            plan[n * 3 - 2], plan[n * 3 - 1], plan[n * 3] = t, k, v
        end
        local function Commit(plan)
            for i = 1, plan.n do
                local t, k = plan[i * 3 - 2], plan[i * 3 - 1]
                t[k] = plan[i * 3]
            end
            local rm = plan.rm
            for i = 1, #rm, 2 do table.remove(rm[i], rm[i + 1]) end
        end

        -- An override fkey on a cleared Unit Frames path (markOnly: the mark's
        -- own path alone).
        local function Cleared(fkey, markOnly)
            if type(fkey) ~= "string" then return false end
            local folder, path = fkey:match("^([^\31]+)\31(.*)$")
            if folder ~= UF or not path then return false end
            if markOnly then return path == MARK_PATH end
            for i = 1, #CLEARED_PATHS do
                local base = CLEARED_PATHS[i]
                if path == base or path:sub(1, #base + 1) == base .. PS then return true end
            end
            local _, e = path:find("^playerAuraBars\30pabSpecBars\30[^\30]+\30buffBars")
            return e ~= nil and (e == #path or path:sub(e + 1, e + 1) == PS)
        end

        -- Override entries (the spec and condition stores of a profile root) lose
        -- every matching path from every value map; an entry whose default map
        -- is left empty is removed, as the override engine's own prune does.
        local function PlanStrip(prof, plan, markOnly)
            if type(prof) ~= "table" then return end
            for si = 1, #OV_STORES do
                local store = prof[OV_STORES[si]]
                if type(store) == "table" then
                    for i = #store, 1, -1 do
                        local e = store[i]
                        local vals = type(e) == "table" and e.values
                        if type(vals) == "table" then
                            for _, m in pairs(vals) do
                                if type(m) == "table" then
                                    for fkey in pairs(m) do
                                        if Cleared(fkey, markOnly) then Put(plan, m, fkey, nil) end
                                    end
                                end
                            end
                            local def = vals.default
                            if type(def) == "table" then
                                local hit, left = false, false
                                for fkey in pairs(def) do
                                    if Cleared(fkey, markOnly) then hit = true else left = true end
                                end
                                if hit and not left then
                                    plan.rm[#plan.rm + 1] = store
                                    plan.rm[#plan.rm + 1] = i
                                end
                            end
                        end
                    end
                end
            end
        end

        local function CollectIds(list, set)
            if type(list) ~= "table" then return end
            for i = 1, #list do
                local bar = list[i]
                if type(bar) == "table" and bar.id ~= nil then set[bar.id] = true end
            end
        end

        -- Player Aura Bars buff side (s = the playerAuraBars table). Only keys that
        -- exist are written, so a table with no buff content gets only the mark.
        -- Kept: debuff bars and their per-spec disables, both filter libraries,
        -- the bar id counter, the one-shot flags, layout and style.
        local function PlanPAB(s, plan)
            local buffIds, debuffIds = {}, {}
            CollectIds(s.customBuffBars, buffIds)
            CollectIds(s.customDebuffBars, debuffIds)
            local st = s.pabSpecBars
            if type(st) == "table" then
                for _, bk in pairs(st) do
                    if type(bk) == "table" then
                        CollectIds(bk.buffBars, buffIds)
                        CollectIds(bk.debuffBars, debuffIds)
                    end
                end
                -- Every bucket (role buckets included) loses its buff bars and the
                -- per-spec disables of removed buff bars; an id a debuff bar also
                -- carries keeps its entry.
                for _, bk in pairs(st) do
                    if type(bk) == "table" then
                        local bb = bk.buffBars
                        if type(bb) == "table" and next(bb) ~= nil then Put(plan, bk, "buffBars", {}) end
                        local dis = bk.inhDis
                        if type(dis) == "table" then
                            for id in pairs(dis) do
                                if buffIds[id] and not debuffIds[id] then Put(plan, dis, id, nil) end
                            end
                        end
                    end
                end
            end
            -- nil content = a new profile's Buffs bar: All Buffs on, bar shown.
            local d = s.defaultBuffs
            if type(d) == "table" then
                for i = 1, #BUFF_CONTENT do
                    local f = BUFF_CONTENT[i]
                    if d[f] ~= nil then Put(plan, d, f, nil) end
                end
            end
            local cb = s.customBuffBars
            if type(cb) == "table" and next(cb) ~= nil then Put(plan, s, "customBuffBars", {}) end
            -- The retired External Defensives sources and the seed flag: the module
            -- re-seeds a new profile's disabled bar at its next build.
            if s.defaultExternalDefensives ~= nil then Put(plan, s, "defaultExternalDefensives", nil) end
            if s.extDefPos ~= nil then Put(plan, s, "extDefPos", nil) end
            if s.pabExtDefSeeded ~= nil then Put(plan, s, "pabExtDefSeeded", nil) end
        end

        local function PlanUF(uf, s, prof, strip, plan)
            if s then PlanPAB(s, plan) end
            if uf and uf.externalDefensives ~= nil then Put(plan, uf, "externalDefensives", nil) end
            if strip then PlanStrip(prof, plan, strip == "mark") end
        end

        -- Import only (pd = the payload's profile root, before anything runs):
        -- fork stores that arrive beside a marked live Buff Manager were banked
        -- from cleared data (here, or on the other client from a profile that
        -- came from here), so they take the mark as they are and are never
        -- cleared. Decided from the payload alone, never at run time: a live
        -- store is marked before its profile's forks are first read.
        local function TrustForks(pd)
            local s, c = pd.specBmOverrides, pd.condBmOverrides
            local sT, cT = type(s) == "table", type(c) == "table"
            if not (sT or cT) then return end
            if (sT and s[KEY] ~= nil) or (cT and c[KEY] ~= nil) then return end
            local addons = pd.addons
            local rf = type(addons) == "table" and addons[RF] or nil
            local b = type(rf) == "table" and rf.bm2 or nil
            if type(b) ~= "table" or b[KEY] == nil then return end
            if not ClientOK() then return end
            if sT then s[KEY] = 1 end
            if cT then c[KEY] = 1 end
        end

        local FvBW = { KEY = KEY, ClientOK = ClientOK }

        -- Raid Frames live store (p = the Raid Frames profile): every indicator
        -- group in every bucket goes, replaced by the blank payload, and the mark
        -- lands in the same assignment. The filter library stays (Player Aura
        -- Bars' copy buttons share it). Returns the marked store, nil when
        -- nothing was written.
        function FvBW.ClearBM(p)
            if type(p) ~= "table" then return nil end
            local b = p.bm2
            if type(b) == "table" and b[KEY] ~= nil then return nil end
            if not ClientOK() then return nil end
            local f = BlankFork()
            if type(b) == "table" then
                local filters = b.filters
                if type(filters) ~= "table" then filters = { nextId = 1, list = {} } end
                b.filters, b.specs, b.seeded, b[KEY] = filters, f.specs, f.seeded, 1
            else
                b = { filters = { nextId = 1, list = {} }, specs = f.specs, seeded = f.seeded, [KEY] = 1 }
                p.bm2 = b
            end
            return b
        end

        -- Seed gate: retail's per-bucket starter groups never seed on WoW Forever
        -- (its own starter seed is FvBW.SeedStarter). Guarantees the bucket
        -- exists with an indicator array (so the retired editor fallback never
        -- runs) and is marked seeded. False only when the client check fails.
        function FvBW.SeedEmpty(b, key)
            if type(b) ~= "table" or key == nil then return false end
            local specs, seeded = b.specs, b.seeded
            local bk = type(specs) == "table" and specs[key] or nil
            if type(bk) == "table" and type(bk.inds) == "table" and type(bk.nextId) == "number"
                and type(seeded) == "table" and seeded[key] then
                return true
            end
            if not ClientOK() then return false end
            if type(specs) ~= "table" then specs = {}; b.specs = specs end
            if type(seeded) ~= "table" then seeded = {}; b.seeded = seeded end
            if type(bk) ~= "table" then
                specs[key] = { nextId = 1000001, inds = {} }
            else
                if type(bk.inds) ~= "table" then bk.inds = {} end
                if type(bk.nextId) ~= "number" then
                    local top = 1000000
                    for i = 1, #bk.inds do
                        local ind = bk.inds[i]
                        local id = type(ind) == "table" and tonumber(ind.id) or nil
                        if id and id > top then top = id end
                    end
                    bk.nextId = top + 1
                end
            end
            seeded[key] = true
            return true
        end

        -- A fork layer with no v2 payload gets a blank one instead of being
        -- converted from its retired legacy fields. False only when the client
        -- check fails.
        function FvBW.BlankLayer(layer)
            if type(layer) ~= "table" or not ClientOK() then return false end
            layer.bm2 = BlankFork()
            return true
        end

        -- Buff Manager fork stores (prof = a profile root): one unit, cleared once.
        -- Every layer's v2 payload becomes blank (the rest of each layer, its
        -- icon zoom included, stays), then every existing root is stamped; a
        -- root created on this client is stamped at birth, and a root born
        -- beside a marked one joins its mark. Waits while Raid Frames is not
        -- loaded: nothing can bank into or apply from a store then.
        function FvBW.BmForks(prof)
            if type(prof) ~= "table" then return end
            local s, c = prof.specBmOverrides, prof.condBmOverrides
            local sT, cT = type(s) == "table", type(c) == "table"
            if not (sT or cT) then return end
            local sM, cM = sT and s[KEY] ~= nil, cT and c[KEY] ~= nil
            if sM or cM then
                if ((sT and not sM) or (cT and not cM)) and ClientOK() then
                    if sT and not sM then s[KEY] = 1 end
                    if cT and not cM then c[KEY] = 1 end
                end
                return
            end
            if not ClientOK() then return end
            if type(_G._ERF_BM2PresetFork) ~= "function" then return end
            local layers = {}
            if sT then
                if type(s.layouts) == "table" then
                    for _, l in pairs(s.layouts) do
                        if type(l) == "table" then layers[#layers + 1] = l end
                    end
                end
                if type(s.baselineLayout) == "table" then layers[#layers + 1] = s.baselineLayout end
            end
            if cT and type(c.layouts) == "table" then
                for _, l in pairs(c.layouts) do
                    if type(l) == "table" then layers[#layers + 1] = l end
                end
            end
            local blanks = {}
            for i = 1, #layers do blanks[i] = BlankFork() end
            for i = 1, #layers do layers[i].bm2 = blanks[i] end
            if sT then s[KEY] = 1 end
            if cT then c[KEY] = 1 end
        end

        -- Buff Manager starter seed (see the banner); "fvBmSeed" is its mark.
        local SEED_KEY = "fvBmSeed"

        -- True when any bucket of a v2 specs map holds an indicator group.
        local function HasGroups(specs)
            if type(specs) ~= "table" then return false end
            for _, bk in pairs(specs) do
                local inds = type(bk) == "table" and bk.inds
                if type(inds) == "table" and next(inds) ~= nil then return true end
            end
            return false
        end

        -- A fork layer's v2 payload holds a group. A layer with no v2 payload
        -- applies blank on this client.
        local function LayerHasGroups(l)
            local pay = type(l) == "table" and l.bm2
            return type(pay) == "table" and HasGroups(pay.specs)
        end
        -- A fork root (st) has such a layer: its layouts, or the spec root's
        -- banked baseline.
        local function ForkHasGroups(st)
            if type(st) ~= "table" then return false end
            if type(st.layouts) == "table" then
                for _, l in pairs(st.layouts) do
                    if LayerHasGroups(l) then return true end
                end
            end
            return LayerHasGroups(st.baselineLayout)
        end

        -- Adds the two starter groups to the "allspecs" bucket of a v2 payload
        -- (the live store or a layer's), marked seeded. ids = preset key ->
        -- filter id in the profile's filter library. Fresh tables every call.
        local function SeedAllSpecs(pay, ids)
            local specs, seeded = pay.specs, pay.seeded
            if type(specs) ~= "table" then specs = {}; pay.specs = specs end
            if type(seeded) ~= "table" then seeded = {}; pay.seeded = seeded end
            local bk = specs.allspecs
            if type(bk) ~= "table" then bk = {}; specs.allspecs = bk end
            local inds = bk.inds
            if type(inds) ~= "table" then inds = {}; bk.inds = inds end
            local n = type(bk.nextId) == "number" and bk.nextId or 1000001
            local center = { id = n, enabled = true, type = "icon",
                name = "Defensives & Consumables", ownOnly = false,
                filters = {}, spells = {},
                position = "CENTER", growDirection = "CENTER", size = 18 }
            if ids.defensives then center.filters[ids.defensives] = true end
            if ids.externals then center.filters[ids.externals] = true end
            if ids.consumables then center.filters[ids.consumables] = true end
            local corner = { id = n + 1, enabled = true, type = "icon",
                name = "Core Healing Buffs", ownOnly = true,
                filters = {}, spells = {},
                position = "TOPRIGHT", growDirection = "LEFT", size = 18 }
            if ids.coreheals then corner.filters[ids.coreheals] = true end
            inds[#inds + 1] = center
            inds[#inds + 1] = corner
            bk.nextId = n + 2
            seeded.allspecs = true
        end

        -- The layer the last Buff Manager paint copied into a live store,
        -- recorded by Raid Frames at the paint. Runtime only, never saved.
        local painted = nil
        function FvBW.Painted(layer) painted = layer end

        -- The slot a layer table fills in a profile's fork roots (s = spec
        -- root, c = condition root): false = the baseline, a spec group id,
        -- "cond:<id>" = a condition's layer, nil = none of them (another
        -- profile's layer, or one a harvest has since replaced).
        local function SlotOf(l, s, c)
            if type(s) == "table" then
                if l == s.baselineLayout then return false end
                if type(s.layouts) == "table" then
                    for k, v in pairs(s.layouts) do
                        if v == l then return k end
                    end
                end
            end
            if type(c) == "table" and type(c.layouts) == "table" then
                for k, v in pairs(c.layouts) do
                    if v == l then return "cond:" .. k end
                end
            end
            return nil
        end

        -- Raid Frames live store (p = the Raid Frames profile, b = its store),
        -- called once the preset filters exist: the starter seed, decided once
        -- per store and only after the store's clear. Returns true when the
        -- live store gained the groups.
        function FvBW.SeedStarter(p, b)
            if type(p) ~= "table" or type(b) ~= "table" then return false end
            if b[SEED_KEY] ~= nil or b[KEY] == nil then return false end
            -- An editing session holds a conditional fork live: decided after it.
            if EllesmereUI._bmSessionGid ~= nil then return false end
            local ids = {}
            local list = type(b.filters) == "table" and b.filters.list
            if type(list) == "table" then
                for i = 1, #list do
                    local f = list[i]
                    if type(f) == "table" and f.preset ~= nil and f.id ~= nil then
                        ids[f.preset] = f.id
                    end
                end
            end
            -- Waits for the filter library.
            if not (ids.defensives or ids.externals or ids.consumables or ids.coreheals) then
                return false
            end
            if not ClientOK() then return false end
            -- The profile root holding this store: the fork stores live there.
            local db = EllesmereUIDB
            local profiles = type(db) == "table" and db.profiles
            if type(profiles) ~= "table" then return false end
            local prof = profiles[db.activeProfile or "Default"]
            local addons = type(prof) == "table" and prof.addons
            if not (type(addons) == "table" and addons[RF] == p) then
                prof = nil
                for _, pd in pairs(profiles) do
                    addons = type(pd) == "table" and pd.addons
                    if type(addons) == "table" and addons[RF] == p then prof = pd; break end
                end
                if not prof then return false end
            end
            -- The fork stores' own one-time clear comes first.
            FvBW.BmForks(prof)
            local s, c = prof.specBmOverrides, prof.condBmOverrides
            if HasGroups(b.specs) or ForkHasGroups(s) or ForkHasGroups(c) then
                b[SEED_KEY] = 1
                return false
            end
            -- The slot the live store banks into: a fork when the spec root's
            -- pointer names an existing layer, else the base (a dangling
            -- pointer banks live into the baseline, as the harvest does).
            local a = type(s) == "table" and s.active or nil
            local live = false
            if type(a) == "number" then
                if type(s.layouts) == "table" and s.layouts[a] ~= nil then live = a end
            elseif type(a) == "string" then
                local gid = tonumber(a:match("^cond:(%d+)$"))
                if gid ~= nil and type(c) == "table" and type(c.layouts) == "table"
                    and c.layouts[gid] ~= nil then
                    live = "cond:" .. gid
                end
            end
            -- Mid-paint: the live store already holds a layer of this profile
            -- that the pointer has not moved to yet (it moves after the paint's
            -- refresh returns). Decided at the next read, once they agree.
            if painted ~= nil then
                local ps = SlotOf(painted, s, c)
                if ps ~= nil and ps ~= live then return false end
            end
            local forkLive = live ~= false
            local bl = type(s) == "table" and s.baselineLayout or nil
            if type(bl) ~= "table" then bl = nil end
            if not forkLive then SeedAllSpecs(b, ids) end
            if bl then
                if type(bl.bm2) ~= "table" then bl.bm2 = BlankFork() end
                SeedAllSpecs(bl.bm2, ids)
            end
            b[SEED_KEY] = 1
            return not forkLive
        end

        -- Player Aura Bars (uf = a Unit Frames profile, prof = its profile root
        -- for the override strip, mode = "first" | "login" | "import" | "live"):
        --   unmarked table: clear + mark, plus the override strip except "live";
        --   marked table: nothing, except an import drops mark-path entries;
        --   no table: the retired External Defensives source is cleared (every
        --     mode but "live"), and "import" (a payload's stores cannot vouch for
        --     data they did not arrive with) and "first" (the account's one
        --     sweep of data older than this block) strip the stores anyway.
        -- A planning error still stamps the mark (logged): never cleared twice.
        function FvBW.ProcessUF(uf, prof, mode)
            local ufT = type(uf) == "table"
            local s = ufT and uf.playerAuraBars or nil
            local sT = type(s) == "table"
            local strip, clear
            if sT and s[KEY] ~= nil then
                if mode ~= "import" then return end
                strip = "mark"
            elseif sT then
                clear = true
                if mode ~= "live" then strip = "full" end
            elseif mode == "live" then
                return
            elseif ufT and uf.externalDefensives ~= nil then
                clear = true
                strip = "full"
            elseif mode == "import" or mode == "first" then
                strip = "full"
            else
                return
            end
            if not ClientOK() then return end
            local plan = { n = 0, rm = {} }
            local ok, err = pcall(PlanUF, clear and ufT and uf or nil,
                clear and sT and s or nil, prof, strip, plan)
            if ok then Commit(plan) else Log(err) end
            if clear and sT then s[KEY] = 1 end
        end

        -- Profile-level entry (pd = a profile root: stored, or an import payload).
        function FvBW.ProcessProfile(pd, mode)
            if type(pd) ~= "table" then return end
            local addons = pd.addons
            FvBW.ProcessUF(type(addons) == "table" and addons[UF] or nil, pd, mode)
            if mode == "import" then TrustForks(pd) end
        end

        EllesmereUI.FvBW = FvBW

        -- Login sweep (Player Aura Bars): every stored profile, at this addon's
        -- own ADDON_LOADED -- in the suite before any child opens its profile --
        -- and before anything can switch, sync or copy one. The vararg name stays
        -- correct in standalone builds. The account's first pass with this block
        -- runs in "first" mode; the flag is written on every pass, so an account
        -- that starts with no profiles never runs one.
        local boot = CreateFrame("Frame")
        boot:RegisterEvent("ADDON_LOADED")
        boot:SetScript("OnEvent", function(self, _, name)
            if name ~= ADDON_NAME then return end
            self:UnregisterEvent("ADDON_LOADED")
            local db = EllesmereUIDB
            if type(db) ~= "table" or not ClientOK() then return end
            local flags = db._migrations
            if type(flags) ~= "table" then flags = {}; db._migrations = flags end
            local mode = flags[SWEEP_ID] and "login" or "first"
            local profiles = db.profiles
            if type(profiles) == "table" then
                for _, pd in pairs(profiles) do FvBW.ProcessProfile(pd, mode) end
            end
            flags[SWEEP_ID] = true
        end)
    end
end

--------------------------------------------------------------------------------
--  WoW Forever snapshot switch: accounts from the base-layout era (one-time).
--  A fresh WoW Forever install now snapshots Blizzard's layout through the same
--  module captures as retail. An account that already ran EllesmereUI there
--  started from the old fixed base layout, with those captures switched off, so
--  it is frozen to exactly what those builds gave it: no capture runs for it
--  (Action Bars, Cooldown Manager, the minimap and the chat genesis), on old or
--  new characters, and its positions stay as they are. Its Edit Mode layouts
--  are never read or written.
--  Detection, once per account as the saved data loads (Lite's
--  OnSavedVariablesLoaded: before any module opens its profile, merges its
--  defaults or reads a capture flag, in the suite and in every standalone):
--  any Edit Mode layout stamp of the old writer (foreverEditModeSeen) or any
--  stored profile data. The flag is written first, so an account that starts
--  empty is never mistaken for one later. Two client checks, as the buff clear
--  above: the suite's flag and the raw interface number.
--------------------------------------------------------------------------------
do
    local FLAG = "forever_snapshot_legacy_v1"

    local function ClientOK()
        local toc = select(4, GetBuildInfo())
        return EllesmereUI ~= nil and EllesmereUI.IS_FOREVER == true
            and type(toc) == "number" and toc >= 16000 and toc < 20000
    end

    local function Sub(t, key)
        if type(t[key]) ~= "table" then t[key] = {} end
        return t[key]
    end

    -- True when the account holds data from an earlier WoW Forever session.
    local function HadData(db)
        if type(db.foreverEditModeSeen) == "table" and next(db.foreverEditModeSeen) then return true end
        if type(db.profiles) == "table" then
            for _, prof in pairs(db.profiles) do
                if type(prof) == "table" and type(prof.addons) == "table" and next(prof.addons) then
                    return true
                end
            end
        end
        return false
    end

    -- One stored profile, frozen to what the base-layout builds gave it:
    --   minimap: never captured -> the old WoW Forever size, no capture;
    --   chat: the old genesis rule (a pre-ownership position is dropped) with
    --     the old WoW Forever spot in place of a live read;
    --   the two WoW Forever defaults that changed (tabs inside the chat panel,
    --     Blizzard's XP / reputation bars) keep the old default where unset.
    local function FreezeProfile(prof)
        if type(prof) ~= "table" then return end
        local addons = Sub(prof, "addons")
        local mm = Sub(Sub(addons, "EllesmereUIMinimap"), "minimap")
        if not mm._capturedOnce then
            mm._capturedOnce = true
            if mm.mapSize == nil then mm.mapSize = 200 end
        end
        local chat = Sub(Sub(addons, "EllesmereUIChat"), "chat")
        if chat._chatPosOwnership ~= 1 then
            chat._chatPosOwnership = 1
            chat.chatPosition = nil
        end
        if chat.chatPosition == nil then
            chat.chatPosition = { point = "BOTTOMLEFT", relPoint = "BOTTOMLEFT", x = 63.33, y = 108.17 }
        end
        if chat.extendBgBehindTabs == nil then chat.extendBgBehindTabs = false end
        local ab = Sub(addons, "EllesmereUIActionBars")
        if ab.useBlizzardDataBars == nil then ab.useBlizzardDataBars = false end
    end

    if ClientOK() then
        EllesmereUI.Lite.OnSavedVariablesLoaded(function()
            if not ClientOK() then return end
            local db = EllesmereUIDB
            if type(db) ~= "table" then
                -- A brand-new account (no saved data yet): nothing to freeze. It is
                -- marked once its saved data exists, so its own first session's data
                -- never reads as the old layout's next time.
                local f = CreateFrame("Frame")
                f:RegisterEvent("PLAYER_LOGIN")
                f:SetScript("OnEvent", function(self)
                    self:UnregisterAllEvents()
                    local d = EllesmereUIDB
                    if type(d) == "table" then Sub(d, "_migrations")[FLAG] = true end
                end)
                return
            end
            local flags = Sub(db, "_migrations")
            if flags[FLAG] then return end
            flags[FLAG] = true
            if not HadData(db) then return end
            db._capturedOnce_EAB = true
            db._capturedOnce_CDM = true
            if type(db.profiles) == "table" then
                for _, prof in pairs(db.profiles) do FreezeProfile(prof) end
            end
        end)
    end
end

--------------------------------------------------------------------------------
--  WoW Forever: Nameplates Enemy Buff Filter to Show All (one-time).
--  Show All is the WoW Forever default (every enemy buff, unfiltered). An
--  account that already ran EllesmereUI there is moved to it once: the filter
--  in every stored profile's Nameplates data and every Spec Override value
--  stored for it (a stored "key not present" mark already reads the default).
--  Profiles made afterwards start on the default and keep whatever is picked.
--  Account flag, written before the pass; a brand-new account is marked once
--  its saved data exists. Two client checks, as the blocks above.
--------------------------------------------------------------------------------
do
    local FLAG = "forever_np_buff_showall_v1"
    -- Spec Override value key: the module folder, "\31", then the key path
    -- (EllesmereUI_SpecOverrides.lua's stored format), and its "not present"
    -- mark.
    local OVERRIDE_KEY = "EllesmereUINameplates\31npEnemyBuffFilter"
    local NIL_SENT = "__SPECOV_NIL__"

    local function ClientOK()
        local toc = select(4, GetBuildInfo())
        return EllesmereUI ~= nil and EllesmereUI.IS_FOREVER == true
            and type(toc) == "number" and toc >= 16000 and toc < 20000
    end

    local function MoveProfile(prof)
        if type(prof) ~= "table" then return end
        local np = type(prof.addons) == "table" and prof.addons.EllesmereUINameplates
        if type(np) == "table" then np.npEnemyBuffFilter = "showall" end
        if type(prof.specOverrides) ~= "table" then return end
        for _, entry in pairs(prof.specOverrides) do
            local values = type(entry) == "table" and entry.values
            if type(values) == "table" then
                for _, bucket in pairs(values) do
                    if type(bucket) == "table" then
                        local v = bucket[OVERRIDE_KEY]
                        if v ~= nil and v ~= NIL_SENT then bucket[OVERRIDE_KEY] = "showall" end
                    end
                end
            end
        end
    end

    if ClientOK() then
        _accountSteps[FLAG] = MoveProfile
        EllesmereUI.Lite.OnSavedVariablesLoaded(function()
            if not ClientOK() then return end
            local db = EllesmereUIDB
            if type(db) ~= "table" then
                -- A brand-new account: nothing to move. Marked at login, so
                -- its own first session's choices are never overwritten.
                local f = CreateFrame("Frame")
                f:RegisterEvent("PLAYER_LOGIN")
                f:SetScript("OnEvent", function(self)
                    self:UnregisterAllEvents()
                    local d = EllesmereUIDB
                    if type(d) == "table" then
                        if type(d._migrations) ~= "table" then d._migrations = {} end
                        d._migrations[FLAG] = true
                    end
                end)
                return
            end
            if type(db._migrations) ~= "table" then db._migrations = {} end
            if db._migrations[FLAG] then return end
            db._migrations[FLAG] = true
            if type(db.profiles) == "table" then
                for _, prof in pairs(db.profiles) do MoveProfile(prof) end
            end
        end)
    end
end

--------------------------------------------------------------------------------
--  WoW Forever: Nameplates Elite/Rare Indicator off on the WoW Forever look
--  (one-time). That look drew no elite or rare marks whatever the box said;
--  it now follows the box like every other look, and its own seed starts the
--  box unchecked (NP_SeedForever). Every stored profile already on that look
--  gets the same once: the value the other looks share is banked in its
--  Forever-only style slot (it comes back on the way out), then the box is
--  unchecked and the seed's stamp set, so the seed never runs over it again.
--  Spec Override values stay as they are (an override wins over a look's
--  seed, as on the Style page). Account flag, written before the pass; a
--  brand-new account is marked once its saved data exists. Two client
--  checks, as the blocks above.
--------------------------------------------------------------------------------
do
    local FLAG = "forever_np_rare_box_v1"

    local function ClientOK()
        local toc = select(4, GetBuildInfo())
        return EllesmereUI ~= nil and EllesmereUI.IS_FOREVER == true
            and type(toc) == "number" and toc >= 16000 and toc < 20000
    end

    local function MoveProfile(prof)
        if type(prof) ~= "table" then return end
        local np = type(prof.addons) == "table" and prof.addons.EllesmereUINameplates
        if type(np) ~= "table" or np.foreverRareSeeded then return end
        -- The WoW Forever look: its flag rides a set Blizzard flag, and a
        -- Classic flag wins over both.
        if np.useClassicStyle or not (np.useBlizzardStyle and np.useForeverStyle) then return end
        local s = np._foreverStyleSlots
        if type(s) ~= "table" then s = {}; np._foreverStyleSlots = s end
        local eui = s.eui
        if type(eui) ~= "table" then eui = {}; s.eui = eui end
        eui.classificationHideRare = np.classificationHideRare
        np.classificationHideRare = true
        np.foreverRareSeeded = true
    end

    if ClientOK() then
        _accountSteps[FLAG] = MoveProfile
        EllesmereUI.Lite.OnSavedVariablesLoaded(function()
            if not ClientOK() then return end
            local db = EllesmereUIDB
            if type(db) ~= "table" then
                -- A brand-new account: nothing to move. Marked at login, so
                -- its own first session's choices are never overwritten.
                local f = CreateFrame("Frame")
                f:RegisterEvent("PLAYER_LOGIN")
                f:SetScript("OnEvent", function(self)
                    self:UnregisterAllEvents()
                    local d = EllesmereUIDB
                    if type(d) == "table" then
                        if type(d._migrations) ~= "table" then d._migrations = {} end
                        d._migrations[FLAG] = true
                    end
                end)
                return
            end
            if type(db._migrations) ~= "table" then db._migrations = {} end
            if db._migrations[FLAG] then return end
            db._migrations[FLAG] = true
            if type(db.profiles) == "table" then
                for _, prof in pairs(db.profiles) do MoveProfile(prof) end
            end
        end)
    end
end

--------------------------------------------------------------------------------
--  WoW Forever: power text Smart Text to Power Value (one-time). WoW Forever
--  offers no Smart Text: it chooses percent or value by spec, and Forever has
--  no specs (EllesmereUI.PowerTextFormat). An account that already ran
--  EllesmereUI there has every stored "smart" moved to the value ("curpp")
--  once: the Unit Frames Power Text and Form Power Text of every frame and the
--  Resource Bars Power Text and Mana Bar Text, in every stored profile and in
--  every Spec Override value stored for them (Conditional Overrides keep their
--  values in the same entries). A "smart" that arrives later (an import) reads
--  as the value. Account flag, written before the pass; a brand-new account is
--  marked once its saved data exists. Two client checks, as the blocks above.
--------------------------------------------------------------------------------
do
    local FLAG = "forever_power_text_value_v1"
    local SMART, VALUE = "smart", "curpp"

    local function ClientOK()
        local toc = select(4, GetBuildInfo())
        return EllesmereUI ~= nil and EllesmereUI.IS_FOREVER == true
            and type(toc) == "number" and toc >= 16000 and toc < 20000
    end

    -- Spec Override value keys: the module folder, "\31", then the key path's
    -- segments joined by "\30" (EllesmereUI_SpecOverrides.lua's stored format).
    local function PowerTextKey(fkey)
        return fkey:find("^EllesmereUIUnitFrames\31[^\30]+\30powerTextFormat$")
            or fkey:find("^EllesmereUIUnitFrames\31[^\30]+\30foreverFormTextFormat$")
            or fkey == "EllesmereUIResourceBars\31primary\30textFormat"
            or fkey == "EllesmereUIResourceBars\31primary\30foreverDruidMana\30textFormat"
    end

    local function MoveProfile(prof)
        if type(prof) ~= "table" then return end
        local addons = type(prof.addons) == "table" and prof.addons
        local uf = addons and addons.EllesmereUIUnitFrames
        if type(uf) == "table" then
            -- Every frame's settings table (player, target, the mini frames, ...).
            for _, s in pairs(uf) do
                if type(s) == "table" then
                    if s.powerTextFormat == SMART then s.powerTextFormat = VALUE end
                    if s.foreverFormTextFormat == SMART then s.foreverFormTextFormat = VALUE end
                end
            end
        end
        local rb = addons and addons.EllesmereUIResourceBars
        local pp = type(rb) == "table" and rb.primary
        if type(pp) == "table" then
            if pp.textFormat == SMART then pp.textFormat = VALUE end
            local fdm = pp.foreverDruidMana
            if type(fdm) == "table" and fdm.textFormat == SMART then fdm.textFormat = VALUE end
        end
        if type(prof.specOverrides) ~= "table" then return end
        for _, entry in pairs(prof.specOverrides) do
            local values = type(entry) == "table" and entry.values
            if type(values) == "table" then
                for _, bucket in pairs(values) do
                    if type(bucket) == "table" then
                        for fkey, v in pairs(bucket) do
                            if v == SMART and type(fkey) == "string" and PowerTextKey(fkey) then
                                bucket[fkey] = VALUE
                            end
                        end
                    end
                end
            end
        end
    end

    if ClientOK() then
        _accountSteps[FLAG] = MoveProfile
        EllesmereUI.Lite.OnSavedVariablesLoaded(function()
            if not ClientOK() then return end
            local db = EllesmereUIDB
            if type(db) ~= "table" then
                -- A brand-new account: nothing to move. Marked at login, so
                -- its own first session's choices are never overwritten.
                local f = CreateFrame("Frame")
                f:RegisterEvent("PLAYER_LOGIN")
                f:SetScript("OnEvent", function(self)
                    self:UnregisterAllEvents()
                    local d = EllesmereUIDB
                    if type(d) == "table" then
                        if type(d._migrations) ~= "table" then d._migrations = {} end
                        d._migrations[FLAG] = true
                    end
                end)
                return
            end
            if type(db._migrations) ~= "table" then db._migrations = {} end
            if db._migrations[FLAG] then return end
            db._migrations[FLAG] = true
            if type(db.profiles) == "table" then
                for _, prof in pairs(db.profiles) do MoveProfile(prof) end
            end
        end)
    end
end
