# Eagle Defense — Game Design v1.0

Status: **APPROVED v1.0** (owner, 2026-11-26), amended by G2-D1 … G2-D7 (owner-approved 2026-11-28: §4.1 ice, §4.3 terrain, §8 events, §10 invariants, §12 terrain arena) and by G4-D1 … G4-D9 with clarifications C1–C7 (owner-approved 2026-12-07: §4.2, §4.3, §4.4, §4.6, §8, §10; `docs/plans/G4_PLAN.md` §15). and by G5-D1 … G5-D7 with clarifications C1–C7 and F1–F5 (owner-approved 2026-12-10: §4.5, §4.6, §5, §6, §8, §9, §10; `docs/plans/G5_PLAN.md` §0.2 and §5). and by G6-D1 … G6-D10 with clarifications C1–C5 (owner-approved 2026-12-11: §4.2, §4.6, §6, §7, §8, §10; `docs/plans/G6_PLAN.md` §5 and §17). Changes to rules or invariants require owner approval.

## 1. Pillars

1. **Faithful classic play.** The rules, pacing and feel of the 1985 top-down tank arcade formula. When in doubt, prefer the classic behavior over a "better" idea.
2. **Readable at a glance.** Every tank, shot, wall and power-up can be identified instantly, even during effects.
3. **Modern craft, original identity.** High-quality original pixel art, audio and levels. Nothing is copied from the reference games: no code, ROM data, sprites, maps, audio, logos or eagle artwork.

Out of scope: see the master prompt, §10. Any new mechanic requires owner approval.

## 2. Reference variant

| Option | Description | Recommendation |
|---|---|---|
| **A. Battle City (Namco, NES, 1985)** | The canonical ruleset. It has 6 power-ups and 4 enemy archetypes, and enemies cannot pick up power-ups. | **Recommended baseline** |
| B. "Tank 1990" (unlicensed Famicom hack) | Battle City rules with extras: Gun (instant max firepower) and Ship (cross water). Enemies can collect power-ups. It has more stages. | Optional extras, each needs owner approval |

Proposal: baseline = **A**. Tank 1990 extras are **owner decisions Q1–Q2** (§9). Both are cheap to add later as data-driven power-ups.

## 3. Confidence legend for the behavior matrix

- **DOC**: documented in a public secondary source. Sources: StrategyWiki *Battle City/Gameplay*, Wikipedia *Battle City* and *Tank 1990*, a Kotaku article on Tank 1990.
- **CC**: community consensus or widely recalled, but no source was retrieved in this session.
- **UNV**: unverified. The value in the "Eagle Defense proposal" column is **our assumption**. It must be calibrated, not cited as reference fact.

Calibration method (G1/G5): we measure behavior by frame-stepping gameplay footage or play sessions, i.e. by observing behavior. We never read ROM data or disassemblies. Each calibrated value is recorded here with its method and date.

## 4. Reference behavior matrix

Units: **tiles** = playfield tiles (the playfield is 13×13 tiles). **cells** = quarter-tiles (destruction granularity, 52×52 per field). Durations are in seconds at the 60 Hz simulation rate.

### 4.1 Field and movement

