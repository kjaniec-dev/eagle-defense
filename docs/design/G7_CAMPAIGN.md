# G7 — Campaign design: 50 stages, difficulty curve and chapter identities

Status: **APPROVED WITH CLARIFICATIONS** (C-1 … C-7 approved at the master plan review of `b9074f6`; the owner clarifications F1–F6 are recorded in `docs/plans/G7_PLAN.md` §11 and govern where they differ). Written from baseline `4c055af` (G6 merged). Companion documents: `docs/plans/G7_PLAN.md` (technical plan, compatibility, validation), `docs/design/G7_ENVIRONMENTS.md` (environment art), `docs/design/G7_AUDIO.md` (SFX and music). Where this document and the technical plan overlap (stage identity, level files, validation), the technical plan owns the mechanism and this document owns the content.

How to read it: §A and §B are the constraints and audited facts; §C and §D define the campaign shape; §E is the stage-by-stage specification that the stage-authoring package (G7-C) implements; §F defines how balance is measured; §G–§I cover flow, decisions and risks.

---

## A. Principles and constraints

### A.1 Hard contracts (from the code and the approved docs)

| Contract | Source | Consequence for the campaign |
|---|---|---|
| 13 × 13 tiles, authored as a **26 × 26 half-tile grid**, one character per half-tile | `src/sim/level.lua` (`M.HALF = 26`) | All coordinates in this document are half-tile `(column c, row r)`, 0-based, origin top-left |
| Terrain characters `. B S W F I` only (no `X` in campaign files) | `level.lua` `build_cells` | Exactly five terrain types plus ground |
| Exactly one `1`, one `2`, one `H` and three `E` 2 × 2 blocks; every `E` in rows 0–1 | `level.lua` `check_markers` | Enemy spawns always on the top edge |
| HQ at half-tile (12, 24); the eight enclosure half-tiles (11–14, 23), (11, 24), (14, 24), (11, 25), (14, 25) must be `B` | `src/sim/hq.lua` `ENCLOSURE`, `level.lua` `check_hq` | Identical HQ and enclosure in all 50 stages; the Shovel converts exactly these blocks |
| Every `E` reaches the HQ by 4-neighbour tank-position search with `S` and `W` blocking, brick passable | `level.reachable` | A stage may force enemies to dig, never to be walled in by steel or water |
| V-S: closing the enclosure to steel must not disconnect any two tank positions | `level.check_enclosure_connectivity` | Fortifications around the HQ must keep side passages |
| Roster: `basic`, `fast`, `power`, `armor`, integers ≥ 0, **sum 20** | `level.lua` `check_header` | No new archetypes; 20 enemies per stage |
| Optional `sequence`: 20 characters over `B F P A`, counts equal to the roster | `level.check_sequence` | The only authorable control over spawn order |
| `id` 1..50, file `levels/NN.lua`, the file must declare its own id | `level.stage_file`, `load_stage`, `tools/validate_levels.lua` | Stage N lives in `levels/NN.lua` with `id = N` |
| `env` ∈ classic, countryside, industrial, winter, stronghold | `level.ENVS` | The five environments already exist as legal values; no format change needed |
| `name`: 1–40 characters matching `^[%w][%w _'%-]*$` | `level.lua` `check_header` | ASCII letters, digits, space, `_`, `'`, `-` only |
| Carriers are the roster positions 4, 11 and 18 | `src/sim/powerups.lua` `CARRIER_ROSTER` | Three carriers per stage, always |
| Power-up kind uniform over six kinds, position uniform over reachable clear tiles, from the item stream | G5_PLAN §5.4, `powerups.lua` | A stage cannot choose which power-ups it yields |
| Spawn interval `max(60, 180 − 4·(id − 1))` ticks, ×75 % (floored) in 2P | `src/sim/stage.lua` `M.interval`, `config/tuning.lua` | The interval is a function of the **stage id** (see §B.3) |
| Rules profiles 1/2/3 and tuning ids `26a231f3` / `15bc6fa1` / `cb459ac5` | `src/sim/rules.lua`, `src/sim/tuning.lua` (re-computed in the audit) | No tuning value may change; any change re-keys every golden |

### A.2 What this campaign must not do

- No new enemy archetypes, power-ups, bosses, per-stage rule changes, health inflation or changes to movement, bullets, destruction, upgrades or stun.
- No new level-format field is required by this design (see §B.1). Every idea that would need one is listed as a non-knob in §B.2 and, where relevant, as an owner decision.
- No `rules = 4`: nothing here changes simulation semantics.
- Stage 01 and stage 02 keep their authoritative data byte-for-byte (§B.4, decision C-1).

### A.3 Originality

- Every layout in §E is specified from scratch in this document from named motifs (§E.2). Authors implement the recipes; they must **not** consult, trace, extract, recreate or "adapt" any map from Battle City, Tank 1990 or any other game, and must not use reference screenshots while authoring.
- Stage names are original English place or operation names (§E.3). They contain no reference-game names, numbers or quotations.
- Reviewer check for each authored stage: "Does this layout resemble a known stage of another game?" A yes, or a doubt, is fixed by changing the layout, not by arguing similarity.

---

## B. Audit results

All numbers below were produced on `g7/plan` (`4c055af`) with LuaJIT scripts that call the real modules (`src/sim/stage.lua`, `src/sim/level.lua`, `src/sim/campaign.lua`, `src/app/stage_bot.lua`) read-only.

### B.1 The level format as it exists: the knob inventory

| Knob | Field | Range | Effect | In `stage_id` (replay identity) |
|---|---|---|---|---|
| Stage number | `id` | 1..50, equals the file number | Spawn interval (§B.3), stage seed (`campaign.stage_seed(seed, id)`), display order | yes |
| Environment | `env` | 5 values | Presentation only; the simulation never reads it (only `level.lua` validates it) | **no** |
| Display name | `name` | ≤ 40 chars, see §A.1 | Presentation only | **no** |
| Roster counts | `roster` | 4 integers, sum 20 | Which enemies come | yes |
| Spawn order | `sequence` (optional) | 20 chars over `B F P A` | Exact order of the 20 entries; without it a seeded shuffle drawn at world creation | yes (as text, `""` when absent) |
| Terrain | `map` | 26 × 26 of `. B S W F I` | Everything spatial | yes (as cells) |
| Spawn points | `E` blocks | row 0, any column | Enemy entry points | yes |
| Player spawns | `1`, `2` blocks | anywhere legal | Player start and respawn points | yes |

Derived controls an author gets for free from these fields:

1. **Lane assignment.** The three `E` points are sorted left to right and used in the fixed rotation center → right → left (`stage.ROTATION = {2, 3, 1}`). The rotation advances when a marker *begins*, and a deferred spawn keeps its point, so roster entry *k* always enters at **center** for k ≡ 1 (mod 3), **right** for k ≡ 2, **left** for k ≡ 0. Center gets entries 1, 4, 7, 10, 13, 16, 19 (7 tanks), right 2, 5, 8, 11, 14, 17, 20 (7), left 3, 6, 9, 12, 15, 18 (6). With a `sequence`, an author decides exactly which archetype enters through which spawn.
2. **Carrier design.** Carriers are roster entries 4, 11 and 18, therefore always **one carrier per lane: center (4), right (11), left (18)**. With a `sequence`, the author chooses each carrier's archetype. An Armor carrier drops on its first effective hit (G5_PLAN §5.4), so Armor carriers are the most generous drops; Fast carriers are the hardest to tag.
3. **Rhythm.** The first marker begins on tick 1; while the field is below the cap, marker *k* begins at tick `1 + (k − 1)·I`. Once the cap (4 in 1P, 6 in 2P) is reached, the next marker begins as soon as an enemy is removed and the cooldown is 0, so on later stages rhythm is set by the player's kill rate and by the order of archetypes, not by the clock.

### B.2 Non-knobs (what a stage cannot control)

| Would-be lever | Status | If wanted |
|---|---|---|
| Per-stage spawn interval | Derived from `id` only | Needs a new field included in `stage_id` and a simulation change → owner decision C-2 (recommended: no) |
| Per-stage AI aggression (fire chance, focus, turn timers) | Global tuning, hashed into all three tuning ids | Any change re-keys every golden → C-2 (recommended: no) |
| Enemy cap (4 / 6) | Global tuning | Same |
| Which power-ups drop, or where | Uniform item stream | A per-stage table would change simulation semantics (new rules profile) → not proposed |
| Number or positions of carriers | Contract 4 / 11 / 18 | Not proposed |
| Enemy HP, speed | Global tuning | Excluded by the brief |
| Starting level or lives per stage | Carry only | Not proposed |
| Per-stage time limit, waves with pauses | No mechanism | Not proposed |
| Music track, palette | Presentation, by `env` | Owned by G7_AUDIO / G7_ENVIRONMENTS |

### B.3 Spawn-interval audit

Formula (`stage.interval`, values from `config/tuning.lua`): `I1P = max(60, 180 − 4·(id − 1))`; `I2P = max(1, floor(I1P · 75 / 100))`. Ticks between marker begins; 60 ticks = 1 s.

| Stage | 1P | 2P | Stage | 1P | 2P | Stage | 1P | 2P | Stage | 1P | 2P | Stage | 1P | 2P |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 180 | 135 | 11 | 140 | 105 | 21 | 100 | 75 | 31 | 60 | 45 | 41 | 60 | 45 |
| 2 | 176 | 132 | 12 | 136 | 102 | 22 | 96 | 72 | 32 | 60 | 45 | 42 | 60 | 45 |
| 3 | 172 | 129 | 13 | 132 | 99 | 23 | 92 | 69 | 33 | 60 | 45 | 43 | 60 | 45 |
| 4 | 168 | 126 | 14 | 128 | 96 | 24 | 88 | 66 | 34 | 60 | 45 | 44 | 60 | 45 |
| 5 | 164 | 123 | 15 | 124 | 93 | 25 | 84 | 63 | 35 | 60 | 45 | 45 | 60 | 45 |
| 6 | 160 | 120 | 16 | 120 | 90 | 26 | 80 | 60 | 36 | 60 | 45 | 46 | 60 | 45 |
| 7 | 156 | 117 | 17 | 116 | 87 | 27 | 76 | 57 | 37 | 60 | 45 | 47 | 60 | 45 |
| 8 | 152 | 114 | 18 | 112 | 84 | 28 | 72 | 54 | 38 | 60 | 45 | 48 | 60 | 45 |
| 9 | 148 | 111 | 19 | 108 | 81 | 29 | 68 | 51 | 39 | 60 | 45 | 49 | 60 | 45 |
| 10 | 144 | 108 | 20 | 104 | 78 | 30 | 64 | 48 | 40 | 60 | 45 | 50 | 60 | 45 |

Findings:

- **Saturation.** The 1P interval reaches the floor of 60 ticks exactly at **stage 31** (`180 − 4·30 = 60`); stages 31–50 share 60 (1P) and 45 (2P). The whole Winter and Stronghold chapters have identical spawn timing.
- **2P.** The 2P value is 75 % of the 1P value, floored: 135 at stage 1, 60 at stage 26, 45 from stage 31.
- **Spawn-limited duration floor.** The 20th marker cannot begin before tick `1 + 19·I`, the tank is placed 60 ticks later and victory needs the 180-tick clear delay, so a stage cannot be won in fewer than `(19·I + 241) / 60` seconds: 61 s at stage 1 (1P), 47 s at stage 1 (2P), 23.3 s from stage 31 (1P) and 18.3 s (2P). Early stages are spawn-limited, late stages kill-limited.
- **Pressure saturation.** With a 1 s interval and a 1 s marker, a freed slot is refilled within about 1 s from stage 31 on. The difference between stage 31 and stage 50 therefore comes **only** from roster composition and terrain, which are GAME_DESIGN's preferred levers 1 and 2.
- **Field fill.** At stage 1 the fourth enemy (1P) is placed at tick 601 (10 s); at stage 31 at tick 241 (4 s).
- **Coupling to identity.** Because the interval and the stage seed derive from `id`, a layout cannot be moved to another stage number without changing its timing, its seed and its replays. Stage numbers must be frozen once a stage is authored.

Recommendation (owner decision **C-2**, default): **no change** to the formula, the constants or the AI tuning. Reasons: (1) any constant change re-keys tuning ids `26a231f3`, `15bc6fa1` and `cb459ac5` and therefore all 17 goldens; (2) the ramp already rises steadily over the first three chapters and the saturation in the last twenty stages is exactly where the roster lever takes over; (3) GAME_DESIGN ranks the interval third, after roster and terrain, both of which have plenty of headroom (§D.4).

### B.4 Stages 01 and 02: audit and verdict

| | Stage 01 "Opening Gate" | Stage 02 "Frost Line" |
|---|---|---|
| File header | G4, "PROVISIONAL: G7 owns the final 50 levels" | same |
| `env` | classic | classic |
| Markers | E at c0, c12, c24 (row 0); `1` at (8, 24); `2` at (16, 24); H at (12, 24) | same |
| Composition (of 676 half-tiles) | B 166 (24.6 %); no S, W, F, I | B 100 (14.8 %), S 24 (3.6 %), W 28 (4.1 %), F 32 (4.7 %), I 18 (2.7 %) |
| Symmetry | mirror c ↔ 25 − c | mirror c ↔ 25 − c |
| Roster | B12 F6 P2 A0 — roster value 3000, hit load 20 | B8 F5 P4 A3 — roster value 4200, hit load 29 |
| Order | `sequence = "BBFBBFBFPBBFBBFBBPFB"`; carriers Basic (center), Basic (right), Power (left) | no `sequence`: seeded shuffle per stage seed; with the app's campaign seed 1 (stage seed 962694039) the order is `BBFPFFBPBPABPBFBAFAB`, carriers Power / Armor / Fast; seeds 2–5 give A/B/A, A/B/B, B/A/B, F/P/B |
| Path length E → HQ approach (half-tile steps, brick passable / brick blocking) | left 31 / 31, center 21 / 35, right 31 / 31 | left 31 / 33, center 27 / 29, right 31 / 33 |
| `stage_id` 1P / 2P | `8ecf0892` / `3ef58a5c` | `d32e7fe8` / `6d3df3ab` |

**Historical references (must stay valid).**
- Golden replays (8 of the 17): `stage01_win` (rules 1, 2P), `stage01_g5_clear` (rules 2, 2P), `stage01_g6_friendly_fire` (rules 3, 2P), `stage01_g6_solo` (rules 3, 1P); `stage02_loss` (rules 1, 1P), `stage02_g5_defeat` (rules 2, 1P), `stage02_g5_carry` (rules 2, 2P), `stage02_g6_stun_hostile` (rules 3, 2P). All carry the `stage_id` values above; 14 of the 17 files are additionally pinned by sha256 in `tests/fixtures/replays.sha256.lua`.
- Smoke pins (`tools/lib/smoke_expect.sh`): `SMOKE_EXPECT_STAGE01_120` (rules 1, `f6f0f0c0`), `SMOKE_EXPECT_STAGE01_R2_120` (`ba390cdb`), `SMOKE_EXPECT_STAGE01_R3_120` (`45a24c9c`), all `--stage=1 --players=2`.
- Other users: the stage-02 benchmark workloads (`stage02-2p`, `-r2`, `-r3` in `src/app/perf.lua`), `tools/g4_fuzz.lua` (`M.STAGES = {1, 2}`), `tools/g4_native_acceptance.sh`, and the specs `tests/sim/{ai,campaign,rules,rules_compat,stage_replay}_spec.lua`, `tests/app/{args,session_recorder,stage_mode}_spec.lua`.
- `stage_id` hashes cells, player spawns, HQ, enemy spawn points, roster, sequence, id and player count, but **not** `env` or `name`. Even so, this design keeps both files byte-for-byte.

