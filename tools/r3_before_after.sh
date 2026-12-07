#!/usr/bin/env bash
# G3 R3 before/after against merged G2 (G3_PLAN §12.1, clarifications C6,
# C8): "before" is a git worktree of the protected baseline 86660ad (G2
# merged, PLACEHOLDER renderer), "after" this checkout with the R3 default
# (lights and bloom on, balanced preset) and, for reference, shader-off.
# Only the shared G1 and G2 arenas are used (the showcase arena is never
# opened with the G2 app), with identical smoke inputs and identical ticks
# at a 1920x1080 window; the sim hashes of all sides must be equal
# (presentation only). The internal 640x360 canvases are composed side by
# side (build_sprites --sidebyside). SANDBOX evidence (Linux, Xvfb, llvmpipe).
# Usage: tools/r3_before_after.sh [OUT_DIR]   (default build/r3-before-after)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/r3-before-after}"
BASE=86660ad73bdb64b189373d260b91b85888f5cc64
LOVE="${LOVE:-love}"
WT="$ROOT/build/before-worktree"
[[ "$(uname -s)" == "Linux" ]] || { echo "r3-before-after: sandbox tool (Linux/Xvfb) only" >&2; exit 1; }
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
mkdir -p "$OUT/raw"
if [[ ! -d "$WT" ]]; then
  git -C "$ROOT" worktree add --detach "$WT" "$BASE" >/dev/null
fi
[[ "$(git -C "$WT" rev-parse HEAD)" == "$BASE" ]] || { echo "r3-before-after: worktree is not at $BASE" >&2; exit 1; }
META="$OUT/before-after.txt"
{
  echo "# G3 R3 before/after vs merged G2 (SANDBOX evidence: Linux, Xvfb, llvmpipe)"
  echo "before: $BASE (G2 merged, PLACEHOLDER renderer)"
  echo "after: $(git -C "$ROOT" rev-parse HEAD)$([[ -n "$(git -C "$ROOT" status --porcelain)" ]] && echo ' (dirty tree)')"
} >"$META"
for arena in g1_arena g2_terrain; do
  for ticks in 60 120; do
    for side in before after-off after-on; do
      app="$ROOT"
      extra=(--debug-hud=off)
      case "$side" in
        before) app="$WT"; extra=() ;;
        after-off) extra+=(--post=off) ;;
      esac
      name="$arena-t$ticks-$side"
      log="$OUT/raw/$name.log"
      xvfb-run -a -s "-screen 0 1920x1080x24" "$LOVE" "$app" "--smoke=$ticks" "--arena=$arena" \
        --window=1920x1080 "${extra[@]}" "--smoke-out=$OUT/raw/$name.png" >"$log" 2>&1 || true
      grep -q '^SMOKE OK ' "$log" || { echo "r3-before-after: $name failed" >&2; tail -5 "$log" >&2; exit 1; }
      echo "$name: $(grep -oE 'hash=[0-9a-f]+' "$log") $(grep -oE 'passes=[^ ]+' "$log" || echo 'passes=(G2)')" >>"$META"
    done
    hb="$(grep -oE 'hash=[0-9a-f]+' "$OUT/raw/$arena-t$ticks-before.log")"
    for side in after-off after-on; do
      ha="$(grep -oE 'hash=[0-9a-f]+' "$OUT/raw/$arena-t$ticks-$side.log")"
      [[ "$hb" == "$ha" ]] || { echo "r3-before-after: sim differs ($hb vs $ha)" >&2; exit 1; }
    done
    "$LOVE" "$ROOT/tools/build_sprites" --sidebyside "$OUT/before-after-$arena-t$ticks" \
      "$OUT/raw/$arena-t$ticks-before.png" "$OUT/raw/$arena-t$ticks-after-on.png" \
      "BEFORE G2 86660AD (PLACEHOLDER) TICK $ticks" "AFTER G3 R3 SHADER-ON BALANCED TICK $ticks" >/dev/null
    "$LOVE" "$ROOT/tools/build_sprites" --sidebyside "$OUT/after-off-vs-on-$arena-t$ticks" \
      "$OUT/raw/$arena-t$ticks-after-off.png" "$OUT/raw/$arena-t$ticks-after-on.png" \
      "G3 R3 SHADER-OFF TICK $ticks" "G3 R3 SHADER-ON BALANCED TICK $ticks" >/dev/null
  done
done
echo "r3-before-after: OK -> $OUT (sim hashes equal on every side)"
