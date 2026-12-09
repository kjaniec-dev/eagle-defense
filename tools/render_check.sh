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
# Linux runs under Xvfb with software GL: SANDBOX evidence only. macOS opens a
# real window (native automated evidence).
# Usage: tools/render_check.sh [LOG_DIR] [all|campaign]
#   campaign: only the campaign runs (mutation checks)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/render-check}"
ONLY="${2:-all}"
[[ "$ONLY" == all || "$ONLY" == campaign ]] || { echo "render-check: unknown mode '$ONLY'" >&2; exit 1; }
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
  local cmd=("$LOVE" "$ROOT" "$@")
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
    [[ $code -eq 0 && "$line" == "RENDER-CHECK OK"* ]] || { echo "render-check[$name]: expected OK" >&2; exit 1; }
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
echo "render-check: OK (5 goldens + F6 through 3 arenas; campaign stage01_win first $STAGE_TICKS ticks + F6 through the stages; missed-event recovery proven; stale cache detected)"
