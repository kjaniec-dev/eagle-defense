# G3 art round R3: final visual vertical slice (review material)

**Status:** ready for the independent R3 review and the owner's visual approval (G3_PLAN §18.14, §11.3). Work stops here: no G4, no merge.

All images in this folder are **sandbox evidence**: the real app under Xvfb with Mesa llvmpipe (software GL), at the exact commit recorded in `captures.txt`. Nothing here was checked on a real display or a real GPU. Native acceptance is prepared in `docs/acceptance/G3-macos.md` and is **NOT RUN**.

## What R3 adds

| Item | Where |
|---|---|
| Palette-ramp lighting on the 320 × 180 light canvas with the 48 × 8 palette LUT (C2, G3-D5) | `src/render/post.lua`, `src/render/shaders/composite.glsl`, `assets/sprites/light_lut.png` from `art/src/light_ramps.lua` |
| Ambient lighting (presets) | `config/lighting.lua` |
| Dynamic lights: projectile glow; muzzle, impact, cancel, explosion (fireball and flash) and respawn impulses keyed by the drawn effect frame; the HQ beacon pulse | `src/render/lights.lua` |
| Controlled emissive bloom: explicit emissive stamps only, blur at ¼ and ⅛, capped add scissored to the battlefield | `bloom_blur.glsl`, `bloom_down.glsl`, `bloom_add.glsl` |
| Final compositing: the only place light is applied, exactly once | `composite.glsl` |
| Optional CRT at window resolution, off by default | `crt.glsl`, `src/render/screen.lua` |
| Independent toggles and a complete shader-off fallback | `--post`, `--lights`, `--bloom`, `--crt`, `--preset`; keys 1–5; `--fault=bad-shader:<pass>` for induced tests |
| Showcase arena `g3_showcase` with the Sentinel, Wasp, Hammer and Bastion skins on target dummies, the neutral emplacement and the HQ emblem as decor over the X block; its golden and smoke expectation; F6 cycles three arenas | `levels/arenas/g3_showcase.lua`, `config/presentation.lua`, `src/render/skin_flash.lua`, `tests/fixtures/replays/g3_showcase.lua` |
| Performance capture and soak | `love . --perf=N`, `--soak=S` (`src/app/perf.lua`) |
| Real-app shader check | `make shader-check` (`src/app/shader_check.lua`, `tools/shader_check.sh`) |

## Model provenance (mandatory model assignment)

| Work | Model |
|---|---|
| Shader contracts (`docs/shaders/CONTRACTS.md`, `src/render/shaders/*.lua`) — written before any GLSL | Opus 5.5 (lead) |
| GLSL: `composite.glsl`, `bloom_blur.glsl`, `bloom_down.glsl`, `bloom_add.glsl`, `crt.glsl` (commit `be00512`) | **Fable 5.2** (`claude-fable-5-2`), a dedicated shader task with the contracts as its brief; its own harness passed 97/97 checks in desktop GL 4.5 and in a real GLES 3.2 context |
| Independent review of the shader code, integration, Lua rendering architecture, lights, LUT, tests, tools, evidence, docs | Opus 5.5 |
| Showcase arena, skins, HQ decor, its golden and smoke expectation (commits `7e0ba5d`, `966320d`, `3ddfcbb`) | Opus 5.5 subagent in an isolated worktree, reviewed and integrated by the lead |

Fable 5.2 availability was verified before any shader work: the harness accepted the `fable` model and the agent reported `claude-fable-5-2`. No model was substituted.

## Lighting presets (owner comparison)

| Preset | Ambient | Light steps | Light radius | Drop shadow | Bloom intensity / cap |
|---|---|---|---|---|---|
| subtle | neutral | −1 step (min 1) | × 3/4 | 1 step | 0.70 / 0.16 |
| **balanced (proposed default)** | neutral | as authored | × 1 | 2 steps | 1.00 / 0.24 |
| cinematic | −1 step | +1 step (max 4) | × 5/4 | 2 steps | 1.15 / 0.28 |

The projectile glow keeps one step in every preset. With flash **reduced**, transient light impulses are at most one step, full-bright frames (and their lights) are dropped and the bloom cap is halved; with flash **off**, there are no transient light or bloom impulses at all and the cap is halved. Steady sources (projectile glow, the beacon without its pulse) stay.

## Decisions taken during R3 that need the owner's eye

