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
# `make clean`). The folder gets a SUMMARY.txt (every step's command and
# exit status), SHA256SUMS and a .tar.gz next to it.
#
# Isolation per execution (N1): the gate runs `make check` with its build
# directory inside this execution's folder (gate/build/), so no artifact of
# an earlier run (a sandbox run of the shared checkout, an earlier native
# run) can be read or copied as evidence. Results are counted only from the
# logs this execution wrote: the gate's smoke logs must be exactly the runs
# tools/smoke.sh reports (runs=N), each with one SMOKE OK; a LÖVE run that
# exits 0 without its SMOKE/PERF result line is a failed step. Before
# sealing, every file in the folder must be newer than the execution's
# start stamp (env/run-start.stamp), or the run fails as contaminated.
#
# Setup (N2): the summary records the displays online and, per perf run,
# the active display and the display count the app reports. On macOS the
# perf and soak steps need AC power and Low Power Mode off (else SETUP
# INVALID, not run). G3_ACCEPT_EXPECT_HZ=<hz> also requires every perf run
# to report that refresh rate and to present within 5 % of it (else SETUP
# INVALID, a failed step).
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
# every file of this execution must be newer than this stamp (see the seal)
STAMP_FILE="$OUT/env/run-start.stamp"
date '+%Y-%m-%d %H:%M:%S %z' >"$STAMP_FILE"
sleep 1
SUMMARY="$OUT/SUMMARY.txt"
FAILED=0
EXPECT_HZ="${G3_ACCEPT_EXPECT_HZ:-}"
case "$EXPECT_HZ" in
  "" | [1-9] | [1-9][0-9] | [1-9][0-9][0-9]) ;;
  *) die "G3_ACCEPT_EXPECT_HZ must be a refresh rate in Hz, got '$EXPECT_HZ'" ;;
esac

note() {
  echo "$*" | tee -a "$SUMMARY"
}

# record NAME CODE: one summary line per command
record() {
  note "step $1: exit=$2"
  [[ "$2" == "0" ]] || FAILED=$((FAILED + 1))
}

# app TIMEOUT LOG ARGS...: one LÖVE run, stdin closed (Linux self-test
# under Xvfb)
app() {
  local log="$2"
  local secs="$1"
  shift 2
  mkdir -p "$(dirname "$log")"
  echo "\$ love . $*" >"$log"
  if [[ $SELFTEST == 1 ]]; then
    perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!"' "$secs" \
      xvfb-run -a -s "-screen 0 2560x1440x24" "$LOVE" "$ROOT" "$@" >>"$log" 2>&1 </dev/null
  else
    perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!"' "$secs" \
      "$LOVE" "$ROOT" "$@" >>"$log" 2>&1 </dev/null
  fi
}

# smoke_app NAME TIMEOUT LOG ARGS...: one smoke run; it passes only with
# exit 0 AND a SMOKE OK line in its own log
smoke_app() {
  local name="$1" secs="$2" log="$3" code
  shift 3
  app "$secs" "$log" "$@"
  code=$?
  if [[ $code == 0 ]] && ! grep -q '^SMOKE OK' "$log"; then
    note "  $name: exit 0 but no SMOKE OK line in $(basename "$log"): FAILED"
    code=4
  fi
  record "$name" "$code"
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
SETUP_PROBLEM=""
if [[ "$OS" == "Darwin" ]]; then
  # resolution and refresh of every display ("UI Looks like: ... @ 120.00Hz")
  system_profiler SPDisplaysDataType >"$OUT/env/displays.txt" 2>&1
  note "displays: $(grep -E 'Resolution|UI Looks like|Refresh|Hz' "$OUT/env/displays.txt" | tr -s ' ' | tr '\n' ';')"
  ONLINE="$(grep -c 'Online: Yes' "$OUT/env/displays.txt")"
  LOWPOWER="$(pmset -g 2>/dev/null | awk '$1 == "lowpowermode" { print $2 }')"
  if pmset -g batt 2>/dev/null | grep -q "AC Power"; then AC=yes; else AC=no; fi
  note "displays online: $ONLINE; lowpowermode: ${LOWPOWER:-unknown}; AC power: $AC; expected refresh: ${EXPECT_HZ:-not set}"
  [[ "$AC" == yes ]] || SETUP_PROBLEM="not on AC power"
  case "${LOWPOWER:-}" in
    0) ;;
    "") SETUP_PROBLEM="${SETUP_PROBLEM:+$SETUP_PROBLEM; }Low Power Mode state unknown (pmset -g has no lowpowermode)" ;;
    *) SETUP_PROBLEM="${SETUP_PROBLEM:+$SETUP_PROBLEM; }Low Power Mode is on ($LOWPOWER)" ;;
  esac
