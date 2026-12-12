-- Combat, terrain, enemy and progression tuning (G1, G2, G4, G5). Every value is an integer in
-- simulation units (1 tile = 256 u, see docs/TECHNICAL_DESIGN.md §2) or ticks (60 per second).
--
-- Each entry is { value, provenance, note }. Provenance tags:
--   UNV       a placeholder assumption, not a reference fact
--   DOC       documented in a public secondary source (GAME_DESIGN §3)
--   TUNED     subjective owner feel sign-off: "TUNED (owner, YYYY-MM-DD)"
--   MEASURED  observed reference value: "MEASURED (method, source, date)";
--             never used for subjective tuning
--
-- tiles/s = u_per_tick * 60 / 256. Design values are converted once, offline,
-- with u_per_tick = floor(tiles_s * 256 / 60 + 0.5); the integer is committed.
--
-- The tuning id (src/sim/tuning.lua) is a hash of the canonical form of the
-- values and the version. Every golden replay records it, and the replay
-- runner refuses replays recorded with a different tuning. Changing a value
-- therefore requires regenerating the goldens with tools/update_goldens.lua,
-- called out in the PR.
--
-- The tuning id is per rules profile (docs/plans/G5_PLAN.md §7.2): rules 1
-- (the frozen G4 behaviour) hashes exactly the G1-G4 keys, so the G5 keys
-- below can never change a legacy replay's id; rules 2 hashes every key.

