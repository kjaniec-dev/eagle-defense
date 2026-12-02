#!/bin/bash
# G3 R3 native acceptance runner (docs/acceptance/G3-macos.md). Run it on the
# owner's Mac, in Terminal, from the repo root, with the reviewed HEAD:
#
#   /bin/bash tools/g3_native_acceptance.sh <REVIEWED_HEAD_SHA> [STEP ...]
#
# STEP: all (default) | gate | captures | perf | soak. `all` runs gate,
# captures, perf and soak in that order (about 30 minutes, the soak is 10).
#
# Every artifact goes to a NEW folder outside build/:
#   native-evidence/g3-r3-native-<sha12>-<YYYYmmdd-HHMMSS>/
# (ignored by Git, never written by any sandbox tool, never removed by
# `make clean`). The make check artifacts in build/ are copied there right
# after the gate, before anything else can overwrite them. The folder gets a
# SUMMARY.txt (every step's command and exit status), SHA256SUMS and a
# .tar.gz next to it.
#
# This script collects evidence; it does not accept anything. The manual
# review (§4) and the owner's art approval (§5) are separate, and a timing
# budget failure is reported as FAIL (PERF FAIL ... timing=FAIL, exit 2).
#
# Portable to macOS /bin/bash 3.2 and BSD userland: no associative arrays,
# no empty-array expansion, no GNU-only flags. Off macOS it refuses to run
# unless G3_ACCEPT_SANDBOX_TEST=1 (tooling self-test only: the folder is
# then build/native-acceptance-selftest/... and every file says SANDBOX).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
OS="$(uname -s)"

die() {
  echo "native-acceptance: $*" >&2
  exit 1
}

[[ $# -ge 1 ]] || die "usage: /bin/bash tools/g3_native_acceptance.sh <REVIEWED_HEAD_SHA> [all|gate|captures|perf|soak ...]"
EXPECTED="$1"
shift
STEPS="${*:-all}"
[[ "$STEPS" == "all" ]] && STEPS="gate captures perf soak"
for s in $STEPS; do
  case "$s" in
    gate | captures | perf | soak) ;;
    *) die "unknown step '$s' (all, gate, captures, perf, soak)" ;;
  esac
done

SELFTEST=0
if [[ "$OS" != "Darwin" ]]; then
  [[ "${G3_ACCEPT_SANDBOX_TEST:-0}" == "1" ]] || die "this is the native macOS runner (uname: $OS)"
  SELFTEST=1
fi

# --- preflight: exact reviewed HEAD, clean worktree, LÖVE 11.5 -------------
HEAD_SHA="$(git rev-parse HEAD)" || die "not a git checkout"
case "$HEAD_SHA" in
  "$EXPECTED"*) ;;
  *) die "HEAD is $HEAD_SHA, not the reviewed $EXPECTED (git fetch origin && git checkout g3/visual-slice && git pull --ff-only)" ;;