**Bot baseline** (existing `src/app/stage_bot.lua` with `collect = true`, rules 3, fresh carry, campaign seeds 1–32, 36 000-tick budget; diagnostics only):

| Cell | Victories | Mean duration of victories | Mean enemies destroyed before the outcome | Mean lives lost | Defeats by HQ / by players out |
|---|---|---|---|---|---|
| 01, 1P | 3 / 32 | 121 s | 8.4 | 1.66 | 20 / 9 |
| 01, 2P | 10 / 32 | 78 s | 12.5 | 3.81 | 15 / 7 |
| 02, 1P | 0 / 32 | — | 5.3 | 1.62 | 23 / 9 |
| 02, 2P | 4 / 32 | 69 s | 9.8 | 3.28 | 24 / 4 |

The bot hunts enemies and never guards the HQ, so most of its defeats are HQ losses. It is far weaker than the owner, who rated both stages "challenging but fair" (G5 acceptance). The table is therefore useful only as a **relative** anchor (§F.3), never as a pass rate.

**Verdict.**
- **Stage 01 fits** the opening role well: brick only, Basic/Fast roster with two Power tanks, a fixed order with gentle carriers, and a short center approach that teaches HQ defense.
- **Stage 02 is a poor fit for a gentle second stage.** It presents all five terrain types and three Armor tanks at once (roster value 4200, a level this curve otherwise reaches around stages 08–13), and its seeded order makes carriers vary per seed. By the bot measure it is clearly harder than 01 (0/32 vs 3/32 victories in 1P; 5.3 vs 8.4 enemies destroyed).
- **Cost of retaining both (recommended, C-1).** Chapter 1 opens with a deliberate spike (D 2.0 → 4.0) followed by a recovery stage (03, D 2.5). Forest, water and ice are previewed at stage 02 and *deepened* later instead of introduced later. Neither cost is severe: the owner already accepted stage 02 as fair, and §C frames it as the "terrain primer" of the Classic chapter.
- **Cost of revising.** A revised 01 or 02 cannot move to another id (the interval and seed come from the id, and ids stop at 50). It would need a content-version or legacy-resolution mechanism for the eight goldens and three smoke pins. That mechanism is the technical plan's subject; this document does not need it.

### B.5 Geometry facts every author must know

1. A tank is a 2 × 2 half-tile box on the half-tile snap grid. **Any passage must be at least 2 half-tiles wide.** A 1-wide gap is dead space for tanks.
2. A grid-aligned tank fires along a half-tile boundary, so a bullet straddles two half-tile columns or rows. A **1-wide gap in a wall does not let bullets through** either. The only "shoot-through but not drive-through" terrain is water (and forest, which blocks nothing).
3. Brick: one shot removes a strip 1 tile (4 cells) wide and ½ tile (2 cells, one half-tile row) deep. A **thin** wall (1 half-tile thick) opens in one shot, a **thick** wall (2) in two, a **rampart** (4) in four.
4. Steel: absorbs every shot below upgrade level 3. A level-3 shot removes aligned ½-tile blocks along a fixed 2-cell strip, so a thin steel row opens in one level-3 shot. Enemy bullets never break steel (G4 C3).
5. Water blocks tanks, never bullets. Forest blocks nothing and is drawn **above tanks and bullets**, so it hides shots as well as tanks. Ice: a tank that stops or turns on ice slides ¾ tile. Enemies always have a drive direction, so **enemies slide only when the AI turns or reverses on ice**; a slow enemy's slide lasts longer (192 u at 3 u/tick is 64 ticks).
6. Power-up drop candidates are **whole tiles** (aligned 2 × 2 half-tile blocks at even coordinates) whose 16 cells contain no brick, steel or water *at drop time*, that do not touch the HQ or enclosure, and that the players can reach (brick passable). Very dense brick stages reduce the number of candidates; §E.1 sets a minimum.
7. A spawn is deferred while any tank overlaps the spawn box, and at most one marker can be pending, so **a blocked spawn point pauses all spawning** (G4 C4). Spawn throats must let new enemies leave quickly.
8. The enemy AI is a biased random walk toward the HQ, or with 25 % probability toward the nearest player, with no pathfinding (G4-D2). Pockets bounded by steel or water that open toward the north trap enemies for long periods (they cannot shoot their way out). Brick pockets do not trap, because enemies shoot brick.

---

## C. Chapter identities

| Chapter | Stages | Environment (`env`) | Theme of play | Mechanics taught and leaned on | Finale |
|---|---|---|---|---|---|
| 1 | 01–10 | Classic Brick (`classic`) | Boot camp: read lanes, dig, defend the eagle | Brick thickness and digging, first steel cover, lanes and the center approach, first Armor, carriers, star-3 steel breaking; stage 02 previews every terrain | 10 Garrison Square: a walled HQ square with steel corners behind a pillar field |
| 2 | 11–20 | Countryside (`countryside`) | Open country: see and be seen | Forest concealment (both ways, bullets included), water barriers that pass bullets, open-field duels, fords and bridges as chokes; no steel, no ice | 20 Riverside Stand: two rivers, an island and offset bridges |
| 3 | 21–30 | Industrial (`industrial`) | Hard cover: steel decides | Steel cover and steel cores in brick skins, long sightlines for Power tanks, gates and single chokes, water windows, the value of star 3; no forest, no ice | 30 Iron Works: a steel-shelled foundry with brick doors |
| 4 | 31–40 | Winter (`winter`) | Low friction: momentum and visibility | Ice slides for players and enemies, ice bridges over open water, snow-pine ambushes, steel ridges | 40 Polar Bastion: moat, ice bridges, glacis and a steel-faced bastion |
| 5 | 41–50 | Stronghold (`stronghold`) | Siege: everything at once | Thick ramparts, rubble attrition, bastion crossfire, siege trenches, spawn citadels; ice only in 48 and 50 | 50 Eagle's Keep: moat, crenellated curtain and inner bailey against nine Armor tanks |

### C.1 Terrain vocabulary per environment (collision honesty)

GAME_DESIGN §5 makes environments visual only, and ART_DIRECTION §4 keeps one shape language for all terrain. The table states the *gameplay truth* each skin must convey; the art itself is G7_ENVIRONMENTS' decision.

| Terrain | Gameplay truth (all environments) | Classic | Countryside | Industrial | Winter | Stronghold |
|---|---|---|---|---|---|---|
| `B` | Blocks tanks and bullets; one shot removes a 1 × ½ tile strip | brick | fieldstone / farm wall | cinder block, crate skin | snow-crusted masonry | broken masonry |
| `S` | Blocks everything; only star-3 shots break it | riveted plate | (not used) | plate, gantry, pipe | iron-banded ridge | iron plate |
| `W` | Blocks tanks, passes bullets | water | pond, river | coolant canal (must read as liquid, never as a floor) | open dark water (must never resemble ice) | moat |
| `F` | Blocks nothing; hides tanks and bullets beneath it | trees | hedges, orchards | (not used) | snow pines | scorched thicket (a dense canopy, not rubble) |
| `I` | Passable, slippery | ice | (not used) | (not used) | ice | glazed ground in 48 and 50 only (must read as slippery) |
| `.` | Open ground | asphalt | grass, dirt | concrete, hazard paint | snow | scorched earth |

Decoration rule: ground (`.`) decoration must be flat (paint, cracks, grass tufts, snow drift texture). Anything that *looks* solid or tall must sit on a blocking cell, and anything that looks like cover must be `F`. Stages that use a terrain type marked "not used" for their environment need an amendment here first.

### C.2 Terrain usage by chapter (from §E)

| Chapter | Stages with S | with W | with F | with I |
|---|---|---|---|---|
| 1 Classic | 02, 04, 08, 10 | 02, 08 | 02 | 02 |
| 2 Countryside | none | 12, 14, 16, 18, 19, 20 | 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 | none |
| 3 Industrial | all ten | 23, 26, 28, 30 | none | none |
| 4 Winter | 34, 37, 38, 40 | 34, 35, 40 | 31, 33, 35, 36, 37, 38, 39, 40 | all ten |
| 5 Stronghold | 43, 46, 47, 48, 49, 50 | 42, 45, 46, 48, 50 | 42, 43, 45, 48, 49, 50 | 48, 50 |

---

## D. The difficulty curve

### D.1 Scale

**D** is a design-intent rating from 1 (trivial) to 10 (campaign peak), in half steps. It is not a measurement; §F defines the indicators that check it. It is built from the levers in GAME_DESIGN order, so every value in §E can be recomputed:

- **RC (roster component)** = (R − 2000) / 600, where R is the roster value: Basic 100, Fast 200, Power 300, Armor 400 (the kill scores). R ranges from 2000 (all Basic) to 8000 (all Armor).
- **IC (interval component)** = (180 − I1P) / 120 = (id − 1) / 30, capped at 1.0 from stage 31.
- **TM (terrain modifier)**, authored per stage: −0.5 (defender-favoured), 0 (neutral), +0.5 (moderate: exposed approaches, concealment, chokes the enemy benefits from), +1.0 (demanding: multiple open approaches, ice, ambush, sustained chokes), +1.5 (finale only).
- **D = RC + IC + TM, rounded to the nearest 0.5.** AI aggression contributes nothing (§D.6).

Anchors: stage 01 gives 1.67 + 0 + 0.5 → **2.0**; stage 02 gives 3.67 + 0.03 + 0.5 → **4.0**. These are the owner-accepted "challenging but fair" points of the G5 acceptance.

Also reported per stage: **hit load H** = B + F + P + 4·A, the effective hits needed to clear the roster (20 to 47 in this campaign).

### D.2 The curve

Pattern per chapter: opener (dip), three rising stages, a recovery at the fifth stage, three rising stages, a recovery at the ninth, then the finale. Chapter 1 is shifted by the legacy stage 02 spike (01 opener, 02 spike, 03 recovery, 06 and 09 recoveries).

| Ch | Stage: D (role) |
|---|---|
| 1 | 01: 2.0 (opener) · 02: 4.0 (legacy spike) · 03: 2.5 (recovery) · 04: 3.0 · 05: 3.5 · 06: 3.0 (recovery) · 07: 4.0 · 08: 4.5 · 09: 3.5 (recovery) · **10: 5.5 (finale)** |
| 2 | 11: 3.5 (opener) · 12: 4.0 · 13: 4.5 · 14: 5.0 · 15: 4.0 (recovery) · 16: 5.0 · 17: 5.5 · 18: 6.0 · 19: 4.5 (recovery) · **20: 6.5 (finale)** |
| 3 | 21: 5.0 (opener) · 22: 5.5 · 23: 6.0 · 24: 6.5 · 25: 5.5 (recovery) · 26: 6.5 · 27: 7.0 · 28: 7.5 · 29: 6.0 (recovery) · **30: 8.0 (finale)** |
| 4 | 31: 6.0 (opener) · 32: 6.5 · 33: 7.0 · 34: 7.5 · 35: 6.0 (recovery) · 36: 7.5 · 37: 8.0 · 38: 8.0 · 39: 7.0 (recovery) · **40: 8.5 (finale)** |
| 5 | 41: 7.0 (opener) · 42: 7.5 · 43: 8.0 · 44: 8.5 · 45: 7.0 (recovery) · 46: 8.5 · 47: 9.0 · 48: 9.0 · 49: 8.0 (recovery) · **50: 10.0 (finale)** |

ASCII chart (one column per stage, `#` = D reaches the row, `+` = reaches the row minus 0.5):

```text
 D   stage 1 ........ 10 ........ 20 ........ 30 ........ 40 ........ 50
10.0 |                                                 #
 9.0 |                                       +   + +## #
 8.0 |                           + #   + +## # +## #####
 7.0 |                   +   + +## # +## ###############
 6.0 |         +      +# # +##+#########################
 5.0 |       + #  +# ###+###############################
 4.0 | #  + ##+#+#######################################
 3.0 | #+###############################################
 2.0 |##################################################
 1.0 |##################################################
     +---------|---------|---------|---------|---------|
Armor per stage (A count, "." = 0):
      .3.12123232223234434334434554644554566566667677879
```

Properties: finales rise 5.5 → 6.5 → 8.0 → 8.5 → 10.0; every opener sits 1.5–2.0 below the previous finale. Steps up are bounded: into a finale +1.5 to +2.0 (the "breather, then storm" beat after each ninth-stage recovery); rebounds out of a fifth- or sixth-stage recovery +0.5 to +1.5 (06→07, 15→16, 25→26 +1.0; 35→36, 45→46 +1.5); the legacy jump 01→02 +2.0; every other step up is 0 or +0.5.

### D.3 Anchoring to the G5 acceptance

- Stages 01 and 02, unchanged, define D 2.0 and 4.0. Every Chapter 1 stage stays inside 2.0–5.5, with roster values 3000–4400 (01 is 3000, 02 is 4200), so the early campaign stays within the band the owner accepted, apart from the finale's terrain bonus.
- The bot anchors (§B.4) are recorded as the reference points for the relative spike checks of §F.3: a new Chapter 1 stage with D ≤ 4.0 should not measure harder than stage 02.
- No tuning value changes, so stages 01 and 02 play in G7 exactly as they were accepted.

### D.4 Roster-composition curve

Per chapter (sums over ten stages):

| Chapter | Basic | Fast | Power | Armor | Roster value | Armor per stage | Carrier archetypes (C/R/L over 10 stages) |
|---|---|---|---|---|---|---|---|
| 1 | 93 | 52 | 38 | 17 | 37 900 | 0–3 | mostly Basic; first Armor carrier at 07 |
| 2 | 72 | 55 | 44 | 29 | 43 000 | 2–4 | Basic and Fast; Armor at 14, 19 and 20 |
| 3 | 49 | 50 | 60 | 41 | 49 300 | 3–6 | Power and Armor appear regularly |
| 4 | 37 | 55 | 58 | 50 | 52 100 | 4–6 | Armor on recoveries (35, 39: all three Armor at 39) |
| 5 | 18 | 51 | 62 | 69 | 58 200 | 6–9 | Armor dominant; 45, 49 and 50 all-Armor carriers |

Rules the curve follows:
- **Basic** falls from 12 to 0 (none from stage 47), **Armor** rises from 0 to 9, **Power** rises from 2 to 7 and then holds; **Fast** stays at 3–7 throughout and peaks on "rush" stages (13, 18, 32, 38).
- **Recovery stages** lower R or TM, and use generous carriers (Basic or Armor, which drop on the first hit).
- **Finales** carry the chapter's highest roster value apart from late-chapter stages of equal D, and a TM of +1.0 (+1.5 at 50).
- **Ceiling:** stage 50 has R = 6400 and A = 9 (hit load 47). Decision C-4 covers the ceiling.

