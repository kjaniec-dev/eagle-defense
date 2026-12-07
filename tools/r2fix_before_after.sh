#!/usr/bin/env bash
# G3 R2 fix pass before/after (G3_PLAN §18.13, clarification C6): "before"
# is the reviewed R2 renderer from a git worktree of a217676 (Draft PR #5 at
# the independent R2 review), "after" this checkout. Both run the real app
# with the same arguments (arena, replay or review script, flash mode) to
# the same tick, at a 1920x1080 window under Xvfb with the debug strip off;
# the internal 640x360 canvases are composed side by side (1x and 2x), and
# the sim hashes of both sides must be equal (presentation only).
# SANDBOX evidence (Linux, Xvfb, llvmpipe).
# Usage: tools/r2fix_before_after.sh [OUT_DIR]   (default build/r2fix-before-after)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/r2fix-before-after}"
BASE=a217676341c507d050a3defbdb5504320ea9dcb1
LOVE="${LOVE:-love}"
WT="$ROOT/build/r2-before-worktree"
R=tests/fixtures/replays
[[ "$(uname -s)" == "Linux" ]] || { echo "r2fix-before-after: sandbox tool (Linux/Xvfb) only" >&2; exit 1; }
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"

# scene | tick | arguments (identical on both sides)
SCENES=(
  "g1_arena_t120|120|--arena=g1_arena"
  "g2_terrain_t120|120|--arena=g2_terrain"
  "g2_terrain_steel_t627|627|--render-check=$R/steel_and_power.lua"
  "g2_terrain_forest_t774|774|--render-check=$R/terrain_tour.lua"
  "g1_arena_cancel_t490|490|--render-check=$R/cancellation_duel.lua"
  "g1_arena_explosion_t495|495|--script=explosion"
  "g1_arena_explosion_t500|500|--script=explosion"
  "g1_arena_explosion_t503|503|--script=explosion"
  "g1_arena_explosion_t508|508|--script=explosion"
  "g1_arena_explosion_t515|515|--script=explosion"
  "g1_arena_explosion_t500_reduced_flash|500|--script=explosion --flash=reduced"
)

mkdir -p "$OUT/raw"
if [[ ! -d "$WT" ]]; then
  git -C "$ROOT" worktree add --detach "$WT" "$BASE" >/dev/null
fi
[[ "$(git -C "$WT" rev-parse HEAD)" == "$BASE" ]] || { echo "r2fix-before-after: worktree is not at $BASE" >&2; exit 1; }
META="$OUT/before-after.txt"
{
  echo "# G3 R2 fix pass before/after (SANDBOX evidence: Linux, Xvfb, llvmpipe)"
  echo "before: $BASE (R2 as reviewed)"
  echo "after: $(git -C "$ROOT" rev-parse HEAD)$([[ -n "$(git -C "$ROOT" status --porcelain)" ]] && echo ' (dirty tree)')"
} >"$META"
for entry in "${SCENES[@]}"; do
  IFS='|' read -r scene ticks extra <<<"$entry"
  for side in before after; do
    app="$ROOT"
    [[ "$side" == "before" ]] && app="$WT"
    log="$OUT/raw/$scene-$side.log"
    # shellcheck disable=SC2086
    xvfb-run -a -s "-screen 0 1920x1080x24" "$LOVE" "$app" "--smoke=$ticks" --window=1920x1080 \
      --debug-hud=off $extra "--smoke-out=$OUT/raw/$scene-$side.png" >"$log" 2>&1 || true
    grep -q '^SMOKE OK ' "$log" || { echo "r2fix-before-after: $side $scene failed" >&2; tail -5 "$log" >&2; exit 1; }
  done
  hb="$(grep -oE 'hash=[0-9a-f]+' "$OUT/raw/$scene-before.log")"
  ha="$(grep -oE 'hash=[0-9a-f]+' "$OUT/raw/$scene-after.log")"
  [[ "$hb" == "$ha" ]] || { echo "r2fix-before-after: sim differs in $scene ($hb vs $ha)" >&2; exit 1; }
  echo "$scene: love . --smoke=$ticks --window=1920x1080 --debug-hud=off $extra; both $ha" >>"$META"
  "$LOVE" "$ROOT/tools/build_sprites" --sidebyside "$OUT/before-after-r2fix-$scene" \
    "$OUT/raw/$scene-before.png" "$OUT/raw/$scene-after.png" \
    "BEFORE R2 A217676 TICK $ticks" "AFTER R2 FIX PASS TICK $ticks" >/dev/null
  echo "r2fix-before-after[$scene]: OK"
done
echo "r2fix-before-after: OK -> $OUT (sim hashes equal at every pair)"
