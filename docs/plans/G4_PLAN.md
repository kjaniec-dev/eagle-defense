# G4 — Enemies and HQ defense: implementation plan (v1, DRAFT for owner review)

Status: **DRAFT**, for owner review. Nothing in it is implemented. The owner rules on the decisions in §12; contract changes (GAME_DESIGN, TECHNICAL_DESIGN) are committed only after that approval and before any code.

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
- an enemy bullet passes through enemies without effect;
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
