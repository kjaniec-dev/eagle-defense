#!/usr/bin/env bash
# Real-app shader check (G3 R3; G3_PLAN §10.5, §13.6; clarifications C2,
# C3, C5). Runs `love . --shader-check=all` (compile and validate in GL and
# GLES modes, neutral identity, exact composite, HUD isolation, bloom cap,
# differential concealment, shader-on occlusion and C1 readability, toggles
# during an explosion), then each induced fallback separately
# (--fault=bad-shader:<pass>; the pass must be disabled and the frame must
# equal the shader-off reference). Normal shader-on runs fail on any
# fallback; fallbacks are only ever tested here, on purpose.
#
# On Linux the suite runs twice: desktop GL and a real GLES context
# (LOVE_GRAPHICS_USE_OPENGLES=1), both under Xvfb with Mesa llvmpipe:
# SANDBOX evidence only. On macOS it runs once in the native GL context.
# Usage: tools/shader_check.sh [LOG_DIR] [MODE]
#   MODE full (default) | quick (GL, the quick suite: mutation runs) |
#        fallback (GL, the composite fallback only: mutation runs)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/shader-check}"
MODE="${2:-full}"
OS="$(uname -s)"
LOVE="${LOVE:-love}"
if ! command -v "$LOVE" >/dev/null 2>&1 && [[ "$OS" == "Darwin" ]] \
  && [[ -x /Applications/love.app/Contents/MacOS/love ]]; then
  LOVE=/Applications/love.app/Contents/MacOS/love
fi
command -v "$LOVE" >/dev/null 2>&1 || { echo "shader-check: '$LOVE' not found" >&2; exit 1; }
TIMEOUT_SECS="${SHADER_CHECK_TIMEOUT:-900}"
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

# run NAME GLES(0|1) [extra args...]; the run must print SHADER-CHECK OK
run() {
  local name="$1" gles="$2"
  shift 2
  local log="$OUT/$name.log"
  local cmd=("$LOVE" "$ROOT" "$@")
  set +e
  if [[ "$OS" == "Linux" ]]; then
    if [[ "$gles" == "1" ]]; then
      LOVE_GRAPHICS_USE_OPENGLES=1 run_with_timeout "$TIMEOUT_SECS" \
        xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}" >"$log" 2>&1
    else
      run_with_timeout "$TIMEOUT_SECS" xvfb-run -a -s "-screen 0 1920x1080x24" "${cmd[@]}" >"$log" 2>&1
    fi
  else
    run_with_timeout "$TIMEOUT_SECS" "${cmd[@]}" >"$log" 2>&1
  fi
  local code=$?
  set -e
  local line
  line="$(grep -E '^SHADER-CHECK (OK|FAIL)' "$log" | head -1 || true)"
  echo "shader-check[$name]: ${line:0:220}"
  if [[ $code -ne 0 || "$line" != "SHADER-CHECK OK"* ]]; then
    echo "shader-check[$name]: FAILED (exit $code), log: $log" >&2
    grep -E 'PROBLEM|FAIL' "$log" | head -20 >&2 || true
    exit 1
  fi
}

case "$MODE" in
  quick)
    run quick 0 --shader-check=quick
    echo "shader-check: OK (quick) -> $OUT"
    exit 0
    ;;
  fallback)
    run fallback-composite 0 --shader-check=fallback --fault=bad-shader:composite
    echo "shader-check: OK (fallback) -> $OUT"
    exit 0
    ;;
  full) ;;
  *) echo "shader-check: unknown mode $MODE" >&2; exit 2 ;;
esac
run gl 0 --shader-check=all
if [[ "$OS" == "Linux" ]]; then
  run gles 1 --shader-check=all
  grep -q 'renderer=OpenGL ES' "$OUT/gles.log" || {
    echo "shader-check[gles]: the run did not use a GLES context" >&2
    exit 1
  }
fi
for pass in composite bloom_blur bloom_down bloom_add; do
  run "fallback-$pass" 0 --shader-check=fallback "--fault=bad-shader:$pass"
done
echo "shader-check: OK -> $OUT"
