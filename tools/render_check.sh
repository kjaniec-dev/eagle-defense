#!/usr/bin/env bash
# Real-app render check (G3_PLAN §6, §13.3; clarifications C2, C4). Runs
# `love . --render-check=<golden>` for the terrain, brick-demolition,
# terrain-stress, G1 shooting-gallery and G3 showcase goldens (the showcase:
# skinned dummies, their derived hit flashes and the HQ decor stay
# palette-pure and leave the cache placement intact): at every checkpoint the
# classification frame must equal w.cells cell for cell, the world canvas
# must be palette-pure, the terrain cache must sit unscaled at (164, 24),
# and the sim hash must equal the golden; then F6 through every arena with
# the same checks. Then two fault proofs (debug-only --fault flags):
#   drop-terrain-event                      -> still OK (missed-event recovery
#                                              rebuilds the cache)
#   drop-terrain-event,no-terrain-recovery  -> must FAIL (the check catches a
#                                              stale cache)
# Campaign (G4 review P2-3): the first STAGE_TICKS ticks of the stage01_win
# golden (2P) in stage mode: the same checks plus the golden's identity
# (stage, players, stage_id, tuning_id), real enemy spawns drawn at their
# boxes, destroyed terrain with dirty cache updates, then F6 through every
# stage and back; and the stale-cache fault proof on that campaign run.
# Rules 2 (G5_PLAN §10, §12): the goldens stage01_g5_clear and stage02_g5_carry
# through the real app state (ctx.entry from the replay header, as in play)
# with the per-golden checks plus: the uncollected power-up is drawn, and the
# Shovel warning covers exactly the steel enclosure cells. Then two scenarios
# (src/app/render_check_g5.lua):
#   scenario:shovel      a Shovel pickup, the warning blink, the expiry and a
#                        stage restart: the terrain cache follows as partial
#                        redraws, never a wholesale rebuild (recovered = 0)
#   scenario:worst_case  the worst-case frame (two shields, a power-up, Shovel
#                        steel with the warning blink, the Clock tint, three
#                        carriers, the full 2P rules-2 HUD): draw calls and
#                        canvas switches against the budgets (100 / 12), the
#                        items atlas adds at most four batches (one per layer), and the
#                        lighting pass is still one batch. The counts are
#                        printed.
# Linux runs under Xvfb with software GL: SANDBOX evidence only. macOS opens a
# real window (native automated evidence).
# Usage: tools/render_check.sh [LOG_DIR] [all|campaign|rules2|rules3|environments|production]
#   campaign: only the campaign runs (mutation checks)
#   rules2:   only the rules-2 runs
#   rules3:   only the rules-3 (G6 stun) runs
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/render-check}"
ONLY="${2:-all}"
case "$ONLY" in
  all|campaign|rules2|rules3|environments|production) ;;
  *) echo "render-check: unknown mode '$ONLY'" >&2; exit 1 ;;
esac
STAGE_TICKS=360
OS="$(uname -s)"
LOVE="${LOVE:-love}"
if ! command -v "$LOVE" >/dev/null 2>&1 && [[ "$OS" == "Darwin" ]] \
  && [[ -x /Applications/love.app/Contents/MacOS/love ]]; then
  LOVE=/Applications/love.app/Contents/MacOS/love
fi
command -v "$LOVE" >/dev/null 2>&1 || { echo "render-check: '$LOVE' not found" >&2; exit 1; }
TIMEOUT_SECS="${RENDER_CHECK_TIMEOUT:-300}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
export ALSOFT_DRIVERS="${ALSOFT_DRIVERS:-null}"

run_with_timeout() {
  local secs="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$secs" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$secs" "$@"
  else
    perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!"' "$secs" "$@"
  fi
}