### D.5 Spawn-interval policy

Unchanged formula (§B.3, C-2). Design consequences: Chapters 1–3 gain pressure from the interval automatically (IC from 0.0 to 0.97); Chapters 4–5 rely on roster and terrain alone; recovery stages cannot lower the interval, so they lower R and TM instead.

### D.6 AI-aggression policy

**None.** AI tuning (`enemy_fire_permille`, `ai_player_focus`, turn timers, biases) is global, is part of all three tuning ids and has no per-stage field. The brief ranks it last. Terrain and order already vary the *effective* aggression: open lines toward the HQ, forest that hides shots and gates that queue enemies all change how often enemy fire matters, without touching the AI.

### D.7 1P and 2P

| Factor | 1P | 2P | Design response |
|---|---|---|---|
| Spawn interval | `I1P` | ×0.75 | none (formula) |
| Enemy cap | 4 | 6 | none (tuning) |
| Lives | 3 start, cap 9, +1 per 20 000 | each player separately | see below |
| Score income | all kills to one player | kills are split | 2P players earn extra lives about half as fast |
| Power-ups | 3 drops per stage | 3 drops shared; the lower slot wins a tie | 2P players upgrade more slowly each |
| Carry | lives, score, level, kills, pickups | per slot; an out player stays out | — |
| Friendly fire | — | 180-tick stun | Narrow lanes increase stun risk; noted per stage where relevant |

Score economy: the 50 rosters sum to R = 240 500; with three pickups per stage (+75 000) the 1P maximum is 315 500 points, i.e. at most 15 extra-life thresholds (lives are capped at 9). A strong 1P player therefore gains roughly one life every 3–4 stages. In 2P each player gains roughly one every 6–8 stages, but the pair starts with six lives.

**The real 2P risk** is a session where one player is out: the survivor plays on alone under the 2P cap of 6 and the 2P interval. That is the classic behaviour and is accepted (C-5), but §F.3 measures it explicitly ("2P-solo" runs), and the late recovery stages (45, 49) use Armor carriers so a survivor gets three reliable drops.

Same rosters for 1P and 2P: no level-format field can tell them apart, and adding one would change stage identity. Recommended: none (C-5).

### D.8 Completion-time model

Targets are approximate durations for a competent human victory, used by §F as references:

- `floor(P)` = `(19·I_P + 241) / 60` s (§B.3);
- terrain friction F(TM) = 10 / 20 / 30 / 40 / 55 s for TM = −0.5 / 0 / +0.5 / +1.0 / +1.5;
- **T1P = max(floor(1P) + 20, 4·H + F)** and **T2P = max(floor(2P) + 20, 0.65·(4·H + F))**, both rounded to 5 s.

Stage 01 gives T1P 110 s (bot victories average 121 s) and T2P 70 s (bot 78 s). The full campaign sums to about 135 min (1P) and 88 min (2P) of victorious play, excluding tallies and retries.

## E. The 50-stage matrix

### E.1 Conventions and authoring rules

**Coordinates.** `(c, r)` = half-tile column and row, 0–25, origin top-left, as in the level files. `c4–7 r10–11` is the rectangle of columns 4 to 7 and rows 10 to 11, inclusive. Sizes are given in half-tiles (a tank is 2 × 2).

**Mirror.** `M` = mirror symmetry about the vertical axis: half-tile column `c` mirrors to `25 − c`, so `c2–5` mirrors to `c20–23`. Only the west half is specified when a stage is `M`; the east half is its mirror. `A` = asymmetric (all features listed). `M*` = mirror except for the listed exceptions.

**Zones.** North band r3–8, mid band r9–16, south band r17–22, HQ court r23–25; west flank c0–7, center c8–17, east flank c18–25.

**Canonical markers (all 50 stages, L1).** `E` at c0–1, c12–13, c24–25 in rows 0–1; `1` at c8–9 r24–25; `2` at c16–17 r24–25; `H` at c12–13 r24–25 with the fixed brick enclosure. These are the positions of stages 01 and 02 and of the test helper `tests/sim/stage_helpers.lua` `S.map`. The format allows other `E` columns and player positions, but this campaign never uses them.

**Authoring rules** (proposed as lint checks for the G7-C test package; they are tools and tests, not format changes):

| Rule | Requirement |
|---|---|
| L1 Canonical markers | As above |
| L2 Spawn apron | Row 2 under each `E` (c0–1, c12–13, c24–25) is `.` or `F` |
| L3 Spawn throat | Rows 3–4 under each `E` contain no `S` or `W` |
| L4 Player throat | Row 23 c8–9 and c16–17, rows 24–25 c10 and c15 are `.`; rows 21–22 in c8–9 and c16–17 contain no `S` or `W` |
| L5 Two-wide clearance | Every passage intended for tanks is ≥ 2 half-tiles wide; leftover 1-wide strips between blocking features are avoided (they are dead space for tanks and bullets alike) |
| L6 No steel or water pockets | In the tank-position graph with brick passable, no dead-end chain longer than 2 positions (such pockets can only be bounded by `S` or `W` and trap the AI) |
| L7 Declared symmetry | Matches the stage's `M` / `M*` / `A` declaration |
| L8 Composition | Each terrain share within ±4 percentage points of the stage's mix line |
| L9 Drop space | At least 20 whole tiles (aligned 2 × 2 at even coordinates) are power-up candidates at stage start |
| L10 Validator | `tools/validate_levels.lua` passes: reachability, enclosure, V-S |

**Order and carriers.** Every new stage (03–50) has an explicit `sequence` (decision C-6). In the sheets the sequence is written as one string; entry *k* enters at center when k ≡ 1, right when k ≡ 2 and left when k ≡ 0 (mod 3). "Carriers C / R / L" are entries 4 / 11 / 18. **Yield:** every stage yields exactly three drops if all carriers are tagged; each drop's kind is uniformly random over Star, Grenade, Helmet, Clock, Shovel and Tank. A stage controls only *which archetype* carries each drop and *from which lane* it comes.

**Mix line.** Approximate share of the 676 half-tiles per terrain, including the eight enclosure bricks. `—` means none.

**Times.** T1P / T2P targets from §D.8, in seconds.

### E.2 Motif glossary

| Motif | Definition |
|---|---|
| PIL(m) | Pillar: a 2 × 2 block of material m (`B` or `S`) |
| POST | PIL(S) |
| THIN / THICK / RAMPART | Wall 1 / 2 / 4 half-tiles thick (1 / 2 / 4 brick shots to breach) |
| BAR | Horizontal wall run; `BAR thin B r5 c2–23` |
| COL | Vertical wall run; `COL thick B c4–5 r6–11` |
| GATE | A 2-wide (or wider) opening left in a wall; open ground unless stated |
| PLUG | A gate filled with thin brick: closed until shot (a one-shot door) |
| WINDOW | A 2-wide `W` segment in an `S` or `B` wall: shoot through, cannot drive through |
| LINTEL | A bar over the HQ court at c10–15, thin (r21) or thick (r20–21); it shields the enclosure from fire straight down the center |
| SHOULDER | A block beside the HQ court (c2–7 / c18–23, r20–22) |
| BAFFLE | A short bar placed to break a straight run or sightline |
| SCREEN | A thin brick segment 2–6 long, horizontal or vertical |
| TERRACE | A thin bar spanning most of the width, with offset gates |
| CHIMNEY | A tall thick brick block (≥ 6 wide, ≥ 10 tall) |
| CHECKER | Pillars on a 4-half-tile lattice, leaving 2-wide lanes |
| CTR | Container: 4 × 4 with a 2 × 2 `S` core and a 12-cell `B` ring |
| HCT | Half container: 4 × 2, `B S S B` in both rows |
| PIPE | Thin `S` bar spanning a gallery, with valves |
| VALVE | A PLUG in a PIPE |
| GALLERY | A long 4-row-tall horizontal corridor between two bars |
| SEAM | A thick `S` bar across the whole width |
| CROSS | A thick `S` plus-shape dividing the map into quadrants |
| HATCH | A thick-brick section in an `S` structure |
| HEDGE | A thin `B` bar with a 1-row `F` strip directly south of it |
| GROVE | An `F` rectangle |
| ORCHARD | GROVE 2 × 2 on a 4-half-tile lattice |
| BELT | An `F` band spanning most of the width |
| VEIL | `F` over the approaches to the HQ court |
| POND / LAKE | A `W` / `I` rectangle with notched corners |
| RIVER / CHANNEL / MOAT | A `W` band 2 wide (horizontal or vertical) |
| FORD / BRIDGE | A 2- or 4-wide ground gap in a water band |
| ICE BRIDGE | A 2- or 4-wide `I` gap in a water band (crossing on ice) |
| RINK / PATCH / GLACIS | `I` areas: a full-width band / an isolated rectangle / an ice slope in front of a fortification |
| CHUTE / ICE PATH | An `I` lane 2 wide between walls or through forest |
| RISER | A thin `S` segment directly below an ice terrace |
| STRIPES | Alternating 2-row `F` and `I` bands |
| RIDGE | A full-width thick `S` bar with brick SADDLES (thick-brick sections) |
| CORNER-L | A thick brick L-shape at a corner of a court |
| RING | A wall enclosing an area, with gates |
| BASTION (BST) | A 4 × 4 block: a 2 × 2 `S` core in the corner nearest the map centre and a `B` L around it |
| SALIENT | A POST protruding in front of a wall |
| CRENEL | A wall of alternating 2-wide `S` and `B` blocks |
| CITADEL | A thick brick wall around a flank spawn, with an `S` corner tower |
| SIEGE LINE | 3 rows: thin `S` (north face), thin `B`, thin `W` (ditch), with sally PORTS (2-wide gaps through all three) |
| RUBBLE | Thin brick chunks 1 × 2–6 or 2–4 × 1 at a stated density |
| CRATER | An open 4 × 4 area inside rubble |
| CAUSEWAY | An open lane between two parallel water bands |
| YARD / COURT | An open area ≥ 6 × 6 |

### E.3 Summary matrix

Roster = Basic Fast Power Armor. R = roster value, H = hit load (§D.1).

| # | Name | Env | Role | D | TM | Roster B F P A | R | H | Carriers C / R / L | Layout class | T1P / T2P |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 01 | Opening Gate | Classic | opener (legacy) | 2.0 | +0.5 | 12 6 2 0 | 3000 | 20 | B / B / P | Defensive lanes | 110 / 70 |
| 02 | Frost Line | Classic | spike (legacy) | 4.0 | +0.5 | 8 5 4 3 | 4200 | 29 | seeded | Terrain sampler | 145 / 95 |
| 03 | Mortar Rows | Classic | recovery | 2.5 | +0.5 | 12 5 3 0 | 3100 | 20 | B / B / B | Destructible terraces | 110 / 70 |
| 04 | Twin Chimneys | Classic | rise | 3.0 | +0.5 | 10 6 3 1 | 3500 | 23 | F / B / B | Defensive lanes, steel cover | 120 / 80 |
| 05 | Crossfire Court | Classic | rise | 3.5 | +0.0 | 9 5 4 2 | 3900 | 26 | B / P / B | Open arena | 125 / 80 |
| 06 | Kiln Alleys | Classic | recovery | 3.0 | +0.0 | 10 5 4 1 | 3600 | 23 | B / F / B | Defensive lanes | 110 / 75 |
| 07 | Red Maze | Classic | rise | 4.0 | +0.5 | 8 6 4 2 | 4000 | 26 | B / B / A | Maze | 135 / 85 |
| 08 | Steel Seam | Classic | rise | 4.5 | +0.5 | 7 6 4 3 | 4300 | 29 | P / F / B | Choke points, steel | 145 / 95 |
| 09 | Paper Walls | Classic | recovery | 3.5 | +0.0 | 10 3 5 2 | 3900 | 26 | B / B / F | Destructible screens | 125 / 80 |
| 10 | Garrison Square | Classic | finale | 5.5 | +1.0 | 7 5 5 3 | 4400 | 29 | B / A / P | Fortification | 155 / 100 |
| 11 | Hedgerow Run | Countryside | opener | 3.5 | +0.5 | 10 5 3 2 | 3700 | 26 | B / B / B | Forest, lanes | 135 / 85 |
| 12 | Millpond | Countryside | rise | 4.0 | +0.5 | 9 6 3 2 | 3800 | 26 | B / F / B | Water barrier, multi-route | 135 / 85 |
| 13 | Orchard Ambush | Countryside | rise | 4.5 | +1.0 | 8 7 3 2 | 3900 | 26 | B / F / B | Forest ambush | 145 / 95 |
| 14 | Two Fords | Countryside | rise | 5.0 | +0.5 | 7 5 5 3 | 4400 | 29 | A / F / B | Water, choke points | 145 / 95 |
| 15 | Haystack Field | Countryside | recovery | 4.0 | +0.0 | 9 4 5 2 | 4000 | 26 | B / B / P | Open arena | 125 / 80 |
| 16 | Willow Bend | Countryside | rise | 5.0 | +0.5 | 6 6 5 3 | 4500 | 29 | F / P / B | Multi-route (asymmetric), water | 145 / 95 |
| 17 | Plough Lines | Countryside | rise | 5.5 | +0.5 | 6 5 5 4 | 4700 | 32 | P / A / B | Defensive lanes, forest | 160 / 105 |
| 18 | Barnyard Siege | Countryside | rise | 6.0 | +1.0 | 5 7 4 4 | 4700 | 32 | B / F / B | Fortification, water | 170 / 110 |
| 19 | Quiet Meadow | Countryside | recovery | 4.5 | +0.0 | 8 4 5 3 | 4300 | 29 | A / P / B | Open arena, forest | 135 / 90 |
| 20 | Riverside Stand | Countryside | finale | 6.5 | +1.0 | 4 6 6 4 | 5000 | 32 | F / A / P | Multi-route, water, forest | 170 / 110 |
| 21 | Loading Bay | Industrial | opener | 5.0 | +0.5 | 9 3 5 3 | 4200 | 29 | B / B / P | Steel cover, lanes | 145 / 95 |
| 22 | Pipe Gallery | Industrial | rise | 5.5 | +0.5 | 6 5 6 3 | 4600 | 29 | F / P / P | Lanes, steel | 145 / 95 |
| 23 | Foundry Floor | Industrial | rise | 6.0 | +0.5 | 6 4 6 4 | 4800 | 32 | P / B / F | Water, steel, choke points | 160 / 105 |
| 24 | Container Maze | Industrial | rise | 6.5 | +0.5 | 4 6 6 4 | 5000 | 32 | P / A / B | Maze, steel | 160 / 105 |
| 25 | Shift Change | Industrial | recovery | 5.5 | +0.0 | 5 6 6 3 | 4700 | 29 | B / B / A | Open arena, steel cover | 135 / 90 |
| 26 | Coolant Canals | Industrial | rise | 6.5 | +0.5 | 5 4 7 4 | 5000 | 32 | F / P / B | Water, multi-route | 160 / 105 |
| 27 | Gantry Cross | Industrial | rise | 7.0 | +1.0 | 4 5 6 5 | 5200 | 35 | A / F / P | Multi-route, steel | 180 / 115 |
| 28 | Smelter Gate | Industrial | rise | 7.5 | +1.0 | 3 6 6 5 | 5300 | 35 | A / P / F | Choke point, steel | 180 / 115 |
| 29 | Yard Lights | Industrial | recovery | 6.0 | +0.0 | 5 5 6 4 | 4900 | 32 | B / A / A | Open arena | 150 / 95 |
| 30 | Iron Works | Industrial | finale | 8.0 | +1.0 | 2 6 6 6 | 5600 | 38 | P / P / A | Steel fortification | 190 / 125 |
| 31 | First Frost | Winter | opener | 6.0 | +0.5 | 6 5 5 4 | 4700 | 32 | B / B / F | Ice, open | 160 / 105 |
| 32 | Skating Line | Winter | rise | 6.5 | +1.0 | 5 7 4 4 | 4700 | 32 | A / F / B | Ice field, lanes | 170 / 110 |
| 33 | Pine Hollow | Winter | rise | 7.0 | +1.0 | 4 6 5 5 | 5100 | 35 | B / P / B | Forest ambush, ice | 180 / 115 |
| 34 | Frozen Locks | Winter | rise | 7.5 | +1.0 | 4 4 7 5 | 5300 | 35 | P / F / B | Water, ice, choke points | 180 / 115 |
| 35 | Thaw Channel | Winter | recovery | 6.0 | +0.5 | 5 6 5 4 | 4800 | 32 | A / B / A | Water, open | 160 / 105 |
| 36 | Snowblind | Winter | rise | 7.5 | +1.0 | 3 5 7 5 | 5400 | 35 | A / P / P | Forest ambush, ice | 180 / 115 |
| 37 | Glacier Steps | Winter | rise | 8.0 | +1.0 | 3 4 7 6 | 5600 | 38 | P / F / A | Ice, multi-route (asymmetric) | 190 / 125 |
| 38 | Whiteout Ridge | Winter | rise | 8.0 | +1.0 | 2 7 5 6 | 5500 | 38 | F / A / B | Ice, choke points, steel | 190 / 125 |
| 39 | Frozen Lake | Winter | recovery | 7.0 | +0.5 | 4 5 6 5 | 5200 | 35 | A / A / A | Ice, open | 170 / 110 |
| 40 | Polar Bastion | Winter | finale | 8.5 | +1.0 | 1 6 7 6 | 5800 | 38 | A / P / A | Fortification, ice, water | 190 / 125 |
| 41 | Outer Works | Stronghold | opener | 7.0 | +0.5 | 4 6 4 6 | 5200 | 38 | B / A / A | Destructible ramparts | 180 / 120 |
| 42 | Burnt Causeway | Stronghold | rise | 7.5 | +0.5 | 3 5 6 6 | 5500 | 38 | P / F / B | Lanes, water, forest | 180 / 120 |
| 43 | Ember Ward | Stronghold | rise | 8.0 | +1.0 | 2 5 7 6 | 5700 | 38 | A / P / F | Steel cover, crossfire | 190 / 125 |
| 44 | Rubble Mile | Stronghold | rise | 8.5 | +1.0 | 2 4 7 7 | 5900 | 41 | P / A / F | Destructible rubble | 205 / 135 |
| 45 | Ash Garden | Stronghold | recovery | 7.0 | +0.5 | 4 4 6 6 | 5400 | 38 | A / A / A | Open arena | 180 / 120 |
| 46 | Siege Lines | Stronghold | rise | 8.5 | +1.0 | 2 5 6 7 | 5800 | 41 | F / A / F | Choke points, water, steel | 205 / 135 |
| 47 | Twin Citadels | Stronghold | rise | 9.0 | +1.0 | 0 6 7 7 | 6100 | 41 | F / A / P | Fortification (spawn citadels) | 205 / 135 |
| 48 | Last Rampart | Stronghold | rise | 9.0 | +1.0 | 0 5 7 8 | 6300 | 44 | A / F / P | Fortification, multi-route | 215 / 140 |
| 49 | The Long Watch | Stronghold | recovery | 8.0 | +0.5 | 1 6 6 7 | 5900 | 41 | A / A / A | Open arena | 195 / 125 |
| 50 | Eagle's Keep | Stronghold | finale | 10.0 | +1.5 | 0 5 6 9 | 6400 | 47 | A / A / A | Fortification (finale) | 245 / 160 |

