#!/usr/bin/env bash
# G3 R3 review material (G3_PLAN §12, §18.14): real-app captures of the lit
# slice. Every image comes from `love . --smoke=<tick>` with a scene's
# arguments (identical across variants), so all variants of a scene show
# the same simulation tick; the sim hash of every variant must be equal
# (lighting is presentation only).
#
#   <scene>-<variant>.png          the 640 x 360 internal canvas (1x)
#   <scene>-<variant>-window.png   the window (1920 x 1080 = 3x; 2560 x 1440 = 4x)
#   compare-*.png                  side-by-side sheets (build_sprites --sidebyside)
#   anim/*.apng.png, *-strip.png   explosion and muzzle-light animation previews
#   captures.txt                   the exact command of every image, hashes
#
# Variants: on (balanced, the proposed default), off (--post=off, the
# shader-off reference), lights (--bloom=off), bloom (--lights=off),
# subtle, cinematic, flash-reduced, flash-off, crt (--review-crt, window).
# Linux runs under Xvfb with software GL (llvmpipe): SANDBOX evidence only.
# Usage: tools/r3_captures.sh [OUT_DIR] [--anim-only]   (default build/r3-captures)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/build/r3-captures}"
LOVE="${LOVE:-love}"
[[ "$(uname -s)" == "Linux" ]] || { echo "r3-captures: sandbox tool (Linux/Xvfb) only" >&2; exit 1; }
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-dummy}"
mkdir -p "$OUT/raw" "$OUT/anim"
META="$OUT/captures.txt"
ANIM_ONLY=0
[[ "${2:-}" == "--anim-only" ]] && ANIM_ONLY=1
[[ $ANIM_ONLY -eq 1 ]] && META="$OUT/captures-anim.txt"
{
  echo "# G3 R3 review captures (SANDBOX evidence: Linux, Xvfb, llvmpipe)"
  echo "commit: $(git -C "$ROOT" rev-parse HEAD)$([[ -n "$(git -C "$ROOT" status --porcelain)" ]] && echo ' (dirty tree)')"
} >"$META"

# shot NAME TICK WINDOW ARGS... -> raw/NAME.png (+ -window.png), checked log
shot() {
  local name="$1" tick="$2" window="$3"
  shift 3
  local log="$OUT/raw/$name.log"
  xvfb-run -a -s "-screen 0 2560x1440x24" "$LOVE" "$ROOT" "--smoke=$tick" "--window=$window" \
    --debug-hud=off "$@" "--smoke-out=$OUT/$name.png" "--smoke-window-out=$OUT/$name-window.png" \
    >"$log" 2>&1 || true
  grep -q '^SMOKE OK ' "$log" || { echo "r3-captures: $name failed" >&2; tail -5 "$log" >&2; exit 1; }
  local hash passes
  hash="$(grep -oE 'hash=[0-9a-f]+' "$log" | head -1)"
  passes="$(grep -oE 'passes=[^ ]+' "$log" | head -1)"
  echo "$name: love . --smoke=$tick --window=$window --debug-hud=off $*; $hash $passes" >>"$META"
  echo "$hash" >"$OUT/raw/$name.hash"
}

side() { # side OUTBASE LEFT RIGHT LLABEL RLABEL
  "$LOVE" "$ROOT/tools/build_sprites" --sidebyside "$OUT/$1" "$OUT/$2.png" "$OUT/$3.png" "$4" "$5" >/dev/null
}

same_hash() { # same_hash SCENE VARIANT...
  local scene="$1" ref
  shift
  ref="$(cat "$OUT/raw/$scene-on.hash")"
  for v in "$@"; do
    [[ "$(cat "$OUT/raw/$scene-$v.hash")" == "$ref" ]] || {
      echo "r3-captures: sim hash differs in $scene-$v" >&2
      exit 1
    }
  done
}

