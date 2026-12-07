# G3 — Visual vertical slice: implementation plan (v1, APPROVED)

Status: **APPROVED** (owner, 2026-11-28) after an independent review of `7cd1739` (PASS with bounded clarifications). The owner approved G3-D1 … G3-D12 with the clarifications C1–C8 recorded in **§18**, which are binding and take precedence over any earlier text in this plan where the two differ. Implementation runs on `g3/visual-slice`. R1 was approved on 2026-11-29 (§18.12); **R2 is authorised and stops at the R2 art review gate** (§18.10). The owner approved the independent R2 review and authorised **one complete R2 fix pass** on 2026-11-29 (§18.13). After an independent review of the fix pass, the owner granted **final R2 art approval** and **authorised R3** on 2026-11-29 (§18.14). R3 stops at the independent R3 review and the owner's visual approval; G4 is not started. **G3 acceptance complete (owner, 2026-12-06), pending merge** (§18.17): the final native gate passed at `52f3be8` and the owner's manual acceptance is APPROVED. Merge only on explicit owner authorisation.

This draft already includes an internal pre-review by an independent, read-only Opus reviewer. Its 4 blockers and 14 should-fix items are resolved in the text: the golden diff guard, forest concealment under lighting and bloom, the turret skin, the HUD module location, measurable thresholds, a tick-only presentation clock, a non-vacuous purity test, pixel checks under LÖVE, art sources kept out of the shipped `assets/`, capture sizes on Retina and Xvfb, the render check on the terrain layer, post-FX inside the smoke-checked canvas, the palette-LUT method, an animated terrain layer, measurable performance metrics, the "before" renderer, and the rule scopes from ART_DIRECTION.

