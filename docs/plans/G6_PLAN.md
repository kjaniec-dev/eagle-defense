# G6 — Local co-op: implementation plan (v1, for owner review)

Status: **v2 (2026-12-11): FINAL PLAN REVIEW APPROVED WITH CLARIFICATIONS** at the reviewed HEAD `5dfb884531421ae261f7c33f6c5eee0e98f3f4d4` (G5 baseline `6bfb3d8704379546cd27891d191a36aaa612b5b9`). D1–D10 are approved (D6 refined by C1) and the clarifications C1–C5 of §17 are authoritative: where §1–§16 and §17 differ, §17 wins. The contract amendments of §15 are committed with the implementation on `g6/local-coop` (WP0). Implementation is authorised for the whole G6 scope; the merge, G7 and the native session are not.

**Final status (2026-12-12): owner gameplay and artwork acceptance APPROVED** at `d716bff04a6ace5dc8174cf4f3cca3075f71bc49` (Draft PR #10); results in §12 ("Result"). `stun_ticks = 180` is owner-approved (provenance `TUNED (owner, 2026-12-12)`, value unchanged). Not merged; G7 not started.

Base: `main` at `6bfb3d8704379546cd27891d191a36aaa612b5b9` (G5 squash-merged from PR #8). Plan branch: `g6/plan` (documentation-only Draft PR). Implementation branch: `g6/local-coop`, created from the exact reviewed planning tree (history preserved); the documentation-only Draft PR #9 is superseded by the implementation Draft PR, and the plan is not merged separately.

Workflow: **Product First / Fast Track**, as G5: plan → owner review → autonomous implementation by **Sonnet** (no separate Opus gates; Opus only for a genuinely difficult technical blocker) → focused tests while implementing → **one consolidated sandbox gate** → Draft PR → one consolidated independent review and one fix pass (outside this repository) → **one concise native co-op session** → owner acceptance → merge only on explicit authorisation. G7 is not started by anything in this document.

Sources read: GAME_DESIGN (§4.2, §4.5, §4.6, §6, §7, §8, §10), TECHNICAL_DESIGN (§3, §5, §6, §7, §10), ROADMAP, HARDWARE_INDEPENDENCE, AGENTS.md, CLAUDE.md, G5_PLAN (§4–§7, §10–§14, F1–F5), and the code: `src/sim/{sim,world,bullets,move,progress,rules,tuning,replay,campaign}.lua`, `src/input/{devices,mapper}.lua`, `config/{bindings,tuning}.lua`, `src/app/{app,args}.lua`, `src/app/states/arena.lua`, `src/render/{presentation,progress_fx,skin_flash,items_view,conceal,arena_view}.lua`, `src/ui/hud.lua`, the replay fixtures, and the LÖVE 11.5 `JoystickModule.cpp` (fetched from the `11.5` tag on 2026-12-11 for §7; sandbox evidence, read as data).

## 0. Summary for the owner

G6 is small because G5 already built almost all of co-op. Two players with independent bindings, lives, scores, upgrade levels, kill and pickup counters, elimination, shared-pickup arbitration, per-player extra lives and the 2P campaign carry all exist and are covered (§3). Two things are genuinely missing, and they are the whole milestone:

1. **Friendly-fire stun (§5).** Today a partner's bullet is consumed and reported as a friendly `tank_hit` with no effect ("until the stun arrives in G6", GAME_DESIGN §4.2). G6 makes it stun the partner for **180 ticks (3 s, UNV)**: no movement, no fire, no loss of lives, score or upgrade, and still a collision target. It is a new rules profile, **`rules = 3`**, so the 14 existing goldens, the rules-1 and rules-2 behaviour and the existing tuning ids stay byte-for-byte as they are (§6).
2. **Stable local input (§7).** `devices.lua` keeps pads in an ordered list, so removing P1's pad shifts P2's pad into P1; queued events of a removed pad are still delivered; a pad that is held when it (re)connects fires or moves at once; extra and unsupported pads are ignored without a word. G6 replaces the ordered list with **stable slot ownership** in a small pure module (`src/input/slots.lua`), leaves `mapper.lua` and its contracts untouched, and adds only a status line as feedback.

Four decisions carry most of the design, each with a recommended default in §13:

- **Stun starts on the next tick, symmetrically (§5.2).** A friendly hit marks the tank; the stun is applied in a new phase 6.5, after the timers. Neither player's own tick-T actions depend on tank order, mutual stuns are symmetric, and "stunned for exactly 180 ticks" has the same boundary shape as G5's timers.
- **Shields (spawn protection and Helmet) block the stun** (D3). A shielded player is exempt from every bullet; this also removes the only way a partner could stun-lock a fresh respawn. It is UNV and one line to flip.
- **Controller slots are sticky and explicit** (D6, D7). A pad keeps its slot while it is gone; a stranger never silently takes it; a (re)attached pad is ignored until it reads neutral.
- **Pad Start stops quitting the game** (D8). Today `Start` on P1's pad ends the session (`arena.lua` quits on `frame[1].pause_pressed`); with the pause screen in G8, G6 simply leaves the pad pause binding empty.

Also found while auditing (§3): TECHNICAL_DESIGN §7 says an SDL controller database is bundled at a pinned version. **No such file exists.** The game relies on the SDL mappings built into LÖVE 11.5. G6 proposes no new dependency and corrects the sentence (D9).

Presentation reuses everything: the existing `ice` tint ramp on the stunned tank ("freeze tint" is already in ART_DIRECTION's effect list), the existing effect row of the HUD, the existing status strip. No new art, atlas, shader, canvas or pass; the four frozen atlases are untouched.

Native validation: **one 15-minute session**, keyboard first, then whatever controllers the owner has. Every scenario that needs hardware the owner does not have is recorded **NOT TESTED**, never claimed. Physical two-controller validation stays an open release requirement (§12, §16).

## 1. Baseline

- G5 is **closed and merged**: PR #8, squash `6bfb3d8704379546cd27891d191a36aaa612b5b9`. Owner acceptance: native checks 1–6 PASS; Campaign Complete approved from the art sheet only; separate native art assessment NOT TESTED; balance "challenging but fair"; no noticeable restart hitch (subjective, D-R3 stays open); no tuning changes.
- Frozen references this plan must not move: tuning id **`26a231f3`** (rules 1) and **`15bc6fa1`** (rules 2); the 14 files of `tests/fixtures/replays/` (11 legacy rules-1 + 3 rules-2); the four G3 atlases; the draw-call (≤ 100) and canvas-switch (≤ 12) budgets and the N2 stamp-atlas batching.
- Baseline fingerprint of the 14 goldens, taken for this plan: `sha256sum tests/fixtures/replays/*.lua | sha256sum` = `05158ab361e0a8eccf12eac3f632093425ae70880a429f668bddbf26ab4b5756`. WP1 turns it into a per-file manifest test (§6.4).
- Policies in force: `docs/HARDWARE_INDEPENDENCE.md` (all ten points), AGENTS.md (scope, determinism, presentation, tests, evidence), CLAUDE.md model policy and the Polish-with-owner / English-in-repo rule.

## 2. Scope

**In scope:** friendly-fire stun (`rules = 3`); the stable device-slot model and its feedback; co-op regression verification; the stun cue and a controller status line; documentation and evidence.

**Explicitly out of scope** (each needs the owner): PvP modes; life sharing, stealing or revival; any new co-op mechanic; controller selection menus, full rebinding and controller-driven menu navigation (all **G8**); a pause screen (G8); a bundled controller database; rumble; per-player colours or art; new sprites, atlases, shaders, canvases or passes; tuning changes to anything accepted in G1–G5; the difficulty curve (G7).

## 3. Audit of the existing functionality

### 3.1 Co-op in the simulation (verified in code and tests)

| Capability | Where | Status | G6 action |
|---|---|---|---|
| Two players, ids = slot, spawns flanking the HQ; 1P has no P2 tank | `world.new`, `stage.init` | exists | none |
| Independent lives, score, upgrade level, kills, pickups, `next_extra`, `capped` | `prog.players[slot]` (`progress.lua`) | exists | regression pack (§8) |
| Per-player respawn after 60 ticks, 180-tick shield, level reset at the hit | `sim.lua` 6.3/7, `progress.player_lost` | exists | none |
| Elimination; the other player continues; `players_out` defeat; HQ wins a tie | `progress.player_lost`, `stage.outcome_phase` | exists | none |
| Bullets belong to the slot, survive the shooter's death; kill scores credit the bullet's slot | `bullets.hit_tank` (`kill_slot`), invariant 4/4b | exists | none |
| Shared power-up: the lowest present slot collects; each collection scores 500 | `progress.pickup_phase` | exists | none |
| Extra life per player at every 20 000 | `progress.award` | exists | none |
| 2P enemy cap 6, spawn interval ×75 % | `stage`, tuning | exists | none |
| 2P carry (`carry_out` → next stage entry), out player gets no tank | `campaign.finish_stage/advance`, `world.new` | exists | none |
| F8 recording of one stage with entry `carry`, `rules`, `item_kinds` | `session_recorder`, `replay.new_recording` | exists | header gains `rules = 3` |
| 1P: P2 input neutral for the sim and the recording | `arena.lua` `one_player_frame` | exists | none |
| **Friendly fire** | `bullets.hit_tank` | **consumed, `tank_hit { friendly = true }`, no effect** | **stun (§5)** |
| Same-sub-step rule: a hostile hit beats a friendly one on the same tank | `bullets.phase` (c) | exists, G1 review clarification 4 | preserved (§5.4) |
| A friendly bullet is not stopped by a shield; `shielded` is `false` for it | `bullets.hit_tank` (G5) | exists | D3 changes this **under rules 3 only** |

Findings that affect the plan:

- **F-1.** The 2P bot goldens contain heavy friendly fire: `stage01_g5_clear` (rules 2) has 36 player-on-player friendly hits, `stage01_win` (rules 1) 26 (measured by replaying the fixtures). Under rules 3 such a run would stun constantly, so the existing fixtures must never be replayed under rules 3 (they are not: a replay carries its own profile) and the rules-3 fixtures need a purpose-built scenario (§6.5).
- **F-2.** Arenas reject any `rules` value (G5 §4.1) and keep the G1 behaviour (friendly hit, no effect) forever. Stun is a campaign-stage rule; GAME_DESIGN §4.2 will say so.
- **F-3.** The app has about 20 `rules == 2` sites (13 in `src/app/states/arena.lua` plus the `ctx.rules or 2` default, 7 in `app.lua`, `perf.lua` and `render_check.lua`) that really mean "has a campaign session". Making rules 3 the live default means they must become a profile-capability test; this mechanical change is the largest regression risk of the milestone (§14.3).
- **F-4.** Two existing tests describe behaviour G6 changes by design and will be edited, not weakened: `tests/sim/rules_spec.lua` ("a future rules = 3 replay is rejected" becomes rules = 4) and `tests/input/devices_spec.lua` ("reassigns players after a pad is removed", which encodes the shifting bug). `tests/sim/rules_compat_spec.lua` selects the 11 legacy fixtures by "not named `_g5_`"; the filter gains `_g6_`.

### 3.2 Input (verified in `src/input/`, `config/bindings.lua`, `src/app/app.lua`)

| Item | Existing behaviour | Verdict |
|---|---|---|
| Two keyboard players | WASD/Space/Esc+P and arrows/RCtrl+KPEnter; every bound key polled; auto-repeat ignored | correct; keep |
| Event order and latching | chronological press events, stick after digital events, polled reconciliation with a fixed tie-break, a tap is held for one tick | correct; **contracts preserved untouched** |
| Stick | dead zone 0.35, release 0.25, switch margin 0.10, 4-way | correct; keep |
| Pad → player | `self.pads`, an ordered list; player = list index (≤ 2) | **bug F-5: removing the first pad shifts the second into P1** |
| Removed pad | `joystick_removed` deletes it from the list; events it queued earlier stay in `self.events` | **bug F-6: a queued fire press of a removed pad is still delivered (one phantom tick)** |
| Attach with a held button | `fire_pressed = fire and not st.fire` fires at once; a held D-pad moves at once | **gap F-7: no neutralisation** |
| Third and later pads, non-gamepads | silently ignored (`isGamepad()` false returns; index > 2 gets no player) | **gap F-8: no feedback; no defined behaviour** |
| Lone pad | becomes P1 and is merged with P1's keyboard | acceptable; becomes a decision (D6) |
| `pause` | the pad's `start` sets `frame[1].pause_pressed`; `arena.lua` calls `ctx.quit()` on it (dev build, no pause screen); P2's pause is ignored | **gap F-9: an accidental Start ends the session** |
| Focus loss | no handler | **gap F-10:** events queued while unfocused are delivered on return |
| Controller database | TECHNICAL_DESIGN §7: "an SDL controller DB bundled at a pinned version" | **doc error F-11:** no database in the repository (`git ls-files` has none; no `loadGamepadMappings`/`setGamepadMapping` call). LÖVE 11.5's built-in SDL mappings are what runs |
| Physical validation | G0 #11, G1 #7, G4 B7: gamepad **NOT TESTED** each time | carried as a release requirement |

LÖVE facts the design depends on, checked against the 11.5 source (`src/modules/joystick/sdl/JoystickModule.cpp`, tag `11.5`, fetched 2026-12-11):

- `addJoystick` **re-uses a disconnected `Joystick` object whose GUID equals the new device's** (first match in creation order), so a re-plugged pad normally comes back as the *same Lua object* with the *same `getID()`*. `getGUID()` identifies the model, not the unit.
- Therefore two identical-model pads that are both unplugged and then re-plugged in the opposite order may come back **swapped**; nothing in the API distinguishes them. This is recorded as a known limitation (§7.6) and an optional native check, never as a guarantee.
- `love.joystickremoved(joystick)` fires with the object; `joystickadded` may fire again for a pad already registered at start-up (the current idempotent add stays).
- Whether `getID()`/object identity survive a *process* restart is irrelevant: slot ownership lives only in memory for the session.

### 3.3 Presentation (verified)

- HUD P1/P2 panels exist with an **effects row** (a 9×9 icon, a bar and a label, box `{6, 178, 144, 16}`), drawn from `t.shield`.
- Tank tints derive at run time from the frozen `units` atlas (`skin_flash.get_tint`, ramps `red`, `white`, `crimson`, `ice`; `ice` is the Clock tint of enemies). They are part of the tank's own layer, so forest concealment applies by construction, and they emit no light or emissive stamp.
- Flash modes full / reduced / off (`progress_fx`, F10) have established looks: carrier ramp 12-tick halves (full), reduced without white, off steady.
- A transient status strip with a tick-counted TTL exists (`save_status`).
- No audio module exists yet; events are the interface for G7.

## 4. Minimal architecture changes

| Module | Change |
|---|---|
| `src/sim/rules.lua` | `SUPPORTED = {1, 2, 3}`; `has_progression(r)` (r ≥ 2) and `has_stun(r)` (r ≥ 3) so no caller compares against a literal 2 |
| `src/sim/tuning.lua`, `config/tuning.lua` | one new key `stun_ticks`; `G6_KEYS`; per-profile id (§6.2) |
| `src/sim/world.lua` | `stun`, `stun_pending` on every tank (default 0/false, hashed only under rules 3 when > 0); hash tag 142; invariant 14; `world.new` accepts `rules = 3` and shares the progression path with rules 2 |
| `src/sim/bullets.lua` | `hit_tank`: friendly hit on a present, unshielded player under rules 3 sets `stun_pending`; muzzle and in-flight paths share it |
| `src/sim/sim.lua` | phase 3 and 4 skip stunned players; **6.4** counts the stun down; **new 6.5** applies pending stuns; `player_lost` clears stun fields |
| `src/sim/move.lua` | one helper `freeze(t)` = `clear_ice` (existing) used when a stun is applied |
| `src/sim/progress.lua` | `timers` gains the stun countdown; `violations` gains invariant 14; `hash` unchanged apart from tag 142 in the tank loop |
| `src/sim/replay.lua` | `rules = 3` accepted; `carry` / `item_kinds` allowed for rules ≥ 2; runner checks the stun-hold invariant (§5.8) |
| `src/input/slots.lua` (**new**, pure Lua) | the slot-ownership state machine (§7); no `love` |
| `src/input/devices.lua` | thin adapter: calls `slots`, purges events on removal, omits quarantined pads from the snapshot, exposes `status()` / `take_notices()` / `reset()` |
| `src/input/mapper.lua` | **untouched** |
| `config/bindings.lua` | pad `pause = {}` (D8) |
| `src/app/{app,args}.lua`, `states/arena.lua`, `perf.lua`, `render_check*.lua` | profile-capability tests instead of `== 2`; live default `rules = 3`; `--rules=3`; `focus` handler; notices into the status strip |
| `src/render/{progress_fx,layout,arena_view}.lua`, `src/ui/hud.lua` | stun tint for players, `stun` on the view tank, effect row shows STUN, status line |
| `tools/` | `gen_g6_replay_inputs.lua`, `g6_mutations.sh`, `update_goldens.lua` learns rules 3, fuzz learns `--rules=3` |

No new runtime dependency, no framework, no new canvas, shader or atlas. The simulation stays one shared engine: rules 3 reaches new code only through `w.rules >= 3` guards on top of the existing `w.prog` seams.

## 5. Friendly-fire stun: the contract (`rules = 3`)

### 5.1 Definitions

- A **friendly hit on a player** is a bullet of faction `player` overlapping the *other* player's tank (`hit_tank` with `b.faction == t.faction`, `t.kind == "player"`). A bullet never hits its own tank (unchanged). Enemy-on-enemy friendly hits and turret/dummy cases are unchanged and never stun.
- `stun` (integer ≥ 0): ticks of stun left; `stun_pending` (boolean): a friendly hit landed this tick and is not applied yet. Players only; both default to 0 / false. `stun_pending` is always false between ticks.
- **Stunned** means `stun > 0` at the start of a tick's movement phase.
- `stun_ticks = 180` (was UNV; **owner-approved 2026-12-12** at the native G6 acceptance, provenance `TUNED (owner, 2026-12-12)`, value unchanged).

### 5.2 Tick order and boundaries

The rules-3 order is the rules-2 order with three additions, marked ★:

**(1) pickup → (2) AI → (3) movement ★ → (4) bullet spawn ★ → (5) bullet phase ★ → (6) removals: 6.1 bullets, 6.2 awards and drops, 6.3 player losses ★, 6.4 timers ★, 6.5 stun application ★ → (7) respawns → (8) spawner → (9) outcome → (10) events.**

- ★3: a stunned player is skipped by `move.tank_tick`: no movement, no snap, **no facing change**, no ice processing.
- ★4: a stunned player's `fire_pressed` is ignored. The press is **lost, not buffered**; the bullet limit and bullets already in flight are unaffected.
- ★5: `hit_tank` sets `stun_pending` for an unshielded present player (§5.4); everything else about the hit is as in G5 (bullet consumed, `tank_hit { friendly = true }`).
- ★6.3: a player who loses a life has `stun` and `stun_pending` cleared with the hit.
- ★6.4: `stun` counts down by one per tick for tanks with `stun > 0`, in slot order, after the shield countdown; reaching 0 emits `effect_expired { effect = "stun", slot }`.
- ★6.5: for each present player in slot order with `stun_pending`: `stun = stun_ticks` (a full refresh, never a stack), `move.clear_ice(t)`, `stun_pending = false`, `player_stunned` emitted.

**Boundary table** (stun applied in tick `T`, `D = stun_ticks`): the stunned phases see `stun` = D at tick T+1 and 1 at tick T+D; 6.4 of tick T+D brings it to 0. The player is therefore **stunned for exactly the ticks T+1 … T+D** (D ticks), moves again in phase 3 of tick T+D+1, and may fire in phase 4 of tick T+D+1. `effect_expired` is emitted in tick T+D, `player_stunned` in tick T. Tests pin D−1, D and D+1.

**Why next-tick, applied after the timers.** A bullet resolves in phase 5, after the victim's own movement and fire of tick T. Applying the stun at once would make the result depend on tank order for muzzle impacts (P1's muzzle hit on P2 in phase 4 would stop P2's shot later in the same phase; P2's muzzle hit on P1 could not stop P1's earlier one) and would shorten the stun by one tick if the 6.4 decrement also ran in tick T. Deferring to 6.5 makes both players symmetric and gives exactly D stunned ticks.

### 5.3 What the stun does and does not do

| Aspect | Contract |
|---|---|
| Movement | none, for the whole stun. No snap, **no turn in place**, facing unchanged; a stunned tank's `x`, `y`, `facing` are constant (invariant 14b) |
| Fire | none; `fire_pressed` during the stun is dropped; a fire **held** through the end of the stun does not shoot (no auto-repeat, Q4); the first shot is a fresh press in tick ≥ T+D+1 |
| Held direction | a direction held through the end of the stun moves the tank from tick T+D+1 (input is polled state; nothing is "stored") |
| Lives, score, upgrade level, `hits`, kills, pickups | **unchanged** by a friendly hit (tested) |
| Collision | the player stays present, blocks tanks and the HQ exactly as before, and stays a bullet target; hostile bullets kill it (§5.4) |
| Own bullets | bullets already in flight keep flying and keep their owner; bullet limits are untouched |
| Pickups | **allowed while stunned** (pickup is positional, phase 1; effects such as Star or Helmet apply normally and do not cure the stun) |
| Shield timers, Clock, Shovel | unaffected; the shield keeps counting down during a stun |
| Ice | applying a stun **cancels an active slide** and clears `ice_dir` (`clear_ice`); a stunned tank stops dead, on or off ice, and after the stun starts from rest. Slide steps of tick T itself happened in phase 3 |
| Events | `tank_hit { friendly = true }` (phase 5, one per bullet), then in 6.4 `effect_expired { effect = "stun" }`, then in 6.5 `player_stunned` (§5.7) |
| Recording | the InputFrame records the keys as pressed; the simulation ignores them. The replay format is unchanged |

### 5.4 Precedence, shields and simultaneous hits

The G1 rule is preserved verbatim: **a tank is hit at most once per bullet sub-step; every overlapping bullet is consumed; the effective hit is the first hostile bullet, and only when every overlapping bullet is friendly is the first friendly bullet effective.** Consequences, each a test:

| Situation | Result |
|---|---|
| Friendly + hostile bullet, **same sub-step**, no shield | the hostile hit is effective: life lost, level reset, **no stun**; the friendly bullet is consumed silently (G1 precedence) |
| Friendly in sub-step *k*, hostile in a **later** sub-step, same tick | the stun was only *pending*; the hostile hit makes the player `hit_pending`; 6.3 loses the life and clears `stun_pending`. Net: life lost, no stun |
| Friendly in sub-step *k*, hostile in a **later tick** (player stunned) | the stunned player is still a target: the hostile hit kills it (life lost); `stun` cleared; the respawn starts unstunned |
| Hostile hit in sub-step *k*, friendly in a later sub-step | the player is no longer a collision target after sub-step *k* (existing rule): the friendly bullet passes through; no stun |
| Hostile bullet absorbed by a shield, then friendly | the shield absorbs the hostile bullet (no effect); the friendly bullet is shield-blocked too under D3 (below): no stun |
| Two friendly bullets, same sub-step or several sub-steps of one tick | one `stun_pending`; one `player_stunned` per tick; one refresh |
| P1 stuns P2 and P2 stuns P1 in the same tick (muzzle or flight) | both pending; both stunned at 6.5; symmetric |
| Friendly bullet reaches a **respawning** (absent) player | not a target; passes through |
| Friendly bullet reaches an **eliminated** player's slot | no tank; passes through |

**Shields (D3, recommended).** Under rules 3 a player with `shield > 0` at the moment of impact is exempt from **every** bullet: a hostile bullet is consumed with no effect (G5, unchanged) and a friendly bullet is consumed with `tank_hit { friendly = true, shielded = true }` and **no stun**. The shield value read is the one the tick starts with (the 6.4 countdown runs after phase 5), so the spawn shield and the Helmet protect for their full observed D ticks. Alternative if the owner disagrees: shields do not block the stun (the G5/G4 behaviour of the friendly path, where `shielded` stays `false` for a friendly hit); one condition in `hit_tank`.

### 5.5 Repeated hits (D2)

A friendly hit on an already stunned, unshielded player **refreshes the stun to the full `stun_ticks`** from tick T+1; it never stacks beyond D and never extends past D from the latest hit. The refresh in tick T+D (the last stunned tick) is applied after 6.4 has emitted `effect_expired`, so the events are `effect_expired`, then `player_stunned { refreshed = false }` (the counter was 0 when applied) and the stun is continuous: the world state, which the presentation reads, never shows a gap. Alternative if the owner prefers it (D2): no refresh while stunned (the bullet is consumed, `tank_hit` only).

A determined partner can chain stuns on a stationary victim. That is the nature of a stun that cannot kill, requires the shooter to keep aiming, and is bounded by the partner's own bullet limit; no immunity window is added (it would be a new mechanic).

### 5.6 Death, respawn, elimination, stages

- A life lost clears `stun` and `stun_pending` (6.3). A respawn creates a player with `stun = 0` and the existing 180-tick shield. An eliminated player has no tank and no stun.
- `stun` is **not** carried: `carry` has no such field, a stage entry (fresh or from a carry) and F2 retry start unstunned, and so does `campaign.finish_stage`'s `carry_out`.
- Once an outcome is set, `sim.step` only advances the tick (unchanged): stun counters freeze with the world, and the app stops stepping a finished rules-≥2 stage. A stun in progress at the outcome has no effect on the tally or the carry.
- The Shovel's "a block waits while a tank overlaps it" is unchanged; a stunned tank overlaps like any other.

### 5.7 Events (additive; rules 1 and 2 emit none of them)

| Event | Fields | When |
|---|---|---|
| `tank_hit` (existing) | unchanged; under rules 3 `shielded` is also `true` for a shield-blocked friendly hit | phase 5 |
| `effect_expired` (existing) | `effect = "stun"`, `slot` | 6.4, natural expiry only (not on death) |
| `player_stunned` (name already in GAME_DESIGN §8) | `tank`, `slot`, `by` (shooter tank id), `by_slot`, `ticks` (= `stun_ticks`), `refreshed` (`stun > 0` before this application), `x`, `y` (the tank's box) | 6.5 |

Presentation and the future audio module consume these and never write to the world.

### 5.8 Hash and invariants

- **Hash.** Under `w.rules >= 3`, in the tank loop after tag 141 (shield): `if t.stun > 0 then h:int(142):int(t.stun) end`. Nothing else is added: `stun_pending` is transient (always false when hashed), and the profile tag 301 already folds `w.rules`, so a rules-3 world never collides with a rules-2 world, even at tick 0. Rules-1 and rules-2 worlds hash exactly as before (the tag is guarded by the profile, not only by the value).
- **Invariant 14 (new, GAME_DESIGN §10).** (a) every tick: `0 ≤ stun ≤ stun_ticks`; `stun > 0` implies a present player of a rules-3 world; `stun_pending` is false; an out player has no stun. (b) across a tick (a tick-pair check like 4b, run by the replay runner, scenarios and fuzz): a tank with `stun > 0` at the start of the tick ends it with the same `x`, `y`, `facing`, and no `shot` event names it, **unless** it was lost (hit) in that tick.
- Invariants 3–13 keep holding every tick: a stunned tank is an ordinary present tank for collision.

## 6. Rules-3 compatibility strategy

### 6.1 Policy

G5's immutable-profile policy applies: **a merged rules number is immutable; G6 adds rules 3.** `rules.SUPPORTED = {1, 2, 3}`; the sim default stays 1 (an absent header is rules 1 forever); unknown values (0, 4, 2.5, "3", …) are rejected by every entry point (`world.new`, `replay.check/run`, `tuning.id`, `--rules=`) and never defaulted. The **live app default becomes 3** (as it became 2 in G5): `love . --stage=1 --players=2` plays rules 3; `--rules=2` and `--rules=1` still reproduce G5 and G4 behaviour. One engine serves all three profiles.

### 6.2 Tuning identity per profile

`stun_ticks` is the only new key (`tuning.G6_KEYS`). `tuning.id(values, version, profile)`: rules 1 hashes the G1–G4 key set (excluding `G5_KEYS` and `G6_KEYS`), **rules 2 hashes every key except `G6_KEYS`**, rules 3 hashes every key. Frozen references: `26a231f3` (rules 1) and `15bc6fa1` (rules 2) become literals in a test. A test overwrites `stun_ticks` with garbage and replays all 14 goldens (unchanged ids and checkpoints); another changes any G5 key and requires the rules-2 and rules-3 ids to change and the rules-1 id not to. `tuning.load()` returns `ids[1..3]`.

### 6.3 Replay header

Additive; `format` stays 1.

| Field | Meaning |
|---|---|
| `rules` | `1` (or absent), `2` or `3`; arena replays still must not carry it; rules ≥ 2 requires `stage` |
| `carry`, `item_kinds` | allowed for rules 2 **and** 3, with the G5 validation unchanged; rejected under rules 1 |
| `tuning_id` | the per-profile id (§6.2) |

No new header field is needed: the stun state is entirely derived from the inputs. Recordings made by the live app (F8, `session_recorder`) carry `rules = 3`. Appendix B shows an example.

### 6.4 Proofs that the legacy behaviour is unchanged

1. **Byte-for-byte fixtures.** `git diff main -- tests/fixtures/replays/` must be empty (also stated in the PR). A new test holds the **sha256 of each of the 14 files** (`tests/fixtures/replays.sha256.lua`, derived from `main`) and fails on any difference; the G5 tests only froze checkpoints, never the bytes.
2. **Frozen behaviour.** The existing frozen checkpoint, RNG-state and event-digest proofs (`rules_compat_spec`, `g4_frozen_checkpoints`, `legacy_frozen`) continue to pass untouched for the 11 rules-1 fixtures; a rules-2 analogue freezes the same three things for the 3 `_g5_` fixtures (taken from `main`, `tools/freeze_legacy.lua`).
3. **Garbage keys.** `stun_ticks` set to garbage changes nothing under rules 1 or 2.
4. **Differential rules 3 vs rules 2.** For every golden input that contains no friendly player hit (`stage02_g5_carry`, `stage02_g5_defeat`; the 2P `stage01_g5_clear` has 36 and is excluded by a precondition check), the same InputFrames run under rules 3 produce the **same event stream and the same tank, bullet, power-up and score state on every tick** (the hash differs only through the profile tag). This proves rules 3 is rules 2 plus the stun and nothing else.
5. **No leakage.** A rules-2 world never carries `stun` hashed, never emits `player_stunned`, never skips a movement or fire; a mutation hard-wires the guard open and must be detected.
6. **Cadence and purity.** `cadence_spec` and `presentation_purity_spec` gain the rules-3 fixtures (the sim hash is identical at 60–240 Hz, jittered and stalled frames; the world, RNG and events serialise identically before and after every presentation update and draw).

### 6.5 New rules-3 fixtures (names contain `_g6_`)

Authored by `tools/gen_g6_replay_inputs.lua` (scripted frames plus the deterministic stage bot, a seed scan for the predicates, the G5 generator's method), checkpointed by `tools/update_goldens.lua` (which learns rules 3). They are **new files**; no existing file is touched or regenerated.

| Fixture | Setup | Must contain (asserted by the generator and by a spec) |
|---|---|---|
| `stage01_g6_friendly_fire` | stage 01, 2P, fresh session | a scripted **actual friendly-fire exchange**: P1 stuns P2; P2 holds direction and fire through the stun (ignored); expiry at T+D; a refresh by a second hit; a mutual stun; a spawn-shield-blocked friendly shot; no change of lives, score or level; every invariant each tick |
| `stage02_g6_stun_hostile` | stage 02, 2P, entry from a carry (lives 2/3, levels 1/0) | a stunned player later destroyed by an enemy bullet (stun cleared, life lost, respawn unstunned, shield); the other player keeps playing; the stage's `carry_out` has no stun |
| `stage01_g6_solo` | stage 01, 1P, rules 3 | P2 input neutral; the run plays like rules 2 (no stun event possible); proves the 1P path on the new profile |

Coverage that a golden cannot guarantee by luck (every boundary, every cell of §5.4) is proved by scenario tests, as in G5.

## 7. Local input and controllers

### 7.1 Principles

- Everything in this section lives **outside the authoritative simulation**. Device identity, connection state, slot ownership and quarantine never enter the sim, the hash or a replay; replays keep recording the normalised InputFrames. LÖVE gamepad API only (`isGamepad`, `isGamepadDown`, `getGamepadAxis`, the `joystick*` and `gamepad*` callbacks); no new dependency.
- `mapper.lua` is **not modified**. The dead zone, hysteresis, last-pressed-wins and tap-latching contracts hold by construction: `devices` decides *which pads exist for which slot and when*, then hands the mapper the same raw snapshot shape as today (`pads[slot]` absent means no pad).
- No logic depends on render cadence: ownership changes happen in the callbacks, neutrality is evaluated once per tick sample, notice lifetimes count ticks.

### 7.2 The slot model (`src/input/slots.lua`, pure)

State per slot 1–2: `owner` (a pad object or nil), `ever` (boolean: the slot has had an owner). Per attached pad: `state` ∈ `unassigned`, `quarantined`, `active`; `slot` (nil when unassigned). A pad's identity is **the Joystick object itself** (`==`); `getID()`, `getGUID()` and `getName()` are used only for notices and tests. The module takes abstract pad objects, so busted drives it with mocks.

Rules:

- **R1 Attach.** `joystickadded(js)`: ignored if already attached (idempotent, covers the start-up re-announcement); a non-gamepad becomes an `unsupported` notice and is otherwise ignored (F-8, §7.5).
- **R2 Restore.** If `js` is the recorded owner of a slot, it returns to that slot, `quarantined`. This is how a re-plugged pad gets its own slot back, whatever happened to the other pad meanwhile.
- **R3 Auto-claim.** Otherwise, if some slot has **never had an owner**, `js` takes the lowest such slot, `quarantined`. The first pad of a session becomes P1, the second P2 (the current behaviour), but by ownership, not by list position.
- **R4 Spare and join.** Otherwise the pad is `unassigned` (a spare). While unassigned, **only its fire button counts**: pressing it (after the pad reads neutral once) claims the lowest slot whose owner is **not currently attached** (a vacated slot), transferring ownership (the previous owner object becomes a spare if it returns), and goes `quarantined` until neutral. The claiming press itself is consumed, never delivered as a shot. This makes any takeover an explicit, visible action.
- **R5 Detach.** `joystickremoved(js)`: the pad leaves the attached set; **its slot keeps `owner = js`** (reserved), so nobody shifts; all of its not-yet-sampled events are **discarded** (F-6); any held state disappears with it (the snapshot simply has no pad, so the mapper releases its directions, fire and pause on the next sample, exactly as for a keyboard key release).
- **R6 Quarantine.** An attached pad that is `quarantined` contributes nothing (no snapshot, no events) until one sample finds **every bound gamepad button up and the stick inside the dead zone** (`mapper.stick_direction(x, y, nil, cfg) == nil`); then it is `active` and a `ready` notice is emitted. A (re)attached pad with a button held therefore causes no shot, no movement and no pause.
- **R7 Reset.** `devices:reset()` (window focus lost, F-10) drops all queued events and puts every attached pad back in `quarantined`; keyboard keys are polled and need nothing.
- **R8 Keyboards** are not devices: both keyboard layouts are always live for their slots, in every configuration.

Arbitration inside a slot is the mapper's, unchanged and now documented as the contract: the slot's keyboard keys, D-pad buttons and left stick all feed one press-order stack; digital press events are applied chronologically; a newly engaged stick direction counts after the interval's digital events; polled-only simultaneous directions break ties by the fixed order up, down, left, right (the later wins); a direction neither held nor pressed leaves the stack and restores the previous one; a press-and-release inside one interval still holds for one tick.

### 7.3 Configurations

| Configuration | Result |
|---|---|
| Two keyboard players | P1 WASD/Space, P2 arrows/RCtrl or KPEnter. No device logic involved |
| Keyboard + one pad | the pad is auto-claimed to **P1** (D6); P1 therefore has keyboard and pad, P2 keeps the arrow keys. Choosing the pad as P2 is a G8 menu feature |
| Two pads | first attached → P1, second → P2; each also keeps its player's keyboard keys (existing) |
| One pad of two unplugged | the other pad stays in its slot; the vacated slot is reserved; that player's keyboard still works |
| Re-plug of the same pad | restored to its slot, quarantined until neutral (R2, R6) |
| A different pad while a slot is reserved and the other is empty | goes to the **empty** slot (R3); it never silently takes the reserved one |
| A different pad when both slots are owned | unassigned; its fire press claims a slot **whose owner is detached** (R4) |
| Third and later pads | unassigned spares; they never drive a player unless they claim a vacated slot |
| Unsupported controller (`isGamepad() == false`) | ignored with a visible notice; no raw-joystick fallback in G6 |

~~Known limitation (D6): with one pad in a 1P session, replacing it by another model puts the replacement in the never-owned slot 2.~~ **Superseded by C1 (§17.2):** slot assignment is aware of the participating player count; in 1P a different controller is never auto-assigned to the inactive P2 and a neutral spare can claim a vacant P1 by pressing fire. No restart is needed.

### 7.4 Pause and quit (D8)

`bindings.gamepad.pause` becomes `{}` for G6, so a pad's Start cannot quit the dev build; Esc/P on the keyboard keeps its current behaviour until G8 adds the pause screen and restores the pad binding. The mapper's `pause_pressed` contract is untouched and still tested with keyboard bindings.

### 7.5 Feedback

`devices:take_notices()` returns deterministic strings (`P1 PAD READY`, `P2 PAD LOST`, `P2 PAD BACK`, `PAD 3 SPARE: PRESS FIRE TO JOIN`, `UNSUPPORTED PAD`, `PAD NEUTRAL FIRST`), sanitised to the pixel font (uppercase ASCII, the model name truncated). The arena state pushes them into the existing status strip with a TTL counted in ticks. `devices:status()` gives the per-slot state for the strip and for tests. No menu, no modal, no sound.

### 7.6 Controller database and mappings (D9)

No database is bundled; LÖVE 11.5 carries SDL's built-in mappings and that is what the owner's pads will use. A pad SDL does not know is `unsupported` (notice); the player or tester can supply a mapping with SDL's standard `SDL_GAMECONTROLLERCONFIG` environment variable (documented in the README, no code). A bundled `gamecontrollerdb.txt` would add a third-party data file with its own provenance and licence entry; it is deferred until a real unsupported pad appears, and then tracked as an asset in `assets/manifest.lua` and `assets/PROVENANCE.md`. TECHNICAL_DESIGN §7's sentence is corrected on approval.

The identical-model swap limitation of §3.2 stays recorded: after unplugging two identical pads, LÖVE may hand the Joystick objects back swapped, and nothing can tell them apart without serial numbers.

## 8. Co-op regression scenarios

G6 verifies G5; it does not redesign it. The pack is `tests/sim/coop_spec.lua` plus parameterisation of existing specs over `{2, 3}` where behaviour must match (profile parity), each driving `sim.step` with InputFrames and asserting outcomes, invariants 3–14 every tick:

| # | Scenario | New or parameterised |
|---|---|---|
| C1 | independent lives, score, level, kills and pickups per slot over a stage | parameterised `lives_spec`, `score_spec` |
| C2 | one player eliminated while the other continues; the out player stays out, no tank next stage | parameterised |
| C3 | separate upgrade levels: P1 level 3 and P2 level 0 fire different speeds and limits; a death resets only the dead player's level | new |
| C4 | shared power-up: the lowest present slot collects; no double award; a stunned collector still collects (pickup while stunned) | parameterised + new |
| C5 | simultaneous hits: both players hit by hostile bullets in one tick, two kills credited to two slots in one tick | new |
| C6 | friendly stun then hostile damage (all four orders of §5.4) | new, rules 3 |
| C7 | stage clear and 2P campaign carry (stage 01 → 02): lives, score, level kept; stun not kept | parameterised `campaign_spec` + new |
| C8 | 1P: no P2 tank, neutral P2 input, no stun event is possible | parameterised |
| C9 | stage-entry and finished-stage recording: a rules-3 session writes `rules = 3`, the entry `carry`, replays to the saved tick and verifies | parameterised `campaign_flow_spec` |
| C10 | no life sharing, stealing or revival: lives change only by loss, the Tank pickup, or a score extra life (a test asserts the set of events that change `lives`) | new |

## 9. Presentation

All reuse; no new art, atlas, shader, canvas or pass (the four frozen atlases are checked by their existing hashes).

- **Tank cue.** `progress_fx.tank_ramp` returns the existing **`ice`** ramp for a player with `stun > 0`, via `skin_flash.get_tint` (derived at stage load from the frozen `units` atlas, texture memory constant). Looks per flash mode, from the sim tick: **full** alternates ice tint and the normal sprite in 12-tick halves (a 24-tick period, 2.5 flashes per second, the carrier cadence, under the common three-flashes-per-second ceiling); **reduced** alternates in 30-tick halves; **off** holds a steady tint (the cue is essential gameplay feedback and stays). The shield ring remains drawn above it.
- **Forest.** The tint is part of the tank's own layer, so under the canopy it shows nothing; it adds no light or emissive stamp, so lighting cannot reveal it; the existing concealment tests gain the stunned player.
- **HUD.** While a player is stunned the effects row shows the label **STUN** and a bar of `stun / stun_ticks` (ice colours, blinking per flash mode), in place of the shield readout; the shield ring on the tank still shows protection. The HUD is the player's own status and, like lives and shield, is not concealed.
- **Status line.** The §7.5 notices in the existing strip.
- **Palette risk.** `ice` on the P2 teal tank may read weakly; the consolidated art sheet (sandbox PNGs, the G5 method) decides, with `white` as the fallback ramp. This is an implementation finding to be reported, not an art round.
- **Structure.** The worst-case frame test gains two stunned players and a status line; budgets (draw calls ≤ 100, canvas switches ≤ 12, N2 stamp-atlas batching) are unchanged and asserted. Presentation work per tick allocates nothing new.

## 10. Hardware independence and performance

Per `docs/HARDWARE_INDEPENDENCE.md`: the simulation is 60 Hz and independent of render FPS; the stun is a tick counter; the cue reads the tick; pads are polled once per tick and their slot logic runs in event callbacks, with no frame counters or wall-clock; notices expire in ticks. No acceptance step requires a display change, a monitor or dock change, or particular hardware. Display facts in the acceptance record are filled as observed. Sandbox evidence (Linux, Xvfb, software GL, **mocked joysticks**) shows independence of the simulation from presentation and the correctness of the slot logic; it is **not** evidence of real controller behaviour, native rendering or pacing, and is labelled so. The historical G4 performance exception does not transfer.

## 11. Validation

**While implementing:** focused specs per work package, run alone.

**One consolidated sandbox gate** (`make check`, plus):

| Layer | Proof |
|---|---|
| Stun timing | scenario tests of every boundary (T, T+1, T+D, T+D+1), refresh at T+D−1, T+D and T+D+1, muzzle and in-flight, both orders, mutual stun, input held/pressed during stun, held fire at the end, held direction at the end |
| Collisions and precedence | every row of §5.4; the stunned tank blocks, is shot dead by a hostile bullet, passes friendly bullets only when absent |
| Shields, ice, lifecycle | spawn shield and Helmet block the stun; slide cancelled and never resumes; death, respawn, elimination, stage end, carry, F2 retry |
| Profile compatibility | §6.4 in full; rules-3 determinism (second LuaJIT process, 24 px and 32 px presentation, cadence, purity); `--rules=3` fuzz with random two-player input and invariants 3–14 every tick |
| 1P/2P regression | §8 |
| Devices (mocked) | `tests/input/slots_spec.lua` and `devices_spec.lua` with fake `love.joystick` objects (`isGamepad`, `isConnected`, `getID`, `getGUID`, `getName`, `isGamepadDown`, `getGamepadAxis`): two keyboards; keyboard + pad; two pads; remove the first pad (the second stays P2); remove and restore; restore after the other pad was replaced; a stranger never takes a reserved slot; spare join; third pad; unsupported pad; idempotent add; held button at attach (no shot, no move, no pause) and after release; stale events purged on removal; remove-then-add inside one interval; focus-loss reset; sticky identical-GUID objects |
| Input ordering | the existing mapper specs unchanged and green, plus mixed keyboard/D-pad/stick sequences across a reconnect; a short tap, a press-release inside one interval and a tap in quarantine |
| Presentation | `tests/render` for the stun ramp per flash mode (tick-driven, identical at any frame cadence), forest concealment, HUD row, no draw-call growth; `render-check` and the smoke gain one rules-3 2P pin that makes the real app execute a stun |
| Mutations | `tools/g6_mutations.sh` (same private-copy method as `g5_mutations.sh`), about 22 mutations: stun never applied; applied in-tick (179 ticks); not decremented; no refresh / stacking; movement not blocked; fire not blocked; fire buffered; facing changes; slide not cancelled; shield does not block (and the inverse under rules 2); friendly suppresses hostile; stun survives death or respawn or carry; `stun_pending` leaks; hash tag dropped; guard open in rules 2; id leaks into rules 1/2; slots shift; events not purged; quarantine skipped; reserved slot stolen; third pad auto-assigned; non-gamepad assigned |
| Structural rendering | worst-case frame draw calls and canvas switches; the four atlas hashes; shader-check unchanged |
| Documentation | the amendments of §15 only |

**Evidence kinds are kept apart** in `docs/evidence/G6.md`: *sandbox* (tests, Xvfb, llvmpipe), *sandbox mocked controller* (all device specs) and *native* (owner session). A mocked-joystick pass is never written as controller validation.

## 12. Native co-op acceptance (one session, about 15 minutes)

`docs/acceptance/G6-macos.md`, run once at the reviewed HEAD on the owner's normal hardware, display facts recorded as found, **no display change, no hardware purchase, no repeated gate, no soak**. Each item is PASS, FAIL or **NOT TESTED**.

| # | Needs | Check |
|---|---|---|
| A1 | keyboard | P1 shoots P2: tint and HUD STUN, P2 cannot move or fire for about 3 s (stopwatch not required), lives and score unchanged; at the end P2 moves and fires |
| A2 | keyboard | P2 holds direction and fire through the stun: nothing happens; no shot on release |
| A3 | keyboard | the hit on a respawn-shielded player does not stun; a hostile shot after a stun still kills |
| A4 | keyboard | the cue in full, reduced and off flash modes (F10); under forest only the HUD shows it, if a forest tile is reachable |
| B1 | one pad + keyboard | the pad drives P1 (D-pad, stick, A and B fire), arrows drive P2; Start does nothing |
| B2 | B1 | unplug: P1 falls back to the keyboard, no stuck input; re-plug while holding a button: ignored until released, then P1 again; the notices appear |
| C1 | **two pads** | P1 and P2 each on their own pad |
| C2 | C1 | unplug P1's pad: P2's pad stays P2; re-plug: back to P1, P2 undisturbed; a third pad (if present) does nothing until fire-join |
| D1 | two identical pads, optional | unplug both and re-plug in the opposite order: record which slot each takes (known limitation; informational) |

Each controller is recorded as observed (model, connection type). **If two physical controllers are unavailable, C1, C2 and D1 are recorded NOT TESTED**; B-items need one pad, A-items none. G6 can be accepted with NOT TESTED hardware rows, and **physical two-controller validation stays an open release requirement** (§16). Dev entry for speed: `love . --stage=1 --players=2 --rules=3`, F5 may shorten `stun_ticks` for an optional feel check; tuning changes are the owner's call.

**Result (2026-12-12, owner, at `d716bff04a6ace5dc8174cf4f3cca3075f71bc49`, Draft PR #10).** The authoritative row numbering is the one of `docs/acceptance/G6-macos.md` (A1–A6, B1–B5, C1–C4), which differs from the table above. Native gameplay (keyboard): **A1–A5 PASS**, **A6 APPROVED** (180 ticks, 3 s, is appropriate), **B5 PASS** (window focus loss and recovery). **B1–B4 NOT TESTED, C1–C3 NOT TESTED, C4 NOT TESTED** (no observation supplied); physical controller models were not supplied. Native artwork and HUD readability APPROVED; the **steady ice tint is the approved final G6 presentation**. Notes none; numerical tuning changes none. `stun_ticks = 180` is recorded as owner-approved 2026-12-12 (`config/tuning.lua` provenance `UNV` → `TUNED (owner, 2026-12-12)`; value, tuning ids and golden bytes unchanged). Evidence classes stay separate: native gameplay, mocked-controller tests (slot logic only) and sandbox rendering are never substituted for one another. Every untested physical-controller scenario remains an open pre-release requirement (§16), and the identical-model pad limitation stays.

## 13. Owner decisions

**All ten are APPROVED as recommended (2026-12-11), D6 refined by C1 (§17).**

| # | Decision | Recommended default | If not approved |
|---|---|---|---|
| D1 | Rules profile `rules = 3`; live default 3; rules 1 and 2 remain selectable and byte-stable; per-profile tuning ids | **Yes** | stun lands in rules 2 and regenerates the three `_g5_` goldens (not recommended: breaks the G5 policy) |
| D2 | Stun 180 ticks (UNV); **repeated hit refreshes to full, never stacks** | **Yes** | no refresh while stunned (bullet consumed, nothing else) |
| D3 | **Shields (spawn and Helmet) block the stun** (the friendly bullet is consumed) | **Yes** | stun passes through shields (the current friendly path) |
| D4 | Stun cancels an ice slide; no turn in place while stunned; pickups allowed while stunned; presses during stun are lost, not buffered | **Yes** (§5.3) | any single row can be flipped; each is one condition |
| D5 | Stun cue: `ice` tint blink on the tank, STUN in the HUD effect row, tick-driven; no new art | **Yes** | a different ramp (`white`) after the art sheet |
| D6 | Controller slots: sticky ownership, restore on re-plug, auto-claim of the never-owned lowest slot, join-by-fire for spares onto vacated slots; a lone pad drives P1; the 1P replacement limitation stays until G8 | **Yes** | a selection UI now (a G8 item) |
| D7 | A (re)attached pad is ignored until it reads neutral | **Yes** | accept the ghost fire/move on attach |
| D8 | Pad Start is unbound in G6 (no quit by accident) until the G8 pause screen | **Yes** | keep Start = quit |
| D9 | No bundled controller database; rely on LÖVE 11.5's SDL mappings; `SDL_GAMECONTROLLERCONFIG` documented; correct TECHNICAL_DESIGN §7 | **Yes** | bundle a pinned database now (new asset, provenance, licence entry) |
| D10 | One native session, hardware rows NOT TESTED when unavailable; physical two-controller validation is a release requirement | **Yes** | (none) |

Models: Sonnet is the primary developer for all work packages; no shader work, so Fable 5.2 is not needed; Opus only for a genuinely difficult technical blocker.

## 14. Work order, complexity and risks

### 14.1 Work packages

| WP | Content | Size |
|---|---|---|
| 0 | contract commit of §15 on approval, fixing the stale G5 text | S |
| 1 | `rules` 3, `stun_ticks`, per-profile ids, replay header, the sha256 manifest and frozen-id tests, rules-2 freeze | S–M |
| 2 | stun in the sim: phases 3–6.5, events, hash tag, invariant 14, tick-pair check; scenario tests for §5 | M |
| 3 | co-op regression pack (§8), `gen_g6_replay_inputs.lua`, three fixtures, differential rules-3 test, fuzz `--rules=3` | M |
| 4 | `slots.lua`, `devices.lua`, bindings, mocked-joystick specs | M |
| 5 | app wiring (`>= 2` refactor, default 3, `--rules=3`, focus, notices), tint, HUD row, status line, art sheet | M |
| 6 | mutations, cadence/purity extension, render-check and smoke pin, worst-case frame, evidence, Draft PR | S–M |

### 14.2 Complexity

About **0.5 × G5**: roughly 450–600 new lines in `src` (sim ≈ 180, input ≈ 230, app and presentation ≈ 150), 1,200–1,600 lines of tests and tools, 3 fixtures and about 22 mutations. The simulation change is small and local; the expensive parts are the exact-boundary tests and the `rules == 2` refactor.

### 14.3 Remaining risks

| Risk | Mitigation |
|---|---|
| Rules-2 or rules-1 behaviour drifts under the new guards | sha256 manifest, frozen checkpoints/RNG/events for all 14, garbage-key test, differential test, guard-open mutation |
| `rules == 2` sites missed in the app when the default moves to 3 | grep-driven checklist, `campaign_flow_spec` parameterised over 2 and 3, smoke and render-check pins for both profiles |
| Stun reads as too long or griefable in play | UNV 180 and D2/D3 alternatives; native feel check; tuning is one key |
| Identical-model pads may swap on re-plug (LÖVE reuses by GUID) | documented; optional native item D1; no claim made |
| Real controllers behave differently from mocks (chatter, drift, timing) | mocks are labelled; native B/C items; a drifting stick keeps a pad in quarantine and the notice says why |
| `ice` tint weak on P2 | art sheet and the `white` fallback |
| `joystickadded` ordering at start-up differs by platform | idempotent attach; start-up attach and re-announcement both tested |
| No pause screen yet | D8; pause is G8 |

## 15. Contract amendments committed on approval (not yet)

GAME_DESIGN: §4.2 friendly-bullet row (stun arrives with rules 3, campaign stages only, arenas unchanged); §4.6 friendly-fire row (the §5 contract in brief, UNV tags kept); §6 (`rules = 3`); §7 (pad assignment, quarantine, Start unbound until G8); §8 (`player_stunned` fields, `effect_expired` stun); §10 invariant 14. TECHNICAL_DESIGN: §5 (rules-3 tick, hash tag 142), §7 (slot model; the corrected controller-database sentence), §10 (new test rows). ROADMAP: G6 row. README: controls and `SDL_GAMECONTROLLERCONFIG`. No amendment is made by the planning PR except the ROADMAP bookkeeping below.

**Bookkeeping done in the planning PR (no contract change):** the ROADMAP G5 row now records the merge (PR #8, squash `6bfb3d8`), its stale "not merged / G6 not started" wording and the "11 legacy goldens" count are corrected to "14 files (11 + 3)"; the G5_PLAN status line records the merge; the ROADMAP G6 row points here; the physical-controller risk is added to the open release risks.

## 16. Release risks carried

Unchanged from G5 and still open: final 1440p native performance validation and the frame-pacing investigation (G9 at the latest), N3 benchmark display selection, D-R3 restart hitch, D-R4 presentation interpolation, D-R2 catch-up limit. **New for G6:** physical two-controller validation (G0 #11, G1 #7, G4 B7 and G6 C1/C2 are NOT TESTED or pending) is a **release requirement**: it must be PASS on the owner's hardware, or explicitly waived by the owner, before G9.

## 17. Owner approval and clarifications (2026-12-11; authoritative)

**Decision:** FINAL PLAN REVIEW: APPROVED WITH CLARIFICATIONS. Reviewed plan G6_PLAN.md v1, Draft PR #9, HEAD `5dfb884531421ae261f7c33f6c5eee0e98f3f4d4`.

### 17.1 Decisions D1–D10

D1–D10 are APPROVED, with the D6 refinement of C1.

- Rules 3 becomes the live campaign default. All rules-1 and rules-2 behaviour remains immutable.
- Stun duration 180 ticks, **UNV until gameplay acceptance**. Repeated friendly hits **refresh** the stun, never stack.
- Spawn protection and the Helmet **block** a friendly stun.
- Stun **starts on the next tick**, symmetrically. It cancels ice sliding and prevents movement, rotation and firing. Positional pickups remain allowed. Fire presses during a stun are lost, not buffered.
- Reuse the `ice` tint and the existing HUD effect row.
- Stable controller ownership and neutralisation; the pad Start button is unbound until G8; no bundled SDL mapping database; one concise native acceptance session.
- **No additional mechanics, no anti-griefing system, no life sharing, no tuning changes.**

### 17.2 C1 — Single-player controller replacement (refines D6)

Slot assignment is aware of the **participating player count** (`devices:set_players(n)`, `slots.set_participants(n)`, n = 1 or 2; arenas and 2P stages: 2; a 1P stage: 1).

1P (P1 is the only participating slot):
- A controller is auto-claimed (R3) only into a participating slot that has never had an owner. A different controller is therefore **never automatically assigned to the inactive P2**.
- A neutral, unassigned controller **explicitly claims a vacant P1** by pressing fire (R4, the existing press-to-join mechanism). A vacant slot is one whose owner is not currently attached (or that never had one).
- An **attached P1 owner cannot be displaced**: a spare's fire press does nothing while the owner is attached.
- No restart of the game is required to replace a disconnected controller with another model.

2P:
- Sticky slots as proposed: disconnecting P1 never shifts P2; a returning owner restores its reserved slot (quarantined until neutral) unless the slot was explicitly claimed by another controller in the meantime; a replaced former owner returns as a spare.

**Participating-count change** (`set_players`, deterministic and safe; the app never changes it mid-session today, a future menu may):
- Every pad is put back in quarantine and every queued pad event is dropped (neutralisation).
- 2 → 1: slot 2 stops participating. Its owner, if any, becomes an unassigned spare and the slot's ownership history is cleared (it is as if it never existed), so a later 1 → 2 starts slot 2 empty.
- 1 → 2: slot 2 becomes participating and empty. Controllers already attached as spares are **not** moved automatically; each may claim the empty slot by pressing fire (R4). A controller connecting afterwards is auto-claimed (R3) as usual. Slot 1's ownership never changes by a count change.
- The same count is a no-op.

No controller-selection UI is added; assignment menus remain G8.

### 17.3 C2 — Focus lifecycle

`Devices:focus(flag)` is wired from the real LÖVE `focus` callback through the application entry point (`App.focus`, dispatched by the custom `love.run` event loop; `App.run` hands every event to `App[name]`). The initial state is focused. The lifecycle:

- **Focus lost:** every pending gameplay input event is discarded; every attached pad goes back to quarantine; the keyboard is marked unfocused.
- **While unfocused:** key, pad-button and `isDown`-polled input contributes nothing. `sample()` returns an empty snapshot (no keys, no pads, no events), so the mapper produces a neutral InputFrame and clears its own direction stack, fire and stick state exactly as for a release. Key and button events arriving while unfocused are **dropped, not accumulated** for later delivery, and the application's keyboard shortcuts are not dispatched either. Joystick add/remove events are still tracked (the slot state must stay true), but never deliver input.
- **Focus returned:** keyboard state is reconciled against the polled state: every key that is **down at that moment** is held back (`suppressed`) until it has been observed up, so a key held through the focus change causes no phantom fire (no fresh edge) and no phantom quit or movement; a key pressed after the return behaves normally. Pads stay quarantined until a sample finds them neutral.
- The same rules apply to reconnected or quarantined pads: they contribute nothing until neutral.
- **No automatic simulation pause** is introduced. The simulation keeps ticking at 60 Hz with neutral input while unfocused. The pause system remains G8.

### 17.4 C3 — Slot handover and neutralisation

- The fire press that claims a vacant slot is **consumed exclusively by slot management**. It is not recorded as an input event, and the claiming pad is quarantined until it reads neutral, so the held fire button cannot become a shot through polled state either.
- Every recorded pad event carries its pad and the pad's connection **epoch**; the epoch advances on attach, detach, claim, focus loss and count changes. At sampling time an event is delivered only when its pad is still the active owner of the slot and the epoch matches. This covers: attach and detach within one sampling interval; disconnect and reconnect of the same object before the next tick; explicit replacement by a different controller; a returning former owner after replacement; several spare controllers pressing fire for one slot (the first press in event order wins, the rest stay spares); held D-pad, stick and fire during handover; independent keyboard input (never touched by slot logic).
- Stale pad state cannot cross ownership boundaries: a vacated or quarantined slot has no pad in the snapshot, so the mapper releases its directions, fire, pause, stick hysteresis and action-edge state on the next sample (per-slot state is overwritten by the neutral snapshot, never inherited).
- `mapper.lua` stays **unchanged**: the contracts are satisfied without a reset seam (the tests prove it: stick hysteresis and the fire edge across every handover case).
- **Identical-model limitation (recorded truthfully).** LÖVE 11.5 re-uses a disconnected `Joystick` object whose GUID equals the new device's GUID, and `getGUID()` identifies the model, not the unit. After two identical pads are unplugged and re-plugged in the opposite order they may come back swapped and nothing in the API can tell them apart. The game makes **no** physical identity guarantee beyond object identity.

### 17.5 C4 — Rules compatibility and deterministic events

- **Capability predicates** (`rules.has_progression(r)` = r ≥ 2, `rules.has_stun(r)` = r ≥ 3) decide shared progression and stun behaviour. **Exact profile identity** is kept wherever it matters: the profile is folded into the state hash, replay headers, the per-profile tuning id and fixture selection; it is never inferred from a capability.
- **Frozen references:** all 14 existing golden files byte for byte (sha256 manifest `tests/fixtures/replays.sha256.lua`, taken from the unmodified G5 baseline); rules-1 tuning id `26a231f3`; rules-2 tuning id `15bc6fa1`; rules-2 checkpoints, world and item RNG states, draw counts and event digests (`tests/fixtures/rules2_frozen.lua`, from the unmodified G5 baseline). The three new rules-3 fixtures are new files.
- **Explicit historical profiles:** the smoke targets, render-check goldens, benchmark and soak configurations and the fuzz and tool entry points that existed before G6 select their original profile explicitly (`--rules=1`, `--rules=2`); none relies on the application default, which is now 3.
- **`player_stunned` attribution.** When several friendly impacts reach one player in one tick, the stun is attributed to the **first effective friendly impact in resolution order** (muzzle impacts of phase 4 in tank order, then the phase-5 sub-steps in order, within a sub-step the first friendly bullet in bullet order). Later impacts of the same tick are consumed and reported as `tank_hit` but never change `by` or `by_slot`. There is one `player_stunned` per stunned player per tick, even when both players stun each other (two events, in slot order).
- **Last-tick refresh** (accepted from §5.5): a refresh in tick T+D yields `effect_expired`, then `player_stunned { refreshed = false }`, and a continuous stun.
- **Hash wording.** The rules profile participates in the state hash (tag 301 folds `w.rules`); a rules-3 world therefore hashes differently from a rules-2 world in the same state. This is a 32-bit hash: nothing here claims that collisions are mathematically impossible.
- **Unknown rules values are rejected** by every entry point (`world.new`, `replay.check/run`, `tuning.id`, `--rules=`): 0, 4, 2.5, "3", true, NaN and so on.

### 17.6 C5 — Controller evidence and release requirements

- **Mocked joystick tests are sandbox evidence only.** They show the slot logic; they are not controller validation.
- **Native acceptance:** one concise gameplay session; only the physical controllers the owner already has; no hardware purchase; no display or OS configuration change; no mandatory native benchmark, soak or full gate. Any physical-controller scenario that cannot be tested is recorded **NOT TESTED** and stays a **pre-release requirement** (before G9).
- **Mapping mechanism, verified (sandbox, 2026-12-11).** Against LÖVE 11.5 (Linux, system SDL 2.32.10) both `SDL_GAMECONTROLLERCONFIG` in the environment and `love.joystick.loadGamepadMappings` register a mapping that `love.joystick.getGamepadMappingString(guid)` then returns (a throw-away probe, recorded in `docs/evidence/G6.md`). This verifies the mechanism **in that runtime only**. The official macOS LÖVE 11.5 build bundles its own SDL2, and a double-clicked app does not inherit a shell environment, so the README promises only the documented mechanism, to be run from a terminal (`SDL_GAMECONTROLLERCONFIG=... love .`), and that a specific external mapping works is **not claimed** until tried on the owner's machine.
- **Pad Start** is unbound in G6 (`bindings.gamepad.pause = {}`); the mapper's `pause_pressed` contract is untouched.

### 17.7 Deliverables and workflow (unchanged by the review)

Sonnet is the primary developer; one shared simulation engine; rules-1 and rules-2 compatibility; all 14 goldens and all artwork bytes unchanged; no new shader, atlas, canvas or pass; existing structural budgets and the N2 optimisation; the Hardware Independence Policy; every outstanding pre-release risk stays open and **no historical performance exception transfers**. Focused tests during development, **one consolidated final sandbox gate**, targeted mutations, deterministic simulation validation, one small sandbox review sheet (stun cue, HUD, controller notices) and one concise native co-op checklist. The implementation Draft PR is **not merged**, G7 is **not started**, and native acceptance is **not requested** before the independent implementation review.

## Appendix A — Tuning

| Key | Value | Provenance | Profiles that read it |
|---|---|---|---|
| `stun_ticks` | 180 | TUNED (owner, 2026-12-12) (friendly-fire stun 3 s; was UNV; value unchanged) | rules 3 only; in the id of rules 3 only |

Schema: integer 1–6000.

## Appendix B — Replay header example (rules 3)

```lua
return {
  format = 1, name = "stage01_g6_friendly_fire", rules = 3,
  stage = 1, players = 2, stage_id = "<8 hex>", seed = <int>,
  tuning_id = "<rules-3 id>", tuning_version = 1, debug_tuned = false,
  checkpoint_every = 60,
  frames = { ... }, checkpoints = { ... },
  -- carry = { [1] = { lives = 2, score = 1200, level = 1, kills = { ... }, pickups = 0 }, ... }  -- optional, as rules 2
}
```

## Appendix C — Tick order, rules 3 (changes in bold)

1 pickup · 2 AI · 3 movement (**stunned players skipped**) · 4 bullet spawn (**stunned players cannot fire**) · 5 bullet phase (**friendly hit on an unshielded player sets `stun_pending`**) · 6.1 bullets · 6.2 awards and drops · 6.3 player losses (**clears stun**) · 6.4 timers (shield, clock, shovel, **stun countdown**) · **6.5 stun application** · 7 respawns · 8 spawner · 9 outcome · 10 events.