esac
[[ ${#EXPECTED} -ge 12 ]] || die "give at least 12 characters of the reviewed SHA"
DIRTY="$(git status --porcelain --untracked-files=normal)"
[[ -z "$DIRTY" ]] || die "the worktree is not clean:
$DIRTY"

LOVE="${LOVE:-}"
if [[ -z "$LOVE" ]]; then
  if [[ -x /Applications/love.app/Contents/MacOS/love ]]; then
    LOVE=/Applications/love.app/Contents/MacOS/love
  else
    LOVE="$(command -v love || true)"
  fi
fi
[[ -n "$LOVE" ]] || die "LÖVE not found (install LÖVE 11.5 in /Applications or set LOVE=...)"
LOVE_VERSION="$("$LOVE" --version 2>&1 | head -1)"
case "$LOVE_VERSION" in
  *11.5*) ;;
  *) die "LÖVE 11.5 required, '$LOVE' reports: $LOVE_VERSION" ;;
esac
export LOVE
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"

STAMP="$(date +%Y%m%d-%H%M%S)"
SHA12="$(printf '%s' "$HEAD_SHA" | cut -c1-12)"
if [[ $SELFTEST == 1 ]]; then
  OUT="$ROOT/build/native-acceptance-selftest/g3-r3-SANDBOX-$SHA12-$STAMP"
else
  OUT="$ROOT/native-evidence/g3-r3-native-$SHA12-$STAMP"
fi
[[ ! -e "$OUT" ]] || die "$OUT already exists"
mkdir -p "$OUT/env" || die "cannot create $OUT"
SUMMARY="$OUT/SUMMARY.txt"
FAILED=0

note() {
  echo "$*" | tee -a "$SUMMARY"
}

# record NAME CODE: one summary line per command
record() {
  note "step $1: exit=$2"
  [[ "$2" == "0" ]] || FAILED=$((FAILED + 1))
}

# app TIMEOUT LOG ARGS...: one LÖVE run (Linux self-test under Xvfb)
app() {
  local log="$2"
  local secs="$1"
  shift 2
  mkdir -p "$(dirname "$log")"
  echo "\$ love . $*" >"$log"
  if [[ $SELFTEST == 1 ]]; then
    perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!"' "$secs" \
      xvfb-run -a -s "-screen 0 2560x1440x24" "$LOVE" "$ROOT" "$@" >>"$log" 2>&1
  else
    perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!"' "$secs" \
      "$LOVE" "$ROOT" "$@" >>"$log" 2>&1
  fi
}

{
  if [[ $SELFTEST == 1 ]]; then
    echo "SANDBOX SELF-TEST OF THE RUNNER (Linux, Xvfb, llvmpipe): NOT NATIVE EVIDENCE"
  else
    echo "NATIVE macOS run of the G3 R3 acceptance runner"
  fi
  echo "reviewed HEAD: $HEAD_SHA (expected $EXPECTED; worktree clean)"
  echo "started: $(date '+%Y-%m-%d %H:%M:%S %z')"
  echo "love: $LOVE ($LOVE_VERSION)"
  echo "steps: $STEPS"
} >"$SUMMARY"
cat "$SUMMARY"

# --- environment: machine, OS, displays and refresh rates, power ----------
{
  echo "uname: $(uname -a)"
  if [[ "$OS" == "Darwin" ]]; then
    sw_vers
    echo "model: $(sysctl -n hw.model 2>/dev/null)"
    echo "chip: $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
    echo "--- pmset -g (lowpowermode 1 can cap the refresh rate)"
    pmset -g 2>/dev/null
    echo "--- pmset -g batt (power source)"
    pmset -g batt 2>/dev/null
  fi
} >"$OUT/env/machine.txt" 2>&1
if [[ "$OS" == "Darwin" ]]; then
  # resolution and refresh of every display ("UI Looks like: ... @ 120.00Hz")
  system_profiler SPDisplaysDataType >"$OUT/env/displays.txt" 2>&1
  note "displays: $(grep -E 'Resolution|UI Looks like|Refresh|Hz' "$OUT/env/displays.txt" | tr -s ' ' | tr '\n' ';')"
fi
git log -1 --format='commit %H%n%an %ad%n%s' >"$OUT/env/git.txt"

# --- gate: make check, then copy its build/ artifacts at once ------------
step_gate() {
  mkdir -p "$OUT/gate"
  echo "== gate: make check (about 6 minutes; keep the window focused)"
  make check LOVE="$LOVE" 2>&1 | tee "$OUT/gate/make-check.log"
  local code=${PIPESTATUS[0]}
  echo "make check exit=$code" | tee -a "$OUT/gate/make-check.log"
  # preserve the per-run artifacts before anything else writes build/
  local f
  for f in build/smoke*.log build/smoke*.png; do
    [[ -e "$f" ]] && cp -p "$f" "$OUT/gate/"
  done
  [[ -d build/shader-check ]] && cp -pR build/shader-check "$OUT/gate/shader-check"
  [[ -d build/hidpi-sim ]] && cp -pR build/hidpi-sim "$OUT/gate/hidpi-sim-SIMULATED"
  record "gate (make check)" "$code"
  grep -E '^SMOKE (OK|FAIL)' "$OUT"/gate/smoke*.log 2>/dev/null | sed 's/ out=.*//' >"$OUT/gate/smoke-lines.txt"
  note "gate: $(grep -c '^.*SMOKE OK' "$OUT/gate/smoke-lines.txt") SMOKE OK, $(grep -c 'SMOKE FAIL' "$OUT/gate/smoke-lines.txt") SMOKE FAIL"
  note "gate: $(grep -E '^shader-check\[' "$OUT/gate/make-check.log" | tr '\n' ';')"
  note "gate: $(grep -E '^hidpi-sim: (OK|FAILED)' "$OUT/gate/make-check.log") (SIMULATED HiDPI, not native DPI evidence)"
}

# --- captures: shader-on review captures on the real display -------------
step_captures() {
  local d="$OUT/captures" code preset
  mkdir -p "$d"
  echo "== captures (native shader-on review captures)"
  SMOKE_SIZES="960x540 1280x720" SMOKE_ARENAS=g3_showcase ./tools/smoke.sh 120 "$d/showcase.png" \
    2>&1 | tee "$d/smoke-showcase.log"
  code=${PIPESTATUS[0]}
  record "captures: smoke showcase 960x540 1280x720" "$code"
  for preset in subtle balanced cinematic; do
    app 120 "$d/showcase-t406-$preset.log" --smoke=406 --script=showcase --window=960x540 \
      --debug-hud=off --preset=$preset --smoke-out="$d/showcase-t406-$preset.png" \
      --smoke-window-out="$d/showcase-t406-$preset-window.png"
    record "captures: t406 $preset 960x540" "$?"
  done
  app 120 "$d/showcase-t406-1440p.log" --smoke=406 --script=showcase --window=1280x720 \
    --debug-hud=off --smoke-out="$d/showcase-t406-1440p.png" \
    --smoke-window-out="$d/showcase-t406-1440p-window.png"
  record "captures: t406 balanced 1280x720" "$?"
  app 120 "$d/showcase-t406-off.log" --smoke=406 --script=showcase --window=960x540 \
    --debug-hud=off --post=off --smoke-out="$d/showcase-t406-off.png"
  record "captures: t406 post off" "$?"
  # one line per run: the per-run logs, not smoke.sh's console copy
  grep -h -E '^SMOKE (OK|FAIL)' "$d"/showcase-*.log | sed 's/ out=.*//' >"$d/smoke-lines.txt"
  note "captures: $(grep -c 'SMOKE OK' "$d/smoke-lines.txt") SMOKE OK, $(grep -c 'SMOKE FAIL' "$d/smoke-lines.txt") SMOKE FAIL; DPI and physical size in captures/smoke-lines.txt (native DPI evidence)"
}

# perf NAME TIMEOUT ARGS...: one perf run; its PERF line goes to the summary
perf_run() {
  local name="$1" secs="$2"
  shift 2
  local d="$OUT/perf"
  app "$secs" "$d/$name.log" "$@" --perf-out="$d/$name.txt"
  local code=$?
  record "perf $name" "$code"
  note "  $name: $(grep -E '^PERF ' "$d/$name.log" | head -1)"
  note "  $name: $(grep -E '^(refresh_hz|refresh_measured_hz|window):' "$d/$name.txt" 2>/dev/null | tr '\n' ';')"
}

# --- perf: the C7 runs (vsync on 1080p/1440p, post off, uncapped) --------
step_perf() {
  local n="${G3_ACCEPT_PERF_FRAMES:-3600}"
  mkdir -p "$OUT/perf"
  echo "== perf ($n frames per run; do not touch the machine)"
  perf_run 1080p-vsync-post-on 900 --perf="$n" --window=960x540 --vsync=on
  perf_run 1440p-vsync-post-on 900 --perf="$n" --window=1280x720 --vsync=on
  perf_run 1440p-vsync-post-off 900 --perf="$n" --window=1280x720 --vsync=on --post=off
  perf_run 1440p-uncapped-post-on 900 --perf="$n" --window=1280x720 --vsync=off
  perf_run 1440p-uncapped-post-off 900 --perf="$n" --window=1280x720 --vsync=off --post=off
}

# --- soak: 10 minutes, vsync on, 1440p -----------------------------------
step_soak() {
  local s="${G3_ACCEPT_SOAK_SECONDS:-600}"
  mkdir -p "$OUT/perf"
  echo "== soak ($s s; do not touch the machine)"
  perf_run "soak-${s}s" $((s + 300)) --soak="$s" --window=1280x720 --vsync=on
}

for s in $STEPS; do
  "step_$s"
done

# --- seal: checksums and an archive next to the folder -------------------
note "finished: $(date '+%Y-%m-%d %H:%M:%S %z'); failed steps: $FAILED"
if [[ $SELFTEST == 1 ]]; then
  note "RESULT: SANDBOX SELF-TEST ONLY (not native evidence)"
else
  note "RESULT: native evidence collected; acceptance still needs the manual review (§4) and the owner's approval (§5)"
fi
SUMS="$(cd "$OUT" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$f"; else sha256sum "$f"; fi
done)"
printf '%s\n' "$SUMS" >"$OUT/SHA256SUMS"
tar -czf "$OUT.tar.gz" -C "$(dirname "$OUT")" "$(basename "$OUT")"
echo "native-acceptance: evidence folder $OUT"
echo "native-acceptance: archive $OUT.tar.gz"
if [[ $FAILED -ne 0 ]]; then
  echo "native-acceptance: $FAILED step(s) FAILED (see SUMMARY.txt)"
  exit 1
fi
echo "native-acceptance: every step exited 0"