# run NAME EXPECT(OK|FAIL) [extra args...]
run() {
  local name="$1" expect="$2"
  shift 2
  local log="$OUT/$name.log"
  local cmd=("$LOVE" "${GAME_ROOT:-$ROOT}" "$@")
  set +e
  if [[ "$OS" == "Linux" ]]; then
    run_with_timeout "$TIMEOUT_SECS" xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}" >"$log" 2>&1
  else
    run_with_timeout "$TIMEOUT_SECS" "${cmd[@]}" >"$log" 2>&1
  fi
  local code=$?
  set -e
  local line
  line="$(grep -E '^RENDER-CHECK (OK|FAIL)' "$log" | head -1 || true)"
  echo "render-check[$name]: ${line:0:240}"
  if [[ -z "$line" ]]; then
    echo "render-check[$name]: no RENDER-CHECK line (exit $code), log: $log" >&2
    grep -v -E '^(ALSA|\[ALSOFT\])' "$log" | tail -20 >&2
    exit 1
  fi
  if [[ "$expect" == "OK" ]]; then
    [[ $code -eq 0 && "$line" == "RENDER-CHECK OK"* ]] || {
      echo "render-check[$name]: expected OK; full line: $line" >&2
      exit 1
    }
  else
    [[ $code -ne 0 && "$line" == "RENDER-CHECK FAIL"* ]] || {
      echo "render-check[$name]: the induced fault was NOT detected (expected FAIL)" >&2
      exit 1
    }
  fi
  printf '%s\n' "$line"
}

R=tests/fixtures/replays
campaign() {
  local line
  line="$(run stage01 OK "--render-check=$R/stage01_win.lua" "--render-check-ticks=$STAGE_TICKS" | tail -1)"
  case "$line" in
    *" ticks=$STAGE_TICKS of "*"identity_checks=2 "*" stage=01 players=2 "*) ;;
    *) echo "render-check: the campaign run did not report stage 01 (2P), $STAGE_TICKS ticks, identity" >&2; exit 1 ;;
  esac
  run stage01-fault-no-recovery FAIL "--render-check=$R/stage01_win.lua" \
    "--render-check-ticks=$STAGE_TICKS" --fault=drop-terrain-event,no-terrain-recovery >/dev/null
}
# Picks the named key=value fields out of a RENDER-CHECK line.
fields() {
  local line="$1" f out=""
  shift
  for f in "$@"; do
    out="$out $(printf '%s\n' "$line" | tr ' ' '\n' | grep -E "^$f=" | head -1)"
  done
  printf '%s' "${out# }"
}

# G5 rules 2: two goldens and the two scenarios (all must be OK).
rules2() {
  local line g
  for g in stage01_g5_clear stage02_g5_carry; do
    line="$(run "$g" OK "--render-check=$R/$g.lua" | tail -1)"
    case "$line" in
      *" rules=2 "*) ;;
      *) echo "render-check: $g did not run under rules 2" >&2; exit 1 ;;
    esac
    case "$line" in
      *" powerup_frames=0 "*) echo "render-check: $g: no power-up was drawn at a check" >&2; exit 1 ;;
    esac
    echo "render-check[$g]: $(fields "$line" powerup_frames powerup_kinds warning_frames warning_cells missed_event_rebuilds)"
  done
  line="$(run scenario-shovel OK "--render-check=scenario:shovel" | tail -1)"
  case "$line" in
    *" missed_event_rebuilds=0 "*" scenario=shovel "*" warning_checks=2 restart_full_builds=1 "*) ;;
    *) echo "render-check: the shovel scenario did not report recovered=0, both warning looks and one full build per stage" >&2; exit 1 ;;
  esac
  echo "render-check[scenario-shovel]: $(fields "$line" steel_cells fortify_partial restore_partial warning_checks terrain_full terrain_partial missed_event_rebuilds)"
  line="$(run scenario-worst-case OK "--render-check=scenario:worst_case" | tail -1)"
  case "$line" in
    *" scenario=worst_case shields=2 carriers=3 "*" light_stamp_batches=1 emissive_stamp_batches=1 "*) ;;
    *) echo "render-check: the worst-case frame did not report 2 shields, 3 carriers and one stamp batch per pass" >&2; exit 1 ;;
  esac
  echo "render-check[worst-case]: $(fields "$line" shields carriers frozen_enemies shovel_steel_cells draw_calls canvas_switches draw_calls_without_items items_batches_added items_draws light_stamp_batches emissive_stamp_batches)"
}

