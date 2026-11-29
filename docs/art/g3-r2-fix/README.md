# G3 art round R2: fix pass (review material)

**Status:** ready for final art approval (G3_PLAN §18.13). This is the one R2 fix pass the owner authorised on 2026-11-29 after the independent review of `a217676`. R3 (GLSL lighting, bloom, CRT, Fable 5.2) is **not** started. The original R2 review material in `docs/art/g3-r2/` is kept unchanged as the record.

All images here are **sandbox evidence**. Sheets and previews are composed on the CPU from the built atlases. The in-game captures come from the real app under Xvfb with llvmpipe. Nothing was checked on a real display. Everything is **shader-off**.

## Owner decisions applied (G3_PLAN §18.13, ART_DIRECTION §2)

| Decision | How it is applied |
|---|---|
| Reserved-hue exceptions for brick1/brick2 and water1–3: **approved** | `art/src/hue_exceptions.lua` status `APPROVED`. `tools/lib/artrules.lua` holds the approved record (`APPROVED_HUE_EXCEPTIONS`) and rejects any declaration that is not approved or whose scope differs from it (another colour, sprite, band or entry). Stale exceptions are still errors, and every other reserved-hue use still fails. The 48-colour master palette is unchanged. |
| Peak visible fireball: **40 px maximum** | Explosion sprites (flash, fireball, shock ring) are 40 × 40. The peak fireball frames measure 37–40 px. Presentation only: no sim, tuning or hitbox change. |

## Visual corrections

| Item | Change |
|---|---|
| **R2-01 Water** | The 96 px tile is gone. The base is one 312 × 312 field texture sampled at each cell's absolute position, so it never repeats. Large depth zones come from a field-wide depth map (`terrain_plan.water_depth`), which also sets how dense the wave crests are. Crests are short stamps on a non-repeating field, clipped to water cells: they stay continuous across cells and never spill onto land. Shore foam: 3 profiles × 8 phases, with a per-cell profile and phase offset, so banks no longer lap in step and no foam pixel jumps. The layer loops exactly every 144 ticks. The animated layer is still one SpriteBatch draw. |
| **R2-02 Steel** | Dark, heavy plates with a deep seam on the bottom and right and a lit top-left rim. Each plate has one bright corner pixel and at most two rivets, with no white: 7–9 bright pixels per plate (was 56–60), mean luminance 0.06 (was 0.25). The 12 × 12 plate, its destruction granularity, the 4 variants and the scars are unchanged, and the plates are still clearly unlike the X block. |
| **R2-03 Explosion** | Two asymmetric fireball variants, built from flame lobes, swell to the 40 px peak. They burn white (first two frames only), then gold, orange and red, and cool from the rim inwards into soot with embers. A dust shock ring runs out across the ground. Smoke puffs rise from the rim as the fireball cools. Metal debris is thrown along the shell's travel, with heavier chunks flying further. Draw order puts debris under the fireball and the flash over it. The per-explosion cap (40) is unchanged and still filled exactly. |
| **R2-04 Smoke** | Fire turns into smoke inside the fireball (soot with crimson embers), and the smoke puffs start glowing from the fire before they turn grey. Smoke thins out by a clumpy blob dissolve instead of the Bayer checkerboard: at most 6 % isolated pixels per frame. In the old late smoke frames, 100 % of the pixels were isolated. It stays palette-pure and deterministic. |
| **R2-05 HUD contrast** | Secondary labels now use `metal5` and the faction label tones `gold3`/`teal3`. Every secondary label reaches at least 4.83 : 1 (WCAG) on the background actually under it; the worst was 2.62 : 1 before. Every primary value stays brighter than every secondary label, including the BLOCKED and RESPAWN status colours. |
| **R2-06 HUD semantics** | The environment label is derived from the terrain the arena was loaded with: **BLOCK YARD** for the G1 arena (X blocks only) and **CLASSIC BRICK** for the G2 terrain arena. Destruction cannot change it. The accuracy row is now **DUMMY HIT %**, next to the DUMMY HITS counter. Its definition is unchanged (dummy hits / shots, 0 before the first shot) and it is clamped to 0–100. |

Preserved: asphalt, brick, X block, ice, forest, decals and shadows are pixel-identical (decoded RGBA compared). The projectile sprites are unchanged, and the frozen R1 units atlas (`31473cca…`) is unchanged.

## Technical corrections

