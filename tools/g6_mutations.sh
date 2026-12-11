#!/usr/bin/env bash
# G6 mutation check (G6_PLAN §11, WP6). Every mutation is a small textual edit
# (one or a few exact replacements) of the simulation, the input layer or the
# presentation, applied to a PRIVATE COPY of the working tree (src config levels
# tests tools), together with a focused set of specs that must FAIL under it.
# The working tree is never touched, so the script is safe while others edit,
# needs no clean tree and has nothing to restore. Before the mutations the same
# spec sets run unmutated and must PASS (a mutation is only meaningful against
# a green baseline). Prints one line per mutation (DETECTED / SURVIVED) and
# exits 1 if the baseline is red, an edit does not apply, or any mutation
# survives.
#
# Usage: tools/g6_mutations.sh [LOG_DIR]
#   G6_MUTATIONS_JOBS=N   parallel mutations (default 4)
#   G6_MUTATIONS_ONLY=s   run only the mutations whose name contains s
#   G6_MUTATIONS_TIMEOUT=S  seconds before a spec run is killed (default 240)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="${1:-$ROOT/build/g6-mutations}"
JOBS="${G6_MUTATIONS_JOBS:-4}"
SPEC_TIMEOUT="${G6_MUTATIONS_TIMEOUT:-240}"
ONLY="${G6_MUTATIONS_ONLY:-}"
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
STUN="tests/sim/stun_spec.lua"
RULES="tests/sim/rules_spec.lua"
COMPAT="tests/sim/rules_compat_spec.lua"
R2COMPAT="tests/sim/rules2_compat_spec.lua"
MANIFEST="tests/sim/golden_manifest_spec.lua"
G6GOLD="tests/sim/g6_golden_spec.lua"
FUZZ="tests/sim/fuzz_spec.lua"
SLOTS="tests/input/slots_spec.lua"
DEVICES="tests/input/devices_spec.lua"
PFX="tests/render/progress_fx_spec.lua"
HUDSPEC="tests/ui/hud_g5_spec.lua"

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

# --- the stun: timeline, stacking, blocking -----------------------------------
m_stun_starts_in_the_hit_tick() {
  edit src/sim/stun.lua 'function M.friendly_hit(_, t, b)
  if not t.stun_pending then' 'function M.friendly_hit(w, t, b)
  t.stun = w.tuning.stun_ticks
  if not t.stun_pending then'
}
m_stun_one_tick_short() {
  edit src/sim/stun.lua '      t.stun = ticks
      t.stun_pending = false' '      t.stun = ticks - 1
      t.stun_pending = false'
}
m_stun_one_tick_long() {
  edit src/sim/stun.lua '      t.stun = ticks
      t.stun_pending = false' '      t.stun = ticks + 1
      t.stun_pending = false'
}
m_refresh_stacks() {
  edit src/sim/stun.lua '      t.stun = ticks
      t.stun_pending = false' '      t.stun = t.stun + ticks
      t.stun_pending = false'
}
m_refresh_ignored_while_stunned() {
  edit src/sim/stun.lua '      t.stun = ticks
      t.stun_pending = false' '      if t.stun == 0 then
        t.stun = ticks
      end
      t.stun_pending = false'
}
m_refresh_reported_as_first() {
  edit src/sim/stun.lua '        refreshed = refreshed,' '        refreshed = false,'
}
# (An 'attribution goes to the last impact' mutation is an equivalent mutant with two
# players: every friendly impact on a player comes from the one partner, so first and
# last attribution are the same tank. The rule is covered by the stun spec's
# same-tick two-bullet case and by the code's first-impact guard.)
m_apply_before_countdown() {
  edit src/sim/sim.lua '  if prog then
    progress.timers(w, world.emit)
  end' '  if rules_mod.has_stun(w.rules) then
    stun.apply(w, world.emit, move.clear_ice)
  end
  if prog then
    progress.timers(w, world.emit)
  end'
}
m_shield_does_not_block_stun() {
  edit src/sim/bullets.lua '    and (stunning or not friendly)' '    and not friendly'
}
m_stun_applies_under_rules2() {
  edit src/sim/bullets.lua 'local stunning = friendly and rules_mod.has_stun(w.rules)' 'local stunning = friendly and w.rules >= 2'
}
m_g6_field_leaks_into_rules2_event() {
  edit src/sim/bullets.lua '  if w.prog then
    hit.shielded = shielded
  end' '  if w.prog then
    hit.shielded = shielded
    hit.stunning = stunning
  end'
}