# G6 rules 3: the two stun goldens. The stunned tank must show the ice tint at
# the checked frames (stun_drawn), and no terrain recovery may be needed.
rules3() {
  local line g checked
  for g in stage01_g6_friendly_fire stage02_g6_stun_hostile; do
    line="$(run "$g" OK "--render-check=$R/$g.lua" | tail -1)"
    case "$line" in
      *" rules=3 "*) ;;
      *) echo "render-check: $g did not run under rules 3" >&2; exit 1 ;;
    esac
    checked="$(printf '%s\n' "$line" | tr ' ' '\n' | grep -E '^stun_checked=' | head -1)"
    [[ "$checked" != "stun_checked=0" && -n "$checked" ]] || {
      echo "render-check: $g: no stunned player was checked" >&2; exit 1; }
    echo "render-check[$g]: $(fields "$line" stun_checked stun_drawn missed_event_rebuilds)"
  done
  line="$(run scenario-worst-case-r3 OK "--render-check=scenario:worst_case_r3" | tail -1)"
  case "$line" in
    *" rules=3 "*" scenario=worst_case_r3 shields=2 carriers=3 "*" light_stamp_batches=1 emissive_stamp_batches=1 "*" stunned=2 notices=4"*) ;;
    *) echo "render-check: the rules-3 worst-case frame did not report 2 stunned players, 4 notices and one stamp batch per pass" >&2; exit 1 ;;
  esac
  echo "render-check[worst-case-r3]: $(fields "$line" stunned notices shields carriers draw_calls canvas_switches draw_calls_without_items items_batches_added items_draws light_stamp_batches emissive_stamp_batches)"
}

# G7-B1 opens the real app with in-memory fixture atlases. Run from the
# repo so the tool can resolve the same files as the production app.
environments() (
  cd "$ROOT"
  local line bad_code=0
  local GAME_ROOT="$ROOT/tools/g7_review_sheet"
  local replay_args=("--render-check=$R/stage01_win.lua" "--render-check-ticks=$STAGE_TICKS")
  line="$(run stage02-fixture OK --check "${replay_args[@]}" --vsync=off | tail -1)"
  case "$line" in
    *" environment_checks=1 "*) ;;
    *) echo "render-check: the environment fixture frame was not checked" >&2; exit 1 ;;
  esac
  line="$(run stale-env FAIL --check "${replay_args[@]}" --vsync=off     --fault=stale-env | tail -1)"
  case "$line" in
    *"after F6 -> stage 02: stale environment atlas"*) ;;
    *) echo "render-check: unexpected failure for stale-env: $line" >&2; exit 1 ;;
  esac
  line="$(run worst-case-fixture OK --check --render-check=scenario:worst_case_r3     --vsync=off | tail -1)"
  case "$line" in
    *" environment_checks="*" scenario=worst_case_r3 "*" light_stamp_batches=1 emissive_stamp_batches=1 "*) ;;
    *) echo "render-check: missing fixture workload or stamp checks" >&2; exit 1 ;;
  esac
  echo "render-check[worst-case-fixture]: $(fields "$line" environment_checks draw_calls canvas_switches items_batches_added light_stamp_batches emissive_stamp_batches)"
  local cmd=("$LOVE" "$GAME_ROOT" --residency)
  if [[ "$OS" == "Linux" ]]; then
    cmd=(xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}")
  fi
  run_with_timeout "$TIMEOUT_SECS" "${cmd[@]}" >"$OUT/environment-residency.log" 2>&1 || bad_code=$?
  if [[ "$bad_code" != 0 ]] || ! grep '^G7 RESIDENCY OK ' "$OUT/environment-residency.log"; then
    cat "$OUT/environment-residency.log" >&2
    exit 1
  fi
  echo "render-check: OK (G7-B1 test fixtures, F6, stale-atlas fault and texture residency)"
)