Variety check: open arenas 05, 15, 19, 25, 29, 31, 35, 39, 45, 49 (each a different terrain theme); defensive lanes 01, 04, 06, 17, 21, 22, 32, 42; choke points 08, 14, 23, 28, 34, 38, 46; multi-route 12, 16, 20, 26, 27, 37, 48; forest ambush 11, 13, 33, 36 (forest also shapes 12, 14–20, 31, 35, 37–40, 42, 43, 45 and 48–50); water barriers 12, 14, 16, 20, 23, 26, 34, 35, 42, 46; ice fields 31–40, 48, 50; destructible fortifications 03, 09, 10, 18, 41, 44, 47; steel cover 04, 21, 24, 25, 27, 30, 43; mazes 07, 24. Each stage's one-line identity in §E.4 names a feature no other stage shares.

### E.4 Stage sheets

#### Chapter 1 — Classic Brick (01–10)

Chapter goal: by stage 10 the player reads lanes, digs deliberately, uses steel as cover, protects the enclosure and fights Armor. Mostly brick, steel arrives at 04, water windows at 08.

**01 Opening Gate** — Classic · opener (legacy, unchanged) · D 2.0 (TM +0.5)
- **Identity.** A symmetric brick field whose short center approach runs straight at the HQ lintel. It is the first lesson in guarding the middle.
- **Terrain (as authored in G4).** `M` · B 24.6 %, no other terrain. Thick blocks at r3–4 (c2–5, c8–9), a center bar c10–15 r5–6, staggered pillars and short columns through r7–14, a broken brick line at r16–17 (c0–3, c8–9, c12–13) and a thin lintel r20 c8–17 with posts c4–5 r19–21. Path lengths are in §B.4.
- **Roster.** B12 F6 P2 A0 · `BBFBBFBFPBBFBBFBBPFB` · carriers B / B / P.
- **Rhythm.** Basics with a Fast about every third entry; Power at 9 and 18.
- **Challenge / mastery.** Shooting through brick; holding the center while flank enemies take the long way around.
- **Time.** 110 / 70 s.

**02 Frost Line** — Classic · legacy spike (unchanged) · D 4.0 (TM +0.5)
- **Identity.** The terrain primer: one small example of every terrain type, plus the first three Armor tanks.
- **Terrain (as authored in G4).** `M` · B 14.8 %, S 3.6 %, W 4.1 %, F 4.7 %, I 2.7 %. Steel posts c6–7 / c18–19 r3–4; corner groves c0–3 r6–8; a center pond c10–15 r8–9 over an ice patch c10–15 r11–13; steel edge posts c0–1 r10–11; edge water c0–3 r14–15; steel posts c10–11 / c14–15 r15; brick shoulders r17–21 with steel posts c6–7 / c18–19 r20.
- **Roster.** B8 F5 P4 A3 · no `sequence` (seeded shuffle) · carriers vary per seed (campaign seed 1: P / A / F).
- **Challenge / mastery.** A first look at water (shoot across), forest (hidden tanks), ice (slides) and steel (cannot be shot), together with Armor's four hits. Stage 03 is the recovery.
- **Time.** 145 / 95 s.

**03 Mortar Rows** — Classic · recovery · D 2.5 (TM +0.5)
- **Identity.** Four thin brick terraces with offset gates turn the field into a ladder that the player shoots their way down.
- **Terrain.** `M` · B ≈ 13 %, — S/W/F/I. TERRACE thin B r5 c2–23 and r13 c2–23, gates c6–7, c12–13, c18–19. TERRACE thin B r9 c2–23 and r17 c2–23, gates c2–3, c9–10, c15–16, c22–23. PIL(B) c4–5 r20–21. Routes: a zigzag from gate to gate; the center gate column c12–13 is open at r5 and r13 but closed at r9 and r17, so straight center fire is broken twice.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B12 F5 P3 A0 · `BBFBBFBBPBBFBFPBBBFP` · carriers B / B / B.
- **Rhythm.** A steady Basic drill; five Fasts spread through the order (3, 6, 12, 14, 19); Power late (9, 15, 20).
- **Challenge / mastery.** A thin wall opens in one shot. Learn to create gates where you need them instead of walking to the existing ones.
- **Time.** 110 / 70 s.

**04 Twin Chimneys** — Classic · rise · D 3.0 (TM +0.5)
- **Identity.** Two tall brick chimneys flank a wide central avenue that runs from the center spawn to a lintel guarded by the campaign's first steel posts.
- **Terrain.** `M` · B ≈ 23 %, S ≈ 1 %. CHIMNEY thick B c3–8 r5–9 and r12–16 (a 2-row flue at r10–11 crosses it). Avenue c9–16 r3–20, open apart from a thin bollard c12–13 r12. Flank corridors c0–2 (3 wide) beside the chimneys. SHOULDER thin B r22 c2–7.
- **HQ.** LINTEL thick c10–15 r19–20; POST c5–6 r19–20.
- **Roster.** B10 F6 P3 A1 · `BBBFBBFPBFBPFFBFBBAP` · carriers F / B / B.
- **Rhythm.** Center-lane pressure: entries 4, 7, 10, 13 and 16 (all center) are Fast and run down the avenue; the Armor arrives last at center (19).
- **Challenge / mastery.** Steel cannot be shot (yet). Cover the avenue and use the posts. The first carrier is a Fast tank on the avenue: tag it quickly.
- **Time.** 120 / 80 s.

**05 Crossfire Court** — Classic · rise · D 3.5 (TM 0)
- **Identity.** An empty court in the middle of the map, framed by four brick corner-Ls, where all three spawn streams meet.
- **Terrain.** `M` · B ≈ 14 %. CORNER-L thick B: horizontal c4–9 r6–7 plus vertical c4–5 r8–9 (north-west); horizontal c4–9 r16–17 plus vertical c4–5 r14–15 (south-west). Court gates: north c10–15 r6–7, south c10–15 r16–17, west c4–5 r10–13. PIL(B) c2–3 r3–4 (spawn shield). BAFFLE thin B r19 c4–7.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B9 F5 P4 A2 · `BFBBFPABBFPBFPBBFBPA` · carriers B / P / B.
- **Rhythm.** Three waves (entries 1–7, 8–14, 15–20), each ending with a heavy tank (A, P, A).
- **Challenge / mastery.** Several enemies in the open at once. Use bullet cancellation, and fight on the court's edges rather than in its middle.
- **Time.** 125 / 80 s.

**06 Kiln Alleys** — Classic · recovery · D 3.0 (TM 0)
- **Identity.** Three long alleys, one under each spawn, separated by thick kiln walls, merge into one forecourt before the HQ.
- **Terrain.** `M` · B ≈ 24 %. Kiln walls thick B c4–9 r3–8 and r11–16 (a 2-row vent at r9–10 crosses between alleys). Alleys: west c0–3, center c10–15, east (mirror) c22–25. Forecourt r17–22 open across the width.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B10 F5 P4 A1 · `BFPBFBBBPBFBBFPBPBAF` · carriers B / F / B.
- **Rhythm.** Lane-locked: the center alley sends Basics (the Armor last), the east alley Fasts, the west alley alternates Power and Basic. Each alley's mouth has a predictable character.
- **Challenge / mastery.** Reading lanes: the spawn rotation is visible here. A rest after 04–05.
- **Time.** 110 / 75 s.

**07 Red Maze** — Classic · rise · D 4.0 (TM +0.5)
- **Identity.** A brick maze of 2–3-wide corridors where every wall is a door the player can open.
- **Terrain.** `M` · B ≈ 27 %. Bands thick B across c0–25: r5–6 (gates c2–3, c12–13), r10–11 (gates c6–7), r15–16 (gates c8–9, aligned with the player columns). Stubs thick B: c8–9 r7–9; c4–5 r12–14 and c12–13 r12–14. Corridors r2–4, r7–9, r12–14; open south yard r17–22.
- **HQ.** LINTEL thick c10–15 r20–21; SCREEN thin B c6–7 r21–22.
- **Roster.** B8 F6 P4 A2 · `FBFBFBFBPFBPBFBPBAPA` · carriers B / B / A.
- **Rhythm.** Fast skirmishers early (1–10 alternate Fast and Basic), heavies late; the first Armor carrier (18, west).
- **Challenge / mastery.** Shortcuts: dig toward enemies and drops instead of following the corridors. Drops land in corridor tiles.
- **Time.** 135 / 85 s.

**08 Steel Seam** — Classic · rise · D 4.5 (TM +0.5)
- **Identity.** A steel seam crosses the whole field at mid-height; three brick plugs and two water windows are the only ways through.
- **Terrain.** `M` · S ≈ 5 %, B ≈ 9 %, W ≈ 1 %. SEAM thick S r11–12 c0–25 with PLUG thick B c4–5 and c12–13 and WINDOW W c8–9. PIL(B) c8–9 r4–5, c4–5 r6–7 and c12–13 r7–8 (the center pillar makes center tanks pick a side). BAFFLE thin B r15 c2–7. POST c12–13 r16–17 below the center plug (a splitter).
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B7 F6 P4 A3 · `BFBPAFBFPBFABFPBFBAP` · carriers P / F / B.
- **Rhythm.** One Armor per lane (5 right, 12 left, 19 center) to probe each plug in turn.
- **Challenge / mastery.** Choke points: hold the plugs from the south and shoot through the windows. A star-3 player can open the seam, which also opens routes for enemies.
- **Time.** 145 / 95 s.

**09 Paper Walls** — Classic · recovery · D 3.5 (TM 0)
- **Identity.** Dozens of thin, one-shot brick screens in loose diagonals; the player redraws the map with every shot.
- **Terrain.** `M` · B ≈ 12 %, all thin. SCREEN thin B diagonal: c2–6 r4, c4–8 r7, c6–10 r10, c8–11 r13. Vertical SCREEN c3 r9–14. SCREEN c11–14 r16 (center). SCREEN r19 c4–8.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B10 F3 P5 A2 · `BPBBPBFBPBBPFBABPFBA` · carriers B / B / F.
- **Rhythm.** Snipers interleaved: a Power tank every 3–5 entries; the two Armor at 15 and 20.
- **Challenge / mastery.** Sightline management. Power bullets cut screens as fast as yours do, so keep the screens that shield you.
- **Time.** 125 / 80 s.