Preconditions:
1. G2 is accepted and merged into `main` (PR #4, 2026-11-28).
2. The owner approves this plan, including §16.

Plan branch: `g3/plan` from `main` (no PR, as for G1 and G2). Implementation branch after approval: `g3/visual-slice` from `main`, delivered as one Draft PR. Fast Track workflow: plan, approval, autonomous implementation, `make check`, Draft PR, evidence package, independent review, fixes, native acceptance, **owner art approval**, merge **only on explicit owner authorization**. No CI, no BMAD, no unrelated infrastructure work.

Sources: ART_DIRECTION §1–§8 (especially §2 readability, §3 technical spec, §3a G1 art-review requirements, §5 IP distance, §6 effects, §7 pipelines and gates); TECHNICAL_DESIGN §2 (resolution, units, pixel density invariant), §4 (module boundaries), §8 (render and shader architecture), §10 (testing), §13 (native acceptance); GAME_DESIGN §4.3 (terrain), §4.4 (enemy archetypes), §8 (events), §10 (invariants); ROADMAP G3; `docs/art/mockups/README.md` (the G1 concept A spike).

## 1. Goal

G3 is the first commercial-quality visual milestone. It turns the accepted G1/G2 gameplay into a **visual vertical slice** of the Classic environment: final-quality tanks, terrain, HQ emblem, effects, lighting, bloom and HUD, rendered pixel-perfect at the approved resolution, with an explicit, bounded owner art-approval gate. The gameplay, the tuning and the deterministic simulation do not change.

## 2. Approved presentation (fixed inputs, not reopened)

| Item | Value | Source |
|---|---|---|
| Concept | **A** | owner, G1 acceptance 2026-11-27 |
| Internal canvas | **640 × 360**, integer-scaled (fit mode optional) | ART_DIRECTION §3, TECHNICAL_DESIGN §2 |
| Tile | **24 px** | same |
| Battlefield | **13 × 13 tiles = 312 × 312 px** at canvas (164, 24) | `config/presentation.lua` |
| Destruction cell | **¼ tile = 6 × 6 px** (52 × 52 cells) | same |
| Units | 1 tile = 256 u; `px = floor(u × 24 / 256)` in `src/render` only | TECHNICAL_DESIGN §2 |
| Pixel density | 1 texel per internal pixel for every internal canvas and font (incl. the new light, bloom and HUD canvases) | TECHNICAL_DESIGN §2 (PR #2 invariant) |

The 32 px concept B is not pursued.

## 3. Scope

**In scope (Classic environment only):**
- Original, highly detailed tank sprites with distinct silhouettes: the two player tanks (P1 gold, P2 teal) and visuals for the four enemy archetypes (Basic, Fast, Power, Armor, incl. the armor hit-stage ramp as sprite variants). Four directions each, animated tracks (2–3 frames).
- Final tiles: brick, steel, water, forest, ice and ground (asphalt), with correct **partial-cell destruction rendering** at 6 × 6 px.
- The original eagle HQ emblem (intact and destroyed sprites), **as art only** (§8.3). No HQ gameplay.
- Water animation, ice highlights and the subtle forest edge hint (ART_DIRECTION §2.5).
- Effects: muzzle flash, projectile sprite and trail, impacts (brick debris, steel sparks, bound spark), bullet-cancel flash, tank explosion (flash, fireball, smoke, debris, scorch decal), respawn appearance.
- Restrained dynamic lighting (light sprites), drop shadows, capped bloom; an optional CRT pass (default off).
- A polished arcade HUD in the side panels (§9).
- One consistent visual language: master palette (≤ 48 colours), a single light direction (top-left; shadows down-right), shared shape language.
- The asset pipeline (sources, builder, validators, provenance), the rendering architecture, the shader contracts and fallbacks, the evidence tooling (screenshots, comparisons, animation previews, performance capture) and the art-approval process.
- A showcase arena for the representative gameplay scene (§8.4), using only existing sim features.

**Out of scope (milestone boundaries):**

| Item | Milestone |
|---|---|
| Enemy AI, enemy spawning and waves (enemies appear only as skins on existing arena dummies, §8.4) | G4 |
| HQ entity, HQ destruction sequence, stage clear, game over | G4 |
| Power-ups and their effects (shield shimmer, freeze tint, shovel transition, carrier flash in play) | G5 (sprites may be sketched on the review sheet only if time allows; not a G3 exit criterion) |
| Lives, score logic | G5 (the HUD shows only data that exists, §9) |
| Friendly-fire stun visuals | G6 |
| The other four environments, campaign levels | G7 |
| Audio (SFX, music) | G7 |
| Menus, settings screen and persistence of visual options | G8 (G3 toggles are debug keys and CLI flags) |
| Track marks, screen shake | not in G3 unless the owner asks (§16, G3-D9) |
| Any change to `src/sim`, `src/core`, `config/tuning.lua`, existing level files or golden fixtures | never in G3 |

## 4. Preserved guarantees (hard constraints)

1. **Simulation untouched.** No diff in `src/sim/`, `src/core/`, `config/tuning.lua`, `config/arenas/`, `levels/arenas/g2_terrain.lua`, or any of the eight existing golden fixtures. The diff guard is part of the evidence. It is pinned to the protected G2 baseline `86660ad73bdb64b189373d260b91b85888f5cc64` (C8), never to a moving `main`. These must all be empty:
   - `git diff --stat 86660ad73bdb64b189373d260b91b85888f5cc64 -- src/sim src/core config/tuning.lua config/arenas levels/arenas/g2_terrain.lua`
   - `git diff --stat --diff-filter=MDR 86660ad73bdb64b189373d260b91b85888f5cc64 -- tests/fixtures/replays`

   The second guard means existing goldens are never modified, deleted or renamed. The only allowed addition there is the new showcase golden (§8.4).
2. **Approved tuning** stays: `player_speed 7`, `bullet_speed_normal 17`, `bullet_speed_fast 34`, `brick_strip_cells 4`, `brick_strip_depth 2`, `ice_slide_distance 192`; tuning id `949c2b01`.
3. **Goldens and smoke:** all eight golden fixtures are byte-identical and verify; smoke sim outcomes stay `p1=1408,2688 p2=1664,2652 hash=581f15d4` (G1 arena) and `p1=512,2688 p2=2304,3072 hash=ac2a42a0` (terrain arena). The smoke's pixel checks keep running at every size.
4. **Presentation never mutates sim state.** Render, VFX and lighting read the world and consume drained events only (§7.5 tests).
5. **Boundaries:** `src/core` and `src/sim` stay pure; `tools/check_boundaries.lua` unchanged in strength.
6. **Pixel-perfect output:** integer scaling, nearest filtering, no sub-pixel sprite positions, no rotation or scale on gameplay sprites (ART_DIRECTION §3), the DPI invariant for every new canvas (`tools/check_dpi.lua`).
7. **IP distance (ART_DIRECTION §5):** no reference sprites, eagle, tile patterns, HUD layout, logo or palette; references only for readability.
8. **No new runtime dependency.** Blender is never a runtime or build dependency of the game (G1-D5). No external asset without owner approval.

## 5. Visual content inventory

All sizes in canvas pixels. Light from the top-left; drop shadows 1 px down-right (2 px for tanks), dark outline 1 px facing the background (ART_DIRECTION §2.1).

| Asset | Frames / variants | Notes |
|---|---|---|
| P1 tank "Lancer" (gold) | 4 directions × 3 track frames | Reserved warm gold hue |
| P2 tank "Lancer" (teal) | 4 × 3 | Same silhouette as P1, own palette (palette swap allowed, hand-checked) |
| Basic enemy | 4 × 3 | Cool grey-steel; new design (the spike had no Basic) |
| Fast enemy "Wasp" | 4 × 3 (wheels) | From the spike, improved per §3a |
| Power enemy "Hammer" | 4 × 3 | Long gun silhouette |
| Armor enemy "Bastion" | 4 × 3 × 4 hit stages | Dedicated armour ramp; stages differ structurally (Blender model damage) and in luminance (§18.11) |
| Turret dummy | 4 directions | Presentation of the existing G1 turret entity |
| Target dummy | 1–4 | Presentation of the existing G1 target entity |
| HQ eagle emblem | intact, destroyed | 24 × 24 px on an octagonal plinth (owner decision, §18.11), original (§8.3) |
| Brick | per-cell 6 × 6 texture tiles in 4 phase variants, plus edge/chip overlays by neighbour mask | §6 |
| Steel | 12 × 12 plate (2 × 2 cells, the steel destruction unit) + edge bevels by mask | §6 |
| Water | 24 × 24, 4–6 animation frames + shore overlays by mask | Animated by the presentation clock (§7.3) |
| Forest | 24 × 24 canopy in ≥ 3 variants + edge-hint overlays by mask | Less repetitive (§3a.4) |
| Ice | 24 × 24 in ≥ 2 variants + highlight glints (animated, sparse) | |
| Ground (asphalt) | 24 × 24 in ≥ 4 variants + sparse decals | Hash-selected per tile, deterministic |
| X test block | 24 × 24 | Neutral industrial block, distinct from steel |
| Bullet | 4 × 6 per direction (normal, fast/power tint) + 2–3 px trail | Highest value contrast (§2.3). The sim box is 32 u = 3 × 3 px. The sprite is centred on the box centre (long axis along travel) and the trail drawn behind. Only presentation; hits stay sim-side |
| Muzzle flash | 2–3 frames per direction | |
| Impacts | brick debris (4–6 chunk sprites), steel sparks, bound spark, cancel flash | |
| Explosion | flash, 6–8 fireball frames, smoke puffs, debris, scorch decal | Played when a player tank is hit (it respawns next tick, G1-D2); particle cap per explosion |
| Dummy hit | hit flash, impact sparks | Dummies are never destroyed (GAME_DESIGN §11) |
| Respawn | 6–8 frame materialise effect | For the existing `tank_respawn` event (`respawn_blocked` shows a pulsing spawn outline) |
| Light sprites | muzzle, projectile, impact, explosion, HQ beacon | Light canvas (§10) |
| HUD | panel frames, badges, portrait windows, digits, icons, bitmap font | §9 |
| Font | original bitmap font (from the spike's `tools/mockup/lib/font.lua`), or an OFL pixel font with owner approval | ART_DIRECTION §3 |

Palette: the master palette `art/palette.gpl` (≤ 48 colours, seeded from `docs/art/mockups/palette.gpl`); the runtime gets it through the built atlas data. ART_DIRECTION §3 names `assets/palette.gpl`. Moving it to `art/` keeps it out of the shipped package, and this path change is part of G3-D1. Every sprite pixel is a palette index; the faction hues are reserved (ART_DIRECTION §2.2).

## 6. Partial-cell destruction rendering

The sim exposes `w.cells` (52 × 52 terrain codes). Rendering must show exactly that state, cell for cell:

- **Brick** is drawn per 6 × 6 cell from a brick texture whose pattern phase is derived from the cell's absolute position (so the mortar pattern stays continuous across intact cells and never "re-tiles" after destruction).
- **Edges:** each brick cell picks a chipped-edge overlay from its 4-neighbour mask (which neighbours are no longer brick), so freshly opened cells show broken brick faces and rubble instead of a clean square cut. A deterministic per-cell hash picks among variants.
- **Steel** is drawn in 12 × 12 plates aligned to the 2 × 2 steel destruction unit; remaining plates get bevel overlays by mask.
- **Ground under destroyed cells** is the normal ground plus a rubble/scorch decal for a fixed time after `terrain_destroyed` (presentation state).
- **Static cache:** the static terrain (ground, brick, steel, the X block, ice and forest base) is drawn into a field-sized terrain canvas (312 × 312, DPI 1).
  - It is redrawn per dirty cell when `terrain_destroyed` arrives.
  - It is rebuilt in full on arena load and whenever a cells hash differs from the last drawn one, so a missed event cannot leave stale pixels.
- **Animated layer:** water frames, shore foam and ice glints are drawn each frame through one SpriteBatch over the static cache, because they animate. Their draw calls count toward the budget (§7.4).
- **Decals** (rubble, scorch) are a separate layer with a palette group of their own, distinct from brick.
- **Proof (§13.3):** a cell-accurate render check reads back the **terrain canvas** in the real app, not the composite, because tanks, shadows, decals, forest and particles cover cells there.
  - It classifies every 6 × 6 cell by its palette signature.
  - The classification must match `w.cells` exactly at scripted checkpoints.
  - A separate check verifies that the composite draws the terrain canvas at (164, 24) unscaled.

## 7. Rendering architecture

### 7.1 Modules (all under `src/render/` unless noted; `src/app` wires them)

| Module | Role |
|---|---|
| `render/atlas.lua` | Loads the built atlases and quad tables (`assets/sprites/*.png` + `*.lua` data from the builder); nearest filtering; no mipmaps |
| `render/palette.lua` | Palette indices, ramps and the light LUT data (shared with the builder) |
| `render/terrain_view.lua` | Terrain canvas, per-cell drawing, masks, dirty updates (§6); SpriteBatch for tiles |
| `render/sprites.lua` | Tanks, bullets, dummies, HQ decor; direction and frame selection |
| `render/anim.lua` | The presentation clock and per-entity animation state (track phase from distance moved, flash timers) |
| `render/fx.lua` | Event consumer → preallocated particle pool and decals; own seeded RNG (`core/rng`, presentation instance) |
| `render/lights.lua` | Light sprites into the light canvas |
| `render/post.lua` | The post stack (light multiply, bloom, composite, CRT) with per-pass toggles and the fallback chain (§10) |
| `src/ui/hud.lua` | The side-panel HUD drawn after post-FX. It lives in `src/ui/`, where TECHNICAL_DESIGN §4 places the HUD, and follows the `render` dependency rules: `core`, read-only sim state, `love` |
| `render/frame.lua` | The ordered pass graph for one frame (replaces the body of `arena_view.draw`; layer order of G2 kept) |
| `config/presentation.lua` | Geometry (unchanged keys) plus visual toggles, caps and the per-arena presentation data (dummy skins, decor) |

`arena_view.lua`, `layout.lua` and the debug overlay stay; `layout.build` remains the single place that maps units to pixels.

### 7.2 Frame order

```text
terrain canvas (cached) ─┐
world canvas 640x360:    ground → terrain → decals → shadows → tanks/dummies/HQ decor → bullets
                         → forest (above tanks and bullets; edge hints) → particles (above forest only where allowed)
light canvas (§10)       light sprites → multiplied onto the world canvas
bloom (opt.)             threshold → ¼ and ⅛ blur passes → additive, capped
HUD canvas 640x360       drawn after post-FX, so effects never obscure the HUD (ART_DIRECTION §2.4)
present                  integer upscale (nearest) or fit (prescale + one linear pass) → optional CRT at screen resolution
```

The G2 render-layer order (ground, tanks, bullets, forest, effects, HUD) and its tests stay valid; G3 adds passes between them, never reorders them. Forest stays above tanks and bullets (G2-D5).

**Forest concealment covers every pass.** A tank or bullet whose box lies under forest canopy emits:
- no particle drawn above the canopy;
- no muzzle flash above it;
- no light sprite and no bloom contribution.

The suppression is decided on the CPU from the sim cells, before the light and bloom passes, so neither the light canvas nor bloom can reveal a hidden tank or bullet. A shader-on test (§13) checks that the pixels of a hidden bullet's surroundings are identical whether or not the bullet exists.

### 7.3 Presentation clock and determinism of presentation

- Animation time is the **sim tick only**. Nothing that changes pixels depends on a frame counter, `os.time` or the wall clock. Water, ice glints, track frames and particle lifetimes are functions of ticks. This keeps the canvas byte-identical across runs, which `tools/hidpi_sim.sh` already requires.
- Presentation state (animation, FX, decals, lights) is advanced **in `state:tick`**, once per simulated tick, from that tick's drained events (`src/app/states/arena.lua`, where `update_fx` already runs). Several ticks can run in one frame. `draw` is a pure function of the presentation state and the world.
- Particles and variant choices use a **presentation RNG** seeded per arena load; it never touches the sim RNG.
- Consequence: for a given replay, tick, presentation seed and toggle set, the internal canvas is deterministic on one platform. This makes before/after screenshots, animation previews and render regression checks reproducible.
- Track animation advances by distance moved under input (from the tank's position delta between ticks), so a tank blocked at contact does not animate its tracks. During an ice slide (read from the tank's slide state, read-only) the tracks hold their frame, a visible skid cue.

### 7.4 Performance architecture

- Tiles via SpriteBatch into the cached terrain canvas; one atlas per category; draw calls ≤ 100 per frame (TECHNICAL_DESIGN §8); canvas switches bounded and counted.
- Particles in a fixed-size preallocated pool (no per-frame table allocation); caps per explosion and globally.
- Measured with `love.graphics.getStats()` (draw calls, canvas switches, shader switches, texture memory) and `collectgarbage("count")` deltas in a `--perf` capture mode (§12.4).

### 7.5 Purity of presentation (enforced)

- FX, animation and lights consume the drained event list and read the world. They never write it.
- **Test (not a proxy).** A read-only `__index` proxy would be vacuous in LuaJIT, because `ipairs`, `#` and `pairs` see an empty table. Instead, the test runs all eight golden replays with the full presentation pipeline (tick updates plus `draw` through a stubbed `love.graphics`) attached, and asserts three things:
  - a deep canonical serialisation of the whole world (cells, tanks, bullets, RNG state, counters) is byte-identical before and after every presentation update and every draw;
  - the checkpoint hashes equal the pure run;
  - the stub recorded draw calls for tanks, bullets and terrain, so the pipeline really looked at the world.
- `tools/check_boundaries.lua` is unchanged; a new static check forbids `src/render` from requiring sim mutators (`sim.step`, `world.*` setters). It lives in `tools/lib/render_purity.lua` (CLI `tools/check_render_purity.lua`, run by `make validate`, tested by `tests/tools/render_purity_spec.lua`).

## 8. Asset production

### 8.1 Pipeline A (default): source-defined pixel art

- **Sources live in `art/src/` at the repo root**, outside `assets/`.
  - `tools/build_love.sh` packs all of `assets/`, so sources and Blender files must stay out of it.
  - They are **data-only** Lua table literals (palette-indexed pixel rows, frame lists, anchor points), read with the non-executing `core/serialize.decode`, as the level loader does.
  - The G1 spike sources in `tools/mockup/art/` are the starting point. They are migrated, not copied blindly, and improved per §3a.
  - The palette source is `art/palette.gpl`, seeded from `docs/art/mockups/palette.gpl`.
- **`assets/` contains only shipped files.** `tools/build_sprites/`, a headless LÖVE tool like `tools/mockup` (run as `love tools/build_sprites`), renders the sources into atlases `assets/sprites/<atlas>.png`, plus quad tables `assets/sprites/<atlas>.lua` (data-only).
  - Every shipped file has its `assets/manifest.lua` and `assets/PROVENANCE.md` entry.
  - PROVENANCE also names each atlas's source files under `art/`.
- **Pixel checks run under LÖVE.** `make validate` is plain LuaJIT and cannot decode PNGs. A new `make art-check` step (in `make check`, needs `love` like the smoke) runs `love tools/build_sprites --check` headless:
  - it rebuilds every atlas in memory and compares **decoded RGBA hashes** with the committed atlases. PNG bytes are not compared, because zlib builds can differ;
  - then it applies the pixel rules of §11.1 to the decoded data.
  - `tools/check_assets.lua` (plain LuaJIT, in `make validate`) keeps the manifest, provenance, placeholder and file-name rules.
- **Review sheets:** `love tools/build_sprites --sheet` renders zoomed contact sheets (1×, 3×, 6×) of every asset, with all directions and frames, on light and dark backgrounds and on every terrain.

### 8.2 Bounded Blender MCP experiment (G1-D5, optional)

**Purpose:** find out whether a 3D-assisted workflow measurably improves **tank silhouettes, directional consistency and lighting** over hand-authored pixel maps. Nothing else is attempted in Blender.

**Bounds:**
- Subjects: at most two tanks: the player "Lancer" and one enemy archetype (Armor "Bastion", the hardest silhouette).
- Time box: one working session, at most ~1 day of agent time, including one owner look.
- Method: low-poly models built from scratch through the Blender MCP; fixed orthographic top-down camera; one fixed key light from the top-left for all four directions (the model rotates, the light does not); render at 8× (192 × 192) with flat/toon shading; downsample and quantise to the master palette with a deterministic script; then **hand-correct into Pipeline A sources**. The committed asset is always the text pixel map; the Blender render is reference material.
- Provenance: `.blend` files and render/quantise scripts are kept under `art/blender/`. They are outside `assets/`, so they are never shipped or packed into the `.love`, and they are documented in `assets/PROVENANCE.md` as sources. No downloaded models, textures, HDRIs or add-on assets.
- Setup: Blender runs on the owner's Mac with the MCP add-on connected; if it is not available, the owner gets setup instructions and the experiment is skipped rather than blocking G3 (G1-D5).

**Adoption criteria (all needed):**
1. Objective: directional consistency at least as good as the hand-authored version: ≤ 4 differing pixels per direction (§11.1.7) and fewer shading violations against the single light direction.
2. Objective: archetype distinctness at least as good as the hand-authored version (pairwise IoU, §11.1.6).
3. Subjective: the owner prefers it in a blind side-by-side at 1× and 3× (A/B labels randomised).
If the experiment does not win on all three, the hand-authored sprites ship and the experiment is recorded as tried.

### 8.3 HQ emblem as art only

The HQ is not a G3 gameplay entity. Its intact and destroyed sprites are produced and shown:
- on the review sheet and in animation previews (beacon light);
- in the showcase arena as **decor on an `X` test block** (§8.4): the block keeps its existing sim behaviour (blocks tanks and bullets, never breaks), and the emblem is drawn over it by presentation data. No HQ events, damage or game over.
(Decision G3-D2.)

### 8.4 Showcase arena (the representative gameplay scene)

- A new arena `levels/arenas/g3_showcase.lua` (arena profile, original layout drawn from scratch): every terrain type, partial brick, steel, water with shore, a forest patch over a lane, an ice field; P1 and P2 spawns; one `X` 1-tile block at the bottom centre inside a brick ring (HQ decor); up to five target dummies and one turret.
- **Enemy archetypes appear as skins on dummies** via presentation data (`config/presentation.lua`, keyed by arena name and dummy index): Basic, Fast, Power and Armor on target dummies. The turret keeps the neutral turret-emplacement asset (§5): it fires `turret_bullet_speed` (normal speed), so a Power skin would imply fast bullets it does not have. Dummies keep their G1 behaviour exactly (GAME_DESIGN §11): targets are static, count hits and are **never destroyed**; the turret fires on its period. So a dummy hit shows a hit flash and impact sparks, never an explosion, and the Armor hit-stage sprites appear only on review sheets and previews (showing them in play would imply armor gameplay). No AI, no movement added.
- It is a new level file, so it has its own `arena_id`; no existing arena, golden or smoke hash changes.
- It gets its own golden replay. The inputs come from `tools/gen_g3_replay_inputs.lua` (goal-driven, as in G2) and the checkpoints from `tools/update_goldens.lua`, and the addition is **called out in the PR**.
- It gets its own smoke expectation, alongside the existing two. `src/app/args.lua` learns the new arena name.
- `love .` keeps opening the G2 terrain arena; F6 cycles G1 → G2 → showcase (Decision G3-D3).

## 9. HUD

- Original side-panel layout (ART_DIRECTION §5): P1 panel left, P2 panel right, with slanted badges, portrait windows, power stars (bound to the existing player level, F7) and a dummy-hit tally (from `tank_hit` events); the arena name plate; frame and digits in the final style.
- Widgets for systems that do not exist yet (score, lives, enemy reserve gauge) are **designed and drawn on the review sheet and in a labelled HUD preview mode only** (fixture values, `HUD PREVIEW` label). In live play they are hidden. This keeps the HUD from implying gameplay that is not implemented (Decision G3-D4).
- Debug text (F3 overlay, `LEVEL n (F7)`, `TUNING MODIFIED`, `REPLAY SAVED`) moves into a debug strip that does not overlap the panels and can be hidden for screenshots.
- Uses the HUD space better than the spike (§3a.6): no empty rectangle larger than **40 × 40 px** inside either panel in live play, checked by a layout test.
- The F5 tuning editor, which today draws in the right panel, becomes a debug overlay that may cover the panel while it is open. It is never shown in screenshots for review.

## 10. Shaders: contracts, passes, fallbacks

### 10.1 Model assignment

- **Opus:** planning, asset integration, rendering architecture, the Lua side of the post stack, tests, evidence tooling, reviews.
- **Fable 5.2:** dedicated shader implementation and optimisation only (the GLSL of §10.3 and shader debugging), each task briefed with its contract from §10.2, the module boundaries and the test hooks. Opus reviews and verifies Fable's output before it is committed or reported.

### 10.2 Shader contract (one per pass, written before any GLSL)

Each shader has `src/render/shaders/<name>.glsl` and a Lua descriptor `src/render/shaders/<name>.lua` stating:
- inputs (textures, their sizes and DPI), outputs (target canvas, size, format), blend mode;
- uniforms with types, defaults and allowed ranges, and the toggle that disables the pass;
- the language subset: LÖVE 11.5 `effect()` entry point, GLSL 1.20 / GLSL ES 1.00 compatible (no integer bit ops, no dynamic loops with non-constant bounds, `highp` only where guaranteed), so it compiles on GL 2.1, GL 3.3+ core, GLES 2/3 and macOS's GL 4.1 over Metal;
- the expected output for the identity case (all effects at zero ⇒ output equals input, bit-exact where the maths allows);
- its cost budget (texture fetches per pixel, resolution it runs at).

### 10.3 Passes

| Pass | Runs at | Purpose | Default |
|---|---|---|---|
| `light_multiply` | 640 × 360 (light canvas 320 × 180 or 160 × 90, G3-D5) | Ambient + light sprites. Lit colours stay on the palette through ramp lookup (below) | on |
| `bloom_threshold`, `bloom_blur` (2 passes, ¼ and ⅛), `bloom_add` | ¼ / ⅛ of 640 × 360 | Capped bloom on bright light sprites, projectiles and explosions only | on (capped) |
| `composite` | 640 × 360 | World × light + bloom; identity when both are off | on |
| `crt` | screen resolution after the integer upscale | Scanlines, mask, mild curvature | **off** |

**Palette-ramp lighting (method).**
- **Input.** Before lighting, the world canvas contains only exact palette colours: nearest filtering, opaque sprites and no blending.
- **Index lookup.** The shader recovers each pixel's palette index with a constant-bound loop over a 48 × 1 palette texture. A constant bound is allowed in GLSL ES 1.00, and no 3D texture is needed.
- **Ramp lookup.** The shader reads the lit colour from a 2D LUT texture: 48 columns (palette index) × N rows (light level, about 8), built by `love tools/build_sprites` from the palette ramps.
- **Identity.** At the neutral light level each LUT entry is the palette colour itself, so the pass is bit-exact (tested).
- **Bloom** is the only pass that adds off-palette colours. It is capped and can be switched off, and the frames with bloom off are palette-pure (tested).
- **Cost.** 48 fetches per pixel at 640 × 360 is about 11 M fetches per frame. If the Mac measurement says this is too costly, the fallback is an index canvas: sprites are drawn with their index in one channel. That is an implementation detail inside the same contract.

### 10.4 Fallback chain

0. **Where post-FX land.** The light, bloom and composite passes and the HUD all end in `screen.canvas`, the final 640 × 360 internal canvas. The smoke compares that canvas with the backbuffer (`src/app/app.lua` `smoke_report`), so post-FX and the HUD stay inside the pixel-perfect check. CRT runs after the upscale, so the smoke and hidpi-sim force it off (`--crt=off`). `tools/hidpi_sim.sh --mutations` gains one mutation per new canvas (light, bloom, HUD) to prove that the DPI checks catch each one.
1. At startup every shader is compiled under `pcall(love.graphics.newShader, …)`; failures are logged with the GLSL error and the pass is disabled.
2. If the light or composite pass fails, the post stack falls back to a plain blit (the unlit, shader-off frame, which is a complete, readable image by design).
3. Each pass can be toggled at runtime (debug keys) and from the CLI (`--post=off`, `--bloom=off`, `--lights=off`, `--crt=on`), and the reduced-flash option clamps flash and bloom intensity (ART_DIRECTION §2.6).
4. The shader-off frame is the reference for pixel-perfect checks and for the cell-accurate render check.

### 10.5 GPU compatibility and validation

- Sandbox: every shader is validated with `love.graphics.validateShader` in both desktop GL and GLES modes, compiled and run under Mesa llvmpipe (GL 4.5); identity tests and golden-frame checks for the shader path (with tolerance, §12.2). This is **sandbox evidence**.
- Native: the owner's MacBook Pro M3 Pro. Its G2 smoke recorded the renderer as `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro`, and G3 records `love.graphics.getRendererInfo()` again. On the Mac: compile, visual check, performance (§12.4). Windows and Linux GPUs are not tested in G3 (G9).

## 11. Art approval gates

### 11.1 Measurable technical criteria (automated, in `make check` where possible)

1. Every shipped pixel in the master palette (≤ 48 colours); alpha only 0 or 255; sizes on the grid (`check_assets`).
2. Sprite dimensions per §5; 4 directions and all frames present for every tank; atlases rebuilt byte-identically from sources.
3. **Outline rule** (gameplay sprites only: tanks, dummies, bullets, HQ emblem). Every opaque pixel that borders transparency is from the outline set (the dark ramp), in every direction and frame. Effects and UI are exempt.
4. **Faction hue reservation** (terrain only, as ART_DIRECTION §2.2 says). No terrain colour falls in a reserved hue band (P1 gold, P2 teal, enemy grey-steel accents, power-up red, armour ramp) with HSV saturation ≥ 0.45. Effects are exempt: warm muzzle flashes are required by §4.
5. **Bullet readability** (superseded by C1, §18.1). The projectile is a bright core inside a dark outline. The **complete silhouette** is tested against representative terrain patches, shader-off and shader-on; no single core colour has to reach 4.5 : 1 against every terrain colour.
6. **Silhouette distinctness** across the **five** tank designs: Lancer (P1 and P2 share it), Basic, Fast, Power and Armor. The pairwise IoU of the opaque masks, in the same direction, is **≤ 0.80** for every pair.
7. **Directional consistency.** For each design, each direction's mask equals the mask of the up direction rotated, within **≤ 4 differing pixels**. Shading follows the single top-left light in all four directions; this is checked on the review sheet, with a mean-luminance gradient test along the light axis.
8. Partial destruction: the cell-accurate render check matches `w.cells` exactly at every checkpoint (§13.3).
9. **VFX rules.**
   - Particles never draw over the HUD (pass order).
   - An effect never fully covers a bullet for more than 2 consecutive frames. A per-tick coverage probe over the replays checks this. Bullets concealed by forest are excluded, since that concealment is a rule.
   - Particle counts stay within their caps.
10. Pixel-perfect: smoke at every size passes with post on and with post off; hidpi-sim 8/8 (SIMULATED); the DPI audit covers the new canvases; no sub-pixel positions and no rotation or scale on gameplay sprites (asserted through the stubbed `love.graphics`).
11. Performance: within the budgets of §12.4 on the owner's Mac.

### 11.2 Subjective visual criteria (owner)

Scored by the owner per round on a short rubric (pass / needs work), at 1× native-scale screenshots and at 3× and 4× on a real display:
1. Tank silhouettes are distinct and readable at a glance (§3a.1), turrets and tracks are convincing (§3a.2).
2. The eagle emblem is clear at 24 px and clearly original (§3a.3).
3. Foliage is not repetitive and the edge hint is fair (§3a.4).
4. Effects feel convincing and restrained (§3a.5); lighting and bloom support readability rather than fight it.
5. The HUD uses its space well and reads as a polished arcade HUD (§3a.6).
6. Palette, light direction and shape language are consistent; the whole reads as one premium 16/32-bit-era game (ART_DIRECTION §1).
7. Nothing looks derived from the reference games (§5).

### 11.3 Bounded art iteration

| Round | Content | Deliverable | Owner outcome |
|---|---|---|---|
| R1 | Tanks (6 designs × 4 directions × frames), HQ emblem, Blender A/B (if run) | Review sheets 1×/3×/6×, animation previews, A/B sheet | pass / numbered change list |
| R2 | Terrain set incl. partial destruction, water/ice/forest animation, effects, HUD | Scene screenshots (shader-off), previews, HUD sheet | pass / change list |
| R3 | Full slice: lighting, bloom, final polish in the showcase arena | The full evidence set (§12) | **approval** or a final change list |

- Each round's feedback becomes a numbered change list; the next round addresses exactly that list.
- At most **one fix pass per round** and **three rounds**. If hero sprites (tanks, HQ) still fail after R3's fix pass, work stops and the owner decides: accept with noted limits, a bounded extra round, or commissioning hero sprites (Pipeline B, ART_DIRECTION §7). The agent never silently loops.
- G3 cannot close without the owner's **explicit approval of the visual vertical slice**, recorded in `docs/acceptance/G3-macos.md`.

## 12. Evidence

### 12.1 Screenshots

- Native-scale canvas PNGs (640 × 360) of the showcase, terrain and G1 arenas at fixed replay ticks, shader-off and shader-on.
- Integer-scaled **1080p (3×)** and **1440p (4×)** window captures from the real app, checked pixel-perfect by the smoke. `--window` is in logical pixels:
  - **Sandbox (DPI 1):** `--window=1920x1080` and `--window=2560x1440`. The capture runs use an Xvfb screen of at least 2560 × 1440 (`tools/smoke.sh` uses 1920 × 1080 today).
  - **Mac (Retina, DPI 2):** logical `960x540` gives a physical 1920 × 1080 at 3×, and logical `1280x720` gives a physical 2560 × 1440 at 4×. The reported physical size and scale prove which one ran.
- **Before/after:** the G2 PLACEHOLDER rendering and the G3 rendering at the same replay tick, side by side. G3 replaces the G2 renderer, so the "before" image is produced from a `git worktree` of `86660ad` (G2 merged) running the same replay to the same tick, and the "after" image from the G3 build. The tool records both commits.
- **Shader-off versus shader-on** at the same frame, side by side.
- Sandbox screenshots are labelled sandbox (llvmpipe); the owner's native captures are labelled native.

### 12.2 Render regression

- The shader-off canvas at fixed ticks of the golden replays is reproducible on one platform; its pixel-index data is compared with committed render expectations (hashes, regenerated only by an explicit tool and called out, like goldens). Native vs sandbox may differ only by palette rounding (G1 precedent: 1/255).
- Shader-on frames are compared with a tolerance (max per-channel delta and changed-pixel ratio), because GPU float paths differ.

### 12.3 Animation previews

- `tools/anim_preview.lua` renders frame sequences of tanks (tracks, 4 directions), water, ice glints, muzzle flash, impacts, explosion, respawn and the HQ beacon, as contact sheets (PNG) and as animated PNG (APNG, assembled in Lua from LÖVE-encoded frames; no new dependency). Viewable in a browser or Quick Look.

### 12.4 Performance (owner's MacBook Pro M3 Pro, native)

`love . --perf=<ticks> --arena=g3_showcase --window=WxH` replays a stress script (all players firing, turret, repeated explosions, maximum particles and lights) and writes a summary: frame time p50 / p95 / p99 / max, CPU time in update and draw, draw calls, canvas and shader switches, texture memory, Lua memory growth.

LÖVE 11.5 has no GPU timers, so the metrics are CPU-side and frame-pacing ones.

Budgets (Decision G3-D7, approved with the adjustments of C7, §18.7):
- **Missed vsyncs:** a frame interval longer than 1.5 × the refresh interval counts as missed. At most 0.1 % missed over the stress run with vsync on, at 1080p and 1440p, with all effects on. The 60 Hz simulation never drops a tick (the accumulator never clamps).
- **CPU time:** update p95 ≤ 2 ms and draw (command submission) p95 ≤ 4 ms. Draw calls ≤ 100 per frame, and canvas switches ≤ 12. (One narrow owner exception for G3 closure, for one native measurement only: §18.16. The budget itself is unchanged.)
- **Headroom:** a vsync-off run of the same script reports mean and p99 frame time, as GPU-bound headroom. Mean ≥ 240 fps at 1440p with all effects on is an **optimisation target, not a release blocker** (C7).
- **Memory:** in steady state Lua memory does not grow (pool-based FX), and texture memory is reported.
- **Soak:** 10 minutes in the showcase arena with no memory growth and no frame interval > 50 ms.
- Measured with post off and on. On 120 Hz ProMotion the simulation stays at 60 Hz.
Sandbox performance numbers (llvmpipe) are recorded only as structural counts (draw calls, allocations), never as performance evidence.

### 12.5 Pixel-perfect and HiDPI regression

`make check` keeps the smoke (all sizes, both existing arenas plus the showcase, post on and off) and the SIMULATED HiDPI harness; the native checklist repeats the smoke at 800x600, 1024x640 and 1280x720 and adds the 1080p/1440p captures. Simulated fractional DPI is never described as native fractional-DPI testing.

## 13. Tests (they must prove the visuals work)

1. **Unit:** atlas/quad tables, palette and LUT data, mask selection for brick/steel/water/forest edges, animation clock (track phase from distance, blocked tank does not animate), particle pool (caps, reuse, no allocation), light sprite placement, HUD layout fits the panels, shader descriptors (uniform ranges, toggles).
2. **Scenario (driving the sim with InputFrames):** a shot into brick → `terrain_destroyed` → debris particles spawn at those cells' pixel positions, capped; a level-3 shot into steel → sparks at the steel plate; a dummy hit → hit flash and sparks, no explosion (dummies are never destroyed); a player hit by the turret → explosion, smoke and scorch decal at that tank's pixel box, then the respawn effect at the spawn on `tank_respawn`; the turret's shot through forest → bullet hidden under canopy, edge hint drawn; a tank sliding on ice → the track frame holds while the position changes; a tank blocked at contact → no track animation.
3. **Cell-accurate render check (real app):** `--render-check` mode replays a golden in the real LÖVE app, under Xvfb in the sandbox and natively on the Mac.
   - At each checkpoint it reads the terrain canvas and classifies each 6 × 6 cell by its palette signature (§6). The classification must equal `w.cells` exactly.
   - It is run for the terrain, showcase and brick-demolition replays.
   - **Forest concealment, shader-on:** with all effects on, the pixels around a bullet hidden under canopy are identical whether or not the bullet exists (§7.2).
4. **Purity:** §7.5 (eight goldens with the full presentation attached give identical hashes; read-only world).
5. **Pixel-perfect and DPI:**
   - Smoke runs all three arenas at every size with post on (CRT off), and post off at one size per platform (800x600). Today's 8 sandbox runs become 12 + 3.
   - hidpi-sim runs as today, plus the new mutations.
   - `check_dpi` covers every new canvas and font.
   - A stub asserts integer draw coordinates and no rotation or scale on gameplay sprites.
6. **Shaders:** compile and `validateShader` in GL and GLES modes; identity tests; fallback tests (a deliberately broken shader source disables its pass and the frame falls back to the blit, smoke still OK).
7. **Assets:** `check_assets` rules (§11.1 1–7) on every atlas; rebuild-is-identical.
8. **Mutation proof:** a G3 mutation set like G2's, where each mutation must be detected by a test. Examples:
   - a destroyed cell still drawn as brick;
   - forest drawn under tanks;
   - the HUD drawn before post;
   - a light emitted under forest;
   - a light canvas created at the display DPI;
   - a sub-pixel sprite position;
   - a palette-violating pixel;
   - a particle cap removed;
   - the animation clock reading the wall clock.

## 14. Owner acceptance criteria

**Automated** (sandbox and native): `make check` green with §13; the eight existing goldens unchanged and verifying; both existing smoke expectations unchanged plus the showcase expectation; the sim diff guard (§4.1) empty; the evidence package from a clean HEAD.

**Native** (`docs/acceptance/G3-macos.md`, owner's MacBook Pro M3 Pro):
1. Native smoke and the 1080p/1440p captures pixel-perfect.
2. Visual review on a real display at 3× and 4× (and the built-in Retina display), shader-on and shader-off.
3. Performance within budget (§12.4), 10-minute soak.
4. Effects toggles and the reduced-flash option work; the fallback path (post off) is complete and readable.
5. Gameplay feel unchanged (no extra playtest needed unless something feels different).
6. **Owner art approval of the visual vertical slice** (§11.3).

## 15. Work order

1. Contract updates before code: TECHNICAL_DESIGN §8 (pass graph, light canvas size, shader contracts, fallback), §10 (G3 test layers); ART_DIRECTION §3 (status notes only, no rule changes without approval).
2. Asset pipeline: the `art/src` format, `love tools/build_sprites` (build, `--check`, `--sheet`), the palette and LUT, `check_assets` extensions, `make art-check`, and migration of the spike sources.
3. Rendering architecture with shader-off output: atlas, terrain view with masks and dirty updates, sprites, animation clock, FX pool, HUD skeleton; purity and cell-accurate tests.
4. Hand-authored tanks and HQ first (Pipeline A, ART_DIRECTION §3a), self-checked against §11.1. Then the bounded Blender experiment on the two subjects (§8.2), if G3-D8 says go. Then **R1**: the owner sees the hand-authored set plus the blind A/B. Then the fix pass.
5. Terrain, effects, HUD → **R2** → fix pass.
6. Shaders (Fable 5.2 per contract; Opus integration and review): light, bloom, composite, CRT, fallbacks, validation.
7. Showcase arena, its golden and smoke expectation; evidence tooling (screenshots, comparisons, previews, `--perf`).
8. **R3** full slice; mutation check; docs; evidence package; Draft PR; native checklist; owner art approval.

## 16. Owner decisions

| ID | Decision | Recommendation |
|---|---|---|
| G3-D1 | Asset sources: data-only text pixel maps in `art/src/` (outside the shipped `assets/`) + a deterministic builder; committed atlases with a decoded-RGBA rebuild check under LÖVE; palette at `art/palette.gpl` | Approve |
| G3-D2 | HQ emblem as art only, shown on review sheets and as decor on an `X` block in the showcase arena (no HQ gameplay) | Approve |
| G3-D3 | New showcase arena `g3_showcase` with enemy archetype skins on existing dummies; its own golden and smoke expectation; F6 cycles three arenas | Approve |
| G3-D4 | HUD widgets for not-yet-existing systems only in a labelled preview mode, hidden in live play | Approve |
| G3-D5 | Lighting: light canvas at 320 × 180 (alternative 160 × 90, cheaper, blockier), multiplied, with palette-ramp quantisation through a LUT | Approve 320 × 180 with LUT quantisation |
| G3-D6 | Bloom on by default (capped), CRT off by default; reduced-flash clamps both | Approve |
| G3-D7 | Performance budgets in §12.4 | Approve or adjust the numbers |
| G3-D8 | Blender MCP experiment as bounded in §8.2 (go / skip) | Go, bounded; skip without blocking if Blender is not available |
| G3-D9 | Track marks and screen shake stay out of G3 | Approve (defer) |
| G3-D10 | Art iteration bound: 3 rounds, one fix pass each, then an owner decision (§11.3) | Approve |
| G3-D11 | Numeric thresholds in §11.1 and §9: bullet contrast ≥ 4.5 : 1, silhouette IoU ≤ 0.80, directional difference ≤ 4 px, reserved-hue saturation ≥ 0.45, HUD empty area ≤ 40 × 40 px | Approve, or adjust before R1 |
| G3-D12 | The HUD module lives in `src/ui/hud.lua` (TECHNICAL_DESIGN §4), with the render dependency rules | Approve |

## 17. Risks

| Risk | Mitigation |
|---|---|
| Hero sprites (tanks, HQ) fall short of commercial quality with Pipeline A | Early R1 on hero sprites; bounded Blender experiment; explicit owner fallback to Pipeline B after R3 |
| Lighting/bloom blur the pixel art or reduce readability | Restrained defaults, LUT quantisation to palette ramps, bloom caps, shader-off reference always complete; owner rubric item 4 |
| Shader portability (GL 2.1 / GLES / GL 4.1 over Metal) | Contract-limited GLSL, `validateShader` in both modes, compile fallback chain; native check on the Mac; other GPUs deferred to G9 (stated) |
| Software-GL sandbox ≠ real GPU | Sandbox evidence labelled; native visual and performance checks by the owner |
| Presentation accidentally changes gameplay | Read-only world in tests, hash identity with presentation attached, sim diff guard, unchanged goldens and smoke hashes |
| Stale terrain pixels after destruction | Dirty-cell updates plus a cells-hash rebuild, cell-accurate render check |
| Endless art iteration | Three bounded rounds with numbered change lists and an owner decision point |
| Scope creep into G4/G5 (enemies, HQ, power-ups) | Skins on dummies only; HQ as decor; preview-only HUD widgets; out-of-scope table |
| IP drift towards the reference look | ART_DIRECTION §5 checklist on every review sheet; no reference images in the repo or the pipeline |
| AI-content disclosure | Provenance records the AI/Blender authorship of every asset; the Steam disclosure stays a G9 task |

## 18. Owner approval and binding clarifications (2026-11-28)

Independent review of this plan at `7cd1739`: **PASS with bounded clarifications.** The G2 closure and the PR #4 merge at `86660ad73bdb64b189373d260b91b85888f5cc64` were independently confirmed.

**Owner decisions:** G3-D1 … G3-D12 are **approved**, with these notes:

| ID | Owner note |
|---|---|
| D1 | `art/src/` and `art/palette.gpl` outside the shipped `assets/`. ART_DIRECTION §3 and §7 are updated to the new paths. |
| D2 | Original HQ emblem as presentation-only decor. |
| D3 | Showcase arena with its new golden, smoke expectation and F6 integration. |
| D4 | Preview-only widgets for future gameplay systems. |
| D5 | 320 × 180 light canvas and palette-ramp LUT. |
| D6 | Capped bloom on by default, CRT off by default. |
| D7 | Performance budgets as adjusted in C7. |
| D8 | **GO** for the bounded Blender MCP experiment (§8.2). |
| D9 | Track marks and screen shake deferred. |
| D10 | Three art rounds, one fix pass per round, explicit owner decisions. |
| D11 | Technical visual thresholds, with the readability clarification C1. |
| D12 | `src/ui/hud.lua` with its dependency boundaries. |

The clarifications below are part of the approved contract. Where they differ from §1–§17, **this section wins**.

### 18.1 C1 — Readability and art metrics

- Projectiles reach readability against both dark asphalt and bright ice through a **bright core and a dark outline**. No single core colour is required to reach 4.5 : 1 against every possible terrain colour.
- The test checks the **complete projectile silhouette** (outline plus core, as rendered) against representative terrain patches: every asphalt variant, brick (intact and chipped), steel, every water frame, ice (with and without a glint), the forest edge band and a scorch decal. It runs on shader-off frames and on shader-on output. Per patch, the silhouette passes when the core-to-outline contrast is ≥ 7 : 1 and at least one of the two silhouette tones has a WCAG contrast of ≥ 4.5 : 1 against the patch's median luminance. These numbers are recorded with the R2 projectile art and may be tuned by the owner before R2 is accepted.
- The silhouette IoU (≤ 0.80) and directional consistency (≤ 4 differing pixels) targets are retained. **Objective checks support, but never replace, subjective owner art approval.**
- The HUD empty-space metric (§9) is **advisory**. Art quality and readability are never sacrificed merely to satisfy it; a deviation is reported with the HUD sheet for the owner to judge.

### 18.2 C2 — Lighting and palette correctness

**Graphics state.** `t.gammacorrect` stays `false` (the LÖVE default; `conf.lua` does not enable it), so no canvas or texture is sRGB-decoded, and shaders do no gamma conversion: 8-bit colour values are treated as data. Every canvas below is created with `dpiscale = 1`, filter `nearest`/`nearest`, no mipmaps and wrap `clamp`. Every image is loaded with `dpiscale = 1` and nearest filtering. `tools/check_dpi.lua` covers all of them.

| Canvas | Size | Format | Contents | Blend mode when written |
|---|---|---|---|---|
| `terrain` | 312 × 312 | `rgba8` | Static terrain cache (§6, C4); palette-pure, opaque | `replace` |
| `world` | 640 × 360 | `rgba8` | The unlit scene: background, terrain cache, animated terrain, decals, tanks, bullets, forest canopy and palette-pure particles. **Every pixel is an exact master-palette colour with alpha 255** | `alpha`, with sprite alpha ∈ {0, 255} and colour (1, 1, 1, 1), which reproduces the texel exactly |
| `shade` | 640 × 360 | `r8` (`rgba8`, R channel only, where `r8` is not a supported canvas format) | Drop-shadow mask: value `k/255` darkens by `k` ramp steps (`k` ∈ {0, 1, 2}) | `lighten` (max) |
| `light` | 320 × 180 | `rgba8` | R = light-level offset from light sprites; cleared to the ambient offset | `add` |
| `emissive` | 160 × 90 | `rgba8` | The **only** bloom source: explicitly flagged emissive sprites (projectile cores, muzzle flashes, explosion cores, the HQ beacon). It is never derived from the world canvas, so bright terrain pixels never bloom | `add` |
| `bloom_a`, `bloom_b` | 160 × 90, 80 × 45 | `rgba8` | Blur ping-pong | `replace` |
| `screen.canvas` | 640 × 360 | `rgba8` | The final internal frame checked by the smoke | composite `replace`, bloom `add` (capped), HUD `alpha` |

**Where lighting is applied: exactly once, in the composite pass.** The composite shader reads `world` (palette-index lookup), `shade` and `light` and writes `LUT[index, level]` into `screen.canvas` with blend mode `replace`. Nothing else ever applies light: the `light` canvas is never drawn with a `multiply` blend onto any canvas, and `world` reaches `screen.canvas` only through the composite pass (shader-on) or the plain blit (shader-off), never both in one frame. A stubbed-graphics test asserts one composite draw per frame and no `multiply` blend mode in the frame.

**Level arithmetic.** The LUT has N = 8 rows; row 3 is neutral (the palette colour itself), rows 0–2 are darker steps (shade, ambient) and rows 4–7 brighter ones. `level = clamp(3 + light_offset − shade_steps, 0, 7)`, where `light_offset = floor(R × 255 / 32) − 4` from the nearest-sampled light texel, and no rows are interpolated. Each light texel covers 2 × 2 world pixels by design.

**Palette validity before lookup.** Every colour in `world` is a valid palette colour before the lookup. Shadows, particles, smoke and other effects respect this contract:
- **Shadows** go into the `shade` mask (shader-on). With post off they are drawn into `world` as a checkerboard of `void` pixels, so the shader-off frame stays palette-pure. Never both.
- **Particles, debris and smoke** are opaque palette pixels. Translucency is expressed through ordered dither, never through alpha blending.
- Anything that needs true translucency or additive glow goes to `emissive` (bloom) or to a pass that is separately specified and approved before use. Bloom is the only off-palette contribution, added after the composite.

A real-app check reads back `world` at checkpoints and asserts every pixel is a palette colour.

**Neutral-light identity on real canvases.** With the ambient offset neutral, no light sprites, an empty `shade` and bloom off, the composite output read back from `screen.canvas` equals `world` byte for byte. This runs in the real LÖVE app (sandbox Xvfb and the Mac), not only in a unit test.

### 18.3 C3 — Forest concealment across all presentation passes

- **Classification, every tick**, per presentation source (tank, bullet, muzzle flash, trail, particle emitter, persistent light): `hidden` if every destruction cell its pixel box overlaps is forest canopy; `partial` if some are; `visible` otherwise. It is computed on the CPU from `w.cells`, before the light, emissive and bloom passes.
- **Hidden sources** contribute nothing above the canopy: no sprite above the forest layer, no projectile trail, no muzzle flash, no particles above the canopy (their particles are drawn only in the below-canopy layer), **no light sprite and no emissive (bloom) sprite**.
- **Partial sources** draw their light and emissive sprites, but masked by a canopy stencil, so no canopy pixel receives light or bloom from them.
- **Persistent effects** (explosion light and smoke, scorch, respawn) are re-classified at their own position every tick, never frozen at spawn time.
- **Edge hints** stay fair: the canopy's see-through edge band may show a sprite, but the classification ignores the band's holes, so lighting never reveals more than the band does.
- **No new visibility gameplay system.** Concealment stays presentation-only (G2-D5).
- **Tests:** fully hidden and partially concealed tanks and bullets, entering the forest, leaving it, and a persistent effect that outlives its source. The shader-on real-app test asserts that the pixels around a hidden bullet or tank are identical whether or not the entity exists, in `screen.canvas` and in `light` and `emissive`.

### 18.4 C4 — Terrain cache correctness

- **Invalidation.** On `terrain_destroyed`, the dirty set is every destroyed cell plus every neighbour whose edge, chip, bevel, shore or decal mask depends on it: the full 8-neighbourhood (Chebyshev radius 1) of each destroyed cell. Steel expands to its whole 2 × 2 plate plus that plate's neighbourhood. The dirty region is redrawn completely (ground first, then terrain) under a scissor.
- **Every valid surviving configuration** is handled: all 16 four-neighbour masks for brick (× every pattern phase), every steel plate neighbourhood, and every water shore mask. Each combination is tested against the mask table.
- **The real-app render check** classifies a dedicated **classification frame**: the terrain cache, plus the animated water layer at that tick, plus the forest canopy, with no entities, decals, shadows, particles or lights. It classifies each 6 × 6 cell into ground, brick, steel, water, ice, forest or block and requires an exact match with `w.cells`, so it never relies on the final composite.
- **Tests:** missed-event recovery (an event is deliberately dropped; the cells-hash check triggers a full rebuild and the render check passes) and arena switching (F6 through all arenas, the render check passes after each switch).

### 18.5 C5 — Shader validation and fallbacks

- A fallback is a **safety mechanism, not a way to pass shader-on acceptance**. Normal shader-on runs (smoke with post on, render checks, captures) assert that every requested pass **compiled and executed** in the frame: the post stack reports the passes it executed, and any fallback in a shader-on run is a failure.
- **Fallback tests are separate and explicitly induced** through a debug-only fault flag that substitutes an invalid shader source for one named pass. They assert that the pass is disabled, the error is logged, and the frame equals the shader-off reference.
- **Numerical tolerances, defined before any baseline is accepted:**
  - identity cases (neutral light, all effects at zero): exact, Δ = 0;
  - shader-on render regression on one platform: max per-channel |Δ| ≤ 2/255 and ≤ 0.5 % of pixels differing;
  - native versus sandbox shader-on: max per-channel |Δ| ≤ 8/255 and ≤ 2 % of pixels differing;
  - shader-off: palette-index identical (native may differ from the sandbox only by 1/255 palette rounding, the G1 precedent).
  The owner may tighten these before the R3 baseline is accepted.
- **Independent controls** for light, bloom, CRT and flash, as debug keys and CLI flags (`--lights=on|off`, `--bloom=on|off`, `--crt=on|off`, `--flash=full|reduced`). The reduced-flash accessibility mode clamps full-bright flash frames and halves the bloom cap.

### 18.6 C6 — Reproducible visual evidence

- **Before/after with G2** uses only the shared G1 and G2 arenas, with identical replay inputs and identical ticks: "before" from a worktree at `86660ad`, "after" from the G3 build. The new G3 arena is never opened with the old G2 app.
- **Atlas rebuild** is verified by **decoded RGBA equality**, never by compressed PNG byte equality, and the generated **quad metadata** (names, rectangles, anchors, frame lists) is verified as well as the atlas pixels.
- **Package check:** the built `.love` must contain every required runtime asset and shader, and must exclude `art/` sources, Blender files (`*.blend`, `art/blender/`) and other tool-only files.
- **Smoke matrix:** all three arenas at every supported smoke size with post on; post off at least at one size per platform; both modes at native 1080p and 1440p review captures.

### 18.7 C7 — Performance budgets

Kept: deterministic 60 Hz simulation; stable 60 FPS rendering; 120 FPS on ProMotion as a target; update p95 ≤ 2 ms; draw submission p95 ≤ 4 ms; draw calls ≤ 100; canvas switches ≤ 12; controlled stress-run missed-vsync rate ≤ 0.1 %; a 10-minute soak.

- ≥ 240 FPS uncapped at 1440p is an **optimisation target, not a hard release blocker**.
- Reports state the actual refresh behaviour, the warm-up, the sample size and the measurement limitations.
- CPU **submission** time is never called GPU execution time (LÖVE 11.5 has no GPU timers).
- Retained memory is evaluated **after a controlled GC** (`collectgarbage("collect")` twice) at the start and end of the soak. Tolerance: Lua heap growth ≤ 256 KiB and texture memory unchanged.

### 18.8 C8 — Presentation purity and the protected baseline

- The protected G2 baseline is pinned to `86660ad73bdb64b189373d260b91b85888f5cc64`. Diff guards and before/after captures use this SHA, never only a moving `main`.
- Presentation must not mutate the actual world state, the sim RNG or the event stream. The purity test serialises the world (cells, tanks, bullets, sim RNG state, counters, tick) and the drained events before and after every presentation update and draw.
- **Derived renderer caches** (terrain canvas, animation state, FX pool, presentation RNG) live only in presentation state, never on the world table, and are distinguished from authoritative state in the code and in tests.
- All **eight existing golden files stay byte-for-byte identical**, all approved tuning stays, and both existing smoke expectations (`tools/lib/smoke_expect.sh`) and the simulation expectations stay unchanged. The only golden addition is the approved showcase golden.

### 18.9 Model assignments and limits

- **Opus:** architecture, source-defined pixel art, asset integration, Blender MCP work, the rendering pipeline, animation and FX, HUD, tests and evidence.
- **Fable 5.2:** dedicated GLSL implementation, palette-ramp lighting, bloom, composite, CRT, shader debugging and optimisation. **Opus reviews and validates all Fable output.**
- If Fable or Blender MCP is unavailable, the limitation is reported truthfully. Models are never silently substituted, and experiments are never reported as done when they were not.

### 18.10 Art rounds (mandatory owner gates) and execution

| Round | Content |
|---|---|
| **R1** Hero assets | Player tanks; the four enemy archetype designs; four-direction consistency; track animations; the original HQ emblem; the bounded Blender MCP A/B experiment on Lancer and Bastion; native-size and enlarged review sheets; animation previews; originality and technical quality checks |
| **R2** Environment, effects, HUD | Final-quality Classic terrain; partial destruction; water, ice and forest; explosions, debris, smoke, sparks and respawn effects; arcade HUD; a complete shader-off gameplay scene |
| **R3** Final visual vertical slice | Lighting and bloom; the showcase scene; final polish; native visual review; performance and regression evidence |

- Work stops for owner feedback at each round and **never proceeds automatically** to the next one. R2 starts only after R1's explicit owner approval.
- **A technically passing but visually mediocre asset set is not accepted.**
- Fast Track: `g3/visual-slice` from the verified merged G2 `main`; contract amendments and owner decisions recorded before implementation (this section); one Draft PR opened early, after the initial technical checks, and kept through all three rounds; no change to gameplay, simulation, tuning, existing arenas or existing golden fixtures; no external asset dependency without owner approval; no G4 gameplay, CI, BMAD or unrelated infrastructure. **G3 is not merged without explicit owner authorisation.**

### 18.11 R1 independent review, owner decisions and fix pass (2026-11-28)

The independent review of R1 (Draft PR #5 at `594b58a`) accepted the technical architecture and the art direction and asked for one focused polish pass before R2. The owner approved the review and recorded these **binding decisions** before the fix pass:

| Decision | Ruling |
|---|---|
| Lancer blind A/B | **X**. The key (opened only after the choice) maps X to the **hand-authored** Lancer, which keeps shipping. |
| Bastion blind A/B | **X**. The key maps X to the **Blender** candidate. Bastion therefore ships from the Blender pipeline. This adoption follows the owner's explicit preference, which takes precedence for this asset; it does **not** claim that the §8.2 criteria were won (criterion 1 was a tie at 0/0 shading violations, criterion 2 a near tie). |
| HQ plinth | **Octagonal** (the spread wings do not fit a hexagon at 24 px). The art contract is amended: ART_DIRECTION §5 and §5 of this plan now name an octagonal plinth. |
| Art corrections R1-01..R1-07 | Approved (Lancer proportions/barrel/brake; Sentinel turret, hatch, panels; Wasp bonnet/cab/arches/engine; Hammer heavier gun and rear turret; Bastion segmented skirts and structural + luminance hit stages; asymmetric destroyed HQ with emblem fragments; emplacement barrel, mount and base). The training target is kept. |
| Technical corrections T1..T3 | Approved: T1 the §7.5 static render-purity check with positive and negative tests; T2 correctly named and automatically verified 640 × 360 canvas and 1920 × 1080 window captures; T3 IoU ≤ 0.80 stays the target, no silhouette is distorted only for the metric, any exception needs explicit owner approval with visual comparisons, and validation is never silently relaxed. |

Consequences for the pipeline (amending §8.2 for Bastion only):
- `art/src/units/bastion.lua` is a source of kind `blender`: it names the generated data file `art/blender/out/bastion.lua` (material + tone grids per hit stage, direction and track frame, written by `art/blender/bastion.py` through the Blender MCP) and the palette ramps per stage. `tools/lib/artbuild.lua` maps the grids onto the ramps and adds the standard outline; every §11.1 art rule applies unchanged. Blender stays a source tool only: the build, the runtime and the `.love` never need it.
- The Bastion model is the A/B model with **segmented skirts** (three plates per side on a dark rail). Its hit stages differ **structurally** in the model (plates torn off or hanging, a dent, scorch, the left applique blown off, a crack across the turret roof) and in **luminance** (the armour ramp darkens one step per stage); the silhouette is the same in every stage.
- Tones are quantised with deterministic 1D k-means per material (cuts between clusters), not plain quantiles, so a flat roof cannot flicker between two tones (the "noise" seen in the A/B candidate). The hull has a lower albedo than the turret in the shading pass so the flat turret roof separates from the flat deck.
- The R1 A/B data is preserved unchanged in `art/blender/ab-r1/`; the blind sheets and the key stay in `docs/art/g3-r1/` as the record.
- No threshold was relaxed in the fix pass; the worst pairwise IoU after it is 0.784 (§11.1.6 limit 0.80).


### 18.12 R1 final approval and R2 authorisation (2026-11-29)

An independent review of Draft PR #5 at `2ee6ec38b55f030c8916ff635cb04a4b79702d0c` returned **PASS**. The owner grants **final R1 art approval** and authorises **R2**.

| Decision | Ruling |
|---|---|
| R1-01 … R1-07, T1 … T3 | Accepted |
| Lancer | Hand-authored production asset |
| Bastion | Blender-derived production asset; its violet armour palette is **kept** |
| Hammer | Its distinctive muzzle brake is **kept** |
| HQ | Octagonal plinth and asymmetric destroyed variant accepted |
| Emplacement, training target | Accepted |
| IoU threshold | Unchanged (≤ 0.80) |
| R1 iteration | **Closed.** No further R1 iteration |

**Hero asset baseline frozen.** The accepted `units` atlas is the R1 baseline: decoded RGBA sha256 `31473cca6e45dc99e9a0b349fc18658648061d889427199bca4c9e27a1e20aee` (256 × 304, 115 images). `art/src/atlases.lua` records this hash as `frozen_rgba_sha256`, and `make art-check` fails if the rebuilt atlas differs from it. Changing a hero sprite now needs an explicit owner decision and a new recorded hash.

**R2 scope (owner, binding):** final-quality Classic terrain (asphalt, brick with continuous mortar and chipped or exposed damage, steel, a distinct X block, animated water with shores and foam, a varied forest canopy with fair edge hints, ice with animated highlights) that represents every simulation cell, including partial destruction; original pixel-art effects (projectiles, trails, muzzle flashes, brick debris, steel sparks, cancel flashes, multi-stage tank explosions, smoke and scorch decals, respawn); the production arcade HUD with preview-only widgets for future systems; the complete shader-off rendering architecture (terrain cache, dirty-neighbour updates, missed-event recovery), real-app cell-accurate checks, purity checks over the new pipeline, particle caps, a tick-only presentation clock, forest concealment and an independent flash control. **Opus implements all of R2.** GLSL lighting, bloom, CRT and Fable 5.2 shader work stay in R3. No G4 gameplay, CI, BMAD, unrelated infrastructure or merge. Work stops at the R2 art review gate.

**R2 implementation record (2026-11-29; details in `docs/art/g3-r2/README.md`).**
- **Assets.** Terrain, effects and HUD art are source-defined procedural pixel art: data-only `genset` sources (`art/src/terrain.lua`, `fx.lua`, `ui.lua`) feed deterministic generators (`tools/lib/artgen/*.lua`), migrated from the G1 spike and improved. Atlases `terrain`, `fx`, `ui` and the runtime palette `assets/sprites/palette.lua` are rebuilt and checked by `make art-check` like `units`. The frozen `units` atlas is unchanged. Field-sized textures (ground, brick, ice, canopy; 312 × 312) are sampled per cell at the cell's absolute position, so patterns never repeat across the field or re-tile after destruction.
- **Reserved-hue rule exception (pending explicit owner approval).** R2 is the first round to build terrain. Five approved palette colours (brick1 and brick2 in the power-up red band; water1 to water3 in the enemy-steel band) violate §11.1.4 by hue angle. The rule is not relaxed. `art/src/hue_exceptions.lua` declares exactly those colours for exactly the brick and water sprites, `make art-check` prints every use as `PENDING OWNER APPROVAL`, and a stale exception is an error. If the owner rejects it, the alternative is a palette change.
- **Architecture (shader-off).** The pass graph runs in `src/render/arena_view.lua` (layers in `src/render/layout.lua`; the G2 order is kept as a subsequence). Terrain is drawn by `terrain_plan.lua` (pure masks, cell-local operations) and `terrain_view.lua` (cache and canopy canvases; dirty-cell redraw of the destroyed cells plus their 8-neighbourhood, or the whole steel plate plus its neighbourhood; missed-event recovery by comparing the drawn codes with `w.cells` every frame). Effects come from `fx.lua`: a preallocated pool of 320 particles, a 40-particle cap per explosion and 12 per destruction event, 160 decals, a presentation RNG, and the tick clock. Concealment is in `conceal.lua`: every particle is reclassified each tick, and anything not clear of forest is drawn below the canopy. There is one `replace` blit (`post.lua`), then the HUD (`src/ui/hud.lua`). Flash control: `--flash=reduced` or F10.
- **HUD.** Live widgets show only existing data: status, power stars, level and limit, shell type and loads, shots, dummy hits, hits taken, cells destroyed, accuracy, the arena plate, time and the field plate. Score, hi-score, lives, enemy reserve and stage appear only with `--hud-preview`, each tagged PREVIEW, under a `HUD PREVIEW - FIXTURE DATA` banner. The debug strip sits under the battlefield and can be hidden (F9, `--debug-hud=off`).
- **Verification.** Real-app render check: `make render-check`, part of `make check`. Smoke audit of internal canvas DPI, plus two new SIMULATED HiDPI mutations. Purity spec over the new pipeline. Static rule 5: no wall clock in presentation code. Readability test (C1). CPU classification of both arenas and partial destruction. G3 mutation check: `tools/g3_mutations.sh`.
- **Review-only input script.** No golden hits a player, so `--script=explosion` (G1 arena) drives P1 into the turret's lane. It is used for captures only: no golden, smoke expectation or gameplay change.

### 18.13 R2 independent review, owner decisions and fix pass (2026-11-29)

An independent review of Draft PR #5 at `a217676341c507d050a3defbdb5504320ea9dcb1` accepted the R2 art direction and the rendering architecture and recommended one bounded fix pass before final R2 approval. The owner approved the review and authorised **one complete R2 fix pass** (Opus). These decisions are **binding** and were recorded before implementation:

| Decision | Ruling |
|---|---|
| Reserved-hue exceptions | **Approved** for brick1 and brick2 (power-up red band; sprites `brick`, `brick_edge`, `brick_chip`, `rubble`) and water1–water3 (enemy-steel band; sprites `water`, `shore`). The exact existing scopes are preserved: no other colour, sprite or band is covered. `art/src/hue_exceptions.lua` now carries status `APPROVED`; `make art-check` rejects any exception whose status is not approved, a stale exception is still an error, and every other reserved-hue use still fails. The 48-colour master palette is unchanged. The §11.1.4 rule is not relaxed. |
| Explosion size | The maximum visible peak fireball is **40 px** (presentation only: no sim, tuning or hitbox change). |
| Visual corrections R2-01 … R2-06 | Approved: R2-01 water without visible 96 px repetition (deterministic large-scale variation, less uniform shore foam, animation continuity and exact terrain boundaries kept); R2-02 heavier, more industrial steel (fewer bright highlights and rivets; 12 × 12 plates, destruction granularity and the distinction from X blocks kept); R2-03 explosion at the approved peak size with more asymmetry, better debris motion and impact (particle caps and projectile readability kept); R2-04 a better fire-to-smoke transition without an obvious checkerboard fade (palette purity, determinism kept); R2-05 higher contrast for secondary HUD labels without competing with gameplay information; R2-06 an environment label that fits the G1 arena, and an accuracy metric named for what it measures (hits on dummies). |
| Technical corrections T1 … T3 | Approved: T1 independent flash control with **full**, **reduced** and **off** (CLI `--flash=full|reduced|off` and F10); off disables transient flashes but keeps essential gameplay feedback; a mode change applies to effects already active. T2 forest concealment by **source** visibility as well as particle position: no trail, muzzle effect, escaping particle or blocked-respawn marker reveals a fully hidden tank or projectile; the fair edge fringe and normal feedback from visible events are kept; gameplay visibility is unchanged. T3 a non-vacuous test that a visible projectile is never fully obscured by effects for more than two consecutive presentation ticks (explosions at maximum size, simultaneous effects, moving projectiles; legitimate forest concealment and projectiles that no longer exist in the simulation excluded); R3 shader-on tests use the same requirement (ART_DIRECTION §2.4). |

**Preserved (owner constraints):** the accepted asphalt, brick, ice and forest art, the projectile sprites and the frozen R1 hero atlas; all approved gameplay and tuning; the eight golden fixtures and both smoke hashes; the G2 baseline `86660ad73bdb64b189373d260b91b85888f5cc64`; terrain classification, palette purity and the DPI guarantees; forest concealment and the independent accessibility controls. No validation rule is relaxed globally. No shaders, no R3, no Fable 5.2, no G4, no CI, no BMAD and no merge. Work stops at the final R2 art approval gate.

**R2 fix pass implementation record (2026-11-29; details and review material in `docs/art/g3-r2-fix/README.md`).**
- **Decisions applied first** (commits `75c1efd`, `4662c39`): this section, ART_DIRECTION §2.2/§2.4/§2.6, `art/src/hue_exceptions.lua` → `APPROVED`; `tools/lib/artrules.lua` rejects any unapproved or re-scoped exception (`APPROVED_HUE_EXCEPTIONS`).
- **R2-01/R2-02** (`6b21748`, `c6bd013`): field-sized water depth texture with a field-wide depth map, a non-repeating crest field clipped to water cells, per-cell foam profile and phase (144-tick loop); heavy, calm steel (7–9 bright pixels per plate, was 56–60). Every other terrain image is pixel-identical.
- **R2-03/R2-04, T1–T3** (`333878c`, `113508c`): 40 × 40 explosion sprites (peak fireball 37–40 px; two asymmetric variants; fire cooling into smoke; dust ring; debris along the shell's travel; caps unchanged); blob-dissolve smoke; flash control full/reduced/off applied at draw time; concealment by source with clipped hidden shells and shadows and classified markers; the `bullets_over` pass and the shared occlusion rule `tools/lib/occlusion.lua`.
- **R2-05/R2-06** (`10254cd`): secondary labels ≥ 4.83 : 1 and dimmer than every value; environment label from the arena's terrain at load (G1: BLOCK YARD); DUMMY HIT %.
- **Validation:** `make check` exit 0 (601 tests); `tools/g3_mutations.sh` 39 of 39 detected; readability 1936 pairs, worst 7.58 : 1 / 7.22 : 1; 8 goldens byte-identical; smoke hashes `581f15d4`, `ac2a42a0`; frozen units atlas unchanged; diff guard against `86660ad` empty. Sandbox evidence only.

### 18.14 R2 final approval and R3 authorisation (2026-11-29)

An independent review of Draft PR #5 at `58b7115957350b6ca44c8dce98a8d92d149122f8` returned **PASS**. The owner grants **final R2 art approval** and authorises **R3, the final visual vertical slice**.

| Decision | Ruling |
|---|---|
| R2-01 … R2-06, T1 … T3 | Accepted |
| Reserved-hue exceptions | Approved with the exact existing scope (§18.13); the 48-colour master palette is unchanged |
| Peak fireball | 40 px maximum |
| Water, steel, smoke, terrain, HUD | Accepted |
| HUD labels BLOCK YARD and DUMMY HIT % | Kept |
| Flash modes full / reduced / off | Accepted |
| Forest concealment and projectile occlusion rules | Accepted |
| R2 iteration | **Closed.** No further R2 iteration |

**R2 visual baseline frozen.** The accepted `terrain`, `fx` and `ui` atlases join the frozen R1 `units` atlas. `art/src/atlases.lua` records their decoded RGBA sha256 as `frozen_rgba_sha256`, and `make art-check` fails if a rebuild differs:

| Atlas | Decoded RGBA sha256 |
|---|---|
| `units` (R1) | `31473cca6e45dc99e9a0b349fc18658648061d889427199bca4c9e27a1e20aee` |
| `terrain` | `7b44ca7c451f252e5cbce0ad582903e176f58fd21b1641d06031e3d5e1284f44` |
| `fx` | `f49a24a75b9a003c04c4bb3c81ab0d17e12e460fe6242d69b451e587a3b8f7d1` |
| `ui` | `8a3d355b7e8ce5cc0db5329b1cd61226f2d84f191f66052a40db750909631845` |

Changing any of them needs an explicit owner decision and a newly recorded hash. R3 adds lighting data (the palette LUT, light and emissive stamps) without editing these atlases.

**R3 scope (owner, binding).** Implement the approved plan (§10, C2, C3, C5, C7) and these clarifications:

- **Model assignment (mandatory).** Opus leads: shader contracts, the Lua rendering architecture, integration, the showcase arena, performance tooling, tests, an independent review of all shader code, evidence and documentation. **Fable 5.2** implements the dedicated GLSL and does shader debugging and optimisation. Model availability is verified before shader work is dispatched; if Fable 5.2 cannot be invoked, work stops at the shader assignment gate with the task brief for the owner, and no model is silently substituted or claimed.
- **Shader scope.** Palette-ramp dynamic lighting on the approved 320 × 180 light canvas with the palette LUT; ambient lighting; dynamic muzzle, projectile, impact, explosion and HQ-beacon lights; controlled emissive bloom with bounded intensity; final compositing; an optional CRT pass (default off); independent effect toggles and a complete shader-off fallback. The target is premium 16/32-bit pixel art with restrained modern lighting, never blurred or excessively dark; lighting visibly affects nearby terrain in combat while readability is preserved.
- **Hard rendering constraints.** 640 × 360 internal resolution; 24 px tiles and 6 px destruction cells; pixel-perfect integer scaling; the frozen R1 and R2 assets; the 48-colour master palette; no double multiplication of light; bloom only from controlled emissive sources; the HUD unaffected by world lighting and bloom; palette-pure output with bloom off; neutral-light identity verified on real LÖVE canvases.
- **Forest and accessibility.** No light, bloom, trail or persistent effect reveals a fully hidden tank or projectile outside the canopy; the differential concealment tests extend to real shader-on output. The full / reduced / off flash modes also govern transient lighting and bloom impulses (no disabled flash returns through the shader pipeline), and toggles are tested during active explosions.
- **Projectile readability.** The R2 occlusion (two-tick maximum) and contrast tests extend to real shader-on frames, including the 40 px fireball with simultaneous effects, moving projectiles, forest boundaries and bloom on.
- **Showcase arena** `g3_showcase` (§8.4): every Classic terrain type, P1/P2, the Sentinel, Wasp, Hammer and Bastion skins on existing target dummies, the neutral turret emplacement, the original HQ emblem as presentation-only decor over the existing `X` block; no enemy AI, damage stages or HQ gameplay. Its approved golden replay and smoke expectation are added, and F6 cycles three arenas without changing the default arena.
- **Technical validation.** Protected baseline `86660ad73bdb64b189373d260b91b85888f5cc64`; the eight goldens byte-for-byte; tuning id `949c2b01`; smoke hashes `581f15d4` (G1) and `ac2a42a0` (G2); only the showcase golden is added. Presentation purity and terrain classification checks extended; shaders validated in desktop GL and GLES modes; requested passes proven compiled and executed; induced fallback tests kept separate from shader-on acceptance; DPI checks and mutation coverage extended; runtime shader files verified in the packaged `.love`.
- **Performance.** The G3-D7/C7 budgets; tooling with warm-up, sample size, frame pacing, update/draw CPU times, draw calls, canvas switches and retained memory after a controlled GC. A deterministic 60 Hz simulation and stable 60 FPS are mandatory; 120 FPS and 240 FPS uncapped are optimisation targets. Sandbox structural counts are kept separate from native GPU performance; the native Mac commands and the 10-minute soak are prepared for the owner.
- **Owner comparison.** Three lighting presets (subtle, balanced, cinematic); **balanced is the proposed default**, subject to owner approval.
- **Boundaries.** No change to the simulation, tuning, existing arenas or existing golden fixtures. No G4 gameplay, CI, BMAD, unrelated infrastructure or merge. Work stops at the independent R3 review and the owner's visual approval.

**R3 implementation record (2026-11-29; review material and provenance in `docs/art/g3-r3/README.md`, contracts in `docs/shaders/CONTRACTS.md`, evidence in `docs/evidence/G3-R3.md`).**
- **Order of work.** Decisions recorded and R2 atlases frozen first (`404dbec`); shader contracts and data descriptors before any GLSL (`b42d144`); Fable 5.2 availability verified (the harness accepted the `fable` model, the agent reported `claude-fable-5-2`), then the dedicated GLSL task (`be00512`: composite, bloom_blur, bloom_down, bloom_add, crt; Fable's harness 97/97 in desktop GL 4.5 and a real GLES 3.2 context), reviewed and integrated by Opus. The showcase arena, skins, HQ decor, golden and smoke expectation came from an Opus subagent in an isolated worktree (`7e0ba5d`, `966320d`, `3ddfcbb`) and were reviewed and integrated by the lead.
- **Lighting.** `art/src/light_ramps.lua` → `assets/sprites/light_lut.png` (48 × 8, row 3 = the palette; `make art-check` verifies it). `src/render/lights.lua` derives the sources per frame (concealment by each source's own box; flash modes; pooled). `src/render/post.lua` runs emissive → blur → ⅛ → shade (masks, everything drawn above the shadows erased, forest zeroed) → light (neutral outside the battlefield, ambient inside, stamps, forest stencil for partial sources, effects reset to neutral) → composite → capped bloom add scissored to the battlefield. Presets in `config/lighting.lua` (balanced proposed as the default).
- **Decisions found necessary by the checks** (listed for the owner in the R3 README): outline colours never brighten; effects are never lit by their own light; the shade mask never darkens what is drawn above the shadows; the projectile glow keeps one step and the cinematic bloom is 1.15 / 0.28 so every preset meets C1; light radii extend past each effect so the terrain around it is visibly lit. LUT row 7 is unreachable under the approved C2 formula and is kept as approved.
- **Verification.** `make shader-check` (in `make check`): compile and `validateShader` in GL and GLES modes, neutral-light identity on real canvases, exact composite (`LUT[index, level]` at every battlefield pixel; light applied once), palette purity with bloom off, no tank pixel shaded, no effect lit by itself, HUD isolation, bloom bounded by its cap, differential concealment of a hidden shell, tank and explosion in `screen.canvas`, `light` and `emissive`, shader-on projectile occlusion with a non-vacuity run, C1 on lit frames for every preset, toggles during an active explosion, then four induced fallbacks. The smoke reports the executed passes and fails on any fallback (three arenas, post on at every size, post off at 800 × 600). `love . --perf=N` / `--soak=S` for performance; `make love` and the evidence package check the `.love` contents. Bugs the checks found and fixed during R3: a tank darkened by its own shadow, a leftover bloom shader on the lights-off blit, a fireball washed out by its own light.


### 18.15 R3 independent review and technical closeout (2026-11-30 – 2026-12-02)

**Independent R3 review of `f7300236c52bcf41a5db62cbdcb36ad22127bcba`.**
- **Verdicts.** Visual direction PASS; shader architecture PASS. One blocking measurement correction before native acceptance (P2-1) and one documented limitation (P3-1).
- **Reviewer's recommended owner decisions** (recommendations; the owner rules on them in `docs/acceptance/G3-macos.md` §5):
  - default preset balanced;
  - approve: outline colours never brighten; effects not lit by their own light; shadows do not darken sprites above them; cinematic bloom 1.15 / 0.28;
  - keep: the approved formula with LUT row 7 unreachable; CRT off by default;
  - no further art iteration.

**P2-1: perf measurement observer overhead (fixed).**
- **Measurement.** `src/app/perf.lua` keeps no per-frame samples: bounded histograms and running counts are preallocated before the warm-up. The 256 KiB budget and the controlled GCs are unchanged.
- **Verdicts.** Structural and native timing verdicts are separate. A native timing failure prints `PERF FAIL … timing=FAIL` with exit 2; off macOS, timing is `NOT-JUDGED` (never `PERF OK`). The reported and measured refresh rates are both stated.
- **Real growth found.** The corrected measurement exposed real retained growth in the game: the F8 live session recording (`src/sim/replay.lua` tables), about 78 bytes per tick under the stress script (3.6 MiB over 36,000 frames). It was over budget, so the native perf runs and the soak would have failed.
- **Owner decision 2026-12-02.** A compact recorder in `src/app/session_recorder.lua`: packed strings, about 1 byte per tick. F8 files are byte-identical on all nine goldens, and `src/sim`, the goldens and the smoke hashes are untouched.
- **Regressions.** Real-GC regressions cover 36,000 and 72,000 samples and ticks, with controls and a positive leak control. There are 8 new mutations.

**P3-1: projectile contrast inside full-flash explosions.**
- Documented as a known limitation: 5.28 : 1 core/outline, outside the terrain-specific C1 gate, which is unchanged.
- It is item 8a of the native manual checklist.
- A bounded bloom correction (mask the bloom add on projectile pixels) is proposed in `docs/evidence/G3-R3.md`. It is a shader change, so it is done only on explicit authorisation.

**Native checklist.**
- `tools/g3_native_acceptance.sh` (macOS `/bin/bash` 3.2, `pipefail`) is a single runner. It checks the exact reviewed HEAD and a clean worktree, and creates the log directories before `tee`.
- It captures every exit status and the reported and measured refresh rates. It keeps native and SIMULATED DPI evidence apart.
- It preserves everything in a new `native-evidence/` folder before any later sandbox run, sealed with checksums and an archive.

### 18.16 G3 final owner decisions (2026-12-06)

An independent review of `8e0e26c2dfcfe6aacba66a11c17b7e01f69133cb` passed. The owner then decided (details: `docs/acceptance/G3-macos.md` §B, `docs/evidence/G3-native-macos.md` §7):
- **F-01 approved:** the test-only fix of `tests/app/session_recorder_spec.lua` (`d5143a2`). The native 46.6 KiB is not claimed as conclusively attributed to JIT traces: the mechanism is supported by the sandbox investigation, but the native trace memory was not measured.
- **F-03, option A approved:** in `tests/app/perf_spec.lua` only the two JIT heap-growth assertions are removed (test-only commit `2ad6f8f`). Interpreter retention at 36,000 and 72,000 samples, the positive controls, the exact 200 / 300 KiB budget tests, JIT execution with sample-count and structural checks, and the 256 KiB production budget are kept. The JIT heap growth stays available as a diagnostic.
- **F-02, option A approved (narrow exception, exactly as documented):**
  > G3 exception, owner, 2026-12-06: the measured draw-submission p95 of 4.492 ms (budget 4 ms) in native set `g3-r3-native-ae1c0daf36ce-20261205-154057` is accepted for G3 closure only. It covers this measurement and later G3 heads whose diff from `ae1c0da` touches no game code (`src/`, `config/`, `levels/`, `art/`, `assets/`, shaders). It does not cover any other budget, machine or mode, and it does not carry into G4. The global 4 ms budget, `src/app/perf.lua` and the recorded FAIL verdict stay unchanged. The next native soak that includes renderer changes is judged against 4 ms.
- **Refresh rate:** G3 mandatory performance acceptance is evaluated at 60 Hz. The earlier 120 Hz failures (at `b571bf0`) remain recorded as FAIL.
- **Accepted as recorded:** every other passing soak budget at `ae1c0da`, and the native captures at `b571bf0`.

Remaining: one native gate run (`tools/g3_native_acceptance.sh <reviewed HEAD> gate`) and one consolidated manual playtest including P3-1 (`docs/acceptance/G3-macos.md` §D). No further soak, perf runs, captures or native memory tests. No G4, and no merge without explicit owner authorisation.

### 18.17 G3 final native gate and owner manual acceptance (2026-12-06)

**Final native gate: PASS.** The owner ran `tools/g3_native_acceptance.sh 52f3be807d41371ef700758488c11796be9c3043 gate` on the MacBook Pro (Apple M3 Pro, macOS 27.2, LÖVE 11.5, Metal-backed OpenGL 4.1, 4 displays online). Set `native-evidence/g3-r3-native-52f3be807d41-20261206-111840/`, recorded in `docs/evidence/G3-native-macos.md` §8 (82/82 checksums, archive and provenance verified):
- runner exit 0; `make check exit=0`; busted 718 / 0 failures / 0 errors / 0 pending; lint 262 files, 0 warnings / 0 errors;
- native smoke 13/13 from this execution; the three simulation hashes `581f15d4`, `ac2a42a0`, `615951bb` unchanged; native Retina `dpi=2.00`, `mismatches=0`; injected keys `keys_ignored=7 overlay=off`;
- shader-check GL 28/28 and the four fallbacks OK; render-check OK; hidpi-sim 8/8 (SIMULATED); isolation OK;
- LuaJIT 2.1.1795119671 (owner-reported `luajit -v`, not in the sealed set).

**Owner manual acceptance: APPROVED** (`docs/acceptance/G3-macos.md` §C, §D). D1–D8 all PASS:
- the R3 visual vertical slice is approved; no additional art changes;
- balanced is the default preset;
- outline colours stay dark (never brighten under light);
- cinematic bloom tuning 1.15 / 0.28;
- P3-1 (projectile visibility inside full-flash explosions) accepted as documented; no shader correction;
- CRT optional and off by default.

The F-02 exception conditions of §18.16 are unchanged: the historical timing FAIL verdicts and the global 4 ms budget are preserved, and the exception does not carry into G4.

**G3 acceptance is complete, pending merge.** The closeout commit changes documentation only. PR #5 is merged only on a separate, explicit owner authorisation. G4 is not started.
