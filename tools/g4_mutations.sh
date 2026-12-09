#!/usr/bin/env bash
# G4 mutation check (G4_PLAN §15.8, C7). Each mutation is applied alone to
# the committed tree (exactly one textual replacement), the named check is
# run and must FAIL, and the file is restored from git. Requires a clean
# tree. Writes one line per mutation; exit 0 only if every one is DETECTED.
# Usage: tools/g4_mutations.sh [LOG_DIR]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="${1:-$ROOT/build/g4-mutations}"
cd "$ROOT"
[[ -z "$(git status --porcelain -- src tools tests config levels)" ]] \
  || { echo "g4-mutations: the tree must be clean (it is restored from git)" >&2; exit 1; }
mkdir -p "$LOGS"
PLATFORM="$(tools/platform.sh)"
export LUA_PATH="./?.lua;./?/init.lua;.rocks/$PLATFORM/share/lua/5.1/?.lua;.rocks/$PLATFORM/share/lua/5.1/?/init.lua;;"
export LUA_CPATH=".rocks/$PLATFORM/lib/lua/5.1/?.so;;"
BUSTED=(".rocks/$PLATFORM/bin/busted" --lua=luajit)

replace_once() {
  OLD="$2" NEW="$3" perl -e '
    local $/; my $f = $ARGV[0];
    open(my $in, "<", $f) or die "cannot read $f\n"; my $s = <$in>; close $in;
    my $n = () = $s =~ /\Q$ENV{OLD}\E/g;
    die "mutation target found $n times in $f (expected exactly 1)\n" unless $n == 1;
    $s =~ s/\Q$ENV{OLD}\E/$ENV{NEW}/;
    open(my $out, ">", $f) or die "cannot write $f\n"; print $out $s; close $out;' "$1"
}