| Item | Change and proof |
|---|---|
| **T1 Flash control** | Three modes, **full / reduced / off**, set with `--flash=full|reduced|off` or with F10 (full → reduced → off → full; nothing else changes). The mode is applied when a frame is chosen (`fx.draw_frame`, `fx.hitflash_frame`, `fx.marker_frame`), so a change also affects effects that are already running. Spawns never depend on the mode, so the caps hold in every mode. **Reduced** drops every full-bright frame: the explosion flash, the white-hot fireball frames, the first muzzle, cancel and steel-impact frames and the respawn's lit frame. Dummies get a dim hit flash. **Off** additionally removes the muzzle flash, the cancel burst and the dummy hit flash, and stops the blocked-respawn marker pulse. Projectiles, impacts, sparks, debris, the fireball, smoke, the dust ring, scorch and the respawn effect all stay. The respawn brackets no longer flicker between foam and white. Tests (`tests/render/flash_spec.lua`) derive the full-bright frames from the built atlas (any frame with 8 or more white pixels), so new art cannot add one silently. The renderer draws no flash sprite and no hit flash with flash off. |
| **T2 Forest concealment by source** | A particle from a source that is fully hidden in the forest when it emits (a hidden tank's muzzle flash or explosion, a hidden shell's impact or cancel, a respawn under the canopy) is drawn only while its own box is fully hidden; it never shows past the canopy. A hidden shell's sprite overhang and trail, and a hidden tank's drop shadow, are clipped to their own forest cells. Blocked-respawn markers are classified by the spawn box: hidden means not drawn, partial means drawn below the canopy. Partial and visible sources behave as before, so the fair edge fringe and normal feedback stay. Gameplay visibility is unchanged. Tests (`tests/render/concealment_spec.lua`) are differential: every frame is rendered through the real layer painters and rasterised on the CPU, and every open-ground pixel must be identical with and without the hidden source. They cover the muzzle flash, the shadow, the trail and overhang, cancel particles escaping the canopy, a hidden tank's explosion (smoke and debris outliving the source), entering and leaving the forest while firing, and markers. Each case has a control proving that the same effect shows from an open or partially hidden source. |
| **T3 Projectile occlusion** | A new `bullets_over` pass draws every shell that is not fully hidden again, over the effects, only on cells that are not forest, so it never covers a canopy pixel. `tools/lib/occlusion.lua` defines the rule (at most 2 consecutive obscured ticks) for these tests and for the R3 shader-on tests. In `tests/render/occlusion_spec.lua`, both players fire continuously while a 40 px explosion, a cancel and an impact are centred on a live shell every 5 ticks, in all three flash modes and once across a forest band. Result: **0 obscured ticks**. Forest concealment is excluded, and shells that no longer exist are not considered. The test is non-vacuous: the same frames without the pass hide shells for more than 2 consecutive ticks. |

## Files

| File | What |
|---|---|
| `before-after-r2/before-after-r2fix-<scene>-{1,2}x.png` | **Before:** the reviewed R2 (`a217676`, from a worktree). **After:** this build. The same arguments and tick are used on both sides, and the sim hashes are equal (`before-after.txt`). Scenes: both arenas at tick 120 (HUD, water, steel), steel removal, forest, a bullet cancel, the explosion at ticks 495/500/503/508/515, and reduced flash |
| `before-after-g2/before-after-<arena>-t<tick>-{1,2}x.png` | The protected G2 baseline `86660ad` against this build (C6) |
| `ingame-<scene>-canvas-640x360-sandbox.png` / `-window-1920x1080-sandbox.png` | **Real-app** captures (16 scenes): the 13 R2 scenes plus the explosion with **flash off**, at its **peak** (tick 503) and **in smoke** (tick 515). The debug strip is off. Provenance (command, dimensions, sha256, the verified 3× upscale, SMOKE and RENDER-CHECK lines) is in `r2-captures.txt` |
| `preview/*.apng.png`, `preview/*-frames.png` | Animated previews (APNG, 4×) and contact sheets, driven by the runtime's own `src/render/fx.lua`: explosion in **full, reduced and off**; explosion with **F10 pressed mid-effect** (full → off); muzzle flashes and a bullet cancel in all three modes; water over the full 144-tick loop; ice glints; brick and steel impacts; respawn |
| `r2-terrain-field-*.png`, `r2-destruction-masks-*.png`, `r2-projectiles-*.png` | Terrain field, destruction masks and projectiles on every terrain, regenerated |
| `atlas-terrain-2x.png`, `atlas-fx-4x.png`, `atlas-ui-6x.png` | The rebuilt atlases, enlarged |

Regenerate:

