#!/bin/bash
# G4 native acceptance runner (docs/acceptance/G4-macos.md; G4_PLAN §15.9).
# One session on the owner's Mac, in Terminal, from the repo root, with the
# reviewed HEAD:
#
#   /bin/bash tools/g4_native_acceptance.sh <REVIEWED_HEAD_SHA> [STEP ...]
#
# STEP: all (default) | gate | soak. `all` runs the gate (make check, 15-25
# minutes) and the soak on the stage02-2p workload at the display's own
# refresh rate (a setup preflight of about 20 s, then 10 minutes:
# `--soak=600 --stage=2 --players=2 --vsync=on`). The manual playtest of
# stages 01 and 02 in 1P and 2P is separate (G4-macos.md §4).
#
# Derived from tools/g3_native_acceptance.sh (which stays as it was for
# G3) with the same evidence rules: every artifact goes to a NEW folder
#   native-evidence/g4-native-<sha12>-<YYYYmmdd-HHMMSS>/
# with SUMMARY.txt, SHA256SUMS and a .tar.gz; the gate uses its own build
# directory; every smoke log must be one SMOKE OK of this execution; every
# file must be newer than the start stamp. The soak needs AC power and Low
# Power Mode off (else SETUP INVALID). A short setup preflight with the
# soak's own arguments checks the physical pixels, post and vsync before
# the measured soak starts (native findings N1), so a wrong setup costs
# seconds, not ten minutes.
#
# Refresh-rate independence (owner decision 2026-12-09, G4_PLAN §19): the
# soak runs at whatever refresh rate the window's display has (60, 120 Hz
# ProMotion, 144, 240, ...), with every display connected; no refresh rate
# is required and none is rejected. The preflight and the soak report the
# rate the display reports, the rate the frames were presented at and the
# pacing class (fixed refresh, variable or unmatched refresh, frame limit,
# uncapped; src/app/perf.lua), and the perf report judges the frame pacing
# against that rate. G4_ACCEPT_EXPECT_HZ=N (optional, unset by default)
# still turns a different rate into SETUP INVALID, for a targeted check
# only.
#
# The soak must run at the required physical resolution 2560x1440 with
# post-processing on (lights and bloom) and the Balanced preset, vsync on
# (G4 review): the runner reads the perf report's physical `window:` and
# `post:` lines and marks any other setup SETUP INVALID (exit 3), so a
# lower-resolution run never counts as the 1440p acceptance. The window is
# given in logical points: G4_ACCEPT_WINDOW (default 1280x720 on macOS,
# which a Retina display at 2x scale makes 2560x1440 physical; on a 1x
# display use G4_ACCEPT_WINDOW=2560x1440). The self-test uses 2560x1440 on
# an Xvfb screen of that size.
#
# The soak's PERF line carries the structural verdict, which includes the
# C6 workload coverage (terminal ticks <= 1 %, the 6-enemy cap reached,
# kills, armor hits, terrain destruction, spawns): an invalid workload is a
# structural failure. A timing budget failure is reported as FAIL (PERF
# FAIL ... timing=FAIL, exit 2) and stops for a bounded owner decision.
#
# Portable to macOS /bin/bash 3.2 and BSD userland. Off macOS it refuses to
# run unless G4_ACCEPT_SANDBOX_TEST=1 (tooling self-test only: the folder is
# then build/native-acceptance-selftest/... and every file says SANDBOX).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
OS="$(uname -s)"

die() {
  echo "native-acceptance: $*" >&2
  exit 1
}

[[ $# -ge 1 ]] || die "usage: /bin/bash tools/g4_native_acceptance.sh <REVIEWED_HEAD_SHA> [all|gate|soak ...]"
EXPECTED="$1"
shift
STEPS="${*:-all}"
[[ "$STEPS" == "all" ]] && STEPS="gate soak"
for s in $STEPS; do
  case "$s" in
    gate | soak) ;;
    *) die "unknown step '$s' (all, gate, soak)" ;;
  esac
done

SELFTEST=0
if [[ "$OS" != "Darwin" ]]; then
  [[ "${G4_ACCEPT_SANDBOX_TEST:-0}" == "1" ]] || die "this is the native macOS runner (uname: $OS)"
  SELFTEST=1
fi

# --- preflight: exact reviewed HEAD, clean worktree, LÖVE 11.5 -------------
HEAD_SHA="$(git rev-parse HEAD)" || die "not a git checkout"
case "$HEAD_SHA" in
  "$EXPECTED"*) ;;
  *) die "HEAD is $HEAD_SHA, not the reviewed $EXPECTED (git fetch origin && git checkout g4/enemies-hq && git pull --ff-only)" ;;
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
  OUT="$ROOT/build/native-acceptance-selftest/g4-SANDBOX-$SHA12-$STAMP"
else
  OUT="$ROOT/native-evidence/g4-native-$SHA12-$STAMP"
