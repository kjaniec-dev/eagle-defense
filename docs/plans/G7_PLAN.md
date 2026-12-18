# G7 — Campaign and audiovisual completion: master plan (v1, approved with clarifications)

Status: **APPROVED WITH CLARIFICATIONS** (owner master-plan review of Draft PR #11 at `b9074f698172bc2f6bf9f3c9453e08379ece54b8`). All 39 recommended defaults are approved (T-1…T-12, C-1…C-7, V-1…V-9, S-1…S-11), subject to the clarifications F1–F6 in §11, which **govern wherever they differ** from the text below. The complete 50-stage design and the five chapter identities are preserved. At the G7-A handoff the owner designated Codex GPT-6.2 High as the primary implementation developer. ChatGPT performs independent technical reviews. The owner performs native gameplay acceptance. Baseline `main` at `4c055af6b83381c916db28f8cf2036b0b578180b` (G6 squash-merged from PR #10; **G6 closed**: native keyboard gameplay A1–A5 and B5 PASS, `stun_ticks = 180` approved, artwork and HUD approved, physical controller rows NOT TESTED, no tuning changes). G8 is not started.

Workflow: **Product First / Fast Track**, as in G5 and G6. Plan → owner review → autonomous implementation by **Codex GPT-6.2 High** → focused tests per package → **one consolidated sandbox gate per package** → independently reviewable Draft PRs → one consolidated art approval, one consolidated listening review, **one bounded native session** → merge to `main` only on explicit owner authorisation.

Companion documents (written in parallel; this plan references them and does not duplicate them):

- `docs/design/G7_CAMPAIGN.md`: the 50-stage design matrix, chapter identities, difficulty curve, spawn-interval audit, balance indicators and thresholds, campaign decisions `C-n`.
- `docs/design/G7_ENVIRONMENTS.md`: environment art specifications, visual decisions `V-n`.
- `docs/design/G7_AUDIO.md`: SFX and music inventories, mapping, gain and looping, sound decisions `S-n`.

This plan owns: the work-package structure, content identity and compatibility (owner request §3), campaign integration architecture (§7), testing and performance (§8), provenance (§9), the technical owner decisions `T-n`, the validation and acceptance strategy, complexity and risks.

**Sources read.** The owner's G7 request; `AGENTS.md`, `CLAUDE.md`; `docs/GAME_DESIGN.md`, `docs/TECHNICAL_DESIGN.md`, `docs/ROADMAP.md`, `docs/HARDWARE_INDEPENDENCE.md`, `docs/ART_DIRECTION.md`; `docs/plans/G5_PLAN.md` (§4, §6, §7, §8.7, §9, §14), `docs/plans/G6_PLAN.md` (all); `docs/evidence/G6.md`; `docs/evidence/G3-R3.md` and `docs/evidence/G4.md` (texture-memory and draw-call figures). Code: `src/sim/{rules,replay,level,stage,campaign,world,tuning,bullets,progress}.lua`; `src/app/{app,args,stage_bot,perf,render_check}.lua`, `src/app/states/arena.lua`; `src/render/{atlas,terrain_view,terrain_plan,arena_view,presentation,post,palette,fx}.lua`, `src/render/shaders/composite.glsl`; `src/ui/hud.lua`; `config/{campaign,tuning,lighting,presentation}.lua`, `conf.lua`; `levels/01.lua`, `levels/02.lua`, `levels/arenas/*`; `tests/fixtures/replays/*` and `replays.sha256.lua`; `tests/sim/{golden_manifest,campaign}_spec.lua`, `tests/app/{campaign_flow,stage_mode,args}_spec.lua`; `tools/{update_goldens,validate_levels,check_assets,g4_fuzz}.lua`, `tools/smoke.sh`, `tools/lib/{smoke_expect.sh,assets.lua,lovepkg.lua,render_purity.lua}`, `tools/render_check.sh`; `art/src/{atlases,light_ramps}.lua`, `art/palette.gpl`; `assets/manifest.lua`, `assets/PROVENANCE.md`; `Makefile`. Small read-only audit scripts were run with LuaJIT outside the repository (stage ids, tuning ids, spawn intervals, parse cost, bot throughput).

## 0. Summary for the owner

**What G7 is.** G7 turns the two provisional stages into a content-complete commercial campaign: 50 original stages in five chapters of ten (Classic Brick 01–10, Countryside 11–20, Industrial 21–30, Winter 31–40, Stronghold 41–50), four new final-quality environments beside the approved Classic one, original sound effects and music, and full campaign integration through stage 50 → Campaign Complete. The simulation rules do not change.

**What G7 is not.** It has no new mechanic, archetype, power-up, boss, PvP, online play, editor or RPG system. It does not add a rules profile, change any accepted tuning value, menus, settings, persistence, a pause screen or controller navigation (all G8). It also does not start G8.

**The five key decisions** (details and alternatives in §8):

1. **Compatibility by content identity, not by a new profile (T-1, T-2, T-3).** Stages 01 and 02 keep their current files byte for byte. Each stage number N (1..50) is also its campaign position and its file `levels/NN.lua`. Every replay already identifies its content by `stage` + `stage_id` (a content hash), so old replays resolve without consulting the catalog. The replay header gains nothing, `format` stays 1 and **no `rules = 4`** is added. The 17 goldens, the six smoke pins and the three tuning ids stay byte-identical, and new tests prove it.
2. **Environments are additive data and assets, with no shader change (T-5).** Each new environment brings its own terrain atlas file and a lighting profile (ambient offset, optional environment LUT, emissive tints). The frozen Classic atlas bytes, the 48-colour palette and the composite shader stay untouched. At most two environment resource sets are resident at once, so nothing stale survives a chapter change.
3. **Audio is event-driven presentation (T-6, T-7, T-8).** A new `src/audio/` has a pure mapping layer (events → cue requests, priorities, panning) and a thin LÖVE glue layer (voice pools, music streams, device fallback). It has no gameplay authority and never affects the hash or a replay. SFX are rendered offline by a deterministic in-repo synthesiser (`tools/sfx/`) to WAV. Music is in-repo tracker data rendered offline to OGG Vorbis.
4. **Seven packages, about ten reviewable PRs, one integration branch (T-4).** G7-A foundation → (G7-B environments ∥ G7-C stages ∥ G7-D audio runtime and SFX) → G7-E music → G7-F integration and final validation. Package PRs target `g7/integration`; only the final integration PR targets `main`.
5. **Layered validation with bounded cost (T-9, T-10, T-12).** Validation runs in layers: static validators for all 50 stages, a stage-identity lock at content freeze, a cheap deterministic diagnostic tier inside `make check`, and an extended multi-seed 1P/2P diagnostic outside it. Each package gets one consolidated gate. Sign-off is one art approval, one listening review and one native session of about 40 minutes with direct stage entry. Nobody plays all 50 stages repeatedly.

## 1. Baseline facts (audited at `4c055af`)

### 1.1 Rules profiles and tuning identities

| Profile | Meaning | Tuning id | Source |
|---|---|---|---|
| `rules = 1` | frozen G4 behaviour; the default of a world or replay without `rules` (`rules.DEFAULT = 1`) | `26a231f3` (G1–G4 key set) | `src/sim/rules.lua`, `src/sim/tuning.lua` `M.id` |
| `rules = 2` | G5 progression (lives, scoring, power-ups, session carry) | `15bc6fa1` (all keys except `G6_KEYS`) | same |
| `rules = 3` | G6: rules 2 plus the friendly-fire stun; the live app default (`rules.LIVE = 3`) | `cb459ac5` (all keys) | same |

Values were recomputed for this plan with `tuning.id(values, version, r)` and match. `26a231f3` and `15bc6fa1` are literal pins in specs. **`cb459ac5` is pinned only implicitly**, by the three `_g6_` fixture headers, which the runner compares with the active id. Unknown profiles are rejected everywhere (`rules.resolve`).

### 1.2 The 17 golden files (`tests/fixtures/replays/`)

| Group | Files | Identity fields |
|---|---|---|
| Arena, rules 1 (9) | `cancellation_duel`, `movement_tour`, `shooting_gallery`, `stress_run` (g1_arena, config arena, no `arena_id`); `brick_demolition`, `steel_and_power`, `terrain_stress`, `terrain_tour` (g2_terrain, `arena_id = 8b30c45c`); `g3_showcase` (`arena_id = dfc45eb7`) | `arena`, `arena_id`, `tuning_id = 26a231f3` |
| Stage, rules 1 (2) | `stage01_win` (2P, `stage_id 3ef58a5c`), `stage02_loss` (1P, `d32e7fe8`) | `stage`, `players`, `stage_id`, `26a231f3` |
| Stage, rules 2 (3) | `stage01_g5_clear` (2P, `3ef58a5c`), `stage02_g5_carry` (2P, `6d3df3ab`), `stage02_g5_defeat` (1P, `d32e7fe8`) | + `rules = 2`, `carry`, `15bc6fa1` |
| Stage, rules 3 (3) | `stage01_g6_friendly_fire` (2P, `3ef58a5c`), `stage01_g6_solo` (1P, `8ecf0892`), `stage02_g6_stun_hostile` (2P, `6d3df3ab`) | + `rules = 3`, `cb459ac5` |

So **8 stage goldens reference stages 01 and 02 only**, through all four stage identities (01 1P `8ecf0892`, 01 2P `3ef58a5c`, 02 1P `d32e7fe8`, 02 2P `6d3df3ab`, recomputed with `level.stage_id`). Fingerprint for this plan: `sha256sum tests/fixtures/replays/*.lua | sha256sum` = `d684bd9e2cecad3b858f0079a5e04d679003e534751810ac92eaa2410f1ad50e`.

**Gap found:** `tests/fixtures/replays.sha256.lua` freezes only the **14** pre-G6 files. `golden_manifest_spec` accepts any unlisted file whose name contains `_g6_`, and `tools/update_goldens.lua` still **allows regenerating `_g6_` fixtures** (it refuses only rules-1 changes and `_g5_` files). The three G6 goldens are therefore not yet frozen byte for byte. G7-A closes this gap (§2.7). Their current sha256 values (informational; the manifest is produced from `4c055af` by a freeze tool, never typed by hand):

- `stage01_g6_friendly_fire` = `d5edd0bc0f9772247cde74e5e277a4f5bf416efe27e83260f2c20fcde95fe0ca`
- `stage01_g6_solo` = `9bc0f92a76244ae718430810d28419f2e619a35cbc9b6673bf2c1668e2f155a3`
- `stage02_g6_stun_hostile` = `0095eb1d44f300d74742d5c91d4debe01d5b32a0d3438a9118d81369a56e2099`

### 1.3 Smoke pins (`tools/lib/smoke_expect.sh`, 120 ticks)

`581f15d4` (g1_arena), `ac2a42a0` (g2_terrain), `615951bb` (g3_showcase), `f6f0f0c0` (stage 01 2P, `--rules=1`), `ba390cdb` (stage 01 2P, `--rules=2`) and `45a24c9c` (stage 01 2P, `--rules=3`). Each stage pin selects its profile explicitly (G6 C4), and **all three stage pins run the live file `levels/01.lua`**. This is why revising stage 01 would move three historical pins (§2.5).

### 1.4 Stages, campaign and loader

- `levels/01.lua` "Opening Gate" (roster 12/6/2/0, fixed `sequence`) and `levels/02.lua` "Frost Line" (8/5/4/3, seeded order) are both `env = "classic"` and both marked PROVISIONAL in their comments. Their sha256 values are `3de24b0385025265712bcbd093fa5aa8d9b21b7158010e4c2cabd106afac07ea` and `3e51aaaaf1b8aacd431b3710c18433cdd23d8760a73abd50a02349deefd0a82a`.
- Canonical placements in both files: enemy spawns `E` at half-tile columns 0, 12 and 24 of rows 0–1, P1 at (8, 24), P2 at (16, 24), HQ at (12, 24) with the eight-block brick enclosure (`hq.ENCLOSURE`). The validator enforces the HQ position and enclosure (`level.lua` `check_hq`) and requires the `E` blocks to lie in rows 0–1, but it does **not** fix their columns or the player-spawn positions.
- `config/campaign.lua` is `{ stages = { 1, 2 }, target = 50 }`. `campaign.check_config` bounds ids to 1..50 and requires every listed file to exist. `campaign.next_stage` returns nil after the last listed stage, and the app then enters phase `complete` (`states/arena.lua` `enter_result`). **The end of the campaign is data-driven**: listing 50 stages makes stage 50 the last, with no code change.
- `campaign.stage_seed(campaign_seed, stage_id)` depends on the **stage number**, never on the position in a session. `stage.interval(tu, w.stage, players)` = `max(60, 180 − 4·(N − 1))`, ×75 % in 2P. It also reads the **stage number**: 1P 180 → 60, reaching the floor at **stage 31** and flat to 50; 2P 135 → 45, floor at 31. The spawn-interval audit and any curve proposal belong to G7_CAMPAIGN. §2.4 gives the technical consequences.
- `level.parse` (profile `campaign`) is strict: header keys exactly `id, env, name, roster, map, sequence` (an unknown key is an error); `id` 1..50; `env` ∈ {classic, countryside, industrial, winter, stronghold} (`level.ENVS`, already present); roster sum 20; optional `sequence`; markers; no `X`; HQ and enclosure; enemy-to-HQ reachability (brick passable; steel and water block); V-S connectivity. Cost: about **1.1 ms per file** (parse and every check, sandbox LuaJIT).
- `level.stage_id(built, players)` hashes id, players, cells, spawns, HQ, roster and sequence. It does **not** hash `env`, `name` or comments: the environment is already outside stage identity.
- `level.stage_file(id)` = `levels/%02d.lua`; `app.lua` `ctx.read_stage` reads the same path; F8 stage recordings are named `stageNN-<date-time>-t<tick>.lua`.

### 1.5 Places that assume two stages (they must change when the order grows to 50)

| Location | Assumption | Change (an edit, not a weakening) |
|---|---|---|
| `tests/sim/campaign_spec.lua` "lists existing stages in order" | `{ 1, 2 }` | the full order 1..50 and the chapter table (§2.3) |
| `campaign_spec` "next_stage … ends after the last stage", "the last stage ends the campaign", the F6 wrap "2 → 1", `new { stage = 3 }` rejected | stage 02 is last; 3 is absent | stage 50 is last; 50 → 1 wrap; reject `51` |
| `tests/app/stage_mode_spec.lua` rejects `--stage=3` | 3 is absent | reject `--stage=51` and `--stage=0`; accept `--stage=3..50` |
| `tests/app/campaign_flow_spec.lua` F6 "2 → wraps to 1", "1 → 2" | two-stage cycle | the cycle on an injected order (`session.stages`), plus one real-order test 50 → 1 |
| `tools/g4_fuzz.lua` `M.STAGES = { 1, 2 }` | fuzz covers stages 1–2 | the gate tier keeps a fixed representative list; the extended tier takes every stage (§6.3) |
| `src/app/app.lua` `render_check_step` F6 loop over `#args.STAGES` | runs through 2 stages | runs automatically through 50, crossing every environment boundary (wanted, §6.4; cost §6.6) |
| `src/ui/hud.lua` `M.ENVIRONMENTS` | environment label derived from the terrain census ("CLASSIC BRICK") | stages take the label from the level `env`; arenas keep the census (§4.5) |
| `golden_manifest_spec`, `update_goldens.lua`, `presentation_purity_spec` fixture counters, `rules_compat_spec` name filters | the name families `_g5_`, `_g6_` | add the `_g7_` family; freeze `_g6_` (§2.7) |

`args.STAGES = campaign.stages()`, `arena.next_stage`, `campaign.cycle_stage` and `--stage` validation all read the order, so they need no code change.

### 1.6 Rendering and asset pipeline

- Atlases (`art/src/atlases.lua` → `love tools/build_sprites`): `units` 256×304, `terrain` **1024×664**, `fx` 256×480, `ui` 128×72 and `items` 128×72, plus `light_lut.png` **48×8** and `palette.lua`. `units`, `terrain`, `fx` and `ui` carry `frozen_rgba_sha256`, which `make art-check` enforces.
- The terrain atlas holds field-sized 312×312 textures (`ground`, `brick`, `water`, `ice`, `forest`) under the variant **`classic`**, plus edges, shores, bands, decals (`scorch`, `rubble`) and glints. The variant `"classic"` is **hard-coded** in `src/render/terrain_plan.lua` (about 10 call sites), in `arena_view.lua` (scorch decals) and in `fx.lua`/`arena_view.lua` for effect sprites, which are environment-independent. `terrain_view.lua` binds its two SpriteBatches to `atlas.image(atlas.TERRAIN)` when it creates them, and benchmark restarts reuse them (`opts.reuse`).
- `src/render/atlas.lua` caches atlases by path **for the life of the process** (no release, apart from `reset()` in tests). Quads are cached per atlas.
- `post.lua` loads `light_lut.png` once. `composite.glsl` **loops over exactly 48 palette columns** and takes row 3 as the identity palette. The battlefield ambient comes from `config/lighting.lua` preset `ambient` (`post.lua` line 505).
- **The master palette is full: 48 of 48 colours** (`assets/sprites/palette.lua`; ART_DIRECTION §3 caps it at 48). A new colour would need a palette amendment, a LUT change and a shader change (`V-n`; §5.1).
- Texture memory measured in the sandbox: 9.38 MiB (G3 R3) and 9.42–9.53 MiB constant (G4), with draw calls at most 94 and canvas switches at most 12 in the sandbox workload. The native G4 soak recorded **102** draw calls, a finding kept under the historical G4 exception.

### 1.7 Audio status

There is **no audio code and no audio asset.** `src/audio/` does not exist, nothing calls `love.audio` or `love.sound`, no WAV or OGG file is tracked, and `tools/sfx/` does not exist. `conf.lua` leaves the audio module enabled (LÖVE default); every automated tool exports `SDL_AUDIODRIVER=dummy`. Two forward hooks already exist: `tools/lib/render_purity.lua` lists `src/audio` among the presentation directories it scans, and `tools/lib/boundaries.lua` forbids `src.audio` in `src/sim` and `src/core`. Events are the interface (GAME_DESIGN §8). Appendix C lists the names actually emitted.

### 1.8 Gate cost

The G6 consolidated gate spent **602 s in busted alone** (1530 tests) and the native G4 gate took 801.9 s overall. Any G7 growth must be budgeted (§6.6).

## 2. Content identity and compatibility strategy

### 2.1 Five distinct concepts

| Concept | What it is | Where it lives | In a replay header | In the state hash | Changes it affects |
|---|---|---|---|---|---|
| **Simulation rules profile** | tick semantics and rule set | `src/sim/rules.lua`; `w.rules` | `rules` (absent = 1) | yes (tag 301, rules ≥ 2) | every stage under that profile |
| **Stage identity** | stage number N (1..50, file `levels/NN.lua`, seed input, spawn-interval input) plus `stage_id`, the 8-hex hash of N, the player count and the stage's **authoritative content** (cells, spawns, HQ, roster, sequence) | the level file; `level.stage_id` | `stage`, `players`, `stage_id` | via `w.stage`, cells, spawner (tag 201) | one stage |
| **Campaign content version** | the ordered set of 50 locked stage identities (both player counts), with their environments | `config/campaign.lua` `version` + `tests/fixtures/campaign_v1.lock.lua` (§2.3) | no (not needed: a replay covers one stage) | no | the campaign as a product; G8 saves may record it |
| **Presentation environment** | Classic, Countryside, Industrial, Winter or Stronghold: art, lighting profile, music | level `env` (runtime source); chapter table (validation spec) | no | no | rendering and audio only |
| **Campaign progression order** | the sequence a session plays | `config/campaign.lua` `stages` | no | no | `next_stage`, F6, Campaign Complete |

Two invariants link them in G7 (campaign v1):

- **Identity equals position:** `stages[i] == i` for i = 1..50. The spawn interval and the stage seed read the stage number, so this keeps "stage 37" meaning the same thing to the player, the formula, the HUD and a recording. A validator rule enforces it.
- **Environment equals chapter:** the `env` of `levels/NN.lua` equals the environment of chapter ⌈N/10⌉. A validator rule enforces it, so the five environments get exactly ten stages each, in the approved order.

### 2.2 Recommended strategy: retain 01/02, add 03–50 around them (T-1)

1. `levels/01.lua` and `levels/02.lua` stay **byte for byte** (sha256 pinned by a new spec). Their names, environments (`classic`) and comments are retained. The "provisional" status is recorded in G7_CAMPAIGN and in the catalog, not by editing the files. The campaign design adopts them as stages 01 and 02 of Classic Brick. Rewriting them is not needed: they are original and valid, and stage 02's ice and water fit an early terrain-introduction stage.
2. Stages 03–50 are **new files** `levels/03.lua` … `levels/50.lua`, written from G7_CAMPAIGN. Before the content freeze they may change freely, and a development recording of such a stage simply stops verifying (the runner's `stage_id mismatch` message says to re-author).
3. After **balance approval** (F2, §11) the production lock pins every stage's file sha256 and its 1P and 2P `stage_id`. From then on a change to authoritative content needs explicit approval and a compatible resolution strategy (§2.6), never a silent edit. Before that, C2 delivers a validated candidate with its candidate manifest.

**Why this preserves every historical replay independently of the catalog.** `replay.resolve` → `resolve_stage` reads `levels/NN.lua` through `opts.resolve_stage` and compares `stage_id`. It never reads `config/campaign.lua`, the order, the chapter table or the catalog size. Rules-1 (`stage01_win`, `stage02_loss`), rules-2 (`_g5_`) and rules-3 (`_g6_`) recordings depend only on (rules, tuning id, stage number, `stage_id`, seed, carry, item_kinds, frames). None of these changes when stages 03–50 are added. The runner keeps rejecting a mismatched `stage_id`, so a stage whose content changed can never be replayed as if it were the old one.

### 2.3 Catalog design

`config/campaign.lua` (data; read by `src/sim/campaign.lua`, which stays pure; the simulation never uses the environment fields):

```lua
return {
  version = 1,             -- campaign content version ("campaign v1"); never read by sim.step
  stages = { 1, 2, 3, --[[ ... ]] 50 },   -- progression order; stages[i] == i (v1 rule)
  target = 50,
  chapters = {             -- validation spec; the runtime env comes from each level file
    { env = "classic",     first = 1,  last = 10 },
    { env = "countryside", first = 11, last = 20 },
    { env = "industrial",  first = 21, last = 30 },
    { env = "winter",      first = 31, last = 40 },
    { env = "stronghold",  first = 41, last = 50 },
  },
}
```

- `campaign.check_config` gains: `version` is a positive integer; `stages[i] == i`; `chapters` are contiguous, ten stages each, cover 1..`target`, and follow the approved order; `campaign.chapter_of(n)` is a pure helper (used by validators, the HUD and the dev chapter jump).
- `tools/validate_levels.lua` gains: each listed stage's `env` equals its chapter's env; names are non-empty and unique across the campaign.
- **Partial catalog during development:** `stages` lists only the files that exist (G7-A keeps `{1, 2}`; G7-C extends it). The **completeness rule** `#stages == target == 50` is switched on in G7-F, together with the lock.
- **Two identity files (F2), both written by `tools/freeze_campaign.lua`,** per stage the file sha256, `stage_id` for 1P and 2P, `env` and `name`:
  - `tests/fixtures/campaign_v1.lock.lua`, the **immutable production lock**. An entry is only ever appended (`--lock --stages=…`), never rewritten. G7-A locks stages 01 and 02; stages 03–50 are appended after balance approval.
  - `tests/fixtures/campaign_v1.candidate.lua`, the **candidate identity manifest** of a fully validated content candidate (`--candidate`, written by C2, integrated and validated by F). It may be rewritten after an approved balance correction; no new campaign version is needed for an unreleased candidate.

  `tests/sim/campaign_lock_spec.lua` recomputes every entry of both files and fails on any difference.

### 2.4 Why `rules = 4` is not needed, and the exact condition under which it would be (T-3)

Adding stages adds **content**. Content is identified by `stage_id`, and nothing in the tick semantics changes. A new profile is needed **if and only if an approved change would alter the state-hash sequence that the current engine produces for an existing valid recording under its recorded header**: any of the 17 goldens, or any rules-3 F8 recording of locked content. Concretely, any of these would require `rules = 4`:

- a change to a tuning value in the rules-1, rules-2 or rules-3 key sets. That would change `26a231f3`, `15bc6fa1` or `cb459ac5` and invalidate the goldens. This includes a new global spawn-interval formula (`spawn_interval_*`), AI aggression (`ai_*`, `enemy_fire_permille`), the enemy cap, carrier positions, durations or speeds;
- a change to the tick order, the RNG draw order, the spawner, the AI, collision, destruction, scoring, carry or hash folding.

Levers that stay **inside content** need no profile: roster, sequence, terrain layout, and the stage number (which already lowers the interval). If G7_CAMPAIGN decides that a stage needs a different spawn interval or AI aggression than the formula gives, the technical mechanism is an **optional per-stage level field**, for example `spawn_interval = { p1 = 150, p2 = 112 }`:

- `level.parse` accepts it (bounded integers);
- `level.stage_id` folds it **only when present** (the G2-D1 extension rule), so the stage ids of 01 and 02 do not move;
- `stage.init` uses it instead of the formula, and the spawner's `interval` is already folded into the campaign hash (tag 201);
- no tuning key and no profile changes, and existing replays are unaffected.

This is a GAME_DESIGN §4.4 contract amendment (owner approval through the corresponding `C-n`), not a rules change. **Recommended default: no per-stage override unless G7_CAMPAIGN asks for it.** A global formula change is rejected for G7.

### 2.5 Alternatives considered for stages 01/02 (summary)

| Option | Effect | Verdict |
|---|---|---|
| **A. Retain 01/02 byte for byte; identity = position** | no header or engine change; all pins hold by construction | **recommended** |
| B. Revise 01/02 and keep the old content in an archive resolved by `stage_id` (content-addressed: `tests/fixtures/levels/history/NN-<stage_id>.lua`, tried by the test and render-check resolvers when the live file's id differs) | goldens still verify, but the three stage smoke pins (`f6f0f0c0`, `ba390cdb`, `45a24c9c`) run the live `levels/01.lua` and would move; the smoke would need an archive entry mode; extra resolver code in tests, render-check and tools | only if a `C-n` decision requires a revision, as a later separate decision |
| C. Revise 01/02 in place and regenerate goldens | violates the owner's compatibility rule and the frozen manifests | rejected |
| D. A `content` or `campaign_version` header field that selects a catalog | duplicates what `stage_id` already proves; informational fields go unverified | rejected (T-2) |

### 2.6 Content changes after the freeze (for completeness)

Once locked, changing stage N needs an owner decision. Option B's content-addressed archive is the prepared path: the old file moves to `tests/fixtures/levels/history/NN-<stage_id_2p>.lua`, test-only, never shipped. The lock file gains a new `version`. Recordings of the old content keep verifying through the archive. No header field is involved, because `stage_id` is the content address.

### 2.7 Invariants and the tests that prove them (G7-A)

| Invariant | Proof |
|---|---|
| All 17 golden files are byte-identical | the existing 14-file manifest stays untouched; **new** `tests/fixtures/replays_g6.sha256.lua` with the three `_g6_` hashes taken from `4c055af` by `tools/freeze_g7_baseline.lua` (header: "never regenerate"); `golden_manifest_spec` asserts exactly 17 frozen names and that any other file is a `_g7_` fixture; `git diff 4c055af -- tests/fixtures/replays/` lists only added files (evidence) |
| No tool can rewrite a frozen golden | `update_goldens.lua` refuses every file named in either manifest (`_g6_` included); a mutation proves it |
| Tuning ids unchanged | literal pins `26a231f3`, `15bc6fa1`, **`cb459ac5`** (new literal) in `rules_spec`; G7 adds no tuning key, and a test asserts the key set equals the G6 set |
| Stage 01/02 content unchanged | sha256 literals of `levels/01.lua`, `levels/02.lua`; `stage_id` literals `8ecf0892`, `3ef58a5c`, `d32e7fe8`, `6d3df3ab` |
| Replay resolution is independent of the catalog | a spec runs the eight stage goldens with `config.campaign` replaced by orders of size 1, 2 and 50 (and a shuffled order) and requires identical checkpoints |
| Smoke pins unchanged | `smoke_expect.sh` values untouched; the smoke still runs the six historical targets with explicit `--rules` |
| Environment never reaches the simulation | `stage_id` ignores `env` (spec: the same map with a different `env` gives the same id); `world.new` stores no environment; `check_boundaries` unchanged; a spec asserts the presentation environment is absent from `sim.hash` input (a world built with each `--env` override hashes identically) |
| Frozen rules behaviour | the existing `rules_compat_spec`, `rules2_compat_spec`, `legacy_frozen`, `rules2_frozen` stay green and untouched |

### 2.8 Replay header (T-2)

**No new field.** `format` stays 1. Rationale: a stage replay is already self-describing and self-verifying (`stage`, `players`, `stage_id`, `rules`, `tuning_id`, `seed`, `carry`, `item_kinds`). The environment is presentation and is derived from the level file when a replay is rendered. The content version is implied by `stage_id`. Backward compatibility is therefore trivial: the runner's behaviour for old headers is unchanged. (`replay.check` ignores unknown header keys today, so even an informational field would be accepted by the G6 code. It is still not recommended, because unverified metadata invites false trust.)

## 3. Work packages

### 3.1 Evaluation of the proposed split

| Proposed | Assessment | Refinement |
|---|---|---|
| G7-A campaign architecture and creative design | The creative design is delivered by this planning phase (G7_CAMPAIGN, G7_ENVIRONMENTS, G7_AUDIO). What remains is **code**: catalog, validators, lock, manifest freeze, diagnostics harness, dev selectors | **G7-A Foundation** (code only) |
| G7-B four environments | It mixes a render-runtime change (environment plumbing, resource lifetime) with four art productions. The runtime must land first and is testable without new art | **B1 environment runtime**, **B2 art: Countryside + Industrial**, **B3 art: Winter + Stronghold** |
| G7-C 50 stages and balancing | 48 data files plus balancing. Splitting by chapter range keeps PRs reviewable; balancing iterates on the diagnostics from A | **C1 stages 03–20**, **C2 stages 21–50** (each including its balance pass) |
| G7-D audio runtime and SFX | coherent: the runtime and its first real content belong together | **G7-D** (one PR; split D1 runtime / D2 SFX only if the diff exceeds about 2,500 lines) |
| G7-E music | content plus an offline toolchain; it depends on D's music player API | **G7-E** |
| G7-F integration and validation | the content freeze, lock, `_g7_` goldens, extended diagnostics, per-environment performance, mutations, evidence, acceptance | **G7-F** |

### 3.2 Dependency graph and order

```text
                 ┌──> B1 env runtime ──┬──> B2 art (Countryside, Industrial) ──┐
                 │                     └──> B3 art (Winter, Stronghold) ──────┤
 A foundation ───┼──> C1 stages 03–20 ──> C2 stages 21–50 (+ content freeze) ─┼──> F integration
                 │                                                            │      & final
                 └──> D audio runtime + SFX ──> E music ──────────────────────┘      validation
```

- **Critical path:** A → C1 → C2 → F. The stages carry the creative risk and the balance iteration.
- **Parallel after A:** B1, C1 and D (three independent streams; they touch disjoint modules, §3.4). B2 and B3 run in parallel after B1. E's composition work can start right after A; only its integration waits for D.
- **Recommended order of merges into `g7/integration`:** A; then B1, C1, D in any order; B2, B3, C2, E; F last. The final integration PR to `main` is the only one that needs the owner's merge authorisation (T-4).
- **Integration-risk notes.** `src/app/states/arena.lua` is touched by A (dev selectors), B1 (environment in the stage plan and warm step) and D (audio calls in `present` and the phase transitions). Seams are fixed up front: A adds `plan.env` and `parts.env`, B1 consumes them, and D adds one call per seam (§4.3, §5.2). The second and third PR to land rebase on the first. `config/campaign.lua` belongs to A (schema) and C (stage list). The art PRs touch `art/` and `assets/sprites/` only, plus one profile entry per environment. `assets/manifest.lua` and `PROVENANCE.md` are append-only per PR, so conflicts are trivial.

### 3.3 Package details

Codex performs implementation and runs focused specs during development, followed by **one consolidated sandbox gate** (`make check`) per package. Each package becomes a Draft PR against `g7/integration`, receives one independent review from ChatGPT and one fix pass.

#### G7-A Foundation (one PR, M)

- **Purpose.** Make the repository ready for 50 stages and five environments without changing behaviour, and make compatibility provable.
- **In scope.** The `config/campaign.lua` schema (`version`, `chapters`) and `campaign.check_config` and `chapter_of`. Validator rules: identity equals position, environment equals chapter, unique names, canonical spawn placement (`E` at columns 0, 12, 24 of rows 0–1; P1 (8, 24); P2 (16, 24)), checked first on 01 and 02. Player-spawn exit reachability (with brick passable, each player spawn reaches each enemy spawn). An open-path report (brick blocking) as a **warning**. The §2.7 proofs, `tools/freeze_g7_baseline.lua`, the `replays_g6.sha256.lua` manifest and the `update_goldens` refusal. The lock tool `tools/freeze_campaign.lua`, with a lock covering 01 and 02. The diagnostics harness `tools/campaign_diag.lua` (§6.3) with its gate tier on 01 and 02. `g4_fuzz` stage list parameters. Dev selectors: Shift+F6 chapter jump and `--env` (T-8). The two-stage test edits of §1.5. `plan.env`/`parts.env` plumbing (read from `built.meta.env`). The HUD environment label from `env` (Classic only for now).
- **Out of scope.** New stages, art, audio and behaviour changes.
- **Files.** `config/campaign.lua`, `src/sim/campaign.lua`, `src/sim/level.lua` (only if a canonical-placement rule lives there; otherwise `tools/validate_levels.lua`), `tools/{validate_levels,freeze_campaign,freeze_g7_baseline,campaign_diag,update_goldens,g4_fuzz}.lua`, `src/app/{args,app}.lua`, `src/app/states/arena.lua`, `src/ui/hud.lua`, tests under `tests/sim`, `tests/app`, `tests/tools`, new fixtures.
- **Interfaces exposed.** `campaign.chapter_of(n) -> index, env`; `config.campaign.version`/`chapters`; `plan.env`, `parts.env` on the stage plan; `tools/campaign_diag.lua` CLI and report schema (`--stages=`, `--players=`, `--seeds=`, `--ticks=`, `--tier=gate|extended`, `--out=`); the lock format.
- **Acceptance.** `make check` is green. The 17 goldens, the six smoke pins and the three tuning ids are unchanged and now pinned as in §2.7. Every new validator rule has an invalid fixture under `tests/fixtures/levels/invalid/`. `--stage=51` is rejected, and an injected 50-entry order runs the 50 → 1 wrap and 50 → complete. The diagnostics gate tier runs on 01 and 02 in under 5 s.
- **Evidence.** Gate output; the `git diff 4c055af -- tests/fixtures/replays levels/01.lua levels/02.lua` output (empty); the timing of the new specs.

#### G7-B1 Environment runtime (one PR, M)

- **Purpose.** Render any stage in its environment, switch environments without stale resources, and keep Classic byte-identical.
- **In scope.** Environment resource sets (§5.1): atlas path per environment, variant parameter in `terrain_plan`/`terrain_view`/`arena_view` (default `classic`), `atlas.release(path)`, SpriteBatch rebinding, per-environment `post.lut`, lighting profile merge (`config/lighting.lua` `environments`), a `prepare_env` warm step in the tally preparation, a `stale-env` debug fault for the render check, review-sheet tool `tools/g7_review_sheet/` (comparative 1× and 3× screenshots: one layout in all environments). **Test-only environment assets** (fixtures generated in tests through `tests/render/gfx_stub.lua`; no shipped placeholder).
- **Out of scope.** Final art (B2, B3), new shaders, new canvases or passes.
- **Files.** `src/render/{atlas,terrain_view,terrain_plan,arena_view,post,lights,presentation}.lua`, `config/{lighting,presentation}.lua`, `src/app/states/arena.lua` (warm step), `src/app/app.lua` (warm hook), `tools/lib/lovepkg.lua` (environment atlases become required once B2/B3 add them), `tools/render_check.sh`, tests under `tests/render`, `tests/app`.
- **Interfaces.** `config.presentation.ENVIRONMENTS[env] = { terrain = "assets/sprites/terrain_<env>.lua", variant = "<env>", lut = path|nil }` (Classic = the existing `terrain.lua`, variant `classic`, LUT `light_lut.png`); `config.lighting.environments[env] = { ambient = int, emissive = {...}|nil }`; `presentation.new(world, { env = ... })`; `render.env.prepare(env)` and `release(env)`.
- **Acceptance.** Classic output is byte-identical: the `shader-check` identity checks, the smoke and the render-check pass unchanged, and the frozen atlas hashes hold. With test assets, the render check's F6 sweep proves no stale texture, LUT or batch at each environment change, and the `stale-env` fault is detected. Texture memory returns to its pre-switch value after a switch to an environment with an equal-size atlas (§7.2). Draw calls and canvas switches are unchanged in the worst-case frame.
- **Evidence.** Gate output; review sheet with test assets (marked as such); structural numbers.

#### G7-B2 / G7-B3 Environment art (two PRs, L each)

- **Purpose.** Final-quality original art for Countryside and Industrial (B2) and for Winter and Stronghold (B3), per G7_ENVIRONMENTS (`V-n`).
- **In scope.** Art sources `art/src/terrain_<env>.lua` and generators (`tools/lib/artgen/terrain.lua` parameterised by environment, or one generator file per environment); atlases `assets/sprites/terrain_<env>.png/.lua`; optional `assets/sprites/light_lut_<env>.png` built from `art/src/light_ramps_<env>.lua`; lighting profile entries; art-rule extensions (environment-scoped hue exceptions, only if a `V-n` approves them); manifest and provenance entries with the AI fields (§5.4); review sheets.
- **Out of scope.** Changes to `units`, `fx`, `ui`, `items`, the Classic `terrain` atlas, the palette or the shaders (each needs an explicit `V-n`/T-5 owner decision).
- **Acceptance.** `make art-check` rebuilds each new atlas bit-exact from its sources. Palette purity holds; terrain shape language and reserved hues pass the art rules; forest concealment and readability checks pass on each environment. The LUT row-3 identity holds. No decoration overlaps gameplay meaning (a test checks that decorative sprites draw only on cells whose terrain class matches, per `V-n`). The comparative review sheet is complete. **New atlases become frozen (`frozen_rgba_sha256`) only after the consolidated art approval** (§6.8).

#### G7-C1 / G7-C2 Stages (two PRs, M and L)

- **Purpose.** Author stages 03–20 (C1) and 21–50 (C2) from G7_CAMPAIGN, and balance them with the diagnostics.
- **In scope.** `levels/NN.lua` files (original layouts, never traced); `config/campaign.lua` `stages` extended; per-stage optional fields only if a `C-n` approves them (§2.4); diagnostic reports per PR under `docs/evidence/G7/diag/`; balance iterations confined to roster, sequence and layout. C2 closes with a **fully validated content candidate and its candidate identity manifest** (F2); the production lock and the completeness rule follow in F after balance approval.
- **Out of scope.** Tuning keys, rules, bots or seeds tuned to make outcomes look good (the owner's explicit prohibition).
- **Acceptance.** Every file passes all validators. The diagnostics gate tier is green. The extended diagnostics run for the PR's stages, and its hard failures are zero. Soft indicators are reported against G7_CAMPAIGN's targets, with every exceedance explained or fixed. Names and environments match the matrix.
- **Evidence.** Validator output, diagnostic report (sandbox, deterministic), and a stage-by-stage table of the indicators.

#### G7-D Audio runtime and SFX (one PR, L)

- **Purpose.** An event-driven audio system with original SFX (§5.2, §5.3), per G7_AUDIO (`S-n`).
- **In scope.** `src/audio/{cues,mixer,music,init}.lua`, `config/audio.lua`; app wiring (one call in `present`, signals on phase changes and stage install, lifecycle on quit and focus); device fallback; dev controls (T-8); `tools/sfx/` synthesiser (pure LuaJIT, integer and fixed-point DSP, WAV writer); `art/audio/sfx/*.lua` parameters; `assets/audio/sfx/*.wav`; `make audio-check` (rebuild in memory, compare bytes); manifest and provenance; `lovepkg` required list.
- **Out of scope.** Music content (E); a settings UI (G8).
- **Acceptance.** The pure mapping is fully unit-tested (every event of Appendix C that G7_AUDIO maps; priorities; coalescing; panning; per-tick determinism). The mixer is tested with a fake `love.audio` (voice cap, stealing, fallback when `newSource` fails or `love.audio` is absent). Presentation purity and render purity include `src/audio`. The cadence spec proves the cue-request stream is identical at 60–240 Hz frame sequences. The smoke runs with the dummy driver and with `--audio=off`. `audio-check` is bit-exact.
- **Evidence.** Gate output; a **listening bundle** (WAV files and an event-to-cue table) for the consolidated listening review; the dummy-driver run labelled "sandbox, no audible output".

#### G7-E Music (one PR, L)

- **Purpose.** Original music: five environment themes and the cues inventoried by G7_AUDIO.
- **In scope.** Tracker-style composition data `art/audio/music/*.lua` (data only, read with `serialize.decode`); offline renderer `tools/music/` (pure LuaJIT, deterministic PCM); encoding to OGG Vorbis with a pinned authoring-time encoder (T-7); `assets/audio/music/*.ogg`; looping and gain metadata in `config/audio.lua`; `make music-check` (PCM re-render compared by sha256; OGG provenance record); manifest and provenance.
- **Out of scope.** External samples, sample packs, cloud generation, commissioned work (owner option only).
- **Acceptance.** Every track renders reproducibly (PCM sha256 equal on re-render). The OGG files decode in LÖVE 11.5. Loops are seamless by construction (whole-file loops, §5.3) and confirmed by listening. Peak and loudness targets come from G7_AUDIO. The listening bundle is complete.

#### G7-F Integration, freeze and final validation (one PR, M)

- **Purpose.** Prove the whole campaign works and prepare acceptance.
- **In scope.** Integration and validation of the content candidate, bounded balance corrections from owner acceptance, then the final production lock and the completeness rule (F2). Four `_g7_` goldens (T-9) generated against the final approved content: new files from `tools/gen_g7_replay_inputs.lua`, not required to be victories. Extended diagnostics (all 50 stages, 1P/2P, the seed count of T-10). The extended fuzz over all stages under rules 3. Chapter-boundary integration tests. Stage 50 → Campaign Complete in the real app state. Per-environment structural performance and memory figures (§7). `tools/g7_mutations.sh`. Final review sheets. `docs/acceptance/G7-macos.md`; `docs/evidence/G7.md`; the contract amendments (§10); the final PR from `g7/integration` to `main`.
- **Acceptance.** Every item of §6 is green, the evidence classes are separated, and every mutation is detected.

### 3.4 PR boundaries and expected sizes

| PR | Approx. diff | Reviewable by |
|---|---|---|
| A | 1,300–1,800 lines (src ≈ 400, tools ≈ 600, tests ≈ 600) | code review |
| B1 | 900–1,300 (src ≈ 400, tests ≈ 600, tool ≈ 200) | code review |
| B2, B3 | each 800–1,600 lines of art source and generators plus 2 atlases | code review + art sheet |
| C1 | 18 files × ~37 lines ≈ 670 lines of data + reports | design review against the matrix |
| C2 | 30 files ≈ 1,100 lines of data + lock + reports | design review |
| D | 2,000–2,800 (src ≈ 700, tools ≈ 700, data ≈ 500, tests ≈ 800) | code review + listening bundle |
| E | 2,000–4,000 (renderer ≈ 900, tracker data ≈ 1,500–3,000) | code review + listening bundle |
| F | 1,000–1,500 (tests, tools, evidence, docs) | code review |

### 3.5 Review gates

| Gate | When | Who |
|---|---|---|
| Plan approval (this document plus the three design documents) | before A | owner |
| Package review | each PR | one independent review (outside the repository), one fix pass |
| **Consolidated art approval** | after B2 and B3 | owner, from the review sheets on the owner's normal display (§6.8) |
| **Consolidated listening review** | after D and E | owner, from the listening bundle (§6.8) |
| Final integration review | F | one consolidated independent review |
| **Native acceptance session** | after the final review | owner (§6.7) |
| Merge `g7/integration` → `main` | after acceptance | explicit owner authorisation |

### 3.6 Focused tests per package (in addition to the existing suite)

| Package | New or extended specs |
|---|---|
| A | `campaign_spec` (schema, chapters, `chapter_of`, identity = position, the 50-entry injected order), `level_spec` and the invalid fixtures (placement, chapter environment, unique names, player-spawn reachability), `golden_manifest_spec` (17 frozen), `rules_spec` (three literal ids, unchanged key set), `campaign_lock_spec` (01/02), `catalog_independence_spec` (8 stage goldens × 4 orders), `campaign_diag_spec` (gate tier on 01/02), `stage_mode_spec`/`args_spec` (bounds, Shift+F6, `--env`), `hud_spec` (environment label) |
| B1 | `tests/render/env_spec.lua` (prepare/activate/release, ≤ 2 resident, rebinding, no handle to a released image), `terrain_plan_spec` (variant parameter, Classic output unchanged), `post_spec` (LUT swap, row-3 identity), `lights_spec` (ambient profile), `campaign_flow_spec` (warm step at boundaries), render-check `stale-env` fault |
| B2/B3 | `art_pipeline_spec` and `terrain_art_spec` for each new atlas (bit-exact rebuild, palette, shape language, reserved hues), `readability_spec`/`concealment_spec` per environment, the decor rule |
| C1/C2 | the validators over every new file; `campaign_diag_spec` gate tier over the listed stages; at C2's end `campaign_lock_spec` over all 50 |
| D | `tests/audio/cues_spec.lua` (mapping, priority, coalescing, pan, determinism), `mixer_spec.lua` (fake `love.audio`: pools, cap, stealing, fallback), `music_spec.lua` (prepare/start/stop at boundaries), `cadence_spec` (cue stream identical at 60–240 Hz), `presentation_purity_spec` (audio per tick), `tests/tools/sfx_spec.lua` (WAV writer, bit-exact render) |
| E | `tests/tools/music_spec.lua` (tracker parser, deterministic PCM, loop-length rule), `music-check` |
| F | chapter-boundary integration specs, stage 50 → complete in the real order, the four `_g7_` goldens (`g7_golden_spec`, second process), extended fuzz, switch-cycle probe, `tools/g7_mutations.sh` |

## 4. Campaign integration architecture

### 4.1 Session flow over 50 stages

Nothing in the session model changes. `campaign.new_session`, `advance`, `finish_stage`, `restart` and `world_opts` already carry lives, score, upgrade level, lifetime kills and pickups per slot. They reset everything else per stage and work for any order. The order becomes 1..50, and `next_stage(50)` returns nil, which leads to phase `complete`.

### 4.2 What carries and what resets at a stage boundary

| Carried (session `carry`) | Reset per stage (new world, `world.new`) | Reset per stage (presentation and audio) |
|---|---|---|
| lives, score, upgrade level, lifetime kills, pickups per slot; eliminated players stay out (lives 0); the session seed; the dev `item_kinds` script; flash mode; post toggles | bullets, power-up, shields (a fresh 180-tick spawn shield), Clock, Shovel, **stun** (never carried, G6), item stream, carrier and drop counters, `next_extra` derived from the score, stage counters, `capped` | effects pool and decals, track marks, terrain cache (new canvases, or reused canvases rebound to the new atlas), HUD stage plate and environment label, **environment resource set** (when the environment changes), SFX voices (stopped at install), music (theme of the new environment) |

These are the existing G5 and G6 contracts. Integration tests assert them across each chapter boundary.

### 4.3 Environment switching lifecycle

The tally preparation already builds the successor in slices behind the overlay: `BUILD_STEPS = read_parse, world, presentation`, then `WARM_STEPS = derived, terrain` (`states/arena.lua`). G7 adds environment handling without a new phase:

1. **read_parse**: `level.load_stage(nxt)` → `parts.env = built.meta.env` (A).
2. **presentation**: `presentation.new(world, { env = parts.env, ... })` records the environment; no GL work (B1).
3. **New warm step `environment`** (first in `WARM_STEPS`, B1): `render.env.prepare(env)` loads the environment's terrain atlas image and metadata, its LUT and its lighting profile, if they are not resident. It does nothing when the environment is unchanged (stages 1→2, …, 9→10). D adds `audio.music.prepare(env)` here (opens the stream, does not start it).
4. **terrain** warm step: builds the successor's terrain cache **from the successor's environment atlas**. The SpriteBatches are created for, or rebound with `setTexture` to, that atlas's image.
5. **continue → install**: the live pointers swap (existing). Then `render.env.activate(env)` sets `post.lut` and the lighting profile. `render.env.release(previous)` releases the previous set if it differs from the new one and is not the next stage's (at most two sets resident). The audio signal `stage_start(env)` stops the SFX voices, plays the stage-start cue and starts the theme (`S-n` defines the crossfade, if any).

Direct entry (`--stage=N`), F2, F6, Shift+F6, R and benchmark restarts use the same `prepare` → `activate` → `release` calls synchronously; debug restarts are not hidden (G5 §9.4). **Stale-resource proofs** (B1, F): the render check's F6 sweep through all 50 stages compares each frame's terrain cache against the plan **drawn from the active environment's atlas** and fails on any mismatch. The `stale-env` fault keeps the previous atlas bound, and the check must detect it. Specs with `gfx_stub` assert that, after a switch, no SpriteBatch, quad or LUT handle refers to a released image. The audio spec asserts that the previous environment's stream is stopped and released at install.

### 4.4 Chapter boundaries and the end of the campaign

- **10→11, 20→21, 30→31 and 40→41** each change environment, music theme and HUD label, while the carry stays exact. The session-level path is identical to any other boundary, so the tests cover: (a) a pure chain test `campaign.advance` from N to N+1 for each boundary, carry equal to `carry_out`; (b) an app-state test per boundary: the tally at N → continue → stage N+1 in the new environment, with resources switched and nothing stale (gfx stub); (c) the render check's F6 sweep in the real app.
- **50 → Campaign Complete:** a victory on stage 50 enters phase `complete` with the provisional overlay (G5). R starts a new campaign at the session's entry stage. G7 adds the campaign-complete cue (`S-n`). The final end screen is G8.
- **Defeat in any stage → `over`** (unchanged). R starts a new campaign at the entry stage with default lives (G5 review P2-1), so a session entered with `--stage=41` restarts at 41, by design for targeted testing.

### 4.5 HUD

The stage plate shows the stage number and name (existing). The environment label comes from the level `env` for stages ("CLASSIC BRICK", "COUNTRYSIDE", "INDUSTRIAL", "WINTER", "STRONGHOLD"; exact strings in `V-n`). Arenas keep the terrain-census label (`M.environment`). The layout spec's bounds must hold for the longest label.

### 4.6 Development stage selectors (T-8)

| Control | Behaviour |
|---|---|
| `--stage=N` (1..50) | direct entry; derived from the order, so all 50 work once listed |
| F6 | fresh session at the next stage, 50 → 1 (existing) |
| **Shift+F6** (new) | fresh session at the first stage of the next chapter: 1–10 → 11, …, 41–50 → 1. With a partial catalog it wraps to the first listed stage when no later chapter is listed |
| `--lives/--score/--level/--powerups` | existing dev entry (G5); used for quick native transition and finale checks |
| **`--env=<name>`** (new, dev only) | presentation override for art comparison: renders the chosen stage in another environment; never recorded (the environment is not in the header), shown in the debug strip, refused in automated modes except the review-sheet tool |
| F8 | saves the current stage recording, any stage 01–50 (`stageNN-…`), with its entry carry; unchanged |

### 4.7 F8, fresh session and retry semantics (unchanged, verified for any stage)

F8 records exactly one stage with its entry state (G5 C5). The file names use `%02d`. A recording of stage N verifies against `levels/NN.lua`; before the freeze it stops verifying if the stage is edited, which is intended. F2 retries from the exact entry carry. R after `over` or `complete` starts a new campaign at the entry stage with defaults. F7 cycles the fresh-session level. Tests run each on one stage per chapter.

## 5. Technical architecture for art and audio (module level)

### 5.1 Environment profiles and resource lifetime

- **Profile data** lives in `config/presentation.lua` `ENVIRONMENTS` (asset paths, atlas variant, optional LUT) and `config/lighting.lua` `environments` (an ambient offset added to the preset ambient, optional emissive tint overrides for bloom sources, optional ambient light sources). Classic's profile is the identity, so its frames stay byte-identical. The art values are G7_ENVIRONMENTS' (`V-n`).
- **Atlases.** Each new environment has its own terrain atlas `assets/sprites/terrain_<env>.png/.lua`. It carries the same sprite names as Classic, with the variant named after the environment. One file per environment gives bounded residency, one reviewable PR per environment pair, and an independent frozen hash after approval. The Classic `terrain.png` is never touched. A single combined new atlas was rejected: about 2 Mpx of field textures would need a 2048×2048 texture (16 MiB) to be resident everywhere.
- **Effects, units, items and UI** stay shared across environments; the frozen atlases are unchanged. Environment-specific decor (for example lamp posts or rubble piles) lives in the environment terrain atlas, drawn into the terrain cache or through the existing batches only. Decor never changes collision readability (`V-n`; test in B2/B3).
- **Palette and LUT.** The palette is 48/48 and `composite.glsl` loops over 48 columns. **G7 adds no colour and changes no shader.** An environment may ship `light_lut_<env>.png` built by `tools/lib/lightlut.lua` from environment ramps. **Row 3 must equal the master palette** (the composite's index-search contract), asserted by a spec. Every texel stays a palette colour. Tints such as "soft sun", "sodium" or "dusk" come from LUT ramps, the ambient offset and emissive colours; bloom is added after the composite and is not palette-bound. If a `V-n` finds that a new colour is unavoidable, that is a **palette amendment**: a shader change (the 48-column loop and the LUT width), the Fable model with an Opus review, new identity proofs, and an explicit owner decision. It is not planned.
- **Lifetime.** `src/render/env.lua` (new, presentation) owns environment resource sets. It loads lazily, keeps **at most two sets resident** (the live one and the prepared successor), and releases with `Object:release()` and `atlas.release(path)` (a new function that drops the image and its quads). Classic is not pinned, so a Classic set is released once the campaign is in Countryside. Arenas always use Classic.
- **Shader work: none expected.** Environment switching swaps an image uniform (`u_lut`) and data. No new pass, canvas or GLSL. **Fable 5.2 is not assigned**; it would be only if T-5 is overridden or a `V-n` approves a palette amendment or a new pass.

### 5.2 Audio module boundaries

```text
src/audio/cues.lua    PURE. (events of one tick, world (read only), app signals) -> cue requests
                      { cue, priority, pan (-1..1 from the event x in u), gain }, coalesced per
                      tick (e.g. one brick cue per tick per side), ordered deterministically.
                      No love, no clock; busted-tested.
src/audio/mixer.lua   LÖVE glue. Voice pools per cue (Source:clone of a static source), a global
                      SFX voice cap, priority-based stealing, per-cue cooldown in ticks (passed in
                      by the caller), bus gains (master x sfx|music x cue). A null mixer when
                      love.audio is absent, a source cannot be created, or --audio=off.
src/audio/music.lua   LÖVE glue. One stream per environment theme, cues as static sources;
                      prepare/start/stop/fade driven by tick counts; whole-file loops.
src/audio/init.lua    The facade the app calls: events(tick_events, world), signal(name, data),
                      prepare(env), stage_start(env), quit(), focus(flag).
config/audio.lua      Data: cue table (file, voices, priority, gain, cooldown), music table per
                      environment, bus gains, voice cap. Values come from G7_AUDIO (S-n).
```

- **Event consumption.** `states/arena.lua` `present(events)` calls `ctx.audio.events(events, self.world)` after `presentation.update`, with the same drained events: one call per simulated tick, so cue selection is tick-deterministic. The app signals `tally`, `over`, `complete` and `stage_start` from `enter_result`, `continue`/`install` and `start`. G7_AUDIO maps the sim events of Appendix C. A player's death is `tank_hit` (not friendly, not shielded) plus `player_life_lost`; there is no player `tank_destroyed`. Cues for `extra_life`, `player_stunned` and `powerup_*` use the existing fields.
- **No gameplay authority.** `src/audio` may require only the read-only sim modules listed in `tools/lib/render_purity.lua` (already scanned). It never writes world state, never draws from a sim RNG (any variation uses a presentation-side seeded RNG, like effects) and never reads the wall clock for decisions. `check_boundaries` keeps `src/sim` and `src/core` free of `src.audio`. Audio has no effect on hashes, replays or recordings, which `presentation_purity_spec` proves by running the cue mapping every tick.
- **Spatial panning.** Pan comes from the event's `x` (the battlefield centre maps to 0). SFX are **mono** so that OpenAL can position them. The exact LÖVE 11.5 positioning recipe (listener, distance model, `Source:setPosition`) is verified by a sandbox probe in D before it is relied on, recorded like the G6 mapping probe, and is not claimed natively until the listening session.
- **Overlap protection.** A per-cue voice pool limits simultaneous instances, a global cap limits the total, the lowest-priority voice is stolen, and per-tick coalescing handles events that arrive at the same time. Cooldowns are counted in ticks, so behaviour is identical at any frame rate. Under catch-up (up to five ticks per frame) cues are still requested per tick.
- **Lifecycle.** Install stops SFX voices. Quit stops and releases everything. Focus loss does not pause (consistent with G6 C2: no auto-pause; the simulation keeps running). Device loss or no device means the null mixer, with one status-strip notice and no crash.

### 5.3 Audio assets and tools

- **SFX:** `tools/sfx/` is a pure LuaJIT synthesiser using integer or fixed-point oscillators, noise from a seeded xorshift, envelopes and filters, and table-based waveforms instead of `math.sin`. The rendered bytes therefore do not depend on the platform's libm. Parameters live in `art/audio/sfx/<name>.lua` (data only), and the output is `assets/audio/sfx/<name>.wav`. `make audio-check` re-renders in memory and compares bytes, like `art-check`.
- **Music:** tracker-style data `art/audio/music/<track>.lua` (patterns, instruments defined as synthesiser parameters, tempo, loop) is rendered by `tools/music/` to PCM. The PCM is reproducible (sha256) on any machine. It is encoded to `assets/audio/music/<track>.ogg` by a **pinned authoring-time encoder** (T-7). The encoder is never shipped and never needed at runtime; LÖVE 11.5 decodes OGG Vorbis itself. Byte-identical re-encoding is not claimed across encoder builds. Reproducibility is defined as "the PCM re-renders exactly; the OGG records the encoder, its version and its settings".
- **Looping.** LÖVE 11.5 has no loop points, so a theme is a **seamless whole-file loop** (`setLooping(true)` on a stream). Intros and endings are separate cues. Seam quality is confirmed by listening (§6.8).
- **Packaging.** `art/` and `tools/` are already excluded from the `.love` (`tools/lib/lovepkg.lua` FORBIDDEN). `assets/audio/**` ships; `lovepkg.REQUIRED` gains the audio files and the environment atlases.

### 5.4 Asset manifest and provenance extensions (T-11)

- `assets/manifest.lua` entries gain fields that `tools/lib/assets.lua` checks:
  - `ai_assisted` (boolean, required);
  - `generator` (tool and the path of its source);
  - `params` (the source data path);
  - `reproducibility` (`"bit-exact"`, or `"pcm-exact; encoded by <encoder> <version> <settings>"`, or `"manual"`);
  - `sha256` of the shipped file;
  - `third_party` (a list of `{ name, license, role = "authoring tool" }` entries, for example the encoder; empty for in-repo tools).
  
  The fields are required for **every** entry, including the 12 existing ones. The backfill changes metadata only; no asset byte changes.
- `assets/PROVENANCE.md` gains a table per new asset family (environment atlases, SFX, music) and an **AI-assisted content register** for the G9 Steam AI disclosure (what, which model or agent, which human review, which approval date).
- Licences: all new content is proprietary game content (`NOTICE.md`). Nothing with uncertain commercial-use rights is used: no external samples or packs, no fonts, no cloud generation (owner request §6, §9). The authoring-time encoder's licence is recorded but does not apply to its output.

### 5.5 Build and check additions

| Target | Content | In `make check`? |
|---|---|---|
| `validate` | 50 levels, catalog, chapter and placement rules; manifest fields | yes |
| `art-check` | + environment atlases and LUTs (bit-exact) | yes |
| `audio-check` (new) | SFX re-render, byte comparison; music *source* parse and PCM hash of a short excerpt per track | yes |
| `music-check` (new) | full PCM re-render of every track, compared by sha256 | no (G7-E and G7-F gates only) |
| `campaign-diag` (new) | extended multi-seed diagnostics, report to `build/campaign-diag/` | no (C and F) |
| `test` | + gate-tier diagnostics, lock, compatibility, audio mapping and mixer specs | yes |
| `smoke` | + one direct non-Classic stage run at one window size, with `--audio=on` (dummy driver) and a new pin | yes |
| `render-check` | the F6 sweep now covers 50 stages and 5 environments; `stale-env` fault | yes |
| `shader-check` | identity and LUT checks per environment profile | yes |

## 6. Validation and acceptance strategy

### 6.1 Layers

| Layer | Content | Runs |
|---|---|---|
| L0 data | strict parsing, dimensions, legal terrain (no `X`), markers, canonical HQ and spawn placement, HQ enclosure, enemy-to-HQ reachability, player-spawn reachability, V-S connectivity, roster sum and sequence consistency, environment equals chapter, identity equals position, unique names, completeness (F), lock (after the freeze) | `make validate` + specs; about 1.1 ms per file |
| L1 simulation invariants | world invariants 3–14, terrain invariant 9, bullet rise 4b and stun 14b every tick, under the bot and under random play | fuzz gate tier (representative stages, §6.3) in `make check`; extended tier over all 50 in F |
| L2 deterministic diagnostics | 1P/2P runs with the diagnostic bots; blocking structural failures vs flags (§6.3) | gate tier in `make check`; extended outside |
| L3 integration | session chain across the four boundaries, stage 50 → complete, dev selectors, F8 on stages of every chapter, carry exactness, audio signals | specs (app state with test doubles) |
| L4 real app | smoke (historical pins + one non-Classic pin), render check (F6 sweep across 50 stages, stale-env fault), shader check (identity and LUT per environment) | `make check` (sandbox) |
| L5 audio | mapping, mixer, cadence, purity, reproducibility | `make check`; `music-check` at E and F |
| L6 performance structure | worst-case frame per environment (draw calls, canvas switches, texture memory), environment-switch memory | `--perf --stage=N` per environment in F (sandbox structural) |

### 6.2 Deterministic identity

The lock (§2.3) pins every stage's bytes and ids. Four `_g7_` goldens pin representative new content end to end (T-9). They are rules 3, one per new environment (stages chosen by G7_CAMPAIGN, for example one mid-chapter stage each), mixed 1P/2P, and some include an entry carry. Like `_g6_`, they replay in a second LuaJIT process and at 24 px and 32 px presentation, and run through the cadence and purity specs. Their outcome is whatever the generator's scripted and bot input produces: **no seed scan for victories**.

### 6.3 Multi-seed diagnostics (unified contract, F1)

This section and `docs/design/G7_CAMPAIGN.md` §F.3 state one contract. The tool is `tools/campaign_diag.lua` (pure LuaJIT, sandbox evidence).

**Gate tier** (`tests/sim/campaign_diag_spec.lua`, in `make check`): **every listed stage × {1P, 2P} × one fixed seed (campaign seed 1) × 2,400 ticks**, rules 3, fresh entry, `src/app/stage_bot.lua` (`collect = true`), **structural checks only**.

**Extended tier** (`make campaign-diag`, outside `make check`): fixed seeds **1–16** × entry profiles E0, E1, E2 × the generic bots (1P: HUNT, GUARD; 2P: HUNT, PAIR), plus 2P-solo (E1, GUARD), plus the 1 → last chain under E2; budget `max(3 × T1P, 10,800)` ticks (T2P in 2P). Run in C and F; its runtime is measured before the full 50-stage cross-product is committed to, and each report states the exact executed matrix and coverage. It is not repeated after unrelated documentation or presentation changes.

**Blocking (proven structural failures):**

- invalid content: the authoritative level validator and V-S contract, the catalog and content rules, and the creative lint L1–L9 for stages 03–50 (for 01/02 lint findings are reported only);
- an invariant violation or a simulation error;
- a determinism failure (a rerun of the same inputs gives a different result);
- a proven structural deadlock: a static reachability failure, or a breach of the spawner contract (roster left, fewer enemies than the cap, cooldown 0 and no pending marker after a tick).

**Flags (investigate; never proof of a broken level, never automatically fixed):** long enemy lifetimes, idle enemies, long or frequent spawn deferrals, windows without progress, bot timeouts, failed drops, low win rates, difficulty spikes and the S1–S7 indicators of G7_CAMPAIGN §F.3. A stage is never changed merely to satisfy weak bot behaviour.

**Frozen instruments.** Seeds, seed policy, bots, entry profiles, budgets and thresholds are frozen before balancing starts (a spec pins them, including the fingerprint of the instrument files); a change needs a separate commit that states the reason and re-runs the affected diagnostics. **Bots, seeds and fixtures are never adjusted to manufacture results.** The bot is a diagnostic: its win rate is not a difficulty measure. Before C1 balancing, a separate documented decision will determine whether a bounded generic bot improvement is useful.

### 6.4 Real-app checks

The render check's F6 loop already walks `args.STAGES` and now crosses every environment boundary and the 50 → 1 wrap. Each frame is checked against the active environment. The smoke keeps its six historical targets and pins and adds **one** direct non-Classic stage (for example `--stage=41 --players=2 --rules=3`) at the first window size only, with a new pin recorded in G7-F after the freeze. The shader check adds a per-environment identity case (neutral light gives the world canvas byte for byte) and the LUT row-3 assertion.

### 6.5 One consolidated gate per package

Each package runs `make check` **once**, on its finished state, and focused specs while it is in progress. F runs `make check` once more, plus `music-check`, `campaign-diag` (extended), the extended fuzz and the mutations, once. No package repeats the full suite for each fix. The fix pass after a review reruns the affected specs and the gate once. For the bounded G7-A tool corrections, the owner approved focused validation and both diagnostic tiers. The successful consolidated gate on `5963962` remains the package's historical gate evidence.

### 6.6 Expected `make check` growth

| Addition | Estimate (sandbox) |
|---|---|
| L0 validation of 50 files (+ specs) | < 2 s |
| lock and compatibility specs (catalog-size independence replays 8 stage goldens × 4 orders) | 15–30 s |
| diagnostics gate tier | 10–20 s |
| fuzz gate tier (representative list instead of 2 stages; same tick budget per cell) | +10–20 s |
| 4 `_g7_` goldens incl. second process, purity, cadence | 30–60 s |
| audio specs + `audio-check` | 10–25 s |
| render-check F6 over 50 stages (llvmpipe) | 20–60 s |
| shader-check per environment | 20–40 s |
| smoke: one extra run | 5–10 s |
| **Total** | **≈ +2.5–4.5 min** on a busted baseline of 602 s |

Risk: the gate approaches 15 minutes. Mitigations: catalog-size independence uses checkpoint comparison only, without presentation; the fuzz keeps its per-cell tick budget; long diagnostics stay outside; T-10 lets the owner choose a smaller gate tier.

### 6.7 The single native acceptance session (about 40 minutes)

`docs/acceptance/G7-macos.md`. It runs once at the reviewed HEAD on the owner's normal hardware, with display and audio-device facts recorded as observed. There is **no display change, no monitor or dock change, no repeated soak and no full gate**. Each row is PASS, FAIL or NOT TESTED.

| # | Entry | Check |
|---|---|---|
| E1–E5 | `love . --stage=N --players=1` (or 2) for one representative stage per environment (from G7_CAMPAIGN) | art readability on a real display: tanks, bullets, power-ups, HQ, forest concealment and terrain legibility; the environment's look; its music theme and SFX audible and balanced |
| T1 | optional dev entry at `--stage=10` (`--lives=9 --level=3 --powerups=grenade,grenade,grenade`), or a naturally reached transition | a chapter transition: environment, label and music switch cleanly; no stale art or sound; carry correct. Not observed → NOT TESTED natively (automated tests prove it, F5) |
| T2 | the same, optionally at `--stage=40` | 40 → 41 (dusk and fire profile) |
| T3 | optional dev entry at `--stage=50` | stage 50 victory → Campaign Complete with its cue; not required: automated tests prove completion (F5) |
| A1 | any stage, 2P keyboard | simultaneous events (grenade, multiple kills): no clipping or overload; panning left and right plausible |
| A2 | `--audio=off`, then F12 cycling (T-8) | silent fallback works; no error |
| P1 | F3 overlay during E1–E5 | FPS and draw calls observed and recorded; no claim beyond that session |
| C1 | optional | physical controller rows, only if the owner has pads (still an open release requirement) |

Sandbox evidence covers what the session does not: all four boundaries, all 50 stages and every validator.

Per F5 the owner is not required to clear difficult chapter finales repeatedly: acceptance prioritises representative gameplay, readability, sound quality and naturally reached transitions, and records unobserved scenarios as NOT TESTED. No display change, native soak, repeated full gate or controller purchase is required.

### 6.8 Consolidated art approval and listening review

- **Art (once, after B2 and B3):** `tools/g7_review_sheet` renders the same representative battlefield (one layout chosen in `V-n`) in all five environments, plus each environment's own representative stage. It uses the existing tanks, terrain, HQ, effects and power-ups, shader off and on, at 1× and 3×, with the three flash modes on one panel. The sheets are sandbox PNGs (llvmpipe) at one texel per pixel, labelled as sandbox. The owner judges them on their own display: approve, or one list of changes, followed by **one bounded fix pass**. The new atlases are frozen after approval. The native session confirms in-game readability.
- **Listening (once, after D and E):** a bundle with every SFX (WAV), every theme (OGG plus a 2× loop-seam excerpt), every cue, and a "mix scene" render: a deterministic replay of an intense 30 s of stage play, mixed offline by the same cue mapping and gains. The owner listens on their own equipment and returns one verdict and a single list of changes, followed by one fix pass.

### 6.9 Evidence classes (kept apart in `docs/evidence/G7.md`)

- **SANDBOX**: Linux, Xvfb, llvmpipe, LuaJIT, `SDL_AUDIODRIVER=dummy` (no audible output; audio glue only).
- **SANDBOX MOCKED**: fake `love.audio` objects and the graphics stub; logic only.
- **OFFLINE RENDER**: SFX and music PCM produced by the tools; proves reproducibility, not playback on any device.
- **NATIVE**: the owner session only.

No class is ever presented as another.

## 7. Performance and memory plan

### 7.1 Budgets retained

Draw calls ≤ 100 and canvas switches ≤ 12 per frame. N2 stamp batching (one batch per lighting and emissive pass) and the existing structural budgets are retained. Lua heap growth ≤ 256 KiB in a steady-state soak, and texture memory constant **within a stage** (C7). Environment switching adds no canvas, pass or batch. Environment decor and ambient sources use the existing batches and the stamp atlas, which also needs **no new stamp sizes unless `V-n` requires them; any new stamp goes into the single up-front atlas**. The G3 F-02 and G4 D-R1 exceptions stay historical and transfer to nothing.

### 7.2 Memory estimates (assumptions stated)

Assumption: each new environment atlas has the Classic terrain atlas's dimensions, 1024×664 RGBA8 = **2.59 MiB** of GPU memory. Its PNG is ≈ 86 KB indexed, like `terrain.png`; metadata ≈ 28 KB.

| Scenario | Texture memory (sandbox reference 9.42–9.53 MiB with Classic) |
|---|---|
| Inside any stage (one environment set resident) | ≈ 9.5 MiB, constant (equal-size atlases) |
| Tally before a chapter boundary (successor set prepared) | ≈ 12.1 MiB transient (+2.59), plus the successor's terrain canvases (+0.74 MiB, already the case for any prepared successor) |
| After install | back to ≈ 9.5 MiB (the previous set released) |
| All five resident (rejected design) | ≈ 19.9 MiB |
| Environment LUTs | 48 × 8 × 4 B = 1.5 KiB each |

Audio (estimates; the inventory sizes come from G7_AUDIO):

- **SFX:** about 30–45 cues × about 0.35 s × 44.1 kHz × 16-bit mono ≈ 1.0–1.5 MB on disk and decoded in RAM.
- **Music:** 5 themes × 90–150 s at about 128 kbps stereo Vorbis ≈ 7–12 MB on disk, plus cues ≈ 0.5 MB. Streams keep only small decode buffers in RAM, so resident audio memory is ≈ 2–3 MB.

**`.love` growth:** ≈ +9–14 MB, from about 1 MB today.

### 7.3 Load-time and lifetime assessment method

- `--restart-profile` gains the `environment` warm phase (atlas decode and upload, LUT, music stream open) and logs it. The sandbox numbers are labelled sandbox. The native number comes from the T1/T2 transitions of the single session (no extra run). Expected order of magnitude: one 1024×664 PNG decode and upload is a few milliseconds natively; it lands in a warm step behind a tally overlay of at least 90 ticks.
- `perf` with `--stage=N` (existing) runs one structural capture per environment in F: worst-case draw calls and canvas switches, and texture memory constant over the capture.
- A **switch-cycle probe** (F, sandbox) runs the F6 sweep 1 → 50 → 1 twice. Texture memory after the second sweep must equal the first, and Lua heap growth must be within 256 KiB after a controlled GC. This proves bounded lifetime.

### 7.4 Release risks preserved (unchanged, still open)

These stay open: final 1440p native performance validation and the frame-pacing investigation (G9 at the latest); N3 benchmark display selection; the D-R3 restart hitch (now also measured at environment boundaries); D-R4 presentation interpolation (G8); the D-R2 catch-up limit; and physical controller validation (G6). **New:** native audio-device behaviour (latency, device change, output configurations) is validated only in the native session and on the devices actually used.

## 8. Owner decisions (technical)

Each decision has a recommended default; approving the plan approves the defaults.

| # | Decision | Options | Recommended default | If not approved |
|---|---|---|---|---|
| T-1 | Stages 01/02 and content identity | (a) retain 01/02 byte for byte, identity = position, lock at freeze; (b) revise 01/02 with a content-addressed archive; (c) rewrite and regenerate | **(a)** | (b) costs resolver work in tests, render check and smoke, and moves three historical smoke pins unless the smoke gains an archive mode; (c) breaks the frozen manifests (not allowed) |
| T-2 | Replay header | (a) no new field, `format` 1; (b) informational `env` or `content` fields | **(a)** | (b) adds unverified metadata and tests that it stays inert |
| T-3 | Difficulty levers and rules profile | (a) no `rules = 4`; levers in content (roster, sequence, terrain, stage number); per-stage interval/AI override as optional level data **only if a `C-n` asks**; (b) a new global formula under `rules = 4` with G7-only keys | **(a)** | (b) adds a profile, a tuning id, a frozen-behaviour proof set and a fourth golden family |
| T-4 | Package split, PR count, integration branch | (a) seven packages, about ten PRs into `g7/integration`; reviewed package PRs **pre-authorised to merge into `g7/integration` only**; `main` only on explicit authorisation; (b) one large PR; (c) PRs straight to `main` | **(a)** | (b) one very large review; (c) partial G7 on `main` |
| T-5 | Environment resource architecture | (a) one terrain atlas per environment, data profiles, optional environment LUT (row 3 identity), no palette change, no shader change, ≤ 2 sets resident; (b) a single combined atlas, all resident; (c) a palette or shader extension | **(a)** | (b) ≈ +10 MiB resident and one huge art PR; (c) Fable shader work, new identity proofs, a palette amendment |
| T-6 | Audio format policy | SFX: 16-bit PCM **mono** WAV at 44.1 kHz, static. Music: OGG Vorbis stereo at 44.1 kHz, quality ≈ 128 kbps, streamed, whole-file loops | **as stated** | 48 kHz (no benefit for synthesised content), or WAV music (≈ 80–130 MB) |
| T-7 | Music toolchain | (a) in-repo tracker data + pure-LuaJIT renderer + a **pinned authoring-time OGG encoder** (never shipped; version, settings and licence recorded); (b) a commissioned composer (Pipeline B analogue); (c) runtime synthesis | **(a)** | (b) external contract and licence assignment; (c) CPU cost at runtime and a much larger runtime |
| T-8 | Development controls | `--audio=on\|off`, `--music=on\|off`, **F12** cycles all / SFX only / off; **Shift+F6** chapter jump; **`--env=<name>`** presentation override (dev only, never recorded) | **yes** | fewer controls; native transition checks take longer |
| T-9 | New goldens | (a) four `_g7_` rules-3 goldens of representative new stages after the freeze, plus the lock; the 17 stay frozen and `_g6_` becomes frozen; (b) lock only, no new goldens | **(a)** | (b) new content is pinned by ids but not by an end-to-end simulation trace |
| T-10 | Gate structure and seed counts | gate tier (1 seed × 2,400 ticks × all stages × 1P/2P, hard checks) in `make check`; extended 16 seeds outside, run in C and F; `music-check` outside, run in E and F | **as stated** (≈ +2.5–4.5 min gate) | smaller gate tier (representative stages only) or more seeds |
| T-11 | Provenance fields | the new required manifest fields (§5.4) for **all** entries, backfilling the 12 existing ones; an AI-content register in PROVENANCE.md | **yes** | new assets only (a less complete G9 disclosure) |
| T-12 | Native acceptance scope | one session of about 40 min (§6.7) after the final review; one art approval and one listening review asynchronously before it; controllers optional | **yes** | more sessions (not recommended) |

### Campaign (C-n), visual (V-n) and sound (S-n) decisions

The full options, rationale and consequences are in the source documents; this table lists the recommended default of each (approving the plan approves the defaults). Source: campaign `docs/design/G7_CAMPAIGN.md` §H, visual `docs/design/G7_ENVIRONMENTS.md` §9, sound `docs/design/G7_AUDIO.md` §10.

| # | Decision | Recommended default |
|---|---|---|
| C-1 | Stages 01 and 02 | Keep both byte for byte as the first two Classic stages (consistent with T-1) |
| C-2 | Spawn interval and AI aggression | Formula and AI tuning unchanged; rosters carry the late-game difficulty |
| C-3 | Chapter structure | Opener dip, recovery stages at the fifth and ninth of each chapter, fortress finales; no special finale mechanics |
| C-4 | Difficulty ceiling | As designed: stage 50 is the peak (9 Armor, difficulty 10); late stages 6–8 Armor |
| C-5 | 2P scaling | The same rosters in 1P and 2P; a survivor after an elimination plays on under 2P rules |
| C-6 | Spawn order in new stages | An explicit `sequence` in all 48 new stages |
| C-7 | Naming tone | Short original English place or operation names (campaign doc §E.3) |
| V-1 | Reserved-hue exception scope in environment atlases | Same sprite roles as Classic, approved explicitly; `artrules` records the atlas list |
| V-2 | Readability gate for mid-tone grounds | Classic-relative silhouette gate (environments doc §2.4) |
| V-3 | Environment ambient offsets | Countryside 0, Industrial 0, Winter 0, Stronghold −1 (clamped to [−1, 0]) |
| V-4 | Environment light fixtures | Industrial lamps and Stronghold braziers as light sources, deterministic placement (cap 6, spacing ≥ 3 tiles) |
| V-5 | Environment LUT variants | None: one approved LUT |
| V-6 | Palette and frozen assets | No palette amendment, no frozen-asset change (palette stays 48/48; no shader change) |
| V-7 | HUD environment labels | `CLASSIC BRICK`, `COUNTRYSIDE`, `INDUSTRIAL`, `WINTER`, `STRONGHOLD`, from the level `env` |
| V-8 | Common review layout | `levels/02.lua` rendered through `--env` |
| V-9 | Decoration and ambient particles | Decoration only inside the ground texture (plus V-4 fixtures); no ambient particles |
| S-1 | Music encoding and encoder policy | OGG Vorbis ≈ 128 kbps through a pinned authoring-time encoder (never shipped), PCM bit-exact, OGG recorded by sha256; FLAC as the fallback. No encoder exists in the sandbox today |
| S-2 | Layered vs flat music | Flat: one stream per theme |
| S-3 | Theme length and cue set | One theme per environment (90–105 s whole-file loop), 5 start stingers, shared clear and game-over jingles, one campaign-complete fanfare |
| S-4 | Music continuity within an environment | Resume at the next bar; restart on environment change and fresh sessions |
| S-5 | SFX variation | 1–3 pre-rendered variants per cue, chosen deterministically; no runtime pitch |
| S-6 | Stereo panning | Mono SFX panned by battlefield x, width 0.5; music unpanned |
| S-7 | Player tread loop | A quiet loop per player while moving |
| S-8 | Focus loss | Keep playing (the simulation keeps running, G6 C2) |
| S-9 | Loudness targets | Music −19 LUFS integrated, −5 dB bus; per-class SFX targets; sample peak −1 dBFS |
| S-10 | Audio in arenas | SFX only, no music |
| S-11 | Listening bundle location | Generated into `build/listening/` with a committed README of hashes and loudness |

**T-4 is approved as stated in F6 (§11):** package PRs may merge into `g7/integration` after independent approval of the exact current HEAD; `main` is touched only on a separate explicit owner authorisation.

## 9. Complexity, risks and non-goals

### 9.1 Complexity estimates

| Package | New src | Tools | Tests | Data and assets | Effort |
|---|---|---|---|---|---|
| A | 350–500 | 500–800 | 600–900 | lock (2 stages), manifest | M |
| B1 | 300–450 | 150–250 | 500–700 | — | M |
| B2 | — | 400–800 (generators) | 100–200 | 2 atlases (+ LUTs), art sources | L |
| B3 | — | 400–800 | 100–200 | 2 atlases (+ LUTs), art sources | L |
| C1 | — | — | 50–100 | 18 level files (≈ 670 lines) | M |
| C2 | — | — | 50–150 | 30 level files (≈ 1,100 lines), lock | L |
| D | 600–850 | 500–800 | 700–1,000 | SFX params + 30–45 WAV | L |
| E | 50–150 | 700–1,100 | 150–300 | tracker data (1,500–3,000 lines) + 9–12 OGG | L |
| F | 50–150 | 400–700 (gen, mutations) | 400–700 | 4 goldens, evidence, docs | M |
| **Total** | **≈ 1,400–2,100** | **≈ 3,000–5,000** | **≈ 2,700–4,200** | **≈ 5,000–7,000 lines of data** | ≈ 2–2.5 × G5 |

About 30–40 mutations (`tools/g7_mutations.sh`). Candidates:

- a golden or level byte altered; `update_goldens` rewriting `_g6_`;
- `stages[i] ~= i` accepted; environment ≠ chapter accepted; the lock not checked; the completeness rule off;
- the environment leaking into the hash; `stage_id` folding `env`;
- a stale atlas, batch or LUT after a switch; a set never released; more than two sets resident;
- the HUD label from the census in a stage; Shift+F6 targets wrong; stage 50 not completing; 50 → 1 wrap broken;
- the carry altered at a chapter boundary; stun or power-up carried;
- audio writing world state; audio drawing from the sim RNG; cues dependent on the frame rate; no voice cap; no fallback when the device is missing; music of the old environment still playing after install;
- `audio-check` or `music-check` not comparing bytes; a manifest AI field missing;
- the diagnostics hard failure suppressed; the per-stage interval override (if adopted) not folded into `stage_id`.

### 9.2 Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Legacy drift (goldens, ids, pins) | compatibility broken | §2.7 proofs, frozen manifests for all 17, refusal in `update_goldens`, mutations, `git diff` evidence |
| A `C-n` wants to revise stage 01/02 | pins move | T-1 default; option B prepared (§2.5, §2.6); separate owner decision |
| Spawn interval flat from stage 31 (60/45) | the late curve relies on roster and terrain | G7_CAMPAIGN's levers 1–2; the content-level override (§2.4) if a `C-n` approves; never a global formula change |
| Palette at capacity (48/48) | new environments may lack colour range | LUT ramps, ambient and emissive tints; any new colour is a `V-n` palette amendment with shader work (not planned) |
| Art quality of four environments from an AI pipeline | the commercial bar is missed | one comparative sheet, one approval, one fix pass; Pipeline B remains an owner option (ART_DIRECTION §7) |
| Decoration misread as terrain | gameplay readability suffers | `V-n` rules + a decor-on-matching-terrain test + native E1–E5 |
| Stale resources at environment switches (SpriteBatch bound to the old image, quad cache, LUT) | wrong art after a boundary | `render.env` ownership, rebinding, F6 sweep over 50 stages, `stale-env` fault, gfx-stub assertions |
| Hitch at chapter boundaries (atlas decode) | visible stall | warm step behind the tally; `--restart-profile`; native T1/T2 observation; D-R3 stays open |
| Bot ≠ human difficulty | false confidence in balance | indicators are relative and soft; human judgement decides; no bot or seed manipulation |
| Content churn invalidates development recordings | lost repro files | expected before the freeze (the runner message says re-author); lock after the freeze |
| Gate time approaches 15 min | slower iterations | tiers (§6.6), T-10, focused specs while developing |
| Audio behaviour differs by device and OS (panning, latency, device loss) | native-only surprises | mono + panning probe, null-mixer fallback, mocked tests labelled, native A1/A2 |
| OGG loop seams | audible clicks | whole-file seamless loops designed in the renderer, 2× seam excerpts in the listening bundle |
| Authoring-time encoder dependency | reproducibility questions | PCM is the reproducible artefact; the encoder pinned and recorded; never a runtime dependency (T-7) |
| Integration conflicts in `states/arena.lua` | rebase pain | seams fixed in A (§3.2), merge order A first |
| Owner review load (art, listening, PRs) | delays | one art approval, one listening review, one native session; reviewable PR sizes |
| Large binary assets in a public repository | assets copied | already the case for art; proprietary licence (`NOTICE.md`); unchanged policy |

### 9.3 Explicit non-goals

No bosses, PvP, online play, level editor, RPG systems, new enemy archetypes or new power-ups (Gun and Ship stay off, Q1). No new rules profile, tuning value change or changes to the accepted movement, bullet, destruction, upgrade or stun mechanics. No menus, settings UI (including audio settings), persistence, high scores, "continue from stage", pause screen, polished transitions or controller navigation: these are **G8**. No hard or loop mode after stage 50 (Q9). No Steamworks, packaging or signing (G9). No external samples, packs, fonts or cloud generation. No changes to the frozen `units`, `fx`, `ui` or Classic `terrain` atlases or to the palette without an explicit owner decision. No start of G8.

## 10. Deliverables of the implementation phase

- Code: `config/campaign.lua` (v1 catalog), validator and campaign extensions, `src/render/env.lua` and the environment plumbing, `src/audio/*`, `config/audio.lua`, the dev controls, and the HUD environment label.
- Content: `levels/03.lua` … `levels/50.lua`; four environment atlases (plus optional LUTs) with art sources; 30–45 SFX WAV with parameters; five themes and the cues as OGG with tracker sources.
- Tools: `tools/{freeze_g7_baseline,freeze_campaign,campaign_diag,gen_g7_replay_inputs}.lua`, `tools/sfx/`, `tools/music/`, `tools/g7_review_sheet/`, `tools/g7_mutations.sh`; Make targets `audio-check`, `music-check`, `campaign-diag`.
- Tests and fixtures: `replays_g6.sha256.lua`, `campaign_v1.lock.lua`, four `_g7_` goldens, invalid level fixtures for each new rule, compatibility, lock, diagnostics, environment, audio and integration specs.
- Documentation: on approval, the contract amendments are committed with G7-A:
  - GAME_DESIGN §5 (catalog, chapter and identity rules, campaign v1) and §8 (audio consumption);
  - TECHNICAL_DESIGN §4 (`src/audio`), §7 (no header change; catalog independence), §8 (environment resource sets, no shader change), §9 (`config/campaign.lua` schema, level rules, optional per-stage field if adopted) and §10 (new test rows);
  - ART_DIRECTION §4 and §7 (environment profiles, audio tools);
  - the ROADMAP G7 row; `assets/PROVENANCE.md` and `assets/manifest.lua` (fields).
  
  Also: `docs/evidence/G7.md` with diagnostic reports and review sheets, `docs/acceptance/G7-macos.md`, and the listening bundle.

**This plan is documentation only.** It changes no code, level, asset, test or fixture, and no full gate was run for it (owner request: no full gate for documentation-only changes).

## Appendix A — Code and test changes when the order grows from 2 to 50 (no golden byte touched)

1. `config/campaign.lua`: `stages` 1..50, `version`, `chapters` (A schema, C content).
2. `src/sim/campaign.lua`: `check_config` rules (§2.3), `chapter_of`. `next_stage`, `cycle_stage`, `advance`, `stage_seed` and `world_opts` are unchanged.
3. `tools/validate_levels.lua`: environment = chapter, identity = position, unique names, canonical placement, player-spawn reachability, open-path warning, completeness (F), lock (after the freeze).
4. `src/app/args.lua`, `states/arena.lua`: unchanged for `--stage` and F6. Add Shift+F6, `--env` and `--audio`/`--music`, and pass `plan.env`.
5. `src/ui/hud.lua`: the stage environment label from `env`.
6. `tools/g4_fuzz.lua`: a representative stage list for the gate tier; `--stages=all` for the extended tier.
7. Tests edited (§1.5): `campaign_spec` (order, last stage 50, wrap 50 → 1, reject 51), `stage_mode_spec` (`--stage=51` rejected), `campaign_flow_spec` (F6 cycles and complete on injected and real orders), `golden_manifest_spec` (17 frozen, `_g7_` allowed), `update_goldens` (refuses `_g6_`), `presentation_purity_spec` and `rules_compat_spec` name families (`_g7_` counted, filters unchanged for legacy).
8. Unchanged by construction: `replay.lua` (stage bounds already 1..50), `level.stage_id`, `stage.interval`, all sim modules, all 17 goldens, `smoke_expect.sh` historical pins, `tuning.lua`.

## Appendix B — Stage file contract after G7 (unchanged format unless a `C-n` adds a field)

```lua
-- Stage 37 "<name>" (G7, campaign v1). Original layout, drawn from scratch; not traced.
return {
  id = 37, env = "winter", name = "<name>",
  roster = { basic = 6, fast = 5, power = 5, armor = 4 },   -- sum 20
  sequence = "....................",                          -- optional (G7_CAMPAIGN policy)
  -- spawn_interval = { p1 = ..., p2 = ... },               -- ONLY if approved (§2.4)
  map = { --[[ 26 rows x 26 chars; E at cols 0/12/24 rows 0-1; 1 at (8,24); 2 at (16,24); H at (12,24) ]] },
}
```

## Appendix C — Event inventory available to audio (emitted at `4c055af`)

Simulation (`world.events`, drained once per tick in `states/arena.lua` `tick` → `present`):

- `shot`; `bullet_cancel`; `bullet_hit_solid` (`terrain` = steel/brick/block/bound); `terrain_destroyed` (`terrain`, `cells`); `terrain_changed` (Shovel).
- `tank_hit` (`friendly`, `shielded` under rules ≥ 2, `archetype`, `hp_left` on enemies, `x`, `y`); `tank_destroyed` (enemies; `by_kind = "powerup"`, `cause = "grenade"` for Grenade kills).
- `bullet_hit_hq`; `hq_destroyed`; `enemy_spawn_marker`; `spawn_blocked`; `tank_spawn`; `tank_respawn` (`shield`); `respawn_blocked`.
- `powerup_spawned`, `powerup_removed`, `powerup_failed`, `powerup_taken` (`kind`, `slot`); `score`; `extra_life` (`granted`, `source`); `player_upgraded`; `player_life_lost`; `player_eliminated`.
- `effect_expired` (`effect` = shield / clock / shovel / stun); `shovel_warning`; `player_stunned` (rules 3).
- `stage_clear` and `game_over` (`reason`, `score`).

There is no player `tank_destroyed`: a player's death is a non-friendly, non-shielded `tank_hit` followed by `player_life_lost`.

App (signals, not sim events): stage start or install, `tally`, `over`, `complete`, F2/F6/R restarts, focus, quit. There is no pause (Esc and P quit the dev build until G8).

## Appendix D — Frozen reference values (quick reference for every package)

| Item | Value | Pinned by (after G7-A) |
|---|---|---|
| Tuning id, rules 1 | `26a231f3` | `rules_spec` literal (existing) |
| Tuning id, rules 2 | `15bc6fa1` | `rules_spec` literal (existing) |
| Tuning id, rules 3 | `cb459ac5` | `rules_spec` literal (new) |
| Stage 01 ids | 1P `8ecf0892`, 2P `3ef58a5c` | `campaign_lock_spec` (new) and the goldens |
| Stage 02 ids | 1P `d32e7fe8`, 2P `6d3df3ab` | same |
| Arena ids | g2_terrain `8b30c45c`, g3_showcase `dfc45eb7` | the goldens (existing) |
| Smoke pins | `581f15d4`, `ac2a42a0`, `615951bb`, `f6f0f0c0`, `ba390cdb`, `45a24c9c` | `tools/lib/smoke_expect.sh` (unchanged) |
| Golden files | 17 (14 in `replays.sha256.lua`, 3 in the new `replays_g6.sha256.lua`) | `golden_manifest_spec` |
| Golden directory fingerprint | `d684bd9e2cecad3b858f0079a5e04d679003e534751810ac92eaa2410f1ad50e` (`sha256sum tests/fixtures/replays/*.lua \| sha256sum` at `4c055af`) | evidence only (new `_g7_` files change it by design) |
| Spawn interval | `max(60, 180 − 4·(N − 1))`, ×75 % in 2P; floor reached at stage 31 | `stage.interval` (unchanged); tuning keys frozen |
| Frozen atlases | `units`, `terrain` (Classic), `fx`, `ui` `frozen_rgba_sha256` in `art/src/atlases.lua` | `make art-check` |
| Master palette | 48 / 48 colours; composite loop fixed at 48 | `art/palette.gpl`, `composite.glsl` (unchanged) |

## 11. Owner approval and final clarifications (F1–F6)

Master plan review of `b9074f698172bc2f6bf9f3c9453e08379ece54b8`: **APPROVED WITH CLARIFICATIONS**. All 39 recommended defaults (T1–T12, C1–C7, V1–V9, S1–S11) are approved, subject to the following. The master planning phase is finished.

**F1 — Unified diagnostic contract.** Resolved in §6.3 and G7_CAMPAIGN §F.3. The gate tier is the lightweight one (every listed stage, both player counts, one fixed seed, 2,400 ticks, structural checks only). The extended tier uses fixed seeds 1–16 outside `make check` with the richer entry profiles and generic bots. Runtime is measured before committing to the full cross-product, and the exact executed matrix and coverage are reported. Proven structural failures block; heuristic indicators are flags. Instruments and seed policy are frozen before balancing. New creative authoring constraints apply to stages 03–50; 01/02 stay byte for byte, and incompatibilities with the new lint rules are reported, not fixed. The authoritative level validator and V-S contract are unchanged.

**F2 — Content freeze timing.** G7-A freezes stages 01 and 02 and all 17 existing goldens. For stages 03–50: C2 produces a fully validated candidate and candidate identity manifest; F integrates and validates it; bounded balance corrections from owner acceptance are allowed before the final production lock; new G7 fixtures are generated or updated against the final approved content. The immutable production campaign lock becomes final after balance approval. An approved balance correction of an unreleased candidate needs no new campaign content version. Existing historical fixtures and identities are never modified. A later change to frozen production content needs explicit approval and a compatible resolution strategy.

**F3 — Audio production and runtime.** A pinned, checksummed, commercially suitable authoring-time OGG Vorbis encoder is approved in the developer tooling environment; sandbox-side encoding is preferred and no manual encoding on the owner's Mac is required. The exact tool version, source, licence, settings and hashes are recorded. OGG decoding and streaming are probed in the supported LÖVE runtime before the complete music inventory is produced. The FLAC fallback is not automatically authorised if it needs a substantial package-size increase: a material encoder blocker is reported before the delivery format changes. Native playback is verified in the final native session, not as a prerequisite to producing music. Runtime clarifications are in G7_AUDIO (header).

**F4 — Environment readability.** V1–V9 are approved; see G7_ENVIRONMENTS (header).

**F5 — Owner acceptance and review workload.** One consolidated art approval, one listening review and one native gameplay session of about 40 minutes. The owner is not required to clear difficult chapter finales repeatedly to prove integration. Automated tests prove every chapter boundary, exact carry and stage-50 completion. Native acceptance prioritises representative gameplay, readability, sound quality and naturally reached transitions; unobserved scenarios are recorded as NOT TESTED natively. No mandatory display change, native soak, repeated full native gate or controller purchase. All earlier pre-release risks stay open.

**F6 — Integration workflow (T4).** `g7/integration` is created from the exact reviewed planning tree, preserving its history; package branches target it; the documentation-only planning PR is superseded without a separate merge into `main`. Each package gets one consolidated independent review and a bounded fix pass if needed. A package PR may merge into `g7/integration` after independent approval of the exact current HEAD, using an exact-HEAD guard; material changes after the review are verified before the merge. No separate owner authorisation is needed for internal packages; no self-approval replaces the independent review; no merge into `main` without separate explicit owner authorisation. Integration history stays clean and evidence stays package-specific. Development uses focused tests and the consolidated gate strategy.

