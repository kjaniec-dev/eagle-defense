#!/usr/bin/env bash
# G3 R2 before/after at matching ticks (G3_PLAN §12.1, clarification C6):
# "before" is the G2 renderer from a git worktree of the protected baseline
# 86660ad, "after" this checkout; both run the real app with the same smoke
# InputFrame script, arena and tick (only the shared G1 and G2 arenas), at a
# 1920x1080 window under Xvfb. The internal 640x360 canvases are composed
# side by side (1x and 2x). SANDBOX evidence (Linux, Xvfb, llvmpipe).
# Usage: tools/r2_before_after.sh [OUT_DIR]   (default build/r2-before-after)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/r2-before-after}"
BASE=86660ad73bdb64b189373d260b91b85888f5cc64
LOVE="${LOVE:-love}"
WT="$ROOT/build/before-worktree"
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
mkdir -p "$OUT/raw"
if [[ ! -d "$WT" ]]; then
  git -C "$ROOT" worktree add --detach "$WT" "$BASE" >/dev/null
fi
[[ "$(git -C "$WT" rev-parse HEAD)" == "$BASE" ]] || { echo "before-after: worktree is not at $BASE" >&2; exit 1; }
META="$OUT/before-after.txt"
{
  echo "# G3 R2 before/after (SANDBOX evidence: Linux, Xvfb, llvmpipe)"
  echo "before: $BASE (G2 merged, PLACEHOLDER renderer)"
  echo "after: $(git -C "$ROOT" rev-parse HEAD)$([[ -n "$(git -C "$ROOT" status --porcelain)" ]] && echo ' (dirty tree)')"
} >"$META"
for arena in g1_arena g2_terrain; do
  for ticks in 60 120; do
    for side in before after; do
      app="$ROOT"
      extra=(--debug-hud=off)
      if [[ "$side" == "before" ]]; then
        app="$WT"
        extra=()
      fi
      log="$OUT/raw/$arena-t$ticks-$side.log"
      xvfb-run -a -s "-screen 0 1920x1080x24" "$LOVE" "$app" "--smoke=$ticks" "--arena=$arena" \
        --window=1920x1080 "${extra[@]}" "--smoke-out=$OUT/raw/$arena-t$ticks-$side.png" >"$log" 2>&1 || true
      grep -q '^SMOKE OK ' "$log" || { echo "before-after: $side $arena $ticks failed" >&2; tail -5 "$log" >&2; exit 1; }
      echo "$side $arena t$ticks: $(grep -oE 'hash=[0-9a-f]+' "$log")" >>"$META"
    done
    hb="$(grep -oE 'hash=[0-9a-f]+' "$OUT/raw/$arena-t$ticks-before.log")"
    ha="$(grep -oE 'hash=[0-9a-f]+' "$OUT/raw/$arena-t$ticks-after.log")"
    [[ "$hb" == "$ha" ]] || { echo "before-after: sim differs ($hb vs $ha)" >&2; exit 1; }
    "$LOVE" "$ROOT/tools/build_sprites" --sidebyside "$OUT/before-after-$arena-t$ticks" \
      "$OUT/raw/$arena-t$ticks-before.png" "$OUT/raw/$arena-t$ticks-after.png" \
      "BEFORE G2 86660AD (PLACEHOLDER) TICK $ticks" "AFTER G3 R2 SHADER-OFF TICK $ticks" >/dev/null
  done
done
echo "before-after: OK -> $OUT (sim hashes equal at every pair)"