| Behavior | Reference | Conf. | Eagle Defense proposal |
|---|---|---|---|
| Playfield | 13×13 tiles; tanks are 1×1 tile | CC | Same: 13×13 tiles, 24 px art per tile (see TECHNICAL_DESIGN) |
| Movement | 4 directions, continuous, no turret | DOC | Same |
| Acceleration | Classic tanks start and stop instantly. Ice is the exception. | CC | **Instant start/stop.** The master prompt says "classic acceleration". We read that as "none". Question Q3. |
| Turning | On a perpendicular turn, the tank snaps to the nearest half-tile | CC | Snap to the half-tile grid. The snap distance is ≤ ¼ tile, so it is unnoticeable. An exact tie snaps up/left (**UNV**). A snap that would collide is not performed: the tank turns in place and retries the snap on later ticks (G1, TECHNICAL_DESIGN §6). |
| Reversing | Reversing is instant, with no snap | CC | Same |
| Simultaneous directions | Unknown | UNV | **Last-pressed direction wins**, so a released key restores the remaining held key. This is deterministic and testable. |
| Speeds | Player ≈ basic enemy; fast enemy ≈ 2× basic | Player: TUNED (owner, 2026-11-27); enemies: UNV | Data-driven values, stored as integer u/tick in `config/tuning.lua` (1 tile = 256 u). Player **7 u/tick = 1.64 tiles/s**, signed off by the owner after G1 playtesting (the placeholder was 6 u/tick = 1.41 tiles/s); this is subjective feel tuning, not a reference measurement. Enemy placeholders (tiles/s): basic 0.70, fast 1.40, power 1.05, armor 0.70, tuned in G4. |
| Ice | The tank slides a short distance after input stops or turns | CC (rule UNV; distance TUNED (owner, 2026-11-28)) | G2-D4: on ice (any ice cell under the tank), after an input move that went forward, an input that stops, turns or reverses starts a slide in the last move direction. The slide moves at the tank's speed for `ice_slide_distance` = **192 u (¾ tile, 28 ticks ≈ 0.47 s at speed 7), TUNED (owner, 2026-11-28)**, signed off after native play (owner tuning, not a reference measurement). The facing follows the input during the slide. It ends at the distance, at contact, off ice, or on an input equal to the slide direction, and never retriggers itself. A snap-only move does not arm it. The slide rule stays **UNV** as a reference fact (an assumption); the distance is owner tuning. Exact rule: TECHNICAL_DESIGN §6. |
| Tank vs tank | Tanks block each other. Overlap is resolved by refusing the move. | CC | Same, as clamp-to-contact: a move stops exactly at the blocking tank, wall or bound (G1-D1). Tanks spawning inside other tanks may move out (§4.5). |

### 4.2 Shooting

