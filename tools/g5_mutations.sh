#!/usr/bin/env bash
# G5 mutation check (G5_PLAN §10, WP7a). Every mutation is a small textual
# edit (one or a few exact replacements) of the simulation, applied to a
# PRIVATE COPY of the working tree (src config levels tests tools), together
# with a focused set of specs that must FAIL under it. The working tree is
# never touched, so the script is safe while others edit, needs no clean tree
# and has nothing to restore. Before the mutations the same spec sets run
# unmutated and must PASS (a mutation is only meaningful against a green
# baseline). Prints one line per mutation (DETECTED / SURVIVED) and exits 1
# if the baseline is red, an edit does not apply, or any mutation survives.
#
# Usage: tools/g5_mutations.sh [LOG_DIR]
#   G5_MUTATIONS_JOBS=N   parallel mutations (default 4)
#   G5_MUTATIONS_ONLY=s   run only the mutations whose name contains s
#   G5_MUTATIONS_TIMEOUT=S  seconds before a spec run is killed (default 240)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="${1:-$ROOT/build/g5-mutations}"
JOBS="${G5_MUTATIONS_JOBS:-4}"
SPEC_TIMEOUT="${G5_MUTATIONS_TIMEOUT:-240}"
ONLY="${G5_MUTATIONS_ONLY:-}"
cd "$ROOT"
mkdir -p "$LOGS"
rm -f "$LOGS"/*.log "$LOGS"/*.result
PLATFORM="$(tools/platform.sh)"
export LUA_PATH="./?.lua;./?/init.lua;$ROOT/.rocks/$PLATFORM/share/lua/5.1/?.lua;$ROOT/.rocks/$PLATFORM/share/lua/5.1/?/init.lua;;"
export LUA_CPATH="$ROOT/.rocks/$PLATFORM/lib/lua/5.1/?.so;;"
BUSTED="$ROOT/.rocks/$PLATFORM/bin/busted"

# ---------------------------------------------------------------------------
# Spec sets
# ---------------------------------------------------------------------------
LIVES="tests/sim/lives_spec.lua"
POWER="tests/sim/powerup_spec.lua"
SHOVEL="tests/sim/shovel_spec.lua"
SCORE="tests/sim/score_spec.lua"
CARRIER="tests/sim/carrier_spec.lua"
HASH="tests/sim/g5_replay_spec.lua"
RULES="tests/sim/rules_spec.lua"
COMPAT="tests/sim/rules_compat_spec.lua"
CAMPAIGN="tests/sim/campaign_spec.lua"
GOLDEN="tests/sim/g5_golden_spec.lua"
FUZZ="tests/sim/fuzz_spec.lua"
LEVEL="tests/sim/level_spec.lua"
# app flow (review fix pass): R, the frozen finished stage
FLOW="tests/app/campaign_flow_spec.lua"
# legacy (rules 1) specs that must keep passing when every G5 seam is removed
LEGACY="tests/sim/stage_replay_spec.lua tests/sim/replay_spec.lua tests/sim/spawner_spec.lua tests/sim/hq_spec.lua tests/sim/enemies_spec.lua tests/sim/ai_spec.lua"

# ---------------------------------------------------------------------------
# Edit helpers (run inside the private copy; cwd is the copy)
# ---------------------------------------------------------------------------

# edit FILE OLD NEW: exactly one literal occurrence of OLD becomes NEW.
edit() {
  OLD="$2" NEW="$3" perl -e '
    local $/; my $f = $ARGV[0];
    open(my $in, "<", $f) or die "cannot read $f\n"; my $s = <$in>; close $in;
    my $n = () = $s =~ /\Q$ENV{OLD}\E/g;
    die "mutation target found $n times in $f (expected exactly 1): $ENV{OLD}\n" unless $n == 1;
    $s =~ s/\Q$ENV{OLD}\E/$ENV{NEW}/;
    open(my $out, ">", $f) or die "cannot write $f\n"; print $out $s; close $out;' "$1" || exit 99
}

# ---------------------------------------------------------------------------
# Mutations: one function per mutation
# ---------------------------------------------------------------------------

# --- phase order and timers --------------------------------------------------
m_pickup_after_movement() {
  edit src/sim/sim.lua '  if prog then
    progress.pickup_phase(w, world.emit)
  end' '  -- (mutation) pickup moved after movement'
  edit src/sim/sim.lua '  local turret_now = turret_fires(w)' '  if prog then
    progress.pickup_phase(w, world.emit)
  end
  local turret_now = turret_fires(w)'
}
m_clock_one_tick_short() {
  edit src/sim/sim.lua 'local frozen = prog ~= nil and prog.clock > 0' 'local frozen = prog ~= nil and prog.clock > 1'
}
m_clock_pickup_extends() {
  edit src/sim/progress.lua '  w.prog.clock = w.tuning.clock_ticks' '  w.prog.clock = w.prog.clock + w.tuning.clock_ticks'
}
m_clock_expiry_event_early() {
  edit src/sim/progress.lua '    prog.clock = prog.clock - 1
    if prog.clock == 0 then' '    prog.clock = prog.clock - 1
    if prog.clock == 1 then'
}
m_shield_one_tick_short() {
  edit src/sim/bullets.lua 'and t.kind == "player" and t.shield > 0' 'and t.kind == "player" and t.shield > 1'
}
m_shield_not_absorbing() {
  edit src/sim/bullets.lua 'local shielded = w.prog ~= nil and not friendly and t.kind == "player" and t.shield > 0' 'local shielded = false'
}
m_respawn_without_shield() {
  edit src/sim/sim.lua '            t.shield = tu.spawn_shield_ticks' '            t.shield = 0'
}
m_shovel_timer_off_by_one() {
  edit src/sim/shovel.lua '  sh.left = w.tuning.shovel_ticks
  for i = 1, M.BLOCK_COUNT do' '  sh.left = w.tuning.shovel_ticks - 1
  for i = 1, M.BLOCK_COUNT do'
}
m_shovel_warning_off_by_one() {
  edit src/sim/shovel.lua 'if at > 0 and sh.left == at then' 'if at > 0 and sh.left == at - 1 then'
}
m_helmet_does_not_refresh() {
  edit src/sim/progress.lua '  if t.shield < ticks then
    t.shield = ticks
  end' '  if t.shield == 0 then
    t.shield = ticks
  end'
}

# --- carriers, drops, the item stream -----------------------------------------
m_carrier_at_3_10_17() {
  edit src/sim/powerups.lua 'M.CARRIER_ROSTER = { 4, 11, 18 }' 'M.CARRIER_ROSTER = { 3, 10, 17 }'
}
m_drop_on_grenade_kill() {
  edit src/sim/progress.lua '      e.dead = true
      e.present = false' '      e.dead = true
      e.drop_due = e.carrier or nil
      e.present = false'
}
m_new_drop_ignored_while_uncollected() {
  edit src/sim/progress.lua '  local old = prog.powerup
  if old then
    emit(w, { type = "powerup_removed", id = old.id, kind = old.kind, reason = "replaced" })
  end' '  local old = prog.powerup
  if old then
    return
  end'
}
m_item_rng_shared_with_ai() {
  edit src/sim/progress.lua '  local kind = powerups.KINDS[prog.rng:range(1, #powerups.KINDS)]
  local at = list[prog.rng:range(1, #list)]' '  local kind = powerups.KINDS[w.rng:range(1, #powerups.KINDS)]
  local at = list[w.rng:range(1, #list)]'
}
m_no_location_still_draws() {
  edit src/sim/progress.lua '  local list = powerups.candidates(w)
  if #list == 0 then' '  local list = powerups.candidates(w)
  prog.rng:range(1, 6)
  if #list == 0 then'
}
m_carrier_spawn_keeps_powerup() {
  edit src/sim/progress.lua '      local u = prog.powerup
      if u then
        prog.powerup = nil' '      local u = prog.powerup
      if false then
        prog.powerup = nil'
}
m_carrier_keeps_flag_after_hit() {
  edit src/sim/bullets.lua '        t.carrier = nil
        t.drop_due = true' '        t.drop_due = true'
}
m_enemy_collects_powerups() {
  edit src/sim/progress.lua 'if t.kind == "player" and t.present and geom.overlaps(t.x, t.y, T, T, u.x, u.y, T, T) then' 'if t.present and geom.overlaps(t.x, t.y, T, T, u.x, u.y, T, T) then'
}
m_both_players_collect() {
  edit src/sim/progress.lua '      collect(w, t, u, emit)
      return' '      collect(w, t, u, emit)'
}
m_candidates_allow_steel() {
  edit src/sim/powerups.lua '  WALL[code + 1] = terrain.BLOCKS_TANKS[code + 1] and terrain.DESTROY[code + 1] ~= "brick"' '  WALL[code + 1] = false'
}

# --- scoring, extra lives, lives ---------------------------------------------
m_score_order_reversed() {
  edit src/sim/progress.lua '  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" then
      if t.dead and t.kill_slot then' '  for i = #w.tanks, 1, -1 do
    local t = w.tanks[i]
    if t.kind == "enemy" then
      if t.dead and t.kill_slot then'
}
m_awards_after_player_losses() {
  edit src/sim/sim.lua '  if prog then
    progress.award_phase(w, world.emit)
  end
  local delay' '  local delay'
  edit src/sim/sim.lua '  if campaign then
    stage.remove_dead(w)
  end' '  if prog then
    progress.award_phase(w, world.emit)
  end
  if campaign then
    stage.remove_dead(w)
  end'
}
m_extra_life_threshold_strict() {
  edit src/sim/progress.lua '  while p.score >= p.next_extra do' '  while p.score > p.next_extra do'
}
m_extra_life_ignores_cap() {
  edit src/sim/progress.lua '    elseif p.lives >= tu.max_lives then
      why = "max_lives"' '    elseif false then
      why = "max_lives"'
}
m_tank_powerup_ignores_cap() {
  edit src/sim/progress.lua '  local granted = p.lives < w.tuning.max_lives' '  local granted = true'
}
m_extra_life_for_out_player() {
  edit src/sim/progress.lua '    if p.out then
      why = "out"' '    if false then
      why = "out"'
}
m_score_cap_missing() {
  edit src/sim/progress.lua '  if total > tu.score_max then' '  if false then'
}
m_grenade_scores_points() {
  edit src/sim/progress.lua '      e.dead = true
      e.present = false' '      e.dead = true
      e.kill_slot = t.slot
      e.present = false'
}
m_level_reset_at_respawn_not_hit() {
  edit src/sim/progress.lua '  p.lives = p.lives - 1
  t.level = 0' '  p.lives = p.lives - 1'
}
m_bullets_die_with_their_shooter() {
  # try_fire counting only the current life's bullets: the old life's bullets
  # vanish with the tank
  edit src/sim/progress.lua '  p.lives = p.lives - 1
  t.level = 0' '  p.lives = p.lives - 1
  t.level = 0
  for _, b in ipairs(w.bullets) do
    if b.owner == t.id then
      b.alive = false
    end
  end'
}
m_terminal_ignores_players_out() {
  edit src/sim/stage.lua 'return w.outcome ~= nil or not w.hq.alive or (w.prog ~= nil and progress.all_out(w))' 'return w.outcome ~= nil or not w.hq.alive'
}
m_defeat_reason_players_out_first() {
  edit src/sim/stage.lua '  if not w.hq.alive then
    kind = "game_over"
    event = { type = kind, stage = w.stage, players = w.players, reason = "hq_destroyed" }
  elseif w.prog and progress.all_out(w) then
    kind = "game_over"
    event = { type = kind, stage = w.stage, players = w.players, reason = "players_out" }' '  if w.prog and progress.all_out(w) then
    kind = "game_over"
    event = { type = kind, stage = w.stage, players = w.players, reason = "players_out" }
  elseif not w.hq.alive then
    kind = "game_over"
    event = { type = kind, stage = w.stage, players = w.players, reason = "hq_destroyed" }'
}
m_out_player_keeps_a_tank() {
  edit src/sim/world.lua '    if not (entry and entry.out) then' '    if true then'
}
m_invariant_4b_uses_end_of_tick_level() {
  # F1: the limit checked against the level at the end of the tick
  edit src/sim/world.lua '  if w.prog then
    -- Rules 2 (G5_PLAN §5.9, F1): the limit is validated at the moment of' '  if false then
    -- Rules 2 (G5_PLAN §5.9, F1): the limit is validated at the moment of'
}
m_grenaded_enemy_keeps_acting() {
  # F4: a grenade-killed enemy stays present for the rest of the tick
  edit src/sim/progress.lua '      e.dead = true
      e.present = false' '      e.dead = true'
}

# --- shovel and terrain invariant 9 --------------------------------------------
m_shovel_restore_leaves_steel() {
  # restores only destroyed (empty) cells: fortified steel is never rebuilt
  edit src/sim/shovel.lua 'local function announce(w, emit, cause, to, cells)' 'local function convert_empty(w, i, code)
  local changed = {}
  for _, c in ipairs(BLOCKS[i].cells) do
    if w.cells[c] == terrain.EMPTY then
      w.cells[c] = code
      changed[#changed + 1] = c
    end
  end
  return changed
end

local function announce(w, emit, cause, to, cells)'
  edit src/sim/shovel.lua '        sh.blocks[i] = "idle"
        announce(w, emit, "shovel_end", "brick", convert(w, i, BRICK))
      end
    end
  end
  emit(w, { type = "effect_expired", effect = "shovel" })' '        sh.blocks[i] = "idle"
        announce(w, emit, "shovel_end", "brick", convert_empty(w, i, BRICK))
      end
    end
  end
  emit(w, { type = "effect_expired", effect = "shovel" })'
}
m_shovel_ignores_tanks() {
  edit src/sim/shovel.lua '    if t.present and geom.overlaps(t.x, t.y, T, T, b.x, b.y, SNAP, SNAP) then' '    if false and t.present and geom.overlaps(t.x, t.y, T, T, b.x, b.y, SNAP, SNAP) then'
}
m_enclosure_missing_a_block() {
  edit src/sim/hq.lua '  { 11, 25 },
  { 14, 25 },
}' '  { 11, 25 },
}'
}
m_terrain_violations_accept_everything() {
  edit src/sim/world.lua '      if not legal then' '      if false then'
}
m_terrain_violations_ignore_events() {
  edit src/sim/world.lua '        and (b == terrain.CODE.steel or b == terrain.CODE.brick)
        and announced[i]' '        and (b == terrain.CODE.steel or b == terrain.CODE.brick)'
}
m_wait_brick_survives_fortify() {
  edit src/sim/shovel.lua '    if M.occupied(w, i) then
      sh.blocks[i] = "wait_steel"
    else
      sh.blocks[i] = "steel"' '    if sh.blocks[i] == "wait_brick" then
      -- (mutation) the pending restore survives the fortify
    elseif M.occupied(w, i) then
      sh.blocks[i] = "wait_steel"
    else
      sh.blocks[i] = "steel"'
}
m_fortify_skips_steel_blocks() {
  # v1 behaviour: a repeated pickup does not repair a shot-open steel block
  edit src/sim/shovel.lua '    if M.occupied(w, i) then
      sh.blocks[i] = "wait_steel"
    else
      sh.blocks[i] = "steel"' '    if sh.blocks[i] == "steel" then
      -- (mutation) already fortified: nothing to do
    elseif M.occupied(w, i) then
      sh.blocks[i] = "wait_steel"
    else
      sh.blocks[i] = "steel"'
}
m_expiry_skips_wait_steel_blocks() {
  edit src/sim/shovel.lua '    if sh.blocks[i] ~= "idle" then
      handled[i] = true' '    if sh.blocks[i] == "steel" then
      handled[i] = true'
}
m_wait_steel_retry_ignores_left() {
  # a pending steel retry that no longer checks that the shovel runs, with the
  # expiry no longer taking the pending blocks (the two guards fail together)
  edit src/sim/shovel.lua '    if sh.blocks[i] ~= "idle" then
      handled[i] = true' '    if sh.blocks[i] == "steel" then
      handled[i] = true'
  edit src/sim/shovel.lua '(s == "wait_steel" and sh.left > 0)' 's == "wait_steel"'
}
m_wait_steel_retry_ignores_left_alone() {
  # single guard removed: the expiry already converts every pending block, so
  # this exercises the retry guard on an otherwise unreachable state
  edit src/sim/shovel.lua '(s == "wait_steel" and sh.left > 0)' 's == "wait_steel"'
}

# --- hash omissions (each major tag) ---------------------------------------------
m_hash_omits_lives() {
  edit src/sim/progress.lua '      h:int(p.lives):bool(p.out):int(p.score):int(p.next_extra)' '      h:bool(p.out):int(p.score):int(p.next_extra)'
}
m_hash_omits_score() {
  edit src/sim/progress.lua '      h:int(p.lives):bool(p.out):int(p.score):int(p.next_extra)' '      h:int(p.lives):bool(p.out):int(p.next_extra)'
}
m_hash_omits_kills() {
  edit src/sim/progress.lua '      for i = 1, 4 do
        h:int(p.kills[i])
      end' ''
}
m_hash_omits_capped() {
  edit src/sim/progress.lua '      h:int(p.stage_pickups):int(p.entry_score):bool(p.capped)' '      h:int(p.stage_pickups):int(p.entry_score)'
}
m_hash_omits_powerup() {
  edit src/sim/progress.lua '    h:int(1):int(u.id):int(powerups.CODE[u.kind]):int(u.x):int(u.y)' '    h:int(1)'
}
m_hash_omits_item_rng() {
  edit src/sim/progress.lua '  h:int(prog.rng and prog.rng:get_state() or 0)' '  h:int(0)'
}
m_hash_omits_clock() {
  edit src/sim/progress.lua '  h:int(prog.clock):int(prog.shovel.left)' '  h:int(prog.shovel.left)'
}
m_hash_omits_shovel_blocks() {
  edit src/sim/progress.lua '  for i = 1, M.BLOCK_COUNT do
    h:int(BLOCK_CODE[prog.shovel.blocks[i]])
  end' ''
}
m_hash_omits_grenaded() {
  edit src/sim/progress.lua '  for i = 1, 4 do
    h:int(prog.grenaded[i])
  end' ''
}
m_hash_omits_item_kinds() {
  # F3
  edit src/sim/progress.lua '  h:int(#w.item_kinds)
  for _, k in ipairs(w.item_kinds) do
    h:int(powerups.CODE[k])
  end' ''
}
m_hash_omits_shield() {
  edit src/sim/world.lua '      h:int(141):int(t.shield) -- G5: spawn or Helmet shield ticks left' '      h:int(141)'
}
m_hash_omits_carrier() {
  edit src/sim/world.lua '      if w.prog and t.carrier then
        h:int(131) -- G5: power-up carrier
      end' ''
}

# --- profiles, compatibility, campaign ---------------------------------------------
m_tuning_id_leaks_g5_keys() {
  edit src/sim/tuning.lua '      if not M.G5_KEYS[key] then' '      if true then'
}
m_unknown_rules_defaults_to_1() {
  edit src/sim/rules.lua '  local shown = type(v) == "string"' '  if true then
    return M.DEFAULT
  end
  local shown = type(v) == "string"'
}
m_g5_field_leaks_into_rules1_event() {
  edit src/sim/bullets.lua '  if w.prog then
    hit.shielded = shielded
  end' '  hit.shielded = shielded'
}
m_carry_drops_level() {
  edit src/sim/campaign.lua '      level = (p.lives > 0 and t) and t.level or 0,' '      level = 0,'
}
m_session_seed_depends_on_position() {
  edit src/sim/campaign.lua 'seed = override or M.stage_seed(session.seed, session.stage),' 'seed = override or M.stage_seed(session.seed, session.stage - session.entry_stage + 1),'
}
m_capped_carried_across_stages() {
  edit src/sim/progress.lua '    capped = false,
  }' '    capped = score >= tu.score_max,
  }'
}
m_carry_not_in_world() {
  edit src/sim/world.lua '        start_level = opts.carry[e.slot].level' '        start_level = level'
}

m_strict_list_count_only() {
  edit src/sim/campaign.lua '  for i = 1, count do
    if rawget(v, i) == nil then
      return false
    end
  end' '  if count ~= #v then
    return false
  end'
}
m_session_item_kinds_unvalidated() {
  edit src/sim/campaign.lua '    assert(M.check_item_kinds(opts.item_kinds))
    for i, k in ipairs(opts.item_kinds) do' '    for i, k in ipairs(opts.item_kinds) do'
}
m_world_item_kinds_false_is_none() {
  edit src/sim/world.lua '    if kinds == nil then
      kinds = {}
    end' '    if not kinds then
      kinds = {}
    end'
}
m_r_keeps_dev_entry() {
  edit src/app/states/arena.lua 'self:fresh_session(self.session.entry_stage, campaign.default_start(self.edit.values))' 'self:fresh_session(self.session.entry_stage)'
}
m_finished_stage_keeps_ticking() {
  edit src/app/states/arena.lua '    return self.rules == 2 and not ctx.auto_restart and self.phase ~= "play"' '    return false'
}

# --- the fuzz is a live check --------------------------------------------------------
m_fuzz_skips_invariants() {
  edit tools/g4_fuzz.lua '      local bad = sim.violations(w)
      for _, p in ipairs(world_mod.bullet_rise_violations(w, before_bullets, tick_events)) do' '      local bad = {}
      for _, p in ipairs(world_mod.bullet_rise_violations(w, before_bullets, tick_events)) do'
}
m_fuzz_skips_block_table() {
  edit tools/g4_fuzz.lua '      for _, p in ipairs(block_violations(before_blocks, w, tick_events)) do' '      for _, p in ipairs({}) do'
}
m_fuzz_forces_no_powerups() {
  edit tools/g4_fuzz.lua '      if not calm and w.tick >= next_force then' '      if false then'
}

# ---------------------------------------------------------------------------
# Hooks removed: every `if w.prog` seam of the shared engine disabled. The
# rules-2 specs must fail and the legacy rules-1 specs must still pass.
# ---------------------------------------------------------------------------
m_g5_hooks_removed() {
  local f n
  for f in src/sim/sim.lua src/sim/bullets.lua src/sim/stage.lua src/sim/world.lua; do
    perl -0pi -e '
      s/local prog = w\.prog\b/local prog = nil/g;
      s/\bw\.prog ~= nil\b/false/g;
      s/\bif w\.prog then/if false then/g;
      s/\bif w\.prog and /if false and /g;
      s/\bw\.prog and /false and /g;
      s/\(w\.prog ~= nil and /(false and /g;' "$f"
    n="$(grep -c 'w\.prog' "$f" || true)"
    # the only references left are the ones that BUILD or READ the state
    # outside a seam (world.new, hash/violations bodies reached only under
    # the disabled guards); fail loudly if a seam survived
    if grep -v '^[[:space:]]*--' "$f" | grep -n 'if w\.prog\|w\.prog ~= nil\|w\.prog and \|local prog = w\.prog'; then
      echo "g5_hooks_removed: a seam survived in $f ($n w.prog references)" >&2
      exit 99
    fi
  done
}

# ---------------------------------------------------------------------------
# The list: name | function | specs that must fail | specs that must still pass
# ---------------------------------------------------------------------------
MUTATIONS=(
  "pickup-after-movement|m_pickup_after_movement|$POWER $LIVES|"
  "clock-one-tick-short|m_clock_one_tick_short|$POWER|"
  "clock-pickup-extends|m_clock_pickup_extends|$POWER|"
  "clock-expiry-event-early|m_clock_expiry_event_early|$POWER|"
  "shield-one-tick-short|m_shield_one_tick_short|$LIVES $POWER|"
  "shield-not-absorbing|m_shield_not_absorbing|$LIVES|"
  "respawn-without-shield|m_respawn_without_shield|$LIVES|"
  "shovel-timer-off-by-one|m_shovel_timer_off_by_one|$SHOVEL $POWER|"
  "shovel-warning-off-by-one|m_shovel_warning_off_by_one|$SHOVEL|"
  "helmet-does-not-refresh|m_helmet_does_not_refresh|$POWER|"
  "carrier-at-3-10-17|m_carrier_at_3_10_17|$CARRIER|"
  "drop-on-grenade-kill|m_drop_on_grenade_kill|$CARRIER $POWER|"
  "new-drop-ignored-while-uncollected|m_new_drop_ignored_while_uncollected|$CARRIER|"
  "item-rng-shared-with-ai|m_item_rng_shared_with_ai|$CARRIER|"
  "no-location-still-draws|m_no_location_still_draws|$CARRIER|"
  "carrier-spawn-keeps-powerup|m_carrier_spawn_keeps_powerup|$CARRIER|"
  "carrier-keeps-flag-after-hit|m_carrier_keeps_flag_after_hit|$CARRIER|"
  "enemy-collects-powerups|m_enemy_collects_powerups|$POWER|"
  "both-players-collect|m_both_players_collect|$POWER|"
  "candidates-allow-steel|m_candidates_allow_steel|$CARRIER|"
  "score-order-reversed|m_score_order_reversed|$SCORE|"
  "awards-after-player-losses|m_awards_after_player_losses|$SCORE|"
  "extra-life-threshold-strict|m_extra_life_threshold_strict|$SCORE|"
  "extra-life-ignores-cap|m_extra_life_ignores_cap|$SCORE|"
  "tank-powerup-ignores-cap|m_tank_powerup_ignores_cap|$POWER $SCORE|"
  "extra-life-for-out-player|m_extra_life_for_out_player|$SCORE|"
  "score-cap-missing|m_score_cap_missing|$SCORE|"
  "grenade-scores-points|m_grenade_scores_points|$SCORE $POWER|"
  "level-reset-at-respawn-not-hit|m_level_reset_at_respawn_not_hit|$LIVES $CAMPAIGN|"
  "bullets-die-with-their-shooter|m_bullets_die_with_their_shooter|$LIVES|"
  "terminal-ignores-players-out|m_terminal_ignores_players_out|$LIVES|"
  "defeat-reason-players-out-first|m_defeat_reason_players_out_first|$LIVES|"
  "out-player-keeps-a-tank|m_out_player_keeps_a_tank|$CAMPAIGN $LIVES|"
  "invariant-4b-end-of-tick-level|m_invariant_4b_uses_end_of_tick_level|$LIVES|"
  "grenaded-enemy-keeps-acting|m_grenaded_enemy_keeps_acting|$POWER|"
  "shovel-restore-leaves-steel|m_shovel_restore_leaves_steel|$SHOVEL|"
  "shovel-ignores-tanks|m_shovel_ignores_tanks|$SHOVEL|"
  "enclosure-missing-a-block|m_enclosure_missing_a_block|$SHOVEL $LEVEL|"
  "terrain-violations-accept-everything|m_terrain_violations_accept_everything|$SHOVEL|"
  "terrain-violations-ignore-events|m_terrain_violations_ignore_events|$SHOVEL|"
  "wait-brick-survives-fortify|m_wait_brick_survives_fortify|$SHOVEL|"
  "fortify-skips-steel-blocks|m_fortify_skips_steel_blocks|$SHOVEL|"
  "expiry-skips-wait-steel-blocks|m_expiry_skips_wait_steel_blocks|$SHOVEL|"
  "wait-steel-retry-ignores-left|m_wait_steel_retry_ignores_left|$SHOVEL|"
  "wait-steel-retry-ignores-left-alone|m_wait_steel_retry_ignores_left_alone|$SHOVEL|"
  "hash-omits-lives|m_hash_omits_lives|$HASH|"
  "hash-omits-score|m_hash_omits_score|$HASH|"
  "hash-omits-kills|m_hash_omits_kills|$HASH|"
  "hash-omits-capped|m_hash_omits_capped|$HASH|"
  "hash-omits-powerup|m_hash_omits_powerup|$HASH|"
  "hash-omits-item-rng|m_hash_omits_item_rng|$HASH|"
  "hash-omits-clock|m_hash_omits_clock|$HASH|"
  "hash-omits-shovel-blocks|m_hash_omits_shovel_blocks|$HASH|"
  "hash-omits-grenaded|m_hash_omits_grenaded|$HASH|"
  "hash-omits-item-kinds|m_hash_omits_item_kinds|$HASH|"
  "hash-omits-shield|m_hash_omits_shield|$HASH|"
  "hash-omits-carrier|m_hash_omits_carrier|$HASH|"
  "tuning-id-leaks-g5-keys|m_tuning_id_leaks_g5_keys|$COMPAT $RULES|"
  "unknown-rules-defaults-to-1|m_unknown_rules_defaults_to_1|$RULES|"
  "g5-field-leaks-into-rules1-event|m_g5_field_leaks_into_rules1_event|$COMPAT|"
  "carry-drops-level|m_carry_drops_level|$CAMPAIGN $GOLDEN|"
  "session-seed-depends-on-position|m_session_seed_depends_on_position|$CAMPAIGN|"
  "capped-carried-across-stages|m_capped_carried_across_stages|$CAMPAIGN $HASH|"
  "carry-not-in-world|m_carry_not_in_world|$CAMPAIGN $GOLDEN|"
  "strict-list-count-only|m_strict_list_count_only|$CAMPAIGN|"
  "session-item-kinds-unvalidated|m_session_item_kinds_unvalidated|$CAMPAIGN|"
  "world-item-kinds-false-is-none|m_world_item_kinds_false_is_none|$CAMPAIGN|"
  "r-keeps-dev-entry|m_r_keeps_dev_entry|$FLOW|"
  "finished-stage-keeps-ticking|m_finished_stage_keeps_ticking|$FLOW|"
  "fuzz-skips-invariants|m_fuzz_skips_invariants|$FUZZ|"
  "fuzz-skips-block-table|m_fuzz_skips_block_table|$FUZZ|"
  "fuzz-forces-no-powerups|m_fuzz_forces_no_powerups|$FUZZ|"
  "g5-hooks-removed|m_g5_hooks_removed|$LIVES $POWER $SHOVEL $SCORE $CARRIER $HASH $GOLDEN|$LEGACY"
)

# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------

# A private copy of the tree the specs need.
make_copy() {
  local dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/g5mut.XXXXXX")"
  cp -R src config levels tests tools .busted "$dir/"
  ln -s "$ROOT/.rocks" "$dir/.rocks"
  echo "$dir"
}

kill_tree() { # pid: the process and all its descendants
  local child
  for child in $(pgrep -P "$1" 2>/dev/null || true); do
    kill_tree "$child"
  done
  kill "$1" 2>/dev/null || true
}

# A mutation can make a spec loop forever (a timer that never runs), so each
# run has a watchdog (SPEC_TIMEOUT seconds; no `timeout(1)` on stock macOS).
# A run that is killed counts as failing, i.e. the mutation is detected.
run_specs() { # dir specs... -> exit code of busted (124 on timeout)
  local dir="$1" pid waited=0
  shift
  # shellcheck disable=SC2068
  (cd "$dir" && exec "$BUSTED" --lua=luajit $@) &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [[ $waited -ge $SPEC_TIMEOUT ]]; then
      echo "g5-mutations: TIMEOUT after ${SPEC_TIMEOUT}s: $*"
      kill_tree "$pid"
      wait "$pid" 2>/dev/null || true
      return 124
    fi
    sleep 1
    waited=$((waited + 1))
  done
  wait "$pid"
}

run_one() { # name function fail_specs pass_specs
  local name="$1" fn="$2" fail_specs="$3" pass_specs="$4"
  local dir verdict="SURVIVED" code
  dir="$(make_copy)"
  if ! (cd "$dir" && "$fn") >"$LOGS/$name.log" 2>&1; then
    verdict="EDIT-FAILED"
  else
    set +e
    # shellcheck disable=SC2086
    run_specs "$dir" $fail_specs >>"$LOGS/$name.log" 2>&1
    code=$?
    set -e
    if [[ $code -ne 0 ]]; then
      verdict="DETECTED"
      if [[ -n "$pass_specs" ]]; then
        set +e
        # shellcheck disable=SC2086
        run_specs "$dir" $pass_specs >>"$LOGS/$name.pass.log" 2>&1
        code=$?
        set -e
        [[ $code -eq 0 ]] || verdict="LEGACY-BROKEN"
      fi
    fi
  fi
  rm -rf "$dir"
  echo "$verdict" >"$LOGS/$name.result"
}

# Baseline: every distinct spec set passes unmutated.
echo "g5-mutations: baseline (unmutated specs must pass)"
seen="|"
baseline_ok=1
dir="$(make_copy)"
for entry in "${MUTATIONS[@]}"; do
  if [[ -n "$ONLY" && "${entry%%|*}" != *"$ONLY"* ]]; then
    continue
  fi
  rest="${entry#*|}"
  rest="${rest#*|}"
  fail_specs="${rest%%|*}"
  pass_specs="${rest#*|}"
  for specs in $fail_specs $pass_specs; do
    case "$seen" in *"|$specs|"*) continue ;; esac
    seen="$seen$specs|"
    set +e
    run_specs "$dir" "$specs" >"$LOGS/baseline-$(basename "$specs" .lua).log" 2>&1
    code=$?
    set -e
    if [[ $code -ne 0 ]]; then
      echo "  BASELINE RED: $specs (see $LOGS/baseline-$(basename "$specs" .lua).log)" >&2
      baseline_ok=0
    fi
  done
done
rm -rf "$dir"
[[ $baseline_ok -eq 1 ]] || { echo "g5-mutations: the unmutated specs are not green" >&2; exit 1; }

# Mutations, JOBS at a time.
total=0
running=0
for entry in "${MUTATIONS[@]}"; do
  name="${entry%%|*}"
  rest="${entry#*|}"
  fn="${rest%%|*}"
  rest="${rest#*|}"
  fail_specs="${rest%%|*}"
  pass_specs="${rest#*|}"
  if [[ -n "$ONLY" && "$name" != *"$ONLY"* ]]; then
    continue
  fi
  total=$((total + 1))
  run_one "$name" "$fn" "$fail_specs" "$pass_specs" &
  running=$((running + 1))
  if [[ $running -ge $JOBS ]]; then
    wait
    running=0
  fi
done
wait

overall=0
detected=0
for entry in "${MUTATIONS[@]}"; do
  name="${entry%%|*}"
  if [[ -n "$ONLY" && "$name" != *"$ONLY"* ]]; then
    continue
  fi
  rest="${entry#*|}"
  rest="${rest#*|}"
  fail_specs="${rest%%|*}"
  verdict="$(cat "$LOGS/$name.result" 2>/dev/null || echo "NO-RESULT")"
  if [[ "$verdict" == "DETECTED" ]]; then
    detected=$((detected + 1))
  else
    overall=1
  fi
  printf 'MUTATION %-40s %-14s by: %s\n' "$name" "$verdict" "$fail_specs"
done
echo "g5-mutations: $detected / $total detected"
if [[ $overall -ne 0 ]]; then
  echo "g5-mutations: FAILED" >&2
  exit 1
fi
echo "g5-mutations: OK ($total mutations, each detected)"