**10 Garrison Square** — Classic · **finale** · D 5.5 (TM +1.0)
- **Identity.** The HQ stands inside a walled square with steel corners, behind a field of brick pillars that hides every approach.
- **Terrain.** `M` · B ≈ 17 %, S ≈ 2 %. CHECKER PIL(B): r4–5 at c2–3, c6–7, c10–11; r8–9 at c4–5, c8–9; r12–13 at c2–3, c6–7, c10–11 (center c12–13 stays open). RING thick B: top r17–18 c5–20 with gates c8–9 and c16–17; sides c5–6 r19–25 with gates at r21–22. POST at the top corners c5–6 r17–18. POST c12–13 r19–20 inside the square.
- **HQ.** RING + LINTEL thin r21 c10–15.
- **Roster.** B7 F5 P5 A3 · `BBFBFBPFBPAFBPBAFPAP` · carriers B / A / P.
- **Rhythm.** An escalating siege: six light entries, mixed middle, the last seven mostly Power and Armor.
- **Challenge / mastery.** Everything in Chapter 1: gates, steel cover, lanes through the pillars, Armor at the wall. A star-3 player can open the corners, at a cost.
- **Time.** 155 / 100 s.

#### Chapter 2 — Countryside (11–20)

Chapter goal: forest and water as tactical terrain. No steel and no ice in this chapter, so the new rules stand out.

**11 Hedgerow Run** — Countryside · opener · D 3.5 (TM +0.5)
- **Identity.** Three hedgerows, each a thin brick wall with a forest strip on its south side, divide open pasture into bands.
- **Terrain.** `M` · B ≈ 10 %, F ≈ 10 %. HEDGE r5/r6 c2–23 with gaps c6–7; HEDGE r11/r12 c0–25 with gaps c2–3 and c12–13; HEDGE r17/r18 c4–21 with gaps c8–9. GROVE F c2–3 r20–21.
- **HQ.** VEIL F r22 c4–7; LINTEL thin r21 c10–15.
- **Roster.** B10 F5 P3 A2 · `BBFBBFBPBFBABFPBFBPA` · carriers B / B / B.
- **Rhythm.** A gentle opener: mostly Basic, Fasts hidden in the mix, Armor at 12 and 20.
- **Challenge / mastery.** Forest hides tanks and shots in both directions; learn the edge hint and shoot at movement under the strips.
- **Time.** 135 / 85 s.

**12 Millpond** — Countryside · rise · D 4.0 (TM +0.5)
- **Identity.** A large central millpond blocks the direct route: enemies walk its banks while bullets fly straight across.
- **Terrain.** `M` · W ≈ 10 %, B ≈ 7 %, F ≈ 5 %. POND W c8–17 r8–14 with the four corner half-tiles notched to ground. Mill thick B c11–14 r15–16. Bank GROVE F c4–7 r9–12. BAR thin B r4 c4–9 (fence). SCREEN thin B r18 c3–8.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B9 F6 P3 A2 · `BFBBFFPBBBFFABPBFBAP` · carriers B / F / B.
- **Rhythm.** The flank lanes carry Fasts around the banks; center entries (the Armor at 13 and 19) arrive straight at the pond and must choose a bank.
- **Challenge / mastery.** Water blocks tanks, not bullets. Snipe across the pond from the south bank, but watch the bank groves.
- **Time.** 135 / 85 s.

**13 Orchard Ambush** — Countryside · rise · D 4.5 (TM +1.0)
- **Identity.** A regular orchard covers the north and middle, a canopy belt hides the last approach, and seven Fast tanks dart between the trees.
- **Terrain.** `M` · F ≈ 18 %, B ≈ 6 %. ORCHARD GROVE 2 × 2 at c2–3, c6–7, c10–11 × r4–5, r8–9, r12–13 (center c12–13 stays open). BELT F r16–17 c0–25. BAR thin B r19 c2–7.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B8 F7 P3 A2 · `BFFBBFFPBFFBABFPBBAP` · carriers B / F / B.
- **Rhythm.** Fast bursts: Fasts arrive in back-to-back pairs (2–3, 6–7, 10–11).
- **Challenge / mastery.** Tracking concealed fast movers. Pre-aim at the belt's exits instead of chasing.
- **Time.** 145 / 95 s.

**14 Two Fords** — Countryside · rise · D 5.0 (TM +0.5)
- **Identity.** A river cuts the map in half, with fords only near the edges: the center spawn's tanks must detour while snipers duel across the water.
- **Terrain.** `M` · W ≈ 5 %, B ≈ 7 %, F ≈ 1 %. RIVER W r12–13 c0–25 with FORD c4–7 (and its mirror). Reeds GROVE F c8–9 r10–11. BAR thin B r5 c4–9. PIL(B) c12–13 r7–8. BAFFLE thin B r16 c3–8 south of each ford.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B7 F5 P5 A3 · `BPFAFPBPBAFFBBPBPBAF` · carriers A / F / B.
- **Rhythm.** All three Armor come from the center (4, 10, 19), so they detour to a ford; Powers and Fasts come from the flank lanes, right next to the fords.
- **Challenge / mastery.** Holding two fords at once; cross-river fire.
- **Time.** 145 / 95 s.

**15 Haystack Field** — Countryside · recovery · D 4.0 (TM 0)
- **Identity.** An open field dotted with single brick haystacks and small groves: nothing blocks for long, and every drop is easy to reach.
- **Terrain.** `M` · B ≈ 8 %, F ≈ 2 %. PIL(B) at c2–3 r5–6, c8–9 r4–5, c5–6 r9–10, c10–11 r10–11, c2–3 r14–15, c7–8 r15–16 and c4–5 r19–20. GROVE F c0–1 r9–10 and c12–13 r12–13.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B9 F4 P5 A2 · `BPBBFBPBFPBABFPBFPBA` · carriers B / B / P.
- **Rhythm.** An even trickle with no clusters.
- **Challenge / mastery.** Open-field duels and collecting drops. A breather after the fords.
- **Time.** 125 / 80 s.

**16 Willow Bend** — Countryside · rise · D 5.0 (TM +0.5)
- **Identity.** A single river enters from the north between the center and east spawns and bends west across the field, so the east spawn has a short dry route and the others must bridge or go round.
- **Terrain.** `A` · W ≈ 9 %, F ≈ 5 %, B ≈ 6 %. RIVER W c18–19 r0–9, then r10–11 c4–19 with a BRIDGE c8–9, then c4–5 r12–19 (ending above r20, so the west strip c0–3 passes round its end). Willows GROVE F c20–21 r3–8, c6–11 r8–9 and c6–7 r13–18. BAR thin B r14 c10–17 and r18 c14–21.
- **HQ.** SHOULDER thick B c18–21 r21–22 (east side only); LINTEL thin r21 c10–15.
- **Roster.** B6 F6 P5 A3 · `BFPFBFPBAFPBFPABFBAP` · carriers F / P / B.
- **Rhythm.** The short east lane gets the pressure (Fast, Power); the long west lane gets Armor (9, 15), which arrives late.
- **Challenge / mastery.** Asymmetric defense: weight the east, but do not forget the bridge.
- **Time.** 145 / 95 s.

**17 Plough Lines** — Countryside · rise · D 5.5 (TM +0.5)
- **Identity.** Long north–south furrows of single-width brick split the field into seven parallel lanes under a forest headland.
- **Terrain.** `M` · B ≈ 13 %, F ≈ 8 %. COL thin B (1 wide) at c3, c7 and c10, r3–15, interrupted by a headland BELT F r9–10 c0–25. Lanes: c0–2, c4–6, c8–9 (player column), c11–14 (center). SCREEN thin B r18 c4–6.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B6 F5 P5 A4 · `BFBPBFPFBBAFPFAAPBPA` · carriers P / A / B.
- **Rhythm.** A column of snipers: Power on center entries 4, 7, 13 and 19 fires straight down the center lane; Armor from entry 11 (11, 15, 16, 20).
- **Challenge / mastery.** Lane fighting. Open a furrow to change lanes, and use the headland to cross unseen.
- **Time.** 160 / 105 s.

**18 Barnyard Siege** — Countryside · rise · D 6.0 (TM +1.0)
- **Identity.** The HQ stands inside a walled farmyard with water troughs and forest barns, and seven Fast tanks open the assault.
- **Terrain.** `M` · B ≈ 8 %, W ≈ 2 %, F ≈ 4 %. RING thin B: top r16 c3–22 with gates c6–7 and c12–13; side c3 r17–25 with a gate at r22–23. Troughs W c4–7 r17–18 (directly under the wall, leaving r19–20 clear). Barns GROVE F c4–7 r21–22. North: PIL(B) c6–7 r6–7 and c12–13 r9–10; hay GROVE F c2–3 r10–11.
- **HQ.** RING + LINTEL thin r21 c10–15.
- **Roster.** B5 F7 P4 A4 · `FFFBFFPBFAFPBAPBABPA` · carriers B / F / B.
- **Rhythm.** A Fast rush first (five of the first six entries), Armor from entry 10 onward.
- **Challenge / mastery.** Defending from inside a compound: the troughs pass your shots, the barns hide you.
- **Time.** 170 / 110 s.

**19 Quiet Meadow** — Countryside · recovery · D 4.5 (TM 0)
- **Identity.** A wide meadow below a forest belt, with two small ponds; the Armor walks into long, clean firing lines.
- **Terrain.** `M` · F ≈ 10 %, W ≈ 4 %, B ≈ 4 %. BELT F r3–5 c2–23. POND W c5–8 r12–14. PIL(B) c2–3 r17–18. SCREEN thin B c12–13 r16.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B8 F4 P5 A3 · `BBPABFBPBFPBAFBPFBPA` · carriers A / P / B.
- **Rhythm.** Armor spaced far apart (4, 13, 20) with breathing room between; an Armor carrier first.
- **Challenge / mastery.** Long-range Armor kills; banking drops before the finale.
- **Time.** 135 / 90 s.

**20 Riverside Stand** — Countryside · **finale** · D 6.5 (TM +1.0)
- **Identity.** Two parallel rivers make a forested island; their bridges are offset, so every crossing zigzags past the island and the HQ's guns.
- **Terrain.** `M` · W ≈ 13 %, F ≈ 7 %, B ≈ 8 %. North RIVER W r7–8 c0–25 with a BRIDGE c2–3 (edges). South RIVER W r15–16 c0–25 with a BRIDGE c8–9 (in line with the player column). Island: GROVE F c4–9 r10–13; island bunker thick B c11–14 r10–13. BAR thin B r4 c5–10. BAFFLE thin B r19 c6–9.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B4 F6 P6 A4 · `FBFFBFPPBPAPFAPAFPBA` · carriers F / A / P.
- **Rhythm.** Three acts: Fasts probe (1–6), a Power barrage (7–13), an Armor push (14–20).
- **Challenge / mastery.** Forest and water combined; holding offset crossings on several routes.
- **Time.** 170 / 110 s.

#### Chapter 3 — Industrial (21–30)

Chapter goal: steel decides. Cover is permanent until star 3, sightlines are long, chokes are real. No forest and no ice, so readability stays high under the overcast lighting.

**21 Loading Bay** — Industrial · opener · D 5.0 (TM +0.5)
- **Identity.** A regular grid of shipping containers, each a brick skin around a steel core, with straight aisles between them.
- **Terrain.** `M` · B ≈ 19 %, S ≈ 6 %. CTR at c2–5 and c8–11 × r4–7 and r10–13 (eight in total with the mirror). Aisles c0–1, c6–7, c12–13 (center) and r8–9, r14–15. BAR thin B r16 c2–9 (dock edge). POST c4–5 r18–19 (bollards).
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B9 F3 P5 A3 · `BPBBFPABBPBFAPBBFPBA` · carriers B / B / P.
- **Rhythm.** Regular shifts: three blocks of about seven entries, each closed by an Armor (7, 13, 20).
- **Challenge / mastery.** Shoot the skin away and the steel core stays as cover, for you and for them.
- **Time.** 145 / 95 s.

**22 Pipe Gallery** — Industrial · rise · D 5.5 (TM +0.5)
- **Identity.** Three steel pipes run east–west and turn the map into long galleries where Power tanks snipe along the rows.
- **Terrain.** `M` · S ≈ 9 %, B ≈ 5 %. PIPE thin S r6 c2–23 with a VALVE c6–7 and an open gap c12–13; PIPE thin S r11 c0–25 with VALVES c2–3 and c8–9; PIPE thin S r16 c3–22 with VALVES c5–6 and c12–13. POST c12–13 r9–10 (on the middle pipe, leaving r7–8 as the lane). POST c10–11 r12–13 (under the middle pipe, leaving r14–15). Galleries r7–10 and r12–15.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B6 F5 P6 A3 · `BPBFFPBBPAPFFFABPPAB` · carriers F / P / P.
- **Rhythm.** Snipers on the flank lanes (Power at 2, 6, 9, 11, 17, 18); a Fast burst in the middle (12–14).
- **Challenge / mastery.** Line-of-fire discipline: never idle in a gallery's line. Valves are one-shot doors; a thin pipe falls to one star-3 shot.
- **Time.** 145 / 95 s.

**23 Foundry Floor** — Industrial · rise · D 6.0 (TM +0.5)
- **Identity.** A massive steel furnace sits dead center between two coolant channels that can be shot across but only crossed at their ends.
- **Terrain.** `M` · S ≈ 7 %, W ≈ 7 %, B ≈ 9 %. Furnace S c9–16 r8–13. Hopper thick B c10–15 r5–6. CHANNEL W c5–6 r5–16. Lanes c7–8 between channel and furnace. Ladle thick B c11–14 r16–17. Slag heap thick B c2–5 r19–20.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B6 F4 P6 A4 · `BPBPFBAAPFBPFBPAAFBP` · carriers P / B / F.
- **Rhythm.** Armor in pairs (7–8, 16–17): two Armor tanks enter in consecutive slots and squeeze down the narrow furnace lanes together.
- **Challenge / mastery.** Narrow lanes and water windows: shoot across the channels at tanks in the furnace lanes.
- **Time.** 160 / 105 s.

**24 Container Maze** — Industrial · rise · D 6.5 (TM +0.5)
- **Identity.** Containers stacked into a tight steel-and-brick maze where the center is blocked twice and star-3 shots carve your own shortcuts.
- **Terrain.** `M` · S ≈ 7 %, B ≈ 14 %. CTR c2–5 r4–7; HCT c8–11 r5–6; CTR c5–8 r10–13; CTR c11–14 r10–13 (center); barrier row r15–16: HCT c2–5, HCT c8–11, POST c12–13 (gates at c6–7 and the edges). Aisles are all 2 wide.
- **HQ.** LINTEL thin r21 c10–15; SHOULDER thick B c4–7 r20–21.
- **Roster.** B4 F6 P6 A4 · `FBFPFAPFBPAFPBFAPBPA` · carriers P / A / B.
- **Rhythm.** Hunters in the maze: Fasts spread through the first 15 entries; Armor every five.
- **Challenge / mastery.** Navigation under pressure; star 3 turns the maze into open ground, so protect your upgrade.
- **Time.** 160 / 105 s.

**25 Shift Change** — Industrial · recovery · D 5.5 (TM 0)
- **Identity.** An open factory hall held up by a regular colonnade of steel posts: clean sightlines, honest cover, nothing to dig.
- **Terrain.** `M` · S ≈ 7 %, B ≈ 4 %. POST at c3–4 and c8–9 × r5–6, r10–11 and r15–16 (twelve with the mirror). SCREEN thin B c11–14 r8 (a low machine in the center lane).
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B5 F6 P6 A3 · `FPFBPFAPFBBPFAPFBAPB` · carriers B / B / A.
- **Rhythm.** Pulse: light and heavy alternate with no clusters.
- **Challenge / mastery.** Peek-and-shoot around posts. A rest before the canals.
- **Time.** 135 / 90 s.