1. **Outline colours never brighten under light** (`void`, `ink`; they may still deepen in shade). Every gameplay silhouette keeps its dark 1 px outline under any light (ART_DIRECTION §2.1). Found necessary by the shader-on C1 check.
2. **Effects are never lit by their own light.** The first explosion capture showed the fireball washed out to white; the light under every effect is now neutral, so effects keep their approved R2 colours and the terrain around them is lit.
3. **The shade mask never darkens what is drawn above the shadows** (tanks, shells, effects), exactly like the shader-off checkerboard shadows lie under them. The first capture showed every tank darkened by its own shadow.
4. **Cinematic bloom 1.15 / 0.28** (from 1.3 / 0.32) and a fixed one-step projectile glow so that every preset meets C1 on lit frames.
5. **LUT row 7 is unreachable** under the approved C2 formula (max light offset +3); kept as approved.

## Independent R3 review (2026-11-30) and closeout

- **Verdicts.** Visual direction PASS; shader architecture PASS. The reviewer recommends:
  - balanced as the default preset;
  - approving decisions 1–4 above;
  - keeping decision 5 and the CRT off by default;
  - no further art iteration.
  
  The owner rules in `docs/acceptance/G3-macos.md` §5.
- **Known limitation (P3-1).** A shell right inside a full-flash explosion with bloom reaches 5.28 : 1 core/outline contrast. C1 measures the shell against the terrain under it, so this case is outside the gate, and the C1 thresholds are unchanged. The shell is never obscured. It is item 8a of the native manual checklist. A bounded bloom correction is proposed in `docs/evidence/G3-R3.md`, to be done only if the owner asks for it.
- **P2-1** (perf measurement) is fixed; no art change. See `docs/evidence/G3-R3.md`.

## Review material

Generated by `tools/r3_captures.sh` (scene arguments and sim hashes in `captures.txt`; every variant of a scene has the same sim hash) and `tools/r3_before_after.sh` (`before-after/before-after.txt`).

| Content | Files |
|---|---|
| Complete showcase scenes with all tank archetypes, canvas 640 × 360 (every variant: `on`, `off`, `lights`, `bloom`, `subtle`, `cinematic`, `flash_reduced`, `flash_off`) | `ingame-<scene>_<variant>-canvas-640x360-sandbox.png` |
| 1080p (3×) and 1440p (4×) window captures; CRT window | `ingame-*-window-1920x1080-sandbox.png`, `ingame-*-window-2560x1440-sandbox.png`, `ingame-showcase_combat_t310_crt-window-1920x1080-sandbox.png` |
| Shader-off vs shader-on at identical ticks | `compare-*-off-vs-on-*.png` |
| Lighting-only vs bloom-only | `compare-*-lights-vs-bloom-*.png` |
| Presets: subtle vs balanced, balanced vs cinematic | `compare-*-subtle-vs-balanced-*.png`, `compare-*-balanced-vs-cinematic-*.png` |
| Flash full vs reduced, full vs off (shader-on) | `compare-*-flash-full-vs-*.png` |
| CRT off vs on (1080p window) | `compare-crt-off-vs-on-window-*.png` |
| Explosion and muzzle-light animation previews (APNG, 60 Hz and a 15 Hz slow version) | `anim/*.apng.png` |
| Forest concealment with shaders active (with/without a hidden shell, tank and explosion: screen, light and emissive canvases) | `conceal/*.png` |
| Before/after against merged G2 (`86660ad`) on the shared arenas at matching ticks | `before-after/*.png` |

## Verification (details in `docs/evidence/G3-R3.md`)

Highlights (sandbox): shader check OK in desktop GL and GLES (28 checks each, 0 problems) plus four induced fallbacks; neutral-light identity exact; concealment differential identical (shell, tank, 40 explosion frames); shader-on occlusion streak 0 (limit 2; 10–11 without `bullets_over`); C1 on lit frames worst 7.50 : 1 core/outline and 4.58 : 1 tone/background over all presets; structural perf: ≤ 75 draw calls, ≤ 11 canvas switches, constant texture memory, ≤ 163 KiB Lua heap growth.


- `make check` (fmt-check, lint, test, validate, art-check, smoke, render-check, shader-check, hidpi-sim).
- `make shader-check`: compile and `validateShader` in GL and GLES modes; neutral-light identity on real canvases; on busy frames for every preset, `screen = LUT[index(world), level(light, shade)]` at every battlefield pixel (light applied once), palette-pure with bloom off, no tank pixel shaded, no effect lit by its own light; HUD pixels identical with post on and off; bloom bounded by its cap; a hidden shell, a hidden tank and its explosion change nothing in `screen.canvas`, `light` or `emissive` (the canopy's fair edge band excluded, as in R2); projectile occlusion on shader-on frames (two-tick rule) with a non-vacuity run; C1 contrast on lit frames; toggles during an active explosion; four induced fallbacks.
- `tools/g3_mutations.sh`: the R2 set plus 17 R3 mutations; `tools/hidpi_sim.sh --mutations` plus the post-canvas DPI mutation.
