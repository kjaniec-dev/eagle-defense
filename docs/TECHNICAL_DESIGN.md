# Eagle Defense — Technical Design v1.0

Status: **APPROVED v1.0** (owner, 2026-11-26), amended by G3-D1 … G3-D12 with clarifications C1–C8 (owner-approved 2026-11-28, §8, §10; `docs/plans/G3_PLAN.md` §18), by G1-D1 (owner-approved 2026-11-26: units, tick order, clamp-to-contact, §2 §5 §6) and by G2-D1 … G2-D7 (owner-approved 2026-11-28: terrain, destruction, ice, level format, replay headers, §5 §6 §7 §9 §10; `docs/plans/G2_PLAN.md` §19 holds the implementation clarifications C1–C6) and by G4-D1 … G4-D9 with clarifications C1–C7 (owner-approved 2026-12-07: §5, §6, §7, §9, §10; `docs/plans/G4_PLAN.md` §15) and by G5-D1 … G5-D7 with clarifications C1–C7 and F1–F5 (owner-approved 2026-12-10: §5, §6, §7, §9, §10; `docs/plans/G5_PLAN.md` §0.2 and §4–§7). and by G6-D1 … G6-D10 with clarifications C1–C5 (owner-approved 2026-12-11: §5, §7, §10; `docs/plans/G6_PLAN.md` §5, §7 and §17). Contract changes require owner approval.

## 1. Platform and pinned versions

| Component | Version | Notes |
|---|---|---|
| LÖVE | **11.5** (2023-12-03) | This is the latest stable release. No 11.6 release or tag exists (checked against the GitHub API on 2026-11-26), and 12.0 is still unreleased development. The official macOS build is a universal binary (x86_64 + arm64), which was verified. |
| Lua runtime | LuaJIT 2.1 (bundled with LÖVE) | Code must stay compatible with Lua 5.1 + LuaJIT: no `goto`, no 5.2+ APIs. `bit` is allowed. |
| Test runner | busted 2.3.0, run with `--lua=luajit` | Installed into a project-local, per-platform `.rocks/<os>-<arch>/` tree (gitignored) |
| Linter | luacheck 1.2.0 | `std = luajit + love` |
| Formatter | StyLua 2.6.0 | Release binary, pinned by SHA-256 |
| Shell lint | shellcheck (system package) | Run as part of `make lint` when installed |

12.0 migration policy: avoid APIs that are deprecated in 12. Any migration requires an approved technical decision.

## 2. Resolution, units and scaling

**Hypothesis, to be confirmed by the G3 visual prototype:**

- Internal canvas is **640×360** (16:9). It scales by an exact integer to 1280×720 (2×), 1920×1080 (3×), 2560×1440 (4×) and 3840×2160 (6×). Steam Deck (1280×800) gets 2× with bars.
- **Tile = 24 art px.** The playfield is 13×13 tiles = **312×312 px**. The remaining ~328 px of width hold side panels for the HUD: P1 left, P2 right, enemy reserve and stage info.
- Destruction **cell = ¼ tile = 6 px**, so the field is 52×52 cells. Turn snapping uses the half-tile grid (12 px).
- **Simulation units (amended by G1-D1, owner-approved 2026-11-26):** integer units **u**, independent of the art resolution. **1 tile = 256 u**, destruction cell (¼ tile) = 64 u, turn-snap grid (½ tile) = 128 u, playfield = 13 tiles = 3328 u. A tank is 256 × 256 u; a bullet is 32 × 32 u (UNV, tunable 8–64 u; see §6 for the bound). All positions and velocities are integers (exact in doubles), and speeds are integer **u per tick** stored in `config/tuning.lua`; the simulation never uses floats. Docs may quote `tiles/s = u_per_tick × 60 / 256`; a design value is converted once, offline, with `u_per_tick = floor(tiles_s × 256 / 60 + 0.5)` and the integer is committed.
- **Presentation mapping:** `px = floor(u × TILE_PX / 256)`, applied to an entity's top-left in `src/render` only. `TILE_PX` lives in `config/presentation.lua`, which `src/sim` must not require (enforced by `tools/check_boundaries.lua`). The same replay gives identical sim hashes with 24 px and 32 px presentation.
- Scaling modes:
  - **Integer** (default): the largest integer scale that fits, letterboxed.
  - **Fit** (optional): integer pre-scale followed by a single linear upscale ("sharp bilinear").
- The alternative candidate is 32 px tiles on a 768×432 canvas, which has more sprite detail but non-integer scaling at 1080p. Both will be compared in the G3 prototype.