**26 Coolant Canals** — Industrial · rise · D 6.5 (TM +0.5)
- **Identity.** A grid of coolant canals splits the plant into islands joined by narrow catwalks; Power tanks fire across the water from every island.
- **Terrain.** `M` · W ≈ 18 %, B ≈ 3 %, S ≈ 1 %. CANAL W r7–8 c0–25 with catwalks c2–3 and c12–13; CANAL W r14–15 c0–25 with a catwalk c9–10; CANAL W c6–7 r3–19 with a catwalk at r11–12 (crossings with the horizontal canals stay water). POST c12–13 r11–12 (center island; it leaves r9–10 free below the catwalk). PIL(B) c2–3 r10–11 (pump).
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B5 F4 P7 A4 · `PBPFPBAPFBPAFPBAPBFA` · carriers F / P / B.
- **Rhythm.** A sniper storm: Powers in all three lanes, spaced every 2–3 entries.
- **Challenge / mastery.** Catwalk chokes and cross-water fire in both directions.
- **Time.** 160 / 105 s.

**27 Gantry Cross** — Industrial · rise · D 7.0 (TM +1.0)
- **Identity.** A steel gantry cross divides the map into four quadrants, with brick hatches in its arms as the only shortcuts.
- **Terrain.** `M` · S ≈ 9 %, B ≈ 10 %. CROSS thick S: vertical arm c12–13 r5–18, horizontal arm r11–12 c3–22 (edge lanes c0–2 stay open). HATCH thick B in the vertical arm at r7–8 and r15–16; in the horizontal arm at c6–7. Quadrant cover: PIL(B) c5–6 r6–7 and c8–9 r8–9; thick B c4–7 r15–16.
- **HQ.** The vertical arm shields the HQ from straight center fire; LINTEL thin r21 c10–15.
- **Roster.** B4 F5 P6 A5 · `BFPAFPABPBFBAFPAPPAF` · carriers A / F / P.
- **Rhythm.** Quadrant rotation: Armor through the center (it must turn at the arm), Fast from the east, Power from the west.
- **Challenge / mastery.** Quadrant control: know which quadrant each lane feeds. A star-3 player can cut the cross.
- **Time.** 180 / 115 s.

**28 Smelter Gate** — Industrial · rise · D 7.5 (TM +1.0)
- **Identity.** A full-width steel wall with a single brick gate and two water windows funnels the whole assault through one door.
- **Terrain.** `M` · S ≈ 6 %, B ≈ 9 %, W ≈ 1 %. Wall thick S r13–14 c0–25 with a PLUG thick B c11–14 (the only gate) and a WINDOW W c4–5. Smelter thick B c8–17 r6–8. POST c12–13 r17–18 (splitter below the gate). PIL(B) c5–6 r17–18.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B3 F6 P6 A5 · `ABFAPFAPFBPFAPFAPFBP` · carriers A / P / F.
- **Rhythm.** Jam, then flood: Armor early (1, 4, 7) clogs the gate, then a steady Fast and Power flow.
- **Challenge / mastery.** Sustained choke defense through the windows; deciding *not* to breach more steel, since every new hole is a new route.
- **Time.** 180 / 115 s.

**29 Yard Lights** — Industrial · recovery · D 6.0 (TM 0)
- **Identity.** A floodlit freight yard of low crates and wide lanes, with a steel-capped HQ that buys time to breathe.
- **Terrain.** `M` · B ≈ 9 %, S ≈ 2 %. PIL(B) crates at c2–3 r5–6, c7–8 r4–5, c4–5 r10–11, c9–10 r9–10, c2–3 r15–16 and c7–8 r14–15. POST c5–6 r19–20 (lamp).
- **HQ.** Steel cap: thin S r20 c10–15 over LINTEL thin B r21 c10–15 (the enclosure can only be hit from the sides).
- **Roster.** B5 F5 P6 A4 · `BPFBPAFBPFAPBFPABAFP` · carriers B / A / A.
- **Rhythm.** Even mix; two Armor carriers (11, 18) for reliable drops before the finale.
- **Challenge / mastery.** Flank defense of a capped HQ; stocking up.
- **Time.** 150 / 95 s.

**30 Iron Works** — Industrial · **finale** · D 8.0 (TM +1.0)
- **Identity.** A steel-shelled foundry fortress: an outer steel shell with brick doors, water-cooled inner works, and the players starting *outside* it.
- **Terrain.** `M` · S ≈ 10 %, W ≈ 4 %, B ≈ 8 %. Shell thin S: r5 c3–22, r18 c3–22, c3 r6–17 (and c22). Door PLUGs thin B: top c7–8, side r11–12, bottom c6–7. Inside: quench POND W c6–8 r9–12; press S c11–14 r7–8 over thick B c11–14 r9–13. Outer corridors: r2–4, c0–2, r19–22.
- **HQ.** LINTEL thick c10–15 r20–21; POST c4–5 r20–21.
- **Roster.** B2 F6 P6 A6 · `FBAPFAFPAPPAFFAPPAFB` · carriers P / P / A.
- **Rhythm.** Relentless: every west-lane entry (3, 6, 9, 12, 15, 18) is Armor; center alternates Fast and Power.
- **Challenge / mastery.** All Industrial skills at once: doors, windows, steel cutting, and knowing when to fight inside the shell and when outside.
- **Time.** 190 / 125 s.

#### Chapter 4 — Winter (31–40)

Chapter goal: momentum and visibility. Ice affects enemies too (they slide when they turn). Water here is open, unfrozen water and must never look like ice (§C.1).

**31 First Frost** — Winter · opener · D 6.0 (TM +0.5)
- **Identity.** Small, clearly bounded ice patches sit at four crossroads, so the slide can be learned in isolation.
- **Terrain.** `M` · I ≈ 8 %, B ≈ 8 %, F ≈ 1 %. PATCH I c11–14 r6–9, c3–6 r12–15 and c11–14 r17–18. Thick B c4–7 r5–6 and c9–10 r11–14. BAR thin B r17 c2–7. GROVE F c0–1 r8–9 (pines).
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B6 F5 P5 A4 · `BFBBPFABPFBAPFBAPFPA` · carriers B / B / F.
- **Rhythm.** A mixed steady flow; Armor every 4–5 entries.
- **Challenge / mastery.** A stop or turn on ice carries you ¾ tile further. Plan stops before the patch, and use enemy drift on turns.
- **Time.** 160 / 105 s.

**32 Skating Line** — Winter · rise · D 6.5 (TM +1.0)
- **Identity.** A frozen rink spans the full width at mid-field, and seven Fast tanks skate across it in pairs.
- **Terrain.** `M` · I ≈ 15 %, B ≈ 9 %. RINK I r10–13 c0–25 with PIL(B) c5–6 r11–12 on the ice. Boards: BAR thin B r9 c2–9 and r14 c4–9 (center c10–15 open). PIL(B) c4–5 r5–6. SCREEN thin B r18 c2–7.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B5 F7 P4 A4 · `FFBAFFPBAFFPBAFPBBPA` · carriers A / F / B.
- **Rhythm.** Fast pairs (1–2, 5–6, 10–11), each followed within three entries by an Armor (4, 9, 14).
- **Challenge / mastery.** Fighting on ice: commit to a direction, and use the rink pillars as stops.
- **Time.** 170 / 110 s.

