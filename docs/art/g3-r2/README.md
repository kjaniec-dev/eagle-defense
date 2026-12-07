# G3 art round R2: environment, effects and HUD (review material)

**Status:** ready for independent and owner art review (G3_PLAN §11.3, §18.10, §18.12). R3 (GLSL lighting, bloom, CRT) does not start before the owner approves R2. The R1 hero atlas is frozen and unchanged (decoded RGBA sha256 `31473cca…`, checked by `make art-check`).

All images are **sandbox evidence**. Sheets and previews are CPU-composed from the built atlases. The in-game captures come from the real app under Xvfb with llvmpipe. Nothing was checked on a real display; the art gate is the owner's review at 1× and 3× on one.

Everything here is **shader-off**: there is no lighting, bloom or CRT (R3). The shader-off frame is complete by design and is the reference for the pixel checks.

## What R2 delivers

| Area | Content |
|---|---|
| **Asphalt** | One 312 × 312 texture for the whole field (no tile repeats): soft large-scale mottling, aggregate, hairline cracks with a lit lip, sealed tar patches, oil stains, drain grates, manhole covers, pebbles. Low contrast, so the tanks stay on top |
| **Brick** | Half-bond courses: one cell tall, bricks two cells long, mortar on cell edges. The pattern runs on across the field and never re-tiles. Each brick has its own tint, a top-left bevel and flecks; a few are sooty, cracked or replaced, and whole zones are weathered. **Clean edges** where a wall always ended; **broken faces** (a jagged fracture, lit on the n/w faces, dark on the s/e faces, with holes onto the shadowed ground) where a neighbour was shot away. Walls cast a 2 px shadow down-right |
| **Steel** | 12 × 12 riveted plates (= the 2 × 2-cell destruction unit), double bevel, 4 face variants (tread, brushed, welded, dented). Scorched rims where the neighbouring plate was destroyed |
| **X block** | Deliberately unlike steel: dark slate armour modules (cross brace, vent slats, recessed panel, scraped brace), with an orange/black hazard band only along the structure's perimeter |
| **Water** | 96 × 96 seamless tile, 8 frames (72-tick loop): depth zones, wave crests that drift while they rise and fall. Shore shadow under the n/w banks, lapping foam on the s/e banks (4 frames), corner pieces |
| **Ice** | Field texture: thin darker zones, diagonal sheen streaks, crack networks, frost. Lit rim on the n/w edges, dark lip on the s/e edges. Sparse animated star glints |
| **Forest** | Field-sized canopy of overlapping leaf clusters of varied size, lit top-left, with darker under-layers and sunlit crowns. Exposed sides get a 2 px **see-through fringe** (the fair edge hint): a tank right at the edge shows through a few pixels |
| **Projectiles** | 4 × 6 sprites with a bright core inside a dark outline: player (white), fast (gold), power (gold/orange), turret (orange). 2–3 px shimmering trails |
| **Effects** | Muzzle flashes (3 frames × 4 directions); impact puffs on brick, steel and the field bound; brick debris chunks that hop and settle; cool steel sparks and metal debris; bullet-cancel flash. The **multi-stage explosion** is a flash, an 8-frame fireball (white → gold → orange → red → breaking into a smoke ring), 7 drifting smoke puffs, metal debris, embers and a scorch decal. **Rubble and scorch decals** fade out by dither. Respawn: brackets close in with a scan line. Blocked respawn: pulsing brackets on the spawn. Dummies get a hit flash (never destroyed) |
| **HUD** | Original side panels (P1 gold left, P2 teal right): badge and name, portrait (the player's Lancer with live track frames) and status, power stars bound to the F7 level, bullet limit, shell type and loads (the limit, and the shells in flight), counters (shots, dummy hits, hits taken, cells destroyed, accuracy), the arena plate (name, environment, time), the field plate (bricks and steel standing, shells cancelled), and the controls. Original bitmap font (the G1 spike faces plus bold 6 × 9 digits) |
| **Preview widgets** | Score and hi-score, lives, stage and enemy reserve appear **only with `--hud-preview`**, with fixture values, a PREVIEW tag on each and a `HUD PREVIEW - FIXTURE DATA` banner. They are hidden in live play |
| **Debug** | A separate debug strip under the battlefield (key help, tick, level, flash mode, tuning and replay messages; F9 or `--debug-hud=off`). The F5 tuning editor is a debug overlay |
| **Accessibility** | Independent flash control (`--flash=reduced` or F10): no explosion flash, no full-bright first muzzle or cancel frame, a dimmer hit flash |

## Files

| File | What |
|---|---|
| `r2-terrain-field-1x.png`, `-3x.png` | A demo field with every terrain type, its edges and partial destruction (the runtime plan, CPU-composed) |
| `r2-destruction-masks-1x.png`, `-4x.png` | All 16 four-neighbour brick masks, as broken faces and as clean edges |
| `r2-projectiles-1x.png`, `-4x.png` | Every projectile variant in 4 directions with its trail, on asphalt, brick, steel, block, water, ice and forest |
| `atlas-terrain-2x.png`, `atlas-fx-4x.png`, `atlas-ui-6x.png` | The three new atlases, enlarged |
| `preview/*.apng.png`, `preview/*-frames.png` | Animated previews (APNG, 4×; open in a browser or Quick Look) and their frame contact sheets: water and shores, ice glints, explosion (full and reduced flash), brick impacts and destruction, steel ricochet and plate removal, respawn, muzzle flashes. The effects are driven by the runtime's own `src/render/fx.lua`, fed with the events the sim emits |
| `ingame-<scene>-canvas-640x360-sandbox.png` / `-window-1920x1080-sandbox.png` | **Real-app** captures (13 scenes): both arenas at tick 120; the HUD preview; brick demolition at ticks 1500 and 3000; steel removed by a power shot (tick 627); P1 hidden in the forest (tick 774); a bullet cancel (tick 490); shots in flight (tick 487); the explosion at ticks 495, 500 and 508; and the explosion with reduced flash. The debug strip is off |
| `r2-captures.txt` | Provenance: command, dims, sha256, the verified 3× upscale, the SMOKE line and, for golden-driven scenes, the RENDER-CHECK line. Written by `tools/r2_captures.sh` on a clean tree at `1321d61` |
| `hud-live-vs-preview-1x.png`, `-2x.png` | The same frame in live play and in HUD preview mode |
| `before-after/before-after-<arena>-t<tick>-{1,2}x.png` | **Before** (G2 placeholder renderer, a worktree of `86660ad`) and **after** (G3 R2) at ticks 60 and 120 of the same smoke input script, both arenas. `before-after.txt` records both commits and the equal sim hashes |

Regenerate:

```sh
love tools/build_sprites --r2 docs/art/g3-r2            # sheets + previews (byte-deterministic)
tools/r2_captures.sh build/r2-captures                  # real-app scenes (sandbox, clean tree)
tools/r2_before_after.sh build/r2-before-after          # G2 worktree vs this build
```

The scenes come from the smoke scripts and from goldens replayed through `--render-check`. No golden hits a player, so the explosion scenes use the review-only input script `--script=explosion` (G1 arena: P1 drives into the turret's lane and is hit at tick 493). That script adds no golden and no smoke expectation, and changes no gameplay.

## Technical validation

| Check | Result |
|---|---|
| `make check` | exit 0: fmt, lint 0/0, all tests, validate, art-check, smoke 8/8 (hashes `581f15d4`, `ac2a42a0` unchanged), **render-check**, hidpi-sim 8/8 (SIMULATED) |
| **Real-app render check** (`make render-check`) | 4 goldens (terrain_tour, brick_demolition, terrain_stress, shooting_gallery), plus F6 through every arena after each. At every checkpoint: the classification frame (cache + animated layer + canopy) is classified cell by cell by palette signature and **equals `w.cells` exactly** (440,752 cells); every world-canvas pixel is an opaque palette colour (37.6 M pixels); the cache sits unscaled at (164, 24) (305,505 free cells compared pixel for pixel); the sim hash equals the golden |
| Missed-event recovery | `--fault=drop-terrain-event`: the dropped event is caught and 1 full rebuild runs, so the check passes. With `no-terrain-recovery` added, the check **fails** (8 stale cells): the check catches a stale cache |
| Terrain masks | All 16 brick masks × 2 modes × 2 phases, steel quadrants and scars, all 256 water neighbourhoods, wall shadows, canopy bands, dirty sets (8-neighbourhood; steel plate plus neighbourhood), cell-locality of every operation, every operation inside its atlas image |
| CPU classification | Both arenas at every water frame and glint phase, and a field with partial brick and steel destruction, classify back to `w.cells` |
| Purity | All 8 goldens with the full R2 pipeline attached: world, sim RNG and events byte-identical around every update and draw; hashes equal; integer sprite draws; world-canvas draws at colour (1, 1, 1, 1); one `replace` post blit per frame; no `multiply` blend. Static rule 5: no wall clock in `src/render` or `src/ui` |
| Effects | Pool of 320 preallocated slots reused (no allocation); per-explosion cap 40 (filled exactly), per-event debris cap 12, 160 decals; deterministic. In scenarios driven by InputFrames: brick debris and rubble at the destroyed cells' pixels; steel sparks and debris at the plate; a dummy hit flashes and is never destroyed; a player hit explodes at its box and then gets the respawn effect; no particle is ever drawn over a canopy cell; reduced flash drops the bright frames |
| Projectile readability (C1) | 528 silhouette/patch pairs: worst core-to-outline contrast **7.58 : 1** (min 7), worst best tone against the patch median **6.47 : 1** (min 4.5). Shader-on half: R3 |
| HUD | Widgets inside their panels and clear of the field; largest empty area in live play 10 × 10 px (advisory limit 40 × 40, C1); every HUD colour an exact palette colour; drawn after the post blit; preview widgets only in preview mode; F9 hides only the debug strip |
| DPI | `check_dpi` covers the new canvases. The smoke now audits the world, terrain and canopy canvases (DPI 1, texel size). SIMULATED HiDPI mutation proof: 5 of 5 detected, including the new world- and terrain-canvas mutations |
| Mutation check (`tools/g3_mutations.sh`) | **18 of 18 detected**: destroyed cell drawn as brick, chip mask ignored, dirty neighbourhood dropped, missed-event recovery removed, forest under tanks, HUD before post, particle over canopy, debris cap removed or raised, explosion cap removed, reduced flash ignored, sub-pixel projectile, off-palette HUD colour, preview widgets in live play, post blit not `replace`, wall-clock animation, frozen hero sprite edited, reserved hue on terrain |
| Protected baseline | Diff guard against `86660ad` (`src/sim`, `src/core`, `config/tuning.lua`, `config/arenas`, `levels`, `tests/fixtures/replays`) is empty; all 8 goldens are byte-identical |
| Package | The `.love` contains the new atlases and `palette.lua`, and excludes `art/`, `*.blend` and `tools/` |

## Needs an explicit owner decision

**Reserved-hue exception (pending approval, not applied silently).** R2 is the first round that builds terrain. Five approved palette colours fall inside reserved hue bands by hue angle:

| Colour | Hue | Saturation | Band |
|---|---|---|---|
| brick1 (42,21,23) | 354.3° | 0.50 | power-up red |
| brick2 (90,39,35) | 4.4° | 0.61 | power-up red |
| water1 (11,23,54) | 223.3° | 0.80 | enemy steel |
| water2 (18,47,102) | 219.3° | 0.82 | enemy steel |
| water3 (27,78,150) | 215.1° | 0.82 | enemy steel |

They are dark mortar and brick shade, and deep water, from the G1 concept A that the G1 review praised. None reads as the red/white power-up pulse or as the low-saturation enemy grey-steel.

- `art/src/hue_exceptions.lua` declares exactly these colours, for exactly the brick and water sprites.
- `make art-check` prints every use as **PENDING OWNER APPROVAL** on every run.
- Any other colour or sprite still fails, and a stale exception is an error.

**Approve**, or **reject**. If rejected, the fix is a palette change (recolour these five outside the bands), which is itself an art-direction decision.

## Honest self-assessment

- **Strong:**
  - The terrain reads as one built place, not a debug grid: there are no tile repeats on the ground, brick, ice or canopy.
  - Partial destruction looks like damage: broken faces, rubble and scorch.
  - The X block is clearly not steel.
  - The explosion has a real arc: flash, fireball, smoke, debris, scorch.
  - The HUD uses its space with real data only.
- **Open for the owner's eye:**
  1. On long channels the water tile repeats every 96 px. At 1× this shows as evenly spaced darker crest bands. A larger water tile costs atlas space; I would fix it in the R2 fix pass if wanted.
  2. The steel plates are small and busy at 1×; this was the spike's look, which the G1 review accepted.
  3. The forest edge fringe is subtle by design (fairness without giving the forest away).
  4. The explosion fits roughly inside one tile (32 px); it could be larger.
  5. The HUD names the environment "CLASSIC BRICK" also in the G1 arena, which has only X blocks.
- **Not in R2 (by design):** lighting, bloom, CRT and light sprites (R3, Fable 5.2); the showcase arena with enemy skins (R3); performance capture on the Mac (R3).

## Owner R2 checklist

1. Terrain at 1× and 3×: asphalt, brick, steel, X block, water, ice and forest are convincing, varied and consistent with the R1 tanks?
2. Partial destruction (masks sheet, demolition captures, impact previews) reads as real damage?
3. Water, foam and ice glints animate well (`preview/r2-water`, `r2-ice-glints`)?
4. Effects: projectiles readable; muzzle, impacts, debris, sparks, cancel, explosion, smoke, scorch and respawn convincing and restrained?
5. Forest: dense, varied, a fair edge hint (`ingame-g2_terrain_forest_t774`)?
6. HUD: layout, typography and icons at 1× and 3×; preview widgets clearly labelled?
7. Reduced flash acceptable?
8. **Approve or reject the reserved-hue exception** (brick1/2, water1–3).
9. Any numbered change list for the single R2 fix pass.