```sh
love tools/build_sprites --r2 docs/art/g3-r2-fix        # sheets + previews (byte-deterministic)
tools/r2_captures.sh build/r2-captures                  # real-app scenes (sandbox, clean tree)
tools/r2fix_before_after.sh build/r2fix-before-after    # reviewed R2 (a217676) vs this build
tools/r2_before_after.sh build/r2-before-after          # G2 baseline (86660ad) vs this build
```

## Technical validation

| Check | Result |
|---|---|
| `make check` | exit 0: fmt, lint 0/0 (233 files), shellcheck, **601 tests**, validate, art-check, smoke 8/8 (hashes `581f15d4`, `ac2a42a0` unchanged), render-check, hidpi-sim 8/8 (SIMULATED) |
| Mutation check (`tools/g3_mutations.sh`) | **39 of 39 detected**: the 18 R2 mutations and 21 new ones covering flash modes, source concealment, the `bullets_over` pass, the 40 px limit, debris direction, the smoke dissolve, water repetition, foam lockstep, busy steel, unapproved or widened hue exceptions and the HUD label rules. The fix pass found one gap: the old forest test no longer exercised visible sources, so `particle-over-canopy` went undetected. A regression test (`113508c`) now catches it |
| Projectile readability (C1) | 1936 silhouette/patch pairs (was 528; water is now sampled as drawn, at every crest and foam phase, including bank cells). Worst core-to-outline contrast 7.58 : 1 (min 7); worst best tone against a patch 7.22 : 1 (was 6.47; min 4.5) |
| HUD | Secondary labels ≥ 4.83 : 1; values brighter than labels; largest empty area in live play 10 × 10 px (advisory limit 40 × 40) |
| Hue rule | art-check prints both exceptions as `APPROVED (owner, 2026-11-29, G3_PLAN 18.13)` with the same uses as before |
| Protected baseline | The diff guard against `86660ad` (`src/sim`, `src/core`, `config/tuning.lua`, `config/arenas`, `levels`, `tests/fixtures/replays`) is empty, and all 8 goldens are byte-identical. No golden was added |
| Frozen R1 atlas | `units` decoded RGBA `31473cca…`, unchanged |
| Cost | Building the animated water layer: g2_terrain 0.13 → 0.26 ms per tick; an all-water field (worst case) 0.98 → 1.33 ms (sandbox CPU). The draw-call count is unchanged |

## Honest self-assessment

- **Stronger:** the explosion now has weight and a real fire-to-smoke arc at the approved size; water no longer reads as a pattern; steel is heavy and quiet; the HUD captions are readable; and the three accessibility modes behave predictably, also mid-effect.
- **For the owner's eye:**
  1. Steel is now much darker. It stays clearly unlike the X block (neutral grey plates with no hazard band), but the two are closer in value than before.
  2. Water is a little darker and calmer overall. Some deep-zone edges are fairly angular at 3×.
  3. In off and reduced modes, the fireball starts at its third frame (a 28 px gold ball) and holds it for the first 6 ticks.
  4. Dimming the faction-tinted hints to `gold3`/`teal3` lowered their contrast (P2 hints 8.96 → 4.83 : 1, still above 4.5). If the brighter hints are preferred, BLOCKED needs a brighter colour to stay the brighter value.
  5. Off mode removes the dummy hit flash; the hit feedback is then the impact sparks and the HUD counter.
  6. The accuracy caption ends in the small font's 3 × 5 `%` glyph (the same glyph R2 already used for the value), which can read like a Z at 1×. A wording without `%` (for example DUMMY ACC) is a one-line change if preferred.
- **Not in R2:** lighting, bloom, CRT and light sprites (R3); the showcase arena (R3); performance capture on the Mac (R3).

## Owner final R2 checklist

1. Water (`before-after-r2/*g2_terrain_t120*`, `preview/r2-water`): no visible repetition; is the foam natural?
2. Steel (`*steel_t627*`, terrain field 3×): heavy and industrial, still distinct from the X block?
3. Explosion (`preview/r2-explosion`, `*explosion_t503_peak*`, `*t515_smoke*`): size, asymmetry, debris and impact?
4. Smoke: fire-to-smoke transition without a checkerboard?
5. HUD (`*t120*`): readable secondary labels; BLOCK YARD and DUMMY HIT % acceptable?
6. Flash modes (`preview/*-reduced-flash*`, `*-flash-off*`, `r2-explosion-switch-full-to-off`): acceptable?
7. Forest concealment unchanged in play, with the fair edge hint intact (`*forest_t774*`)?
8. **Final R2 art approval**, or a list of remaining changes.
