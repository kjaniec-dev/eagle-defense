# G5 — Progression and power-ups: implementation plan (v3, FINAL: approved with clarifications F1–F5)

Status: **v3 (2026-12-10): FINAL PLAN REVIEW APPROVED WITH CLARIFICATIONS by the owner at `b46e7b29345d9156cbaae33513cab992959aa5e2` (G4 baseline `00ca8a3bf9bcc48341e756ff69e56f3822be9f32`). Implementation is authorised on `g5/progression-powerups`.** **Implemented 2026-12-10/11 (Draft PR; sandbox evidence `docs/evidence/G5.md`); independent review and one fix pass done; **owner gameplay acceptance APPROVED 2026-12-11 at `84726035c3b2dd2c1941106c9efde4d20198e777` (result record: `docs/acceptance/G5-macos.md`, `docs/evidence/G5.md` §11); merged on explicit owner authorisation as PR #8 (squash) `6bfb3d8704379546cd27891d191a36aaa612b5b9` on 2026-12-11; G5 closed.** Implementation findings are tagged `[implementation finding]` in the sections they affect.** D1–D7 are fully approved (D3 and D4 included); the clarifications F1–F5 and the Hardware Independence Policy are recorded in §0.2 and applied in place in the sections they affect. The contract amendments of §17 are committed to GAME_DESIGN, TECHNICAL_DESIGN and ROADMAP before any gameplay code.

History: v1 proposed 2026-12-09 (`ced8024`); v2 adds §0.1 and the clarifications in §3, §4.1, §5.2, §5.5, §5.6, §6, §7, §8, §10–§15; v3 (2026-12-10, final approval) adds §0.2 and applies F1–F5 (marked **[F1]** … **[F5]** where they change a section).

