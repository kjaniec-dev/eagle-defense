# G4 — Enemies and HQ defense: implementation plan (v1, APPROVED)

Status: **APPROVED** (owner, 2026-12-07): decisions D1–D9 approved, subject to the binding contract clarifications C1–C7 recorded in §15. Where §1–§14 and §15 differ, **§15 wins**. The contract changes (GAME_DESIGN, TECHNICAL_DESIGN) are committed with §15, before any code.

Base: `main` at `94fe6307499522ac0ba7087941c2963fc4ddf1a5` (G3 squash-merged from PR #5, tree identical to the approved `7828c61`). Plan branch `g4/plan` (no PR, as for G1–G3). Implementation branch after approval: `g4/enemies-hq`, one Draft PR.

Workflow: **Product First / Fast Track**:
1. plan and owner approval;
2. autonomous implementation, `make check` green;
3. Draft PR and evidence;
4. one independent review and one fix pass;
5. **one** native session (gate, soak and playtest in one sitting);
6. owner acceptance;
7. merge only on explicit authorisation.

There are no art rounds, because G4 needs no new art (§8), and no intermediate approval gates.

Sources: GAME_DESIGN §4.4 (enemies), §4.3 (HQ), §4.6 (stage clear, game over), §5, §8 (events), §9 (Q6, Q11), §10 (invariants 6, 7); TECHNICAL_DESIGN §5 (tick order, hash extension rule), §6, §9 (level format), §10; ROADMAP G4.

## 1. Goal

A complete, playable stage. Twenty enemies of four archetypes spawn in waves from the top edge and attack the HQ under a deterministic AI. The players defend it. The stage ends in victory when all 20 enemies are destroyed, or in defeat when the HQ is hit. Everything is rendered with the approved G3 art, VFX, lighting and HUD, and every visible effect is driven by simulation events that G7 audio will consume unchanged.

## 2. Scope

**In scope:**
- the four archetypes: Basic, Fast, Power, Armor (4 hits). They are data-driven and reuse the frozen G3 sprites: Sentinel, Wasp, Hammer and Bastion;
- deterministic enemy AI (§5);
- the spawner: a 20-enemy roster per stage, 3 spawn points in rotation, a spawn marker, max 4 enemies on the field in 1P and 6 in 2P (Q6), and an interval by stage and player count (Q11);
- the HQ as a simulation entity: it blocks tanks and bullets, and any bullet destroys it;
- stage outcome: victory (all 20 destroyed, then a 3 s delay) or defeat (HQ destroyed, in the same tick, invariant 7); the sim freezes on the outcome;
- the campaign level profile goes live: the existing `H`, `E` and `roster` fields, plus an optional `sequence` (§7);
- two provisional original stages, `levels/01.lua` and `levels/02.lua` (G7 may replace them);
- app: a stage state (`--stage=N`, `--players=1|2`), live HUD reserve and stage widgets, and a minimal result overlay with restart (menus are G8);
- presentation of enemies, spawn markers, armor stages, explosions, the live HQ (intact, destroyed, beacon) and enemy bullets, using existing atlases and effects;
- the event contract for G7 audio (§9);
- scenario tests, fuzz invariants, golden replays (one win, one loss), smoke, render-check and mutations (§10).

**Out of scope (milestone boundaries):**

| Item | Milestone |
|---|---|
| Lives, score, extra life, kill tally, power-ups, power-up carriers (4th, 11th and 18th flash), spawn shield, player death by lives running out | G5 |
| Friendly-fire stun, separate co-op lives and scores, gamepad acceptance | G6 |
| 50 levels, environments, final balancing, SFX and music | G7 |
| Menus, stage transitions, pause, persistence | G8 |
| New art, shader changes | not needed; any need goes to the owner first |

## 3. Preserved guarantees

- `src/sim` and `src/core` stay pure; the boundary and render-purity checks stay in `make check`.
- **Every existing golden and smoke hash is unchanged.** The 9 goldens keep their checkpoints; only their `tuning_id` changes, through `tools/update_goldens.lua`, called out in the PR (D8). The smoke hashes `581f15d4`, `ac2a42a0` and `615951bb` stay as they are. New world fields are hashed only when they differ from their default (TECHNICAL_DESIGN §5 extension rule), and arena worlds never draw from the RNG.
- The frozen atlases (`frozen_rgba_sha256`) and the G2 and G3 tuning stay unchanged.
- **The G3 performance exception does not carry into G4.** Every C7 budget applies, including draw submission p95 ≤ 4 ms.

## 4. Simulation model additions

**Tick order** (TECHNICAL_DESIGN §5; the new phases go where §5 reserves them):
1. input;
2. **AI decisions**: enemies in spawn order, using the world RNG;
3. tank movement: P1, P2, then enemies, at each archetype's speed;
4. bullet spawn: players, then turrets, then enemies;
5. bullet phase, with **HQ hits in step (d)**;
6. removals: a destroyed enemy leaves the tank list, and its slot is never reused;
7. player respawns;
8. **enemy spawns**: markers advance, and a due spawn is placed;
9. **outcome checks**;
10. events.

**Archetypes** (`config/tuning.lua`, all UNV placeholders except the DOC/CC types; GAME_DESIGN §4.4):

| | Basic (Sentinel) | Fast (Wasp) | Power (Hammer) | Armor (Bastion) |
|---|---|---|---|---|
| Speed u/tick (tiles/s) | 3 (0.70) | 6 (1.41) | 4 (0.94) | 3 (0.70) |
| Bullet speed | normal 17 | normal 17 | fast 34 | normal 17 |
| Hits to destroy | 1 | 1 | 1 | 4 |
| Active bullets | 1 | 1 | 1 | 1 |
| Fire chance per decision tick (‰) | 30 | 30 | 40 | 30 |

**Hits and damage:**
- An opposing bullet removes one hit point. At 0, the tank is destroyed (`tank_destroyed`).
- An enemy bullet that reaches another enemy is consumed with no effect. This mirrors the current friendly rule (UNV, D6).
- A player hit by an enemy bullet leaves the field and respawns after `player_respawn_delay` ticks at its spawn point. The respawn is deferred while the spawn is occupied, as in G1-D2. In G4, players have unlimited respawns; lives arrive in G5 (D4).

**HQ:**
- The `H` block is a 1-tile entity, `w.hq = { x, y, alive }`.
- It blocks tanks like a solid.
- In bullet step (d), a bullet of **either** faction that overlaps the HQ box is consumed. It destroys the HQ and no terrain (`hq_destroyed`, with `by` set to the tank id).
- The destroyed HQ keeps blocking.

**Outcome:**
- `w.outcome` is `nil`, `"victory"` or `"defeat"`.
- Defeat is set in the tick of the HQ hit (invariant 7).
- Victory is armed when the 20th enemy is removed, and set `stage_clear_delay` (180) ticks later, unless defeat comes first. Defeat wins over a pending clear (UNV, D7).
- Once an outcome is set, `sim.step` advances only `tick`: no input, AI, movement, bullets or spawns. This makes the end state stable for the overlay, replays and tests.

**Hash:** new fields are folded after the existing ones, each with a new tag, and only when not default:
- per tank: archetype, hit points left, AI state;
- per world: HQ, spawner state, roster position, outcome.

**Invariants**, asserted every tick in scenarios, fuzz and replays:
- GAME_DESIGN invariants 3, 4, 8 and 9;
- **6**: exactly 20 enemies per stage, each spawned once and removed once;
- **7**: HQ destruction sets defeat in the same tick;
- **new**: the number of enemies on the field never exceeds the max; no tank overlaps the HQ.

## 5. Enemy AI (deterministic, GAME_DESIGN §4.4)

- **Seeded random walk, no pathfinding.** Each enemy keeps a direction and a `turn_timer`. The timer is drawn from the world RNG in [`ai_turn_min`, `ai_turn_max`] ticks.
- **New direction**, when the timer expires or the tank is blocked (0 u moved this tick): a weighted draw of the four directions.
  - The two directions that reduce the distance to the **target** get `ai_bias_target`; the others get `ai_bias_other`.
  - The target is the HQ. With probability `ai_player_focus` ‰ it is the nearest present player instead. This is drawn once per decision, so all draws are in tank order.
- **Fire:** on each decision tick (every `ai_decision_period` ticks), with the archetype's fire chance, when a bullet slot is free. Brick between the tank and the HQ is shot open this way, as in the classic game.
- **Movement** uses the existing `move.tank_tick` (snap, clamp to contact, ice). Enemies on ice slide by the same rule.
- RNG consumption is fixed: one draw per timer, one per direction choice and one per fire roll, all in tank order. The AI is pure and unit-tested with a stub RNG.
- All parameters are UNV tuning values. The owner tunes them in the native playtest (D2).

## 6. Spawner (GAME_DESIGN §4.4, Q6, Q11)

- **Roster:** the level's 20-enemy order (its `sequence`, or else a seeded shuffle of `roster` at stage start; D5).
- **Spawn points:** the three `E` blocks, cycled **center → right → left** (CC/UNV order).
- **Marker:** a spawn begins with a marker of `spawn_marker_ticks` = 60 at the point (`enemy_spawn_marker`). The marker blocks nothing. When it ends, the tank is placed if the spawn box is free (`tank_spawn`). Otherwise placement is deferred tick by tick. The rotation then advances.
- **Interval:** the next spawn begins `interval = max(spawn_interval_min, spawn_interval_base − spawn_interval_step · (stage − 1))` ticks after the previous begin. In 2P, the interval is scaled by `spawn_interval_2p_pct` (Q11).
- **Cap:** no spawn begins while `on_field + pending markers ≥ max_enemies` (4 in 1P, 6 in 2P).
- **Start:** the first spawn begins on tick 1. This is UNV, like all the values above (D3).

## 7. Level format and stages

- Profile `campaign`, as specified in TECHNICAL_DESIGN §9, now drives the game.
- **New optional field: `sequence`**, a 20-character string over `B F P A` whose counts must equal `roster`. Without it, the order is a seeded shuffle (D5). The validator gains one invalid fixture per new rule.
- **Two provisional stages,** original and drawn from scratch, never traced:
  - `01`: Basic- and Fast-heavy, a simple brick layout;
  - `02`: all four archetypes, steel, water, forest and ice, so that every terrain rule meets the AI.
  - Both are tagged provisional in their headers. G7 owns the final 50.
- The test arenas (`g1_arena`, `g2_terrain`, `g3_showcase`) stay as they are, with no HQ or enemies.

## 8. Presentation and app integration (existing assets only)

**Units:**
- archetype → sprite: Sentinel, Wasp, Hammer, Bastion;
- Armor hit points → Bastion stage `s4` (fresh) … `s1` (one hit left), which is ART_DIRECTION's "armor hit stages";
- shadows already exist per unit;
- correction: `config/presentation.lua` calls `s1` "fresh", but the atlas source has `s4 = fresh`. The showcase skin is fixed to `s4` in a presentation-only commit (the G3 smoke hash is unaffected: presentation is not hashed).

**Effects:**
- spawn: `spawn` and `spawn_mark`, from the marker events;
- `tank_destroyed`: the G3 explosion (flash, fireball, smoke, shock), scaled by the existing flash setting;
- enemy shots: the `enemy` bullet and trail variants;
- Power shots: the `power` variants;
- lights and bloom: from the same events, as in G3. Forest concealment (T2) applies to enemies unchanged and gets its own test.

**HQ:**
- the `hq` sprite, intact or destroyed, from `w.hq`;
- the beacon light only while the HQ is alive;
- `hq_destroyed` plays the existing explosion at the HQ. No new art is needed: the destroyed variant is frozen in the units atlas.

**HUD:**
- live **enemy reserve** and **stage** widgets, from world state;
- score and lives stay preview-only until G5. The G3 layout test is extended, not loosened.

**App:**
- `love . --stage=1 [--players=2]`. Arenas and F6 are unchanged; F7 also sets the player level in stage mode.
- Result overlay: `STAGE CLEAR` or `HQ DESTROYED`, with R to restart. It uses the existing `ui/text`. No menus.
- F8 recordings and replays carry `stage` and `players` in the header. The replay runner refuses a mismatch, as with `arena_id`.

No shader, atlas or palette change is planned, so neither Fable 5.2 nor an art gate is needed.

## 9. Event contract (for VFX now and G7 audio later)

Data only, appended in tick order:

| Event | Fields | Purpose |
|---|---|---|
| `enemy_spawn_marker` | `point`, `x`, `y`, `archetype` | marker VFX; spawn SFX |
| `tank_spawn` | `tank`, `archetype`, `x`, `y` | placement |
| `tank_hit` (existing) | adds `hp_left` | armor flash and stage change; hit SFX |
| `tank_destroyed` | `tank`, `archetype`, `by` | explosion; future score attribution (G5) |
| `hq_destroyed` | `by` | HQ sequence |
| `stage_clear` / `game_over` | `stage`, `reason` | result overlay; jingles (G7) |

GAME_DESIGN §8 is amended with these names. The existing event names are unchanged.

## 10. Tests: they must prove the game works

**Scenarios** (busted, `sim.step` driven by InputFrames, invariants asserted every tick):
- per archetype: measured speed, bullet speed and hits to destroy (Armor takes 4 shots, with `hp_left` 3 → 0);
- an enemy bullet that reaches another enemy is consumed without damage (C3; it does not pass through);
- a player shot and an enemy shot each destroy the HQ: defeat in the same tick, then a frozen world;
- shooting the HQ enclosure open, then the HQ;
- victory after 20 kills plus 180 ticks; an HQ hit during the delay → defeat;
- spawner: rotation order; marker duration; deferral while occupied; caps of 4 and 6; the interval formula per stage and in 2P; every enemy spawned once and removed once; `sequence` and seeded-shuffle order.

**AI:**
- unit tests with a stub RNG: weights, timer, the re-pick when blocked, fire rolls;
- determinism: the same seed gives the same hash in two LuaJIT processes; different seeds diverge;
- liveness: a blocked enemy changes direction within one decision.

**Fuzz** (bounded, in `make check`): 32 seeds × stage 01 and 02 × 18,000 ticks with a scripted random player. Every invariant holds every tick; the outcome is reached or the roster advances.

**Golden replays** (new generator `tools/gen_g4_replay_inputs.lua`, checkpoints from `tools/update_goldens.lua`):
- `stage01_win`: a scripted defence that clears stage 01;
- `stage02_loss`: the HQ falls.

They prove the full loop end to end and are replayed in a second process.

**App and render:**
- presentation purity over the new goldens;
- enemy sprites, Bastion stages, the HQ variant, spawn markers and enemy concealment in forest;
- live HUD reserve;
- smoke adds `--stage=1` runs at every size with a new pinned hash; render-check adds stage 01 to its arenas.

**Mutations:** `tools/g4_mutations.sh`, about 15 rule mutations, each of which must be detected. Examples: the rotation order, the cap, Armor hits, the HQ faction rule, the outcome tick, the clear delay, AI RNG order, `sequence` validation.

**Regression:** every bug fixed gets a test (owner rule). No test is weakened or skipped.

## 11. Native acceptance (one session)

`docs/acceptance/G4-macos.md`, run once at the reviewed HEAD:
1. **Runner:** the G3 runner, generalised to take a milestone, runs `gate soak` with the soak on stage 02 at 60 Hz. It is judged against **every** C7 budget, including draw submission p95 ≤ 4 ms (no exception).
2. **Manual playtest (about 15 minutes):** play stages 01 and 02 in 1P and once in 2P. Check the AI feel, the archetype speeds, the spawn pacing, and the readability of enemies, armor stages, the spawn marker, the HQ destruction and the result overlay. Then sign off or adjust the UNV tuning values (D1–D3).

No captures and no separate perf runs. A FAIL goes to the owner with the data; there is no rerun without a decision.

## 12. Owner decisions

| # | Decision | Recommendation |
|---|---|---|
| D1 | Archetype values in §4 (speeds 3/6/4/3, Power fast bullets, Armor 4 hits, 1 bullet each) as UNV placeholders, tuned in the native playtest | Approve |
| D2 | The AI rule of §5 (random walk, HQ bias, player-focus chance, periodic fire roll), parameters UNV | Approve |
| D3 | Spawner: rotation center→right→left, 60-tick marker, interval formula, 2P scaling, 4/6 cap, first spawn on tick 1 | Approve |
| D4 | G4 defeat only by HQ destruction; players respawn without limit after `player_respawn_delay`; lives, spawn shield and "all players out of lives" arrive in G5 | Approve (keeps G5 scope intact) |
| D5 | Level format: optional `sequence`, else a seeded shuffle; two provisional stages `01` and `02` | Approve |
| D6 | An enemy bullet reaching an enemy is consumed without effect; the HQ is destroyed by a bullet of either faction | Approve (classic rule, UNV detail) |
| D7 | Outcome: freeze on outcome; 180-tick clear delay; defeat wins over a pending clear | Approve |
| D8 | G4 values go in `config/tuning.lua`, so the 9 goldens get a `tuning_id`-only regeneration with identical checkpoints (the G2 precedent) | Approve |
| D9 | One native session (§11), no art gate, every C7 budget at 4 ms | Approve |

## 13. Work order

1. Contract commit: GAME_DESIGN §4.4, §8, §10 and TECHNICAL_DESIGN §5, §9 amendments, per the approved decisions.
2. Sim: archetypes and tuning, hit points, HQ, outcome. Goldens: `tuning_id`-only regeneration.
3. Spawner and roster; level `sequence`, validator and fixtures.
4. AI.
5. Stages 01 and 02; fuzz, scenarios, golden generator and goldens.
6. App stage state, HUD, overlay, render integration, smoke and render-check.
7. Mutations, evidence, Draft PR, then the independent review.

**Models:**
- Opus: sim, AI and the review;
- Sonnet: validator fixtures, golden-generator boilerplate and doc formatting;
- Fable 5.2: not needed (no shaders).

## 14. Risks

- **Draw submission p95 vs 4 ms.** G3 measured 4.492 ms at `ae1c0da`, and G4 adds up to 6 enemies plus their bullets and effects. Mitigations:
  - keep the draw-call and canvas-switch counts flat: batch the enemies into the existing sprite pass, and add no new canvases or passes;
  - a sandbox structural check of the counts on a stage-02 stress script.

  Native timing can only be judged natively. A native FAIL would need a bounded, owner-authorised fix pass.
- **AI feel.** A random walk can look aimless or stall on mazes. Mitigations: the bias and timer values are tunable, and the liveness and fuzz tests catch stalls. Pathfinding stays out unless the owner asks for it.
- **Golden churn.** The `tuning_id`-only regeneration is mechanical. A test asserts that the old checkpoints are byte-identical.

## 15. Owner approval and binding contract clarifications (C1–C7)

The owner approved D1–D9 on 2026-12-07 (Product First / Fast Track: no BMAD, no new CI infrastructure, no intermediate approval gates, no art rounds), subject to the clarifications below. They are binding and override §1–§14 where they differ. Every value marked UNV is an initial developer choice (C1 grants developer autonomy for the AI, spawner and respawn values); the owner tunes them in the native playtest.

### 15.1 Tuning values (all integers, `config/tuning.lua`)

Archetype lists are indexed in roster order: **basic, fast, power, armor**.

| Key | Value | Provenance | Meaning |
|---|---|---|---|
| `enemy_speed` | {3, 6, 4, 3} | UNV (owner-approved initial, C3) | u/tick |
| `enemy_hp` | {1, 1, 1, 4} | UNV (Armor 4 is CC; owner-approved, C3) | hits to destroy |
| `enemy_fire_permille` | {300, 300, 400, 300} | UNV | fire chance per fire roll, ‰ |
| `ai_decision_period` | 16 | UNV | ticks between fire rolls |
| `ai_turn_min`, `ai_turn_max` | 48, 160 | UNV | voluntary direction timer range, ticks (min ≤ max is validated) |
| `ai_bias_target`, `ai_bias_other` | 2, 1 | UNV | direction weights (`ai_bias_other` ≥ 1) |
| `ai_player_focus` | 250 | UNV | ‰ chance that a decision targets the nearest player |
| `spawn_marker_ticks` | 60 | UNV (D3) | marker duration |
| `spawn_interval_base`, `spawn_interval_step`, `spawn_interval_min` | 180, 4, 60 | UNV | interval formula (§6) |
| `spawn_interval_2p_pct` | 75 | UNV (Q11) | 2P interval scale, % |
| `max_enemies_1p`, `max_enemies_2p` | 4, 6 | UNV (Q6, D3) | field cap |
| `stage_clear_delay` | 180 | UNV (D7) | ticks from the 20th removal to victory |
| `player_respawn_delay` | 60 | UNV | campaign respawn delay after a hit (arenas keep T + 1) |

Speeds in tiles/s: 0.70 / 1.41 / 0.94 / 0.70. Interval at stage 1: 180 ticks (3 s) in 1P, 135 in 2P; stage 2: 176 / 132.

### 15.2 C1 — Deterministic enemy AI

Per enemy tank: `ai_dir` (the direction it drives), `ai_turn` (ticks until a voluntary re-pick), `ai_fire_in` (ticks until the next fire roll), `ai_blocked` (its last movement made no progress) and `ai_fire` (a fire request for this tick's spawn phase). At spawn: `ai_dir = "down"` (the spawn facing), `ai_turn = 0`, `ai_fire_in = ai_decision_period`, `ai_blocked = false`, `ai_fire = false`. No RNG is drawn at spawn.

**AI phase** (tick order step 2), for each present enemy in tank-list order (= spawn order):
1. `ai_turn ← ai_turn − 1`. A **decision** is due when `ai_turn ≤ 0` **or** `ai_blocked`. Both conditions trigger the same single decision; `ai_blocked` is then cleared.
2. If a decision is due, exactly three draws, in this order:
   1. **focus roll** `rng:range(1, 1000)`, always drawn. The target is the nearest present player if the roll ≤ `ai_player_focus` **and** at least one player is present; otherwise (roll above, or no player present: dead, respawning, or P2 absent in 1P) the target is the **HQ**.
   2. **direction roll** `rng:range(1, total)` over the weights below, picked by cumulative weight in the fixed order up, right, down, left;
   3. **timer roll** `ai_turn ← rng:range(ai_turn_min, ai_turn_max)`.
3. `ai_fire_in ← ai_fire_in − 1`. If it reaches 0: **fire roll** `rng:range(1, 1000)`, always drawn (whether or not a bullet slot is free); `ai_fire ← roll ≤ enemy_fire_permille[archetype]`; `ai_fire_in ← ai_decision_period`. The spawn phase fires only if `ai_fire` is set and a slot is free (`bullets.try_fire`), then clears `ai_fire`.

Draws are counted as `range` calls (`range` may consume more than one xorshift step by rejection sampling, which is part of the RNG, not of this order).

**Weights.** Centres in u: tank `(x + 128, y + 128)`, HQ and players likewise. `dx = target_cx − tank_cx`, `dy = target_cy − tank_cy`. An axis is **aligned** when `|d| < 128` (half a tile, the snap grid, a contract constant `ai.ALIGN`). A direction gets `ai_bias_target` when it points along a non-aligned axis toward the target (right for `dx ≥ 128`, left for `dx ≤ −128`, down for `dy ≥ 128`, up for `dy ≤ −128`); every other direction gets `ai_bias_other`. With one axis aligned, only one direction is biased; with both aligned, none (uniform). **Exclusion:** when the decision was triggered by `ai_blocked`, the blocked direction (the current `ai_dir`) gets weight 0. Because `ai_bias_other ≥ 1`, at least three directions keep a positive weight, so a pick always exists and a blocked enemy never re-picks the direction that just failed.

**Nearest player:** Manhattan distance between centres; a tie goes to the lower slot (P1). Only present players count.

**Movement and blocking** (tick order step 3): every present enemy calls `move.tank_tick(w, t, ai_dir, enemy_speed[archetype])` (snap, clamp to contact, ice and slides exactly as for players). Then `ai_blocked ← (position unchanged) and (no slide was active at the start of the tick)`. So:
- a blocked snap (the tank turns in place) or a 0 u move is **blocked**, and the next tick re-picks with that direction excluded;
- a tick spent in an ice slide is **never** blocked (the slide moves the tank or ends at contact; the decision waits for normal driving);
- a successful snap without forward movement changes the position, so it is not blocked; if the tank then cannot move, the following tick is.

### 15.3 C2 — HQ collision contract

- **Tanks:** the HQ box (256 × 256 u at the `H` block) blocks movement, snapping, spawning and respawning like a solid, **alive or destroyed** (`move.box_blocked`, `move.free_distance`). Invariant: no tank overlaps the HQ.
- **Bullets.** The existing resolution order is unchanged: (b) opposing bullet cancellation, (c) tank hits, then (d), which now resolves per bullet with this precedence: **bounds → terrain (bullet-blocking cells, with destruction) → HQ**. A bullet that overlaps any bullet-blocking cell in step (d) is a terrain hit, even if it also overlaps the HQ box, so an intact or partial brick enclosure always protects the HQ. A bullet that overlaps the HQ box and no blocking cell is an HQ hit: it is consumed (`bullet_hit_hq`), destroys no terrain, and destroys the HQ if it is intact. The HQ blocks bullets after destruction too (they are consumed with `destroyed = false`).
- **Muzzle (spawn phase):** `try_fire` resolves the new bullet in the same order: opposing bullets, tanks, bounds, terrain (into the spawn-phase batch), HQ. A point-blank shot into the HQ destroys it at once.
- **Simultaneous impacts.** HQ hits are applied in resolution order: tank order in the spawn phase, bullet order in each (d). Every bullet that reaches the HQ step is consumed. The first one that meets the intact HQ destroys it and is the **attribution** (`hq_destroyed.by` = its owner tank id, plus `by_kind`, `by_slot` or `by_archetype`); every later one in the same or a later batch meets the destroyed HQ and is only consumed. `hq_destroyed` is therefore emitted exactly once.
- **Outcome.** Defeat is set in the outcome phase of the same tick (invariant 7) and emits `game_over` once. The outcome phase tests defeat **before** victory, so defeat wins over a pending clear, including when the HQ falls on the exact clear-deadline tick.
- Terrain destruction keeps its G2 batch semantics (C1 of G2) unchanged: the HQ is not a cell and never takes part in a terrain batch.

### 15.4 C3 — Archetypes and damage

- Speeds 3/6/4/3, HP 1/1/1/4 (§15.1). Every enemy has one active bullet.
- **Projectile properties stay distinct:** the speed is the sim's `bullet_speed_fast` for Power (Hammer) and `bullet_speed_normal` otherwise; `power` (steel breaking) is **never** set on an enemy bullet; the presentation skin comes from the shooter's archetype (`b.archetype`, recorded on the bullet at fire time) through `config/presentation.lua`, never from speed or power.
- **Enemy bullet vs another enemy:** consumed, `tank_hit` with `friendly = true`, no damage (it does not pass through). This replaces "passes through" in §10.
- **Damage granularity.** An effective hostile hit removes exactly 1 HP. The G1 rules are unchanged: in each bullet sub-step (c) every bullet overlapping a tank is consumed and the tank is hit **at most once** (the first hostile bullet in bullet order is the effective hit, a friendly one only if none is hostile). So two player bullets entering an Armor in the same sub-step cost it 1 HP, not 2. In the spawn phase every muzzle impact resolves at once, so two point-blank shots of the same spawn phase (P1, then P2) cost 2 HP.
- **Removal boundary.** At 0 HP the enemy is `dead`: from that moment it is not a bullet target, and at the end of that sub-step (or at once, for a muzzle hit) it stops being present, so it no longer blocks movement or bullets and does not fire later in the same spawn phase. It leaves the tank list in the removals phase of the same tick. Players keep the G1 behaviour (`hit_pending`).
- **Bastion presentation:** HP 4 → `s4` (fresh), 3 → `s3`, 2 → `s2`, 1 → `s1`. The G3 showcase skin is corrected from `s1` to `s4` (presentation only; the showcase golden and smoke hash are unaffected).

### 15.5 C4 — Spawner and world lifecycle

- **Entity identity.** `w.next_tank_id` is monotonic. Ids 1 and 2 are reserved for the player slots; enemies take 3, 4, … in spawn order and an id is never reused. `w.tanks` stays a dense array in id order (removal keeps order, never leaves holes); no code equates an array index with an id (presentation looks tanks up by id).
- **1P:** the P2 tank does not exist in the world: no movement, collision, firing, respawn or HUD state; P2 input is ignored and a 1P replay with P2 input is rejected.
- **Roster.** 20 entries: the level's `sequence`, else a Fisher–Yates shuffle of the roster counts (base order basic…, fast…, power…, armor…) drawn from the world RNG at world creation (19 `range` calls, `i = 20 … 2`, `j = range(1, i)`).
- **Points.** The three `E` blocks sorted left to right; the rotation is **center → right → left** (point indices 2, 3, 1).
- **At most one marker is pending at a time.** Spawner phase (tick order step 8), skipped entirely once the stage is terminal (HQ destroyed or outcome set):
  1. `cooldown ← max(0, cooldown − 1)`.
  2. **Pending marker:** `left ← left − 1`; when `left ≤ 0`, the tank is placed if its spawn box is free of tanks, blocking terrain, bounds and the HQ (`tank_spawn`, a new id, `spawned + 1`, marker cleared). Otherwise it stays pending with `left = 0` and is retried every tick at the same point, with `spawn_blocked` emitted once per marker. The roster entry is never lost and the rotation does not change.
  3. **Begin:** when no marker is pending (also right after a placement in step 2), `cooldown = 0`, `next ≤ 20` and `on_field < max_enemies` (4 in 1P, 6 in 2P): a marker for roster entry `next` starts at rotation point `rot` with `left = spawn_marker_ticks` (`enemy_spawn_marker`); **then** `next ← next + 1`, `rot ← rot mod 3 + 1` and `cooldown ← interval`. Roster position and rotation advance exactly when a marker begins.
- **Interval:** `interval = max(spawn_interval_min, spawn_interval_base − spawn_interval_step × (stage − 1))`, then in 2P `floor(interval × spawn_interval_2p_pct / 100)` (at least 1). It counts from the previous begin; a cooldown that expired while a begin was blocked (cap, pending or deferred marker) stays at 0 and allows exactly one begin when the block clears. There is no catch-up: at most one marker begins per tick and at most one is pending, so a deferral never produces a burst.
- **Start:** `cooldown = 0`, so the first marker begins on tick 1.
- **Terminal:** no marker begins, advances or places after the HQ is destroyed or an outcome is set (the spawner and player-respawn phases are skipped).
- **Roster invariants** (asserted every tick): `0 ≤ destroyed ≤ spawned ≤ 20`; `next − 1 = spawned + (marker pending ? 1 : 0)`; the enemies in `w.tanks` are exactly `spawned − destroyed`, never more than the cap; every enemy id is spawned once and removed at most once (event-level, in tests); `victory ⇒ destroyed = 20`; `defeat ⇒ HQ destroyed` (the roster may be incomplete).
- **Players** respawn without limit (D4) after `player_respawn_delay` ticks, deferred tick by tick while the spawn box is occupied (G1-D2). Lives and spawn shields stay G5.

### 15.6 C5 — Replay, events and compatibility

- **Stage replay header:** `stage` (level id 1..50, the file `levels/NN.lua`), `players` (1 or 2) and `stage_id` (8 hex) instead of `arena`/`arena_id`. `stage_id` extends the battlefield identity to the authoritative campaign content and the player count: the cells, the player spawns, the HQ, the enemy spawn points in order, the roster counts, the optional `sequence`, the level id and `players`. The runner (and `update_goldens`, which never writes `stage_id`) rejects a missing or mismatched `stage_id`, a `players` value other than 1 or 2, and a 1P replay with any P2 input. Arena replays are unchanged.
- **F8** recordings, `replay.snapshot` and `src/app/session_recorder.lua` carry `stage`, `players` and `stage_id`; stage files are saved as `replays/stageNN-<stamp>-t<tick>.lua`.
- **Events** carry the immutable data presentation and future audio/scoring need after the entity is gone (all coordinates in u; boxes are top-left):

| Event | Fields |
|---|---|
| `enemy_spawn_marker` | `point`, `x`, `y`, `archetype`, `roster` |
| `spawn_blocked` | `point`, `x`, `y`, `roster` (once per deferred marker) |
| `tank_spawn` | `tank`, `archetype`, `x`, `y`, `point`, `roster` |
| `tank_hit` (existing) | unchanged; on an enemy target also `archetype`, `hp_left` |
| `tank_destroyed` | `tank`, `archetype`, `x`, `y`, `by`, `by_kind`, `by_slot` (player shooter) or `by_archetype` (enemy shooter), `bullet`, `hit_x`, `hit_y`, `roster` |
| `bullet_hit_hq` | `bullet`, `by`, `x`, `y` (bullet centre), `at_spawn`, `destroyed` (this bullet destroyed the HQ) |
| `hq_destroyed` | `x`, `y` (HQ box), `by`, `by_kind`, `by_slot` or `by_archetype`, `bullet` |
| `stage_clear` | `stage`, `players`, `reason = "roster_destroyed"` |
| `game_over` | `stage`, `players`, `reason = "hq_destroyed"` |

  Existing event names and fields are unchanged; a player hit stays a `tank_hit` (no `tank_destroyed`).
- **Golden compatibility:** the nine existing goldens keep every checkpoint (frozen in `tests/sim/g3_frozen_checkpoints.lua` at `94fe630` and compared by a test); only their `tuning_id` is regenerated by `tools/update_goldens.lua`. The three smoke hashes `581f15d4`, `ac2a42a0` and `615951bb` are unchanged.
- **Hash:** the campaign state is folded after every existing field, only for campaign worlds (arena worlds hash exactly as before): per enemy tank tag 121 + archetype, HP and the AI state (`ai_dir`, `ai_turn`, `ai_fire_in`, `ai_blocked`); per enemy bullet tag 112 + archetype; then tag 201 + stage, players, `next_tank_id`, the HQ (position, alive, attribution), the spawner (roster, `next`, `rot`, `cooldown`, `spawned`, `destroyed`, the pending marker), the outcome, its tick and the clear deadline.

### 15.7 C6 — Representative performance workload

- **Workload `stage02-2p`:** `love . --perf=N --stage=2 --players=2` (and `--soak=S`): the real stage 02 in 2P (6-enemy cap) with the committed tuning, real AI, spawner, armor, projectiles, terrain destruction, VFX and lighting. The players follow a deterministic patrol-and-fire script (`perf.stage_frame`). No presentation-only events are injected (the G3 arena stress injection stays for the arena workload only).
- **Benchmark-only restart:** in perf mode only, when the stage reaches an outcome the next tick restarts it (same stage and player count, seed + restart count), reusing the presentation's GPU resources so texture memory stays constant. Interactive play and replays never restart automatically.
- **Accounting:** the perf tick count is the monotonic loop tick, never the world tick. The report adds `workload`, `active_ticks`, `terminal_ticks`, `restarts`, enemy occupancy (mean, max, ticks at the cap) and combat counts (shots, enemy kills, armor hits, player hits, spawns, terrain cells destroyed, HQ hits). **Coverage is structural** and judged everywhere: the run fails as an invalid workload when terminal ticks exceed 1 % of the sample, the cap of 6 is never reached, or kills, armor hits, terrain destruction or spawns are absent. FPS never makes a dominated-by-idle run valid.
- Every C7 budget applies, including draw submission p95 ≤ 4 ms and the draw-call (≤ 100) and canvas-switch (≤ 12) limits, measured on this workload. Existing shaders and passes only; no new canvas, pass or art pipeline; no speculative optimisation.
- Coverage is proven in the sandbox (a pure-sim test of the workload and a sandbox perf run) before native acceptance.

### 15.8 C7 — Fast validation

- `make check` stays the mandatory gate. It runs a **gate fuzz tier**: stages 01 and 02 × 1P and 2P × 2 seeds × 3,000 ticks, all invariants asserted every tick.
- The **extended tier** (32 seeds × stages 01 and 02 × 18,000 ticks, in both player counts) runs from the same module (`tools/g4_fuzz.lua --tier=extended`) for the sandbox evidence before the independent review; it is not part of the gate.
- Both tiers assert every invariant on every tick. Existing regression tests, positive controls and mutation coverage are kept unchanged.
- Liveness is proven by targeted scenarios under controlled conditions (an enemy boxed on three sides leaves by the free side within its next decision; the spawner keeps spawning to the cap while the field is cleared), never by requiring a random player to win.
- Test durations are reported in the evidence.

### 15.9 Native acceptance (one session)

One session at the reviewed HEAD: the mandatory gate, one representative 60 Hz soak on the `stage02-2p` workload and one consolidated manual playtest of stages 01 and 02 in 1P and 2P. No repeated captures and no separate benchmark matrix. A failed mandatory budget is reported and stops for a bounded owner decision, without reruns or silent exceptions. If native tuning is adjusted, the exact owner-approved values are recorded and only legitimately affected goldens are regenerated.

## 16. As built (implementation notes on `g4/enemies-hq`)

These notes record implementation choices made inside the approved contract (§15). None changes a rule, an invariant or an approved value; the two presentation/app choices marked **(deviation)** are called out in the PR for the owner.

**Simulation.** New modules `src/sim/ai.lua` (C1), `src/sim/hq.lua` (C2), `src/sim/archetypes.lua` (C3 constants) and `src/sim/stage.lua` (C4: roster, spawner, removals, outcome, campaign hash and invariants). The tick order is TECHNICAL_DESIGN §5's. The hash covers more than the §15.6 summary lists, so that every piece of campaign state is folded (proved field by field by `tests/sim/stage_replay_spec.lua`): per enemy also `roster`, `ai_fire` and `dead`; for the HQ also the destroying bullet id and `destroyed_tick`. `config/tuning.lua` has `tuning_id` `26a231f3` (was `949c2b01`); every value is §15.1's.

**Stages.** `levels/01.lua` "Opening Gate" (classic, roster 12/6/2/0 with a fixed `sequence`) and `levels/02.lua` "Frost Line" (roster 8/5/4/3, seeded shuffle; steel, water, forest and ice). Both are original, drawn from scratch and PROVISIONAL (G6 replaces the campaign set).

**Stage bot.** `src/app/stage_bot.lua` (pure Lua) is the deterministic player script for the C6 workload (`perf.stage_frame`), the fuzz driver and the stage golden inputs: each present player turns to and fires at an enemy in its line, otherwise drives toward the enemy nearest the HQ, with a 24-tick detour when blocked. It is a test driver, not game AI. Observed sandbox win rates over 8 seeds with the UNV values: stage 01 1P 0/8, 2P 6/8; stage 02 1P 1/8, 2P 3/8. This is a balance observation for the native playtest, not a defect: the bot is not a human player, and C7 never requires a random player to win.

**Fuzz.** `tools/g4_fuzz.lua`: the driver alternates segments of 30–240 ticks of bot play (3 in 4) and random input from its own RNG; a stage that reaches its outcome is checked frozen for 30 ticks (the hash changes only by the tick) and then restarted with a new seed. Every tick asserts `sim.violations`, the terrain invariants and the event rules (spawned once, ids monotonic, destroyed only after spawn and once, one outcome event).

**Replays.** A stage replay may carry `player_level` (F7 works in stage mode, §8), and the runner replays it. Golden `stage01_win` (2P, seed 1, victory) and `stage02_loss` (1P, seed 1, defeat at tick 4152: a Basic enemy shot destroys the HQ) are generated from bot inputs by `tools/gen_g4_replay_inputs.lua`, then their checkpoints by `tools/update_goldens.lua`.

**App and presentation.**
- `--stage=1|2 [--players=1|2]`; `--stage` cannot be combined with `--arena`, `--script`, `--render-check`, `--shader-check` or `--hud-preview`, and `--players` applies to `--stage` only.
- **(deviation)** In stage mode **F6 cycles the stages** (01 ↔ 02, same player count). §8 said "F6 unchanged": it still cycles the arenas in arena mode. **R** restarts after an outcome; **F2** restarts at any time.
- HUD in stage mode: the left plate shows `STAGE NN` and the stage name; the right plate shows the enemy reserve, the enemies on the field and the enemies destroyed, all from world state. Score and lives stay preview-only. Result overlay: a centred box with `STAGE CLEAR` (gold) or `HQ DESTROYED` (red) and `PRESS R TO RESTART`, drawn after the post blit with the existing `ui/text` glyphs.
- Enemies: Sentinel/Wasp/Hammer/Bastion sprites (Bastion `s4`…`s1` by HP); hit flashes are derived from the sprite (`skin_flash`, as for the G3 skins). **(deviation, presentation only)** Projectile skins by archetype: Hammer fires the existing `power` variant, every other enemy the `enemy` variant (C3: never from speed or steel power).
- Effects are keyed by event data (explosions at the event's box, so a removed enemy still explodes in place); the spawn marker is read from `world.spawner.marker`; the HQ decor switches to `destroyed` and its beacon goes out.
- Smoke: a fourth target, `stage01` (`--stage=1 --players=2`), at every window size and post off, pinned in `tools/lib/smoke_expect.sh` (`p1=744,2816 p2=2328,2816 hash=f6f0f0c0`). The three G1–G3 pins are unchanged.

**Performance workload.** `love . --perf=N|--soak=S --stage=2 --players=2`. Coverage is counted over the sampled ticks only. A run too short to see the stage develop (e.g. 1,200 frames ≈ 920 ticks: no kill yet) is correctly an invalid workload; the native soak (600 s) covers several stages. Sandbox: 9,000 pure-sim ticks reach the 6-enemy cap with ≥ 10 kills, armor hits, terrain destruction and one terminal tick per restart (`tests/app/stage_workload_spec.lua`); 36,000 ticks (a 10-minute soak) gave 12 restarts, 12 terminal ticks (0.03 %), mean occupancy 3.74, 17 % of ticks at the cap, 162 kills, 86 armor hits and 2,342 cells destroyed.

**Validation tooling.** `tools/g4_mutations.sh` (28 single-edit mutations over C1–C7, the HUD and the workload gate; each must be detected) and `tools/g4_native_acceptance.sh` (gate and the `stage02-2p` soak; `docs/acceptance/G4-macos.md`).

## 17. Independent review fix pass (2026-12-08)

The independent review of `13d57f8` accepted the core implementation and its direction and asked for one consolidated fix pass (P2-1 to P2-3 and native-performance preparation). Owner decisions recorded with the review:

- F6 cycling the campaign stages in stage mode: **APPROVED** (was the §16 deviation).
- Hammer using the existing `power` projectile skin: **APPROVED** (presentation only; Hammer still never breaks steel).
- Bastion armor presentation `s4` (fresh) to `s1`: **APPROVED**.
- The UNV balance values stay until the owner playtest; no balance change based on bot win rates alone.
- The C7 budgets are unchanged (draw submission p95 ≤ 4 ms, draw calls ≤ 100, …). The G3 performance exception (F-02) does not carry into G4.

Fixes:

- **P2-1, 1P F8 recordings.** The arena state plays a 1P stage with P2 input neutral (`arena.one_player_frame`, into a table the state reuses: the caller's InputFrame is never modified, the tick allocates nothing) before both `sim.step` and the compact recorder. The replay validator is unchanged. Arenas and 2P stages keep P2 input. Regression: `tests/app/stage_mode_spec.lua` (1P with non-neutral P2 direction and fire, saved through the real F8 path and `replay_store`, decoded, `replay.check` and `replay.verify` pass, frames and checkpoints equal a neutral-P2 run; 2P and arena recordings still carry P2 input and it changes the simulation).
- **P2-2, concealment of a shooter destroyed in the same tick.** The `shot` event additionally carries `tank_x`, `tank_y`, the shooter's box when it fired (immutable numbers; every existing field and its meaning is unchanged; events are not hashed, so no checkpoint or smoke hash changes). `fx.source_hidden` judges a shot by that box; presentation-only shot events without it (review sheets, perf stress proxies) keep the previous lookup. The presentation's bullet-owner map is also cleared on `bullet_hit_hq`, like the other terminal bullet events. Regression: `tests/render/shot_concealment_spec.lua` (an enemy fully under the canopy, its muzzle outside it, fires and is destroyed in the same real sim tick: no muzzle layer, no particle on open ground, no light or emissive; the pre-fix event shape is shown to leak; a living hidden shooter; a visible shooter as positive control; the HQ-hit owner cleanup).
- **P2-3, campaign real-app render check.** `--render-check` opens a stage golden's campaign stage and player count; `--render-check-ticks=N` bounds it to the golden's first N ticks. `tools/render_check.sh` runs the first 360 ticks of `stage01_win` (2P: the first enemy spawns at tick 61, brick is destroyed from tick 116, six checkpoints), adding to checks 1–4 the selection identity (stage, players, `stage_id`, `tuning_id`, at tick 1 and after the F6 cycle), every visible enemy drawn at its box (at least 144 of its 576 pixels differ from the terrain cache) and the requirement that enemies spawned, terrain was destroyed and the cache took dirty updates; F6 then cycles the stages. The stale-cache fault proof also runs on the campaign. The five pre-G4 goldens and the missed-event recovery proofs are unchanged.
- **Native performance preparation.** `tools/g4_native_acceptance.sh` passes `--post=on --preset=balanced` explicitly and reads the soak report's physical `window:`, `post:` and `vsync:` lines: anything but physical 2560 × 1440 with lights and bloom on, the Balanced preset and vsync on is **SETUP INVALID** (exit 3) and never counts as the 1440p acceptance. The window is given in points (`G4_ACCEPT_WINDOW`, default `1280x720`, which a Retina display at 2× makes 2560 × 1440; on a 1× display `G4_ACCEPT_WINDOW=2560x1440`).

## 18. Native findings fix pass (2026-12-08)

The first native run at `f44dd22` (`native-evidence/g4-native-f44dd226ac86-20261208-213120/`, preserved unchanged; its SHA256SUMS is recorded in `docs/evidence/native-sums/`) **accepted the native gate** (810 tests, lint, 17/17 smoke with the four pins unchanged, campaign render check, shader check 28/28 + 4 fallbacks, simulated HiDPI, injected keys, isolation). The soak was **FAIL / SETUP INVALID**: physical 2560 × 1440, Balanced, lights and bloom, vsync on, but the window's display reported and presented **120 Hz** (Apple M3 Pro, four displays connected); draw calls max **102** (budget 100), and the timing budgets failed at 120 Hz (longest interval 101.1 ms, 98.99 ms of it in present; missed-vsync proxy 0.426 %; 0.039 s of dropped simulation time). Those verdicts stand; the present stalls are not attributed to macOS or its driver. The C7 budgets are unchanged and the G3 exception does not apply.

- **N1, refresh-rate preflight.** The runner checked the refresh rate only in the soak's own report, after the 600 s run: only the LÖVE window knows which display it opened on (the main display) and the rate it presents at. The soak step now starts with a 5 s soak with the soak's own arguments and checks its report (`setup_check`: reported and measured refresh rate, physical pixels, post with Balanced, vsync); a setup the soak would report SETUP INVALID stops the runner before the measured soak. The soak's own report is still checked the same way. `G4_ACCEPT_EXPECT_HZ` defaults to 60 on macOS. `docs/acceptance/G4-macos.md` explains the ProMotion and main-display setup.
- **N2, draw calls.** A deterministic sandbox reproduction of the full workload (the real app in its stage02-2p perf mode, advanced one simulation tick per frame: every tick the native soak simulated is rendered once) reproduced the native soak exactly: draw calls max **102**, mean 60.2; 12 restarts, 5 victories, 7 defeats, 162 kills, 87 armor hits. The peak frames (ticks 30553–30560 and 2668: about 118 particles, 30–31 lights, 17–19 emissive sources) spent 29–31 draw calls in the light-stamp pass and about 9 on emissive stamps (5 and about 1 in an ordinary frame); the HUD is a constant 30. Cause: every stamp size was its own image, so each change of size broke LÖVE's automatic batch. Fix (`src/render/post.lua`, Lua only, no shader change): every stamp of `lights.stamp_set` and every emissive stamp is a quad of one stamp atlas built up front, with a one-texel transparent border (a zero texel adds nothing under blend add); same texels, positions, blend and draw order; a stamp outside the set (never in play) still gets its own image. Result on the same 36,000 ticks: max **81**, mean 56.9, identical workload; the captured screens of ticks 2660–2670 and 30550–30560 are byte-identical before and after (real GL, software). Texture memory 9.42 → 9.53 MiB, constant in play.


## 19. Owner decision: refresh-rate independence (2026-12-09)

**Decision (owner, 2026-12-09).** The owner rejects the requirement to switch the display to 60 Hz or disconnect external monitors for native acceptance: Eagle Defense adapts to the player's hardware. Product requirements: a fixed deterministic simulation at 60 ticks per second; rendering independent of the simulation rate; standard and high-refresh displays (60, 75, 100, 120, 144, 165, 240 Hz), mixed-refresh multi-monitor setups, ProMotion and variable refresh; no required OS display changes; configurable vsync and optional FPS limits (player-facing settings in G8); identical gameplay speed, AI, collisions and replay determinism at every rendering rate. **G4 acceptance amendment:** the mandatory 60 Hz requirement is removed; the N1 preflight no longer rejects a display only for its refresh rate; the actual refresh rate and measured presentation cadence are still reported, distinguishing fixed refresh, variable refresh and intentional frame-rate limits; all native evidence and the historical FAIL / SETUP INVALID verdicts are preserved; no structural or timing budget is relaxed. The owner runs **one** final native soak in the normal workstation configuration (all four monitors, native refresh rate, 1440p physical, Balanced). No further full native gate unless a material simulation change requires it. No G5 features, no merge.

### 19.1 Investigation

**The game was already refresh-rate independent by construction** (since G0), and nothing in the simulation changes in this pass:

- `src/core/loop.lua` accumulates wall time and runs whole 1/60 s ticks; `sim.step(world, frame)` never receives a frame delta. Frame deltas are clamped to 0.25 s and at most 5 ticks run per frame (the catch-up limit).
- Input is sampled once per tick (`App.mapper:update(App.devices:sample())` in `on_tick`), and the mapper latches a press and release that both happen between two ticks (`src/input/mapper.lua` rule 4), so a tap is not lost at any frame rate.
- The presentation (effects, particles, track animation, HUD counters, the terrain cache's dirty set) advances in the state's `tick`, from that tick's events; `draw` only reads. No wall clock is read in `src/sim`, `src/render` or `src/ui` (the only clock reads are app timing: `src/app/app.lua`, `perf.lua`, `shader_check.lua`).
- Native data agrees: the 120 Hz soak at `f44dd22` simulated 35,997 ticks in 600.00 s (59.99 Hz); the 60 Hz soaks 36,000 (60.00 Hz).

**What was refresh-rate dependent** was the acceptance, and one measurement:

1. The runner required 60 Hz (`G4_ACCEPT_EXPECT_HZ` defaulted to 60 on macOS): removed (§19.2).
2. The update budget (p95 ≤ 2 ms) was computed over all frames. Above 60 Hz many frames run no tick (half at 120 Hz, three in four at 240 Hz) and spend about 0.002 ms in update, so the p95 slid toward those frames: a silently looser budget at a higher refresh rate. It is now judged over the frames that ran at least one tick (§19.2). The historical reports are not recomputed (the histograms are over all frames) and their verdicts stand.
3. Presentation without interpolation: at rates that are not a multiple of 60 (75, 100, 144, 165 Hz) a simulation state stays on screen for an uneven number of refreshes (at 144 Hz: 2 or 3, 13.9 or 20.8 ms), a slight motion judder; at 60, 120 and 240 Hz it is even. Gameplay is unaffected. Not changed (the owner asked for no interpolation unless genuinely necessary); a presentation-only interpolation from `loop:alpha()` stays a G8 option (§19.5).

**Dropped simulation time** comes from the catch-up limit, not from the refresh rate: a frame interval longer than about 83 ms (5 ticks plus the accumulator) runs 5 ticks and drops the rest. The 0.039 s at `f44dd22` are two present stalls of 101.1 and 100.6 ms (about 17–18 ms each, plus a little); the 0.027 s in the G3 120 Hz soak at `b571bf0` a 110.1 ms interval. An 83 ms stall is 5 refreshes at 60 Hz and 10 at 120 Hz: the same wall time. Dropped time delays the game for that moment; it never changes a tick's input or result, so replays are unaffected (proved in `tests/app/cadence_spec.lua`).

**Long intervals (native data; not conclusively attributed).**

| Run | Refresh | Displays | Workload | Longest interval | Dropped |
|---|---|---|---|---|---|
| G3 `b571bf0` soak | 120 Hz | 4 | arena stress | 110.09 ms | 0.027 s |
| G3 `b571bf0` 60 Hz soak (185843) | 60 Hz | 1 | arena stress | 68.16 ms | 0 |
| G3 `ae1c0da` soak | 60 Hz | 1 | arena stress | 47.27 ms (present 43.33) | 0 |
| G4 `f44dd22` soak | 120 Hz | 4 | stage02-2p | 101.12 ms (present 98.99) | 0.039 s |
| G4 `59a1c8c` preflights (5 s) | 120 Hz | 4 | stage02-2p | 22.61 ms; 83.53 ms (draw 80.66) | 0 |

- Of the 32 longest intervals at `f44dd22` (all ≥ 27 ms), 29 are dominated by `present` (update 0.002–0.53 ms, draw 1.4–3.7 ms) and 3 by `update` (41–57 ms).
- The 3 update-dominated ones are at ticks 4373, 15594 and 24732: exactly 3 of the 12 benchmark restarts (a deterministic sandbox replay of the workload restarts at ticks 4373, 7217, 8600, 10483, 12174, 15594, 17944, 22268, 24732, 28534, 32638, 34783). A restart rebuilds the world and the presentation within one tick (in play: R or F2 on the result screen). This is a restart hitch, not a refresh-rate effect.
- The present-dominated ones come in bursts about 5 s apart: at 125.5, 140.5, 150.5, 155.6, 160.8, 165.8, 175.8, 180.8, 185.8 and 190.8 s and at 499.5, 504.6 and 509.6 s of the sample, several as two long frames within 50–70 ms; the others are scattered. Their ticks show no link to simulation events (the deterministic replay gives no events at all within 3 ticks of most of them, and the event types near the others occur at their baseline frequency). A cause in the game's per-tick work would follow the workload, which is stationary over the 600 s (a restart every ~50 s), not two bursts with a ~5 s spacing. This points to activity outside the game's own per-frame CPU work (operating system, window compositing, the other displays, GPU power management or a background process), but the data cannot say which, and **120 Hz and the four displays were never separated**: every 120 Hz run had four displays, every 60 Hz run one. Present stalls also occur at 60 Hz with one display (43.3 ms in `ae1c0da`), shorter in those runs. ProMotion, macOS and the external monitors are therefore **not** named as the cause.
- The 83.5 ms interval in one `59a1c8c` preflight was spent in draw submission (80.7 ms, tick 261, 3.3 s into the run); the other preflight and the 600 s soak (draw max 7.7 ms) show nothing like it. Unattributed (one-off CPU-side submission stall; first-use driver work is possible but unproven).
- For the final soak the report adds `sample_started` (local wall-clock start of the sample), so each long interval's `elapsed_s` can be matched with the system's own logs if the owner wants to look (for example `log show --start … --end …`); no extra run is required for that.

**Frame limiter (evaluated).** Justified as an option: with vsync off the game runs uncapped (G3 native at 1440p: p50 2.25–3.01 ms, several hundred frames per second, power and heat on a laptop), and players on high-refresh or variable-refresh displays may want a cap; the product requirements list optional limits. Implemented off by default, command line only (§19.2); it is not used by the acceptance soak, and there is no global 60 FPS cap.

**Vsync.** On by default (`conf.lua`), `--vsync=on|off`. Adaptive vsync (LÖVE's `-1`) is not added: unverified on macOS; a G8 settings option.

### 19.2 Changes (no simulation, tuning, asset, shader or golden change)

- `tools/g4_native_acceptance.sh`: no refresh rate is required by default on any platform; `G4_ACCEPT_EXPECT_HZ=N` remains an optional targeted check. The preflight still requires physical 2560 × 1440, post with Balanced and vsync on, and now notes the reported rate, the measured rate, `fps_limit` and `pacing`. The summary adds `sample_started`, `pacing` and `update_ms` for the soak.
- `src/app/perf.lua`: a `pacing` field classifies the run (`M.pacing`): **fixed refresh** (presenting at the reported rate, within 5 %), **variable or unmatched refresh** (another rate: VRR, or frames not held at the display rate; LÖVE 11.5 cannot tell them apart, so such a run stays INCOMPLETE or FAIL, never PASS, as before), **frame-rate limit** (an active limit below the refresh rate or with vsync off: the missed-frame proxy is judged against the limit's interval, and a limit not held is INCOMPLETE), **uncapped** (vsync off, no limit: the proxy is not judged, as before) and **unknown** (no reported rate: INCOMPLETE, as before). `update_ms` is over the frames that ran at least one tick (with the count of frames that ran none). New fields `fps_limit`, `limiter_ms` and `sample_started`; the limiter's sleep is its own part of a frame's breakdown (`limiter=`, only when a limit is active), so `unaccounted` keeps its meaning. Budgets unchanged: update p95 ≤ 2 ms, draw submission p95 ≤ 4 ms, draw calls ≤ 100, canvas switches ≤ 12, Lua heap growth ≤ 256 KiB, texture memory unchanged, no dropped simulation time, missed-vsync proxy ≤ 0.1 % of presented frames, soak longest interval ≤ 50 ms.
- `src/core/pacer.lua` (new, pure) and `--fps-limit=N|off` (30–1000 Hz, default off; `src/app/args.lua`, `src/app/app.lua`): frames start on a grid at the limit; a frame later than one period restarts the grid (no burst); the sleep replaces the loop's 1 ms idle sleep. Rendering only.
- `src/app/app.lua`: the main-loop comment states the refresh-rate contract; the perf environment reports the window's actual vsync.

### 19.3 Validation (sandbox)

- `tests/app/cadence_spec.lua` (scenario): the goldens `stage01_win` (2P victory), `stage02_loss` (1P defeat) and `g3_showcase` through the real `src/core/loop.lua` and the real app state (simulation and presentation) at 60, 75, 100, 120, 144, 165 and 240 Hz, 30 Hz, random 2–40 ms jitter, a variable-refresh glide 48–144 Hz and 144 Hz with stalls of 40, 70, 84, 100 and 250 ms and 2 s: the same state hash on **every tick**, every recorded checkpoint, the same outcome and the same presentation state; at 60 Hz and above never more than one tick per frame and no dropped time; ticks × step + dropped + accumulator equals the rendered time exactly; a stall's backlog never reaches the next frame. The real `App.frame` path with keyboard events through the real devices and mapper gives the same InputFrame and state on every tick at 60–240 Hz, and a tap that starts and ends between two ticks at 240 Hz is kept. With the graphics stub, a frame that ran no tick draws exactly what the frame before it drew, and every tick draws the same at 60, 144 and 240 Hz and under jitter (draws into the terrain cache excluded: the first draw after a terrain change updates the cache, later redraws reuse it).
- `tests/core/pacer_spec.lua`, `tests/app/perf_spec.lua` (pacing classes at 60–240 Hz, the update budget not loosened at 120 and 240 Hz, the limit judged against its interval, variable refresh never PASS), `tests/app/args_spec.lua`.
- `tools/g4_mutations.sh` +6: loop one tick per frame, taps not latched, presentation advanced per drawn frame, update budget counting idle frames, pacing ignoring a frame limit, pacer bursting after a stall.
- Runner `setup_check` on the preserved native reports: the `f44dd22` soak and both `59a1c8c` preflights (120 Hz, four displays) are now a valid setup; the G3 1080p and vsync-off reports stay SETUP INVALID; `G4_ACCEPT_EXPECT_HZ=60` still marks the 120 Hz preflight SETUP INVALID.
- Protected: goldens, smoke pins, assets, shaders, tuning and the N2 stamp atlas unchanged (`git diff 59a1c8c HEAD -- tests/fixtures assets src/render/shaders art config levels src/sim src/core/loop.lua src/render src/ui src/input tools/lib/smoke_expect.sh` is empty).

### 19.4 Native: one final soak

`/bin/bash tools/g4_native_acceptance.sh <HEAD> soak` with all four monitors connected, the native refresh rate, physical 1440p and Balanced (`docs/acceptance/G4-macos.md` §A). The simulation is unchanged since the accepted native gate at `f44dd22` (the passes since touched the renderer's stamp batching, the app's measurement and the runner), so no full native gate is required.

### 19.5 If timing problems remain: bounded decisions (proposed, not implemented)

Reported separately, without reruns or silent waivers. Prepared options:

- **D-R1, present-dominated stalls** (missed-vsync proxy, the 50 ms longest interval): (a) keep FAIL and diagnose with the system logs over the `sample_started` window (owner-run, no acceptance rerun); or (b) an explicit, bounded G4 exception for intervals dominated by `present` while update and draw are within budget (for example at most N per 10 minutes, none above a stated cap), recorded verbatim with the evidence.
- **D-R2, catch-up limit** (dropped time): raising `max_steps` from 5 to 8 (133 ms) would turn a stall below 133 ms into a catch-up of up to 8 ticks in one frame instead of dropped time. This changes how the game recovers from a hitch (deterministic; no golden or replay change), so it needs owner approval.
- **D-R3, restart hitch** (41–57 ms update on a stage restart): unchanged in G4; G5/G8 can build the next stage behind a transition.
- **D-R4, motion judder at 75/100/144/165 Hz**: presentation-only interpolation (`loop:alpha()`) or a matching frame limit, as a G8 setting.

## 20. Final native soak and owner closeout (2026-12-09)

### 20.1 Final native soak (NATIVE, owner's run; not re-run)

Set `native-evidence/g4-native-321aea6b854c-20261209-134736/` at the reviewed HEAD `321aea6b854ca12e8bac96fefb8094c216671bd6` (worktree clean), Apple M3 Pro, macOS 27.2.1, LÖVE 11.5, AC power, Low Power Mode off, four displays online. Steps: `soak` only (§19.4). Evidence and hashes: `docs/evidence/G4.md` § Final native soak.

**Original results, preserved unchanged:**
- Runner **exit 1** (`failed steps: 1`); soak `PERF FAIL mode=soak structural=OK problems=0 timing=FAIL`; soak step `exit=3`, **SETUP INVALID** ("this run does NOT count as the 1440p acceptance").
- Timing FAIL: missed-vsync proxy **727 of 71,499 = 1.017 %** (budget 0.1 %); longest frame interval **80.772 ms** (budget 50 ms), of which `present` 78.347 ms; **31 of the 32** longest retained intervals are present-dominated (the other one, 41.350 ms with update 35.536 ms, is at tick 28534, which is one of the benchmark restarts listed in §19.1).
- Setup FAIL: the 5 s preflight ran on **display 1 of 4** at physical **2560 × 1440, DPI 2.00** (valid setup, preflight `exit=0`); the measured soak ran on **display 4 of 4** at physical **1280 × 720, DPI 1.00**.
- The stalls are **not** attributed to macOS, ProMotion, the drivers or the external monitors.

**Accepted technical results (owner, 2026-12-09):** preflight passed at the native 120 Hz with four displays connected; structural verdict OK, zero problems; 36,000 simulation ticks in 600.00 s, 0.000 s dropped; update p95 0.348 ms (frames that ran a tick); draw submission p95 2.745 ms; draw calls max **81** / 100 (N2 confirmed natively); canvas switches max 12 / 12; texture memory constant 9.53 MiB; retained Lua heap growth 97.7 KiB; workload complete (12 restarts, 162 kills, 87 armor hits, 2,356 destroyed cells, cap 6 reached); isolation OK.

This run is valid native evidence of gameplay, workload and structural behaviour **at the resolution it actually ran (physical 1280 × 720)**. It is **not** a successful 1440p performance acceptance.

### 20.2 Owner decisions (2026-12-09)

- **D-R1:** a narrowly scoped **G4 release-gate exception** for (a) the recorded presentation timing failures of this soak (missed-vsync proxy 1.017 %, longest interval 80.772 ms) and (b) the missing final 1440p performance proof. It applies **only to G4 and to the reviewed implementation `321aea6`**. It does not lower any global budget (update p95 ≤ 2 ms, draw submission p95 ≤ 4 ms, draw calls ≤ 100, canvas switches ≤ 12, heap growth ≤ 256 KiB, no dropped time, missed-vsync proxy ≤ 0.1 %, longest interval ≤ 50 ms all stand) and does not establish a successful 1440p soak. The FAIL and SETUP INVALID verdicts stay as recorded. Like G3 F-02, it is not carried into later milestones.
- **D-R2:** the five-tick catch-up limit (`max_steps` 5) is retained.
- **D-R3:** stage-restart optimisation is deferred to G5 / G8.
- **D-R4:** presentation interpolation is deferred to G8.
- **N3 (infrastructure finding):** the preflight and the soak opened on different displays with different physical framebuffers (display 1, 2560 × 1440 @ 2.00 vs display 4, 1280 × 720 @ 1.00), so a valid preflight did not guarantee a valid soak. Future benchmark sessions must select and validate their actual display and physical framebuffer **automatically**, without requiring the owner to change system settings. Not implemented in G4 (no runner change in this closeout).

### 20.3 Remaining release risks (open; required before release)

1. **Final 1440p performance validation**: no native soak has yet passed at physical 2560 × 1440 with the G4 workload.
2. **Frame pacing**: present-dominated stalls up to 80.8 ms (native, 120 Hz, four displays) remain unexplained; the missed-vsync proxy is 10× its budget. Investigation required before release.
3. **Benchmark display selection (N3)**: the runner must pin and verify the display it measures.
4. **Restart hitch** (D-R3): stage restarts produced update-dominated frame intervals up to 56.7 ms at `f44dd22` and 41.35 ms (update 35.536 ms) in the final soak.
5. **Motion judder at refresh rates that are not a multiple of 60** (D-R4): no interpolation.

### 20.4 Closeout scope

Documentation only: no additional native soak, no native gate rerun, no renderer, simulation, tuning, golden, shader or asset change. The owner's manual gameplay acceptance followed (§20.5). G4 still requires an explicit merge authorisation. G5 is not started.

### 20.5 Owner manual gameplay acceptance (2026-12-09)

At the reviewed HEAD `992f9e5b326a5acd2ed01ab42561d09de8e8c701` (Draft PR #6) the owner recorded: **B1 PASS** (enemy spawning and 1P cap), **B2 PASS** (HQ destruction, defeat and restart), **B3 PASS** (2P, respawn and stage completion), **B4 PASS** (enemy archetypes, armor and destruction), **B5 PASS** (smooth gameplay, effects and readable HUD), **B6 APPROVED** (difficulty and balance appropriate), **B7 NOT TESTED** (optional gamepad), **B8 PASS** (F8 recording in 1P with P2 input). Notes: none. Tuning changes: none. **Owner manual gameplay acceptance: APPROVED.**

Preserved unchanged: all original native verdicts (§18, §19, §20.1) and the G4-only exception D-R1 (§20.2). The open pre-release risks of §20.3 stay open: 1440p performance validation, frame pacing, N3, restart hitch and interpolation. This acceptance is documentation only (no test, native run, tuning or code change). Merge only on a separate, explicit owner authorisation; G5 is not started.