**Pixel density (invariant, owner-approved 2026-11-26, PR #2):**
- Internal pixel-art rendering resources use an explicitly controlled pixel density of **1 texel per internal pixel**. This covers the game canvas, the fit-mode prescale canvas, and every canvas and font drawn into them (later also HUD, light and bloom canvases). LÖVE 11 would otherwise create `newCanvas`/`newFont` at the display DPI: on Retina the 640×360 canvas silently became 1280×720 texels and text was rasterised at 2×.
- **Display DPI affects final presentation only, never the internal game resolution.** Scaling is computed in physical pixels (`render/viewport`), and only the final draw to the window divides by the DPI scale. Window HiDPI support stays enabled (`t.window.highdpi = true`).
- Screen-space overlays drawn after presentation (e.g. the F3 debug overlay) may intentionally use the native display DPI. They must say so explicitly with a `-- dpi: native (<reason>)` marker on the constructor line.
- Enforced by: `tools/check_dpi.lua` (static, in `make validate`); the in-app smoke checks (canvas texels and DPI, prescale texels and DPI); and `tools/hidpi_sim.sh` (SIMULATED HiDPI defaults, in `make check`).

## 3. Main loop

There is a custom `love.run`:

- Fixed step `DT = 1/60`. An accumulator collects frame time.
- The frame delta is clamped to 0.25 s, with at most 5 sim ticks per rendered frame. This prevents a spiral of death.
- Input is sampled **once per tick** into an immutable `InputFrame`.
- The default renderer draws the latest sim state. Optional Smooth Tanks interpolates consecutive visible tank positions using the loop accumulator, then snaps to whole canvas pixels. Respawns, discontinuities, turns and any forest intersection across the swept box use the current endpoint. Attached rendering layers share the same position.
- VSync is on by default (`--vsync=on|off`). An optional application frame limiter (`--fps-limit=N`, 30–1000 Hz, `src/core/pacer.lua`, default off) paces rendering only. Product Display settings expose VSync, render cap, scale and desktop fullscreen. The direct-route debug overlay (F3) shows FPS, tick count, frame time, sim time and draw calls.
- **Refresh-rate independence (owner decision 2026-12-09, G4_PLAN §19).** The game adapts to the player's display: 60, 75, 100, 120, 144, 165 and 240 Hz, mixed-refresh multi-monitor setups, ProMotion and variable refresh, with no OS display change required. The simulation never sees a frame delta; input is sampled per tick with press latching; the presentation (effects, animation, HUD counters, terrain cache updates) advances per tick and `draw` only reads. So gameplay speed, AI, collisions and replays are identical at every rendering rate (`tests/app/cadence_spec.lua`). Only a frame longer than the catch-up limit (5 ticks, about 83 ms) drops time: the game is delayed for that moment, never changed. Frame pacing is judged against the display's own rate (`src/app/perf.lua` `pacing`: fixed refresh, variable or unmatched refresh, frame limit, uncapped).

## 4. Module layout and dependency rules

```text
main.lua, conf.lua          bootstrap only
src/core/                   loop, rng, events, state machine, util, serialize. Pure Lua.
src/sim/                    authoritative gameplay: world, tiles, tanks, bullets, AI, rules. Pure Lua.
src/input/                  devices → actions → InputFrame (uses love.keyboard / love.joystick)
src/render/                 canvases, sprites, tilemap drawing, VFX particles, shaders, scaling
src/audio/                  event → sound mapping, source pooling, music
src/ui/                     menus, HUD, fonts
src/app/                    game states (boot, title, play, pause, ...) and wiring
config/                     data tables: tank stats, power-ups, timings, bindings
levels/                     declarative level files
tools/                      validators, packaging, asset generators
tests/                      busted specs, fixtures, replays
```

The master prompt suggests `gameplay/`, `entities/` and `world/`. We merge them into **`sim/`**, because a three-way split adds indirection without benefit at this size. Its boundary is the important part:

| Module | May require | Must not require |
|---|---|---|
| `core`, `sim` | `core`, `sim`, `config` | `love.*`, `render`, `audio`, `input`, `ui`, `app` |
| `input` | `core`, `love` | `sim` internals |
| `render`, `audio` | `core`, read-only `sim` state, `love` | sim mutators |
| `app` | everything | — |

This boundary is **enforced by a test** that statically scans `src/core` and `src/sim` for `love` references and forbidden `require` calls.

## 5. Simulation model

- `world` is a plain table: `tick`, `rng`, `cells` (a flat array of 52×52 terrain codes), `tanks`, `bullets`, `powerup`, `hq`, `players`, `stage`. Entity lists are **arrays iterated in order**; `pairs()` is never used in gameplay order.
- `sim.step(world, input_frame)` is the only mutator. The resolution order per tick is fixed (amended by G1-D1): **input → AI decisions → tank movement → bullet spawn → bullet phase → removals → respawns → events**, with pickups, timers, enemy spawns and win/loss checks inserted after respawns by later milestones.
  - **Tank movement:** P1, P2, then other tanks in creation order; each tank sees the positions already resolved this tick. Ice slides are resolved here, per tank in the same order (§6, G2-D4).
  - **Bullet spawn:** for each tank in the same order, a fire request creates a bullet at the muzzle, which is resolved immediately against opposing bullets, tanks, then solids and bounds (§6). **Muzzle impacts destroy terrain** like in-flight impacts (G2-D2). All terrain impacts of the spawn phase are calculated against the cell state at the start of the spawn phase, and the union of their removals is applied when the spawn phase ends (G2 clarification C1).
  - **Bullet phase:** `n = ceil(max active bullet speed / 64)` sub-steps (at least 1) for the whole world. Each bullet splits its speed into n integer parts, the remainder going to the first sub-steps. In every sub-step: (a) all bullets advance; (b) bullet vs bullet; (c) bullet vs tank; (d) bullet vs solids and bounds, **with destruction**. Bullet vs bullet runs inside this loop, not as a later pass. Step (d) calculates every impact against the cell state at the start of (d), in bullet order, and then applies the union of the removals; the next sub-step sees the updated cells (C1). A bullet cancelled in (b) or consumed in (c) never touches terrain in that sub-step.
  - **Removals:** consumed bullets leave the bullet list (order preserved); a hit player leaves the field, loses its ice state and is scheduled to respawn on the next tick.
  - **Respawns** (G1-D2; G4 campaign: after `player_respawn_delay` ticks instead of T + 1): a player scheduled for tick T+1 is placed at its spawn point in T+1's respawn phase, after T+1's bullet phase, if no tank overlaps the spawn box. Otherwise the respawn is deferred tick by tick and `respawn_blocked` is emitted once. Bullets never block a respawn; a bullet inside the spawn box resolves in the first bullet phase after placement, i.e. in tick T+2 (reconciled with this tick order).
- **G4 campaign tick (owner-approved 2026-12-07, G4_PLAN §15).** A world built from a campaign level runs the full order: **(1) input → (2) AI decisions → (3) tank movement → (4) bullet spawn → (5) bullet phase, with HQ hits in (d) → (6) removals → (7) player respawns → (8) enemy spawner → (9) outcome → (10) events**. Arena worlds have no enemies, HQ or spawner, so they run exactly the G1–G3 order and draw nothing from the RNG.
  - **AI (2)**, per present enemy in tank order: `ai_turn − 1`; a decision when `ai_turn ≤ 0` or `ai_blocked`, with exactly three `rng:range` calls in this order: focus roll (1..1000; nearest present player if ≤ `ai_player_focus` and one is present, else the HQ), direction roll (1..total over the weights, order up, right, down, left), timer roll (`ai_turn_min..ai_turn_max`); then `ai_fire_in − 1`, and at 0 a fire roll (1..1000, always drawn) that sets the tick's fire request. Weights: `ai_bias_target` for a direction toward the target along a non-aligned axis (`|d| ≥ 128` u between centres), else `ai_bias_other` (≥ 1); the blocked direction gets 0 on a block-triggered decision. Nearest player: Manhattan distance between centres, ties to P1. No RNG is drawn at spawn (`ai_turn = 0`, `ai_dir = down`, `ai_fire_in = ai_decision_period`).
  - **Movement (3)** for enemies uses `ai_dir` at the archetype speed; `ai_blocked` = position unchanged and no slide active at the start of the tick.
  - **Bullet spawn (4):** players (fire pressed), turrets (schedule), enemies (fire request), in tank order.
  - **Removals (6):** a dead enemy leaves `w.tanks` (dense, id order kept); the 20th removal arms the clear deadline `tick + stage_clear_delay`.
  - **Spawner (8)** and **respawns (7)** are skipped once the HQ is destroyed or an outcome is set. At most one marker is pending; a begin needs no pending marker, `cooldown = 0`, roster entries left and `on_field < cap`; roster position and rotation (center → right → left) advance when a marker begins; an occupied spawn defers placement tick by tick (G4_PLAN §15.5).
  - **Outcome (9):** defeat (HQ destroyed) is tested before victory (`tick ≥` the clear deadline), so defeat wins, also on the deadline tick. Once an outcome is set, `step` only advances `tick`.
  - **Identity:** `w.next_tank_id` is monotonic (1, 2 = player slots; enemies from 3); presentation looks tanks up by id, never by array index. In 1P there is no P2 tank.
- **G5 rules profiles and tick (owner-approved 2026-12-10, G5_PLAN §4–§5).** `src/sim/rules.lua` is the registry: `rules = 1` (default, absent, frozen G4 behaviour, `w.prog == nil`) and `rules = 2` (G5). Unknown values are rejected by every entry point (`world.new`, `replay.check`/`run`, `tuning.id`, `--rules=`), never defaulted. One engine serves both profiles; rules 2 reaches it only through guarded seams (`if w.prog then`). The rules-2 order is **(1) pickup → (2) AI → (3) movement → (4) bullet spawn → (5) bullet phase → (6) removals (6.1 bullets, 6.2 enemy awards and drops, 6.3 player lives, 6.4 timers and shovel upkeep) → (7) respawns → (8) spawner → (9) outcome → (10) events**. The pickup runs first and reads the positions of the previous tick; effects started in tick T are observed for exactly D ticks `T … T+D−1`. While `clock > 0` phases 2–4 skip enemies (no RNG draw, no counter change). A grenade-killed enemy takes no further part in the tick (F4). Shields are consumed-bullet shields (a shielded player is not hit; the bullet is consumed).
  - **Item stream.** `prog.rng` is a second xorshift32 stream seeded `hash(seed, 0x1E7E)` (zero-safe), drawn only by drops: 0 or 2 draws (kind, then position). The AI stream is never drawn from by a drop; no claim is made about identical AI trajectories once effects differ (F3).
  - **Hash.** Rules-2 worlds append after the campaign block (tag 201): tag 131 per carrier, tag 141 + `shield` per shielded player, then tag 301 with `rules`, the immutable `item_kinds` copy (F3), per-slot lives, out, score, `next_extra`, kills, pickups, stage counters, `entry_score`, `capped`, the power-up, counters, the item RNG, `clock`, the shovel timer and block states and `grenaded`. Rules-1 worlds hash exactly as G4.
- **RNG:** a project-owned xorshift32 built on LuaJIT `bit`. It is seedable and serializable. `math.random`, `love.math.random` and `os.time` are banned in `sim`.
- **Events:** `step` appends to `world.events`, which presentation drains each frame. Events are data only, such as `{type="hit_brick", x=, y=}`. A `shot` carries `tank`, `bullet`, `dir`, the bullet's spawn centre `x`, `y` and the shooter's box (top-left) when it fired, `tank_x`, `tank_y` (G4 review P2-2): presentation conceals the muzzle flash by that box, so a shooter destroyed or respawned in the same tick is judged where it fired.
- **State hash:** `sim.hash(world)` folds all authoritative fields into a 32-bit checksum. It is used by golden replays and desync checks. **Extension rule (G2-D1):** a field added after G1 is folded after the G1 fields, with its own tag, and only when it differs from its default: per tank after `hits`, tag 101 + `ice_dir` code and tag 102 + `slide_dir` code + `slide_rem`; per bullet after `size`, tag 111 when `power`. Every state without the new fields therefore hashes exactly as in G1. G4 (C5): per enemy tank tag 121 + archetype, HP and AI state; per enemy bullet tag 112 + archetype; then, for campaign worlds only, tag 201 + stage, players, `next_tank_id`, HQ, spawner, outcome and clear deadline after the cells. Arena worlds hash exactly as in G3.
- **Player level:** the world's `player_level` (the replay header field, else the tuning value `arena_player_level`) sets both players' initial and respawn upgrade level. It is an initial condition, like the tuning, so it is not hashed itself; the tanks' `level` is.
- **G6 stun (`rules = 3`).** The rules-3 tick is the rules-2 tick plus a stun: stunned players are skipped by movement (phase 3) and by firing (phase 4); a friendly hit on an unshielded player sets `stun_pending` in the bullet phase; the removals phase counts the stun down with the timers (6.4) and a new phase 6.5 applies pending stuns, so a stun starts on the next tick; state-hash tag 142 folds `stun` (only under rules 3, only when > 0).

## 6. Collision

- Terrain is an integer cell grid (64 u cells, 52 × 52). All boxes are half-open integer AABBs (`[x, x + w)`); touching edges do not overlap.
- **Clamp to contact** (amended by G1-D1): a tank moves along one axis per tick by the largest displacement ≤ its speed whose box overlaps no solid cell, bound or other present tank. A full rejection would leave visible gaps, because speeds do not divide the tile.
- **Turn snapping and alignment:** a tank moves along an axis only while its perpendicular coordinate is a multiple of 128 u. Otherwise the move first snaps that coordinate to the nearest multiple of 128 (distance ≤ 64; an exact tie at 64 snaps toward the lower coordinate, up/left, UNV). The snap is a collision-checked move: if the snapped box would overlap a solid, bound or tank, the tank neither snaps nor moves this tick, but its facing still changes; the snap is attempted again on every later tick that moves it along that axis. Reversing along an axis never snaps, because that axis is already aligned. Invariant, asserted every tick in tests and replays: no tank overlaps a solid, a bound or another tank.
- **Bullets** advance in sub-steps of ≤ 64 u (one cell), so they cannot tunnel through cells or tanks. Bullet vs tank and bullet vs solids/bounds test overlap after each sub-step advance.
- **Bullet vs bullet** (opposing factions only; same-faction bullets pass through each other) uses an exact continuous test: the two boxes move linearly during the sub-step, and they cancel if their relative motion makes them overlap at some time t in [0, 1]. The test uses integer cross-multiplication, so head-on bullets cannot tunnel at any speed or phase, and perpendicular bullets that cross the same region at different times do not cancel. Pairs are checked in bullet order; a bullet consumed earlier in the sub-step is skipped.
- **Simultaneous hits:** bullet vs bullet runs before bullet vs tank, so cancelled bullets hit nothing. Every bullet that overlaps the same tank in one sub-step is consumed, and the tank is hit once. The effective hit is the first hostile (opposing-faction) bullet in bullet order; only when every overlapping bullet is friendly is the first friendly bullet the effective hit, so a friendly bullet never suppresses a hostile hit (G1 review clarification 4). A hit player stops being a collision target after that sub-step. A bullet never hits its own tank.
- Tank-vs-tank and bullet-vs-tank use integer AABB tests. Ties are resolved by entity order (P1, P2, enemies in spawn order; bullets in spawn order).
- **Terrain properties (G2-D1).** `src/sim/terrain.lua` is the single table of terrain codes and properties (contract constants, like `units.lua`): 0 empty, 1 block (`X`, G1, indestructible, arena files only), 2 brick, 3 steel, 4 water, 5 forest, 6 ice. The sim reads only the properties `blocks_tanks`, `blocks_bullets`, `destroy` and `slippery`. Tank collision (movement, snap, invariants, spawn validation) tests `blocks_tanks` (block, brick, steel, water); bullets test `blocks_bullets` (block, brick, steel). Water blocks tanks but not bullets; forest and ice block nothing.
- **Bullet vs terrain (G2-D2, G2-D3).** A bullet that is out of bounds is consumed as a `bound` hit, with no destruction. Otherwise, a bullet whose box overlaps a bullet-blocking cell is consumed, and:
  1. the **impact line** is the cell line across the travel axis, nearest the shooter, that holds a bullet-blocking cell under the bullet's footprint;
  2. the **brick strip** is `brick_strip_cells` cells across the travel axis (4, owner tuning 2026-11-28), centered on the cell boundary nearest the bullet's center (an exact tie goes to the lower coordinate), clipped to the field. The **steel strip** is centered the same way but is always `destruction.STEEL_STRIP_CELLS` = 2 cells (a contract constant, not tuning);
  3. the **depth** is `brick_strip_depth` lines from the impact line in the travel direction (2, owner tuning 2026-11-28). In each brick-strip column, every brick cell becomes empty, and removal stops at the first bullet-blocking cell this impact does not remove (block always; steel unless step 4 removes it), so brick behind steel that stays is never removed;
  4. a **power** bullet (shooter level ≥ `steel_break_level`) also removes every steel cell of each aligned 2 × 2 steel block (even cell coordinates) that holds a steel cell of its **steel strip** in the impact line. Block is never destroyed.
- **Bullet size bound (G2 review P2-2).** `bullet_size` is limited to 8–64 u (default 32). The bullet's center lies within 32 u of the boundary the strip is centered on, so a footprint of at most 64 u always lies inside a 2-cell (128 u) strip centered there, and so inside the steel strip and any allowed brick strip (2 or 4 cells): every blocking cell the bullet touches in its impact line is in its strips. A larger bullet could touch brick outside the strip, so the tuning schema rejects it.
- **Ice (G2-D4).** A tank is on ice when its box overlaps an ice cell at the start of its movement. `ice_dir` is armed only by an input move with forward displacement > 0 that ends on ice (a snap-only move does not arm it, C6), and every other movement outcome clears it. On ice, with `ice_dir` set and an input that is none, perpendicular or reverse, a slide starts (`slide_dir = ice_dir`, `slide_rem = ice_slide_distance`) and moves on that tick. Each slide tick moves `min(speed, slide_rem)` along `slide_dir`, clamped to contact, with no snap; the facing follows any input. The slide ends when `slide_rem` reaches 0, on a 0 u step (contact; that tick's movement is used), when the tank is off ice at the start of a tick (normal input then runs on that tick), or on an input equal to `slide_dir` (normal movement on that tick). A hit or respawn clears all ice state.
- **Forest (G2-D5)** has no simulation effect; it is drawn above tanks and bullets (§8).
- **HQ (G4-D6, C2).** The HQ is a 256 × 256 u box at the level's `H` block, not a cell. It blocks tank movement, snaps, spawns and respawns like a solid, alive or destroyed. Bullet step (d) resolves each bullet as **bounds → terrain → HQ**: a bullet that overlaps a bullet-blocking cell is a terrain hit even if it also overlaps the HQ (an enclosure brick protects it); otherwise one that overlaps the HQ is consumed (`bullet_hit_hq`), destroys no terrain and destroys an intact HQ. The muzzle phase uses the same order after cancellation and tank hits. HQ hits apply in resolution order (tank order at spawn, bullet order in (d)); the first that meets the intact HQ is the attribution, so `hq_destroyed` is emitted once.
- **Shield and shovel contacts (G5).** A hostile bullet overlapping a shielded player is consumed, with a `tank_hit { shielded = true }` and no hit point or life effect; shield never changes tank collision and never protects the HQ. The shovel converts an enclosure block only while no present tank (of either faction) overlaps its box, per whole 2 × 2-cell block; a bullet advanced into a converted block is resolved by the ordinary terrain test at its new box and never defers a conversion.
- **Enemy damage (G4 C3).** An effective hostile hit removes one HP; the G1 rule "hit at most once per sub-step, first hostile bullet is effective" still applies, and each muzzle impact resolves at once. At 0 HP the enemy is dead: no longer a target, not present after that sub-step (at once for a muzzle hit), removed from the tank list in the removals phase. An enemy bullet reaching an enemy is consumed as a friendly hit with no damage.

## 7. Input

- Actions are `up`, `down`, `left`, `right`, `fire` and `pause`, per player.
- Sources: keyboard and gamepads through the `love.joystick` gamepad API, using the SDL controller mappings built into LÖVE 11.5. **No controller database is bundled** (G6 correction: the earlier "bundled at a pinned version" sentence described a file that never existed). A controller SDL does not know is reported as unsupported and ignored; a mapping can be supplied through SDL's standard `SDL_GAMECONTROLLERCONFIG` environment variable or `love.joystick.loadGamepadMappings` (documented in the README; verified against LÖVE 11.5 on Linux only, `docs/evidence/G6.md`). Stick input is converted to 4 directions with a dead zone and hysteresis.
- **Slots (G6, `src/input/slots.lua`, pure Lua).** Slot ownership is keyed by the Joystick object, sticky across disconnects, aware of the participating player count (1P: only P1), with press-to-join for spare pads, quarantine until neutral, event epochs that drop stale events, and a focus lifecycle (`devices:focus`) that discards and suppresses input while unfocused. `src/input/devices.lua` is the thin LÖVE adapter; `src/input/mapper.lua` resolves action bindings by player and device class. None of this enters the simulation, the hash or a replay.
- Direction policy: **last pressed wins**, implemented with a per-player press-order stack.
- The menu action layer owns fixed navigation, repeat and binding capture. Screen and focus changes discard queued events and require neutral input before resuming gameplay. Explicit device assignments commit both slots together. The profile stores per-player, per-class bindings. Device ownership is scoped to the process.
- `InputFrame`s are recorded to replay files for tests and bug reports (`src/sim/replay.lua`, G1): `format`, `arena`, optional `arena_id` and `player_level` (G2-D7), `seed`, `tuning_id`, `tuning_version`, `debug_tuned`, run-length-encoded frame codes (3 characters per player: direction, fire held, fire pressed) and checkpoint hashes every `checkpoint_every` ticks. The runner refuses a replay whose `tuning_id` differs from the active tuning and asserts the tick invariants on every tick. It also refuses a replay whose `arena_id` differs from the loaded battlefield, and a replay of a level-format arena that has no `arena_id`; legacy G1 headers of config arenas may omit it (G2 clarification C3). Level-format arenas are resolved through an injected reader (`opts.resolve_arena(name) -> text`). Golden replays live in `tests/fixtures/replays/` and are regenerated only by `tools/update_goldens.lua`, which refuses `debug_tuned` recordings. **Stage replays (G4 C5)** carry `stage` (level id), `players` (1 or 2) and `stage_id` instead of `arena`/`arena_id`; `stage_id` hashes the cells, player spawns, HQ, enemy spawn points, roster, optional `sequence`, level id and player count. The runner rejects a missing or mismatched `stage_id`, `players` other than 1 or 2, and a 1P replay with P2 input; levels are read through `opts.resolve_stage(id) -> text` (`levels/NN.lua`). A stage replay may carry `player_level` (F7 works in stage mode). **G5 (rules profiles):** the optional `rules` header field (absent = 1, 1 or 2, anything else rejected) selects the profile; a `rules = 2` stage replay may carry `carry` (per participating slot: `lives`, `score`, `level`, `kills`, `pickups`; the keys are exactly the participating slots; mutually exclusive with `player_level`) and `item_kinds` (up to three forced drop kinds), both validated at the entry point; arena replays and `rules = 1` replays carry neither. The tuning id is per profile (`tuning.id(values, version, rules)`: exactly the G1–G4 key set for rules 1, so all 11 legacy fixtures keep their id; all keys for rules 2). F8 records one stage with its entry state; there is no session file. In a 1P stage the app plays and records P2 input as neutral (G4 review P2-1): the simulation ignores P2 there anyway, and the recording stays valid for the runner; arenas and 2P stages record P2 as given. In the app, F8 saves an independent snapshot of the live recording (`replay.snapshot`, with a final checkpoint at the current tick); the live recording is never modified, so play continues and can be saved again. Files go to `replays/arena-<date-time>-t<tick>.lua` (stage recordings: `replays/stageNN-<date-time>-t<tick>.lua`) in the save directory, with `-2`, `-3`, … appended instead of overwriting an existing file; a failed write is reported as a failure (G1 review P2-1).

### Product flow and profile (G8)

Boot routes an unqualified launch to the menu state. The menu stack owns setup, staged settings, pause and terminal screens. The arena owns the live session, recording and stage result. Pause intercepts input before simulation and suspends the stage mixer and music. Entry, Retry and successor builds use the stage card to prepare at most one build or warm-up step per drawn frame. A successful install is committed at an app tick boundary.

The profile uses two alternating files, `profile-a.lua` and `profile-b.lua`, under the LÖVE save identity. Each slot contains a schema version, exact integer sequence and SHA-256 of the canonical envelope. The reader bounds the file at 64 KiB and decodes canonical data without executing it. The writer verifies bytes in the inactive slot before advancing its selected sequence. Pending logical mutations retry in order. Bad slots are backed up before replacement, while an unreadable or checksum-valid incompatible profile is protected. A terminal save can update completion and score in the same mutation. [Profile and recovery contract](plans/G8_PLAN.md#6-local-profile-and-recovery)

## 8. Rendering and shader architecture

Shader implementation work is assigned to the **Fable 5.2** model, per owner instruction; Opus reviews and validates all of it.

**G3 amendment (owner-approved 2026-11-28, G3-D5/D6 and clarification C2; full contract in `docs/plans/G3_PLAN.md` §18.2).** The light canvas is **320 × 180** (it was 160 × 90 in v1.0), and lit colours stay on the palette through a palette-ramp LUT.

```text
terrain canvas 312x312 (cached, dirty cells + cells-hash rebuild)
world canvas 640x360   : ground → terrain → decals → shadows (post off) → tanks/dummies/HQ decor → bullets
                         → forest canopy (above tanks and bullets) → particles; every pixel a palette colour
shade 640x360 (r8)     : drop-shadow mask (post on)
light 320x180          : additive light sprites (concealment-filtered, C3)
emissive 160x90        : explicit bloom sources only → blur at 1/4 and 1/8 → added after the composite, capped
composite              : the ONLY place light is applied: LUT[palette index, level] → screen.canvas (replace)
HUD                    : drawn into screen.canvas after post-FX, so effects never obscure UI
→ integer upscale to screen (nearest) → optional CRT shader at screen res (off by default)
```

- All canvases and images: `dpiscale = 1`, nearest filtering, no mipmaps, clamp; `gammacorrect` off, no gamma conversion in shaders.
- GLSL compatible with LÖVE 11.5, using the `effect()` entry point, and working on GL 2.1, GL 3.3+ core, GLES 2/3 and GL 4.1 over Metal. Each pass can be toggled. A pass whose shader fails to compile is disabled and logged, and the post stack falls back to a plain blit; a fallback never counts as a shader-on pass (C5).
- Particles use a fixed-size, preallocated pool, so nothing is allocated per frame. Particles take their own seeded presentation RNG and have no gameplay authority. Animation time is the sim tick, never the wall clock.
- Sprites are packed into a few atlases built from `art/src/` by `love tools/build_sprites`, with SpriteBatch for tiles. The draw-call budget is ≤ 100 per frame and canvas switches ≤ 12.
- **Status after G3 R2 (shader-off path implemented):** `src/render/arena_view.lua` runs the pass graph above with post off: terrain cache and canopy canvases (`src/render/terrain_view.lua`, operations from the pure `src/render/terrain_plan.lua`), the animated layer, decals, checkerboard shadows, sprites, pooled particles (`src/render/fx.lua`, concealment in `src/render/conceal.lua`), one `replace` blit in `src/render/post.lua`, then the HUD (`src/ui/hud.lua`). Atlases: `units` (frozen R1), `terrain`, `fx`, `ui`; the runtime palette is `assets/sprites/palette.lua`. The real-app render check (`make render-check`) proves the terrain cells, palette purity and cache placement. Since the G4 review (P2-3) it also covers the campaign: the first 360 ticks of the `stage01_win` golden in stage mode (`--render-check-ticks=360`), with the golden's identity (stage, players, `stage_id`, `tuning_id`), every visible enemy drawn at its box, destroyed terrain with dirty cache updates, F6 through the stages, and the stale-cache fault proof. The shade, light, emissive and composite passes are R3.
- **Status after G3 R3 (shader-on path implemented; contracts in `docs/shaders/CONTRACTS.md`):** `src/render/post.lua` runs the lit path: emissive stamps → blur H/V at ¼ → ⅛ downsample, then the shade mask (tank shadow masks, forest cells zeroed), the light canvas (neutral outside the battlefield, ambient inside, pixel-art light stamps, partial sources under a forest stencil; every light and emissive stamp is a quad of one stamp atlas built up front, so a pass is one batch however many stamp sizes it uses, G4 native N2), the composite (the only place light is applied, `LUT[palette index, level]`) and the capped bloom add scissored to the battlefield, all into `screen.canvas`; the HUD follows. Lights and emissive sources come from `src/render/lights.lua` (pure, concealment-classified per frame, flash-mode aware). The GLSL (`src/render/shaders/*.glsl`) was implemented by Fable 5.2 and reviewed by Opus. Toggles: `--post`, `--lights`, `--bloom`, `--crt`, `--preset` and keys 1–5; `--fault=bad-shader:<pass>` for induced fallback tests. The light LUT `assets/sprites/light_lut.png` is built from `art/src/light_ramps.lua`; outline colours never brighten. Verification: `make shader-check` (desktop GL and GLES; identity, exact composite, HUD isolation, bloom cap, differential concealment, shader-on occlusion and C1, toggles, induced fallbacks), the smoke reports the executed passes and fails on any fallback, `love . --perf=N` / `--soak=S` for performance: bounded, preallocated statistics, with separate structural and native timing verdicts. The F8 live recording is kept packed by `src/app/session_recorder.lua` so that it fits the C7 retained-memory budget. At most 11 canvas switches and about 70 draw calls per frame (sandbox structural counts).

## 9. Data formats

**Levels:** `levels/NN.lua` (campaign) and `levels/arenas/<name>.lua` (test arenas) contain a data-only table literal (`return { ... }`). It is read with `core/serialize.decode`, a **non-executing parser** for a strict Lua-literal subset: tables, strings, finite numbers, booleans and `--` line comments. The data is never compiled or run. There is no `loadstring`/`load`/`dofile`/`require` of level or save data. Input size and nesting depth are limited, and bytecode, block comments, expressions, function calls, duplicate keys and nil values inside tables are all rejected. Being `.lua` files is only for editor syntax highlighting.

```lua
return {
  id = 1, env = "classic", name = "Opening Gate",
  roster = { basic = 14, fast = 4, power = 2, armor = 0 },  -- sum = 20
  map = {   -- 26 rows × 26 cols: one char = ½ tile (2×2 cells)
    "..........................",
    -- B brick  S steel  W water  F forest  I ice  . empty  E enemy spawn  1/2 player spawn  H HQ
  },
}
```

The half-tile character grid is human-readable and diffable. Partial-brick authoring granularity (½ tile) matches the classic design practice.

Level loading (G2-D6):
- `src/sim/level.lua` `parse(text, profile)` is pure. It decodes with `serialize.decode` (size-limited) and returns every problem found, or a battlefield `{ name, cells, entities, hq, enemy_spawns }` with the shape `world.new` accepts (players first as slots 1 and 2, then dummies). The simulation never reads files: the app reads level text with `love.filesystem.read`, and tests and tools with `tools/lib/fs`.
- Terrain characters are `. B S W F I`, plus `X` in arena files only. Markers `1`, `2`, `E` and `H` are each written as a **2 × 2 block** of the same character. Parsing scans row-major from the top-left; each unclaimed marker character starts a block whose other three characters must match. A marker's cells are empty ground. Player spawns face up and enemy spawns face down.
- Profile `campaign`: header `id` (1..50), `env`, `name`, `roster` (basic, fast, power, armor ≥ 0, sum 20), optional `sequence` (G4-D5: a 20-character string over `B F P A` whose counts equal the roster; without it the spawn order is a seeded shuffle drawn at world creation); exactly one `1`, one `2` and one `H`, and three `E` blocks in rows 0–1; no `X`; the HQ at half-tile columns 12–13, rows 24–25, enclosed by 8 `B` half-tiles; every `E` spawn reaches the HQ by a 4-neighbour search of 2 × 2 tank positions over everything except `S` and `W`.
- Profile `arena`: `name`, optional `dummies` (target or turret, in half-tiles, not on tank-blocking terrain); exactly one `1` and one `2`; no `H` or `E`; `X` allowed.
- Arena selection: a name listed in `src/sim/arena.lua` `CONFIG` (the files under `config/arenas/`) uses the G1 loader; any other name is a level-format arena from `levels/arenas/`.
- `tools/validate_levels.lua` (in `make validate`) checks every file under `levels/` by its profile.

**Campaign catalog (G7).** `config/campaign.lua` is data: `version` (campaign content version, never read by `sim.step`), `stages` (progression order; `stages[i] == i`; only existing files), `target = 50` and `chapters` (five environments of ten stages in the approved order; `campaign.chapter_of(n)`). The environment of a stage comes from its level file, and the chapter table only validates it. Content rules (canonical placement, environment equals chapter, unique names, player-spawn reachability, the creative lint L1–L9 for stages 03–50) live in `tools/lib/campaign_lint.lua` and run with `tools/validate_levels.lua`; production validation also requires all 50 stages and checks the full identity lock. The authoritative loader `src/sim/level.lua` and V-S are unchanged.

**Content identity (G7).** A stage is identified by its number and `stage_id`. No replay header field is added, `format` stays 1 and there is no `rules = 4`: the runner resolves a stage replay from `levels/NN.lua` and never reads the catalog. `tests/fixtures/campaign_v1.lock.lua` is the append-only production lock of all 50 stages, with each file's SHA-256, 1P and 2P stage IDs, environment and name. `campaign_v1.candidate.lua` retains the accepted candidate inventory. Both were written by `tools/freeze_campaign.lua`, and `make validate` verifies the lock. The 17 goldens that existed before G7 are frozen (`tests/fixtures/replays.sha256.lua` and `replays_g6.sha256.lua`), and `tools/lib/frozen.lua` makes every fixture-writing tool refuse them.

**Environment metadata (G7-A plumbing).** The app reads `env` from the built level into the stage parts (the dev option `--env=<name>` overrides it for presentation only) and the HUD stage plate takes its label from it. It never reaches `sim.new`, the hash or a recording.

**Config:** `config/*.lua` tables, validated at load. G5 adds `config/campaign.lua` (`stages`, the campaign order; the validator checks that every entry exists) and the single enclosure source `hq.ENCLOSURE` (`level.HQ_ENCLOSURE` re-exports it). The campaign validator also applies the V-S connectivity rule (GAME_DESIGN §5, F2).

**Saves:** written by `core/serialize.encode` and read by the same non-executing `decode`. Encoding is canonical (sorted keys; the array part is the contiguous prefix `1..n`, never `#t`), so equal data always yields identical bytes. Each save has a version, a schema check and a checksum. Writes go to two alternating slots (A/B) with a sequence number, because LÖVE 11 has no atomic rename. The loader picks the newest valid slot, and if both slots are corrupt it falls back to defaults and backs up the corrupt file.

## 10. Testing

| Layer | Tool | Runs where |
|---|---|---|
| Unit (core, sim, serialize, input mapping) | busted + LuaJIT, no LÖVE | local `make check` (+ CI when enabled) |
| Scenario / golden replays | busted: load level + replay → assert state hash at checkpoints | local `make check` (+ CI when enabled) |
| Level and save validation | `tools/validate_levels.lua`, spec tests | local `make check` (+ CI when enabled) |
| Architecture boundary | spec that scans `src/sim` and `src/core` | local `make check` (+ CI when enabled) |
| Headless smoke | `tools/smoke.sh`: `love . --smoke=N --window=WxH` under Xvfb (Linux) or in a real window (macOS). It runs N ticks of scripted input and captures the canvas and the backbuffer. Before comparing pixels it requires: canvas = configured 640×360 texels at DPI 1; screenshot = physical framebuffer; viewport = canvas × scale, inside the window. It then verifies the integer upscale pixel by pixel in **physical** pixels, with exact content and letterbox pixel counts. It reports logical size, physical size, DPI and the explicit `problems=` list. `--scale-mode=fit` verifies the sharp-bilinear path instead: an exact nearest prescale, then bilinear bounds plus evidence of interpolation | sandbox (verified feasible: Mesa llvmpipe GL 4.5) + Linux CI when enabled |
| HiDPI regression (SIMULATED) | `tools/hidpi_sim.sh` runs the real app with LÖVE's implicit resource-DPI defaults forced to 1, 1.25, 1.5 and 2, in integer and fit modes. It requires SMOKE OK, plus canvas and window byte-identical to the DPI-1 reference. `--mutations` proves that removing each explicit DPI setting is detected by its own check. The window DPI itself is not simulated | sandbox (`make check`); labelled SIMULATED, never native |
| Shell helper portability | `tests/tools/portable_sh_spec.lua` runs `tools/lib/portable.sh` (the PNG header reader and C-locale `printf` shared by `smoke.sh` and `hidpi_sim.sh`) under the system `bash` and `od`. On macOS that is `/bin/bash` 3.2 and BSD `od`. Byte-exact GNU and Apple `od` fixtures are in `tests/fixtures/od/` | sandbox + every native `make test` |
| Pixel-density audit | `tools/check_dpi.lua`: every `newCanvas`/`newFont`/`newImage` in `src/` states its density (§2; images because LÖVE infers 2 from a `*@2x.png` name) | local `make check` |
| Combat scenarios (G1) | busted: `sim.step` driven by InputFrames, asserting positions, events and the no-overlap invariant on every tick | local `make check` |
| Golden replays (G1) | `tests/fixtures/replays/*.lua`: seed, arena, `tuning_id`, run-length-encoded InputFrames, checkpoint hashes; also replayed in a second LuaJIT process and with 24 px and 32 px presentation | local `make check` |
| HiDPI label classifier | `tests/tools/hidpi_labels_spec.lua`: the pure-bash problem-code classifier of `hidpi_sim.sh` (`tools/lib/hidpi_labels.sh`), including the BSD grep regression | sandbox + every native `make test` |
| Terrain scenarios (G2) | busted: brick strips, steel, water, forest, ice slides, simultaneous impacts, muzzle impacts and no tunnelling through cell remnants, with the no-overlap invariant and terrain invariant 9 (cells only go from brick or steel to empty) asserted every tick | local `make check` |
| Level loader and validator (G2) | busted with one invalid fixture per rule in `tests/fixtures/levels/`; `tools/validate_levels.lua` over `levels/` | local `make check` |
| Terrain goldens and smoke (G2) | terrain golden replays (`arena_id` required), the G1 goldens with checkpoints frozen at `c82ff86`; smoke runs both arenas (`--arena=g1_arena` and `--arena=g2_terrain`) | local `make check` |
| Native macOS | owner, or a macOS GitLab runner later | see §13 |

| Asset pipeline (G3) | `love tools/build_sprites --check` (in `make art-check`, part of `make check`): rebuilds every atlas from `art/src/` in memory and compares **decoded RGBA** and the quad metadata with the committed files, then applies the pixel rules (palette, alpha, outline, faction hues, silhouette IoU, directional consistency). The pure compiler and metrics are also unit-tested under busted | local `make check` (needs `love`, like the smoke) |
| Presentation purity (G3) | `tests/app/presentation_purity_spec.lua`: the eight golden replays run through the arena state's tick path with the presentation update (effects, track animation) and `arena_view.draw` through a recording `love.graphics` stub every tick; world, sim RNG and drained events serialise identically before and after every presentation update and draw, the world keeps the pure run's key set, checkpoints equal the pure run, and every sprite draw is integer-positioned with no rotation or scale (G3 plan §7.5, §18.8) | local `make check` |
| Sprites and track animation (G3) | `tests/render/`: atlas loading (density 1, nearest, quads = metadata); `render/anim` driven by InputFrames (tracks cycle while driving, hold when blocked and during an ice slide, restart on respawn); the arena state draws each tank as its sprite, direction and track frame | local `make check` |

| Rules compatibility (G5) | `tests/sim/rules_spec.lua`, `rules_compat_spec.lua`: all 11 legacy goldens verify byte-for-byte under frozen checkpoints, frozen RNG states and frozen event-stream digests; every G5 tuning key overwritten with garbage changes nothing under rules 1; unknown profiles are rejected everywhere | local `make check` |
| G5 scenarios (G5) | lives, scoring, carriers, power-ups, shovel, campaign specs driving `sim.step` with InputFrames and asserting observable outcomes with invariants 3–13 each tick (including the fire-and-die-in-one-tick regression, F1, and the V-S counterexample, F2); rules-2 goldens; fuzz with `--rules=2`; `tools/g5_mutations.sh` | local `make check`; extended fuzz and mutations in the final gate |

| Rules compatibility (G6) | `tests/sim/rules_compat_spec.lua`, `rules2_compat_spec.lua`, `golden_manifest_spec.lua`: the sha256 of all 14 existing golden files, the frozen rules-1 and rules-2 checkpoints, RNG states, draw counts and event digests, the tuning ids `26a231f3` and `15bc6fa1`, garbage in `stun_ticks`, and a differential run of the friendly-fire-free goldens under rules 3 (identical state and events apart from the profile) | local `make check` |
| Stun scenarios (G6) | `tests/sim/stun_spec.lua`, `coop_spec.lua`: every tick boundary, refresh, mutual stun, shields, ice, hostile precedence, death, respawn, elimination, carry, retry, attribution, the three `_g6_` goldens, invariant 14 every tick | local `make check` |
| Devices (G6, **sandbox mocked controller**) | `tests/input/slots_spec.lua`, `devices_spec.lua`: fake `love.joystick` objects drive the slot model, quarantine, focus lifecycle and handover; mocked-joystick passes are never controller validation | local `make check` |

| Campaign foundation (G7-A) | `tests/sim/campaign_spec.lua`, `campaign_lock_spec.lua`, `catalog_independence_spec.lua`, `golden_manifest_spec.lua` (17 frozen), `campaign_lint_spec.lua`, `campaign_diag_spec.lua` (the gate tier of `tools/campaign_diag.lua`; G7_PLAN §6.3) | local `make check`; the extended diagnostics with `make campaign-diag` |

Golden fixtures are regenerated only by an explicit `tools/update_goldens.lua`, and every regeneration is called out in the PR. Frozen fixtures are never regenerated.

## 11. Tooling and CI

- `make bootstrap` installs the rocks into `.rocks/<platform>/` and downloads the pinned StyLua into `.tools/<platform>/`. The platform key (`<os>-<arch>`, e.g. `darwin-arm64`, `linux-arm64`) comes from `tools/platform.sh`, the single source used by the Makefile, bootstrap and evidence tooling. A macOS host and a Linux container can therefore share one checkout without overwriting each other's native binaries (details in `docs/CI.md`).
- `make check` runs `fmt-check`, `lint`, `test`, `validate`, `smoke` and `hidpi-sim` (smoke and hidpi-sim need `love`, plus `xvfb-run` on Linux).
- **Current gate: `make check` run locally.** CI is deferred by owner decision (2026-11-26).
- **Target CI: the company GitLab with self-hosted runners.** The project will move from GitHub. The Makefile is the CI contract, so the pipeline only runs `make bootstrap && make check && make love` (see `docs/CI.md`).

## 12. Packaging (G0: `.love` only; full in G9)

- `.love` is a zip of `main.lua`, `conf.lua`, `src/`, `config/`, `levels/` and `assets/`.
- Windows: fused `love.exe` + `.love` from the pinned 11.5 win64 zip, with checksums verified.
- macOS: an `.app` built from the pinned 11.5 universal bundle (Info.plist identity, icon). Distribution requires **Developer ID signing + notarization** (Apple Developer Program), which is a G9 dependency.
- Linux: Steam runtime + `love` binary, x86_64 only. LÖVE has no official Linux arm64 build; arm64 is used only for development.

## 13. Native macOS acceptance

1. The owner runs `love .` with LÖVE 11.5 installed, or a `.love` from `make love`. Once GitLab CI exists, it can also build an unsigned `.app` artifact.
2. The owner follows `docs/acceptance/<milestone>-macos.md`, a checklist covering launch, window/fullscreen toggle, scaling at native Retina resolution, input feel, gamepad, audio, a 10-minute stability run and the F3 overlay FPS.
3. Evidence is recorded in that file: Mac model, chip, macOS version, LÖVE version, commit SHA, screenshots and pass/fail per item.
4. Sandbox evidence (Linux arm64, Xvfb, software GL) is always labelled **"automated sandbox evidence"** and never presented as native validation.

## 14. Technical risks

| Risk | Impact | Mitigation |
|---|---|---|
| CI deferred until the move to company GitLab | Regressions slip through if `make check` is skipped | `make check` output is mandatory in every evidence package. Set up the GitLab pipeline before G9 at the latest. |
| Public repo (owner decision) | Clones or rebuilds of the code appear | Code is PolyForm Noncommercial, so commercial use is forbidden. Assets and levels are proprietary, so a rebuild without them is not the game. Monitor for infringements before and after launch. |
| Reference behavior largely unverified | Feel deviates from the classic | Data-driven constants, calibration pass in G1/G4, values marked UNV |
| Original art quality from an AI-driven pipeline | The "commercial quality" bar may not be met | Early G3 slice and an owner decision on commissioning an artist (see ART_DIRECTION §7) |
| LÖVE 11.5 is aging (2023), and 12.0 is unreleased | Future OS/SDL issues, especially on macOS | Pin 11.5, keep API usage conservative, re-evaluate 12.0 at G9 |
| macOS signing and notarization | Gatekeeper blocks the release | Apple Developer account before G9 |
| Steamworks from Lua needs a native module | Packaging complexity | Steam integration is optional. Decide in G9; a release without Steamworks is valid. |
| Software-GL sandbox ≠ real GPU | Shader bugs missed | Native acceptance per milestone with shaders; GL 2.1-safe GLSL |
| Determinism across platforms | Replay/golden mismatches | Integer-only sim math, own RNG, ordered iteration, hash checks in `make check` |
| Trademark/name not cleared | Rebrand late | Pre-release trademark search task (G9 checklist) |
