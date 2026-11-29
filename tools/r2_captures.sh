#!/usr/bin/env bash
# G3 R2 in-game scene captures (SANDBOX evidence: Linux, Xvfb, llvmpipe).
#
# Runs the real app once per scene at a 1920x1080 window (debug strip off,
# production HUD only, shader-off pipeline) and stores per scene
#   ingame-<scene>-canvas-640x360-sandbox.png    the internal game canvas
#   ingame-<scene>-window-1920x1080-sandbox.png  the presented window
# plus r2-captures.txt (dims, sha256, scale, offset, SMOKE line, renderer,
# command). Every pair is verified like make review-captures (T2): SMOKE OK,
# PNG IHDR = name, and tools/review_verify decodes both files and checks
# the window is an exact integer upscale of the canvas. Fails closed.
#
# Scenes come from the smoke scripts, from goldens replayed through
# --render-check (the render check also runs on those frames), and from the
# review-only `explosion` input script (src/app/args.lua; no golden).
# Usage: tools/r2_captures.sh [OUT_DIR]   (default build/r2-captures)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/lib/portable.sh
. "$ROOT/tools/lib/portable.sh"
OUT="${1:-$ROOT/build/r2-captures}"
SIZE=1920x1080
LOVE="${LOVE:-love}"
LABEL="SANDBOX evidence (Linux, Xvfb, software GL llvmpipe); not native"
[[ "$(uname -s)" == "Linux" ]] || { echo "r2-captures: sandbox tool (Linux/Xvfb) only" >&2; exit 1; }
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
R=tests/fixtures/replays

# scene | arena | ticks | extra arguments
SCENES=(
  "g1_arena_t120|g1_arena|120|--arena=g1_arena"
  "g2_terrain_t120|g2_terrain|120|--arena=g2_terrain"
  "g2_terrain_t120_hud_preview|g2_terrain|120|--arena=g2_terrain --hud-preview"
  "g2_terrain_demolition_t1500|g2_terrain|1500|--render-check=$R/brick_demolition.lua"
  "g2_terrain_demolition_t3000|g2_terrain|3000|--render-check=$R/brick_demolition.lua"
  "g2_terrain_steel_t627|g2_terrain|627|--render-check=$R/steel_and_power.lua"
  "g2_terrain_forest_t774|g2_terrain|774|--render-check=$R/terrain_tour.lua"
  "g1_arena_cancel_t490|g1_arena|490|--render-check=$R/cancellation_duel.lua"
  "g1_arena_shots_t487|g1_arena|487|--script=explosion"
  "g1_arena_explosion_t495|g1_arena|495|--script=explosion"
  "g1_arena_explosion_t500|g1_arena|500|--script=explosion"
  "g1_arena_explosion_t508|g1_arena|508|--script=explosion"
  "g1_arena_explosion_t500_reduced_flash|g1_arena|500|--script=explosion --flash=reduced"
  "g1_arena_explosion_t500_flash_off|g1_arena|500|--script=explosion --flash=off"
  "g1_arena_explosion_t503_peak|g1_arena|503|--script=explosion"
  "g1_arena_explosion_t515_smoke|g1_arena|515|--script=explosion"
)

rm -rf "$OUT"
mkdir -p "$OUT/raw" "$OUT/stage"
META="$OUT/r2-captures.txt"
{
  echo "# G3 R2 in-game captures ($LABEL)"
  echo "commit: $(git -C "$ROOT" rev-parse HEAD)"
  if [[ -n "$(git -C "$ROOT" status --porcelain)" ]]; then echo "tree: DIRTY"; else echo "tree: clean"; fi
} >"$META.tmp"

for entry in "${SCENES[@]}"; do
  IFS='|' read -r scene arena ticks extra <<<"$entry"
  raw="$OUT/raw/$scene"
  # shellcheck disable=SC2086
  xvfb-run -a -s "-screen 0 1920x1080x24" "$LOVE" "$ROOT" "--smoke=$ticks" "--window=$SIZE" \
    --debug-hud=off $extra "--smoke-out=$raw.png" "--smoke-window-out=$raw-window.png" \
    >"$raw.log" 2>&1 || true
  grep -q '^SMOKE OK ' "$raw.log" || { tail -5 "$raw.log" >&2; echo "r2-captures[$scene]: no SMOKE OK" >&2; exit 1; }
  grep -q " arena=$arena " "$raw.log" || { echo "r2-captures[$scene]: wrong arena" >&2; exit 1; }
  # verify under the T2 names, then store under the scene names
  sc="$OUT/stage/ingame-$arena-canvas-640x360-sandbox.png"
  sw="$OUT/stage/ingame-$arena-window-$SIZE-sandbox.png"
  cp "$raw.png" "$sc"
  cp "$raw-window.png" "$sw"
  verify="$("$LOVE" "$ROOT/tools/review_verify" --arena "$arena" --canvas "$sc" --window "$sw" \
    --log "$raw.log" --smoke-out "$raw.png" 2>&1)" || { echo "$verify" >&2; exit 1; }
  review="$(printf '%s\n' "$verify" | grep '^REVIEW OK ' | sed "s#$ROOT#<repo>#g")"
  canvas="$OUT/ingame-$scene-canvas-640x360-sandbox.png"
  window="$OUT/ingame-$scene-window-$SIZE-sandbox.png"
  mv "$sc" "$canvas"
  mv "$sw" "$window"
  [[ "$(png_dims "$canvas")" == "640x360" && "$(png_dims "$window")" == "$SIZE" ]] \
    || { echo "r2-captures[$scene]: IHDR mismatch" >&2; exit 1; }
  smoke="$(grep -E '^SMOKE OK ' "$raw.log" | sed "s#$ROOT#<repo>#g")"
  rc="$(grep -E '^RENDER-CHECK ' "$raw.log" | sed "s#$ROOT#<repo>#g" || true)"
  {
    echo
    echo "[$scene]"
    echo "command: love . --smoke=$ticks --window=$SIZE --debug-hud=off $extra"
    echo "canvas: $(basename "$canvas") $(png_dims "$canvas") sha256 $(sha256sum "$canvas" | cut -d' ' -f1)"
    echo "window: $(basename "$window") $(png_dims "$window") sha256 $(sha256sum "$window" | cut -d' ' -f1)"
    echo "upscale_check: $review"
    echo "smoke: $smoke"
    if [[ -n "$rc" ]]; then echo "render_check: $rc"; fi
    echo "label: $LABEL"
  } >>"$META.tmp"
  echo "r2-captures[$scene]: OK"
done
rm -rf "$OUT/stage"
mv "$META.tmp" "$META"
echo "r2-captures: OK (${#SCENES[@]} scenes) -> $OUT ($LABEL)"