production_environments() (
  cd "$ROOT"
  local GAME_ROOT="$ROOT/tools/g7_review_sheet"
  local line name
  for name in countryside industrial winter stronghold; do
    line="$(run "$name-worst-case" OK --production-check "$name" \
      --render-check=scenario:worst_case_r3 --vsync=off | tail -1)"
    case "$line" in
      *" environment_checks=4 "*" light_stamp_batches=1 emissive_stamp_batches=1 "*) ;;
      *) echo "render-check: missing production workload for $name" >&2; exit 1 ;;
    esac
    echo "render-check[$name]: $(fields "$line" environment_checks draw_calls canvas_switches light_stamp_batches emissive_stamp_batches)"

    local cmd=("$LOVE" "$GAME_ROOT" --residency "$name")
    if [[ "$OS" == "Linux" ]]; then
      cmd=(xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}")
    fi
    if ! run_with_timeout "$TIMEOUT_SECS" "${cmd[@]}" >"$OUT/$name-residency.log" 2>&1 ||
      ! grep '^G7 RESIDENCY OK ' "$OUT/$name-residency.log"; then
      cat "$OUT/$name-residency.log" >&2
      exit 1
    fi
  done

  local mode expected
  for mode in cycle-production validate-production; do
    local cmd=("$LOVE" "$GAME_ROOT" "--$mode")
    if [[ "$OS" == "Linux" ]]; then
      cmd=(xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}")
    fi
    expected="FIVE-ENV"
    [[ "$mode" == "validate-production" ]] && expected="PRODUCTION ART"
    if ! run_with_timeout "$TIMEOUT_SECS" "${cmd[@]}" >"$OUT/$mode.log" 2>&1 ||
      ! grep "^G7 $expected OK " "$OUT/$mode.log"; then
      cat "$OUT/$mode.log" >&2
      exit 1
    fi
  done
)

if [[ "$ONLY" == "production" ]]; then
  production_environments
  exit 0
fi
if [[ "$ONLY" == "environments" ]]; then
  environments
  exit 0
fi
if [[ "$ONLY" == "rules3" ]]; then
  rules3
  echo "render-check: OK (rules 3: 2 goldens, the stun tint drawn; SANDBOX evidence)"
  exit 0
fi
if [[ "$ONLY" == "rules2" ]]; then
  rules2
  echo "render-check: OK (rules 2: 2 goldens, shovel partial redraw, worst-case frame; SANDBOX evidence)"
  exit 0
fi
if [[ "$ONLY" == "campaign" ]]; then
  campaign
  echo "render-check: OK (campaign: stage01_win first $STAGE_TICKS ticks + F6 through the stages; stale cache detected)"
  exit 0
fi
for g in terrain_tour brick_demolition terrain_stress shooting_gallery g3_showcase; do
  run "$g" OK "--render-check=$R/$g.lua" >/dev/null
done
line="$(run fault-drop OK "--render-check=$R/brick_demolition.lua" --fault=drop-terrain-event | tail -1)"
case "$line" in
  *"missed_event_rebuilds=0 "*) echo "render-check: the dropped event did not trigger a rebuild" >&2; exit 1 ;;
esac
run fault-drop-no-recovery FAIL "--render-check=$R/brick_demolition.lua" \
  --fault=drop-terrain-event,no-terrain-recovery >/dev/null
campaign
rules2
rules3
environments
production_environments
echo "render-check: OK (5 goldens + F6 through 3 arenas; campaign stage01_win first $STAGE_TICKS ticks + F6 through the stages; missed-event recovery proven; stale cache detected; rules 2: 2 goldens, shovel partial redraw, worst-case frame; rules 3: 2 goldens, the stun tint)"