Base: `main` at `00ca8a3bf9bcc48341e756ff69e56f3822be9f32` (G4 squash-merged from PR #6). Plan branch `g5/plan`, reviewed through a **documentation-only Draft PR** (new in v2, so the complete plan can be reviewed independently; it is not merged without explicit owner authorisation). Implementation branch: `g5/progression-powerups`, created from the exact reviewed planning tree (history preserved); its Draft PR supersedes the documentation-only Draft PR #7, and the plan is **not** merged separately.

Workflow: **Product First / Fast Track**: plan → preliminary owner review (done) → final plan review and approval (done) → autonomous implementation → one consolidated sandbox gate (extended fuzz, mutations, evidence package) → Draft PR → one consolidated independent review (ChatGPT) and one fix pass → **one concise native gameplay session** → owner acceptance → merge only on explicit authorisation. Native testing is **not** required before the independent implementation review. One consolidated art review (§8.7) instead of art rounds, no intermediate gates, no mandatory repeated native gates or soaks.

Models (final): **Sonnet is the primary developer for WP0–WP9**. There are no separate Opus review gates for WP1 or WP4: focused tests and autonomous implementation; Opus is used only if a genuinely difficult technical blocker requires it. The consolidated independent review is performed by ChatGPT. No shader work is planned, so Fable 5.2 is not needed (§8.6).

Sources read: GAME_DESIGN §4.5, §4.6, §5, §8, §9 (Q7, Q8, Q10), §10; TECHNICAL_DESIGN §5, §6, §7, §9, §10; ROADMAP; AGENTS.md; CLAUDE.md; G4_PLAN (§15 contracts, §16–§20); and the code: `src/sim/{sim,world,stage,bullets,hq,ai,move,replay,level,tuning,destruction}.lua`, `src/app/states/arena.lua`, `src/render/{presentation,skin_flash,terrain_view,terrain_plan}.lua`, `src/ui/hud.lua`, the art pipeline and the replay tooling.

## 0. Summary for the owner

G5 adds, on top of the G4 stage loop: three lives per player with finite respawns and spawn protection; kill and pickup scoring with extra lives; three power-up carriers per stage and the six Battle City power-ups (no Gun, no Ship); and the minimum campaign session needed to carry lives, scores and upgrades from stage 01 to stage 02 (and to the 48 stages G7 adds).

Three design moves carry most of the risk (all accepted in the preliminary review, §0.1; D3/D4 in principle):

1. **A `rules` profile in the replay header (D1).** G5 changes campaign behaviour for the same inputs (lives end games, power-ups consume RNG, carriers appear), so the two G4 stage goldens cannot keep their checkpoints under G5 rules. Instead of regenerating them, a replay without `rules` keeps running under the **legacy G4 rules (`rules = 1`)**, which G5 leaves byte-for-byte intact; new recordings carry `rules = 2`. All 11 existing goldens stay **untouched files** (zero diff), their checkpoints are re-asserted against frozen copies, and even their `tuning_id` does not change (a per-profile tuning id, §7.2). This is a stronger guarantee than the G2/G4 "`tuning_id`-only regeneration" precedent, which the owner did not choose (§7.2).
2. **The shovel amends invariant 9 (D4).** The 32 cells of the HQ enclosure may change to steel and back to fresh brick, only as whole half-tile blocks, only by the shovel phase, and never under a tank (the block waits). Bullets never defer a conversion.
3. **Timer, RNG and ordering contracts are exact (§5).** Power-up pickups run **first in the tick**, so every timed effect is observed by exactly its duration in ticks; power-up placement uses its own seeded RNG stream, so AI behaviour never depends on drop timing.

The stage transition work does **not by itself** remove the restart hitch (the pure-Lua part of a restart measures under 1 ms), but it gives the hitch a natural hiding place and a measurement point. §9 proposes attributing it first and staging the preparation only if the data says it is divisible.

Scope decision D7 (approved): the ROADMAP G5 row listed "difficulty curve", which is not in the G5 brief. The curve moves to G7 balancing; the G4 spawn-interval formula and all accepted G4 tuning stay.

## 0.1 Owner review record (2026-12-10)

**Decisions**

| # | Outcome | Recorded as | Where |
|---|---|---|---|
| D1 | APPROVED | versioned rules profiles; all 11 goldens preserved byte-for-byte, tuning IDs included | §4.1, §7 |
| D2 | APPROVED | three lives, 180-tick spawn protection, `players_out` defeat precedence | §5.2 |
| D3 | APPROVED in principle | deterministic carrier drops, independent power-up RNG | §5.4, §5.5; final approval at the plan review |
| D4 | APPROVED in principle | shovel restoration and the explicit amendment of the terrain invariant | §5.6; final approval at the plan review |
| D5 | APPROVED | minimal campaign progression foundation on the two existing stages | §6 |
| D6 | APPROVED | new `items` atlas; the four frozen atlases unchanged | §8.3 |
| D7 | APPROVED | difficulty curve deferred to G7; G4 spawn-interval formula and accepted tuning retained | §2, ROADMAP |

**Required clarifications**

| # | Subject | Addressed in | What changed in v2 |
|---|---|---|---|
| C1 | Legacy rules | §3, §4.1, §7.2, §10 | `rules = 1` preserves semantics, tuning, RNG order, hashes, events and replay behaviour (not just the id); one engine with guarded seams; a rules registry rejects unknown profiles everywhere |
| C2 | Pickup and timers | §5.5.1–§5.5.5, §5.8 | the exact collection moment, simultaneous and repeated pickups, spawns during Clock, a boundary table with worked tick numbers |
| C3 | Shovel safety | §5.6 | authoritative cells, a one-state-per-block machine (no queue, so no stale operation), expiry with pending steel, bullets, terrain-cache invalidation, a no-trap guarantee and a level-validator rule |
| C4 | Bullets after death | §5.2.1 | ownership by slot, the limit applies to the current level, attribution unchanged |
| C5 | Campaign and replay | §6.1, §6.4, §7.1 | F8 records **one stage**; every stage header carries the full entry state; no session file |
| C6 | Presentation | §8.7 | one consolidated art review for all new visuals; atlas bytes and N2 batching preserved |
| C7 | Native acceptance, performance | §11, §12, §15 | the Hardware Independence Policy applies; one native session; nothing from G4 reopened |

**Corrections and new decisions made while resolving the clarifications.** These go beyond transcription, so the final review should look at them first:
1. *(correction)* v1 said shovel conversions "happen after the bullet phase". A pickup fortifies in phase 1, **before** the bullet phase; only retries and expiry run after it. §5.6.6 states the real ordering and its consequences.
2. *(new, small)* `capped` becomes **stage-scoped** (reset at stage entry), because it cannot be carried and the score identity is per stage anyway (§4.3, §5.9).
3. *(new, UNV)* A block still `wait_steel` at expiry is restored like every other block (fresh brick), so every shovel ends with a fully restored enclosure (§5.6.4).
4. *(new)* A **level-validator rule** (§5.6.8) guarantees that closing the enclosure never disconnects the map; both stages are checked in WP4.
5. *(new)* `src/sim/rules.lua` (a registry) and a frozen **event-stream** digest for the legacy goldens, in addition to the frozen checkpoints (§4.1, §7.2).
6. *(new, UNV)* A repeated Shovel pickup **repairs** steel a star-3 player shot open (fortify is total and idempotent, §5.6.3); v1 re-fortified only blocks that were not steel. (Only a star-3 player can open steel.)

## 0.2 Final owner approval record (2026-12-10) and clarifications F1–F5

**Decision.** FINAL PLAN REVIEW: APPROVED WITH CLARIFICATIONS. Reviewed: this plan v2, Draft PR #7, HEAD `b46e7b29345d9156cbaae33513cab992959aa5e2`, G4 baseline `00ca8a3bf9bcc48341e756ff69e56f3822be9f32`. D1–D7 are fully APPROVED, **including D3 and D4**. Also approved: repeated Shovel repairs damaged steel; pending steel blocks restore to fresh brick on expiry; fortify before the bullet phase; V-S level validation (corrected by F2); frozen legacy RNG checkpoints and event-stream digests; the stage-scoped capped flag. **The accepted G4 difficulty and tuning are retained; the difficulty curve belongs to G7.**

| # | Subject | Final contract | Applied in |
|---|---|---|---|
| F1 | Bullet invariant | Invariant 4b is corrected. A player may legally fire at level 3 and die later in the same tick, resetting their level to 0 while two bullets survive. The active bullet limit is validated **at the moment of firing**, never against the end-of-tick level. Slot ownership, natural draining and the current-life firing limit stay. A regression scenario fires and dies in the same tick. | §5.2.1, §5.9, §10 |
| F2 | V-S connectivity | A multi-source reachability union does not prove that closing the enclosure preserves connectivity (two disconnected regions may each contain a spawn). V-S validates connectivity **preservation between non-enclosure positions inside the original connected components**. A synthetic counterexample has a spawn on each side of a bridge that becomes blocked. Both existing stages are checked before anything builds on the contract. The free-block conversion guard stays the authoritative runtime overlap guarantee; static validation is not claimed to prove anything about arbitrary dynamic terrain. | §5.6.8, §10, §14 |
| F3 | Authoritative hash | The immutable `item_kinds` configuration is included in the rules-2 hash because it affects future simulation behaviour. It is validated and copied at world construction. A test shows that identical seeds with different forced kinds hash differently. Rules-1 hashes and all 11 legacy fixtures are unchanged. The independent item stream guarantees that drops never draw from the AI stream; it does **not** guarantee identical AI trajectories after gameplay effects change the world, and nothing claims it. | §4.1, §5.4, §5.9, §10 |
| F4 | Presentation and event safety | The Shovel warning never shows solid walls over traversable gaps or pending blocks. Carrier flashes, Clock tints and shields respect the forest-concealment contract in the lighting and emissive passes; power-ups themselves may be visible above the canopy. Full, reduced and off flash modes are respected. A grenade-killed enemy ceases at once to take part in AI, movement, collision and firing, while removal and roster accounting stay deterministic. The four frozen atlases and the N2 stamp batching are preserved. | §5.5.3, §5.8, §8.4, §10 |
| F5 | Restart profiling | Sandbox constructor measurements are not proof of the cause of native stalls. The optional phase instrumentation and the bounded transition-preparation proposal stay. If native measurements are needed, they are collected in the single owner session and an unresolved optimisation is deferred to G8; no further mandatory acceptance cycle. Benchmark restart spikes stay measured and reported, with **no implicit performance waiver or budget exclusion**. | §9, §12 |

**Hardware Independence Policy.** `docs/HARDWARE_INDEPENDENCE.md` records the owner's policy for all milestones and is referenced from AGENTS.md, CLAUDE.md and this plan (§11, §12).

**Workflow (Product First / Fast Track).** Sonnet is the primary developer for WP0–WP9; no separate Opus gates for WP1 or WP4; escalate to Opus only for a genuinely difficult blocker; ChatGPT performs the consolidated independent review. Keep: one simulation engine; rules-1 compatibility with all 11 legacy goldens byte-for-byte unchanged; deterministic rules-2 simulation; original art and the four frozen atlases; all structural performance budgets; the existing G4 release risks open; no G4 reopening and no transfer of its performance exception. Use focused tests during development, then one consolidated final sandbox gate, extended fuzz, mutations and an evidence package. Deliver one consolidated art review sheet and one concise native gameplay checklist, with dev entry arguments to minimise repetitive testing. Stop only for a material contract conflict, a serious unresolved failure or an owner decision outside this authorisation. **Do not merge the implementation. Do not start G6.**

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
| The other 48 stages, environments, balancing and the **difficulty curve** (D7), SFX and music | G7 |
| Menus, player select, pause, persistence, high scores, "continue from stage", polished transitions | G8 |
| Gun and Ship power-ups, enemy pickups (Q1, Q2 stay "No") | not planned |
| Presentation interpolation (D-R4), N3 runner display selection, frame-pacing investigation | G8 / G9 |

## 3. Preserved guarantees

- `src/sim` and `src/core` stay pure; the boundary and render-purity checks stay in `make check`.
- **Fixed 60 Hz, integers only, project RNG only, arrays iterated in order.** No `pairs()` ordering and no wall clock in the simulation; every new field is hashed (§5.9).
- **One simulation engine (C1).** `rules = 1` and `rules = 2` run the same `sim.step`, bullets, stage, AI, movement, destruction and hash code. G5 adds guarded seams, never a second copy of a mechanic (§4.1).
- **Unknown rules profiles are rejected explicitly** in the world, the replay checker, the tuning id and the command line; nothing falls back silently (§4.1).
- **G1–G3 arena behaviour is unchanged.** Arena worlds have no `rules`, no progression state and draw nothing from any RNG; they hash exactly as before.
- **All 11 golden fixtures, the 4 smoke pins and the frozen atlases are preserved as historical baselines (zero diff).** No fixture is regenerated (§7).
- The frozen atlases (`units`, `terrain`, `fx`, `ui`: `frozen_rgba_sha256`) are not edited. New art goes into a **new** atlas (§8.3).
- The N2 stamp atlas optimisation is preserved: new light and emissive stamps are added to the one up-front stamp atlas, so a lighting pass stays one batch.
- Refresh-rate independence (G4_PLAN §19) holds: the presentation advances per tick from events and world state, `draw` only reads, and timers are authoritative sim counters (never wall time). No forced FPS limit, no OS display change.

## 4. Architecture and state changes

### 4.1 The `rules` profile (D1, C1)

`rules` names the version of the campaign rules a world runs under.

**Registry.** `src/sim/rules.lua` (new, pure, about 30 lines): `rules.SUPPORTED = { 1, 2 }`, `rules.DEFAULT = 1`, and `rules.resolve(v)`, which returns `DEFAULT` for `nil`, the value itself for a supported integer, and `nil, "unsupported rules profile <v> (supported: 1, 2)"` for anything else (`0`, `3`, `2.5`, `"2"`, `true`, negative, huge). Every entry point calls it; none re-implements the check:

| Entry point | Unknown profile |
|---|---|
| `world.new{ rules = v }` | `assert` with the message above (the module's existing style) |
| `replay.check` / `replay.run` | `nil, err`, the error names the value and the supported set; a G5 build rejects a future `rules = 3` file |
| `tuning.id(values, version, rules)` | error, never a default id |
| `--rules=N` in `src/app/args.lua` | the usual usage error (`error(msg, 0)`) before any window opens |

There is no fallback, clamp or "closest profile". A header without `rules` is the one defined default (1), not an unknown value.

**Profiles.**
- `rules = 1`: the G4 campaign behaviour, **frozen**. `w.prog` is `nil`. **The sim default is 1**, so every existing caller, test and tool keeps today's behaviour without edits; the live app and new tools pass 2 explicitly.
- `rules = 2`: G5 behaviour. `w.prog` exists and holds all G5 state (§4.3). Only campaign worlds may use it; arenas reject `rules`.
- A released rules number is **immutable**. Within the G5 PR, rules 2 may still change (its own goldens are regenerated with an explicit call-out); after the G5 merge it is frozen like G1–G4, and G6's co-op changes become `rules = 3`.

**What `rules = 1` preserves (C1).** Not the id alone, but every observable of the G4 simulation:

| Observable | Guarantee under `rules = 1` | Proof |
|---|---|---|
| Mechanics | the same phase order, collision, destruction, AI, spawner, HQ and outcome rules | scenario and replay tests, unchanged |
| Tuning | reads only the G1–G4 key set and values; the G5 keys exist in `config/tuning.lua` but are never read | the garbage-keys test: every G5 key overwritten with junk, legacy goldens still verify |
| RNG order | the same draws, in the same order and number; **no item stream is created**, nothing draws from it | frozen RNG-state checkpoints and a draw-count assertion over the legacy goldens |
| State hash | the same bytes at every tick: nothing is appended (§5.9) | the 11 goldens' checkpoints, plus frozen copies |
| Events | the same types, fields and order: no `shielded`, no `shield`, no `score` field, no new event type | a frozen event-stream digest per legacy golden |
| Replay behaviour | a header without `rules` runs as 1; `tuning_id` stays `26a231f3` (§7.2); `run`, `check` and `new_recording` behave as before; legacy F8 files stay valid forever | zero-diff fixtures; the existing replay specs |
| Outcomes and respawn | defeat by HQ only; unlimited respawns at `player_level`; no lives, score, carriers or timers | `rules_compat_spec` |

**One engine, narrow seams.** G5 does not fork `sim.step` or any mechanic. Unchanged mechanics are shared by both profiles. `rules = 2` reaches the engine only through named seams, each a single call guarded by `if w.prog then` (a rules-2 change inside a shared function is a guarded branch in that function, never a second function):

| Seam | Where |
|---|---|
| construction (`w.prog`, carry, shield) | `world.new` |
| pickup (phase 1) | `sim.step` |
| AI, movement and fire gating by the Clock | the three phases |
| shield absorption, drop flag, `kill_slot` | `bullets.hit_tank` |
| awards, drops, lives, timers, shovel upkeep (6.2–6.4) | `sim.step` removals |
| respawn shield and level | respawn phase |
| carrier mark, power-up removal | `stage` spawner |
| `terminal` and the defeat reason | `stage` |
| the hash tail | `world.hash` |

**Review rule for the seams:** with every `w.prog` branch deleted, the diff of `src/sim` against `00ca8a3` is limited to the seam call sites and the new modules; the "G5 hooks removed" mutation (§10) must make rules-2 tests fail while every legacy test still passes.

### 4.2 New and changed modules

| Module | Change | Notes |
|---|---|---|
| `src/sim/rules.lua` (new) | the profile registry and `resolve` (§4.1) | Pure, tiny |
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
      capped } },                             -- the score cap was hit during THIS stage (reset at stage entry)
  powerup  = nil | { id, kind, x, y },        -- at most one (invariant 5)
  next_powerup_id,
  carriers_spawned, drops,                    -- bookkeeping, both <= 3
  rng,                                        -- the item stream (§5.4), own seed
  clock    = 0,                               -- ticks left (0 = inactive)
  shovel   = { left = 0, blocks = { 8 x "idle"|"steel"|"wait_steel"|"wait_brick" } },
  grenaded = {4},                             -- enemies destroyed by grenades this stage
}
item_kinds                 -- immutable copy of the validated forced drop kinds (F3), hashed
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
| 1 | **Pickup** (new, first) | If a power-up exists: the lowest-slot present player whose box overlaps it, **at the positions tick T−1 left**, collects it (§5.5.1). Effects and events apply immediately, in the order of §5.5.2 |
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
- **Bullets outlive their shooter's life** (C4): see §5.2.1. `try_fire` is unchanged; invariant 4 is amended (§5.9).
- **Game over (outcome phase 9):** defeat when the HQ is destroyed (reason `hq_destroyed`) **or** every participating player is out (reason `players_out`). Both beat victory, also on the clear-deadline tick and during the 180-tick delay. If both happen in the same tick the reason is `hq_destroyed`. `stage.terminal` also becomes true when all players are out, so no spawn or respawn runs on the defeat tick.
- **2P continuation:** the stage continues while at least one participating player is not out (alive, or respawn pending). A player who is out stays out for the rest of the stage and the campaign.

#### 5.2.1 Bullets across a player's death (C4)