else
  note "displays: (self-test) Xvfb; expected refresh: ${EXPECT_HZ:-not set}"
fi
git log -1 --format='commit %H%n%an %ad%n%s' >"$OUT/env/git.txt"

# --- gate: make check, then copy its build/ artifacts at once ------------
step_gate() {
  local b="$OUT/gate/build" code
  [[ ! -e "$b" ]] || die "$b already exists"
  mkdir -p "$b"
  echo "== gate: make check (about 6 minutes; keep the window focused)"
  # this execution's own build directory: nothing stale can be read (N1)
  make check LOVE="$LOVE" BUILD="$b" 2>&1 | tee "$OUT/gate/make-check.log"
  code=${PIPESTATUS[0]}
  echo "make check exit=$code" | tee -a "$OUT/gate/make-check.log"
  record "gate (make check)" "$code"
  # one line per smoke log of THIS execution (gate/build/smoke*.log only)
  local f runs logs ok bad
  : >"$OUT/gate/smoke-lines.txt"
  logs=0
  ok=0
  for f in "$b"/smoke*.log; do
    [[ -e "$f" ]] || continue
    logs=$((logs + 1))
    if [[ "$(grep -c '^SMOKE OK' "$f")" == 1 ]]; then ok=$((ok + 1)); fi
    {
      printf '%s: ' "$(basename "$f")"
      grep -E '^SMOKE (OK|FAIL)' "$f" | sed 's/ out=.*//' | grep . || echo "NO SMOKE LINE"
    } >>"$OUT/gate/smoke-lines.txt"
  done
  bad="$(grep -c 'SMOKE FAIL' "$OUT/gate/smoke-lines.txt")"
  runs="$(sed -n 's/^smoke: OK runs=\([0-9][0-9]*\) .*/\1/p' "$OUT/gate/make-check.log" | tail -1)"
  note "gate: smoke runs reported by tools/smoke.sh: ${runs:-none}; logs of this execution: $logs; with one SMOKE OK: $ok; SMOKE FAIL: $bad"
  if [[ -z "$runs" || "$logs" != "$runs" || "$ok" != "$runs" || "$bad" != 0 ]]; then
    record "gate smoke count (this execution only)" 5
  else
    record "gate smoke count (this execution only)" 0
  fi
  note "gate: injected keys: $(grep -h -o 'overlay=[a-z]* keys_ignored=[0-9]*' "$b"/smoke-injected-keys.log 2>/dev/null || echo 'NOT RUN')"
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
    smoke_app "captures: t406 $preset 960x540" 120 "$d/showcase-t406-$preset.log" \
      --smoke=406 --script=showcase --window=960x540 \
      --debug-hud=off --preset=$preset --smoke-out="$d/showcase-t406-$preset.png" \
      --smoke-window-out="$d/showcase-t406-$preset-window.png"
  done
  smoke_app "captures: t406 balanced 1280x720" 120 "$d/showcase-t406-1440p.log" \
    --smoke=406 --script=showcase --window=1280x720 \
    --debug-hud=off --smoke-out="$d/showcase-t406-1440p.png" \
    --smoke-window-out="$d/showcase-t406-1440p-window.png"
  smoke_app "captures: t406 post off" 120 "$d/showcase-t406-off.log" \
    --smoke=406 --script=showcase --window=960x540 \
    --debug-hud=off --post=off --smoke-out="$d/showcase-t406-off.png"
  # one line per run: the per-run logs, not smoke.sh's console copy
  grep -h -E '^SMOKE (OK|FAIL)' "$d"/showcase-*.log | sed 's/ out=.*//' >"$d/smoke-lines.txt"
  note "captures: $(grep -c 'SMOKE OK' "$d/smoke-lines.txt") SMOKE OK, $(grep -c 'SMOKE FAIL' "$d/smoke-lines.txt") SMOKE FAIL; DPI and physical size in captures/smoke-lines.txt (native DPI evidence)"
}

