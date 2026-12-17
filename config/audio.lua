local units = require("src.sim.units")

local M = {
  voice_cap = 24,
  pan_width = 0.5,
  master = 1,
  sfx_gain = 1,
  music_gain = 0.56,
  retire_ticks = 2,
  tread_attack = 6,
  tread_release = 10,
  group_caps = {
    weapon = 6,
    impact = 6,
    explosion = 4,
    critical = 2,
    pickup = 3,
    spawn = 3,
    movement = 4,
  },
  tick_caps = { player_shot = 2, enemy_shot = 2, explosion = 3, impact = 3 },
  duck = {
    critical = { db = -9, attack = 4, release = 30 },
    pickup = { db = -4, attack = 2, hold = 12, release = 20 },
  },
  offsets = {
    tank_destroyed = units.TANK / 2,
    hq_destroyed = units.TILE / 2,
    enemy_spawn_marker = units.TANK / 2,
    tank_spawn = units.TANK / 2,
    tank_respawn = units.TANK / 2,
    player_stunned = units.TANK / 2,
    powerup_taken = units.TILE / 2,
    powerup_spawned = units.TILE / 2,
  },
  -- Track descriptors enter this table with the G7-E content.
  music = { themes = {}, stingers = {} },
  cues = {},
  order = {},
}

