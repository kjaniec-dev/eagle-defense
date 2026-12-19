#!/usr/bin/env bash
# Headless/real-window smoke test. It runs the real LÖVE app for N fixed
# ticks with scripted input, captures the canvas and the window
# backbuffer, verifies pixel-perfect integer scaling in PHYSICAL pixels,
# and checks the expected arena outcome (positions and sim hash).
#
# Every arena runs at every window size (G2 clarification C4), each with its
# arena passed explicitly and its own script and expectation
# (tools/lib/smoke_expect.sh):
#   --arena=g1_arena    the G1 smoke, unchanged (hash 581f15d4)
#   --arena=g2_terrain  the terrain smoke (ice slide, point-blank brick)
#   --arena=g3_showcase the G3 showcase smoke (skinned dummies, HQ decor;
#                       steel impact, point-blank brick, the turret's shot)
#   stage01             G4: --stage=1 --rules=1 --players=2 (the frozen G4
#                       rules, G5_PLAN §7.2; a real stage: HQ,
#                       spawner, the first enemy and its AI; reported as
#                       arena=stage01-2p)
#   stage01r2           G5: the same script under --rules=2 (lives, shield,
#                       carriers, item stream), reported as arena=stage01-2p,
#                       pinned hash ba390cdb
#   stage01r3           G6: the same script under --rules=3 (rules 2 plus the
#                       friendly-fire stun; the app's stage default), reported
#                       as arena=stage01-2p, pinned hash 45a24c9c
#
# Usage: tools/smoke.sh [TICKS] [OUT_PNG] [WINDOW_SIZES]
#   WINDOW_SIZES: space-separated *logical* WxH list (window points).
#     Defaults: Linux  "1280x720 1920x1080 1366x768 800x600" (Xvfb, DPI 1)
#               macOS  "800x600 1024x640 1280x720" (these must fit on the
#                       display; HiDPI makes physical = logical x DPI scale)
#     Can also be set via the SMOKE_SIZES environment variable.
#   SMOKE_ARENAS (environment): default "g1_arena g2_terrain g3_showcase
#     stage01 stage01r2 stage01r3". The default suite also runs stage41r3
#     once at the first size, with post and audio on.
#   Outputs: OUT_PNG for the G1 arena at the first size, then
#     <OUT>-<size>.png; every other arena uses <OUT>-<arena>.png and
#     <OUT>-<arena>-<size>.png (each with -window.png and .log).
#   One more run, <OUT>-injected-keys.png (first arena, first size), pushes
#     presentation and debug shortcuts (F3 overlay, F4 scale mode, F11
#     fullscreen, F6 arena, F2 restart, F5 tuning editor, 1 lights, F12 audio) through
#     the real event queue at tick TICKS/2 (--inject-keys): the automated mode
#     must ignore them all (keys_ignored=8, overlay=off) and the run must
#     still meet every expectation (N1 regression).
#   Every run must report overlay=off. The last line counts the runs
#     (runs=N), so a caller can check it read exactly this execution's logs.
#
# Linux runs under Xvfb with software GL (sandbox evidence only).
# macOS opens a real window and needs a logged-in GUI session. Its
# results are native automated evidence, which still does not replace the
# owner's manual acceptance.
# Requires bash (3.2+, macOS /bin/bash works), od, awk, grep, and one of:
# timeout, gtimeout or perl (macOS ships perl).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/lib/portable.sh
. "$ROOT/tools/lib/portable.sh"
# shellcheck source=tools/lib/smoke_expect.sh
. "$ROOT/tools/lib/smoke_expect.sh"
OS="$(uname -s)"
TICKS="${1:-120}"
OUT="${2:-$ROOT/build/smoke.png}"
if [[ "$OS" == "Darwin" ]]; then
  DEFAULT_SIZES="800x600 1024x640 1280x720"
else
  DEFAULT_SIZES="1280x720 1920x1080 1366x768 800x600"
fi
SIZES="${3:-${SMOKE_SIZES:-$DEFAULT_SIZES}}"
ARENAS="${SMOKE_ARENAS:-g1_arena g2_terrain g3_showcase stage01 stage01r2 stage01r3}"
TIMEOUT_SECS="${SMOKE_TIMEOUT:-60}"
POST_OFF_SIZE="${SMOKE_POST_OFF_SIZE:-800x600}"

LOVE="${LOVE:-love}"
if ! command -v "$LOVE" >/dev/null 2>&1 && [[ "$OS" == "Darwin" ]] \
  && [[ -x /Applications/love.app/Contents/MacOS/love ]]; then
  LOVE=/Applications/love.app/Contents/MacOS/love
