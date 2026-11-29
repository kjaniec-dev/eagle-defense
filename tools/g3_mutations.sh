#!/usr/bin/env bash
# G3 R2 mutation check (G3_PLAN §13.8). Each mutation is applied alone to
# the committed tree (exactly one textual replacement), the named check is
# run and must FAIL, and the file is restored from git. Requires a clean
# tree. Writes one line per mutation; exit 0 only if every one is DETECTED.
# Usage: tools/g3_mutations.sh [LOG_DIR]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGS="${1:-$ROOT/build/g3-mutations}"
cd "$ROOT"
[[ -z "$(git status --porcelain -- src tools tests art config)" ]] \
  || { echo "g3-mutations: the tree must be clean (it is restored from git)" >&2; exit 1; }
mkdir -p "$LOGS"
PLATFORM="$(tools/platform.sh)"
export LUA_PATH="./?.lua;./?/init.lua;.rocks/$PLATFORM/share/lua/5.1/?.lua;.rocks/$PLATFORM/share/lua/5.1/?/init.lua;;"
export LUA_CPATH=".rocks/$PLATFORM/lib/lua/5.1/?.so;;"
BUSTED=(".rocks/$PLATFORM/bin/busted" --lua=luajit)

replace_once() {
  OLD="$2" NEW="$3" perl -e '
    local $/; my $f = $ARGV[0];
    open(my $in, "<", $f) or die "cannot read $f\n"; my $s = <$in>; close $in;
    my $n = () = $s =~ /\Q$ENV{OLD}\E/g;
    die "mutation target found $n times in $f (expected exactly 1)\n" unless $n == 1;
    $s =~ s/\Q$ENV{OLD}\E/$ENV{NEW}/;
    open(my $out, ">", $f) or die "cannot write $f\n"; print $out $s; close $out;' "$1"
}

# name | file | old | new | check (a command; must fail under the mutation)
MUTATIONS=(
  'destroyed-cell-drawn-as-brick|src/render/terrain_plan.lua|  if code == C.brick then
    return "brick"|  if code == C.brick or code == C.empty then
    return "brick"|busted tests/tools/terrain_class_spec.lua'
  'chip-mask-ignored|src/render/terrain_plan.lua|      if now ~= nil and at(orig, nc, nr) == C.brick then|      if false then|busted tests/render/terrain_plan_spec.lua'
  'dirty-neighbourhood-dropped|src/render/terrain_plan.lua|    for rr = math.max(0, r0 - 1), math.min(M.N - 1, r1 + 1) do|    for rr = r0, r1 do|busted tests/render/terrain_plan_spec.lua'
  'missed-event-recovery-removed|src/render/terrain_view.lua|  if not view.no_recovery and #plan.diff(view.drawn, cells) > 0 then|  if false then|tools/render_check.sh build/g3-mutations/rc'
  'forest-under-tanks|src/render/layout.lua|  "ground",
  "decals",|  "forest",
  "ground",
  "decals",|busted tests/render/layout_spec.lua'
  'hud-before-post|src/render/layout.lua|  "post",
  "hud",|  "hud",
  "post",|busted tests/render/layout_spec.lua tests/ui/hud_spec.lua'
  'particle-over-canopy|src/render/fx.lua|== "visible" and "above" or "below"|~= "nothing" and "above" or "below"|busted tests/render/fx_spec.lua'
  'debris-cap-removed|src/render/fx.lua|        if n < M.DEBRIS_CAP then
          n = n + 1|        if true then
          n = n + 1|busted tests/render/fx_spec.lua'
  'debris-cap-raised|src/render/fx.lua|M.DEBRIS_CAP = 12|M.DEBRIS_CAP = 1000|busted tests/render/fx_spec.lua'
  'explosion-cap-removed|src/render/fx.lua|        if st.stats.spawned - before < M.EXPLOSION_CAP then|        if true then|busted tests/render/fx_spec.lua'
  'reduced-flash-ignored|src/render/fx.lua|      if st.flash ~= "reduced" then
        anim(st, "flash"|      if true then
        anim(st, "flash"|busted tests/render/fx_spec.lua'
  'sub-pixel-projectile|src/render/arena_view.lua|    return "bullet_v", 1, bx - 1, by - 2|    return "bullet_v", 1, bx - 0.5, by - 2|busted tests/app/presentation_purity_spec.lua'
  'off-palette-hud-colour|src/ui/hud.lua|local function rect(lg, color, x, y, w, h)
  palette.set(lg, color)|local function rect(lg, color, x, y, w, h)
  lg.setColor(0.5, 0.5, 0.5, 1)|busted tests/ui/hud_spec.lua'
  'preview-widgets-in-live-play|src/ui/hud.lua|    if st.hud_preview then
      draw_preview|    if true then
      draw_preview|busted tests/ui/hud_spec.lua'
  'post-blit-not-replace|src/render/post.lua|  lg.setBlendMode("replace", "premultiplied")|  lg.setBlendMode("alpha", "premultiplied")|busted tests/app/presentation_purity_spec.lua'
  'wall-clock-animation|src/render/terrain_plan.lua|  local wf = math.floor(tick / M.WATER_TICKS) % 8 + 1|  local wf = math.floor(os.clock() / M.WATER_TICKS) % 8 + 1|luajit tools/check_render_purity.lua'
  'frozen-hero-sprite-edited|art/src/units/target.lua|  name = "target",|  name = "target",
  outline = "ink",|love tools/build_sprites --check'
  'terrain-reserved-hue|art/src/terrain.lua|        { name = "ground", color = "asph1" },|        { name = "ground", color = "gold3" },|love tools/build_sprites --check'
)

overall=0
for entry in "${MUTATIONS[@]}"; do
  name="${entry%%|*}"
  rest="${entry#*|}"
  file="${rest%%|*}"
  rest="${rest#*|}"
  old="${rest%%|*}"
  rest="${rest#*|}"
  new="${rest%%|*}"
  check="${rest#*|}"
  replace_once "$file" "$old" "$new"
  set +e
  if [[ "$check" == busted* ]]; then
    # shellcheck disable=SC2086
    "${BUSTED[@]}" ${check#busted } >"$LOGS/$name.log" 2>&1
  else
    # shellcheck disable=SC2086
    $check >"$LOGS/$name.log" 2>&1
  fi
  code=$?
  set -e
  git checkout -q -- "$file"
  if [[ $code -ne 0 ]]; then
    verdict="DETECTED"
  else
    verdict="NOT DETECTED"
    overall=1
  fi
  echo "MUTATION $name ($file) -> $verdict by: $check"
done
[[ -z "$(git status --porcelain -- src tools tests art config)" ]] || { echo "g3-mutations: tree not restored" >&2; exit 1; }
if [[ $overall -ne 0 ]]; then
  echo "g3-mutations: FAILED" >&2
  exit 1
fi
echo "g3-mutations: OK (${#MUTATIONS[@]} mutations, each detected)"