# scene | tick | arguments
SCENES=(
  "showcase_combat_t310|310|--script=showcase"
  "showcase_explosion_t406|406|--script=showcase"
  "showcase_explosion_t412|412|--script=showcase"
  "showcase_golden_t700|700|--render-check=tests/fixtures/replays/g3_showcase.lua"
  "g1_explosion_t497|497|--script=explosion"
  "g2_terrain_t62|62|--arena=g2_terrain"
)
for entry in "${SCENES[@]}"; do
  [[ $ANIM_ONLY -eq 1 ]] && break
  IFS='|' read -r scene tick extra <<<"$entry"
  # shellcheck disable=SC2086
  {
    shot "$scene-on" "$tick" 1920x1080 $extra
    shot "$scene-off" "$tick" 1920x1080 $extra --post=off
    shot "$scene-lights" "$tick" 1920x1080 $extra --bloom=off
    shot "$scene-bloom" "$tick" 1920x1080 $extra --lights=off
    shot "$scene-subtle" "$tick" 1920x1080 $extra --preset=subtle
    shot "$scene-cinematic" "$tick" 1920x1080 $extra --preset=cinematic
    shot "$scene-flash-reduced" "$tick" 1920x1080 $extra --flash=reduced
    shot "$scene-flash-off" "$tick" 1920x1080 $extra --flash=off
  }
  same_hash "$scene" off lights bloom subtle cinematic flash-reduced flash-off
  T="TICK $tick"
  side "compare-$scene-off-vs-on" "$scene-off" "$scene-on" "SHADER OFF $T" "SHADER ON BALANCED $T"
  side "compare-$scene-lights-vs-bloom" "$scene-lights" "$scene-bloom" "LIGHTING ONLY $T" "BLOOM ONLY $T"
  side "compare-$scene-subtle-vs-balanced" "$scene-subtle" "$scene-on" "SUBTLE $T" "BALANCED $T"
  side "compare-$scene-balanced-vs-cinematic" "$scene-on" "$scene-cinematic" "BALANCED $T" "CINEMATIC $T"
  side "compare-$scene-flash-full-vs-reduced" "$scene-on" "$scene-flash-reduced" "FLASH FULL $T" "FLASH REDUCED $T"
  side "compare-$scene-flash-full-vs-off" "$scene-on" "$scene-flash-off" "FLASH FULL $T" "FLASH OFF $T"
  echo "r3-captures[$scene]: OK"
done

# 1440p (4x) window captures and the CRT comparison (window, evidence only)
[[ $ANIM_ONLY -eq 1 ]] || {
shot "showcase_explosion_t406-on-1440p" 406 2560x1440 --script=showcase
shot "showcase_combat_t310-on-1440p" 310 2560x1440 --script=showcase
shot "showcase_combat_t310-crt" 310 1920x1080 --script=showcase --crt=on --review-crt
grep -q 'crt=on' "$OUT/raw/showcase_combat_t310-crt.log" || { echo "r3-captures: CRT did not run" >&2; exit 1; }
"$LOVE" "$ROOT/tools/build_sprites" --sidebyside "$OUT/compare-crt-off-vs-on-window" \
  "$OUT/showcase_combat_t310-on-window.png" "$OUT/showcase_combat_t310-crt-window.png" \
  "CRT OFF (DEFAULT) 1080P WINDOW" "CRT ON 1080P WINDOW" >/dev/null || true
}

# Animation previews: per tick canvases cropped around the event, 3x.
anim() { # anim NAME FROM TO RECT ARGS...
  local name="$1" from="$2" to="$3" rect="$4"
  shift 4
  local dir="$OUT/anim/$name"
  rm -rf "$dir"
  mkdir -p "$dir"
  xvfb-run -a -s "-screen 0 1920x1080x24" "$LOVE" "$ROOT" "--smoke=$to" --window=1280x720 \
    --debug-hud=off "$@" "--capture=$from-$to" "--capture-dir=$dir" "--capture-rect=$rect" \
    --capture-zoom=3 "--smoke-out=$dir/last.png" >"$dir.log" 2>&1 || true
  grep -q '^SMOKE OK ' "$dir.log" || { echo "r3-captures: anim $name failed" >&2; tail -5 "$dir.log" >&2; exit 1; }
  "$LOVE" "$ROOT/tools/r3_anim" "$dir" "$OUT/anim/$name" >>"$dir.log" 2>&1
  [[ -s "$OUT/anim/$name.apng.png" ]] || { echo "r3-captures: anim $name: no APNG" >&2; exit 1; }
  echo "anim $name: ticks $from-$to rect $rect x3: love . --smoke=$to $* --capture=$from-$to" >>"$META"
}
anim explosion-balanced 400 446 212,92,96,96 --script=showcase
anim explosion-shader-off 400 446 212,92,96,96 --script=showcase --post=off
anim explosion-flash-reduced 400 446 212,92,96,96 --script=showcase --flash=reduced
anim muzzle-light-p1 298 312 236,92,72,72 --script=showcase
anim muzzle-light-turret 418 430 404,128,96,72 --script=showcase
anim g1-explosion-balanced 490 530 300,10,120,90 --script=explosion
echo "r3-captures: OK -> $OUT"