# --- what a stun does ---------------------------------------------------------
m_stunned_player_moves() {
  edit src/sim/sim.lua 'and not (frozen and t.kind == "enemy") and not stunned then' 'and not (frozen and t.kind == "enemy") then'
}
m_stunned_player_fires() {
  edit src/sim/sim.lua 'if input_for(frame, t).fire_pressed and t.stun == 0 then' 'if input_for(frame, t).fire_pressed then'
}
m_stun_survives_a_lost_life() {
  edit src/sim/sim.lua '      if t.kind == "player" then
        stun.clear(t)
      end' ''
}
m_stun_keeps_ice_slide() {
  edit src/sim/stun.lua '      clear_ice(t)
      emit(w, {' '      emit(w, {'
}
m_pending_mark_never_cleared() {
  edit src/sim/stun.lua '      t.stun_pending = false
      clear_ice(t)' '      clear_ice(t)'
}

# --- hash, compat, identity --------------------------------------------------
m_hash_omits_stun() {
  edit src/sim/world.lua '      h:int(142):int(t.stun) -- G6 (rules 3): friendly-fire stun ticks left' '      -- (mutation) stun not hashed'
}
m_tuning_id_rules2_reads_stun_ticks() {
  edit src/sim/tuning.lua 'if not M.G6_KEYS[key] and (resolved == 2 or not M.G5_KEYS[key]) then' 'if resolved == 2 or not M.G5_KEYS[key] then'
}
m_unknown_rules_accepted() {
  edit src/sim/rules.lua 'M.SUPPORTED = { 1, 2, 3 }' 'M.SUPPORTED = { 1, 2, 3, 4 }'
}
m_golden_file_touched() {
  printf '\n' >>tests/fixtures/replays/stage01_win.lua
}
m_invariant_14b_removed() {
  edit src/sim/stun.lua '  if not before then
    return out
  end' '  if true then
    return out
  end'
}

# --- presentation -------------------------------------------------------------
m_stun_tint_missing() {
  edit src/render/progress_fx.lua '    return (t.stun or 0) > 0 and "ice" or nil' '    return nil'
}
m_hud_ignores_stun() {
  edit src/ui/hud.lua '  local stun = rules_mod.has_stun(w.rules) and t.stun or 0' '  local stun = 0'
}

# --- controller slots and focus -----------------------------------------------
m_slots_shift_when_a_pad_leaves() {
  edit src/input/slots.lua '    notice(self, ("P%d PAD LOST"):format(rec.slot))' '    notice(self, ("P%d PAD LOST"):format(rec.slot))
    self.owner[rec.slot] = nil'
}
m_claim_without_neutral() {
  edit src/input/slots.lua 'local function neutral(self, pad)
  if not pad:isConnected() then' 'local function neutral(self, pad)
  if true then
    return true
  end
  if not pad:isConnected() then'
}
m_spare_displaces_attached_owner() {
  edit src/input/slots.lua '    if o == nil or not attached(self, o) then' '    if true then'
}
m_one_player_auto_claims_p2() {
  edit src/input/slots.lua 'local function never_owned_slot(self)
  for s = 1, self.players do' 'local function never_owned_slot(self)
  for s = 1, 2 do'
}
m_stale_epoch_delivered() {
  edit src/input/slots.lua '    and rec.epoch == ev.epoch
' ''
}
m_focus_keys_not_suppressed() {
  edit src/input/devices.lua '        self.suppressed[k] = true' '        self.suppressed[k] = nil'
}
m_input_banked_while_unfocused() {
  edit src/input/devices.lua '  if isrepeat or not self.focused or not self.bound[key] then' '  if isrepeat or not self.bound[key] then'
}
m_pad_start_bound_again() {
  edit config/bindings.lua '    pause = {},
  },
  -- Left stick' '    pause = { "start" },
  },
  -- Left stick'
}

MUTATIONS=(
  "stun-starts-in-the-hit-tick|m_stun_starts_in_the_hit_tick|$STUN|"
  "stun-one-tick-short|m_stun_one_tick_short|$STUN $G6GOLD|"
  "stun-one-tick-long|m_stun_one_tick_long|$STUN|"
  "refresh-stacks|m_refresh_stacks|$STUN|"
  "refresh-ignored-while-stunned|m_refresh_ignored_while_stunned|$STUN|"
  "refresh-reported-as-first|m_refresh_reported_as_first|$STUN|"
  "apply-before-countdown|m_apply_before_countdown|$STUN|"
  "shield-does-not-block-stun|m_shield_does_not_block_stun|$STUN $G6GOLD|"
  "stun-applies-under-rules2|m_stun_applies_under_rules2|$STUN $R2COMPAT|"
  "g6-field-leaks-into-rules2-event|m_g6_field_leaks_into_rules2_event|$R2COMPAT|"
  "stunned-player-moves|m_stunned_player_moves|$STUN|"
  "stunned-player-fires|m_stunned_player_fires|$STUN|"
  "stun-survives-a-lost-life|m_stun_survives_a_lost_life|$STUN|"
  "stun-keeps-ice-slide|m_stun_keeps_ice_slide|$STUN|"
  "pending-mark-never-cleared|m_pending_mark_never_cleared|$STUN|"
  "hash-omits-stun|m_hash_omits_stun|$STUN|"
  "tuning-id-rules2-reads-stun-ticks|m_tuning_id_rules2_reads_stun_ticks|$RULES $R2COMPAT $COMPAT|"
  "unknown-rules-accepted|m_unknown_rules_accepted|$RULES|"
  "golden-file-touched|m_golden_file_touched|$MANIFEST|"
  "invariant-14b-removed|m_invariant_14b_removed|$FUZZ|"
  "stun-tint-missing|m_stun_tint_missing|$PFX|"
  "hud-ignores-stun|m_hud_ignores_stun|$HUDSPEC|"
  "slots-shift-when-a-pad-leaves|m_slots_shift_when_a_pad_leaves|$SLOTS $DEVICES|"
  "claim-without-neutral|m_claim_without_neutral|$SLOTS|"
  "spare-displaces-attached-owner|m_spare_displaces_attached_owner|$SLOTS|"
  "one-player-auto-claims-p2|m_one_player_auto_claims_p2|$SLOTS|"
  "stale-epoch-delivered|m_stale_epoch_delivered|$SLOTS|"
  "focus-keys-not-suppressed|m_focus_keys_not_suppressed|$SLOTS|"
  "input-banked-while-unfocused|m_input_banked_while_unfocused|$SLOTS|"
  "pad-start-bound-again|m_pad_start_bound_again|$SLOTS|"
)

# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------

# A private copy of the tree the specs need.
make_copy() {
  local dir
  dir="$(mktemp -d "${TMPDIR:-/tmp}/g6mut.XXXXXX")"
  cp -R src config levels tests tools .busted "$dir/"
  ln -s "$ROOT/.rocks" "$dir/.rocks"
  ln -s "$ROOT/assets" "$dir/assets" # read only (the HUD and render specs read the atlases)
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
      echo "g6-mutations: TIMEOUT after ${SPEC_TIMEOUT}s: $*"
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
echo "g6-mutations: baseline (unmutated specs must pass)"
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
[[ $baseline_ok -eq 1 ]] || { echo "g6-mutations: the unmutated specs are not green" >&2; exit 1; }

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
echo "g6-mutations: $detected / $total detected"
if [[ $overall -ne 0 ]]; then
  echo "g6-mutations: FAILED" >&2
  exit 1
fi
echo "g6-mutations: OK ($total mutations, each detected)"