- **Ownership is by slot, not by life.** A bullet's `owner` is the shooter's slot (player tank ids are their slots, G4_PLAN §15.5) and never changes. Bullets of a destroyed, respawning or eliminated player keep flying and keep their behaviour: they cancel enemy bullets, hit enemies, terrain and the HQ exactly as before. Bullet ids are never reused and a respawn renumbers nothing, so bullet order, and with it every "first bullet in bullet order" rule, stays deterministic.
- **The fire limit is the current life's, checked at the moment of firing (F1).** `try_fire` (unchanged) refuses while `active_count(slot) ≥ bullet_limit(level of the tank firing now)`; the limit that applied is read at the muzzle phase, never from the level a player has at the end of the tick. `active_count` counts **every** live bullet of that slot, whichever life fired it. The new life starts at level 0, so its limit is the level-0 limit, and it cannot fire until the number of its slot's live bullets is *below* that limit. Existing excess bullets are never cancelled; they drain naturally.

  | Situation | Result |
  |---|---|
  | died at level 3 with 2 bullets in flight; respawn at level 0 (limit 1) | cannot fire until both are gone (count 2, then 1, both ≥ 1), fires at count 0 |
  | died at level 3 with 1 bullet in flight; respawn at level 0 | cannot fire until that bullet ends |
  | the same life then collects a Star (level 1) | the limit used by the next muzzle phase is that of level 1 (the pickup runs first) |
  | died at level 0 with 1 bullet in flight; respawn | cannot fire until that bullet ends |