# perf NAME TIMEOUT ARGS...: one perf run; its PERF line goes to the summary
perf_run() {
  local name="$1" secs="$2"
  shift 2
  local d="$OUT/perf" code rep meas
  if [[ -n "$SETUP_PROBLEM" ]]; then
    note "  $name: SETUP INVALID ($SETUP_PROBLEM): NOT RUN"
    record "perf $name" 3
    return
  fi
  ps -Ao pid,%cpu,%mem,comm -r 2>/dev/null | head -15 >"$OUT/env/processes-before-$name.txt"
  app "$secs" "$d/$name.log" "$@" --perf-out="$d/$name.txt"
  code=$?
  note "  $name: $(grep -E '^PERF ' "$d/$name.log" | head -1)"
  note "  $name: $(grep -E '^(refresh_hz|refresh_measured_hz|window|display|overlay|keys_ignored|interval_ms|missed_vsync_proxy|present_ms|controlled_gc_ms|long_intervals|timing_budgets):' "$d/$name.txt" 2>/dev/null | tr '\n' ';')"
  note "  $name: longest: $(grep -E '^long_interval_01:' "$d/$name.txt" 2>/dev/null | sed 's/^long_interval_01: //')"
  if ! grep -q '^PERF ' "$d/$name.log" || [[ ! -s "$d/$name.txt" ]]; then
    note "  $name: no PERF line or no report from this run (exit $code): FAILED"
    [[ $code == 0 ]] && code=4
  elif [[ -n "$EXPECT_HZ" ]]; then
    # the reported rate always; the measured rate only with vsync on (an
    # uncapped run measures no refresh rate)
    rep="$(sed -n 's/^refresh_hz: \([0-9][0-9]*\) (reported.*/\1/p' "$d/$name.txt")"
    meas="$(sed -n 's/^refresh_measured_hz: \([0-9][0-9]*\)\..*/\1/p' "$d/$name.txt")"
    if [[ "$rep" != "$EXPECT_HZ" ]]; then
      note "  $name: SETUP INVALID: reported ${rep:-none} Hz (expected $EXPECT_HZ)"
      code=3
    elif grep -q '^vsync: on' "$d/$name.txt"; then
      if [[ -z "$meas" ]] || [[ $((meas * 100)) -lt $((EXPECT_HZ * 95)) || $((meas * 100)) -gt $((EXPECT_HZ * 105)) ]]; then
        note "  $name: SETUP INVALID: measured ${meas:-none} Hz (expected $EXPECT_HZ within 5 %)"
        code=3
      fi
    fi
  fi
  record "perf $name" "$code"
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
# isolation proof (N1): no file older than this execution's start stamp
STALE="$(find "$OUT" -type f ! -newer "$STAMP_FILE" ! -path "$STAMP_FILE" | sed "s|^$OUT/||")"
if [[ -n "$STALE" ]]; then
  printf '%s\n' "$STALE" >"$OUT/STALE-FILES.txt"
  note "isolation: FAILED: $(printf '%s\n' "$STALE" | wc -l | tr -d ' ') file(s) not newer than the start stamp (STALE-FILES.txt)"
  FAILED=$((FAILED + 1))
else
  note "isolation: OK (every file written by this execution, after env/run-start.stamp)"
fi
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
