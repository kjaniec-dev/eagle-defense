# Event-to-cue mapping

| Event and condition | Cue | Priority | Group | Gain (dB) | Cooldown (ticks) | Variants |
|---|---|---:|---|---:|---:|---:|
| `shot`, tank id ∈ {1, 2}, shooter level < fast-bullet level | `shot_player` | 60 | weapon | -7 | — | 3 |
| `shot`, player, level ≥ fast-bullet level | `shot_player_fast` | 60 | weapon | -8 | — | 3 |
| `shot`, tank id ≥ 3, archetype ≠ power | `shot_enemy` | 40 | weapon | -7 | 3 | 3 |
| `shot`, archetype = power (fast bullets) | `shot_enemy_power` | 40 | weapon | -8 | 3 | 2 |
| `bullet_cancel` | `bullet_cancel` | 40 | weapon | 0 | — | 2 |
| `bullet_hit_solid`, kind = bound or terrain = block | `hit_bound` | 40 | impact | -4 | 4 | 3 |
| `bullet_hit_solid`, terrain = steel, no `terrain_destroyed` for the bullet this tick | `hit_steel` | 60 | impact | -5 | — | 3 |
| `bullet_hit_solid`, terrain = brick, no destruction this tick | `hit_brick` | 40 | impact | -4 | 3 | 3 |
| `terrain_destroyed`, terrain = brick (coalesced per half) | `brick_break` | 60 | impact | -6 | — | 3 |
| `terrain_destroyed`, terrain = steel | `steel_break` | 60 | impact | -3 | — | 2 |
| `tank_hit`, enemy, `hp_left` > 0 | `hit_armor` | 60 | impact | -3 | — | 2 |
| `tank_hit`, `shielded` = true | `shield_deflect` | 60 | impact | 0 | — | 2 |
| `tank_destroyed`, bullet kill, archetype basic or fast | `explode_small` | 80 | explosion | -3 | — | 3 |
| `tank_destroyed`, bullet kill, archetype power or armor | `explode_heavy` | 80 | explosion | 0 | — | 2 |
| `tank_destroyed`, cause = grenade (all of the tick coalesced) | `grenade_blast` | 80 | explosion | 0 | — | 1 |
| `tank_hit`, hostile unshielded player death. Coalesces with `player_life_lost` | `player_destroyed` | 100 | critical | 0 | — | 1 |
| `bullet_hit_hq`, destroyed = false | `hq_hit` | 60 | impact | 0 | 6 | 1 |
| `hq_destroyed` | `hq_destroyed` | 100 | critical | 0 | — | 1 |
| `enemy_spawn_marker` | `spawn_marker` | 40 | spawn | 0 | 10 | 2 |
| `tank_spawn` where the spawned tank has `carrier` (world read) | `carrier_spawn` | 80 | spawn | 0 | — | 1 |
| `tank_respawn` | `player_respawn` | 80 | spawn | 0 | — | 1 |
| `powerup_spawned` | `powerup_spawned` | 80 | pickup | -1 | — | 1 |
| `powerup_removed` (any reason) | `powerup_removed` | 20 | pickup | 0 | 30 | 1 |
| `powerup_taken`, kind ∈ {grenade, tank} | `pickup_generic` | 80 | pickup | 0 | — | 1 |
| `powerup_taken`, kind = star, no `player_upgraded` changed = true this tick | `pickup_star` | 80 | pickup | 0 | — | 1 |
| `powerup_taken`, kind = helmet | `pickup_helmet` | 80 | pickup | 0 | — | 1 |
| `powerup_taken`, kind = clock | `pickup_clock` | 80 | pickup | 0 | — | 1 |
| `powerup_taken`, kind = shovel | `pickup_shovel` | 80 | pickup | 0 | — | 1 |
| `player_upgraded`, changed = true | `player_upgraded` | 80 | pickup | 0 | — | 1 |
| `extra_life`, granted = true | `extra_life` | 100 | critical | 0 | — | 1 |
| `effect_expired`, effect = clock | `clock_end` | 40 | pickup | 0 | — | 1 |
| `effect_expired`, effect = shield, slot present | `shield_end` | 20 | pickup | 0 | — | 1 |
| `shovel_warning` | `shovel_warning` | 60 | pickup | 0 | — | 1 |
| `effect_expired`, effect = shovel | `shovel_end` | 40 | pickup | 0 | — | 1 |
| `player_stunned` (rules 3); `refreshed` = true picks variant 2 (shorter re-zap) | `player_stunned` | 80 | pickup | -8 | — | 2 |
| `effect_expired`, effect = stun | `stun_end` | 40 | pickup | 0 | — | 1 |
| `player_eliminated` | `player_eliminated` | 100 | critical | 0 | — | 1 |
| derived: a player's `slide_dir` nil → non-nil (read-only, as `render/anim.lua`) | `ice_skid` | 20 | movement | -1 | 12 | 2 |
| derived: a player tank moved this tick (S-7) | `tread_loop` | 20 | movement | 0 | — | 1 |

Unmapped events stay silent. Stage clear and game over signal music. The tread and skid are derived from the player's sampled movement and slide state.