return {
  version = 1,
  entries = {
    player_speed = {
      7,
      "TUNED (owner, 2026-11-27)",
      "owner playtest sign-off: 7 u/tick = 1.64 tiles/s (was the UNV placeholder 6 = 1.41 tiles/s)",
    },
    bullet_speed_normal = {
      17,
      "TUNED (owner, 2026-11-27)",
      "owner playtest sign-off: 17 u/tick = 3.98 tiles/s",
    },
    bullet_speed_fast = {
      34,
      "TUNED (owner, 2026-11-27)",
      "owner playtest sign-off: 34 u/tick = 7.97 tiles/s",
    },
    bullet_size = {
      32,
      "UNV",
      "32 x 32 u = 1/8 tile; supported 8..64 u, so it always lies inside its brick strip",
    },
    bullet_limit = {
      { 1, 1, 2, 2 },
      "DOC",
      "active bullets per tank at upgrade level 0..3 (star 2)",
    },
    fast_bullet_level = {
      1,
      "DOC",
      "upgrade level from which shots use bullet_speed_fast (star 1)",
    },
    arena_player_level = { 0, "UNV", "G1 arena only: upgrade level of both players" },
    turret_first_shot = { 60, "UNV", "G1 arena only: tick of the turret's first shot" },
    turret_period = { 120, "UNV", "G1 arena only: ticks between turret shots (limit 1)" },
    turret_bullet_speed = { 17, "UNV", "G1 arena only: turret bullet speed, normal" },
    -- G2 terrain (docs/plans/G2_PLAN.md §9; GAME_DESIGN §4.1, §4.3)
    brick_strip_cells = {
      4,
      "TUNED (owner, 2026-11-28)",
      "brick strip width in cells (4 = 1 tile) on the nearest cell boundary; steel stays 2 wide",
    },
    brick_strip_depth = {
      2,
      "TUNED (owner, 2026-11-28)",
      "brick strip depth in cells along the travel direction (2 = 1/2 tile)",
    },
    steel_break_level = {
      3,
      "DOC",
      "upgrade level from which shots break steel in aligned 2 x 2 blocks (star 3)",
    },
    ice_slide_distance = {
      192,
      "TUNED (owner, 2026-11-28)",
      "owner native sign-off: 192 u = 3/4 tile (28 ticks at speed 7); 0 disables sliding",
    },
    -- G4 enemies, AI, spawner and outcome (docs/plans/G4_PLAN.md §15.1;
    -- GAME_DESIGN §4.4, §4.6). Lists are in roster order: basic, fast,
    -- power, armor. All initial values are UNV, tuned in the G4 playtest.
    enemy_speed = {
      { 3, 6, 4, 3 },
      "UNV",
      "u/tick per archetype: 0.70 / 1.41 / 0.94 / 0.70 tiles/s (owner-approved initial values)",
    },
    enemy_hp = {
      { 1, 1, 1, 4 },
      "UNV",
      "hits to destroy per archetype (Armor 4 is CC; owner-approved initial values)",
    },
    enemy_fire_permille = {
      { 300, 300, 400, 300 },
      "UNV",
      "fire chance per fire roll (every ai_decision_period ticks), per mille, per archetype",
    },
    ai_decision_period = { 16, "UNV", "ticks between an enemy's fire rolls" },
    ai_turn_min = { 48, "UNV", "shortest voluntary direction timer, ticks" },
    ai_turn_max = { 160, "UNV", "longest voluntary direction timer, ticks (>= ai_turn_min)" },
    ai_bias_target = { 2, "UNV", "weight of a direction toward the target (HQ or player)" },
    ai_bias_other = { 1, "UNV", "weight of every other direction (>= 1)" },
    ai_player_focus = {
      250,
      "UNV",
      "per mille chance that a decision targets the nearest present player",
    },
    spawn_marker_ticks = { 60, "UNV", "spawn marker duration before the tank is placed" },
    spawn_interval_base = { 180, "UNV", "ticks between marker begins at stage 1, 1P" },
    spawn_interval_step = { 4, "UNV", "interval reduction per stage after the first" },
    spawn_interval_min = { 60, "UNV", "shortest interval, ticks" },
    spawn_interval_2p_pct = { 75, "UNV", "2P interval scale in percent (Q11)" },
    max_enemies_1p = { 4, "UNV", "enemies on the field at most, 1P (Q6)" },
    max_enemies_2p = { 6, "UNV", "enemies on the field at most, 2P (Q6)" },
    stage_clear_delay = { 180, "UNV", "ticks from the 20th enemy's removal to victory (3 s)" },
    player_respawn_delay = {
      60,
      "UNV",
      "campaign: ticks from a player's hit to its respawn (arenas respawn on the next tick)",
    },
    -- G5 progression (docs/plans/G5_PLAN.md Appendix A). Read by rules 2 only;
    -- a rules-1 world never reads them. Durations are ticks (60 per second).
    start_lives = {
      3,
      "UNV",
      "lives at campaign start, including the one in play (CC; the schema has no CC tag)",
    },
    max_lives = { 9, "UNV", "life cap" },
    spawn_shield_ticks = { 180, "UNV", "shield at stage start and after a respawn (3 s)" },
    score_kill = {
      { 100, 200, 300, 400 },
      "UNV",
      "points per enemy destroyed by a player bullet: basic, fast, power, armor (CC)",
    },
    score_powerup = { 500, "DOC", "points per power-up collected" },
    extra_life_score = { 20000, "UNV", "an extra life every N points per player (Q8)" },
    score_max = { 999999, "UNV", "score cap (the six HUD digits)" },
    helmet_ticks = { 600, "UNV", "Helmet shield duration (10 s)" },
    clock_ticks = { 600, "UNV", "Clock freeze duration (10 s)" },
    shovel_ticks = { 1200, "UNV", "Shovel duration (20 s)" },
    shovel_warning_ticks = {
      180,
      "UNV",
      "final ticks of the Shovel in which the warning blinks (3 s)",
    },
    -- G6 friendly-fire stun (docs/plans/G6_PLAN.md Appendix A). Read by rules 3
    -- only; neither the rules-1 nor the rules-2 tuning id contains it.
    stun_ticks = {
      180,
      "TUNED (owner, 2026-12-12)",
      "owner gameplay acceptance sign-off (G6 A6): 180 ticks = 3 s (was UNV); value unchanged",
    },
  },
}