# name | file | old | new | check (a command; must fail under the mutation)
MUTATIONS=(
  # C2: HQ collision
  'hq-does-not-block-tanks|src/sim/move.lua|  if hq and geom.overlaps(x, y, T, T, hq.x, hq.y, T, T) then
    return true|  if false then
    return true|busted tests/sim/hq_spec.lua'
  'hq-before-terrain|src/sim/bullets.lua|      if b.alive and not destruction.resolve(w, b, batch, false, emit) then
        hq_mod.resolve(w, b, false, emit)|      if b.alive and not hq_mod.resolve(w, b, false, emit) then
        destruction.resolve(w, b, batch, false, emit)|busted tests/sim/hq_spec.lua'
  'hq-destroyed-event-twice|src/sim/hq.lua|  local destroys = hq.alive|  local destroys = true|busted tests/sim/hq_spec.lua'
  'destroyed-hq-lets-bullets-pass|src/sim/hq.lua|  if not M.overlaps(w, b.x, b.y, b.size, b.size) then
    return false
  end|  if not M.overlaps(w, b.x, b.y, b.size, b.size) or not w.hq.alive then
    return false
  end|busted tests/sim/hq_spec.lua'
  'victory-wins-on-deadline|src/sim/stage.lua|  if not w.hq.alive then
    w.outcome, w.outcome_tick = "defeat", w.tick|  if not w.hq.alive and not (w.clear_at and w.tick >= w.clear_at) then
    w.outcome, w.outcome_tick = "defeat", w.tick|busted tests/sim/spawner_spec.lua'
  # C3: archetypes and damage
  'enemy-bullet-damages-enemy|src/sim/bullets.lua|  local friendly = b.faction == t.faction|  local friendly = b.faction == t.faction and t.kind ~= "enemy"|busted tests/sim/enemies_spec.lua'
  'armor-dies-in-one-hit|src/sim/bullets.lua|      t.hp = t.hp - 1|      t.hp = 0|busted tests/sim/enemies_spec.lua'
  'hammer-breaks-steel|src/sim/bullets.lua|  return t.kind == "player" and t.level >= w.tuning.steel_break_level|  return (t.kind == "player" and t.level >= w.tuning.steel_break_level) or t.archetype == "power"|busted tests/sim/enemies_spec.lua'
  'hammer-normal-bullets|src/sim/archetypes.lua|M.FAST_BULLETS = { power = true }|M.FAST_BULLETS = {}|busted tests/sim/enemies_spec.lua'
  'bastion-wrong-armor-stage|config/presentation.lua|  ARMOR_STAGES = { [4] = "s4", [3] = "s3", [2] = "s2", [1] = "s1" },|  ARMOR_STAGES = { [4] = "s1", [3] = "s2", [2] = "s3", [1] = "s4" },|busted tests/app/stage_mode_spec.lua'
  # C1: deterministic AI
  'ai-repicks-blocked-direction|src/sim/ai.lua|    local excluded = t.ai_blocked and t.ai_dir or nil|    local excluded = nil|busted tests/sim/ai_spec.lua'
  'ai-blocked-while-sliding|src/sim/ai.lua|  t.ai_blocked = t.x == x0 and t.y == y0 and not was_sliding|  t.ai_blocked = t.x == x0 and t.y == y0|busted tests/sim/ai_spec.lua'
  'ai-ignores-target|src/sim/ai.lua|      out[i] = tu.ai_bias_target|      out[i] = tu.ai_bias_other|busted tests/sim/ai_spec.lua'
  # C4: spawner and lifecycle
  'rotation-order|src/sim/stage.lua|M.ROTATION = { 2, 3, 1 }|M.ROTATION = { 2, 1, 3 }|busted tests/sim/spawner_spec.lua'
  'cap-off-by-one|src/sim/stage.lua|    and M.on_field(w) < sp.cap|    and M.on_field(w) <= sp.cap|busted tests/sim/spawner_spec.lua'
  'spawn-into-occupied-point|src/sim/stage.lua|      if move.box_blocked(w, m.x, m.y, nil) then|      if false then|busted tests/sim/spawner_spec.lua'
  'marker-skipped|src/sim/stage.lua|      m.left = m.left - 1|      m.left = 0|busted tests/sim/spawner_spec.lua'
  'victory-one-kill-early|src/sim/stage.lua|  if sp.destroyed == M.ROSTER_TOTAL and w.clear_at == nil then|  if sp.destroyed == M.ROSTER_TOTAL - 1 and w.clear_at == nil then|busted tests/sim/spawner_spec.lua'
  'spawn-after-outcome|src/sim/sim.lua|    if not terminal then
      stage.spawner_phase(w, world.emit)|    if true then
      stage.spawner_phase(w, world.emit)|busted tests/sim/spawner_spec.lua'
  'respawn-after-outcome|src/sim/sim.lua|  if not terminal then
    for _, t in ipairs(w.tanks) do|  if true then
    for _, t in ipairs(w.tanks) do|busted tests/sim/spawner_spec.lua'
  'p2-present-in-1p|src/sim/world.lua|opts.players == 2 and arena.entities[2] or nil|arena.entities[2]|busted tests/sim/level_spec.lua tests/sim/spawner_spec.lua'
  # C5: replays, identity and hashing
  'stage-id-ignores-players|src/sim/level.lua|  h:str("stage"):int(built.meta.id):int(players)|  h:str("stage"):int(built.meta.id)|busted tests/sim/stage_replay_spec.lua'
  'outcome-not-hashed|src/sim/stage.lua|  h:int(OUTCOME_CODE[w.outcome] or 0):int(w.outcome_tick or -1):int(w.clear_at or -1)|  h:int(0):int(w.outcome_tick or -1):int(w.clear_at or -1)|busted tests/sim/stage_replay_spec.lua'
  # presentation and C6 workload
  'anim-keeps-removed-tanks|src/render/anim.lua|    if not (tanks[j] and tanks[j].id == id) then
      entries[id] = nil|    if false then
      entries[id] = nil|busted tests/render/anim_spec.lua'
  'result-overlay-missing|src/ui/hud.lua|  if st.world.outcome then
    M.draw_result(lg, st.world.outcome)|  if false then
    M.draw_result(lg, st.world.outcome)|busted tests/app/stage_mode_spec.lua'
  'restart-outside-benchmark|src/app/states/arena.lua|    if self.world.outcome and ctx.auto_restart then|    if self.world.outcome then|busted tests/app/stage_workload_spec.lua'
  'coverage-gate-ignores-kills|src/app/perf.lua|  need(cov.kills > 0, "no enemy destroyed")|  need(true, "no enemy destroyed")|busted tests/app/stage_workload_spec.lua'
  'coverage-gate-ignores-terminal|src/app/perf.lua|    cov.terminal_ticks * 1000 <= cov.ticks * M.COVERAGE.terminal_max_permille,|    true,|busted tests/app/stage_workload_spec.lua'
  # C7: fuzz positive control
  'fuzz-skips-invariants|tools/g4_fuzz.lua|      local bad = sim.violations(w)|      local bad = {}|busted tests/sim/fuzz_spec.lua'
  # G4 review P2-1: 1P stage input normalisation
  'p1-stage-records-p2-input|src/app/states/arena.lua|    if self.stage and self.players == 1 then|    if false then|busted tests/app/stage_mode_spec.lua'
  'p1-normalisation-mutates-caller|src/app/states/arena.lua|  out = out or {}|  out = frame|busted tests/app/stage_mode_spec.lua'
  # G4 review P2-2: shot concealment by the shooter box, owner cleanup
  'shot-event-without-shooter-box|src/sim/bullets.lua|    tank_x = t.x,|    tank_x = nil,|busted tests/render/shot_concealment_spec.lua'
  'shot-concealed-by-bullet-box|src/render/fx.lua|    if e.tank_x then|    if false then|busted tests/render/shot_concealment_spec.lua'
  'owner-kept-after-hq-hit|src/render/presentation.lua| or e.type == "tank_hit" or e.type == "bullet_hit_hq" then| or e.type == "tank_hit" then|busted tests/render/shot_concealment_spec.lua'
  # G4 review P2-3: campaign render check (real app)
  'enemies-not-drawn|src/render/arena_view.lua|      local frame = anim.track_frame(d.p.anim, t.id, s.frames)
      lg.draw(units, atlas.quad(name, variant, dir, frame), x, y)
    end
  end
end|      local frame = anim.track_frame(d.p.anim, t.id, s.frames)
      lg.draw(units, atlas.quad(name, variant, dir, frame), x, t.kind == "enemy" and -999 or y)
    end
  end
end|tools/render_check.sh build/g4-mutations/rc campaign'
  'render-check-opens-no-stage|src/app/app.lua|    if App.rc.replay.stage then|    if false then|tools/render_check.sh build/g4-mutations/rc campaign'
  # G4 native findings N2: one stamp atlas (draw-call batching)
  'light-stamps-own-images|src/render/post.lua|  local q = post.stamps[r * 8 + s]
  if q then|  local q = post.stamps[r * 8 + s]
  if false then|busted tests/render/post_spec.lua'
  'emissive-stamps-own-images|src/render/post.lua|  local q = post.estamps[r]
  if q then|  local q = post.estamps[r]
  if false then|busted tests/render/post_spec.lua'
  'stamp-atlas-no-border|src/render/post.lua|M.STAMP_PAD = 1|M.STAMP_PAD = 0|busted tests/render/post_spec.lua'
  'stamp-atlas-wrong-texel|src/render/post.lua|  return st.px[y * st.w + x + 1] * M.STEP / 255, 0, 0, 0|  return st.px[y * st.w + x + 1] * M.STEP / 255, 0, 0, 1|busted tests/render/post_spec.lua'
  # Refresh-rate independence (owner decision 2026-12-09, G4_PLAN §19)
  'loop-one-tick-per-frame|src/core/loop.lua|  self.accumulator = self.accumulator + frame_dt|  self.accumulator = self.step|busted tests/app/cadence_spec.lua'
  'input-taps-not-latched|src/input/mapper.lua|    local latched = pressed[p]|    local latched = {}|busted tests/app/cadence_spec.lua'
  'presentation-advances-per-frame|src/app/states/arena.lua|  function state:draw()
    require("src.render.arena_view").draw(self:view_model())|  function state:draw()
    presentation.update(self.pres, {}, self.world)
    require("src.render.arena_view").draw(self:view_model())|busted tests/app/cadence_spec.lua'
  'update-budget-counts-idle-frames|src/app/perf.lua|  if f.tick == nil or f.tick ~= prev_tick then|  if true then|busted tests/app/perf_spec.lua'
  'pacing-ignores-frame-limit|src/app/perf.lua|  if M.limit_active(refresh, vsync, limit) then
    return limit|  if false then
    return limit|busted tests/app/perf_spec.lua'
  'pacer-bursts-after-stall|src/core/pacer.lua|    start = now -- a stall: restart the grid, no burst|    start = start|busted tests/core/pacer_spec.lua'
)