| Behavior | Reference | Conf. | Eagle Defense proposal |
|---|---|---|---|
| Shot limit | 1 active player bullet at star 0–1, and 2 at star 2+ | DOC (star 2) | Same |
| Firing | Fires as soon as a slot is free; there is no cooldown beyond that | CC | Same. A held fire button does **not** auto-repeat; this is an assumption, see Q4. |
| Bullet speed | Normal and fast (star 1+ and the Power enemy) | DOC (qualitative); values TUNED (owner, 2026-11-27) | Normal **17 u/tick = 3.98 tiles/s**, fast **34 u/tick = 7.97 tiles/s**, signed off by the owner after G1 playtesting (subjective feel tuning, not a reference measurement). The G1 turret's bullet speed (17) stays UNV. Bullet size 32 × 32 u (⅛ tile) is **UNV**; it is tunable within 8–64 u, so that a bullet always fits inside its brick strip (G2 review P2-2). |
| Bullet vs bullet | Opposing bullets cancel each other | CC | Player and enemy bullets cancel. Bullets from the same faction pass through each other (UNV). |
| Point-blank shot | Unknown | UNV | A bullet whose spawn box (on the tank's front edge) already overlaps something resolves at once: opposing bullet → cancel, tank → hit, wall or bound → `bullet_hit_solid` without travel (G1). |
| Friendly bullet (G1) | A hit stuns the partner (see §4.6) | CC | A player bullet that reaches the other player is consumed and reported as a friendly `tank_hit`. **Under `rules = 3` (campaign stages, G6) it also stuns the partner** (§4.6); arenas, `rules = 1` and `rules = 2` keep the G1 behaviour, no other effect, forever. If a hostile bullet hits the same player in the same sub-step, the hostile hit is the one that counts. |
| Enemy bullet vs enemy (G4) | Unknown | UNV | Consumed as a friendly `tank_hit`, with no damage; it does not pass through (G4-D6, C3). |
| Bullet vs water and forest | Passes over them | CC | Same |
| Bullet vs edge of the field | Bullet is destroyed | CC | Same, with a "spark" event |

### 4.3 Terrain

| Terrain | Tanks | Bullets | Conf. | Proposal |
|---|---|---|---|---|
| Brick | Block | A hit removes a half-tile-wide, ¼-tile-deep strip in the direction of travel | CC (granularity UNV) | Same, using cell resolution. A tile is a 4×4 cell grid. G2-D2: a shot removes `brick_strip_cells` × `brick_strip_depth` cells: **4 cells (1 tile) wide × 2 cells (½ tile) deep, TUNED (owner, 2026-11-28)** after native playtesting (the G2-D2 proposal was 2 × 1, a reading of the classic ½ × ¼ tile; 2 and 1 remain F5 values), centered on the cell boundary nearest the bullet's center (ties up/left, **UNV**), starting at the brick line nearest the shooter. Depth removal stops at steel (unless the bullet has power) or block. Muzzle impacts (a tank touching the wall) destroy brick too. Simultaneous impacts are resolved together, so no bullet passes through a hole another bullet makes in the same step. |
| Steel | Block | Steel absorbs the bullet. A star 3 shot removes a ½-tile steel block. | DOC (star 3) | Same. Steel granularity is 2×2 cells. G2-D3: below `steel_break_level` = 3 (DOC) steel absorbs the bullet unchanged; a level-3 bullet removes every aligned 2 × 2 steel block touched by its **steel strip** in the impact line, typically 1 tile × ½ tile (a consequence of the centered strip, **UNV**). The steel strip is a fixed 2 cells (½ tile), independent of `brick_strip_cells`, so the wider brick strip never widens steel destruction. Brick behavior does not depend on the level. |
| Water | Block | Pass over | CC | Same. A snap that would overlap water is blocked and turns the tank in place. |
| Forest | Pass; hides tanks | Pass | CC | Same. Forest is drawn above tanks **and bullets** and has no simulation effect (G2-D5). Not destructible: Q5 (some variants clear it at star 3). The G2 placeholder is fully opaque; the edge hint is G3 art. |
| Ice | Pass, slippery | Pass | CC | Same (slide rule in §4.1) |
| Headquarters | Blocks | Any hit destroys it, which means game over | CC | Same (G4-D6, C2): a 1-tile entity that blocks tanks, snaps, spawns and bullets, also after destruction. A bullet of either faction that reaches it destroys it. Terrain takes precedence in the same resolution step, so a brick the bullet overlaps protects the HQ. |
| Test block `X` | Block | Consumed | — | G1 indestructible test block, kept as terrain code 1 (G2-D1). Never destroyed, not even by power bullets. Allowed in test arenas only, never in campaign levels. |

### 4.4 Enemies

| Behavior | Reference | Conf. | Proposal |
|---|---|---|---|
| Archetypes | Basic, Fast (movement), Power (fast bullets), Armor (4 hits) | DOC (types), CC (4 hits) | Same, data-driven |
| Enemies per stage | 20 | CC | 20, with the per-level roster defined in the level file |
| Max on field | 4 in 1P. The 2P value is uncertain (6 is often cited). | UNV | 4 in 1P and 6 in 2P, as a data value. Q6. |
| Spawn points | 3 along the top edge, in rotation | CC (order UNV) | 3 points, cycled center → right → left. The order is an assumption. |
| Spawn timing | The interval shortens with stage and player count | UNV | `interval = max(min, base − step·(stage − 1))`, ×75 % in 2P; 180/4/60 ticks (G4 initial values). At most one marker is pending; a cooldown never accumulates, so there is no catch-up burst (C4). |
| Spawn animation | A flashing spawn marker appears for ≈1 s before the tank | CC | Same idea with original art. The marker (60 ticks) blocks nothing. A spawn is deferred tick by tick while the point is occupied; the roster entry and the rotation are kept (C4). |
| Speeds and hits (G4) | Basic, Fast (faster), Power (fast bullets), Armor (4 hits) | DOC/CC types, values UNV | 3 / 6 / 4 / 3 u/tick; 1 / 1 / 1 / 4 hits; one active bullet each. Power shots are fast but never break steel (C3). An effective hostile hit removes 1 hit point; a tank is hit at most once per bullet sub-step. |
| Armor feedback | The tank changes color per remaining hit | CC | Same, with an original palette ramp (Bastion stages s4 fresh … s1) |
| Power-up carriers | The 4th, 11th and 18th spawned tanks flash. Hitting one drops a power-up. | DOC | Same |
| AI | Simple: random direction changes, a bias toward the HQ, random firing | CC (details UNV) | Seeded random walk (G4-D2, C1). On a timer or when blocked, the tank picks a direction weighted toward its target: the HQ, or with a set chance the nearest present player. A blocked direction is excluded from the re-pick. A fire roll every decision period with a per-archetype chance. No pathfinding. Exact draw order: TECHNICAL_DESIGN §5. |

### 4.5 Power-ups

| Power-up | Reference effect | Conf. | Proposal (durations are placeholders, UNV) |
|---|---|---|---|
| Star | Upgrades the tank: 1 = fast shot, 2 = 2 bullets, 3 = breaks steel | DOC | Same. Level resets to 0 on death. |
| Grenade | Destroys all enemies on the field | DOC | Same. **No score** for grenade kills (CC/UNV, Q7). |
| Helmet | Temporary invulnerability | DOC | 10 s |
| Clock | Freezes all enemies | DOC | 10 s. Frozen enemies neither move nor fire. Spawns continue. |
| Shovel | Turns the HQ walls to steel temporarily | DOC | 20 s, with a flashing warning for the last 3 s. When it ends, the walls are restored as **fresh brick**, including bricks destroyed before the shovel. |
| Tank | +1 life | CC | Same |
| Gun *(T1990)* | Instant max firepower | DOC (variant) | **Q1**: off by default |
| Ship *(T1990)* | Lets the tank cross water | DOC (variant) | **Q1**: off by default |
| Placement | One power-up at a time. A new carrier spawning removes the uncollected one. | DOC | Same. The position is chosen at random from tiles reachable by players (seeded RNG). |
| Enemy pickup | No (BC). Yes (T1990). | DOC | No (Q2) |
| Pickup score | 500 | DOC | 500 |

**G5 contract (owner-approved 2026-12-10; details and exact tick boundaries in `docs/plans/G5_PLAN.md` §5.4–§5.8).** Rules profile `rules = 2`; a world without `rules` runs the frozen G4 rules (`rules = 1`).
- **Carriers.** The enemies at roster positions 4, 11 and 18 (DOC). The first effective player hit on a carrier drops a power-up at the tank's position; a carrier destroyed by a Grenade drops nothing (UNV); at most one drop per carrier.
- **One power-up at a time.** A drop replaces an uncollected one; a carrier being placed removes it; there is no timeout. The kind is uniform over the six kinds, the position is drawn from the tiles that are free of tank-blocking terrain now, do not touch the HQ or its enclosure, and are reachable from the players' spawns (brick passable, steel and water not). Both draws come from a separate seeded **item stream**, never the AI stream. Enemies cannot collect.
- **Pickup.** Collected in the first phase of the tick, from the tank positions the previous tick left (one tick of latency, by design). If both players overlap it, the lower slot collects (UNV). Each collection scores 500, including a no-op one.
- **Effects.** Star: level + 1, capped at 3. Grenade: every enemy on the field is destroyed at once and takes no further part in the tick; 0 points. Helmet: shield 600 ticks (UNV), refreshed and never stacked with the spawn shield. Clock: 600 ticks (UNV), a global counter; frozen enemies neither decide, move nor fire, but remain targets; spawning continues. Shovel: the eight HQ-enclosure blocks (32 cells) become steel for 1200 ticks (UNV) with a warning for the last 180; whole half-tile blocks only, and a block under a tank waits; at the end every block is restored as fresh brick; a repeated pickup refreshes the timer and repairs shot-open steel. Tank: +1 life, capped at `max_lives` (9, UNV).
- **Not in scope:** Gun and Ship (Q1), enemy pickups (Q2).

### 4.6 Players, lives and scoring

| Behavior | Reference | Conf. | Proposal |
|---|---|---|---|
| Starting lives | 3 | CC | 3 (the life in play counts as one) |
| Spawn shield | Short invulnerability on spawn | CC (duration UNV) | 3 s (180 ticks) at stage start and at every respawn. A hostile bullet that reaches a shielded player is consumed with no effect; shields do not protect the HQ and do not change tank collision. |
| Respawn | Respawn at the player spawn point immediately after the explosion, if lives remain | CC | Same, at a fixed P1 or P2 point beside the HQ, after `player_respawn_delay` (60 ticks, UNV), deferred while the spawn is occupied. G4: unlimited respawns. **G5 (`rules = 2`): finite.** Three lives (the one in play counts) allow two respawns; a respawned tank starts at upgrade level 0. |
| Extra life | Awarded at a score threshold | UNV (20 000 often cited) | Every 20 000 points per player (Q8); the threshold always advances, a life is granted only to a player who is not out and is below the cap. Score cap 999 999 (UNV). |
| Kill score | 100 / 200 / 300 / 400 for Basic / Fast / Power / Armor | CC | Same |
| Stage tally | Per-type kill counts × points | CC | Same structure, original presentation. Grenade kills are listed separately at 0 points. |
| Friendly fire (2P) | A hit stuns your partner briefly. It does not kill. | CC (duration TUNED (owner, 2026-12-12)) | **G6 (`rules = 3`, owner-approved 2026-12-11):** stun of 180 ticks (3 s, **TUNED (owner, 2026-12-12)**: approved at the native G6 gameplay acceptance, value unchanged; no longer UNV). The stunned tank can neither move, turn, snap nor fire (a fire press is lost, not buffered; a held fire does not auto-repeat) and is shown with the `ice` tint and a STUN readout in the HUD effect row (the **steady** ice tint, with no blink, is the owner-approved final G6 presentation). It starts on the **next** tick, symmetrically for both players; a repeated friendly hit **refreshes** it to the full duration and never stacks; spawn protection and the Helmet **block** it (the friendly bullet is consumed); it cancels an ice slide; pickups stay allowed; it is cleared by a lost life and never carried between stages; lives, score and upgrade level are untouched, and the tank stays a collision body and a bullet target (a hostile bullet still kills it). A friendly bullet never beats a hostile one on the same tank in the same sub-step. Details and tick boundaries: `docs/plans/G6_PLAN.md` §5. |
| Stage clear | All 20 enemies destroyed, followed by a short delay | CC | Clear after a 3 s delay (180 ticks, D7). The HQ can still fall during the delay, and then defeat wins, also on the deadline tick. Upgrades and lives carry over (G5). |
| Game over | HQ destroyed, or all players out of lives | CC | Same. In 2P, the game continues while either player has lives. G4: defeat by HQ destruction only. **G5:** also `players_out`; both beat victory, and `hq_destroyed` wins a same-tick tie. A player whose last life is lost stays out for the rest of the campaign (UNV). The simulation freezes once an outcome is set. |
| After the last stage | Classic: loops with faster spawns | DOC | 50 stages, then a campaign-complete screen. Loop/"hard mode" is Q9. |

## 5. Campaign

- **50 original levels.** Each is a 13×13-tile declarative file at cell resolution, holding the layout, the enemy roster and an environment tag (see TECHNICAL_DESIGN §9).
- Five environments, which are visual only: Classic Brick, Countryside, Industrial, Winter, Stronghold. Ten levels each, in campaign order.
- Difficulty levers, in order of preference: enemy roster mix → terrain layout → spawn interval → AI aggression. Rule constants do not change between environments.
- Level-design principles: HQ at bottom center, enclosed by brick. Three enemy spawns along the top edge. Player spawns flank the HQ. Lanes, choke points, forest ambush zones, steel cover and water barriers. Layouts are original and are not traced from any reference map.
- Automated validation: dimensions, legal tiles, clear spawns, an intact HQ enclosure, and reachability. A path must exist from every enemy spawn to the HQ when brick is treated as passable and steel and water as blocking.
- **Campaign v1 (G7, `docs/plans/G7_PLAN.md`).** Stage N is `levels/NN.lua` with `id = N`, and it is position N of the campaign order (identity equals position). Chapter ⌈N/10⌉ fixes the environment: Classic Brick 01–10, Countryside 11–20, Industrial 21–30, Winter 31–40, Stronghold 41–50. Stage names are unique. Every campaign stage uses the canonical placements (enemy spawns at half-tile columns 0, 12 and 24 of row 0, players at (8, 24) and (16, 24), HQ at (12, 24)), and each player spawn reaches every enemy spawn with brick passable. Stages 01 and 02 are frozen byte for byte. The creative authoring constraints L1–L9 (`docs/design/G7_CAMPAIGN.md` §E.1) apply to stages 03–50. The production order includes all 50 stages. The campaign v1 lock records each approved file's SHA-256 and 1P and 2P stage identities.
- **V-S (G5, F2): the shovel must not disconnect the map.** Compare tank-position components with the eight enclosure blocks passable (open) and steel (closed), brick passable, steel and water blocking, the HQ blocking in both. Any two positions that overlap no enclosure block and lie in one component of the open map must lie in one component of the closed map. A union of reachability from all spawns does not prove this, so components are compared. The runtime guard that converts a block only while no tank overlaps it remains the authoritative guarantee; V-S is a static check of the stage files and proves nothing about arbitrary dynamic terrain.

## 6. Modes and persistence

- 1P and 2P local co-op, with shared stage progress and separate lives and scores. **G6 (`rules = 3`, the live default of a campaign stage):** friendly fire stuns the partner (§4.6). `rules = 1` (G4) and `rules = 2` (G5) stay selectable (`--rules=1|2`) and immutable; an unknown rules value is rejected.
- **Campaign session.** A session carries each player's lives, score, upgrade level, lifetime kills and pickups across the 50 stages in `config/campaign.lua`. A player who is out stays out. The next stage starts with fresh terrain and clears temporary battlefield effects. F8 records one stage and its entry state.
- **Progress.** Solo and Local Co-op separately save the highest installed stage and campaign completion. After reaching Stage 02, Continue begins a fresh session at the highest stage of that mode with default starting lives, base upgrades and zero score. Retry Stage rebuilds from that stage's original entry carry and seed. Both can earn further progress and completion.
- **Local high scores.** A product New Game from Stage 01 is eligible when defeated or completed. Retry Stage makes the run unranked, and Continue starts unranked. The local top ten for Solo uses P1's score. Local Co-op uses the sum of both authoritative player scores. Ties are ordered by earliest achievement. Direct development and diagnostic workloads use separate runtime paths. Returning to Title abandons the current run.
- Profile data is stored locally. [G8 decisions and clarifications](plans/G8_PLAN.md)

## 7. Product controls

| Action | P1 keyboard | P2 keyboard | Gamepad |
|---|---|---|---|
| Move | WASD | Arrow keys | D-pad / left stick (4-way, dead-zone) |
| Fire | Space | Right Ctrl or Enter (numpad) | A / Cross (also B / Circle) |
| Pause | P | Backspace | Start |

Settings provides per-player keyboard and gamepad bindings. Use arrows, Enter or Space, and Escape in menus, or the D-pad or stick and south/east buttons. Escape is also available to pause a live stage. Focus loss while live opens Pause, and focus return requires an explicit Resume.

**Controller assignment (G6, `docs/plans/G6_PLAN.md` §7 and §17).** Slot ownership is sticky and belongs to the pad object itself: the first pad attached drives P1, the second P2 (in a 1P stage only P1 participates and a second pad is a spare). Unplugging a pad never shifts the other: its slot is reserved, that player's keyboard keeps working and the same pad returns to its slot. A stranger never silently takes a reserved slot; a spare pad claims a **vacant** slot only by pressing fire, and that press is consumed by slot management, never delivered as a shot. A (re)attached or focus-returned pad is ignored until it reads neutral. While the window is unfocused all gameplay input is neutral and nothing is queued for later. A controller SDL does not know is reported as unsupported and ignored. Known limitation: identical-model pads unplugged and re-plugged in the opposite order may come back swapped (LÖVE identifies the model, not the unit).

Direct development mode: `love . --stage=N [--players=2]` starts a stage (1P by default). **R** restarts after `STAGE CLEAR` or `HQ DESTROYED`; **F2** restarts at any time; **F6** cycles the stages (in arena mode it still cycles the arenas); **F7** sets the players' upgrade level; **F8** saves a stage recording. G5 (`rules = 2`): `--rules=N`, `--lives=N`, `--score=N`, `--level=0..3` and `--powerups=kind,...` are development entry arguments; **F2** retries the current stage from its entry state and **F6** starts a fresh session at the next stage; the tally, game-over and campaign-complete overlays continue with fire or Enter, and **R** restarts after defeat.

## 8. Audio and feedback events (gameplay-facing)

The simulation emits **events**: shot, hit_brick, hit_steel, tank_destroyed, hq_destroyed, powerup_spawned, powerup_taken, spawn, stage_clear, game_over, player_stunned. Audio and VFX react only to these events and never change gameplay state.

G7 audio (`docs/design/G7_AUDIO.md`, package G7-D) consumes the same events through a pure mapping layer. Mapping and cue requests are deterministic; native playback timing is not claimed to be. Audio has no effect on the world, the hash or a replay.

G4 event names (C5; fields in TECHNICAL_DESIGN §5): `enemy_spawn_marker`, `spawn_blocked`, `tank_spawn`, `tank_destroyed` (enemies), `bullet_hit_hq`, `hq_destroyed`, `stage_clear`, `game_over`; `tank_hit` gains `archetype` and `hp_left` on enemy targets. The `spawn` event of the list above is `tank_spawn`. Every event carries the coordinates, identity, archetype and attribution needed after the entity has been removed. A player hit stays a `tank_hit`.

G5 event names (fields in `docs/plans/G5_PLAN.md` §5.7): `powerup_spawned`, `powerup_removed`, `powerup_failed`, `powerup_taken`, `score`, `extra_life`, `player_upgraded`, `player_life_lost`, `player_eliminated`, `effect_expired`, `shovel_warning`, `terrain_changed`; `tank_hit` gains `shielded`, `tank_respawn` gains `shield`, a Grenade emits `tank_destroyed { by_kind = "powerup", cause = "grenade" }` per enemy, `stage_clear` and `game_over` gain `score` and the `game_over` reason (`hq_destroyed` or `players_out`). A `rules = 1` world emits none of the new events or fields.

G6 event names (rules 3 only; fields in `docs/plans/G6_PLAN.md` §5.7): `player_stunned { tank, slot, by, by_slot, ticks, refreshed, x, y }` (one per stunned player per tick, attributed to the first effective friendly impact of the tick), `effect_expired { effect = "stun", slot }` on natural expiry; `tank_hit { friendly = true, shielded = true }` for a friendly bullet absorbed by a shield. A `rules = 1` or `rules = 2` world emits none of these.

G2-D6 event names: `hit_brick` / `hit_steel` are `bullet_hit_solid` (with `terrain` = `steel` > `brick` > `block`, the highest-precedence type under the bullet in its impact line) and `terrain_destroyed { bullet, terrain = "brick" | "steel", cells }`. `terrain_destroyed` is emitted per impact and per terrain type that lost at least one cell, brick before steel, with the cells in ascending order; a cell destroyed by several simultaneous impacts is reported once, for the first impact in tank order (spawn phase) or bullet order (in flight) (G2 clarification C1).

## 9. Fidelity decisions

On 2026-11-26 the owner accepted the defaults below. Each one can be reopened by the owner.

| # | Question | Decision |
|---|---|---|
| Q1 | Include the Tank 1990 Gun and Ship power-ups? | No |
| Q2 | Can enemies pick up power-ups (the T1990 rule)? | No |
| Q3 | Should "classic acceleration" mean instant start/stop, as in the reference? | Yes, instant |
| Q4 | Does holding fire auto-repeat? | No; each press fires one shot |
| Q5 | Can star 3 shots clear forest? | No |
| Q6 | Max enemies on the field in 2P: 4 or 6? | 6 |
| Q7 | Do grenade kills score points? | No |
| Q8 | Extra-life rule: once at 20k, or every 20k? | Every 20 000 |
| Q9 | Hard/loop mode after stage 50? | Not in v1 |
| Q10 | Stage select / continue for completed stages? | Continue from the highest reached stage |
| Q11 | 1P difficulty: should the spawn interval also depend on player count? | Yes, a shorter interval in 2P |

G5 notes (owner-approved 2026-12-10): Q7 grenade kills score 0 (they are tallied separately); Q8 an extra life every 20 000 points per player; Q10 G5 builds only the session carry, and "continue from the highest stage" is G8. The difficulty curve of the ROADMAP's earlier G5 row moves to G7 balancing: the G4 spawn-interval formula and all accepted G4 tuning are retained.

## 10. Gameplay invariants

1. The simulation advances only in fixed 1/60 s ticks. Rendering never changes simulation state.
2. Identical seed plus input sequence produces an identical state hash on every tick, on every platform.
3. A tank never overlaps a tank-blocking cell (block, brick, steel, water), a bound or another tank after a tick has resolved, apart from the documented spawn-overlap exception.
4. Each tank has at most N active bullets, where N comes from its upgrade level, **validated at the moment of firing** (G5, F1). Bullets belong to the shooter's slot, not to a life: a player may fire at level 3 and be destroyed later in the same tick, which resets the level to 0 while two of the slot's bullets survive. That state is legal, the surplus drains naturally, and the new life may fire only when the slot's live bullets are below its own limit. A slot's active-bullet count rises only through a firing that satisfied the limit at the muzzle (4b).
5. At most one power-up exists on the field at a time.
6. There are exactly 20 enemies per stage (from the level roster). Each is spawned at most once and removed at most once; spawned and destroyed never exceed 20. Victory requires exactly 20 destroyed; defeat may come with an incomplete roster (G4 C4).
7. HQ destruction ends the stage as a loss within the same tick.
8. Destruction state is stored at cell resolution only. There is no floating-point geometry.
9. Terrain changes only by destruction: a cell goes from brick or steel to empty and never back (G2), **with one exception (G5, D4):** the 32 cells of the HQ enclosure (eight half-tile blocks) may be converted by the shovel phase, only a whole block at a time, to steel (fortify) or to fresh brick (restore), and only while no present tank overlaps the block. Every such change is reported by a `terrain_changed` event in the same tick. Arena worlds never emit it, so for them the invariant is exactly the G2 text. Asserted every tick in scenarios and replays.
10. The number of enemies on the field never exceeds the cap (4 in 1P, 6 in 2P), and no tank overlaps the HQ (G4).
11. (G5) Lives are within `0..max_lives`; an out player has 0 lives and no tank; a present player has at least 1 life; shield, clock and shovel timers stay within their limits; with the shovel running every enclosure block is steel or waiting for steel, and with it stopped every block is idle or waiting for brick.
12. (G5) A player's `next_extra` equals 20 000 × (⌊score / 20 000⌋ + 1); score never exceeds the cap; unless the cap was hit in the stage, the score gained equals the tally (kills × points + pickups × 500).
13. (G5) At most three carriers per stage, only at roster positions 4, 11 and 18, and drops never exceed carriers; defeat implies the HQ is destroyed or every player is out.
14. (G6, rules 3) Stun is bounded and inert: every tick `0 ≤ stun ≤ stun_ticks`, `stun_pending` is false, only a present player of a rules-3 world is stunned and an out player never is; across a tick a tank that was stunned at its start ends it with the same position and facing and fires nothing, unless it was destroyed in that tick. A friendly hit never changes lives, score, upgrade level or kills.

## 11. G1 test arena (not a campaign level)

The G1 arena (`config/arenas/g1_arena.lua`) exists only to tune and verify combat feel. It is original, uses indestructible blocks only (terrain types arrive in G2), and has no HQ, enemies, lives or score.
- **Target dummies** are static tank-sized targets in the enemy faction. A hit consumes the bullet and is counted; dummies are never destroyed.
- **Turret dummy:** a static enemy-faction target that fires one bullet (limit 1) on a fixed tick schedule down a lane, so cancellation can be practised. No AI.
- **Arena respawn** (G1-D2): a hit player respawns at its spawn point on the next tick; it is deferred while any tank occupies the spawn box. Lives arrive in G5.
- Player upgrade level for testing bullet limits and speeds: in G1 the tuning value `arena_player_level`, changed through F5. From G2 it is selected with **F7** (0–3, recorded in replays as `player_level`), and F5 no longer offers it (G2 clarification C2).

## 12. G2 terrain test arena (not a campaign level)

The terrain arena (`levels/arenas/g2_terrain.lua`, arena profile) exists only to verify and tune terrain behavior. It is original and drawn from scratch; no reference map was traced. It has brick walls ½, 1 and 2 tiles thick with partial-brick shapes and a target dummy behind them; a steel band with brick behind it (power bullets open it, normal bullets do not); an `X` block; a turret firing across water and through forest into brick (enemy-faction destruction); a water channel with a 1-tile gap; a forest patch over a lane crossing; an ice field ending at steel (slide to contact), at water (slide stop at contact) and at plain ground (slide ends off ice); P1 spawns below the ice and P2 below a brick wall it can shoot point-blank. `love . --arena=g2_terrain` opens it directly, and **F6** cycles the development arenas; **F7** selects the players' upgrade level. Like the G1 arena, it has no HQ, enemies, lives or score.