fi
[[ ! -e "$OUT" ]] || die "$OUT already exists"
mkdir -p "$OUT/env" || die "cannot create $OUT"
# every file of this execution must be newer than this stamp (see the seal)
STAMP_FILE="$OUT/env/run-start.stamp"
date '+%Y-%m-%d %H:%M:%S %z' >"$STAMP_FILE"
sleep 1
SUMMARY="$OUT/SUMMARY.txt"
FAILED=0
# the soak's required setup (physical pixels; see the header)
REQUIRED_PX=2560x1440
REQUIRED_POST="lights=on,bloom=on,preset=balanced,"
if [[ $SELFTEST == 1 ]]; then
  SOAK_WINDOW="${G4_ACCEPT_WINDOW:-2560x1440}"
else
  SOAK_WINDOW="${G4_ACCEPT_WINDOW:-1280x720}"
fi
case "$SOAK_WINDOW" in
  [1-9][0-9][0-9]x[1-9][0-9][0-9] | [1-9][0-9][0-9][0-9]x[1-9][0-9][0-9] | [1-9][0-9][0-9][0-9]x[1-9][0-9][0-9][0-9]) ;;
  *) die "G4_ACCEPT_WINDOW must be WxH in points, got '$SOAK_WINDOW'" ;;
esac
# an optional required refresh rate (targeted checks only): unset by
# default on every platform, the soak runs at the display's own rate
# (owner decision 2026-12-09; G4_PLAN §19)
EXPECT_HZ="${G4_ACCEPT_EXPECT_HZ:-}"
case "$EXPECT_HZ" in
  "" | [1-9] | [1-9][0-9] | [1-9][0-9][0-9]) ;;
  *) die "G4_ACCEPT_EXPECT_HZ must be a refresh rate in Hz, got '$EXPECT_HZ'" ;;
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
    echo "NATIVE macOS run of the G4 acceptance runner"
  fi
  echo "reviewed HEAD: $HEAD_SHA (expected $EXPECTED; worktree clean)"
  echo "started: $(date '+%Y-%m-%d %H:%M:%S %z')"
  echo "love: $LOVE ($LOVE_VERSION)"
  echo "steps: $STEPS"
  echo "soak setup required: physical $REQUIRED_PX, post $REQUIRED_POST vsync on; --window=$SOAK_WINDOW (points)"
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
  note "displays online: $ONLINE; lowpowermode: ${LOWPOWER:-unknown}; AC power: $AC; expected refresh: ${EXPECT_HZ:-any, the window display rate}"
  [[ "$AC" == yes ]] || SETUP_PROBLEM="not on AC power"
  case "${LOWPOWER:-}" in
    0) ;;
    "") SETUP_PROBLEM="${SETUP_PROBLEM:+$SETUP_PROBLEM; }Low Power Mode state unknown (pmset -g has no lowpowermode)" ;;
    *) SETUP_PROBLEM="${SETUP_PROBLEM:+$SETUP_PROBLEM; }Low Power Mode is on ($LOWPOWER)" ;;
  esac
else
  note "displays: (self-test) Xvfb; expected refresh: ${EXPECT_HZ:-any, the window display rate}"
fi
git log -1 --format='commit %H%n%an %ad%n%s' >"$OUT/env/git.txt"

# --- gate: make check, then copy its build/ artifacts at once ------------
step_gate() {
  local b="$OUT/gate/build" code
  [[ ! -e "$b" ]] || die "$b already exists"
  mkdir -p "$b"
  echo "== gate: make check (15-25 minutes; keep the window focused)"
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

# setup_check NAME REPORT: the required acceptance setup as the perf report
# REPORT measured it, never assumed (G4 review; native findings N1): the
# physical pixels, the post effects with the Balanced preset, and vsync;
# with G4_ACCEPT_EXPECT_HZ set, also the refresh rate the display mode
# reports and the rate the frames were presented at (within 5 %). The
# refresh rate, the measured rate and the pacing class are always noted.
# Returns 1 (and notes SETUP INVALID) when any requirement differs.
setup_check() {
  local name="$1" rep_file="$2" bad=0 rep meas win post vs
  if [[ -n "$EXPECT_HZ" ]]; then
    # the reported rate always; the measured rate only with vsync on (an
    # uncapped run measures no refresh rate)
    rep="$(sed -n 's/^refresh_hz: \([0-9][0-9]*\) (reported.*/\1/p' "$rep_file")"
    meas="$(sed -n 's/^refresh_measured_hz: \([0-9][0-9]*\)\..*/\1/p' "$rep_file")"
    if [[ "$rep" != "$EXPECT_HZ" ]]; then
      note "  $name: SETUP INVALID: reported ${rep:-none} Hz (expected $EXPECT_HZ)"
      bad=1
    elif grep -q '^vsync: on' "$rep_file"; then
      if [[ -z "$meas" ]] || [[ $((meas * 100)) -lt $((EXPECT_HZ * 95)) || $((meas * 100)) -gt $((EXPECT_HZ * 105)) ]]; then
        note "  $name: SETUP INVALID: measured ${meas:-none} Hz (expected $EXPECT_HZ within 5 %)"
        bad=1
      fi
    fi
  fi
  win="$(sed -n 's/^window: \([0-9][0-9]*x[0-9][0-9]*\)@.*/\1/p' "$rep_file" | head -1)"
  post="$(sed -n 's/^post: //p' "$rep_file" | head -1)"
  vs="$(sed -n 's/^vsync: //p' "$rep_file" | head -1)"
  note "  $name: setup: physical ${win:-none} (required $REQUIRED_PX); post ${post:-none}; vsync ${vs:-none}; $(grep -E '^(refresh_hz|refresh_measured_hz|fps_limit|pacing|display):' "$rep_file" | tr '\n' ';')"
  case "$post" in
    "$REQUIRED_POST"*) post=ok ;;
  esac
  if [[ "$win" != "$REQUIRED_PX" || "$post" != ok || "$vs" != on ]]; then
    note "  $name: SETUP INVALID: not the required physical $REQUIRED_PX with post on, Balanced and vsync on; this run does NOT count as the 1440p acceptance"
    bad=1
  fi
  return $bad
}