fi
command -v "$LOVE" >/dev/null 2>&1 || { echo "smoke: '$LOVE' not found; install LÖVE 11.5" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
export ALSOFT_DRIVERS="${ALSOFT_DRIVERS:-null}"

# Portable timeout: GNU timeout, Homebrew gtimeout, or perl's alarm (macOS).
run_with_timeout() {
  local secs="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$secs" "$@"
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout "$secs" "$@"
  elif command -v perl >/dev/null 2>&1; then
    perl -e 'alarm shift @ARGV; exec @ARGV or die "exec failed: $!"' "$secs" "$@"
  else
    echo "smoke: need timeout, gtimeout or perl" >&2
    return 127
  fi
}

# Expected 120-tick outcome of an arena's smoke script.
expect_for() {
  case "$1" in
    g1_arena) echo "$SMOKE_EXPECT_120" ;;
    g2_terrain) echo "$SMOKE_EXPECT_G2_120" ;;
    g3_showcase) echo "$SMOKE_EXPECT_G3_120" ;;
    stage01) echo "$SMOKE_EXPECT_STAGE01_120" ;;
    stage01r2) echo "$SMOKE_EXPECT_STAGE01_R2_120" ;;
    stage01r3) echo "$SMOKE_EXPECT_STAGE01_R3_120" ;;
    stage41r3) echo "$SMOKE_EXPECT_STAGE41_R3_120" ;;
    *) echo "smoke: unknown arena '$1'" >&2; return 1 ;;
  esac
}

# The app arguments and the reported arena label of a smoke target.
target_args() {
  case "$1" in
    stage01) echo "--stage=1 --rules=1 --players=2" ;;
    stage01r2) echo "--stage=1 --rules=2 --players=2" ;;
    stage01r3) echo "--stage=1 --rules=3 --players=2" ;;
    stage41r3) echo "--stage=41 --rules=3 --players=2" ;;
    *) echo "--arena=$1" ;;
  esac
}
target_label() {
  case "$1" in
    stage01 | stage01r2 | stage01r3) echo "stage01-2p" ;;
    stage41r3) echo "stage41-2p" ;;
    *) echo "$1" ;;
  esac
}

smoke_one() {
  local arena="$1" size="$2" out="$3"
  local window_out="${out%.png}-window.png"
  local log="${out%.png}.log"
  local expect
  expect="$(expect_for "$arena")" || exit 1
  local post="${4:-on}"
  local inject="${5:-}"
  local audio_mode="${6:-on}"
  local cue_log="${7:-}"
  local label targs
  label="$(target_label "$arena")"
  targs="$(target_args "$arena")"
  # shellcheck disable=SC2206 # target_args is one or two plain words
  local run=("$LOVE" "$ROOT" "--smoke=$TICKS" $targs "--window=$size" "--smoke-out=$out"
    "--smoke-window-out=$window_out" "--post=$post" "--audio=$audio_mode")
  if [[ -n "$cue_log" ]]; then
    rm -f "$cue_log"
    run+=("--audio-log=$cue_log")
  fi
  if [[ -n "$inject" ]]; then
    run+=("--inject-keys=$inject@$INJECT_TICK")
  fi
  RUNS=$((RUNS + 1))
  local code
  rm -f "$out" "$window_out" "$log"
  set +e
  if [[ "$OS" == "Linux" && -z "${SMOKE_NO_XVFB:-}" ]]; then
    command -v xvfb-run >/dev/null 2>&1 || { echo "smoke: xvfb-run not found" >&2; exit 1; }
    run_with_timeout "$TIMEOUT_SECS" xvfb-run -a -s "-screen 0 1920x1080x24" "${run[@]}" >"$log" 2>&1
  else
    run_with_timeout "$TIMEOUT_SECS" "${run[@]}" >"$log" 2>&1
  fi
  code=$?
  set -e

  grep -E '^SMOKE (OK|FAIL)' "$log" || true
  if [[ $code -ne 0 ]]; then
    echo "smoke[$arena $size]: FAILED (exit $code), log: $log" >&2
    grep -v -E '^(ALSA|\[ALSOFT\]|\[[WE]\]\[)' "$log" | tail -20 >&2
    exit 1
  fi
  grep -q '^SMOKE OK' "$log" || { echo "smoke[$arena $size]: no SMOKE OK line" >&2; exit 1; }
  grep -q " arena=$label " "$log" || { echo "smoke[$arena $size]: the app did not run arena $label" >&2; exit 1; }
  # N1: the debug overlay is never in an automated capture; injected keys
  # were all received and ignored
  grep -q " overlay=off " "$log" || { echo "smoke[$arena $size]: debug overlay not reported off" >&2; exit 1; }
  if [[ -n "$inject" ]]; then
    local nkeys
    nkeys="$(printf '%s' "$inject" | awk -F, '{ print NF }')"
    grep -q " keys_ignored=$nkeys " "$log" || {
      echo "smoke[$arena $size]: injected keys ($inject) not all ignored (expected keys_ignored=$nkeys)" >&2
      exit 1
    }
  fi
  # Post stack (R3, C5): post on must have executed the composite and every
  # bloom pass (no fallback); post off is the plain blit, the reference.
  if [[ "$post" == "on" ]]; then
    grep -q " passes=bloom_blur+bloom_blur+bloom_down+composite+bloom_add " "$log" || {
      echo "smoke[$arena $size]: post on did not execute every pass" >&2
      exit 1
    }
  else
    grep -q " passes=blit " "$log" || { echo "smoke[$arena $size]: post off did not blit" >&2; exit 1; }
  fi
  # The requested size is logical; the window must actually have it, so a
  # display that is too small fails loudly instead of testing another size.
  grep -q " logical=$size " "$log" || {
    echo "smoke[$arena $size]: window logical size not applied (display too small? set SMOKE_SIZES)" >&2
    exit 1
  }

  # The expected outcome of the 120-tick script (positions and sim hash) is
  # pinned in tools/lib/smoke_expect.sh and checked against the pure
  # simulation by tests/app/arena_spec.lua. Here the real app must agree.
  if [[ "$TICKS" == "120" ]]; then
    grep -q " $expect " "$log" || {
      echo "smoke[$arena $size]: arena outcome differs (expected $expect)" >&2
      exit 1
    }
  fi

  # The canvas PNG IHDR must be 640x360. png_dims (tools/lib/portable.sh)
  # validates the PNG header and works with GNU and BSD/macOS od.
  local dims
  dims="$(png_dims "$out")" || dims="unreadable"
  [[ "$dims" == "640x360" ]] || { echo "smoke[$arena $size]: unexpected canvas size '$dims' (expected 640x360): $out" >&2; exit 1; }
  [[ -s "$window_out" ]] || { echo "smoke[$arena $size]: missing window capture" >&2; exit 1; }
}