**33 Pine Hollow** — Winter · rise · D 7.0 (TM +1.0)
- **Identity.** Dense snow pines cover both flanks, cut by winding ice paths; the central hollow is the only open ground.
- **Terrain.** `M` · F ≈ 22 %, I ≈ 11 %, B ≈ 4 %. GROVE F c2–9 r3–16, cut by an ICE PATH: I c4–5 r3–9, then r8–9 c4–9 (to the hollow's edge), then c6–7 r10–16. Hollow c10–15 r3–16 with fallen-log SCREENs thin B r7 c10–11 and r12 c11–14. PIL(B) c4–5 r19–20.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B4 F6 P5 A5 · `FPFBAFPFABPFABPFABPA` · carriers B / P / B.
- **Rhythm.** Ambushers: Fast and Power alternate, with an Armor every fourth entry (5, 9, 13, 17, 20), so something unseen is always moving.
- **Challenge / mastery.** Reading edge hints in deep forest; holding the hollow's exits.
- **Time.** 180 / 115 s.

**34 Frozen Locks** — Winter · rise · D 7.5 (TM +1.0)
- **Identity.** Two unfrozen lock channels cross the field; ice bridges span them, and Power tanks fire across the open water.
- **Terrain.** `M` · W ≈ 13 %, I ≈ 4 %, B ≈ 6 %, S ≈ 1 %. CHANNEL W r7–8 c0–25 with an ICE BRIDGE c4–5; CHANNEL W r15–16 c0–25 with an ICE BRIDGE c11–14 (center) and an ice pad I c11–14 r17–18 below it. Lock gates POST c8–9 r9–10. SCREEN thin B r12 c2–7. BAFFLE thick B c4–7 r19–20.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B4 F4 P7 A5 · `PBPPAFPBAPFABPFAPBFA` · carriers P / F / B.
- **Rhythm.** A Power barrage first (1, 3, 4, 7), then an Armor every 3–4 entries (5, 9, 12, 16, 20).
- **Challenge / mastery.** Ice bridges are chokes where tanks slide; the center bridge slides attackers toward the HQ.
- **Time.** 180 / 115 s.

**35 Thaw Channel** — Winter · recovery · D 6.0 (TM +0.5)
- **Identity.** One meltwater channel runs straight down the middle, splitting two calm snowfields joined by a single ice bridge.
- **Terrain.** `M` · W ≈ 3 %, I ≈ 1 %, B ≈ 6 %, F ≈ 1 %. CHANNEL W c12–13 r5–17 with an ICE BRIDGE at r10–11. PIL(B) c4–5 r5–6, c8–9 r9–10, c3–4 r13–14 and c7–8 r16–17. GROVE F c6–7 r12–13.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B5 F6 P5 A4 · `BFBAFPBFPABFPFAPBAFP` · carriers A / B / A.
- **Rhythm.** Even; center entries must choose a side at r3–4, so pressure splits.
- **Challenge / mastery.** Cross-channel shooting; a rest with two Armor carriers.
- **Time.** 160 / 105 s.

**36 Snowblind** — Winter · rise · D 7.5 (TM +1.0)
- **Identity.** Alternating stripes of snow pines and glare ice cover the north half; seven Power tanks fire unseen from the canopy.
- **Terrain.** `M` · F ≈ 20 %, I ≈ 20 %, B ≈ 6 %. STRIPES c2–23: F r3–4, I r5–6, F r7–8, I r9–10, F r11–12, I r13–14. Edge lanes c0–1 plain. SCREEN thin B r16 c3–9.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B3 F5 P7 A5 · `BPPAPFFBPAPBFAAAPPFF` · carriers A / P / P.
- **Rhythm.** Unseen snipers on the flank lanes; an "Armor triad" at 14–16 (one per lane in consecutive slots); a Fast finish.
- **Challenge / mastery.** Bullets are hidden under the canopy too (forest is drawn above bullets). React to shots leaving the stripes.
- **Time.** 180 / 115 s.

**37 Glacier Steps** — Winter · rise · D 8.0 (TM +1.0)
- **Identity.** A staircase of ice terraces with steel risers descends from the north-west corner toward the HQ, and the west lane's Armor rides it straight down.
- **Terrain.** `A` · I ≈ 6 %, B ≈ 9 %, S ≈ 2 %, F ≈ 2 %. Terraces I c1–4 r4–5, c3–6 r7–8, c5–8 r10–11, c7–10 r13–14 and c8–11 r16–17. RISER thin S c1–2 r6, c3–4 r9, c5–6 r12 and c7–8 r15. Moraine RUBBLE (thin B chunks, about 25 % local density) in c14–23 r4–16. GROVE F c20–23 r16–19.
- **HQ.** POST c5–6 r20–21 (west); SHOULDER thick B c19–22 r20–21 (east); LINTEL thin r21 c10–15.
- **Roster.** B3 F4 P7 A6 · `PBAPFAPBAPFAPFAPBAPF` · carriers P / F / A.
- **Rhythm.** Lane-locked: every west entry is Armor (on the glacier), every center entry is Power, the east lane (moraine) gets Fast and Basic.
- **Challenge / mastery.** Anticipating slides down the steps; an asymmetric defense with the west as the heavy side.
- **Time.** 190 / 125 s.

**38 Whiteout Ridge** — Winter · rise · D 8.0 (TM +1.0)
- **Identity.** A steel ridge with brick saddles crosses the field; below it, a broad ice apron funnels sliding Fast tanks toward the HQ.
- **Terrain.** `M` · I ≈ 16 %, F ≈ 7 %, S ≈ 4 %, B ≈ 9 %. RIDGE thick S r9–10 c0–25 with SADDLES thick B c3–6 and c11–14. GROVE F c4–9 r4–7 (staging pines). Ice apron I r12–17 c4–21. SCREEN thin B r19 c4–8.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B2 F7 P5 A6 · `FFBFAFPAFPAFPAFPABPA` · carriers F / A / B.
- **Rhythm.** A Fast slide rush up front (1, 2, 4, 6) behind an Armor wall that breaches the saddles.
- **Challenge / mastery.** Hold the apron's lower edge; Fasts that turn on the apron drift, so lead your shots.
- **Time.** 190 / 125 s.

**39 Frozen Lake** — Winter · recovery · D 7.0 (TM +0.5)
- **Identity.** A big round frozen lake fills the middle, ringed by pines: open, readable, and rewarding deliberate sliding.
- **Terrain.** `M` · I ≈ 19 %, F ≈ 9 %, B ≈ 4 %. LAKE I c6–19 r6–15 with three half-tiles notched at each corner. GROVE F c3–4 r6–15 and c8–17 r3–4. PIL(B) c1–2 r18–19.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B4 F5 P6 A5 · `BPFABPFAPBAFPFABPAFP` · carriers A / A / A.
- **Rhythm.** Even; all three carriers are Armor (three reliable drops before the finale).
- **Challenge / mastery.** Intentional sliding as movement; long open shots across the ice.
- **Time.** 170 / 110 s.

**40 Polar Bastion** — Winter · **finale** · D 8.5 (TM +1.0)
- **Identity.** The HQ waits behind an outer moat crossed by three ice bridges, an ice glacis, and a brick bastion with a steel north face and steel salients.
- **Terrain.** `M` · I ≈ 12 %, F ≈ 7 %, W ≈ 6 %, B ≈ 5 %, S ≈ 2 %. MOAT W r8–9 c0–25 with ICE BRIDGES c2–3 and c12–13. GLACIS I r12–16 c6–19. Bastion wall thick B r17–18 c4–21 with gates c6–7; north face S c11–14 r17–18; SALIENT POST c4–5 r15–16. GROVE F c4–9 r3–6.
- **HQ.** Bastion + LINTEL thin r21 c10–15.
- **Roster.** B1 F6 P7 A6 · `FPFAPFAPFBPAFPAFPAPA` · carriers A / P / A.
- **Rhythm.** Two assault waves: a Fast-led first wave (1–10, ending with the stage's only Basic), then a Power-and-Armor second wave (11–20).
- **Challenge / mastery.** All Winter skills: ice bridges, glacis slides, gate defense.
- **Time.** 190 / 125 s.

#### Chapter 5 — Stronghold (41–50)

Chapter goal: sieges. Thick fortifications, attrition, crossfire and spawn citadels, plus a combination exam at 48 and the finale at 50. Ice appears only in 48 and 50 (glazed ground, §C.1).

**41 Outer Works** — Stronghold · opener · D 7.0 (TM +0.5)
- **Identity.** Three brick ramparts, each two tiles thick, with offset breaches: a siege that must dig a zigzag.
- **Terrain.** `M` · B ≈ 34 %. RAMPART B r4–7 c4–21 (edges c0–3 open); RAMPART B r10–13 c0–25 with a breach c10–15; RAMPART B r16–19 c3–22 with breaches c6–7.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B4 F6 P4 A6 · `BFABFAPFABAFPAFPBAFP` · carriers B / A / A.
- **Rhythm.** Armor steadily from the flanks (3, 6, 9, 11, 14, 18), Fasts slipping through the breaches.
- **Challenge / mastery.** Siege digging in both directions; a rampart takes four shots per lane.
- **Time.** 180 / 120 s.

**42 Burnt Causeway** — Stronghold · rise · D 7.5 (TM +0.5)
- **Identity.** A raised causeway runs from the center spawn toward the HQ between two long moats, with scorched thickets on the outer banks and a chicane of barricades on the causeway.
- **Terrain.** `M*` (barricades excepted) · F ≈ 9 %, W ≈ 7 %, B ≈ 8 %. MOAT W c8–9 r4–17 with a BRIDGE gap at r10–11. Causeway c10–15 r3–17 with barricade SCREENs thin B r7 c10–11, r10 c14–15 and r13 c10–11 (not mirrored). GROVE F c3–6 r6–9 and c3–6 r12–15. Gatehouse thick B c10–15 r17–18 (closed: causeway traffic turns into the player columns). PIL(B) c2–3 r19–20.
- **HQ.** Gatehouse + LINTEL thin r21 c10–15.
- **Roster.** B3 F5 P6 A6 · `AFFPBPAPBAFFPFPAPBAA` · carriers P / F / B.
- **Rhythm.** Armor marches down the causeway (center entries 1, 7, 10, 16, 19); flank lanes bring Fast and Power through the thickets.
- **Challenge / mastery.** Causeway fighting; clearing the thickets before they hide attackers.
- **Time.** 180 / 120 s.

**43 Ember Ward** — Stronghold · rise · D 8.0 (TM +1.0)
- **Identity.** Six steel-cored bastions are arranged like a broken star fort, each throwing crossfire over the open ward between them.
- **Terrain.** `M` · B ≈ 11 %, S ≈ 4 %, F ≈ 2 %. BST at c2–5 r4–7, c7–10 r10–13 and c2–5 r15–18 (cores in the corner nearest the map centre). Center lane c11–14 open, with a thicket F c11–14 r14–16 over it.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B2 F5 P7 A6 · `PFPAPFAPBAPFAPFABFPA` · carriers A / P / F.
- **Rhythm.** Power (1, 3, 5, 8, 11, 14, 19) and Armor (4, 7, 10, 13, 16, 20) alternate through the order, with a Fast every third or fourth entry.
- **Challenge / mastery.** Crossfire geometry: fight from bastion shadows; star 3 strips the cores.
- **Time.** 190 / 125 s.

**44 Rubble Mile** — Stronghold · rise · D 8.5 (TM +1.0)
- **Identity.** A wall-to-wall field of broken masonry at high density, where an Armor column grinds forward from the east spawn.
- **Terrain.** `M*` (chunks may deviate from the mirror by one half-tile) · B ≈ 30 % overall, 40–45 % within r3–19. RUBBLE rule: thin chunks 1 × 2–6 or 2–4 × 1; no straight 2-wide open run longer than 6 half-tiles inside r3–19 except in the craters; CRATER c4–7 r8–11 and c11–14 r14–17. L2–L4 and L9 apply strictly.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B2 F4 P7 A7 · `BAPPAFPAPFAPBAFPAFPA` · carriers P / A / F.
- **Rhythm.** An Armor march: every east entry (2, 5, 8, 11, 14, 17, 20) is Armor.
- **Challenge / mastery.** Attrition and time management; two-bullet upgrades clear rubble fast, so protect them.
- **Time.** 205 / 135 s.

**45 Ash Garden** — Stronghold · recovery · D 7.0 (TM +0.5)
- **Identity.** A burned formal garden of symmetrical thicket beds, low brick hedges and a dry fountain court: open, readable, generous.
- **Terrain.** `M` · B ≈ 7 %, F ≈ 5 %, W ≈ 1 %. RING thin B c8–17 r7–14 with 2-wide gaps at the middle of each side (c12–13 top and bottom, r10–11 left and right). Fountain POND W c11–14 r10–11. Beds GROVE F c3–6 r5–6 and c3–6 r16–17. Hedge BAR thin B r19 c3–8.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B4 F4 P6 A6 · `BPFABPAFPBAPFABPFAPA` · carriers A / A / A.
- **Rhythm.** Even; three Armor carriers.
- **Challenge / mastery.** A rest; restock lives and stars for 46–48.
- **Time.** 180 / 120 s.

**46 Siege Lines** — Stronghold · rise · D 8.5 (TM +1.0)
- **Identity.** Three parallel siege lines (steel face, brick parapet, water ditch) cross the field, with sally ports at the edges, then the center, then the sides.
- **Terrain.** `M` · S ≈ 10 %, B ≈ 13 %, W ≈ 10 %. SIEGE LINE r5 (S) / r6 (B) / r7 (W) with PORTS c2–3; SIEGE LINE r10 / r11 / r12 with a PORT c12–13; SIEGE LINE r15 / r16 / r17 with PORTS c6–7.
- **HQ.** LINTEL thick c10–15 r20–21.
- **Roster.** B2 F5 P6 A7 · `FPAFAPBAFPAFPABPAFPA` · carriers F / A / F.
- **Rhythm.** Armor in every 3-entry cell; Fast carriers (4, 18) test your aim at the ports.
- **Challenge / mastery.** Enemies cannot break the steel faces, so they must use the ports. Yours break from the south; decide which lines to open.
- **Time.** 205 / 135 s.

**47 Twin Citadels** — Stronghold · rise · D 9.0 (TM +1.0)
- **Identity.** Both flank spawns sit inside brick citadels their tanks must dig out of, while the center spawn opens straight onto the field, so pressure arrives in uneven pulses.
- **Terrain.** `M` · B ≈ 15 %, S ≈ 2 %. CITADEL: thick B c6–7 r0–6 and r7–8 c0–5, tower POST c6–7 r7–8; interior c0–5 r0–6 (6 × 7, holding the `E` block and its apron). Center: SCREEN thin B r6 c9–11 and r11 c8–10. Forecourt thick B c3–8 r17–18.
- **HQ.** POST c5–6 r21–22; LINTEL thin r21 c10–15.
- **Roster.** B0 F6 P7 A7 · `FAAFPPPAAFAPFPAPAPFF` · carriers F / A / P.
- **Rhythm.** Center entries are Fast and Power (immediate pressure); flank entries are mostly Armor (they dig out slowly and arrive late and heavy).
- **Challenge / mastery.** Timing: kill the center pulse before the citadels break open. A tank parked on a citadel spawn pauses all spawning (§B.5); the diagnostics watch this stage specifically (§F.3).
- **Time.** 205 / 135 s.

**48 Last Rampart** — Stronghold · rise · D 9.0 (TM +1.0)
- **Identity.** Every Stronghold device at once around the HQ: a moat with one ice causeway and two edge bridges, a thick rampart, and a steel-capped inner keep.
- **Terrain.** `M` · B ≈ 16 %, W ≈ 5 %, F ≈ 5 %, S ≈ 2 %, I ≈ 1 %. MOAT W r12–13 c0–25 with an ICE BRIDGE c11–14 and a BRIDGE c2–3. RAMPART B r16–19 c4–21 with breaches c6–7 (r14–15 stays clear between moat and rampart). North: GROVE F c3–6 r4–7; RUBBLE chunks (about 20 cells per half) in r3–10; POST c6–7 r9–10.
- **HQ.** Inner keep: thin S r20 c10–15 over LINTEL thin B r21 c10–15.
- **Roster.** B0 F5 P7 A8 · `PAFAPAFPAPFAPAFPAPFA` · carriers A / F / P.
- **Rhythm.** Armor in almost every other slot; no Basic.
- **Challenge / mastery.** The final exam before the finale: center attackers slide off the ice causeway straight into the rampart.
- **Time.** 215 / 140 s.

**49 The Long Watch** — Stronghold · recovery · D 8.0 (TM +0.5)
- **Identity.** A quiet battlefield of low ruins and long sightlines around a central steel monument, with three Armor carriers to restock before the final keep.
- **Terrain.** `M` · B ≈ 7 %, F ≈ 2 %, S ≈ 1 %. PIL(B) c3–4 r5–6, c8–9 r7–8, c5–6 r11–12 and c9–10 r15–16. BAR thin B r9 c2–5. GROVE F c6–7 r17–18 and c12–13 r6–7. Monument POST c12–13 r11–12.
- **HQ.** LINTEL thin r21 c10–15.
- **Roster.** B1 F6 P6 A7 · `BFPAFPAFPAAFPAFPAAFP` · carriers A / A / A.
- **Rhythm.** Even; all carriers Armor.
- **Challenge / mastery.** Composure: clean, deliberate play and resource banking.
- **Time.** 195 / 125 s.

**50 Eagle's Keep** — Stronghold · **finale** · D 10.0 (TM +1.5)
- **Identity.** The final fortress: a moat with two ice bridges, a crenellated steel-and-brick curtain, and a closed inner bailey with burning thickets, attacked by nine Armor tanks.
- **Terrain.** `M` · B ≈ 11 %, W ≈ 7 %, S ≈ 5 %, F ≈ 2 %, I ≈ 1 %. MOAT W r9–10 c0–25 with ICE BRIDGES c4–5 (no center crossing). POST c6–7 and c12–13 r5–6. CRENEL r13–14 c2–23: S at c2–3, c6–7, c10–11; B at c4–5, c8–9, c12–13 (edge lanes c0–1 open). BAILEY thick B: top r17–18 c6–19 (no gate); sides c6–7 r19–25 with gates at r20–21. Thicket F c10–15 r19–20 inside the bailey.
- **HQ.** Bailey + LINTEL thin r21 c10–15. Players leave through the side gates.
- **Roster.** B0 F5 P6 A9 · `FPAAFPAPFAAPFAPAFAPA` · carriers A / A / A.
- **Rhythm.** Three waves (1–7, 8–14, 15–20). The first two open with Fast and Power and hold an Armor pair (3–4, 10–11); the third closes Armor-heavy (16, 18, 20).
- **Challenge / mastery.** Everything, under the heaviest roster: hold the curtain's brick blocks, keep the side gates, and spend star 3 wisely.
- **Time.** 245 / 160 s.

---

## F. Balance indicators and diagnostics

The stage recipes in §E describe the authoring baseline. The G7-F candidate records the bounded terrain and spawn-order changes, their measured effects, and the remaining native observations. The candidate version of each stage is in `levels/`. [G7-F consolidated review](../evidence/G7/f/README.md)

### F.1 Indicators

Each indicator is computed by a tool from the event stream and read-only world state. **No simulation change is needed.** "Event" refers to the existing contracts (GAME_DESIGN §8, G4/G5/G6 plans).

| # | Indicator | Definition | Source |
|---|---|---|---|
| I1 | Stage duration | Tick of the outcome (`stage_clear` or `game_over`); victories and defeats reported separately | `w.outcome_tick`, the outcome event |
| I2 | Player losses | Lives lost per slot; eliminations | `player_life_lost`, `player_eliminated` |
| I3 | HQ losses | Defeats with reason `hq_destroyed`, and the attacker's archetype | `game_over.reason`, `hq_destroyed.by_archetype` |
| I4 | Enemy occupancy | Per tick, enemies on the field divided by the cap: mean, and % of ticks at the cap | `stage.on_field(w)`, `w.spawner.cap` |
| I5 | Enemy pressure | (a) ticks per minute with an enemy box within 6 half-tiles of the HQ box; (b) enclosure cells destroyed by enemy bullets (bullet owner taken from the `shot` events); (c) `bullet_hit_hq` count; (d) enemy shots per minute | `w.tanks`, `terrain_destroyed`, `shot`, `bullet_hit_hq` |
| I6 | Spawn blockage | Count of deferrals; deferred ticks per spawn = `tank_spawn` tick − (marker begin + 60); maximum and total as % of stage ticks | `enemy_spawn_marker`, `spawn_blocked`, `tank_spawn` |
| I7 | Power-up opportunities | Carriers placed, drops, pickups per slot, removals by reason, failures, ticks a drop stays uncollected | `w.prog.carriers_spawned`, `powerup_spawned` / `_taken` / `_removed` / `_failed` |
| I8 | Resource carry | Entry vs exit carry per slot (lives, score, level), extra lives granted or refused | `campaign.finish_stage(w).carry_out`, `extra_life` |
| I9 | Enemy lifetime | Ticks from `tank_spawn` to `tank_destroyed` per enemy; maximum; "idle" enemies (box stayed inside a 4 × 4 half-tile area for 1800 ticks) | events + `w.tanks` |
| I10 | Kill throughput | Player kills per minute | `tank_destroyed` with a player killer |
| I11 | Stun incidents (2P) | Stuns per minute | `player_stunned` |
| I12 | Static geometry | Path lengths E → HQ (brick passable / brick blocking), drop-candidate tile count, composition, L1–L10 results | level file only |

Gaps (tooling, not simulation): a guard-capable diagnostic bot, a per-stage diagnostics runner over all 50 stages, and bullet-to-shooter bookkeeping for I5(b). The existing `tools/g4_fuzz.lua` already chains a stage into the next with `carry_out` (`cell2`), and `src/app/stage_bot.lua` is the base bot.

### F.2 Static diagnostics (every stage, no RNG)

Run on every stage file in the authoring PR: the validator (L10) and lint rules L1–L9 (§E.1), plus a report of I12. Thresholds: for stages 03–50 L-rule failures are blocking; composition outside ±4 points of the sheet's mix line is blocking unless the sheet is amended in the same PR, with the reason stated. Stages 01 and 02 are frozen byte for byte: their lint findings are **reported, never fixed** (F1).

`tools/lib/campaign_design.lua` holds the per-stage design data the tools read (D, TM, symmetry, mix line, T1P/T2P) and a spec keeps it equal to §E.

### F.3 Deterministic multi-seed bot diagnostics (1P and 2P)

**Bots** (diagnostic instruments, identical for every stage, never tuned per stage):

| Bot | Description | Status |
|---|---|---|
| HUNT | `src/app/stage_bot.lua` with `collect = true` | exists |
| GUARD | Hunts like HUNT, but when an enemy is within 6 half-tiles of the HQ or in line with the enclosure, it returns to its own spawn post and fires along that line | new, diagnostics only |
| PAIR (2P) | P1 runs HUNT, P2 runs GUARD | new, composed |
| RANDOM | the existing `g4_fuzz` driver (random segments mixed with bot segments) | exists; invariants only |

**Entry profiles** (all legal carries, validated by `campaign.check_carry`): **E0** fresh (3 lives, level 0, score 0); **E1** veteran (3 lives, level 2); **E2** endurance (9 lives, level 3; liveness only, never a difficulty signal); **2P-solo** (P1 3 lives at level 1, P2 out with 0 lives).

**Seeds (extended tier).** Campaign seeds 1–16, mapped to world seeds through `campaign.stage_seed(seed, id)` exactly as the app does. The list is frozen in the tool before balancing starts.

**Budget.** `max(3 × T1P, 10 800)` ticks per run (T2P for 2P).

**Tiers** (the unified contract of G7_PLAN §6.3, F1). *Gate* (in `make check`): every listed stage × {1P, 2P} × **one fixed seed (campaign seed 1) × 2,400 ticks**, rules 3, E0, HUNT, **structural checks only**. *Extended* (sandbox evidence, outside `make check`, once per authoring batch): every stage × {1P, 2P} × {E0, E1, E2} × {HUNT, GUARD/PAIR} × seeds 1–16, plus 2P-solo × E1 × GUARD × 16 seeds, plus a full 1 → 50 chain under E2 (flow and carry plumbing, not balance). Its runtime is measured before the full cross-product is committed to, and every report states the executed matrix and coverage. RANDOM stays in `tools/g4_fuzz.lua` (invariants only).

**Blocking failures** (proven, structural; fix the *stage* or the engine, never the bot or the seeds):

| Flag | Condition |
|---|---|
| H1 Invariant | Any `world.violations`, terrain-invariant, bullet-rise or stun-hold failure, or a simulation error, in any run |
| H2 Static | Invalid content: validator, V-S, catalog or content rules; L1–L9 for stages 03–50 |
| H-DET Determinism | A rerun of the same inputs gives a different result |
| H-DEAD Deadlock | A static reachability failure, or a spawner-contract breach (roster left, below the cap, cooldown 0 and no pending marker after a tick) |

**Investigation flags** (heuristics: reported with their runs; **not** proof of a broken level):

| Flag | Condition |
|---|---|
| H3 Inaccessible enemy | Under E2, an enemy alive ≥ 5400 ticks (90 s) that was "idle" (I9) for its last 1800 ticks, in ≥ 2 seeds |
| H4 Invalid spawn | Under E2, a single deferral ≥ 600 ticks or total deferral ≥ 5 % of stage ticks, in ≥ 2 seeds. Stage 47 has a recorded allowance (1200 ticks, 10 %), shown to the owner |
| H5 Stalled progression | Under E2, 3600 ticks with no `tank_spawn`, `tank_destroyed` or `terrain_destroyed` and no outcome, or no outcome within the budget |
| H6 Drop failure | Any `powerup_failed` |

**Soft flags** (reported for human review; never fixed automatically):

| Flag | Condition |
|---|---|
| S1 Duration | Median E2 victory duration > 2 × T1P (1P) or > 2 × T2P (2P) |
| S2 Spike or dip | Bot difficulty index K = 1 − (mean enemies destroyed before the outcome) / 20, under E1 with GUARD (1P) and PAIR (2P). Fit K against D over all 50 stages and flag residuals beyond 2σ. Also flag consecutive stages where D(n) ≤ D(n − 1) but K(n) − K(n − 1) > 0.15 |
| S3 Anchor drift | A Chapter 1 stage with D ≤ 4.0 whose K exceeds stage 02's by > 0.10, or a stage with D ≤ 2.5 whose K exceeds stage 01's by > 0.10 |
| S4 HQ exposure | Under GUARD, > 90 % of defeats by HQ loss on a stage whose TM is ≤ 0 |
| S5 2P balance | K(PAIR) − K(1P GUARD) > 0.20, or 2P-solo K > 0.95 |
| S6 Drop starvation | Mean drops < 2.0 per E1 run that lasts past entry 18 |
| S7 Friendly fire | Stuns per minute in PAIR runs more than double the campaign median (narrow lanes; informational) |

Anchors: stages 01 and 02 are measured with the final tool and recorded next to the G4-bot baseline of §B.4, so the anchors are reproducible.

**Bots are diagnostics, not judges.**
1. Bot outcomes never approve a stage's balance. Human judgment (§F.4) decides balance; bots find broken stages and outliers.
2. Seeds, seed lists, budgets and thresholds are fixed before balancing and are never changed to make a stage pass. Changing them needs a separate commit that re-runs all 50 stages and states the reason.
3. Bot behaviour is generic. No stage-specific bot code, waypoints or parameters.
4. A flag is investigated, not obeyed. When the investigation finds a real stage problem it is fixed in the content (roster first, then terrain, per GAME_DESIGN's lever order); otherwise the flag is accepted with a recorded reason. A stage is never changed merely to satisfy weak bot behaviour. Spawn interval and AI tuning are never the fix.
5. Diagnostics are simulation results and therefore platform-independent sandbox evidence. They say nothing about native rendering, audio or feel.

### F.4 Human spot-check plan (representative, not all 50)

One consolidated native session of **about 40 minutes** (G7_PLAN §6.7, F5), combined with the G7 art and audio checks. The table is a menu of representative entries, not a mandatory list: the owner is not required to clear difficult finales repeatedly, and every row not observed is recorded NOT TESTED natively. Stages are entered directly with the existing dev arguments, with an entry state that mimics a plausible carry.

| Stage | Why | Entry (example) | Mode |
|---|---|---|---|
| 03 Mortar Rows | Recovery after the legacy spike | `--stage=3` | 1P |
| 10 Garrison Square | Chapter 1 finale; then the 10 → 11 transition | `--stage=10 --lives=3 --level=1` | 1P |
| 13 Orchard Ambush | Forest readability with Fast tanks | `--stage=13 --lives=3 --level=1` | 1P |
| 20 Riverside Stand | Chapter 2 finale; 20 → 21 | `--stage=20 --lives=4 --level=2` | 2P if a partner is available, else 1P |
| 28 Smelter Gate | Single-choke balance | `--stage=28 --lives=4 --level=2` | 1P |
| 30 Iron Works | Chapter 3 finale; 30 → 31 | `--stage=30 --lives=4 --level=2` | 1P |
| 32 Skating Line | Ice feel with Fast tanks | `--stage=32 --lives=4 --level=2` | 1P |
| 40 Polar Bastion | Chapter 4 finale; 40 → 41 | `--stage=40 --lives=5 --level=2` | 1P |
| 47 Twin Citadels | Pulse pressure and spawn citadels | `--stage=47 --lives=5 --level=3` | 2P if available |
| 50 Eagle's Keep | Campaign peak; then Campaign Complete | `--stage=50 --lives=5 --level=3` | 1P |

Per stage the owner records "too easy / right / too hard" plus a one-line note. Each finale's transition is observed by continuing into the first 30 seconds of the next stage. Corrections follow the lever order (roster, then terrain); the interval and AI tuning are not touched. Stages not in the list are covered by diagnostics and by the authoring PR reviews.

---

## G. Campaign flow

- **Order.** `config/campaign.lua`: `stages = { 1, 2, …, 50 }`, `target = 50`. Stage N is `levels/NN.lua` with `id = N`. Environment by stage: 01–10 `classic`, 11–20 `countryside`, 21–30 `industrial`, 31–40 `winter`, 41–50 `stronghold`.
- **Transitions 10 → 11, 20 → 21, 30 → 31, 40 → 41** use exactly the same mechanism as every other transition (G5_PLAN §6.3). After the tally, a new world is built from the next level file. The only differences are presentation (the environment's tiles, lighting, music) and must not leave stale resources from the previous environment (owned by G7_PLAN / G7_ENVIRONMENTS / G7_AUDIO).
- **Carried across every transition** (chapter boundaries included): per slot lives, score, upgrade level, lifetime kills and pickups. An out player stays out for the rest of the campaign.
- **Never carried:** spawn shields and Helmet, Clock, Shovel (the new world's enclosure is the level's fresh brick), the uncollected power-up, bullets, stun, ice and slide state, positions, the item stream, carrier and drop counters, `capped`.
- **Stage 50 → Campaign Complete.** `campaign.next_stage` returns nil after stage 50, so a stage-50 victory shows the campaign-complete overlay (G5 provisional presentation; the final screen is G8).
- **Defeat** at any stage ends the session (game over); R starts a new campaign at the entry stage (G5_PLAN §6.4). F2 retries a stage from its entry carry; F6 starts a fresh session at the next stage (wrapping 50 → 01); F8 records the current stage; `--stage=N` accepts 1–50 once the order lists them.
- **Seeds.** Each stage's world seed is `campaign.stage_seed(campaign_seed, id)`, independent of the path taken to reach it.
- **No chapter screens in G7.** Chapter title cards and polished transitions are G8.

---

## H. Owner decisions

| ID | Decision | Options | Recommended default | Why |
|---|---|---|---|---|
| C-1 | Stages 01 and 02 | (a) keep both byte-for-byte as the first two Classic stages; (b) keep 01, revise 02 into a gentler stage behind a content-version mechanism for the legacy replays; (c) revise both | **(a)** | Zero compatibility cost; both are owner-accepted; the 02 spike is absorbed by the 03 recovery and framed as the terrain primer |
| C-2 | Spawn interval and AI aggression | (a) unchanged formula and AI tuning; (b) a per-stage interval field (format, simulation and stage-identity change); (c) retune the constants (re-keys all goldens and tuning ids) | **(a)** | Saturation at stage 31 is where the roster lever takes over; (b) and (c) cost compatibility for no design gain |
| C-3 | Chapter structure | (a) opener dip, recoveries at the fifth and ninth stages, fortress finales (TM +1.0, +1.5 at 50), no special finale mechanics; (b) fewer recoveries (a steeper curve) | **(a)** | Readable rhythm; recovery stages carry generous Armor carriers that feed the carry economy |
| C-4 | Difficulty ceiling | (a) as designed: stage 50 B0 F5 P6 A9 (R 6400, hit load 47, D 10), late stages A 6–8; (b) softer: at most 7 Armor anywhere (D ≈ 9 at 50); (c) harder: 12 or more Armor at 50 | **(a)** | A clear peak without health inflation; checked at the 47 and 50 spot-checks |
| C-5 | 2P scaling | (a) the same rosters in 1P and 2P; a survivor after an elimination plays on under 2P rules (classic); (b) 2P-specific rosters (format field plus stage-identity change) | **(a)** | No format change; the 2P differences already in the rules (cap 6, ×0.75 interval, shared drops) are measured by S5 |
| C-6 | Spawn order in new stages | (a) an explicit `sequence` in all 48 new stages; (b) seeded shuffle in some stages for per-seed variety | **(a)** | Designed carriers and lane assignment, recognisable stages, stable diagnostics |
| C-7 | Naming tone | (a) short original English place or operation names as listed in §E.3; (b) numbers only; (c) another tone supplied by the owner | **(a)** | Names are presentation only (not in `stage_id`), so renaming later never touches replays |

---

## I. Risks and open questions

| # | Risk | Impact | Mitigation |
|---|---|---|---|
| R1 | Authoring cost: 48 hand-made 26 × 26 grids | Schedule; errors | Motif recipes with coordinates; author the west half and mirror it (a small helper tool is the plan's choice); lint L1–L10; batches of ten stages per PR, one chapter at a time |
| R2 | Validator iterations near fortified HQ courts (10, 18, 30, 40, 47, 48, 50) | Rework | Run `validate_levels` after every stage; the sheets leave 2-row passages beside every enclosure feature |
| R3 | Weak bots make the diagnostics noisy | Wrong balance conclusions | GUARD and PAIR bots; relative metrics (K against D); anchors 01 and 02; humans decide (§F.3) |
| R4 | Long late stages (hit load 38–47) feel tedious | Player fatigue | S1 duration flag; spot-checks at 44, 47 and 50; the C-4 fallback |
| R5 | Spawn blockage at 47 (citadels) pauses all spawning | Stalls | H4 with a recorded allowance; interiors 6 × 7; if exceeded, open the citadel's south wall with a plug |
| R6 | Readability: Winter stripes (36), deep forest (13, 33), water versus ice in Winter, glazed ground in Stronghold | Unfair deaths | §C.1 collision-honesty rules; one representative screenshot per environment in the art review; fallback: replace ice in 48 and 50 with ground (small content change) |
| R7 | Dense terrain cost (41 at 34 % brick, 44 rubble) on the draw-call and canvas budgets | Performance | Flag 41 and 44 as worst cases for the plan's structural performance checks |
| R8 | Stage numbers drive interval and seed | Reordering after authoring changes behaviour and replays | Freeze the order at the start of G7-C; move stages only by changing content, not ids |
| R9 | Accidental resemblance to reference-game maps | IP | Authors never consult reference maps; reviewer question per stage (§A.3) |
| R10 | Stage 02 keeps a seeded order | Its carriers and diagnostics vary per seed | Accepted (C-1); diagnostics use the 16-seed spread |

Open questions (for G7_PLAN rather than for the owner):
- Which new stages receive golden replays (suggested: one representative per chapter, 05, 13, 28, 32, 47, plus the finale 50).
- Whether the stage name is shown at stage start in G7 (presentation) or only from G8.
- Whether the lint rules L1–L9 live in `tools/validate_levels.lua` (a campaign-content profile) or in a separate test, so that arena files are unaffected.

---

## Appendix — Verification record

Checked with LuaJIT against the repository modules on `g7/plan` (`4c055af`):

- All 50 rosters sum to 20. All 48 new `sequence` strings have 20 characters, and their counts equal the rosters. Carriers (entries 4, 11, 18) and lane assignment are as listed in §E.3 and §E.4.
- D recomputed from RC + IC + TM for all 50 stages; every value matches §D.2 and §E.3.
- Chapter totals (§D.4): Basic 93 / 72 / 49 / 37 / 18, Fast 52 / 55 / 50 / 55 / 51, Power 38 / 44 / 60 / 58 / 62, Armor 17 / 29 / 41 / 50 / 69 (206 in total); roster value 240 500 for the campaign.
- Spawn intervals from `src/sim/stage.lua` `M.interval` with the current tuning (§B.3); tuning ids re-computed as `26a231f3`, `15bc6fa1`, `cb459ac5`.
- Stage 01/02 composition, `stage_id`s and seeded orders from `src/sim/level.lua` and `src/sim/stage.lua` `M.roster`; bot baseline from `src/app/stage_bot.lua` (§B.4).
- Not yet checkable: grid-level properties (validator, V-S, L-rules, composition). They are verified when G7-C authors the files.