- **Attribution is unchanged.** Score and kill statistics go to `bullet.owner` (§5.3), whether that player is alive, respawning or **out**. An out player's last bullets still score; the extra-life rule then reports `granted = false` (§5.3).
- **Elimination does not erase bullets.** After a player's last life is lost, their bullets continue until they end, unless the stage reaches an outcome (the world then freezes). Bullets are never carried into the next stage.
- **Fire and die in one tick (F1).** A player at level 3 may legally fire a second bullet in phase 4 and be hit in phase 5 of the same tick; phase 6.3 then resets the level to 0 while two of the slot's bullets survive. That state is **legal**: the limit was validated when the bullet left the muzzle. Invariants must not compare the count with the end-of-tick level (§5.9). The slot then drains naturally, and the new life cannot fire until the count is below the level-0 limit. A regression scenario (`lives_spec`) reproduces exactly this tick.
- **`cap` (check only).** Each bullet records the limit that applied when it was fired (`cap = bullet_limit` of the firing tank's level at the muzzle). It is not hashed and does not affect the simulation; it exists for invariant 4 (§5.9) and the scenario tests.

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
  So the AI stream is never drawn from by a drop, and a drop consumes 0 or 2 draws. **[F3]** This guarantees *RNG consumption only*: once a gameplay effect (Grenade, Clock, shield, a kill) changes the world, AI trajectories legitimately diverge. No test or document claims identical AI trajectories across worlds whose drops differ.
- **Placement candidates** (computed at drop time, tiles in row-major order, tile `(tx, ty)` = box `256 × 256` at `(256 tx, 256 ty)`):
  1. the tile's 16 cells contain no tank-blocking terrain **now** (block, brick, steel, water);
  2. the tile does not overlap the HQ box or any of the 8 enclosure blocks (§5.6);
  3. the tile is **reachable**: a 4-neighbour flood fill over tank positions on the 128 u half-tile grid (25 × 25 nodes), starting at the spawn positions of the participating players, where a node is passable if a tank box there overlaps no block, steel, water or HQ. **Brick counts as passable** (it can be shot away); steel and water do not (the same rule as the level validator's reachability, GAME_DESIGN §5). The tile's own node must be reached.
  Forest and ice tiles are valid. Tanks and bullets are ignored. The cost is bounded: at most 625 nodes and 169 tiles per drop, three drops per stage.
- **Enemies cannot collect** (Q2): the pickup phase considers player tanks only.

### 5.5 Power-ups and timers

#### 5.5.1 When a pickup happens (C2)

- **Phase 1 reads the positions tick T−1 left behind.** The pickup is the first phase of tick T. It tests tank boxes as they stand after tick T−1 completed (its movement, respawn and spawner phases included). A player who moves onto a power-up during the movement phase (3) of tick T collects it in phase 1 of tick **T+1**. "Entering the tile" therefore means *overlapping the power-up's box at the end of a tick*; the one-tick (1/60 s) latency is by design. There is no mid-tick or swept test: a unit test asserts that the maximum per-tick tank displacement is smaller than the two box sizes combined, so a tank cannot cross a power-up between two tick boundaries without overlapping it at one.
- **Overlap** is the integer box test of the rest of the simulation; touching edges do not count.
- **A power-up created in phase 6.2 of tick T can first be collected in phase 1 of T+1**, even by a tank already standing on that tile (typically the tank that killed the carrier).
- **Who can collect.** Present, non-out players. A tank that respawns in phase 7 of tick T over a power-up collects it in tick T+1. Spawn-shielded players can collect. Enemy tanks never collect and are not obstacles to collection (Q2).
- **Effects apply to the whole tick.** Because the pickup precedes AI, movement, fire and bullets, a Helmet collected in phase 1 of T already blocks T's bullet phase; a Grenade removes enemies before they act in T; a Star's limit and speed are those the muzzle phase of T sees; a Tank adds its life before any life loss of T (§5.8).
- A power-up removed in phase 1 of T cannot be "replaced" in T; a drop in 6.2 of the same tick creates a new one that exists from T and is collectable from T+1.

#### 5.5.2 Simultaneous pickups and repeated effects (C2)

- **Simultaneous.** If both players overlap the power-up at the start of a tick, the **lowest slot** collects and the other gets nothing. This tie-break exists for determinism; it is not a reference behaviour (UNV, G6 may revisit it with co-op rules). The power-up is removed once, one `powerup_taken` event, one 500-point award, one effect. Because at most one power-up exists, two *different* effects can never be applied in one tick.
- **Order inside one pickup:** the power-up leaves the field; `powerup_taken`; the 500 points (and the extra life they may cause); the effect; the effect's own events.
- **Repeats.** Every collection scores 500, including ones whose effect is a no-op.

| Kind | Repeated or capped pickup |
|---|---|
| Star | per player; at level 3 it is consumed and scores, `changed = false` |
| Helmet | per player; `shield ← max(shield, helmet_ticks)`: refreshes to the full value, never shortens a longer shield, never adds |
| Clock | one global counter; **any** player's pickup refreshes it to the full value; never extends beyond one duration |
| Shovel | refreshes `left` to the full value and re-fortifies every block unless a tank stands on it (§5.6.3) |
| Tank | `lives ← min(max_lives, lives + 1)`; at the cap it is consumed and scores, no life |
| Grenade | instantaneous; each pickup destroys whatever enemies are on the field then |

#### 5.5.3 Effects

| Power-up | Effect |
|---|---|
| **Star** | `level ← min(3, level + 1)`; `player_upgraded { level, changed }` |
| **Grenade** | every enemy that is present and not dead is destroyed at once, in tank order, with `tank_destroyed { by_kind = "powerup", cause = "grenade", by_slot = collector }` and no `tank_hit`; no score; carriers drop nothing; they are removed in phase 6.2 and count toward the roster total (`destroyed`). **[F4]** From the instant a grenade marks an enemy dead (phase 1) it **ceases to take part** in AI decisions, movement, collision (it no longer blocks tanks or spawns, and no bullet hits it), firing, carrier drops and bullet targeting for the rest of the tick; only its removal and the roster accounting (`destroyed`, `clear_at`) remain, and both stay deterministic (tank order, phase 6.2). Tests assert that no RNG draw, position change, bullet or `tank_hit` involves a grenaded enemy after phase 1. A pending spawn marker is **not** an enemy: it continues and the enemy is placed later |
| **Helmet** | `shield ← max(shield, helmet_ticks)` (600, UNV) for the collector |
| **Clock** | `clock ← clock_ticks` (600, UNV) |
| **Shovel** | fortify the HQ enclosure, `shovel.left ← shovel_ticks` (1200, UNV) (§5.6) |
| **Tank** | `lives ← min(max_lives, lives + 1)` for the collector; `extra_life { source = "powerup" }` |

#### 5.5.4 Timers and boundaries (C2)

Timers decrement once per tick in phase 6.4 (shields in slot order, then `clock`, then the shovel). `left > 0` at the start of a phase means active in that phase. `effect_expired` is emitted in 6.4 of the tick whose decrement reaches 0. Boundary table (all asserted by tests at D−1, D and D+1):

| Effect | Started | Observed by | Ends |
|---|---|---|---|
| Pickup effect (Helmet, Clock, Shovel), duration D | phase 1 of tick T | the gated phases of ticks **T … T+D−1**: exactly D ticks | `left` reaches 0 in phase 6.4 of tick T+D−1 |
| Spawn shield after a respawn, D = 180 | phase 7 of tick R (after that tick's 6.4) | the bullet phases of ticks **R+1 … R+D** | 6.4 of tick R+D |
| Spawn shield at stage start, D = 180 | world creation (tick 0) | ticks **1 … D** | 6.4 of tick D |

Worked example, Clock, D = 600, collected in tick T:

| Tick | `clock` at the start of phase 2 | Enemy AI, movement, fire | Event |
|---|---|---|---|
| T | 600 (set in phase 1) | frozen | `powerup_taken`; 6.4 leaves 599 |
| T+599 | 1 | frozen (the 600th frozen tick) | `effect_expired { clock }` in 6.4, `clock = 0` |
| T+600 | 0 | **act normally** | |
| refresh in T+300 | 300 → 600 | frozen through T+899 | no expiry event for the superseded run |
| refresh in T+599 (last frozen tick) | 1 → 600 | frozen through T+1198 | no `effect_expired` at T+599 |
| new pickup in T+600 (thaw tick) | 0 → 600 in phase 1 | frozen again; enemies never acted | `effect_expired` was emitted in T+599; a new run starts |

The shield rows follow the same arithmetic (a hit in tick R+D is absorbed, a hit in R+D+1 is not). The Shovel's timer, expiry and warning are in §5.6.

Helmet and spawn shield share one counter, so overlapping sources never stack: a Helmet collected while a spawn shield has 120 ticks left gives 600, and a Helmet collected with 500 left gives 600 again (a refresh, not 1,100). A respawn only ever starts from 0, because a shielded player cannot have been hit.

Timers freeze with the world when an outcome is set, and none is carried to the next stage.

#### 5.5.5 Clock, frozen enemies and newly spawned enemies (C2)

Clock-gated phases are 2 (AI), 3 (enemy movement) and 4 (enemy fire). While `clock > 0` the field is frozen but not paused:
- **Frozen enemies are still targets.** They take hits, can drop power-ups, die, and block movement and bullets as normal.
- **Spawning continues, and is not part of the AI.** Spawn markers progress in phase 8 as in G4. An enemy placed in phase 8 of tick X is frozen from the AI phase of X+1 on (if the clock is still running), counts toward the on-field cap, can be hit, grenaded and dropped on, and a placed carrier removes the uncollected power-up as usual. **There is no per-enemy delay:** every enemy, old or new, acts for the first time in the tick after the clock's last frozen tick (T+D in the example).
- **A newly placed enemy's AI state** is what G4's placement initialises (`ai_turn = 0`, `ai_fire_in = ai_decision_period`, no RNG draw at placement). Nothing in it changes during the freeze, so its first decision, and its first RNG draws, happen at the thaw under the normal rules.
- **Enemy bullets already in flight keep flying** and can still hit players; no new enemy bullet is created while frozen, and no enemy per-tick counter (`ai_turn`, `ai_fire_in`, ice slide) advances.
- **No RNG draw by the AI during the freeze.** The spawner, which is outside the AI, behaves as in G4.
- **Frozen ice slides are suspended, not cancelled.**
- A Clock collected in the tick an enemy is placed freezes that enemy from the next tick (the placement follows the pickup in the same tick).

### 5.6 Shovel and the terrain invariant (D4, C3)

#### 5.6.1 Authoritative enclosure

The enclosure is a constant of the campaign format, **identical in every stage**: `hq.ENCLOSURE` (single source; `level.HQ_ENCLOSURE` re-exports it unchanged). The level validator already requires the HQ at half-tile `(12, 24)` and all eight blocks to be brick at load, so stages 01 and 02 and the 48 stages of G7 share the same cells; the shovel never reads a per-stage list. Half-tile `(column, row)`; each block is 2 × 2 cells, box 128 × 128 u at `(128 c, 128 r)`, cells `(2c … 2c+1, 2r … 2r+1)`:

| Block (list order) | Half-tile | Cells x | Cells y |
|---|---|---|---|
| 1 | (11, 23) | 22–23 | 46–47 |
| 2 | (12, 23) | 24–25 | 46–47 |
| 3 | (13, 23) | 26–27 | 46–47 |
| 4 | (14, 23) | 28–29 | 46–47 |
| 5 | (11, 24) | 22–23 | 48–49 |
| 6 | (14, 24) | 28–29 | 48–49 |
| 7 | (11, 25) | 22–23 | 50–51 |
| 8 | (14, 25) | 28–29 | 50–51 |

**32 cells** in total, around the HQ box (cells x 24–27, y 48–51, not terrain). A test builds the set from `hq.ENCLOSURE` and compares it with this table, and a second test loads every file in `levels/` and checks the eight blocks. Player spawns in both stages (half-tile columns 8–9 and 16–17, rows 24–25) do not touch the enclosure (the validator asserts it, §5.6.8).

#### 5.6.2 One state per block; the state is the operation

`w.prog.shovel.blocks[1..8]` hold exactly one of `idle`, `steel`, `wait_steel`, `wait_brick`. **There is no queue and no per-block timer: a pending operation is the state itself**, and every transition overwrites it. Conversion is always per whole block (4 cells). "Occupied" means any **present tank** of either faction, frozen, sliding or not, overlaps the block's box (the integer box test; touching does not count); respawning and absent players are not tanks.

| From | Trigger | Condition | To (cells) |
|---|---|---|---|
| any | **fortify** (pickup) | free | `steel` (all 4 cells steel) |
| any | **fortify** | occupied | `wait_steel` (cells untouched) |
| `wait_steel` | retry (6.4) | free and `left > 0` | `steel` |
| `steel`, `wait_steel` | **expiry** (`left` reaches 0 in 6.4) | free | `idle` (4 cells **fresh brick**) |
| `steel`, `wait_steel` | expiry | occupied | `wait_brick` (cells untouched) |
| `wait_brick` | retry (6.4) | free | `idle` (4 cells fresh brick) |
| `idle` | expiry | | no change (after any fortify no block is `idle`, so this cannot occur while a shovel ran) |

#### 5.6.3 Fortify and repeated pickups

Phase 1, blocks in list order, every pickup. **Fortify is total and idempotent:** every one of the eight blocks is brought to steel unless a tank stands on it, whatever it held (brick, partial brick, steel, empty) and whatever state it was in. So a repeated pickup:
- refreshes `left` to `shovel_ticks` (never adds);
- re-fortifies a `steel` block whose steel was shot open (only a player at the steel-break level can do that, `bullets.shot_power`), as one `terrain_changed` listing only the cells that actually changed (none: no event);
- turns a block left `wait_brick` by an earlier expiry into `steel` (free) or `wait_steel` (occupied): the pending restore is overwritten, so the block is never both;
- leaves a `wait_steel` block `wait_steel` (it keeps retrying);
- re-arms the warning (§5.6.9).

Cells convert in ascending order, one event per block operation: `terrain_changed { cause = "shovel", to = "steel", cells }`. *(Repair on refresh is a v2 decision, UNV; v1's text said only blocks that "are not steel" were re-fortified.)*

#### 5.6.4 Upkeep, expiry, and expiry while steel is pending

Phase 6.4, after the timer decrement, in this order:
1. **Expiry**, if `left` just reached 0: every non-`idle` block is restored in list order per the table: free → fresh brick and `idle`, `terrain_changed { cause = "shovel_end", to = "brick" }`; occupied → `wait_brick`. `effect_expired { shovel }`.
2. **Retries**, in list order, for blocks not changed in this tick: `wait_brick` while free → fresh brick, `idle`; `wait_steel` while free **and the shovel is still active** → `steel`.

**Expiry while steel is pending.** A `wait_steel` block never became steel. It is handled by the expiry like any other block: free → fresh brick, `idle` (so the enclosure ends fully restored, "including bricks destroyed before the shovel", GAME_DESIGN §4.5); occupied → `wait_brick`. It is **never** turned to steel after the expiry (a retry cannot run on a block the expiry has already taken, and retries of `wait_steel` require `left > 0`). The consequence, accepted as a deterministic simplification (UNV): a block that a parked tank kept from ever fortifying is still rebuilt as brick at the end, like its seven siblings.

Fresh brick means the full brick cell code, not the remains of earlier damage.

#### 5.6.5 No stale operation can survive

- State, not queue: a transition always overwrites the previous state, so there is nothing to fire late. After a fortify nothing remains of an earlier `wait_brick`; after an expiry nothing remains of a `wait_steel`.
- The pending states exist only in the hashed `w.prog`; a world is built per stage, so nothing leaks across stages (shovel state is never carried, §6.1).
- Invariants (§5.9): `left > 0` ⇒ every block is `steel` or `wait_steel`; `left = 0` ⇒ every block is `idle` or `wait_brick`; the hash covers the states, so any divergence appears at once in replays.
- Tests walk the full transition table, including: fortify with a tank → refresh while still waiting → tank leaves; expiry while `wait_steel`; fortify while `wait_brick`; two pickups in consecutive ticks; expiry and a new pickup in the same tick sequence (expiry in 6.4 of T, pickup in phase 1 of T+1).

#### 5.6.6 Bullets (C3)

- **Ordering.** Fortify runs in phase 1, **before** the bullet phase of the same tick; restore, retries and expiry run in 6.4, **after** it. Either way the next bullet phase to run sees the new cells. (v1 wrongly said all conversions happened after the bullet phase.)
- **Rule.** A bullet is advanced and then tested at its *new* box against the cells (G2_PLAN §6.5). A bullet that sat inside a gap when the block turned solid is therefore resolved by the ordinary test: if its advanced box still overlaps a bullet-blocking cell it is consumed there as a normal terrain hit (steel absorbs it, or opens a strip when the shooter is a player at the steel-break level, as for any steel hit; fresh brick loses a strip as usual); if its box has left the block it flies on. **Bullets never defer a conversion**, and no bullet is duplicated or silently lost: each continues or ends with the usual terrain-hit event.
- **Muzzle.** A bullet created in the fire phase (4) is tested at its spawn box against the cells as they are after phase 1.
- **After a restore in 6.4** a bullet may be inside a fresh brick cell between two bullet phases; the next bullet phase resolves it by the same rule. No invariant asserts bullet positions; invariant 3 concerns tanks only.
- **The HQ** is still resolved after terrain (a bullet overlapping a bullet-blocking cell is a terrain hit first), so a steel enclosure shields it exactly as bricks do.
- Both factions' bullets follow the same rules.

#### 5.6.7 Terrain-cache invalidation (C3)

- Every cell change made by the shovel is announced by one `terrain_changed` event in the tick it happens (there is no silent change).
- The presentation turns each event into `terrain_plan.dirty(cells, steel)`: fortify uses the steel flag (each cell expands to its whole 2 × 2 plate); restore uses the cells themselves. Both therefore dirty the block **plus a one-cell margin**, which covers the neighbour-dependent drawing (broken-brick faces, wall perimeters). Changes of one tick merge into one dirty set and one partial redraw.
- The terrain canvas cache is never rebuilt wholesale for a shovel. The existing missed-event recovery (`terrain_plan.diff`) stays as a safety net and **must not fire**: a presentation test asserts `recovered = 0` across fortify, retry, expiry, refresh, a star-3 breach of a steel block, and a stage restart.
- The warning blink is an overlay on the animated layer, independent of the cache (§8.4).
- Presentation reads events and cells and writes neither (the purity tests are extended).

#### 5.6.8 No tank may be trapped by new blocking terrain (C3)

1. **Conversion needs a free block** (§5.6.2), so no tank is ever inside a cell that becomes solid, at fortify, retry or restore, for either direction.
2. **Nothing is created inside solid terrain.** Respawn already refuses a spawn box blocked by terrain, tanks or the HQ (`move.box_blocked`, deferral plus one `respawn_blocked`), and the spawner reports `spawn_blocked` the same way; both run after the conversions of their tick. The validator asserts that no player or enemy spawn box overlaps an enclosure block.
3. **Movement and collision are unchanged:** a tank cannot enter a solid cell.
4. **Connectivity rule (new level-validator check V-S, corrected by F2).** The enclosure may not become a bridge of the map. A union of reachability from all spawns does **not** prove this: two disconnected regions can each contain a spawn and still look fine. V-S therefore compares **components**. Let `G_open` be the graph of tank positions on the 128 u half-tile grid with the eight blocks passable and `G_closed` the same with the eight blocks steel (brick passable, steel and water not, §5.4); in both graphs the HQ blocks. Call a position a *non-enclosure position* if its tank box overlaps none of the eight blocks. **V-S requires: for every pair of non-enclosure positions that lie in one connected component of `G_open`, they lie in one connected component of `G_closed`.** Equivalently, closing the ring never splits a component of the open map between two non-enclosure positions, so no tank beside a gap can be cut off from the rest of its region, whatever the spawns. A synthetic counterexample (a spawn on each side of a bridge that the closure blocks; the union check passes it, V-S rejects it) is part of the test suite. WP4 runs V-S on both stages **first**, before anything builds on the contract; a stage that fails is escalated to the owner, not silently adjusted.
5. **Authority of the runtime guard (F2).** The free-block conversion guard of item 1 is the **authoritative** guarantee that no tank overlaps new solid terrain, for any dynamic terrain state. V-S is a static check of the stage files only; it is not claimed to prove anything about arbitrary terrain after bricks are shot away or a shovel runs.
6. **Accepted consequence.** A tank parked in a gap can delay its block indefinitely, so the shovel does not promise a closed ring while a tank occupies a gap. Parked tanks are targets and move on; there is no soft lock.
7. A star-3 player can shoot a steel block open during the shovel (steel breaks at the steel-break level, G2-D3; enemy bullets never do). The block stays `steel` with empty cells; a later pickup repairs it (§5.6.3) and the expiry restores it to fresh brick.

#### 5.6.9 Warning, the HQ, and invariant 9

- **Warning:** `shovel_warning` is emitted once when `left` becomes `shovel_warning_ticks` (180); a refresh above 180 re-arms it. Presentation only.
- **The HQ** is not affected. A shovel does not heal a destroyed HQ.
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
| A grenaded enemy in the rest of the tick | takes no part in AI, movement, collision, firing or hits; removed in 6.2 (F4) |
| Grenade kills the last enemy of the roster | `destroyed` reaches 20 in 6.2, `clear_at` arms normally, the 180-tick delay applies |
| Grenade while a carrier is on the field | carrier destroyed, no drop; any uncollected power-up stays |
| Clock then Grenade | frozen enemies are destroyed like any others |
| Carrier placed while a power-up is uncollected | the power-up is removed before `tank_spawn` |
| Two carriers die in one tick | drops are processed in tank order; the second replaces the first (two item-stream draw pairs) |
| Drop at the exact tick the stage is cleared or defeated | processed normally; the world freezes at the outcome; no pickup afterwards |
| Shovel while a tank stands in a destroyed enclosure gap | that block waits, others convert |
| Shovel refresh while a block is `wait_brick` from an earlier expiry | the block is re-fortified or waits for steel |
| Extra life at 20,000 for an out player | threshold advances, no life, `granted = false` |
| A tank moves onto the power-up in tick T | collected in phase 1 of T+1 (§5.5.1) |
| Power-up dropped in 6.2 of T with a tank already on it | collectable from T+1 |
| Clock collected in the tick an enemy is placed | that enemy is frozen from the next tick; no per-enemy delay at the thaw (§5.5.5) |
| Clock refreshed in its last frozen tick | no expiry event, frozen for another full duration |
| Shovel pickup while a block is `wait_brick` | overwritten: `steel` if free, `wait_steel` if occupied (§5.6.3) |
| Shovel expires while a block is `wait_steel` | restored to fresh brick like any block; occupied → `wait_brick` (§5.6.4) |
| Shovel pickup while a `steel` block is shot open | repaired (all four cells steel again) unless a tank stands in the gap, then `wait_steel` |
| Bullet inside a block when it turns solid | consumed by the normal test at its new box, or it leaves; never deferred or lost (§5.6.6) |
| Level-3 player dies with 2 bullets in flight and respawns at level 0 | cannot fire until its live bullets drop below the level-0 limit (§5.2.1) |
| Out player's last bullet kills an enemy | the kill scores for that slot; no extra life (`granted = false`) |

### 5.9 Hash and invariants

**Hash (extension rule, TECHNICAL_DESIGN §5).** Appended after the campaign block (tag 201), only when `w.prog` exists, so a `rules = 1` world hashes exactly as G4:
- per enemy tank, when `carrier`: tag 131; per player tank, when `shield > 0`: tag 141 + `shield`;
- tag 301, then `rules`; per slot 1..2: `lives, out, score, next_extra, kills[1..4], pickups, stage_kills[1..4], stage_pickups, entry_score, capped` (`capped` is stage-scoped and starts false at every stage entry); the power-up (`present, id, kind, x, y`), `next_powerup_id`, `carriers_spawned`, `drops`, the item RNG state, `clock`, `shovel.left` and the 8 block states, `grenaded[1..4]`.
- **[F3]** The immutable `item_kinds` copy is hashed in the tag-301 block (its length, then each kind's code 1–6), because it changes future simulation behaviour (which kind a drop yields). A test builds two worlds with the same seed and different forced kinds and requires different hashes. Rules-1 hashes are untouched (a rules-1 world has no `prog` and no `item_kinds`).
- Not hashed, because they are initial conditions or checks: `carry` (it becomes the hashed counters) and the bullet `cap`. `tests/sim/g5_replay_spec.lua` proves each hashed field changes the hash (as `stage_replay_spec` does for G4).

**Invariants**, asserted every tick in scenarios, fuzz and replays (G4's 3, 4, 5, 6, 7, 8, 10 remain; changes and additions):
- **4 (amended, C4/F1):** every bullet is created only while its slot's active count was below the limit of the firing tank's level **at the moment of firing**; equivalently, right after any muzzle phase, the slot's active count ≤ the `cap` of the newest bullet it fired in that phase. The count is never compared with the level at the end of the tick, because a player may fire at level 3 and die later in the same tick (level 0, two bullets alive, F1).
- **4b (corrected, F1):** a slot's active-bullet count can **rise** only through a firing that satisfied invariant 4 at the muzzle; across a tick in which no bullet of the slot was fired the count never rises. An over-limit count (after a level drop) can only drain.
- **5:** at most one power-up exists; it lies inside the field.
- **9 (amended, §5.6)** and: with `shovel.left > 0` every block is `steel` or `wait_steel`; with `left = 0` every block is `idle` or `wait_brick`; a `steel` block's cells are steel or empty; a block changes state only per the §5.6.2 table; a block converts only while no present tank overlaps it; no tank overlaps a solid cell (invariant 3, unchanged).
- **11 (new):** `0 ≤ lives ≤ max_lives`; `out ⇒ lives = 0 and not present`; a present player has `lives ≥ 1`; at most `lives` future respawns are possible; `0 ≤ shield`, `0 ≤ clock ≤ clock_ticks`, `0 ≤ shovel.left ≤ shovel_ticks`.
- **12 (new):** `next_extra = extra_life_score × (floor(score / extra_life_score) + 1)`; `score ≤ score_max`; unless `capped`, `score − entry_score = Σ stage_kills × score_kill + stage_pickups × score_powerup`.
- **13 (new):** `carriers_spawned ≤ 3`, `drops ≤ carriers_spawned`; carriers exist only at roster positions 4, 11, 18; `defeat ⇒ HQ destroyed or all players out`.

## 6. Campaign progression (the minimum foundation)

### 6.1 Session and carry (C5)

```text
carry[slot] = { lives, score, level, kills = {4}, pickups }     -- everything that survives a stage
session = { seed, entry_stage, stage, players, carry, results = {} }
```

- **Carried:** lives, score, upgrade level, lifetime kill statistics and pickups. **Derived, not carried:** `next_extra` (from the score), `entry_score` (the carry score), the stage counters (zero at entry) and `capped` (stage-scoped, false at entry). **Not carried:** shields, the Clock, the Shovel (all reset), the uncollected power-up and the item-stream state (re-seeded from the stage seed), carrier and drop counters, bullets and positions.
- **Level on carry** is the tank's level at the moment the stage ended (a player awaiting respawn has already been reset to 0 at the hit, §5.2).
- A player who is **out** is out in the next stage: `lives = 0` in the carry, no tank, the HUD shows OUT. If both players are out the campaign has already ended in defeat.
- `campaign.finish_stage(world)` is pure: it returns `{ stage, outcome, carry_out, tally }` from a finished world, deterministically. `campaign.next_stage(session)` returns the next id from `config/campaign.lua`, or `nil` after the last available stage.
- **Campaign end for now:** after stage 02 the session ends with a provisional "CAMPAIGN COMPLETE" overlay (final scores and kills). G7 adds 48 stages by extending `config/campaign.lua`; G8 adds the real end screen and persistence.

#### 6.1.1 What a recording covers (C5)

**F8 records one stage, never a whole session.** A campaign session is an ordered sequence of independent stage recordings, and **every stage recording is self-contained**: its header holds the complete entry state, so it replays alone, deterministically, without any previous stage.

| Needed to reproduce a stage | Where it lives in the header |
|---|---|
| rules profile, stage id and content, player count | `rules`, `stage`, `stage_id`, `players` |
| world seed (already `stage_seed(campaign_seed, stage)`, so the campaign seed is not needed) | `seed` |
| carried lives, scores, upgrades, lifetime kills and pickups for **each participating slot**, out players included (`lives = 0`) | `carry` |
| forced drop kinds of a dev entry | `item_kinds` |
| tuning identity | `tuning_id`, `tuning_version` |
| inputs and checkpoints | `frames`, `checkpoints` |

- The `carry` of every stage recording is **the carry at stage entry**, never the carry at the moment F8 was pressed. F8 at tick N saves the entry state plus the frames and checkpoints up to N, and replays to tick N. Pressing F8 during the tally, game-over or complete overlay saves the finished stage in full (the recorder stays attached to the stage's world until the next stage replaces it).
- **No session container, no save file, no resume.** Nothing is persisted by G5 except what F8 already writes through `ctx.save_replay`. A session cannot be resumed after the app closes (G8).
- **Chain integrity** is proved by a test, not stored: running stage 01's recording yields `carry_out` (via `campaign.finish_stage` on the world the replay runner returns), which must equal stage 02's header `carry`. A hand-made or dev-entry `carry` is legal if it validates (§7.1); that is how the native session starts "at 19,800 points".
- **Nothing hidden outside the header.** Every progression value that influences the simulation is either in `carry` or derived from it by a rule the hash checks at tick 0 (`next_extra`, `entry_score`), so two headers with the same fields always start in the same hashed state. A test builds a world from a header and compares every hashed progression field with the same world reached by playing the previous stage.
- `--lives/--score/--level/--powerups` seed the fresh session's first carry; `--powerups` applies `item_kinds` to **every** stage world of that session (each consuming its own first three drops). Both are recorded in each stage's header.

### 6.2 Seeds and determinism

`stage_seed(campaign_seed, stage_id) = hash(campaign_seed, stage_id)`, never zero. It depends on the stage id, not on its position in the session, so stage 02 has the same seed whether it was reached from stage 01 or entered directly (`--stage=2`), and a stage's replay is reproducible from its `(seed, carry)` header alone. The app's `campaign_seed` is `SEED` (1) plus the benchmark restart counter, as in G4; real seeding belongs to G8.

### 6.3 Transition (deterministic, and outside `sim.step`)

1. A stage world ends with `outcome` set (victory after the unchanged 180-tick delay; defeat with the unchanged precedence). The world freezes. *(Review fix pass P2-3, 2026-12-11: in the interactive app the finished stage's world and recorder are now **frozen at the outcome tick**: from the next tick on neither `sim.step` nor the recorder runs, so `world.tick`, the hash and the recording stay as at the outcome however long an overlay is shown. The sim itself is unchanged: `sim.step` after an outcome still only advances the tick, which replays of recorded post-outcome ticks rely on. The overlay timing runs on app-only counters.)*
2. The app state enters phase `tally` (victory), `over` (defeat) or `complete` (victory on the last stage). These phases are app state, not sim state: they take no part in hashes or replays.
3. On the continue input (after at least 90 ticks of the tally; fire press of a present player, or Enter), `campaign.finish_stage` produces `carry_out`, `stage ← next_stage`, and a **new world** is built with `sim.new{ arena = built, rules = 2, players, carry = carry_out, seed = stage_seed(...) }`. The new world starts at tick 0.
4. The time spent on the tally never enters the simulation, nor the recording, so it cannot affect determinism, and an F8 save during the overlay is the same completed stage whenever it is pressed.

The chain is proved by a test (§10): replay stage 01 under its header, derive `carry_out`, assert it equals the `carry` in stage 02's header, then run stage 02.

### 6.4 Defeat, restart and the dev selectors

- **Defeat or campaign end → R:** a **new campaign** at the session's entry stage: the tuning's default starting lives, score 0, level 0 and fresh kill and pickup statistics, whatever the dev entry (`--lives`, `--score`, `--level`) started the first session with *(review fix pass P2-1; the campaign seed is kept, so the same stage replays the same world, and the explicit `--powerups` script stays active: it is a development test option, not progression state)*. **F2** (debug): retry the current stage from its entry carry. **F6** (debug): start a fresh session at the next stage in `config/campaign.lua`. **F7** (debug): cycle the fresh-session start level 0–3 and restart. **F8** saves the current stage's recording (header: `rules`, entry `carry`, `item_kinds`; §6.1.1). Controls are listed in the acceptance document.
- `--stage=N` keeps working: a fresh session at stage N. `--rules=1` runs the legacy G4 rules (no session, no tally), which is also how the legacy smoke pin and legacy goldens are opened.

### 6.5 Dev entry arguments (so any state is reachable in seconds)

`--lives=N`, `--score=N`, `--level=0..3`, `--powerups=kind,kind,...` (the forced kind of the 1st, 2nd, 3rd drop of each stage; the others stay random). The first three seed the fresh session's `carry`; the last becomes each stage world's `item_kinds` (§6.1.1). Both are **recorded in the replay header**, so a dev-entry session replays like any other. They exist so the native session can reach "19,800 points", "one life left" and "every power-up" without playing for an hour.

## 7. Replay compatibility and migration

### 7.1 Header

| Field | Meaning |
|---|---|
| `rules` | optional; absent means 1 (the one defined default). Validated by `rules.resolve` (§4.1): any other value than 1 or 2, including a future number, is rejected with an error naming it. Arena replays must not carry it. `rules = 2` requires `stage` |
| `carry` | optional, `rules = 2` only: `{ [slot] = { lives, score, level, kills, pickups } }`. Absent means a fresh session (`start_lives`, score 0, level 0). The keys must be **exactly the participating slots** (`{1}` in 1P, `{1, 2}` in 2P). Validated per slot: `lives` 0–`max_lives`; `score` 0–`score_max`; `level` 0–3 and **0 when `lives = 0`**; `kills` four integers and `pickups` an integer, each 0–`score_max`. At least one participating slot must have `lives ≥ 1`. Unknown fields are rejected. Mutually exclusive with `player_level` (both present is an error) |
| `item_kinds` | optional, `rules = 2` only: up to three of `star, grenade, helmet, clock, shovel, tank`, the forced kinds of the first drops of this stage (§5.4). Validated and **copied at world construction** (F3); the world's copy is immutable and part of the rules-2 hash (§5.9) |
| `stage_id` | unchanged: it identifies content and player count, not rules |

The replay `format` stays 1: the change is additive. A stage replay with `rules = 1` must not contain `carry` or `item_kinds`. Not part of the header, by design: any session container, the campaign seed, `next_extra`, `entry_score`, `capped` (all derived or stage-scoped, §6.1.1). The runner, `update_goldens` and `new_recording` pass `rules` through; `session_recorder` and F8 snapshots carry the new fields.

### 7.2 Compatibility strategy (D1)

1. **Legacy profile.** Every replay without `rules` runs as `rules = 1`, with G4 behaviour. G5 does not edit any G1–G4 code path except behind `w.prog`.
2. **Zero-diff fixtures.** The 11 goldens are not regenerated or touched. They stay valid because:
   - their checkpoints depend only on `rules = 1` behaviour, which a frozen-checkpoint test (`tests/sim/g4_frozen_checkpoints.lua`, taken from `00ca8a3`, complementing the existing G1/G3 frozen files) compares against on every run, together with a frozen **RNG-state** checkpoint and a frozen **event-stream digest** per golden (so RNG order, draw count and event payloads are pinned, not only the hash);
   - their `tuning_id` stays `26a231f3` because the tuning id becomes **per profile**: `tuning.id(values, version, rules)` hashes the canonical form of exactly the G1–G4 key set for `rules = 1` (the same bytes as today, so the same id) and all keys for `rules = 2`. A change to any value a legacy replay depends on still changes its id, and the new G5 keys cannot, because `rules = 1` never reads them (proved by a test that overwrites every G5 key with garbage and replays the legacy goldens, and by a mutation).
3. **New goldens** for `rules = 2` are authored with a new generator (`tools/gen_g5_replay_inputs.lua`) and checkpointed by `tools/update_goldens.lua`, which learns `rules` and the per-profile id.
4. **Smoke.** The four existing pins are unchanged; the stage 01 pin runs with `--rules=1`. A fifth pin (stage 01, rules 2) is new.
5. **Unknown profiles.** A header with any other `rules` is rejected (§4.1); the legacy path is entered only by an absent or explicit `1`.
6. **Migration.** There is none to perform: old recordings (including F8 files from G4 builds) are rules-1 replays forever. A recording made by a G5 build carries `rules = 2`. Policy: a merged rules number is immutable; behaviour changes after G5 become a new rules number (G6 → 3).
7. **Existing app/tool tests** that exercise legacy stage behaviour pass `ctx.rules = 1` / `rules = 1` explicitly; none is weakened. The sim default of 1 means the sim, replay and golden tests need no edit at all.

**Alternative considered and not taken (D1 approved the profile route):** keep one tuning id and regenerate all 11 goldens' `tuning_id` only (the G2/G4 precedent). It would touch every golden for every future G5 tuning edit.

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
- **Shovel warning.** In the last 180 ticks the enclosure alternates between the steel and brick looks of the existing terrain atlas (an animated overlay in the terrain view's animated layer, not a cache rebuild). **[F4]** The overlay is drawn **per cell, only over cells that are steel in the authoritative world state at that tick**, and only for blocks in state `steel`. It never paints a solid wall over a traversable gap (a steel block shot open, or a cell that is empty) and never over a pending block (`wait_steel`, `wait_brick`), whose cells are not solid steel; a presentation test asserts every drawn warning cell is steel in the world.
- **Grenade.** One field-wide flash of at most 6 ticks (`full`), a dimmer one (`reduced`), none (`off`); the explosions come from the per-enemy `tank_destroyed` events.
- **Fortify / restore** redraw the 32 cells through `terrain_changed` → `terrain_plan.dirty` (steel flag set, since blocks are 2 × 2 aligned) → partial redraw; the stale-cache recovery stays as the safety net and must not fire (a test asserts `recovered = 0`).
- **Pickup** is drawn above the forest canopy, so a power-up is never hidden; it gets one light stamp and one emissive stamp from the existing stamp atlas. **[F4] Forest concealment** (ART_DIRECTION, the existing contract) holds for everything else: a carrier flash, a Clock tint and a shield are part of the tank's own layer, so a tank under forest shows none of them, and the lighting and emissive passes emit **no** stamp for a carrier, a shield or a frozen tank whose box lies under forest (the same test the existing tank stamps use). Only the power-up item is allowed above the canopy.
- **Flash modes [F4].** Every new flash (carrier, Clock tint, shield, grenade, shovel warning) honours `full`, `reduced` and `off` as in §2.6 of ART_DIRECTION. A test renders each in all three modes. The carrier cue keeps a steady red accent in `off` (essential gameplay feedback) but is still subject to forest concealment.
- **Atlases and batching [F4].** The four frozen atlases and the N2 stamp batching are preserved (§8.7).

### 8.5 App state

`src/app/states/arena.lua` hosts the session (§6) and its phases; the 1P P2-neutral frame rule, F-keys and recorders keep their G4 meaning where §6.4 does not change them. Presentation advances per tick from events, reads the world and never writes it; every animation phase derives from `world.tick` or an authoritative counter. `tests/app/presentation_purity_spec.lua` and `cadence_spec.lua` are extended over the new goldens.

### 8.6 Shaders

No new GLSL: tints are palette-pure derived sprites and the flashes are CPU overlays. If review finds a need for a shader change, it goes to the owner and to Fable 5.2 first.

### 8.7 One consolidated art review (C6)

**Scope of the single review:** the six power-up icons (both pulse frames), the carrier indicator in all three flash modes, the shield overlay (spawn shield and Helmet, on P1 gold and P2 teal tanks), the Clock tint, the Shovel (steel look, warning blink, restore) and the updated HUD and overlays (1P and 2P, every state: score, lives, `OUT`, effect bars, kills, tally, game over, complete). There are no per-item rounds and no art gate inside the implementation.

**Process.**
1. At the end of the implementation, once, `tools/art_review_sheet.lua` renders a deterministic review sheet with the real presentation at integer scales (1× and 3×): each icon on plain ground, forest, ice and beside steel; the three flash modes; both shield colours; the Clock and Shovel states; the HUD states; and the worst-case frame of §10. It is attached to the Draft PR and kept in `docs/evidence/G5/art/`. This is **sandbox evidence** (software GL, composition, silhouette, palette and contrast); it is never presented as native rendering.
2. The **owner's art verdict** covers the whole sheet and is given **in the single native gameplay session** (§11), where it is judged on a real display. The outcome is one list: approve, or the changes wanted.
3. **One bounded fix pass** follows if changes are requested, verified by regenerating the sheet and rerunning the art checks. A second native session is not required unless the owner asks for one.

**Constraints that hold throughout.**
- The approved G3 visual direction is preserved: the 24 px unit grid at 640 × 360, the 48-colour master palette, the outline and contrast rules, and red reserved for power-ups and carriers (ART_DIRECTION §2.2, §3).
- **Existing atlas bytes are unchanged:** the `frozen_rgba_sha256` of `units`, `terrain`, `fx` and `ui` stays pinned by the existing tests; all new art lives in the new `items` atlas; carrier and Clock tints are derived at run time and never stored.
- **N2 batching is retained:** the new light and emissive stamps are added to the one up-front stamp atlas, and a lighting pass stays one batch (asserted by the render-check).
- **Structural budgets are unchanged** (§12): no new canvas, pass or shader; the `items` atlas adds at most four batches (one per layer: tank shields, power-up above the canopy, shade silhouettes, HUD icons), measured by the worst-case frame; the structural budgets are unchanged. [implementation finding, flagged for the independent review]

## 9. Stage transitions and the restart hitch

**[F5] Status of the measurements.** The sandbox constructor measurements below describe the *pure-Lua cost in this sandbox only*. They are **not evidence of the cause** of the native stalls and are not to be cited as one. The optional phase instrumentation (`--restart-profile`) and the bounded transition-preparation proposal stay. If native numbers are needed to choose an optimisation, they are collected during the single native session; an optimisation that remains unresolved is deferred to G8 and no further mandatory acceptance cycle is added. Benchmark restart spikes remain measured and reported, with no implicit performance waiver and no budget exclusion.

**Measurement (sandbox, LuaJIT, warm, 50-run means):** `level.load_stage` 0.67 ms, `level.stage_id` 0.03 ms, `sim.new` 0.02 ms, `sim.hash` 0.03 ms, `fx.new` 0.05 ms, `recorder.new` 0.002 ms; a full GC of the small harness heap 0.06 ms (not representative of the in-game heap). The pure-Lua part of `state:start()` is under 1 ms. The native restarts cost 35–57 ms of *update* (G4_PLAN §19.1, §20.1), so the hitch is **not** in the simulation or in the state constructors. Candidates: cold JIT traces after a restart, GC pacing after the old world becomes garbage, first-use LÖVE work (file read, image data), or the presentation's first terrain-cache rebuild if it lands in an update.

**Assessment.** The stage transition does not fix it by itself, but it is the natural place to hide and fix it: every victory, defeat and campaign end now passes through an overlay that lasts at least 90 ticks (1.5 s), during which the successor can be built in slices.

**Proposal (bounded, no infrastructure rewrite):**
1. **Attribute first.** Split `state:start()` into named phases and add an opt-in timing log (`--restart-profile`, presentation and app only, no gameplay change). Validate the instrumentation in the sandbox; read the real numbers from the single native session's stage restarts (no separate run).
2. **Prepare the successor behind the overlay.** On the outcome tick, the app state starts building the successor world and presentation across the overlay's ticks (one slice per tick: read and parse, world, presentation state, derived flash images, terrain canvas warm-up draw), and the continue input only swaps the pointer. Only if step 1 shows the cost is divisible; if it shows GC or JIT, the slices instead budget `collectgarbage("step")` during the overlay.
3. The **benchmark** restart (C6) stays immediate by design, so the soak's restart outliers stay measured and reported as they are (**[F5]** no waiver, no exclusion from any budget, nothing silently reclassified); if the owner wants the soak to reflect play, the benchmark can adopt the same prepared restart (about 10 terminal ticks per restart, 0.3 % of ticks, inside the 1 % structural limit).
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

**Additions from the final review (F1–F5).** `lives_spec`: the fire-and-die-in-one-tick scenario (level 3, second bullet fired in phase 4, hit in phase 5, level 0 in 6.3, two bullets alive) with invariants 4 and 4b asserted at the muzzle moment (F1). `level_spec` / `validate`: V-S on both stages, plus the synthetic bridge counterexample that a union check passes and V-S rejects (F2). `g5_replay_spec` / `world_spec`: identical seeds with different `item_kinds` hash differently; the world's copy is immutable; rules-1 hashes and the 11 goldens unchanged (F3). `powerup_spec`: a grenaded enemy takes part in nothing after phase 1 (no draw, move, shot, hit or block) and removal and accounting are deterministic (F4). Presentation specs: shovel-warning cells are all steel in the world; no carrier, shield or Clock effect or stamp under forest; all flash modes; frozen atlas hashes and N2 batching unchanged (F4). Instrumentation spec: `--restart-profile` is opt-in and changes no simulation state (F5).

**Additions from the owner review (C1–C6).** These extend the specs above; none replaces or weakens one:

| Clarification | Tests |
|---|---|
| C1 `tests/sim/rules_spec.lua` | `rules.resolve` over `nil, 1, 2, 0, 3, 2.5, "2", true, -1`; `world.new`, `replay.check`/`run`, `tuning.id` and `--rules=` reject every unknown value with its message and never fall back; a rules-1 world has `prog == nil`, creates no item stream and appends nothing to the hash; frozen RNG-state and event-digest equality for all 11 goldens at `00ca8a3`; a rules-1 and a rules-2 world fed the same seed and inputs share their pre-first-pickup behaviour where the contract says they do (movement, collision, AI draws) |
| C2 `powerup_spec` | collection latency (a tank moving onto the tile in T collects in T+1); the tank-displacement bound; a drop under a standing tank collected in T+1; the §5.5.4 worked example at every row; pickups at D−1, D, D+1 for Helmet, Clock and Shovel and for both spawn shields; a refresh in the last tick; a Clock pickup in the tick of a placement; every newly placed enemy acts at the same thaw tick; no AI draw while frozen and the same draws after; both players on one power-up |
| C3 `shovel_spec` | the 32-cell set against `hq.ENCLOSURE` and against every `levels/` file; the full §5.6.2 transition table; refresh over `wait_steel`, `wait_brick`, a shot-open `steel` block and a parked tank; expiry with `wait_steel` and with `wait_brick`; consecutive pickups; no stale state (the hash and the invariants); a bullet inside a converting block in both directions (fortify before the bullet phase, restore after it); the V-S rule (a passing map, a failing synthetic map); `recovered = 0` across the cases |
| C4 `lives_spec` | the §5.2.1 table as scenarios (die at level 3 with two bullets, respawn, try to fire every tick, fire at the first allowed tick); the Star raising the limit in the pickup tick; an out player's bullet scoring; invariants 4 and 4b every tick |
| C5 `campaign_spec`, `rules_compat_spec` | header validation (carry keys not equal to the participating slots, out-of-range values, `level > 0` at `lives = 0`, all players out, unknown fields, `carry` with `player_level`, `carry` under rules 1); a header-built world equals the world reached by playing the previous stage, field by field; F8 mid-stage saves the entry carry and replays to the saved tick; F8 during the tally saves the full stage; `capped` resets at entry |
| C6 art and presentation | the review sheet builds deterministically; the four frozen atlas hashes unchanged; the worst-case frame stays inside the budgets, the items atlas adds at most four batches (one per layer, see §8.7) and the lighting pass stays one batch |

Extra mutations (in `tools/g5_mutations.sh`): an unknown rules value defaulting to 1; a G5 field leaking into a rules-1 event; the pickup reading positions after movement; a `wait_steel` retry ignoring `left`; the expiry skipping `wait_steel` blocks; a pending `wait_brick` surviving a fortify; `capped` carried across stages; a carry that ignores out players; `try_fire` counting only the current life's bullets.

**Goldens (new, `rules = 2`):** `stage01_g5_clear` (2P: a death and respawn, carrier drops, pickups, victory), `stage02_g5_defeat` (1P: lives exhausted), and `stage02_g5_carry` (stage 02 entered with the `carry_out` of the first, for the chain). The bot inputs are generated deterministically; the generator records which pickups occurred. The six power-ups are proved by scenarios, not by golden luck.

**Smoke and render-check:** four pins unchanged; `stage01` legacy pinned with `--rules=1`; a new rules-2 pin; render-check adds the rules-2 golden, fortify/restore partial redraw and a worst-case frame (two shields, a power-up, shovel steel, frozen tint, three carriers, a full HUD) whose draw calls and canvas switches are counted against the budgets (§12).

**Validation is one consolidated sandbox gate:** during development only focused `busted` specs run; once, at the end: `make check` (fmt-check, lint, test, validate, art-check, smoke, render-check, shader-check, hidpi-sim) plus the extended fuzz tier and the mutation script, one evidence package `docs/evidence/G5.md`. Sandbox evidence (Linux, Xvfb, software GL) stays separate from native evidence and is never presented as native.

## 11. Native acceptance (one concise gameplay session)

**Hardware Independence Policy (C7).** The owner's policy for all milestones is `docs/HARDWARE_INDEPENDENCE.md` (2026-12-10) and prevails over this paragraph. Its earlier recorded form is G4_PLAN §19 (the decision of 2026-12-09: a fixed deterministic 60 Hz simulation, rendering independent of it, standard and high-refresh and mixed-refresh displays, no required OS display change; refresh rate, monitor setup and DPI are reported as observed, never imposed). For G5 this means: **no required refresh-rate, monitor, DPI or OS configuration change** for any acceptance step; the actual display facts are recorded as found; nothing is rejected only because of them; and no gameplay speed, AI, collision or replay result may depend on them (the extended `cadence_spec` covers the new goldens). Native acceptance uses the owner's normal hardware configuration; a controlled setup is only ever an optional diagnostic; hardware facts are recorded as observed; no untested configuration is claimed as validated.

`docs/acceptance/G5-macos.md`, run once at the reviewed HEAD, about 20 minutes, the owner playing:
1. **Lives and respawn:** lose a life (shield on respawn, upgrade reset, HUD), lose them all (1P game over, 2P continues with one player).
2. **Scoring:** kill each archetype, take a power-up, watch the HUD; start with `--score=19800` and cross 20,000 for an extra life.
3. **Carriers and the six power-ups:** `--powerups=helmet,shovel,clock` then `--powerups=grenade,star,tank` in 2P: carrier flash readability, pickup readability, each effect, the shovel warning and restoration, the clock tint.
4. **Campaign:** clear stage 01 into stage 02 with lives, score and upgrades kept, then the tally, the game-over and the campaign-complete overlays.
5. **Presentation judgement** on a real display: icons, shield, carrier flash in all three flash modes, tally.
6. One line each: restart feel (the hitch, §9) and anything that looked wrong, with an F8 recording.

**One session, no sequence.** Exactly one consolidated native gameplay session, which also carries the art verdict (§8.7) and the restart observation (§9). Focused instrumentation of stage initialisation (`--restart-profile`, §9) may be switched on during it; it adds no step and needs no second run.

**Not required, and not to be added:** a repeated native gate, a mandatory sequence of long native soaks, a 1440p run, gamepad testing (G6) or any display change. If the owner wants an optional 60-second `--perf` preflight at the end of the session, the runner is unchanged. **G4 is not reopened:** its acceptance stands as recorded (`00ca8a3`), and the G4-only exception D-R1 remains historical and does not carry into G5. The open release risks (§15) stay open, tracked and not gated by G5.

**Result (2026-12-11, owner, at `84726035c3b2dd2c1941106c9efde4d20198e777`).** Native gameplay checks 1–6 PASS; 7 APPROVED from the art sheet only (native Campaign Complete not reached); 8 NOT TESTED (separate native art assessment); balance challenging but fair; no tuning changes; no notes. The updated artwork was approved by the independent reviewer from the sandbox PNG sheets and is accepted for G5 without a claim of native art validation. Restart observation: no noticeable hitch, subjective only, not proof that D-R3 is resolved. Details: `docs/acceptance/G5-macos.md`, `docs/evidence/G5.md` §11.

## 12. Performance posture

- **Budgets** stay as in G4 (G4's D-R1 exception is historical and does not apply): draw submission p95 ≤ 4 ms, draw calls ≤ 100, canvas switches ≤ 12, no new canvas or pass.
- **Main risk: draw calls.** The native peak was 81 of 100 with the HUD about 30 calls. Added: a power-up (1), shield overlays (≤ 2), carrier-tinted enemies (same call count, different texture: up to 3 extra batches), the HUD (score digits, icons, bars). Mitigations: the new HUD text goes through batched sprites, carrier and clock tints share one derived image per sprite, shield overlays and the power-up draw from the items atlas in at most four batches in all (one per layer: tank shields, power-up above the canopy, shade silhouettes, HUD icons), measured by the worst-case frame; the structural budgets are unchanged [implementation finding, flagged for the independent review], stamps go into the existing stamp atlas.
- **Structural proof in the sandbox:** the worst-case frame of §10 counts draw calls and canvas switches; a deterministic `stage02-2p` rules-2 workload (the bot also collects power-ups in line of sight) provides coverage counters (pickups, kinds, shield time). Native timing is judged only if the owner chooses to run the optional preflight.
- Presentation work per tick allocates nothing new (pools and derived images are built at stage load).
- **Hardware independence (`docs/HARDWARE_INDEPENDENCE.md`):** no budget, test or acceptance step assumes a refresh rate, monitor, DPI or OS setting (§11). Native timing, if the owner chooses to measure it, is reported with the observed display facts and judged against the unchanged structural budgets.

## 13. Owner decisions

Preliminary review of 2026-12-10 (§0.1). "In principle" means the final approval of the item comes with the plan's final approval.

| # | Decision | Outcome |
|---|---|---|
| D1 | **Replay compatibility** (§4.1, §7): a `rules` profile; legacy G4 behaviour frozen as `rules = 1`; all 11 goldens untouched; per-profile tuning id | **APPROVED**; C1 adds the full-semantics guarantee, one engine and explicit rejection of unknown profiles |
| D2 | **Lives, shield and elimination** (§5.2, §5.3): 3 lives including the current (cap 9), 2 respawns; level resets at the hit; shield 180 at stage start and at respawn; an out player stays out for the campaign; defeat by `players_out` has the same precedence as the HQ over victory; score cap 999,999; extra life every 20,000 per player. Initial UNV durations: helmet 600, clock 600, shovel 1200 + 180 warning, tuned in the native session | **APPROVED**; C4 adds §5.2.1 |
| D3 | **Power-up drops** (§5.4, §5.5): uniform kind from a separate seeded item stream; a drop replaces the uncollected power-up; a carrier's placement removes it; no timeout; grenade-killed carriers drop nothing; placement on reachable tiles; repeated pickups refresh, never stack | **APPROVED in principle**; C2 adds §5.5.1–§5.5.5 |
| D4 | **Shovel and invariant 9** (§5.6): the 8-block, 32-cell enclosure; whole-block conversion; a block waits while a tank overlaps it; bullets never defer; every block restored to fresh brick at expiry; the amended invariant text | **APPROVED in principle**; C3 rewrites §5.6 (see the corrections list in §0.1) |
| D5 | **Campaign foundation scope** (§6): session and carry; per-stage replays with a `carry` header; `config/campaign.lua`; tally, game-over and provisional campaign-complete overlays; debug keys and dev entry arguments | **APPROVED**; C5 adds §6.1.1 (F8 records one stage) |
| D6 | **Art** (§8.3, §8.4): a new `items` atlas, the four frozen atlases untouched, carrier and clock tints derived at run time | **APPROVED**; C6 replaces "no art round" with one consolidated review (§8.7) |
| D7 | **ROADMAP G5 "difficulty curve"**: defer to G7 balancing; keep the G4 spawn-interval formula and the accepted tuning | **APPROVED**; the ROADMAP rows are amended in this PR |

The restart-hitch approach (§9) is an assessment with a bounded proposal, not a decision. The review kept it: the instrumentation may be used during the single native session (§11).

## 14. Work order, complexity and risks

### 14.1 Work packages

| WP | Content | Model | Size |
|---|---|---|---|
| 0 | Contract commit (§17) on approval | Sonnet | S |
| 1 | `rules` registry (`rules.lua`) and profile, tuning keys and per-profile id, replay header and validation, legacy proof (frozen checkpoints, RNG state and event digests, mutation) | Sonnet (focused tests; no Opus gate) | M |
| 2 | Lives, shield, elimination, defeat reasons; scoring, extra lives, tally | Sonnet | L |
| 3 | Carriers, item stream, placement, drops; the six power-ups and timers; pickup phase | Sonnet | L |
| 4 | Shovel, invariant 9 amendment, the V-S validator rule per F2 (checked on both stages first) | Sonnet (focused tests; no Opus gate) | M |
| 5 | Campaign session, carry, seeds, chain test; app phases and dev entry | Sonnet | M |
| 6 | `items` art, derived tints, effects, HUD, overlays, items view, the review sheet tool (§8.7) | Sonnet | L |
| 7 | Goldens, fuzz, mutations, smoke pins, render-check, worst-case frame, workload | Sonnet | M |
| 8 | Restart-hitch attribution and staged preparation (§9) | Sonnet | S–M |
| 9 | Gate, evidence, review sheet, Draft PR; consolidated independent review (ChatGPT) and one fix pass | Sonnet; review: ChatGPT | M |

**[Final workflow]** WP1 and WP4 decide the invariants, but the owner's Fast Track removes their separate Opus gates: they are covered by focused tests (the frozen legacy proofs, the F2 counterexample, the transition table) and by the single independent review. Escalate to Opus only for a genuinely difficult technical blocker.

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
| Art quality of six new icons from the AI pipeline | one consolidated review (§8.7), judged natively, one bounded fix pass; owner can commission later (ART_DIRECTION §7) |
| A stage whose enclosure closure disconnects the map (V-S) | checked on both stages in WP4 before anything builds on it; a failure goes to the owner |
| Hitch not divisible | measured first; the transition still ships without the staging |
| Forced `item_kinds` or dev args misused as cheats | recorded in the replay header, never in a shipped default, listed as dev options |

## 15. Release risks carried from G4 (status)

The G4-only exception D-R1 stays historical and does not carry into G5; G4 is not reopened. The risks below remain open and are tracked, not gated, by G5. **Status after owner acceptance (2026-12-11): all rows below are still open.** The owner's "no noticeable hitch" restart observation is subjective and does not close D-R3.

| Risk | G5 treatment |
|---|---|
| 1440p native performance validation | Open. G5 only adds the structural draw-call proof (§12); the validation stays pre-release (G9) |
| Frame-pacing investigation | Open, untouched |
| N3 benchmark display selection | Open, untouched (no runner change in G5) |
| Stage-restart hitch (D-R3) | Assessed in §9; attribute first, stage only if divisible; confirmed in the one native session (optional `--restart-profile`) |
| Presentation interpolation (D-R4) | Deferred to G8, untouched |
| Five-tick catch-up limit (D-R2) | Unchanged |

## 16. Documentation to produce with the implementation

`docs/evidence/G5.md` (sandbox evidence and the mutation, fuzz and gate results, kept separate from native), `docs/evidence/G5/art/` (the review sheet of §8.7, sandbox evidence), `docs/acceptance/G5-macos.md` (§11), `tools/g5_mutations.sh`, asset manifest and PROVENANCE entries, README controls and dev arguments.

## 17. Contract amendments committed on approval (not yet)

- **GAME_DESIGN:** §4.5 (placement, replacement, durations, refresh, grenade and carrier rules), §4.6 (lives, shield, elimination, scoring, extra lives, defeat reasons), §6 and Q10 note (campaign session), §8 (event catalogue of §5.7), §9 (Q-answers recorded), §10 (invariants 4, 5, 9 amended; 11–13 added; the sentence "The G5 shovel will amend this invariant" resolved).
- **TECHNICAL_DESIGN:** §5 (the G5 tick order of §5.1, hash tags 131, 141, 301, the item stream, `rules`), §6 (shield and shovel contact rules), §7 (replay header `rules`, `carry`, `item_kinds`, per-profile tuning id), §9 (`config/campaign.lua`, the enclosure single source), §10 (new test rows).
- **ROADMAP:** the G5 and G7 rows (the "difficulty curve" amendment, D7) are already amended in the plan PR; the rest is committed with the final approval.
- **New in v2:** `rules.lua` and the profile registry (TECHNICAL_DESIGN §5, §7), the V-S validator rule (§9 and GAME_DESIGN §5), F8 and carry semantics (TECHNICAL_DESIGN §7).
- **ART_DIRECTION:** §3 power-up spec confirmed; §6 effects list items marked as built; forest concealment applies to carrier, Clock and shield effects (F4).
- **Final approval (2026-12-10, committed with the implementation branch before any gameplay code):** the contract changes above, now including F1 (invariants 4 and 4b), F2 (V-S), F3 (`item_kinds` in the hash) and F4 (grenade and presentation rules), and `docs/HARDWARE_INDEPENDENCE.md` referenced from AGENTS.md and CLAUDE.md.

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

-- G5, stage 02 entered from stage 01 (carry keys = exactly the participating slots; lives = 0 means out)
{ format = 1, rules = 2, stage = 2, players = 2, stage_id = "…", seed = <stage_seed>,
  carry = { [1] = { lives = 2, score = 3400, level = 1, kills = { 12, 4, 1, 0 }, pickups = 2 },
            [2] = { lives = 3, score = 2100, level = 0, kills = { 8, 3, 1, 0 }, pickups = 1 } }, … }
```