RUNS=0
# keys are injected halfway through the run (tick 60 of the usual 120)
INJECT_TICK=$((TICKS / 2 > 0 ? TICKS / 2 : 1))
for arena in $ARENAS; do
  if [[ "$arena" == "g1_arena" ]]; then base="${OUT%.png}"; else base="${OUT%.png}-$arena"; fi
  first=1
  for size in $SIZES; do
    if [[ $first -eq 1 ]]; then
      smoke_one "$arena" "$size" "$base.png"
      first=0
    else
      smoke_one "$arena" "$size" "$base-$size.png"
    fi
  done
  # post off (the shader-off reference) at one size per arena (C6)
  smoke_one "$arena" "$POST_OFF_SIZE" "$base-postoff-$POST_OFF_SIZE.png" off
done
# N1 regression: shortcuts injected through the real event queue
read -r first_arena _ <<<"$ARENAS"
read -r first_size _ <<<"$SIZES"
smoke_one "$first_arena" "$first_size" "${OUT%.png}-injected-keys.png" on "f3,f4,f11,f6,f2,f5,1,f12"
if [[ -z "${SMOKE_ARENAS:-}" ]]; then
  smoke_one stage41r3 "$first_size" "${OUT%.png}-stage41r3.png"
fi
# Compare the real playback and disabled paths under identical input.
if [[ "$TICKS" == "120" ]]; then
  audio_base="${OUT%.png}-audio"
  smoke_one stage01r3 "$first_size" "$audio_base-on.png" on "" on "$audio_base-on.lua"
  smoke_one stage01r3 "$first_size" "$audio_base-off.png" on "" off "$audio_base-off.lua"
  ! grep -q '^AUDIO OFF:' "$audio_base-on.log" || { cat "$audio_base-on.log"; exit 1; }
  grep -q 'cue = "shot_player"' "$audio_base-on.lua"
  cmp "$audio_base-on.lua" "$audio_base-off.lua"
  cmp "$audio_base-on.png" "$audio_base-off.png"
  echo "smoke: audio on/off cue actions and canvas match at the rules-3 pin"
fi
echo "smoke: OK runs=$RUNS (multi-size targets: $ARENAS; sizes: $SIZES post on, $POST_OFF_SIZE post off; injected keys) on $OS -> $(dirname "$OUT")"

# Use a disposable save identity and data directory for the product-shell
# scenario. Historical scripted gameplay runs above retain their pins.
run_product_smoke() (
  set -e
  base="${OUT%.png}-product"
  scratch="$(mktemp -d)"
  trap 'rm -rf "$scratch"' EXIT
  export XDG_DATA_HOME="$scratch"
  EAGLE_SMOKE_ID="$(basename "$scratch" | tr -cd '[:alnum:]')"
  export EAGLE_SMOKE_ID
  run=("$LOVE" "$ROOT" --product-smoke "--window=$first_size" "--smoke-out=$base")
  if [[ "$OS" == "Linux" && -z "${SMOKE_NO_XVFB:-}" ]]; then
    run_with_timeout "$TIMEOUT_SECS" xvfb-run -a -s "-screen 0 1920x1080x24" "${run[@]}" >"$base.log" 2>&1 || {
      cat "$base.log"
      exit 1
    }
  else
    run_with_timeout "$TIMEOUT_SECS" "${run[@]}" >"$base.log" 2>&1 || {
      cat "$base.log"
      exit 1
    }
  fi
  grep '^PRODUCT SMOKE OK ' "$base.log"
  for screen in title mode setup settings pause result scores; do
    [[ "$(png_dims "$base-$screen.png")" == "640x360" ]]
    [[ -s "$base-$screen-window.png" ]]
  done
)
run_product_smoke
