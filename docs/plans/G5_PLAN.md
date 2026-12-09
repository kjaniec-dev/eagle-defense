# G5 — Progression and power-ups: implementation plan (v1, PROPOSED)

Status: **PROPOSED, awaiting owner review (2026-12-09).** Nothing in this plan is implemented, and none of its contract changes is committed to GAME_DESIGN or TECHNICAL_DESIGN yet (§17 lists them; they are committed with the approval, before any code, as for G4).

Base: `main` at `00ca8a3bf9bcc48341e756ff69e56f3822be9f32` (G4 squash-merged from PR #6). Plan branch `g5/plan` (no PR, as for G1–G4). Implementation branch after approval: `g5/progression-powerups`, one Draft PR.

Workflow: **Fast Track**: plan → owner approval → autonomous implementation → one consolidated sandbox gate and evidence package → Draft PR → one independent review and one fix pass → **one concise native gameplay session** → owner acceptance → merge only on explicit authorisation. No art rounds, no intermediate gates, no mandatory repeated native gates or soaks.

Models: Sonnet is the primary developer. Opus reviews the simulation-contract work packages (WP1, WP5, WP6 below) and the final independent review, because they touch invariants. No shader work is planned, so Fable 5.2 is not needed (§8.6).

Sources read: GAME_DESIGN §4.5, §4.6, §5, §8, §9 (Q7, Q8, Q10), §10; TECHNICAL_DESIGN §5, §6, §7, §9, §10; ROADMAP; AGENTS.md; CLAUDE.md; G4_PLAN (§15 contracts, §16–§20); and the code: `src/sim/{sim,world,stage,bullets,hq,ai,move,replay,level,tuning,destruction}.lua`, `src/app/states/arena.lua`, `src/render/{presentation,skin_flash,terrain_view,terrain_plan}.lua`, `src/ui/hud.lua`, the art pipeline and the replay tooling.

## 0. Summary for the owner

G5 adds, on top of the G4 stage loop: three lives per player with finite respawns and spawn protection; kill and pickup scoring with extra lives; three power-up carriers per stage and the six Battle City power-ups (no Gun, no Ship); and the minimum campaign session needed to carry lives, scores and upgrades from stage 01 to stage 02 (and to the 48 stages G7 adds).

Three design moves carry most of the risk, and each needs your decision (§13):

1. **A `rules` profile in the replay header (D1).** G5 changes campaign behaviour for the same inputs (lives end games, power-ups consume RNG, carriers appear), so the two G4 stage goldens cannot keep their checkpoints under G5 rules. Instead of regenerating them, a replay without `rules` keeps running under the **legacy G4 rules (`rules = 1`)**, which G5 leaves byte-for-byte intact; new recordings carry `rules = 2`. All 11 existing goldens stay **untouched files** (zero diff), their checkpoints are re-asserted against frozen copies, and even their `tuning_id` does not change (a per-profile tuning id, §7.2). This is a stronger guarantee than the G2/G4 "`tuning_id`-only regeneration" precedent, and the fallback if you prefer that precedent is described in §7.2.
2. **The shovel amends invariant 9 (D4).** The 32 cells of the HQ enclosure may change to steel and back to fresh brick, only as whole half-tile blocks, only by the shovel phase, and never under a tank (the block waits). Bullets never defer a conversion.
3. **Timer, RNG and ordering contracts are exact (§5).** Power-up pickups run **first in the tick**, so every timed effect is observed by exactly its duration in ticks; power-up placement uses its own seeded RNG stream, so AI behaviour never depends on drop timing.

The stage transition work does **not by itself** remove the restart hitch (the pure-Lua part of a restart measures under 1 ms), but it gives the hitch a natural hiding place and a measurement point. §9 proposes attributing it first and staging the preparation only if the data says it is divisible.

One scope question needs an answer before approval (D7): the ROADMAP G5 row lists "difficulty curve", which is not in your G5 brief. This plan leaves the curve to G7 balancing and keeps the G4 spawn-interval formula.

## 1. Baseline

- G4 is **closed**: PR #6 squash-merged as `00ca8a3`. Owner gameplay acceptance (2026-12-09 at `992f9e5`): B1–B5 and B8 PASS, B6 balance APPROVED, B7 (optional gamepad) NOT TESTED, no tuning changes. G4 exception D-R1 was G4-only and does not carry into G5.
- Roadmap: the historical G4 row was rewritten to record the merge (this branch's first commit). Its numbers and verdicts are unchanged.
- Starting facts, measured on `00ca8a3`: 11 golden replays (9 G1–G3, `stage01_win` 2P victory, `stage02_loss` 1P defeat), `tuning_id` `26a231f3`, smoke pins `581f15d4`, `ac2a42a0`, `615951bb` (arenas) and `f6f0f0c0` (stage 01 2P, 120 ticks), native draw-call peak 81 / 100 at the G4 workload, `args.STAGES = {1, 2}`.

## 2. Scope

**In scope**
- Lives, respawn, spawn protection, elimination, defeat by exhausted lives.
- Scoring, extra lives, per-archetype kill statistics, a basic stage tally.
- Carriers (4th, 11th, 18th roster entries), the single-power-up rule, seeded placement.
- The six power-ups: Star, Grenade, Helmet, Clock, Shovel, Tank.
- The campaign session (carry), stage transitions, a provisional "campaign complete" end, dev entry arguments.
- The `rules` profile, hash and replay changes, tuning keys.
- Presentation: HUD values, pickup and carrier graphics, shield / clock / shovel-warning / grenade feedback, tally and game-over overlays.

**Out of scope (milestone boundaries)**

| Item | Milestone |
|---|---|
| Friendly-fire stun, co-op interactions (revive, shield vs partner bullets), gamepad acceptance | G6 |
| The other 48 stages, environments, balancing and the difficulty curve, SFX and music | G7 |
| Menus, player select, pause, persistence, high scores, "continue from stage", polished transitions | G8 |
| Gun and Ship power-ups, enemy pickups (Q1, Q2 stay "No") | not planned |
| Presentation interpolation (D-R4), N3 runner display selection, frame-pacing investigation | G8 / G9 |

## 3. Preserved guarantees

- `src/sim` and `src/core` stay pure; the boundary and render-purity checks stay in `make check`.
- **Fixed 60 Hz, integers only, project RNG only, arrays iterated in order.** No `pairs()` ordering and no wall clock in the simulation; every new field is hashed (§5.9).
- **G1–G3 arena behaviour is unchanged.** Arena worlds have no `rules`, no progression state and draw nothing from any RNG; they hash exactly as before.
- **All 11 golden fixtures, the 4 smoke pins and the frozen atlases are preserved as historical baselines (zero diff).** No fixture is regenerated (§7).
- The frozen atlases (`units`, `terrain`, `fx`, `ui`: `frozen_rgba_sha256`) are not edited. New art goes into a **new** atlas (§8.3).
- The N2 stamp atlas optimisation is preserved: new light and emissive stamps are added to the one up-front stamp atlas, so a lighting pass stays one batch.
- Refresh-rate independence (G4_PLAN §19) holds: the presentation advances per tick from events and world state, `draw` only reads, and timers are authoritative sim counters (never wall time). No forced FPS limit, no OS display change.

## 4. Architecture and state changes

### 4.1 The `rules` profile

`world.new` takes `opts.rules` (1 or 2). **The sim default is 1**, so every existing caller, test and tool keeps today's behaviour without edits; the live app and new tools pass 2 explicitly.

- `rules = 1`: G4 campaign behaviour, frozen. No lives, scoring, carriers, power-ups, shield or timers. `w.prog` is `nil`.
- `rules = 2`: G5 behaviour. `w.prog` exists and holds all G5 state (§4.3). Only campaign worlds may use it; arenas reject `rules`.
- Every G5 hook is guarded by `if w.prog then`. With `w.prog == nil` no G5 code runs and the hash gains nothing, which is what keeps `rules = 1` byte-identical (proved by the legacy goldens and a mutation, §10).
- A released rules number is **immutable**. Within the G5 PR, rules 2 may still change (its own goldens are regenerated with an explicit call-out); after the G5 merge it is frozen like G1–G4, and G6's co-op changes become `rules = 3`.

### 4.2 New and changed modules

| Module | Change | Notes |
|---|---|---|
| `src/sim/progress.lua` (new) | all G5 simulation rules: init, pickup phase, awards, drops, lives, timers, shovel, hash, violations | Pure. Split into `progress/` files only if it passes ~700 lines |
| `src/sim/powerups.lua` (new) | contract constants: the six kinds (order, codes), placement algorithm, effect table | Pure. Like `archetypes.lua`: numbers are tuning, names and codes are contract |
| `src/sim/campaign.lua` (new) | session state, `carry`, `stage_seed`, `finish_stage`, `next_stage`, carry validation | Pure; reads `config/campaign.lua` |
| `config/campaign.lua` (new) | `{ stages = { 1, 2 }, target = 50 }` (the campaign order; G7 extends it) | Data only; the validator checks every entry exists |
| `src/sim/world.lua` | `opts.rules`, `opts.carry`, `opts.item_kinds`; player `shield`; enemy `carrier`; hash tags; violations; `terrain_violations` takes the tick's events | Arena path untouched |
| `src/sim/sim.lua` | new phases at the points in §5.1, each behind `w.prog` | |
| `src/sim/bullets.lua` | `hit_tank`: shield absorption, carrier drop flag, kill attribution field | |
| `src/sim/stage.lua` | spawner marks carriers and removes the old power-up at placement; `terminal` includes "all players out"; outcome reason | |
| `src/sim/hq.lua` | owns `ENCLOSURE` (single source; `level.lua` re-exports it unchanged) | |
| `src/sim/tuning.lua` | G5 schema entries; profile-aware `tuning.id` (§7.2) | |
| `src/sim/replay.lua` | header `rules`, `carry`, `item_kinds`; `check`, `run`, `new_recording` | |
| `src/app/states/arena.lua` | session, phases (play / tally / over / complete), dev keys, prepared successor (§9) | |
| `src/app/args.lua`, `src/app/app.lua` | `--rules`, `--lives`, `--score`, `--level`, `--powerups` | dev entry (§6.5) |
| `src/render`, `src/ui` | items view, carrier and clock tints (derived at run time), shield overlay, grenade flash, shovel warning, HUD, overlays | §8 |
| `art/src/items.lua`, `tools/lib/artgen/items.lua` (new) | the `items` atlas source | §8.3 |

### 4.3 World state added (only when `w.prog` exists)

```text
w.rules              2
w.prog = {
  players = { [slot] = {
      lives, out, score, next_extra,          -- lives include the one in play
      kills = {4}, pickups,                   -- campaign totals (carried)
      stage_kills = {4}, stage_pickups,       -- this stage (tally)
      entry_score,                            -- score at stage entry (invariant check)
      capped } },                             -- the score cap was hit at least once
  powerup  = nil | { id, kind, x, y },        -- at most one (invariant 5)
  next_powerup_id,
  carriers_spawned, drops,                    -- bookkeeping, both <= 3
  rng,                                        -- the item stream (§5.4), own seed
  clock    = 0,                               -- ticks left (0 = inactive)
  shovel   = { left = 0, blocks = { 8 x "idle"|"steel"|"wait_steel"|"wait_brick" } },
  grenaded = {4},                             -- enemies destroyed by grenades this stage
}
player tank:  shield  (ticks left, 0 = none)
enemy tank:   carrier (bool), drop_due (bool, transient inside a tick), kill_slot (transient)
bullet:       cap     (bullet limit at fire time; invariant check only, not hashed)
```

`out`, `lives` and the stage counters live in `prog.players`, not on the tank, because a player can be out of the field (hit, respawning, eliminated, absent from a 1P stage) while their score and lives still exist.

### 4.4 Session state (outside the world)

`campaign.session = { seed, entry_stage, stage, players, carry = { [slot] = {...} }, results = { ... } }` is a plain table owned by the app state; `sim` never sees it. A stage world is built from `(stage id, players, carry, seed)`. §6 defines it.

## 5. Simulation contracts (`rules = 2`)

All values are integers; durations are ticks. Provenance tags: DOC / CC (GAME_DESIGN §3), UNV (an initial developer choice, tuned in the native session). Tuning keys are in Appendix A.

### 5.1 Tick order

Phases keep their G4 numbers; the new ones are marked. A `rules = 1` world runs exactly the G4 order.

| # | Phase | G5 behaviour |
|---|---|---|
| 1 | **Pickup** (new, first) | If a power-up exists: the lowest-slot present player whose box overlaps it collects it (§5.5). Effects and events apply immediately, in the order of §5.5 |
| 2 | AI decisions | Skipped entirely while `clock > 0`: no RNG draw, no `ai_*` counter changes |
| 3 | Tank movement | Enemies skipped while `clock > 0` (state untouched, including a slide in progress); players unchanged |
| 4 | Bullet spawn | Frozen enemies do not fire; players, turrets unchanged |
| 5 | Bullet phase | A hostile bullet reaching a shielded player is consumed with no effect (§5.2); a hostile hit on a carrier sets its drop |
| 6 | Removals | **6.1** consumed bullets leave. **6.2** enemies in tank order: award score for dead enemies (§5.3), then process drops (§5.4). **6.3** players in slot order: lives, level reset, elimination (§5.2). Then `stage.remove_dead` (as G4). **6.4** timers and shovel upkeep (§5.5, §5.6) |
| 7 | Player respawns | Placement as G4; adds the spawn shield |
| 8 | Enemy spawner | As G4; a placed carrier removes the uncollected power-up |
| 9 | Outcome | Defeat (HQ, then all players out) before victory, as G4 |
| 10 | Events | Drained by presentation |

Why this order: the pickup runs before AI so a grenade removes enemies before they act and so an effect that starts in tick T is observed by **exactly D ticks** (T … T+D−1): the pickup is the first phase of T and the timers decrement at 6.4, after every phase that reads them. Respawn (phase 7) and world creation also run after or before the decrement in the matching way (§5.5 boundary table). Awards (6.2) run before player hits (6.3), so "a kill and a death in the same tick" resolves as the kill first.

### 5.2 Lives, respawn, shield, elimination

- **Lives** = tanks remaining *including the one in play*. Start: `start_lives` = 3 (CC), cap `max_lives` = 9 (UNV). In 1P only slot 1 exists; in 2P each player has their own count.
- **Player hit** (6.3, slot order), for a hit that was not absorbed: `lives ← lives − 1`; `level ← 0` (upgrade resets at the hit, so the HUD and the carry see it at once); `present ← false` as in G4.
  - `lives > 0`: respawn scheduled `player_respawn_delay` (60) ticks later, with the G4 deferral while the spawn box is occupied and one `respawn_blocked` event.
  - `lives = 0`: the player is **out**: no respawn, `player_eliminated` event. An out player never returns during the campaign (no revive, UNV; G6 may revisit), cannot collect power-ups, and still keeps their score.
- **Finite respawns:** three starting lives allow exactly two respawns.
- **Respawn** (phase 7): placement as G4; the tank's `level` is 0 (it was reset at the hit), not `w.player_level`. The respawn also sets `shield ← spawn_shield_ticks` (180, UNV). `tank_respawn` carries `shield`.
- **Stage start:** every participating player is placed with `shield = spawn_shield_ticks` and starts at their carry level (or the dev entry level, §6.5). Players that are out in the carry have no tank in the world (like P2 in 1P).
- **Shield** (spawn protection and Helmet share one counter, `shield`). A hostile bullet that overlaps a shielded player in a bullet sub-step or at the muzzle is **consumed** (it does not pass through and does not cancel), `t.hits` is not incremented, and a `tank_hit` is emitted with `friendly = false, shielded = true`. Shield does not change tank collision (tanks block each other and terrain as usual) and does not protect the HQ. A friendly (partner) bullet is consumed as a friendly `tank_hit` exactly as in G4; G6 decides what a shield does against a stun.
- **Bullets outlive their shooter's life.** In-flight bullets of a destroyed player keep flying and still score for that slot. Invariant 4 is amended (§5.9): it compares against `max(limit now, cap at fire time)`, because after a level reset a new life can briefly own more bullets than its new limit; `try_fire` is unchanged and simply refuses to add more.
- **Game over (outcome phase 9):** defeat when the HQ is destroyed (reason `hq_destroyed`) **or** every participating player is out (reason `players_out`). Both beat victory, also on the clear-deadline tick and during the 180-tick delay. If both happen in the same tick the reason is `hq_destroyed`. `stage.terminal` also becomes true when all players are out, so no spawn or respawn runs on the defeat tick.
- **2P continuation:** the stage continues while at least one participating player is not out (alive, or respawn pending). A player who is out stays out for the rest of the stage and the campaign.

### 5.3 Scoring

| Event | Points (tuning) | Provenance |
|---|---|---|
| Basic / Fast / Power / Armor destroyed by a player bullet | 100 / 200 / 300 / 400 (`score_kill`) | CC |
| Power-up collected | 500 (`score_powerup`) | DOC |
| Enemy destroyed by a Grenade | 0 | Q7 |

- **Attribution** is by the shooter's slot, read from the killing bullet's `owner` (player tank ids are their slots), stored on the enemy as `kill_slot` when it dies. It does not need the shooter to be alive. An enemy killed by an enemy bullet is impossible (G4 C3). The kill belongs to the effective hit of G4 C3: when several bullets hit one enemy in one sub-step, the first hostile bullet in bullet order is effective, so only that bullet's owner scores.
- **Awards are applied in phase 6.2 in tank (id) order**, for every enemy that is `dead` and has a `kill_slot`; so two kills in one tick are scored in spawn order, each to its own killer, regardless of the bullet sub-step in which they happened. A grenade-killed enemy has no `kill_slot` and scores nothing; it increments `grenaded[archetype]` instead.
- **Muzzle phase** keeps G4 behaviour: P1's point-blank shot resolves before P2's; if P1's shot kills the enemy it is no longer a target for P2's bullet.
- **Pickup score** (phase 1) precedes every other award of the tick.
- **Extra lives:** after each award, `while score ≥ next_extra`: `next_extra += extra_life_score` (20,000, Q8) and one life is granted if the player is not out and `lives < max_lives`. The threshold always advances, so `next_extra == 20000 × (floor(score / 20000) + 1)` holds as an invariant even when a life is not granted (the event says `granted = false` and why). One award is at most 500 points, so one award crosses at most one threshold; the loop is written for the general case and tested with a larger synthetic award.
- **Overflow:** `score ← min(score + points, score_max)`; `score_max` = 999,999 (UNV: the six HUD digits). The worst case (20 enemies × 400 plus three pickups, 9,500 per stage) reaches only 475,000 over 50 stages, so the cap is a safety bound, tested by seeding a carry score of 999,900. Points lost to the cap set `capped`, which disables the accounting identity (§5.9) for that player. Lives are capped at `max_lives`.
- **Statistics and tally:** `kills[a]` (campaign) and `stage_kills[a]` (stage) count scored kills per archetype; `pickups` and `stage_pickups` count collections. The stage tally is `stage_kills × score_kill` plus `stage_pickups × score_powerup`, per player, and equals the score gained in the stage (invariant, unless capped). Grenade kills are listed separately (`grenaded`) and are not scored.

### 5.4 Carriers, drops and placement

- **Carriers:** the enemies whose **roster position** (1-based entry of the spawn order, `sp.roster`, the G4 `roster` field) is 4, 11 or 18 (DOC). Constant `powerups.CARRIER_ROSTER = { 4, 11, 18 }`. `carrier = true` is set when the tank is placed (phase 8), not when its marker begins.
- **First effective hit drops.** An *effective* hit is a hostile (player) bullet hit that removes a hit point. It clears `carrier` and sets `drop_due`; the drop is processed in phase 6.2 (tank order, before the removal of dead enemies, so the position is the tank's). An Armor carrier drops on its first hit only; later hits do nothing special. An enemy bullet hitting a carrier is a friendly hit and drops nothing. At most one drop per carrier.
- **Grenade interaction:** a carrier destroyed by a Grenade drops nothing (UNV: prevents a grenade from generating its own replacement and keeps the single-power-up rule trivial).
- **One power-up at a time (invariant 5).** A drop **replaces** any uncollected power-up (`powerup_removed`, reason `replaced`, then `powerup_spawned`). A carrier being *placed* by the spawner removes the uncollected power-up (reason `carrier_spawned`, emitted before `tank_spawn`). There is no timeout: an uncollected power-up stays until taken or removed.
- **Item RNG stream.** The world has a second project-RNG stream, `prog.rng`, seeded from the world seed (`seed_items = hash(seed, 0x1E7E)`, zero-safe) and never drawn from by the AI or the spawner. Consumption is exactly:
  1. candidates computed first (no draws);
  2. `n = 0`: **no draw**, `powerup_failed { reason = "no_location" }`, the carrier's drop is spent, any existing power-up stays;
  3. `n ≥ 1`: draw 1 = kind `range(1, 6)` over the fixed order `star, grenade, helmet, clock, shovel, tank` (uniform, UNV; overridable by `item_kinds`, §6.5, which still draws and then overrides, so the stream never depends on the script); draw 2 = position `range(1, n)`.
  So AI behaviour for a given seed does not depend on drop timing, and a drop consumes 0 or 2 draws.
- **Placement candidates** (computed at drop time, tiles in row-major order, tile `(tx, ty)` = box `256 × 256` at `(256 tx, 256 ty)`):
  1. the tile's 16 cells contain no tank-blocking terrain **now** (block, brick, steel, water);
  2. the tile does not overlap the HQ box or any of the 8 enclosure blocks (§5.6);
  3. the tile is **reachable**: a 4-neighbour flood fill over tank positions on the 128 u half-tile grid (25 × 25 nodes), starting at the spawn positions of the participating players, where a node is passable if a tank box there overlaps no block, steel, water or HQ. **Brick counts as passable** (it can be shot away); steel and water do not (the same rule as the level validator's reachability, GAME_DESIGN §5). The tile's own node must be reached.
  Forest and ice tiles are valid. Tanks and bullets are ignored. The cost is bounded: at most 625 nodes and 169 tiles per drop, three drops per stage.
- **Enemies cannot collect** (Q2): the pickup phase considers player tanks only.

### 5.5 Power-ups and timers

**Pickup (phase 1).** Candidates are present, non-out players whose box overlaps the power-up box (integer overlap, touching edges do not count). The **lowest slot wins**; the other player gets nothing; the power-up is removed. In order: the power-up leaves the field; `powerup_taken`; the 500 points (and any extra life they cause); the effect; the effect's own events. A power-up that appears in tick T (phase 6.2) can first be collected in tick T+1.

| Power-up | Effect | Repeat or stacking |
|---|---|---|
| **Star** | `level ← min(3, level + 1)`; `player_upgraded { level, changed }` | At level 3 it is consumed and scores, `changed = false` |
| **Grenade** | every enemy that is present and not dead is destroyed at once, in tank order, with `tank_destroyed { by_kind = "powerup", cause = "grenade", by_slot = collector }` and no `tank_hit`; no score; carriers drop nothing; they are removed in phase 6.2 and count toward the roster total (`destroyed`) | A pending spawn marker is **not** an enemy: it continues and the enemy is placed later |
| **Helmet** | `shield ← max(shield, helmet_ticks)` (600, UNV) for the collector | Refreshes to the full value; never shortens a longer shield; never adds |
| **Clock** | `clock ← clock_ticks` (600, UNV) | Refreshes to the full value. Any player's pickup refreshes the same counter |
| **Shovel** | fortify the HQ enclosure, `shovel.left ← shovel_ticks` (1200, UNV) (§5.6) | Refreshes to 1200 and re-fortifies every block that is not steel |
| **Tank** | `lives ← min(max_lives, lives + 1)` for the collector; `extra_life { source = "powerup" }` | At the cap it is consumed and scores, no life added |

**Timers** decrement once per tick in phase 6.4 (shields in slot order, then `clock`, then the shovel). `left > 0` means active. Boundary table (all asserted by tests at D−1, D and D+1):

| Effect | Started | Observed by | Ends |
|---|---|---|---|
| Pickup effect (Helmet, Clock, Shovel), duration D | phase 1 of tick T | the gated phases of ticks **T … T+D−1**: exactly D ticks | `left` reaches 0 in phase 6.4 of tick T+D−1 |
| Spawn shield after a respawn, D = 180 | phase 7 of tick R (after that tick's 6.4) | the bullet phases of ticks **R+1 … R+D** | 6.4 of tick R+D |
| Spawn shield at stage start, D = 180 | world creation (tick 0) | ticks **1 … D** | 6.4 of tick D |

Clock-gated phases are 2, 3 and 4 (AI, movement, fire). While `clock > 0` the field is frozen but not paused:
- **Frozen enemies are still targets.** They take hits, can drop power-ups, die, and block movement and bullets as normal.
- **Spawning continues.** Markers progress and enemies are placed (and are frozen on arrival), the cap counts frozen enemies, and a placed carrier removes the power-up as usual.
- **Enemy bullets already in flight keep flying and can still hit players.**
- **No RNG draw and no counter change during the freeze**; after the thaw, each enemy resumes from the AI state it had, so its first decision follows the normal rules.
- Frozen ice slides are suspended, not cancelled.

Helmet and spawn shield share one counter, so overlapping sources never stack: a Helmet collected while a spawn shield has 120 ticks left gives 600, and a Helmet collected with 500 left gives 600 again (a refresh, not 1,100). A respawn only ever starts from 0, because a shielded player cannot have been hit.

### 5.6 Shovel and the terrain invariant

**Authoritative enclosure.** The 8 half-tile blocks of `hq.ENCLOSURE` (half-tile column, row): `(11,23) (12,23) (13,23) (14,23) (11,24) (14,24) (11,25) (14,25)`, each 2 × 2 cells, **32 cells** in total, around the HQ at `(12,24)`. Campaign levels are already validated to hold exactly these 8 blocks as brick at load. A block's box is 128 × 128 u at `(128 c, 128 r)`; its cells are `(2c, 2r) … (2c+1, 2r+1)`.

**Block states.** `idle`, `steel`, `wait_steel`, `wait_brick`. Conversion is always **per whole block** (4 cells).

- **Fortify** (on a Shovel pickup, phase 1, for each of the 8 blocks in list order): if any **present tank** (player or enemy) overlaps the block box, the block becomes `wait_steel` and its cells stay as they are; otherwise its 4 cells become steel (whatever they held: brick, steel or empty), state `steel`, one `terrain_changed { cause = "shovel", to = "steel", cells }` per call with the converted cells in ascending order.
- **Upkeep** (phase 6.4, after the decrement): first, if `left` just reached 0 the **expiry** runs: every block that is not `idle` is restored (below). Then every `wait_steel` and `wait_brick` block is retried in list order with the same free-of-tanks test. A retried `wait_steel` becomes `steel` only while the shovel is still active.
- **Restore** (expiry or retry): free block → 4 cells become **fresh brick** (also those destroyed before the shovel, GAME_DESIGN §4.5), state `idle`, `terrain_changed { cause = "shovel_end", to = "brick" }`; a tank overlapping → `wait_brick`, retried every tick until free.
- **Warning:** `shovel_warning` is emitted once when `left` becomes `shovel_warning_ticks` (180). It is presentation only; gameplay does not change.
- **Bullets never defer a conversion.** A bullet inside a block when it turns solid is resolved by the ordinary bullet phase of the next tick: if its box still overlaps a bullet-blocking cell it is consumed there (steel absorbs it, brick is hit and loses its strip as usual); if it has already left the block it flies on. No bullet is ever inside a solid cell after a bullet phase (existing behaviour), and conversions happen after the bullet phase.
- **Tanks never end a tick inside a solid cell.** Conversion needs a free box; respawn and spawn placement already test terrain at their own phase. Parked tanks can delay a block indefinitely, which is accepted: they are targets and move on, and there is no soft lock.
- **A star-3 player can shoot the steel open** during the shovel (steel breaks for level 3, G2-D3). The block stays `steel` with empty cells; expiry restores it to fresh brick.
- **Shovel and the HQ:** the HQ itself is not affected. A shovel does not heal a destroyed HQ.
- **Terrain invariant 9, amended (D4):** *terrain changes only by destruction (brick or steel → empty), with one exception: the 32 HQ-enclosure cells may be converted, only by the shovel phase, only a whole block at a time, to steel (fortify) or to fresh brick (restore), and only while no present tank overlaps the block. Every such change is reported by a `terrain_changed` event in the same tick.* The replay runner's `terrain_violations(prev, cells, events)` accepts a non-destructive change only if it is in the enclosure set, its target is steel or brick, and that tick's events list the cell. Arena worlds never emit the event, so for them the invariant is exactly the G2 text. Per-tick shovel state invariants are in §5.9.

### 5.7 Event catalogue and ordering

Events are data only, appended in phase order with the existing `tick` stamp. New or changed names (the full field list goes into GAME_DESIGN §8 on approval):

| Event | Fields | Emitted in |
|---|---|---|
| `powerup_spawned` | `id, kind, x, y, by` (carrier tank), `roster` | 6.2 |
| `powerup_removed` | `id, kind, reason` = `replaced` or `carrier_spawned` | 6.2, 8 |
| `powerup_failed` | `reason = "no_location"`, `roster` | 6.2 |
| `powerup_taken` | `id, kind, slot, x, y` | 1 |
| `score` | `slot, points, reason` (`kill` or `powerup`), `archetype`, `total`, `x, y` | 1, 6.2 |
| `extra_life` | `slot, lives, granted, source` (`score` or `powerup`), `reason` when not granted | 1, 6.2 |
| `player_upgraded` | `slot, level, changed` | 1 |
| `tank_destroyed` (grenade) | `by_kind = "powerup", cause = "grenade", by_slot` and the G4 fields, no `bullet` | 1 |
| `tank_hit` | adds `shielded` | 5 |
| `player_life_lost` | `slot, lives, tank` | 6.3 |
| `player_eliminated` | `slot` | 6.3 |
| `tank_respawn` | adds `shield` | 7 |
| `effect_expired` | `effect` = `shield`, `clock`, `shovel`; `slot` for shields | 6.4 |
| `shovel_warning` | `left` | 6.4 |
| `terrain_changed` | `cause, to, cells` (ascending) | 1, 6.4 |
| `stage_clear` / `game_over` | adds `score = { [slot] = n }`; `game_over.reason` = `hq_destroyed` or `players_out` | 9 |

Within a phase, per-entity events follow tank order, slot order or block order as stated. Presentation reads events and world state only; it never changes either.

### 5.8 What each interaction does (matrix)

| Situation | Defined behaviour |
|---|---|
| Both players overlap the power-up at the start of a tick | the lower slot collects; the other gets nothing |
| Pickup in the same tick a hit would kill the collector | the pickup runs first (phase 1), so e.g. a Helmet taken at tick start blocks that tick's hit; Tank adds its life before the loss |
| Grenade with a pending marker | marker continues; enemy placed later |
| Grenade kills the last enemy of the roster | `destroyed` reaches 20 in 6.2, `clear_at` arms normally, the 180-tick delay applies |
| Grenade while a carrier is on the field | carrier destroyed, no drop; any uncollected power-up stays |
| Clock then Grenade | frozen enemies are destroyed like any others |
| Carrier placed while a power-up is uncollected | the power-up is removed before `tank_spawn` |
| Two carriers die in one tick | drops are processed in tank order; the second replaces the first (two item-stream draw pairs) |
| Drop at the exact tick the stage is cleared or defeated | processed normally; the world freezes at the outcome; no pickup afterwards |
| Shovel while a tank stands in a destroyed enclosure gap | that block waits, others convert |
| Shovel refresh while a block is `wait_brick` from an earlier expiry | the block is re-fortified or waits for steel |
| Extra life at 20,000 for an out player | threshold advances, no life, `granted = false` |

### 5.9 Hash and invariants

**Hash (extension rule, TECHNICAL_DESIGN §5).** Appended after the campaign block (tag 201), only when `w.prog` exists, so a `rules = 1` world hashes exactly as G4:
- per enemy tank, when `carrier`: tag 131; per player tank, when `shield > 0`: tag 141 + `shield`;
- tag 301, then `rules`; per slot 1..2: `lives, out, score, next_extra, kills[1..4], pickups, stage_kills[1..4], stage_pickups, entry_score, capped`; the power-up (`present, id, kind, x, y`), `next_powerup_id`, `carriers_spawned`, `drops`, the item RNG state, `clock`, `shovel.left` and the 8 block states, `grenaded[1..4]`.
- Not hashed, because they are initial conditions or checks: `carry` (it becomes the hashed counters), `item_kinds`, the bullet `cap`. `tests/sim/g5_replay_spec.lua` proves each hashed field changes the hash (as `stage_replay_spec` does for G4).

**Invariants**, asserted every tick in scenarios, fuzz and replays (G4's 3, 4, 5, 6, 7, 8, 10 remain; changes and additions):
- **4 (amended):** active bullets of an owner ≤ `max(limit now, max cap among its active bullets)`.
- **5:** at most one power-up exists; it lies inside the field.
- **9 (amended, §5.6)** and: with `shovel.left > 0` every block is `steel` or `wait_steel`; with `left = 0` every block is `idle` or `wait_brick`; a `steel` block's cells are steel or empty; no tank overlaps a solid cell (invariant 3, unchanged).
- **11 (new):** `0 ≤ lives ≤ max_lives`; `out ⇒ lives = 0 and not present`; a present player has `lives ≥ 1`; at most `lives` future respawns are possible; `0 ≤ shield`, `0 ≤ clock ≤ clock_ticks`, `0 ≤ shovel.left ≤ shovel_ticks`.
- **12 (new):** `next_extra = extra_life_score × (floor(score / extra_life_score) + 1)`; `score ≤ score_max`; unless `capped`, `score − entry_score = Σ stage_kills × score_kill + stage_pickups × score_powerup`.
- **13 (new):** `carriers_spawned ≤ 3`, `drops ≤ carriers_spawned`; carriers exist only at roster positions 4, 11, 18; `defeat ⇒ HQ destroyed or all players out`.

## 6. Campaign progression (the minimum foundation)

### 6.1 Session and carry

```text
carry[slot] = { lives, score, level, kills = {4}, pickups }     -- everything that survives a stage
session = { seed, entry_stage, stage, players, carry, results = {} }
```

- **Carried:** lives, score, upgrade level, lifetime kill statistics and pickups. `next_extra` is derived from the score. **Not carried:** shields, the Clock, the Shovel (all reset), the uncollected power-up, the tally counters, bullets and positions.
- **Level on carry** is the tank's level at the moment the stage ended (a player awaiting respawn has already been reset to 0 at the hit, §5.2).
- A player who is **out** is out in the next stage: no tank, `out` stays set, the HUD shows OUT. If both players are out the campaign has already ended in defeat.
- `campaign.finish_stage(world)` is pure: it returns `{ stage, outcome, carry_out, tally }` from a finished world, deterministically. `campaign.next_stage(session)` returns the next id from `config/campaign.lua`, or `nil` after the last available stage.
- **Campaign end for now:** after stage 02 the session ends with a provisional "CAMPAIGN COMPLETE" overlay (final scores and kills). G7 adds 48 stages by extending `config/campaign.lua`; G8 adds the real end screen and persistence.

### 6.2 Seeds and determinism

`stage_seed(campaign_seed, stage_id) = hash(campaign_seed, stage_id)`, never zero. It depends on the stage id, not on its position in the session, so stage 02 has the same seed whether it was reached from stage 01 or entered directly (`--stage=2`), and a stage's replay is reproducible from its `(seed, carry)` header alone. The app's `campaign_seed` is `SEED` (1) plus the benchmark restart counter, as in G4; real seeding belongs to G8.

### 6.3 Transition (deterministic, and outside `sim.step`)

1. A stage world ends with `outcome` set (victory after the unchanged 180-tick delay; defeat with the unchanged precedence). The world freezes; only its tick advances.
2. The app state enters phase `tally` (victory), `over` (defeat) or `complete` (victory on the last stage). These phases are app state, not sim state: they take no part in hashes or replays.
3. On the continue input (after at least 90 ticks of the tally; fire press of a present player, or Enter), `campaign.finish_stage` produces `carry_out`, `stage ← next_stage`, and a **new world** is built with `sim.new{ arena = built, rules = 2, players, carry = carry_out, seed = stage_seed(...) }`. The new world starts at tick 0.
4. The time spent on the tally never enters the simulation, so it cannot affect determinism.

The chain is proved by a test (§10): replay stage 01 under its header, derive `carry_out`, assert it equals the `carry` in stage 02's header, then run stage 02.

### 6.4 Defeat, restart and the dev selectors

- **Defeat → R:** a new session at the session's entry stage (fresh lives 3, score 0). **F2** (debug): retry the current stage from its entry carry. **F6** (debug): start a fresh session at the next stage in `config/campaign.lua`. **F7** (debug): cycle the fresh-session start level 0–3 and restart. **F8** saves the current stage's recording (header: `rules`, `carry`). Controls are listed in the acceptance document.
- `--stage=N` keeps working: a fresh session at stage N. `--rules=1` runs the legacy G4 rules (no session, no tally), which is also how the legacy smoke pin and legacy goldens are opened.

### 6.5 Dev entry arguments (so any state is reachable in seconds)

`--lives=N`, `--score=N`, `--level=0..3`, `--powerups=kind,kind,...` (the forced kind of the 1st, 2nd, 3rd drop; the others stay random). The first three seed the fresh session's `carry`; the last becomes the world's `item_kinds`. Both are **recorded in the replay header**, so a dev-entry session replays like any other. They exist so the native session can reach "19,800 points", "one life left" and "every power-up" without playing for an hour.

## 7. Replay compatibility and migration

### 7.1 Header

| Field | Meaning |
|---|---|
| `rules` | optional; absent means 1. Values 1 or 2. Arena replays must not carry it. `rules = 2` requires `stage` |
| `carry` | optional, `rules = 2` only: `{ [slot] = { lives, score, level, kills, pickups } }` for each participating slot. Absent means a fresh session. Validated: lives 0–`max_lives`, score 0–`score_max`, level 0–3, non-negative integers. Mutually exclusive with `player_level` (the carry level wins; both present is an error) |
| `item_kinds` | optional, `rules = 2` only: the forced kinds of the first drops |
| `stage_id` | unchanged: it identifies content and player count, not rules |

The replay `format` stays 1: the change is additive. A stage replay with `rules = 1` must not contain `carry` or `item_kinds`. The runner, `update_goldens` and `new_recording` pass `rules` through; `session_recorder` and F8 snapshots carry the new fields.

### 7.2 Compatibility strategy (D1)

1. **Legacy profile.** Every replay without `rules` runs as `rules = 1`, with G4 behaviour. G5 does not edit any G1–G4 code path except behind `w.prog`.
2. **Zero-diff fixtures.** The 11 goldens are not regenerated or touched. They stay valid because:
   - their checkpoints depend only on `rules = 1` behaviour, which a frozen-checkpoint test (`tests/sim/g4_frozen_checkpoints.lua`, taken from `00ca8a3`, complementing the existing G1/G3 frozen files) compares against on every run;
   - their `tuning_id` stays `26a231f3` because the tuning id becomes **per profile**: `tuning.id(values, version, rules)` hashes the canonical form of exactly the G1–G4 key set for `rules = 1` (the same bytes as today, so the same id) and all keys for `rules = 2`. A change to any value a legacy replay depends on still changes its id, and the new G5 keys cannot, because `rules = 1` never reads them (proved by a test that overwrites every G5 key with garbage and replays the legacy goldens, and by a mutation).
3. **New goldens** for `rules = 2` are authored with a new generator (`tools/gen_g5_replay_inputs.lua`) and checkpointed by `tools/update_goldens.lua`, which learns `rules` and the per-profile id.
4. **Smoke.** The four existing pins are unchanged; the stage 01 pin runs with `--rules=1`. A fifth pin (stage 01, rules 2) is new.
5. **Migration.** There is none to perform: old recordings (including F8 files from G4 builds) are rules-1 replays forever. A recording made by a G5 build carries `rules = 2`. Policy: a merged rules number is immutable; behaviour changes after G5 become a new rules number (G6 → 3).
6. **Existing app/tool tests** that exercise legacy stage behaviour pass `ctx.rules = 1` / `rules = 1` explicitly; none is weakened. The sim default of 1 means the sim, replay and golden tests need no edit at all.

**Fallback if you prefer the G2/G4 precedent:** keep one tuning id, regenerate all 11 goldens' `tuning_id` only, and assert byte-identical checkpoints against the frozen files. It works, but it touches every golden for every future G5 tuning edit, which is the churn the per-profile id avoids.

## 8. Presentation and app

### 8.1 HUD (real values; extends the G3 layout test, does not loosen it)

In a rules-2 stage the preview-only widgets become live, and the arena-only counters are replaced:
- per player plate: **score** (6 digits, `num` face), **lives** (life icons and `xN`), the live **upgrade stars** and level (already live), an active-effect row (helmet icon plus a bar of `shield`, derived from the tick counter), and **kills** by archetype (four small counts). `OUT` replaces the portrait status of an eliminated player.
- stage plate: stage number and name, and global effect indicators: a **clock** bar and a **shovel** bar that flashes in its last 180 ticks.
- the right plate keeps the G4 enemy reserve and counts.
- Arena mode and `--rules=1` stages keep their present HUD (including the preview option). Text draws are glyph by glyph today; the plan batches new text through the existing autobatching and measures it (§12), because the HUD already costs about 30 draw calls of the 100 budget.

### 8.2 Overlays

- **Tally** (victory): per player, four archetype rows (the existing 24 px unit sprites, kills, points) and the stage and total scores; Grenade kills appear as a separate "0 pts" line; `STAGE CLEAR`.
- **Game over** (reason shown), final scores and the stage reached; `R` restarts.
- **Campaign complete** (provisional, after stage 02).
- All three reuse `ui/text` and are drawn after the post blit, like the G4 result overlay.

### 8.3 New art: one new atlas, frozen atlases untouched

A new `items` atlas (source `art/src/items.lua`, generator `tools/lib/artgen/items.lua`, built by the existing `love tools/build_sprites`), registered in `art/src/atlases.lua` and `tools/lib/lovepkg.lua`:
- **power-up icons**: 6 × 20 × 20 px on a beveled red plate with 2 pulse frames (ART_DIRECTION §3, §2.2: red is reserved for power-ups and carriers; plate silhouette follows the HQ plinth's octagonal language; highest value contrast on screen, 1 px dark outline);
- **shield overlay**: 24 × 24, 3 frames, neutral cool palette (never P1 gold or P2 teal);
- **HUD effect icons**: helmet, clock, shovel at 9 × 9 (life and star icons already exist in the frozen `ui` atlas).
- All colours come from the 48-colour master palette. Original designs drawn from scratch; no reference sprite is traced. Each file gets a `manifest.lua` and `PROVENANCE.md` entry; `artrules.lua` gains a `powerup` class (outline, contrast against the ground ramp, palette, reserved-hue allowance for the power-up red).

### 8.4 Derived feedback (no new art)

- **Carrier flash.** Derived at run time from the frozen units atlas by the existing `skin_flash` mechanism with new palette ramps (red ↔ white). Flash modes (ART_DIRECTION §2.6): `full` red/white pulse; `reduced` red ↔ crimson, no white; `off` a steady red accent, because carrier identification is essential gameplay feedback. Phase = sim tick modulo the period. The derived images are built up front at stage load with the existing skin flashes.
- **Clock tint.** The same mechanism with an `ice` ramp over frozen enemies (`ice2`, `ice3`, steel tones).
- **Shovel warning.** The enclosure blocks alternate between the steel and brick looks of the existing terrain atlas in the last 180 ticks (an animated overlay in the terrain view's animated layer, not a cache rebuild).
- **Grenade.** One field-wide flash of at most 6 ticks (`full`), a dimmer one (`reduced`), none (`off`); the explosions come from the per-enemy `tank_destroyed` events.
- **Fortify / restore** redraw the 32 cells through `terrain_changed` → `terrain_plan.dirty` (steel flag set, since blocks are 2 × 2 aligned) → partial redraw; the stale-cache recovery stays as the safety net and must not fire (a test asserts `recovered = 0`).
- **Pickup** is drawn above the forest canopy, so a power-up is never hidden; it gets one light stamp and one emissive stamp from the existing stamp atlas.

### 8.5 App state

`src/app/states/arena.lua` hosts the session (§6) and its phases; the 1P P2-neutral frame rule, F-keys and recorders keep their G4 meaning where §6.4 does not change them. Presentation advances per tick from events, reads the world and never writes it; every animation phase derives from `world.tick` or an authoritative counter. `tests/app/presentation_purity_spec.lua` and `cadence_spec.lua` are extended over the new goldens.

### 8.6 Shaders

No new GLSL: tints are palette-pure derived sprites and the flashes are CPU overlays. If review finds a need for a shader change, it goes to the owner and to Fable 5.2 first.

## 9. Stage transitions and the restart hitch

**Measurement (sandbox, LuaJIT, warm, 50-run means):** `level.load_stage` 0.67 ms, `level.stage_id` 0.03 ms, `sim.new` 0.02 ms, `sim.hash` 0.03 ms, `fx.new` 0.05 ms, `recorder.new` 0.002 ms; a full GC of the small harness heap 0.06 ms (not representative of the in-game heap). The pure-Lua part of `state:start()` is under 1 ms. The native restarts cost 35–57 ms of *update* (G4_PLAN §19.1, §20.1), so the hitch is **not** in the simulation or in the state constructors. Candidates: cold JIT traces after a restart, GC pacing after the old world becomes garbage, first-use LÖVE work (file read, image data), or the presentation's first terrain-cache rebuild if it lands in an update.

**Assessment.** The stage transition does not fix it by itself, but it is the natural place to hide and fix it: every victory, defeat and campaign end now passes through an overlay that lasts at least 90 ticks (1.5 s), during which the successor can be built in slices.

**Proposal (bounded, no infrastructure rewrite):**
1. **Attribute first.** Split `state:start()` into named phases and add an opt-in timing log (`--restart-profile`, presentation and app only, no gameplay change). Validate the instrumentation in the sandbox; read the real numbers from the single native session's stage restarts (no separate run).
2. **Prepare the successor behind the overlay.** On the outcome tick, the app state starts building the successor world and presentation across the overlay's ticks (one slice per tick: read and parse, world, presentation state, derived flash images, terrain canvas warm-up draw), and the continue input only swaps the pointer. Only if step 1 shows the cost is divisible; if it shows GC or JIT, the slices instead budget `collectgarbage("step")` during the overlay.
3. The **benchmark** restart (C6) stays immediate by design, so the soak's restart outliers remain a known artefact of the benchmark and are not counted as a regression; if the owner wants the soak to reflect play, the benchmark can adopt the same prepared restart (about 10 terminal ticks per restart, 0.3 % of ticks, inside the 1 % structural limit).
4. Mid-play F2/F6/F7 restarts (debug keys) are not hidden.

**Expectation.** Player-facing stage changes (victory → next stage, defeat → R) stop showing the hitch if it is divisible; the owner's single session confirms it. No promise beyond that, and no other infrastructure is reopened.

## 10. Tests and validation: they must prove the game works

All sim tests drive `sim.step` with InputFrames and assert observable outcomes, with every invariant checked each tick (the G4 `stage_helpers` loop is extended with the G5 invariants). Test-only construction uses public functions (`powerups.place(w, kind, x, y)`, `world.new{ carry, item_kinds }`), never a back door.

| Area | Spec (new unless noted) | Proves |
|---|---|---|
| Life exhaustion, deferred respawns | `tests/sim/lives_spec.lua` | 3 lives = 2 respawns; the 60-tick delay; deferral while the spawn is occupied; level reset at the hit; shield 180 boundary (179/180/181); a hit while shielded is absorbed; last life → `players_out` defeat in the same tick; HQ reason wins; defeat beats the clear delay; 2P continues while one player lives; an out player stays out |
| Scoring and attribution | `tests/sim/score_spec.lua` | 100/200/300/400/500; grenade kills 0; kills by a dead shooter's bullet score; same-sub-step double hit scores the first bullet only; two kills in one tick in tank order; kill-before-death; threshold crossing at 20,000 for 1P and 2P independently; no life when out or at the cap; threshold still advances; score cap; tally equals the gain |
| Carriers and placement | `tests/sim/carrier_spec.lua` | positions 4/11/18 only (all three archetype kinds incl. Armor); first effective hit drops once; enemy bullet hit drops nothing; replace and remove rules; no-location → no draw and a spent drop; candidates (brick passable, steel/water not, HQ and enclosure excluded); 0 or 2 item draws; AI draws unchanged by drops |
| Six power-ups | `tests/sim/powerup_spec.lua` | each effect; star cap at 3 and each of levels 0–3 changing bullet limit, speed and steel breaking; helmet/clock/shovel durations at D−1, D, D+1; refresh not stack; tank cap; both players on one power-up; pickup-first ordering; frozen enemies (no draws, still hittable, spawning continues, bullets in flight); grenade with pending marker and last enemy |
| Shovel safety | `tests/sim/shovel_spec.lua` | exact 32 cells; fortify, expiry restore to fresh brick (incl. pre-destroyed); a tank in a gap defers its block only; deferred retry; refresh; star-3 breaks the steel then restore; bullet inside a converting block is not lost or tunnelled; invariant 9 amended (illegal change rejected, legal accepted); no tank in a solid cell |
| Campaign and carry | `tests/sim/campaign_spec.lua`, `tests/app/campaign_flow_spec.lua` | carry contents and resets; out player stays out; `stage_seed` independence of the path; the chain test (stage 01 replay → `carry_out` = stage 02 header → run); last stage → complete; defeat → R; dev selectors; `--lives/--score/--level/--powerups` recorded and replayable |
| Replay and hash | `tests/sim/rules_compat_spec.lua`, `tests/sim/g5_replay_spec.lua` | legacy goldens verify under frozen checkpoints and their original `tuning_id`; G5 keys never read under rules 1; every hashed G5 field changes the hash; same seed in two LuaJIT processes; different seeds diverge; replay rejection cases (`rules` on an arena, `carry` under rules 1, bad carry, `carry` with `player_level`) |
| Presentation purity, refresh independence | extended `presentation_purity_spec`, `cadence_spec` | the new goldens at 60–240 Hz, jitter and stalls give the same hash every tick; presentation never changes world, RNG or events; new sprite draws are integer-positioned; terrain cache `recovered = 0` across fortify and restore |
| Art and assets | `tests/tools/art_pipeline_spec`, `assets_spec`, `make art-check` | the `items` atlas rebuilds identically; palette, outline and contrast rules; frozen hashes of the four old atlases unchanged; manifest and provenance entries |
| HUD | extended `tests/ui/hud_spec` | live score, lives, OUT, effect bars; the layout and contrast checks of G3 still pass |
| Fuzz | `tools/g4_fuzz.lua` gains `--rules=2` | gate tier: stages 01 and 02 × 1P and 2P × 2 seeds × 3,000 ticks with all invariants every tick; extended tier (sandbox evidence only): 32 seeds × 18,000 ticks. Liveness by targeted scenarios, never by requiring a bot to win |
| Mutations | `tools/g5_mutations.sh` (~40 single edits, each must be detected) | e.g. pickup after movement, timer off by one, shield not absorbing, carrier at 3/10/17, drop on grenade, replace vs ignore, item RNG shared with the AI, scoring order, threshold `>` vs `≥`, life cap, level reset at respawn, shovel restoring destroyed bricks only, shovel ignoring tanks, enclosure missing a block, `terrain_violations` accepting everything, defeat reason precedence, per-profile tuning id leaking G5 keys, hash omissions, carry dropping `level`, session seed depending on position |

**Goldens (new, `rules = 2`):** `stage01_g5_clear` (2P: a death and respawn, carrier drops, pickups, victory), `stage02_g5_defeat` (1P: lives exhausted), and `stage02_g5_carry` (stage 02 entered with the `carry_out` of the first, for the chain). The bot inputs are generated deterministically; the generator records which pickups occurred. The six power-ups are proved by scenarios, not by golden luck.

**Smoke and render-check:** four pins unchanged; `stage01` legacy pinned with `--rules=1`; a new rules-2 pin; render-check adds the rules-2 golden, fortify/restore partial redraw and a worst-case frame (two shields, a power-up, shovel steel, frozen tint, three carriers, a full HUD) whose draw calls and canvas switches are counted against the budgets (§12).

**Validation is one consolidated sandbox gate:** during development only focused `busted` specs run; once, at the end: `make check` (fmt-check, lint, test, validate, art-check, smoke, render-check, shader-check, hidpi-sim) plus the extended fuzz tier and the mutation script, one evidence package `docs/evidence/G5.md`. Sandbox evidence (Linux, Xvfb, software GL) stays separate from native evidence and is never presented as native.

## 11. Native acceptance (one concise gameplay session)

`docs/acceptance/G5-macos.md`, run once at the reviewed HEAD, about 20 minutes, the owner playing:
1. **Lives and respawn:** lose a life (shield on respawn, upgrade reset, HUD), lose them all (1P game over, 2P continues with one player).
2. **Scoring:** kill each archetype, take a power-up, watch the HUD; start with `--score=19800` and cross 20,000 for an extra life.
3. **Carriers and the six power-ups:** `--powerups=helmet,shovel,clock` then `--powerups=grenade,star,tank` in 2P: carrier flash readability, pickup readability, each effect, the shovel warning and restoration, the clock tint.
4. **Campaign:** clear stage 01 into stage 02 with lives, score and upgrades kept, then the tally, the game-over and the campaign-complete overlays.
5. **Presentation judgement** on a real display: icons, shield, carrier flash in all three flash modes, tally.
6. One line each: restart feel (the hitch, §9) and anything that looked wrong, with an F8 recording.

**Not required:** a repeated native gate, a soak, a 1440p run or gamepad testing. If the owner wants an optional 60-second `--perf` preflight at the end of the session, the runner is unchanged. The open release risks (§15) are tracked, not gated.

## 12. Performance posture

- **Budgets** stay as in G4 (G4's D-R1 exception does not apply): draw submission p95 ≤ 4 ms, draw calls ≤ 100, canvas switches ≤ 12, no new canvas or pass.
- **Main risk: draw calls.** The native peak was 81 of 100 with the HUD about 30 calls. Added: a power-up (1), shield overlays (≤ 2), carrier-tinted enemies (same call count, different texture: up to 3 extra batches), the HUD (score digits, icons, bars). Mitigations: the new HUD text goes through batched sprites, carrier and clock tints share one derived image per sprite, shield overlays join the items atlas batch, stamps go into the existing stamp atlas.
- **Structural proof in the sandbox:** the worst-case frame of §10 counts draw calls and canvas switches; a deterministic `stage02-2p` rules-2 workload (the bot also collects power-ups in line of sight) provides coverage counters (pickups, kinds, shield time). Native timing is judged only if the owner chooses to run the optional preflight.
- Presentation work per tick allocates nothing new (pools and derived images are built at stage load).

## 13. Owner decisions

| # | Decision | Recommended default |
|---|---|---|
| D1 | **Replay compatibility** (§4.1, §7): a `rules` profile; legacy G4 behaviour frozen as `rules = 1`; all 11 goldens untouched; per-profile tuning id. (Alternative: one tuning id and a `tuning_id`-only regeneration of all 11 goldens, §7.2.) | Approve the profile and zero-diff fixtures |
| D2 | **Lives, shield and elimination** (§5.2, §5.3): 3 lives including the current (cap 9), 2 respawns; level resets at the hit; shield 180 at stage start and at respawn; an out player stays out for the campaign; defeat by `players_out` has the same precedence as the HQ over victory; score cap 999,999; extra life every 20,000 per player. Initial UNV durations: helmet 600, clock 600, shovel 1200 + 180 warning, tuned in the native session | Approve |
| D3 | **Power-up drops** (§5.4, §5.5): uniform kind from a separate seeded item stream; a drop replaces the uncollected power-up; a carrier's placement removes it; no timeout; grenade-killed carriers drop nothing; placement on tiles reachable with brick passable (HQ and enclosure excluded, forest and ice allowed, drawn above the canopy); no valid tile means a lost drop; repeated pickups refresh, never stack | Approve |
| D4 | **Shovel and invariant 9** (§5.6): the 8-block, 32-cell enclosure; whole-block conversion; a block waits while a tank overlaps it; bullets never defer; every block restored to fresh brick at expiry; the amended invariant text | Approve |
| D5 | **Campaign foundation scope** (§6): session and carry; per-stage replays with a `carry` header; `config/campaign.lua`; tally, game-over and provisional campaign-complete overlays; debug keys F2/F6/F7 and dev entry arguments; everything else stays in G7/G8 | Approve |
| D6 | **Art** (§8.3, §8.4): a new `items` atlas, the four frozen atlases untouched, carrier and clock tints derived at run time; no separate art round, the icons are judged in the single native session with a bounded fix pass | Approve (alternative: one screenshot review before native) |
| D7 | **ROADMAP G5 "difficulty curve"**: not in this brief; defer to G7 balancing and keep the G4 spawn-interval formula | Approve and amend the roadmap row |

The restart-hitch approach (§9) is an assessment with a bounded proposal, not a decision; say if you want it dropped from G5.

## 14. Work order, complexity and risks

### 14.1 Work packages

| WP | Content | Model | Size |
|---|---|---|---|
| 0 | Contract commit (§17) on approval | Sonnet | S |
| 1 | `rules` profile, tuning keys and per-profile id, replay header, legacy proof (frozen checkpoints, mutation) | Sonnet, **Opus review** | M |
| 2 | Lives, shield, elimination, defeat reasons; scoring, extra lives, tally | Sonnet | L |
| 3 | Carriers, item stream, placement, drops; the six power-ups and timers; pickup phase | Sonnet | L |
| 4 | Shovel and invariant 9 amendment | Sonnet, **Opus review** | M |
| 5 | Campaign session, carry, seeds, chain test; app phases and dev entry | Sonnet | M |
| 6 | `items` art, derived tints, effects, HUD, overlays, items view | Sonnet | L |
| 7 | Goldens, fuzz, mutations, smoke pins, render-check, worst-case frame, workload | Sonnet | M |
| 8 | Restart-hitch attribution and staged preparation (§9) | Sonnet | S–M |
| 9 | Gate, evidence, Draft PR; independent review (Opus) and one fix pass | Opus review | M |

WP1 and WP4 decide the invariants, so they are reviewed by Opus before WP2/WP3 build on them; the others only at the independent review.

### 14.2 Complexity estimate

About 1.3 × G4: roughly 1,800–2,300 lines of new `src` (simulation about 900, campaign and app about 400, presentation and HUD about 700), about 2,500 lines of tests and tools, about 18 new sprite frames (6 icons × 2 plate frames, 3 shield frames, 3 HUD icons), and about 40 mutations. The simulation is the cheaper half because most seams already exist (events, per-tick presentation, hash extension rule, replay header, derived sprites); the expensive parts are the exact-boundary tests and the HUD.

### 14.3 Risks

| Risk | Mitigation |
|---|---|
| Legacy behaviour drifts under the `w.prog` guards | frozen checkpoints for all 11 goldens, the garbage-keys test, a "G5 hooks removed" mutation, zero-diff check of `tests/fixtures/replays/` in the evidence |
| Draw-call budget (§12) | measured in the sandbox before native; the mitigation list; a bounded fix pass |
| Invariant 4 under level reset | the `cap` check and its own scenario (die at level 3 with two bullets in flight, respawn, fire) |
| Shovel edge cases (tanks, bullets, refresh) | the matrix in §5.8, a dedicated spec and mutations; invariant checked each tick in fuzz |
| Exact timer boundaries read as off by one | one documented table (§5.5), tested at D−1, D, D+1 for each source |
| App tests that assume G4 behaviour | pass `rules = 1` explicitly; the sim default of 1 protects everything else |
| Art quality of six new icons from the AI pipeline | judged natively with a bounded fix pass; owner can commission later (ART_DIRECTION §7) |
| Hitch not divisible | measured first; the transition still ships without the staging |
| Forced `item_kinds` or dev args misused as cheats | recorded in the replay header, never in a shipped default, listed as dev options |

## 15. Release risks carried from G4 (status)

| Risk | G5 treatment |
|---|---|
| 1440p native performance validation | Open. G5 only adds the structural draw-call proof (§12); the validation stays pre-release (G9) |
| Frame-pacing investigation | Open, untouched |
| N3 benchmark display selection | Open, untouched (no runner change in G5) |
| Stage-restart hitch (D-R3) | Assessed in §9; attribute first, stage only if divisible; confirmed in the one native session |
| Presentation interpolation (D-R4) | Deferred to G8, untouched |
| Five-tick catch-up limit (D-R2) | Unchanged |

## 16. Documentation to produce with the implementation

`docs/evidence/G5.md` (sandbox evidence and the mutation, fuzz and gate results, kept separate from native), `docs/acceptance/G5-macos.md` (§11), `tools/g5_mutations.sh`, asset manifest and PROVENANCE entries, README controls and dev arguments.

## 17. Contract amendments committed on approval (not yet)

- **GAME_DESIGN:** §4.5 (placement, replacement, durations, refresh, grenade and carrier rules), §4.6 (lives, shield, elimination, scoring, extra lives, defeat reasons), §6 and Q10 note (campaign session), §8 (event catalogue of §5.7), §9 (Q-answers recorded), §10 (invariants 4, 5, 9 amended; 11–13 added; the sentence "The G5 shovel will amend this invariant" resolved).
- **TECHNICAL_DESIGN:** §5 (the G5 tick order of §5.1, hash tags 131, 141, 301, the item stream, `rules`), §6 (shield and shovel contact rules), §7 (replay header `rules`, `carry`, `item_kinds`, per-profile tuning id), §9 (`config/campaign.lua`, the enclosure single source), §10 (new test rows).
- **ROADMAP:** the G5 row (the "difficulty curve" amendment, D7).
- **ART_DIRECTION:** §3 power-up spec confirmed; §6 effects list items marked as built.

## Appendix A — Tuning keys (`config/tuning.lua`, all integers; the `rules = 1` key set is frozen)

| Key | Value | Provenance | Meaning |
|---|---|---|---|
| `start_lives` | 3 | CC | lives at campaign start, including the one in play |
| `max_lives` | 9 | UNV | cap |
| `spawn_shield_ticks` | 180 | UNV (§4.6: 3 s) | shield at stage start and respawn |
| `score_kill` | {100, 200, 300, 400} | CC | basic, fast, power, armor |
| `score_powerup` | 500 | DOC | pickup |
| `extra_life_score` | 20000 | UNV (Q8) | extra life every N points |
| `score_max` | 999999 | UNV | HUD digits |
| `helmet_ticks` | 600 | UNV | 10 s |
| `clock_ticks` | 600 | UNV | 10 s |
| `shovel_ticks` | 1200 | UNV | 20 s |
| `shovel_warning_ticks` | 180 | UNV | final 3 s |

Contract constants (code, not tuning): `CARRIER_ROSTER = {4, 11, 18}` (DOC), the six kinds and their order and codes, `STAR_MAX = 3`, the enclosure blocks, the item-stream seed mix.

## Appendix B — Replay header examples

```lua
-- legacy (unchanged): no rules, behaves as rules 1
{ format = 1, stage = 1, players = 2, stage_id = "…", seed = 1, tuning_id = "26a231f3", … }

-- G5, fresh session at stage 01
{ format = 1, rules = 2, stage = 1, players = 2, stage_id = "…", seed = <stage_seed>,
  tuning_id = "<rules-2 id>", item_kinds = { "helmet", "shovel" }, … }

-- G5, stage 02 entered from stage 01
{ format = 1, rules = 2, stage = 2, players = 2, stage_id = "…", seed = <stage_seed>,
  carry = { [1] = { lives = 2, score = 3400, level = 1, kills = { 12, 4, 1, 0 }, pickups = 2 },
            [2] = { lives = 3, score = 2100, level = 0, kills = { 8, 3, 1, 0 }, pickups = 1 } }, … }
```