overall=0
for entry in "${MUTATIONS[@]}"; do
  name="${entry%%|*}"
  rest="${entry#*|}"
  file="${rest%%|*}"
  rest="${rest#*|}"
  old="${rest%%|*}"
  rest="${rest#*|}"
  new="${rest%%|*}"
  check="${rest#*|}"
  replace_once "$file" "$old" "$new"
  set +e
  if [[ "$check" == busted* ]]; then
    # shellcheck disable=SC2086
    "${BUSTED[@]}" ${check#busted } >"$LOGS/$name.log" 2>&1
  else
    # shellcheck disable=SC2086
    $check >"$LOGS/$name.log" 2>&1
  fi
  code=$?
  set -e
  git checkout -q -- "$file"
  if [[ $code -ne 0 ]]; then
    verdict="DETECTED"
  else
    verdict="NOT DETECTED"
    overall=1
  fi
  echo "MUTATION $name ($file) -> $verdict by: $check"
done
[[ -z "$(git status --porcelain -- src tools tests config levels)" ]] || { echo "g4-mutations: tree not restored" >&2; exit 1; }
if [[ $overall -ne 0 ]]; then
  echo "g4-mutations: FAILED" >&2
  exit 1
fi
echo "g4-mutations: OK (${#MUTATIONS[@]} mutations, each detected)"