-- Stable table order is part of deterministic variant selection.
local function cue(id, group, priority, variants, length_ms, target, trigger, cooldown, burst)
  M.order[#M.order + 1] = id
  M.cues[id] = {
    index = #M.order,
    group = group,
    priority = priority,
    variants = variants,
    length_ms = length_ms,
    target = target,
    trigger = trigger,
    cooldown = cooldown,
    burst = burst,
    gain_db = 0,
  }
end

cue(
  "shot_player",
  "weapon",
  60,
  3,
  140,
  -20,
  "`shot`, tank id ∈ {1, 2}, shooter level < fast-bullet level",
  nil,
  "player_shot"
)
cue(
  "shot_player_fast",
  "weapon",
  60,
  3,
  140,
  -20,
  "`shot`, player, level ≥ fast-bullet level",
  nil,
  "player_shot"
)
cue(
  "shot_enemy",
  "weapon",
  40,
  3,
  140,
  -21,
  "`shot`, tank id ≥ 3, archetype ≠ power",
  3,
  "enemy_shot"
)
cue(
  "shot_enemy_power",
  "weapon",
  40,
  2,
  140,
  -20,
  "`shot`, archetype = power (fast bullets)",
  3,
  "enemy_shot"
)
cue("bullet_cancel", "weapon", 40, 2, 100, -24, "`bullet_cancel`", nil, nil)
cue(
  "hit_bound",
  "impact",
  40,
  3,
  80,
  -24,
  "`bullet_hit_solid`, kind = bound or terrain = block",
  4,
  "impact"
)
cue(
  "hit_steel",
  "impact",
  60,
  3,
  180,
  -22,
  "`bullet_hit_solid`, terrain = steel, no `terrain_destroyed` for the bullet this tick",
  nil,
  "impact"
)
cue(
  "hit_brick",
  "impact",
  40,
  3,
  120,
  -23,
  "`bullet_hit_solid`, terrain = brick, no destruction this tick",
  3,
  "impact"
)
cue(
  "brick_break",
  "impact",
  60,
  3,
  220,
  -21,
  "`terrain_destroyed`, terrain = brick (coalesced per half)",
  nil,
  "impact"
)
cue("steel_break", "impact", 60, 2, 350, -19, "`terrain_destroyed`, terrain = steel", nil, "impact")
cue("hit_armor", "impact", 60, 2, 140, -21, "`tank_hit`, enemy, `hp_left` > 0", nil, "impact")
cue("shield_deflect", "impact", 60, 2, 220, -22, "`tank_hit`, `shielded` = true", nil, "impact")
cue(
  "explode_small",
  "explosion",
  80,
  3,
  500,
  -16,
  "`tank_destroyed`, bullet kill, archetype basic or fast",
  nil,
  "explosion"
)
cue(
  "explode_heavy",
  "explosion",
  80,
  2,
  700,
  -15.5,
  "`tank_destroyed`, bullet kill, archetype power or armor",
  nil,
  "explosion"
)
cue(
  "grenade_blast",
  "explosion",
  80,
  1,
  1000,
  -15,
  "`tank_destroyed`, cause = grenade (all of the tick coalesced)",
  nil,
  "explosion"
)
cue(
  "player_destroyed",
  "critical",
  100,
  1,
  1000,
  -14,
  "`tank_hit`, hostile unshielded player death. Coalesces with `player_life_lost`",
  nil,
  nil
)
cue("hq_hit", "impact", 60, 1, 200, -21, "`bullet_hit_hq`, destroyed = false", 6, "impact")
cue("hq_destroyed", "critical", 100, 1, 1800, -14, "`hq_destroyed`", nil, nil)
cue("spawn_marker", "spawn", 40, 2, 600, -26, "`enemy_spawn_marker`", 10, nil)
cue(
  "carrier_spawn",
  "spawn",
  80,
  1,
  300,
  -22,
  "`tank_spawn` where the spawned tank has `carrier` (world read)",
  nil,
  nil
)
cue("player_respawn", "spawn", 80, 1, 550, -21, "`tank_respawn`", nil, nil)
cue("powerup_spawned", "pickup", 80, 1, 600, -20, "`powerup_spawned`", nil, nil)
cue("powerup_removed", "pickup", 20, 1, 250, -28, "`powerup_removed` (any reason)", 30, nil)
cue(
  "pickup_generic",
  "pickup",
  80,
  1,
  400,
  -19,
  "`powerup_taken`, kind ∈ {grenade, tank}",
  nil,
  nil
)
cue(
  "pickup_star",
  "pickup",
  80,
  1,
  500,
  -19,
  "`powerup_taken`, kind = star, no `player_upgraded` changed = true this tick",
  nil,
  nil
)
cue("pickup_helmet", "pickup", 80, 1, 450, -20, "`powerup_taken`, kind = helmet", nil, nil)
cue("pickup_clock", "pickup", 80, 1, 600, -20, "`powerup_taken`, kind = clock", nil, nil)
cue("pickup_shovel", "pickup", 80, 1, 500, -20, "`powerup_taken`, kind = shovel", nil, nil)
cue("player_upgraded", "pickup", 80, 1, 500, -19, "`player_upgraded`, changed = true", nil, nil)
cue("extra_life", "critical", 100, 1, 1200, -15, "`extra_life`, granted = true", nil, nil)
cue("clock_end", "pickup", 40, 1, 400, -23, "`effect_expired`, effect = clock", nil, nil)
cue(
  "shield_end",
  "pickup",
  20,
  1,
  300,
  -26,
  "`effect_expired`, effect = shield, slot present",
  nil,
  nil
)
cue("shovel_warning", "pickup", 60, 1, 600, -21, "`shovel_warning`", nil, nil)
cue("shovel_end", "pickup", 40, 1, 350, -22, "`effect_expired`, effect = shovel", nil, nil)
cue(
  "player_stunned",
  "pickup",
  80,
  2,
  500,
  -20,
  "`player_stunned` (rules 3); `refreshed` = true picks variant 2 (shorter re-zap)",
  nil,
  nil
)
cue("stun_end", "pickup", 40, 1, 250, -23, "`effect_expired`, effect = stun", nil, nil)
cue("player_eliminated", "critical", 100, 1, 1000, -17, "`player_eliminated`", nil, nil)
cue(
  "ice_skid",
  "movement",
  20,
  2,
  300,
  -26,
  "derived: a player's `slide_dir` nil → non-nil (read-only, as `render/anim.lua`)",
  12,
  nil
)
cue(
  "tread_loop",
  "movement",
  20,
  1,
  500,
  -30,
  "derived: a player tank moved this tick (S-7)",
  nil,
  nil
)

-- Frequent combat cues use smaller pools to control overlapping tails.
-- Gains are measured against the two untrimmed combat mixes.
local pools = {
  shot_player = 2,
  shot_player_fast = 2,
  shot_enemy = 3,
  shot_enemy_power = 3,
  hit_steel = 3,
  hit_brick = 3,
  hit_bound = 3,
  player_stunned = 2,
  ice_skid = 2,
}
local trims = {
  shot_player = -7,
  shot_player_fast = -8,
  shot_enemy = -7,
  shot_enemy_power = -8,
  hit_bound = -4,
  hit_steel = -5,
  hit_brick = -4,
  brick_break = -6,
  steel_break = -3,
  hit_armor = -3,
  player_stunned = -8,
  explode_small = -3,
  powerup_spawned = -1,
  ice_skid = -1,
}
for _, id in ipairs(M.order) do
  local def = M.cues[id]
  def.pool = pools[id] or M.group_caps[def.group]
  def.gain_db = trims[id] or 0
end

function M.asset(id, variant)
  local suffix = M.cues[id].variants > 1 and ("_" .. variant) or ""
  return "assets/audio/sfx/" .. id .. suffix .. "_PLACEHOLDER.wav"
end

return M
