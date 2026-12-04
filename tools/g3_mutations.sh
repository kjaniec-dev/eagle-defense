#!/usr/bin/env bash
# G3 mutation check (G3_PLAN §13.8; R2 fix pass §18.13; R3 §18.14; R3 review P2-1; native N1/N2). Each mutation is applied alone to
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
  'particle-over-canopy|src/render/fx.lua|  return cls == "visible" and "above" or "below"
end|  return cls ~= "nothing" and "above" or "below"
end|busted tests/render/fx_spec.lua'
  'debris-cap-removed|src/render/fx.lua|        if n < M.DEBRIS_CAP then
          n = n + 1|        if true then
          n = n + 1|busted tests/render/fx_spec.lua'
  'debris-cap-raised|src/render/fx.lua|M.DEBRIS_CAP = 12|M.DEBRIS_CAP = 1000|busted tests/render/fx_spec.lua'
  'explosion-cap-removed|src/render/fx.lua|math.min(24, math.max(0, left))|24|busted tests/render/fx_spec.lua'
  'reduced-flash-ignored|src/render/fx.lua|  reduced = {
    flash = { false, false },|  reduced = {
    flash = {},|busted tests/render/fx_spec.lua tests/render/flash_spec.lua'
  'flash-mode-ignored-at-draw|src/render/fx.lua|  local map = (M.FLASH_MAP[st.flash] or M.FLASH_MAP.full)[p.sprite]|  local map = M.FLASH_MAP.full[p.sprite]|busted tests/render/flash_spec.lua'
  'flash-off-keeps-muzzle|src/render/fx.lua|    muzzle = { false, false },|    muzzle = { 2 },|busted tests/render/flash_spec.lua'
  'flash-off-keeps-hit-flash|src/render/fx.lua|  if st.flash == "off" or not M.flashing(st, id) then|  if not M.flashing(st, id) then|busted tests/render/flash_spec.lua'
  'f10-two-modes-only|src/app/states/arena.lua|      return modes[i % #modes + 1]|      return modes[i % 2 + 1]|busted tests/render/flash_spec.lua'
  'hidden-source-particles-shown|src/render/fx.lua|  if p.concealed then
    return cls == "hidden" and "below" or "none"|  if false then
    return cls == "hidden" and "below" or "none"|busted tests/render/concealment_spec.lua'
  'hidden-source-not-tracked|src/render/fx.lua|      p.concealed = st.emitter_hidden|      p.concealed = false|busted tests/render/concealment_spec.lua'
  'hidden-bullet-and-shadow-unclipped|src/render/arena_view.lua|  if conceal.classify(d.w.cells, x, y, w, h) ~= "hidden" then
    return nil|  if true then
    return nil|busted tests/render/concealment_spec.lua'
  'hidden-spawn-marker-shown|src/render/fx.lua|      st.blocked[t.id] = cls == "hidden" and "none" or (cls == "visible" and "above" or "below")|      st.blocked[t.id] = "above"|busted tests/render/concealment_spec.lua'
  'bullets-over-pass-removed|src/render/layout.lua|  "effects",
  "bullets_over",|  "effects",|busted tests/render/occlusion_spec.lua'
  'bullets-over-skips-partial|src/render/arena_view.lua|              and (not inside or conceal.classify(cells, c * C, r * C, C, C) == "visible")|              and false|busted tests/render/occlusion_spec.lua'
  'fireball-over-40px|src/render/fx.lua|M.BLAST_PX = 40|M.BLAST_PX = 48|busted tests/render/explosion_spec.lua'
  'debris-ignores-the-shell|src/render/fx.lua|        math.floor(math.cos(ang) * sp + 0.5) + pushx * 10,
        math.floor(math.sin(ang) * sp + 0.5) + pushy * 10,|        math.floor(math.cos(ang) * sp + 0.5),
        math.floor(math.sin(ang) * sp + 0.5),|busted tests/render/explosion_spec.lua'
  'smoke-checkerboard-fade|tools/lib/artgen/fx.lua|          if d <= 1 and not dissolved(x + v * 16, y + f * 2, fr.gone, spec.seed + 7, d) then|          if d <= 1 and bayer(x, y) >= math.floor(fr.gone * 16) then|busted tests/render/explosion_spec.lua'
  'hue-exception-unapproved|art/src/hue_exceptions.lua|  status = "APPROVED (owner, 2026-11-29, G3_PLAN 18.13)",|  status = "PENDING OWNER APPROVAL",|love tools/build_sprites --check'
  'hue-exception-widened|art/src/hue_exceptions.lua|      sprites = { "water", "shore" },|      sprites = { "water", "shore", "ice" },|busted tests/tools/art_pipeline_spec.lua'
  'hud-secondary-label-low-contrast|src/ui/hud.lua|M.LABEL = "metal5"|M.LABEL = "metal4"|busted tests/ui/hud_spec.lua'
  'hud-label-brighter-than-values|src/ui/hud.lua|    label = "gold3", -- secondary labels in the faction tint (R2-05)|    label = "gold4", -- secondary labels in the faction tint (R2-05)|busted tests/ui/hud_spec.lua'
  'g1-environment-as-brick|src/ui/hud.lua|  { label = "BLOCK YARD", terrain = { "block" } },|  { label = "CLASSIC BRICK", terrain = { "block" } },|busted tests/ui/hud_spec.lua'
  'water-tile-repeat|src/render/terrain_plan.lua|        op(list, "water", "classic", 1, x, y, 6, 6, x, y)|        op(list, "water", "classic", 1, x % 96, y % 96, 6, 6, x, y)|busted tests/tools/terrain_art_spec.lua'
  'foam-lockstep|src/render/terrain_plan.lua|  local off = c + r + M.hash(c, r, 15, 3)|  local off = 0|busted tests/tools/terrain_art_spec.lua'
  'steel-busy-rivets|tools/lib/artgen/terrain.lua|  { { 2, 2 }, { 8, 8 } }, -- tread: one diagonal|  { { 2, 2 }, { 8, 2 }, { 2, 8 }, { 8, 8 } }, -- tread: one diagonal|busted tests/tools/terrain_art_spec.lua'
  'sub-pixel-projectile|src/render/arena_view.lua|    return "bullet_v", 1, bx - 1, by - 2|    return "bullet_v", 1, bx - 0.5, by - 2|busted tests/app/presentation_purity_spec.lua'
  'off-palette-hud-colour|src/ui/hud.lua|local function rect(lg, color, x, y, w, h)
  palette.set(lg, color)|local function rect(lg, color, x, y, w, h)
  lg.setColor(0.5, 0.5, 0.5, 1)|busted tests/ui/hud_spec.lua'
  'preview-widgets-in-live-play|src/ui/hud.lua|    if st.hud_preview then
      draw_preview|    if true then
      draw_preview|busted tests/ui/hud_spec.lua'
  'post-blit-not-replace|src/render/post.lua|    lg.setBlendMode("replace", "premultiplied")
    lg.setColor(1, 1, 1, 1)
    local sh = post.shaders.composite|    lg.setBlendMode("alpha", "premultiplied")
    lg.setColor(1, 1, 1, 1)
    local sh = post.shaders.composite|busted tests/app/presentation_purity_spec.lua tests/render/post_spec.lua'
  'wall-clock-animation|src/render/terrain_plan.lua|  local wf = math.floor(tick / M.WATER_TICKS) % 8 + 1|  local wf = math.floor(os.clock() / M.WATER_TICKS) % 8 + 1|luajit tools/check_render_purity.lua'
  'frozen-hero-sprite-edited|art/src/units/target.lua|  name = "target",|  name = "target",
  outline = "ink",|love tools/build_sprites --check'
  'terrain-reserved-hue|art/src/terrain.lua|        { name = "ground", color = "asph1" },|        { name = "ground", color = "gold3" },|love tools/build_sprites --check'
  # G3 R3: lighting, bloom, composite, concealment of lights, accessibility, package
  'light-for-hidden-source|src/render/lights.lua|  if cls == "hidden" then
    ls.stats.hidden = ls.stats.hidden + 1
    return
  end|  if false then
    return
  end|busted tests/render/lights_spec.lua'
  'partial-source-blooms|src/render/lights.lua|  if q.bloom and cls == "visible" and spec[3] > 0 and spec[4] > 0 then|  if q.bloom and cls ~= "hidden" and spec[3] > 0 and spec[4] > 0 then|busted tests/render/lights_spec.lua'
  'concealed-particle-emits|src/render/lights.lua|      if p.on and LIT[p.sprite] and not p.concealed then|      if p.on and LIT[p.sprite] then|busted tests/render/lights_spec.lua'
  'flash-off-keeps-light-impulses|src/render/lights.lua|  if transient and q.flash == "off" then
    return
  end|  if false then
    return
  end|busted tests/render/lights_spec.lua'
  'reduced-flash-light-not-clamped|src/render/lights.lua|  if transient and flash == "reduced" then
    s = 1
  end|  if false then
    s = 1
  end|busted tests/render/lights_spec.lua'
  'projectile-glow-takes-preset-bias|config/lighting.lua|      fixed_steps = true,|      fixed_steps = false,|busted tests/render/lights_spec.lua'
  'bloom-cap-not-halved|src/render/post.lua|      cap = cap / 2 -- C5: reduced (and off) halve the bloom cap|      cap = cap -- mutated: not halved|busted tests/render/post_spec.lua'
  'bloom-not-scissored|src/render/post.lua|    lg.setScissor(fx0, fy0, fs, fs)
    lg.draw(post.emissive, 0, 0, 0, 4, 4)|    lg.draw(post.emissive, 0, 0, 0, 4, 4)|busted tests/render/post_spec.lua'
  'light-multiplied-twice|src/render/post.lua|    lg.draw(f.world, 0, 0)
    lg.setShader()
    push(executed, "composite")|    lg.draw(f.world, 0, 0)
    lg.setShader()
    lg.setBlendMode("multiply", "premultiplied")
    lg.draw(post.light, 0, 0, 0, 2, 2)
    push(executed, "composite")|busted tests/render/post_spec.lua tests/app/presentation_purity_spec.lua'
  'forest-not-zeroed-in-shade|src/render/post.lua|      lg.draw(f.forest, fx0, fy0)|      local _ = f.forest|busted tests/render/post_spec.lua'
  'light-canvas-display-dpi|src/render/post.lua|  local c = lg.newCanvas(w, h, { dpiscale = 1, format = opts and opts.format or "rgba8" })|  local c = lg.newCanvas(w, h, { format = opts and opts.format or "rgba8" })|luajit tools/check_dpi.lua'
  'ambient-over-the-hud|src/render/post.lua|    lg.rectangle("fill", lx, ly, lw, lw)|    lg.rectangle("fill", 0, 0, M.LIGHT_W, M.LIGHT_H)|tools/shader_check.sh build/g3-mutations/sc quick'
  'fallback-not-reported|src/render/post.lua|  if s.lights and not lit then
    push(fallbacks, "composite")
  end|  if false then
    push(fallbacks, "composite")
  end|tools/shader_check.sh build/g3-mutations/sc fallback'
  'composite-light-doubled|src/render/shaders/composite.glsl|  float level = clamp(3.0 + light_offset - shade_steps, 0.0, 7.0);|  float level = clamp(3.0 + 2.0 * light_offset - shade_steps, 0.0, 7.0);|tools/shader_check.sh build/g3-mutations/sc quick'
  'composite-identity-row-wrong|src/render/shaders/composite.glsl|Texel(u_lut, vec2(u, 3.5 / 8.0))|Texel(u_lut, vec2(u, 4.5 / 8.0))|tools/shader_check.sh build/g3-mutations/sc quick'
  'outline-brightens|art/src/light_ramps.lua|no_brighten = true, ||busted tests/tools/lightlut_spec.lua'
  'lut-neutral-row-shifted|tools/lib/lightlut.lua|M.NEUTRAL = 3|M.NEUTRAL = 2|busted tests/tools/lightlut_spec.lua'
  # G3 R3 review P2-1: perf measurement (bounded storage, budget, verdicts)
  'perf-retains-samples|src/app/perf.lua|  M.hist_add(cap.interval, interval)|  M.hist_add(cap.interval, interval)
  cap.samples = cap.samples or {}
  cap.samples[#cap.samples + 1] = interval|busted tests/app/perf_spec.lua'
  'perf-heap-budget-relaxed|src/app/perf.lua|    heap_kib <= M.HEAP_GROWTH_MAX_KIB,|    heap_kib <= 4 * M.HEAP_GROWTH_MAX_KIB,|busted tests/app/perf_spec.lua'
  'perf-percentile-lower-edge|src/app/perf.lua|      return math.min(i / h.scale, h.max)|      return math.min((i - 1) / h.scale, h.max)|busted tests/app/perf_spec.lua'
  'perf-sandbox-timing-judged|src/app/perf.lua|  if not info.native then
    verdict = "NOT-JUDGED"|  if false then
    verdict = "NOT-JUDGED"|busted tests/app/perf_spec.lua'
  'perf-timing-fail-reported-ok|src/app/perf.lua|  elseif t == "FAIL" then
    word, code = "FAIL", 2|  elseif t == "FAIL" then
    word, code = "OK", 0|busted tests/app/perf_spec.lua'
  'perf-unknown-refresh-passes|src/app/perf.lua|  elseif #notes > 0 then
    verdict = "INCOMPLETE"|  elseif false then
    verdict = "INCOMPLETE"|busted tests/app/perf_spec.lua'
  'recorder-never-packs|src/app/session_recorder.lua|    if r.runs_n >= 2 * M.CHUNK then|    if false then|busted tests/app/session_recorder_spec.lua'
  'recorder-varint-broken|src/app/session_recorder.lua|    parts[#parts + 1] = char(v % 128 + 128)|    parts[#parts + 1] = char(v % 128)|busted tests/app/session_recorder_spec.lua'
  # G3 native acceptance tooling (N1/N2): shortcuts in automated modes,
  # overlay diagnostics, controlled GC, long-interval breakdown and top-N
  'automated-mode-takes-shortcuts|src/app/app.lua|  if App.automated then|  if false then|tools/smoke.sh 120 build/g3-mutations/inj/smoke.png 1280x720'
  'smoke-overlay-not-reported|src/app/app.lua|{ "overlay", App.overlay_on and "on" or "off" }|{ "overlay_state", App.overlay_on and "on" or "off" }|tools/smoke.sh 120 build/g3-mutations/inj/smoke.png 1280x720'
  'perf-gc-frame-sampled|src/app/perf.lua|    cap.target_seconds = cap.seconds
    return false
  end|    cap.target_seconds = cap.seconds
  end|busted tests/app/perf_diagnostics_spec.lua'
  'perf-warmup-not-discarded|src/app/perf.lua|    reset(cap)
    if seen == M.WARMUP_HALF then|    if seen == M.WARMUP_HALF then|busted tests/app/perf_diagnostics_spec.lua'
  'perf-overlay-not-a-problem|src/app/perf.lua|    cap.overlay_frames == 0,|    true,|busted tests/app/perf_diagnostics_spec.lua'
  'perf-long-ties-keep-later|src/app/perf.lua|  if rank > m.rank then|  if rank >= m.rank then|busted tests/app/perf_diagnostics_spec.lua'
  'perf-long-evicts-earlier-tie|src/app/perf.lua|if a.rank < b.rank or (a.rank == b.rank and a.frame > b.frame) then|if a.rank < b.rank then|busted tests/app/perf_diagnostics_spec.lua'
  'perf-present-not-in-breakdown|src/app/perf.lua|  local unaccounted = interval - instr - events - update - draw - present|  local unaccounted = interval - instr - events - update - draw|busted tests/app/perf_diagnostics_spec.lua'
  'perf-recording-not-charged|src/app/perf.lua|    instr = instr + (cap.prev_end - prev) * 1000|    instr = instr|busted tests/app/perf_diagnostics_spec.lua'
  'perf-missed-proxy-unlabelled|src/app/perf.lua|"missed_vsync_proxy",|"missed_vsync",|busted tests/app/perf_diagnostics_spec.lua'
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
