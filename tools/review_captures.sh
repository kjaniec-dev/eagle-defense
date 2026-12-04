#!/usr/bin/env bash
# In-game review captures with verified provenance (make review-captures).
#
# Runs the real app once per arena (g1_arena, g2_terrain) at a 1920x1080
# window for 120 ticks through tools/smoke.sh (Xvfb screen 1920x1080x24,
# scripted input, expected outcome and hash checked), then writes
# separately named files into OUT_DIR:
#   ingame-<arena>-canvas-640x360-sandbox.png    the internal game canvas
#   ingame-<arena>-window-1920x1080-sandbox.png  the presented window
#   ingame-captures.txt                          provenance metadata
# and verifies, failing closed (no metadata file unless everything passes):
#   * PNG IHDR dimensions equal the dimensions in each name (here and in
#     tools/review_verify, which also checks the decoded size);
#   * the smoke log line is SMOKE OK for the arena, logical=1920x1080,
#     screenshot=1920x1080, canvas=640x360, integer mode, os=Linux, llvmpipe;
#   * the window capture is an exact nearest-neighbour integer upscale of
#     the canvas at the app's reported scale and offset (tools/review_verify
#     decodes both files independently of the app's in-memory check).
#
# The result is SANDBOX evidence (Linux, Xvfb, software GL llvmpipe), never
# native evidence, so the tool refuses to run on other platforms.
#
# Usage: tools/review_captures.sh [OUT_DIR]   (default build/review-captures)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/lib/portable.sh
. "$ROOT/tools/lib/portable.sh"
OUT="${1:-$ROOT/build/review-captures}"
SIZE=1920x1080
CANVAS=640x360
TICKS=120
ARENAS="g1_arena g2_terrain"
LABEL="SANDBOX evidence (Linux, Xvfb, software GL llvmpipe); not native"
LOVE="${LOVE:-love}"

fail() {
  echo "review-captures: $*" >&2
  exit 1
}

[[ "$(uname -s)" == "Linux" ]] || fail "produces SANDBOX evidence (Linux, Xvfb) only; refusing on $(uname -s)"
[[ -z "${SMOKE_NO_XVFB:-}" ]] || fail "SMOKE_NO_XVFB is set; the captures must come from Xvfb"
command -v "$LOVE" >/dev/null 2>&1 || fail "'$LOVE' not found; install LÖVE 11.5"
command -v sha256sum >/dev/null 2>&1 || fail "sha256sum not found"

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
RAW="$OUT/smoke"
META="$OUT/ingame-captures.txt"
rm -rf "$RAW"
rm -f "$META" "$META.tmp" "$OUT"/ingame-*-sandbox.png

# One real-app run per arena at the review size (expected outcome, hash,
# canvas 640x360 and logical size are checked by smoke.sh itself).
SMOKE_ARENAS="$ARENAS" "$ROOT/tools/smoke.sh" "$TICKS" "$RAW/smoke.png" "$SIZE" \
  || fail "smoke run failed (see $RAW/*.log)"

commit="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]]; then
  commit="$commit (working tree dirty)"
fi

{
  echo "# Eagle Defense in-game review captures"
  echo "label: $LABEL"
  echo "generated_by: tools/review_captures.sh (make review-captures)"
  echo "commit: $commit"
  echo "run: real app, --smoke=$TICKS --window=$SIZE, xvfb-run -s \"-screen 0 1920x1080x24\""
  echo "verified: names = PNG IHDR = decoded size; SMOKE OK line; window = exact" \
    "nearest-neighbour integer upscale of the canvas (tools/review_verify)"
} >"$META.tmp"

for arena in $ARENAS; do
  if [[ "$arena" == "g1_arena" ]]; then src="$RAW/smoke"; else src="$RAW/smoke-$arena"; fi
  canvas="$OUT/ingame-$arena-canvas-$CANVAS-sandbox.png"
  window="$OUT/ingame-$arena-window-$SIZE-sandbox.png"
  cp "$src.png" "$canvas"
  cp "$src-window.png" "$window"
  cmp -s "$src.png" "$canvas" || fail "copy of $src.png differs"
  cmp -s "$src-window.png" "$window" || fail "copy of $src-window.png differs"

  [[ "$(png_dims "$canvas" || echo unreadable)" == "$CANVAS" ]] || fail "$canvas: IHDR is not $CANVAS"
  [[ "$(png_dims "$window" || echo unreadable)" == "$SIZE" ]] || fail "$window: IHDR is not $SIZE"

  verify_out="$("$LOVE" "$ROOT/tools/review_verify" --arena "$arena" --canvas "$canvas" \
    --window "$window" --log "$src.log" --smoke-out "$src.png" 2>&1)" || {
    echo "$verify_out" >&2
    fail "verification failed for $arena"
  }
  review="$(printf '%s\n' "$verify_out" | grep '^REVIEW OK ' | sed "s#$ROOT#<repo>#g")" \
    || fail "no REVIEW OK line for $arena"
  # the SMOKE line names this machine's absolute output path; the metadata
  # is meant to be committed, so the checkout root is written as <repo>
  smoke_line="$(grep -E '^SMOKE OK ' "$src.log" | sed "s#$ROOT#<repo>#g")"
  renderer="$(printf '%s\n' "$smoke_line" | sed -E 's/.* renderer=(.*) os=[^ ]+$/\1/')"
  scale="$(printf '%s\n' "$review" | sed -E 's/.* scale=([0-9]+) .*/\1/')"
  offset="$(printf '%s\n' "$review" | sed -E 's/.* offset=([0-9]+,[0-9]+) .*/\1/')"
  echo "review-captures[$arena]: $review"

  {
    echo
    echo "[$(basename "$canvas")]"
    echo "kind: canvas (internal game canvas, Canvas:newImageData at tick $TICKS)"
    echo "dims: $(png_dims "$canvas")"
    echo "sha256: $(sha256sum "$canvas" | cut -d' ' -f1)"
    echo "scale: 1 (internal resolution)"
    echo "offset: 0,0"
    echo "smoke: $smoke_line"
    echo "renderer: $renderer"
    echo "label: $LABEL"
    echo
    echo "[$(basename "$window")]"
    echo "kind: window (presented backbuffer, love.graphics.captureScreenshot at tick $TICKS)"
    echo "dims: $(png_dims "$window")"
    echo "sha256: $(sha256sum "$window" | cut -d' ' -f1)"
    echo "scale: $scale (integer nearest-neighbour of $(basename "$canvas"))"
    echo "offset: $offset"
    echo "upscale_check: $review"
    echo "smoke: $smoke_line"
    echo "renderer: $renderer"
    echo "label: $LABEL"
  } >>"$META.tmp"
done

mv "$META.tmp" "$META"
echo "review-captures: OK ($ARENAS at $SIZE) -> $OUT ($LABEL)"