# perf NAME TIMEOUT ARGS...: one perf run; its PERF line goes to the summary
perf_run() {
  local name="$1" secs="$2"
  shift 2
  local d="$OUT/perf" code
  if [[ -n "$SETUP_PROBLEM" ]]; then
    note "  $name: SETUP INVALID ($SETUP_PROBLEM): NOT RUN"
    record "perf $name" 3
    return
  fi
  ps -Ao pid,%cpu,%mem,comm -r 2>/dev/null | head -15 >"$OUT/env/processes-before-$name.txt"
  app "$secs" "$d/$name.log" "$@" --perf-out="$d/$name.txt"
  code=$?
  note "  $name: $(grep -E '^PERF ' "$d/$name.log" | head -1)"
  note "  $name: $(grep -E '^(sample_started|refresh_hz|refresh_measured_hz|fps_limit|pacing|window|display|overlay|keys_ignored|interval_ms|missed_vsync_proxy|update_ms|present_ms|controlled_gc_ms|long_intervals|timing_budgets):' "$d/$name.txt" 2>/dev/null | tr '\n' ';')"
  note "  $name: longest: $(grep -E '^long_interval_01:' "$d/$name.txt" 2>/dev/null | sed 's/^long_interval_01: //')"
  note "  $name: $(grep -E '^(workload|draw_submit_ms|draw_calls|canvas_switches|texture_mib|lua_heap_growth_kib|sim_ticks|active_ticks|terminal_ticks|restarts|occupancy|combat|structural|problems):' "$d/$name.txt" 2>/dev/null | tr '\n' ';')"
  if ! grep -q '^PERF ' "$d/$name.log" || [[ ! -s "$d/$name.txt" ]]; then
    note "  $name: no PERF line or no report from this run (exit $code): FAILED"
    [[ $code == 0 ]] && code=4
  fi
  if [[ -s "$d/$name.txt" ]]; then
    setup_check "$name" "$d/$name.txt" || code=3
  fi
  record "perf $name" "$code"
}

# --- soak: the stage02-2p workload, 10 minutes, vsync on, 1440p ---------
# Setup preflight (native findings N1): the physical pixels, post effects,
# vsync and the refresh rate are known only to the LÖVE window itself (the
# window opens on the main display, whatever the other displays run at), so
# a short soak with the soak's own arguments measures them first, in about
# PREFLIGHT_SECONDS + 15 s. A setup the long soak would report as SETUP
# INVALID stops here and the measured soak is not run; the soak's own
# report is still checked the same way afterwards.
step_soak() {
  local s="${G4_ACCEPT_SOAK_SECONDS:-600}" p="${G4_ACCEPT_PREFLIGHT_SECONDS:-5}" pf code
  mkdir -p "$OUT/perf"
  set -- --stage=2 --players=2 --window="$SOAK_WINDOW" --vsync=on --post=on --preset=balanced
  pf="preflight-stage02-2p-${p}s"
  if [[ -z "$SETUP_PROBLEM" ]]; then
    echo "== setup preflight ($p s soak with the soak's arguments)"
    app $((p + 120)) "$OUT/perf/$pf.log" --soak="$p" "$@" --perf-out="$OUT/perf/$pf.txt"
    code=$?
    if [[ ! -s "$OUT/perf/$pf.txt" ]]; then
      note "  $pf: no report (exit $code): the setup cannot be confirmed"
      SETUP_PROBLEM="setup preflight produced no report"
    elif ! setup_check "$pf" "$OUT/perf/$pf.txt"; then
      SETUP_PROBLEM="setup preflight failed, fix the setup above and run again"
    fi
    if [[ -n "$SETUP_PROBLEM" ]]; then
      record "setup preflight" 3
    else
      record "setup preflight" 0
    fi
  fi
  echo "== soak stage02-2p ($s s; do not touch the machine)"
  perf_run "soak-stage02-2p-${s}s" $((s + 300)) --soak="$s" "$@"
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
  note "RESULT: native evidence collected; acceptance still needs the manual playtest (G4-macos.md §4) and the owner's approval"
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
