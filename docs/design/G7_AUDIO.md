# G7 — Audio design: runtime, sound effects and music (v1, approved with clarifications)

**Approved with clarifications** (S-1 … S-11, master plan review of `b9074f6`). Owner clarification
**F3** (`docs/plans/G7_PLAN.md` §11) governs wherever it differs from the text below:

- **Encoder (S-1).** A pinned, checksummed, commercially suitable authoring-time OGG Vorbis encoder
  installed in the developer tooling environment is approved; sandbox-side encoding is preferred and no
  manual encoding on the owner's Mac is required. Record the exact version, source, licence, settings
  and hashes. Probe OGG decoding and streaming in LÖVE 11.5 before producing the music inventory. The
  FLAC fallback is **not** automatically authorised if it needs a substantial package-size increase:
  report a material encoder blocker before changing the delivery format. Native playback is verified in
  the final native session, not before music is produced.
- **Voice cap.** The global cap of 24 SFX voices counts every allocated voice, including fading or
  retiring voices and tread loops. Stealing reuses voices and never allocates unbounded transient
  sources.
- **Frozen overlays.** Audio transitions and ramps keep advancing while a stage result is frozen,
  using application ticks or time where the simulation does not run.
- **Determinism.** Deterministic mapping and cue requests are a different claim from native backend
  playback timing, which is not deterministic.
- **Failure.** Audio-disabled and device-unavailable states fail safely, and F12 behaves coherently
  with backend availability (it never claims audio that the backend cannot produce).
- Simulation purity and gameplay determinism are preserved.

Companion to `docs/plans/G7_PLAN.md` (package **G7-D audio runtime and SFX**, package **G7-E music**,
technical decisions T-6, T-7 and T-8) and `docs/design/G7_CAMPAIGN.md` (chapters and stages). This
document specifies:

- how the game turns simulation events into sound without gaining any gameplay authority;
- the complete SFX inventory with reproducible synthesis recipes;
- the music identity, inventory, data format, renderer and transitions;
- the single consolidated listening review.

Sound owner decisions are numbered `S-n` (§10).

Rules that apply throughout:

- Audio is presentation. It consumes events and reads the world read-only, never writes simulation
  state, never draws from a simulation RNG and never reads the wall clock for a decision. It cannot
  change a hash, a replay, a recording, a golden or a smoke pin.
- All sound is original and synthesised by in-repo tools from in-repo data. There are no samples, no
  sample packs, no cloud generation and no transcriptions. No reference game audio is listened to,
  transcribed or analysed while authoring.
- No new runtime dependency. LÖVE 11.5's own `love.audio` and `love.sound` are the only runtime
  facilities used.
- Evidence classes stay separate:
  - SANDBOX: `SDL_AUDIODRIVER=dummy`, no audible output.
  - SANDBOX MOCKED: fake `love.audio`.
  - OFFLINE RENDER: PCM produced by the tools.
  - NATIVE: the owner's listening and play session.

  No class stands in for another.

---

## 1. Current-state audit (measured at `4c055af`)

### 1.1 What exists

| Item | Finding |
|---|---|
| Audio code | **None.** There is no `src/audio/`, and nothing in `src/` calls `love.audio` or `love.sound` |
| Audio assets | **None.** No WAV, OGG or FLAC is tracked; `assets/manifest.lua` has no audio entry |
| `conf.lua` | leaves `audio` and `sound` enabled (LÖVE default); disables physics, video and touch |
| Automated runs | every tool exports `SDL_AUDIODRIVER=dummy` (and `ALSOFT_DRIVERS=null`) |
| Boundaries | `tools/lib/boundaries.lua` already forbids `src.audio` in `src/sim` and `src/core` |
| Purity scan | `tools/lib/render_purity.lua` `DIRS` already lists `src/audio`. Its rules forbid requiring a sim mutator, writing world fields, calling `step`, and wall-clock reads (`os.time`, `os.clock`, `os.date`, `love.timer`) |
| Design contracts | TECHNICAL_DESIGN §4 reserves `src/audio/` for event → sound mapping, source pooling and music, under render-like rules; GAME_DESIGN §8 makes events the interface |
| Packaging | the `.love` packs `main.lua conf.lua src config levels assets`; `art/` and `tools/` are excluded |

### 1.2 Sandbox probes (LÖVE 11.5 under Xvfb, dummy/null drivers; SANDBOX evidence, no audible output)

Probe programs were run from the session scratchpad, never from the repository.

| Probe | Result |
|---|---|
| Concurrent static sources | exactly **64** sources played at once; the 65th failed to start. This is the OpenAL Soft default on this device. **Native limit: not measured; recorded in the native session** |
| Distance model, scene effects | default `inverseclamped`; `getMaxSceneEffects` = 64 |
| `Source:setRelative` / `setPosition` | accepted on mono sources |
| `QueueableSource` | available (not used; §2.1) |
| `SoundData:encode` | **absent** in 11.5: LÖVE cannot write audio files |
| FLAC decode, mono | a Python-written FLAC (verbatim subframes, 44.1 kHz) decoded to 44,100 samples, with sample values equal to the input |
| FLAC decode, stereo, Rice-coded | a Python-written FLAC (fixed order-2 predictor, Rice partitions, 32 kHz, 2 s) decoded to 64,000 samples × 2 channels. Sample 1000: −0.21311 / 0.19736 against −0.21310 / 0.19736 expected (16-bit quantisation). It opened as a `stream` source with looping. The file was 0.63× the WAV size on that test signal |
| OGG Vorbis decode | **not probed**: there is no encoder in the sandbox to produce a test file. LÖVE 11.5 bundles a Vorbis decoder; G7-E's first step verifies decode, stream and loop (§6.6) |

### 1.3 Tools available for offline audio

| Available | Missing |
|---|---|
| `luajit`, `love` 11.5, `xvfb-run`, `python3` (no numpy, no PIL) | `oggenc`, `ffmpeg`, `sox`, `lame`, `flac`, `opusenc`, `aplay` |

`tools/bootstrap.sh` installs only busted and luacheck (rocks) and StyLua. **Consequence:** WAV
writing, FLAC writing, synthesis, mixing and loudness measurement can be done in pure LuaJIT inside the
repository. **OGG encoding cannot be done in the sandbox today.** It needs a pinned authoring-time
encoder, which is decision S-1.

### 1.4 Simulation events (verified against the emit sites in `src/sim`)

`world.emit` stamps every event with `tick`. There are **28 event types**:

| Event | Fields (besides `type`, `tick`) | Audio use |
|---|---|---|
| `shot` | `tank, bullet, dir, x, y` (bullet centre), `tank_x, tank_y` (shooter box) | shots |
| `bullet_cancel` | `a, b, x, y` | cancel |
| `bullet_hit_solid` | `bullet, kind = bound\|solid, cell, terrain` (steel > brick > block), `at_spawn, x, y` | impacts |
| `terrain_destroyed` | `bullet, terrain = brick\|steel, cells` | destruction |
| `tank_hit` | `tank, bullet, by, friendly, x, y` (bullet centre), `archetype` and `hp_left` (enemies), `shielded` (rules ≥ 2) | armour hits, shield deflects, **player death** |
| `tank_destroyed` (bullet kill) | `tank, archetype, x, y, by, by_kind, by_slot, by_archetype, bullet, hit_x, hit_y, roster` | enemy explosions |
| `tank_destroyed` (Grenade) | `tank, archetype, x, y, by, by_kind = "powerup", by_slot, cause = "grenade", roster` (no `bullet`) | grenade blast |
| `bullet_hit_hq` | `bullet, by, x, y, at_spawn, destroyed` | HQ hit |
| `hq_destroyed` | `x, y, by, by_kind, by_slot, by_archetype, bullet` | HQ destruction |
| `respawn_blocked` | `tank` | unmapped |
| `tank_respawn` | `tank, x, y, shield` (rules 2) | player respawn |
| `enemy_spawn_marker` | `point, x, y, archetype, roster` | spawn shimmer |
| `spawn_blocked` | `point, x, y, roster` | unmapped |
| `tank_spawn` | `tank, archetype, x, y, point, roster` | carrier cue (world read: `carrier`) |
| `stage_clear` | `stage, players, score` (rules ≥ 2) | music fade |
| `game_over` | `stage, players, reason` (`roster_destroyed`, `hq_destroyed`, `players_out`), `score` | music fade |
| `player_upgraded` | `slot, level, changed` | upgrade |
| `extra_life` | `slot, lives, granted, source = score\|powerup, reason` | 1-UP jingle |
| `powerup_taken` | `id, kind, slot, x, y` | pickups |
| `powerup_removed` | `id, kind, reason = replaced\|carrier_spawned` | soft poof |
| `powerup_failed` | `reason = no_location, roster` | unmapped |
| `powerup_spawned` | `id, kind, x, y, by, roster` | drop chime |
| `score` | `slot, points, reason, archetype, total, x, y` | unmapped (too frequent) |
| `player_life_lost` | `slot, lives, tank` | coalesced with the death |
| `player_eliminated` | `slot` | elimination tone |
| `effect_expired` | `effect = shield` (`slot`) / `clock` / `shovel` / `stun` (`slot`) | end cues |
| `terrain_changed` | `cause, to, cells` | unmapped (the pickup covers it) |
| `shovel_warning` | `left` | warning beeps |
| `player_stunned` | `tank, slot, by, by_slot, ticks, refreshed, x, y` | stun zap |

Power-up kinds are `star`, `grenade`, `helmet`, `clock`, `shovel` and `tank`.

**Facts that shape the mapping:**

- **There is no player `tank_destroyed`.** A player's death is a `tank_hit` with no `archetype`,
  `friendly = false` and `shielded` not true, followed by `player_life_lost`.
- Player tank ids are 1 and 2 (slot = id); enemies start at 3; arena dummies have no `archetype`.
- **No sim event exists for stage start, tally, campaign complete or continue.** Those are app phases
  in `src/app/states/arena.lua` (`start`, `enter_result` → `tally`/`over`/`complete`, `continue`, and
  the restarts F2/F6/F7/R; `TALLY_MIN_TICKS = 90`). After the outcome the world is frozen, but
  `present()` is still called every tick. The app therefore sends **signals** to audio (§2.3).
- **Ice slide** has no event. `src/render/anim.lua` already derives the skid read-only from
  `t.slide_dir` (nil → non-nil), and audio uses the same derivation.
- Relevant tunings (frozen): spawn marker 60 ticks; stage clear delay 180; spawn shield 180; Helmet
  and Clock 600; Shovel 1200; stun 180; extra life every 20,000 points.

---

## 2. Runtime architecture

### 2.1 Modules and boundaries

This follows G7_PLAN §5.2. One refinement is proposed: the mixer's voice **policy** is a pure
function over an injected backend. That lets the offline mix-scene tool (§9.1) run the identical
policy without LÖVE.

```text
src/audio/cues.lua     PURE. (tick events, world read-only, app signals, audio state) ->
                       ordered cue requests { cue, variant, priority, group, pan, gain_db, key }.
                       Mapping table, conditions, coalescing, per-tick caps, cooldowns, pan,
                       deterministic variant choice. No love, no clock.
src/audio/mixer.lua    PURE policy + backend interface. Voices per cue pool, per-group caps, the
                       global SFX cap, priority stealing, ducking envelope (tick-driven).
                       Backend calls: play(cue, variant, gain, pan), stop(voice), set_gain(bus, g),
                       is_playing(voice). No love in this file.
src/audio/music.lua    PURE state machine: stage_start / stinger / theme / fade / jingle / complete,
                       resume positions, tick-driven fades. Emits backend music commands.
src/audio/backend_love.lua  The ONLY file that touches love.audio / love.sound. Static Source per
                       cue variant + clones as pool voices (preallocated at load), stream Sources
                       for themes, pcall guards, a device-failure -> null switch.
src/audio/backend_null.lua  Records commands (tests, --audio=off, no device, any failure).
src/audio/init.lua     Facade: new(opts), events(tick_events, world), signal(name, data),
                       prepare(env), quit(), focus(flag), mode() (all / sfx / off).
config/audio.lua       Data: cue table, groups and caps, priorities, cooldowns, bus gains, duck
                       settings, music table per environment, loop metadata.
```

- `src/audio/*` may require only `src.core.*` and the read-only sim modules that
  `tools/lib/render_purity.lua` allows. `check_boundaries` keeps audio out of `src/sim` and
  `src/core`.
- **Why not `QueueableSource` / runtime synthesis:** it would put DSP on the frame loop and depend on
  frame timing. Offline rendering gives bit-exact files, review-able bytes and zero runtime cost
  (S-1 option (d) is rejected).

### 2.2 Event consumption path

```text
App tick -> sim step -> world.events drained in states/arena.lua tick
  -> state:present(events)
       presentation.update(self.pres, events, fw)        (existing)
       ctx.audio.events(events, self.world)               (new, same drained list, once per tick)
  -> cues.map(...)  -> mixer.request(...)  -> backend
```

- **One call per simulated tick**, including catch-up ticks (up to five per frame) and the frozen
  ticks after the outcome. Requests are therefore a function of the tick sequence, never of frame
  timing. The cadence spec proves this (§2.11).
- Requests of one tick are processed in a fixed order: priority descending, then cue id, then pan,
  then `key`. Ties never depend on `pairs()`.
- **Variation without RNG state:**

  ```text
  variant = 1 + (fnv1a32(tick, primary_id, cue_index) mod variants)
  ```

  `primary_id` is the bullet, tank or power-up id from the event. It is stateless, reproducible and
  cadence-proof, and it satisfies G7_PLAN's "presentation-side seeded variation" without a second
  RNG stream.

### 2.3 App signals

| Signal | Sent from (`states/arena.lua`) | Data |
|---|---|---|
| `stage_start` | `start` and install after `continue`; direct entry; F2/F6/F7/R; benchmark restart | `env`, `stage`, `fresh` (true for a new session or restart) |
| `prepare` | the new `environment` warm step (G7_PLAN §4.3) | `env` (opens the next theme stream, does not play it) |
| `tally` | `enter_result` → phase tally | `stage` |
| `over` | `enter_result` → phase over | `reason` |
| `complete` | `enter_result` → phase complete | — |
| `quit` | `App.run` on `love.event` quit | — |
| `focus` | `App.focus` | `flag` |

Arenas (`g1_arena`, `g2_terrain`, `g3_showcase`) send `stage_start` with `env = nil`. Audio plays SFX
only and no music there (S-10).

### 2.4 Voices, groups and priority

The global SFX cap is **24 voices**. Music uses at most 2 streams (old/new during a fade) plus 1
static stinger voice. The total of 27 stays well below the 64 measured in the sandbox; the native
figure is recorded, not assumed.

| Group | Cap | Cues |
|---|---|---|
| `weapon` | 6 | shots, cancel |
| `impact` | 6 | wall, steel, brick, armour, shield hits; brick/steel break |
| `explosion` | 4 | enemy, player, grenade explosions |
| `critical` | 2 | HQ destroyed, player destroyed, extra life, elimination |
| `pickup` | 3 | power-up drop, pickups, upgrade, effect ends, shovel warning, stun |
| `spawn` | 3 | spawn marker, carrier, respawn |
| `movement` | 4 | ice skid (2), tread loops (2, reserved one per player, S-7) |

Priority classes:

| Priority | Cues |
|---|---|
| 100 | `hq_destroyed`, `player_destroyed`, `extra_life`, `player_eliminated` |
| 80 | `explode_*`, `grenade_blast`, `powerup_spawned`, `pickup_*`, `player_upgraded`, `player_stunned`, `player_respawn`, `carrier_spawn` |
| 60 | player shots, `hit_steel`, `steel_break`, `brick_break`, `shield_deflect`, `hit_armor`, `shovel_warning`, `hq_hit` |
| 40 | enemy shots, `hit_bound`, `hit_brick`, `bullet_cancel`, `spawn_marker`, end cues |
| 20 | `powerup_removed`, `ice_skid`, `shield_end`, `tread_loop` |

**Allocation rule** (pure, tested):

1. Requests are taken in tick order.
2. If the cue's own pool is exhausted, the request steals the **oldest voice of that cue**.
3. If the group cap is reached, it steals the **lowest-priority, then oldest** voice in the group,
   provided that voice's priority is ≤ the request's; otherwise the request is dropped.
4. The same rule applies at the global cap across groups.
5. Priority-100 cues can always steal.
6. A stolen voice stops with a 2-tick gain ramp (no click). The ramp is done by `setVolume` on the
   next two present calls.

### 2.5 Same-tick bursts and anti-spam

| Mechanism | Rule |
|---|---|
| Coalescing | requests with the same `(cue, coalesce key)` in one tick merge into one voice. The gain rises by `min(3, 1.5 · log2(n))` dB and the pan becomes the mean pan |
| Coalesce keys | `grenade_blast`: all of a tick; `brick_break` / `steel_break`: left half / right half of the field; `explode_*`: none (each enemy explodes) but capped at 3 per tick; shots: per shooter |
| Per-tick caps | at most 2 player shots, 2 enemy shots, 3 explosions and 3 impacts start per tick |
| Cooldowns (ticks, per cue) | `hit_bound` 4, `hit_brick` 3, enemy shots 3 per shooter, `spawn_marker` 10, `ice_skid` 12 per tank, `powerup_removed` 30, `hq_hit` 6 |
| Pair suppression | `bullet_hit_solid` + `terrain_destroyed` for the same bullet in one tick play only the break cue. `tank_hit` for a player death + `player_life_lost` play only `player_destroyed`. `powerup_taken` star + `player_upgraded` play only `player_upgraded`. `powerup_taken` grenade plays the pickup, and the grenade kills of the same tick play `grenade_blast` |
| Density compensation | when more than 8 SFX voices are active, a new voice is attenuated by `10 · log10(active / 8)` dB (at most −4.8 dB at 24). This keeps the summed level bounded without a runtime limiter |

### 2.6 Ducking

| Trigger | Music bus | Attack | Hold | Release |
|---|---|---|---|---|
| Priority-100 cue (HQ, player destroyed, extra life, elimination) | −9 dB | 4 ticks | the cue's duration in ticks | 30 ticks |
| Stage-start stinger, jingles | the theme is not playing (sequenced, §6.5) | — | — | — |
| Pickups (priority 80) | −4 dB | 2 ticks | 12 ticks | 20 ticks |

Ramps are linear in dB per tick, computed in `mixer.lua` and applied with `Source:setVolume` from the
present call. No `love.timer` is used.

### 2.7 Stereo panning

- All SFX are **mono** files, because OpenAL positions only mono sources. Music and stingers are
  stereo and unpanned.
- Pan from the event's battlefield position, in sim units (`units.FIELD = 3328`, `TILE = 256`):

  ```text
  xc = x + centre_offset(event)        -- 0 for bullet-centred events, TANK/2 = 128 for box corners
  p  = clamp( (xc / 3328) * 2 - 1, -1, 1 ) * width         -- width = 0.5 (S-6)
  θ  = p * π / 2
  Source:setRelative(true); Source:setPosition( sin θ, 0, -cos θ )
  love.audio.setDistanceModel("none")                        -- no distance attenuation
  ```

- `centre_offset` is a per-event table in `config/audio.lua`. `shot`, `tank_hit` and
  `bullet_hit_solid` carry the bullet centre (verified in `bullets.lua`). For the remaining events,
  G7-D pins the offset in `cues_spec` against the emitting code.
- Events without `x` (`extra_life`, `player_eliminated`, signals) play centred.
- With width 0.5 the extremes sit at ±45°. That is clearly lateral on speakers and headphones without
  hard-panning a sound into one ear. OpenAL Soft's panning law and any HRTF setting are
  device-dependent: **unverified natively until the listening review and the session (A1)**.
- `sin`/`cos` are evaluated in the backend on presentation data only, never in a cue decision.
  The pure layer outputs `p`.

### 2.8 Lifecycle

| Situation | Behaviour |
|---|---|
| Stage install, F2/F6/F7/R, benchmark restart | stop all SFX voices (2-tick ramp); music per §6.5 |
| Tally / over / complete (world frozen, `present` still called) | SFX already playing finish; new SFX come only from the events of the outcome tick; jingles via signals |
| Focus loss | **keep playing** (S-8); consistent with G6 C2, where the simulation keeps running unfocused |
| Quit | `audio.quit()`: stop every source, release every Source and SoundData; idempotent |
| No device, `love.audio` absent, `newSource` error | switch to `backend_null` once, show one status-strip notice ("AUDIO OFF: <reason>"), never crash; no retry loop |
| Device change while running | not handled in G7 (OpenAL Soft may continue or go silent); recorded as observed in the native session, a G8/G9 item |

### 2.9 Audio-disabled flag and null backend

- `--audio=off` selects `backend_null`: all mapping and policy code still runs, so the cue log is
  identical.
- `--music=off` disables the music bus only.
- `SDL_AUDIODRIVER=dummy` (all automated runs) uses the real `backend_love` against a silent device.
  This proves the glue runs, with no audible claim.

### 2.10 Development controls (settings UI is G8)

| Control | Behaviour |
|---|---|
| `--audio=on\|off` | backend selection (default on) |
| `--music=on\|off` | music bus (default on) |
| **F12** | cycles all → SFX only → off → all (G7_PLAN T-8; F4 is taken by the screen mode). Ignored in automated modes (N1) and when unfocused, like every shortcut |
| `--audio-log=<path>` | dev/test only: writes the per-tick cue log (tick, cue, variant, pan, gain, voice action) as Lua data |
| Status strip | shows the audio mode while it is not "all" |

Bus gains stay in `config/audio.lua`. There are no gain flags; volume settings are a G8 feature.

### 2.11 Test strategy

| Spec | What it proves |
|---|---|
| `tests/audio/cues_spec.lua` | every mapped event and condition → the right cue (one test per row of §3); unmapped events → nothing; pair suppression; coalescing gains; per-tick caps; cooldowns; pan values (centre → 0, edges → ±0.5, `centre_offset` per event); variant determinism |
| `tests/audio/cues_scenario_spec.lua` | **scenario tests that drive the real simulation with InputFrames** (owner testing rule): a player shot hits brick → `shot_player`, then `brick_break`; a player dies → exactly one `player_destroyed`; a Grenade with three enemies → one `grenade_blast` at +2.4 dB; Shovel → `pickup_shovel`, then `shovel_warning` at its tick, then `shovel_end`; a friendly-fire stun (rules 3) → `player_stunned`, then `stun_end` 180 ticks later; an ice slide → `ice_skid` once |
| `tests/audio/mixer_spec.lua` | with `backend_null` and a fake `love.audio`: pool sizes, group caps, global cap 24, stealing order, the 2-tick stop ramp, density compensation, ducking envelope values per tick |
| `tests/audio/music_spec.lua` | state machine: stage_start → stinger → theme; resume at bar boundaries in the same environment; restart on environment change and on fresh sessions; fade on `stage_clear`/`game_over`; jingle on `tally`/`over`; fanfare on `complete`; arena → no music; `prepare` opens without playing |
| `tests/audio/backend_spec.lua` | fake `love.audio`: preallocation, `newSource` failure → null + one notice, `love.audio == nil` → null, quit releases everything, idempotent quit |
| `cadence_spec` (extended) | the cue log is identical for frame patterns at 60, 75, 120, 144 and 240 Hz and with catch-up bursts |
| `presentation_purity_spec` (extended) | running audio every tick changes no world hash; replays and goldens are unchanged with audio on and off |
| render purity / boundaries | `src/audio` scanned (already listed); `backend_love.lua` is the only file referencing `love` |
| Cue-log digest | the sha256 of the cue log of `stage01_g6_friendly_fire` and `stage02_g6_stun_hostile` replays is pinned in the spec. A mapping change updates the literal in the same PR, with the reason stated. Golden replays are never regenerated for audio |
| `tests/tools/sfx_spec.lua` | WAV writer header bytes; bit-exact re-render of every cue; parameter validation errors |
| Smoke | the real app with `SDL_AUDIODRIVER=dummy` and `--audio=on`; once with `--audio=off`; the smoke hashes are unchanged |
| `check_assets` | pure-LuaJIT header checks: WAV (RIFF, PCM 16-bit, mono, 44,100 Hz), OGG (`OggS` capture, Vorbis id header: channels 2, rate 44,100); sizes equal the manifest |

**Native listening is required for:** anything audible (character, balance, fatigue), loop seams on
real playback, panning direction and width, latency feel, and behaviour on the owner's actual output
device. None of these can be claimed from the sandbox.

---

## 3. SFX inventory

**Format (all cues):** 16-bit PCM WAV, **mono**, 44,100 Hz, static sources (G7_PLAN T-6). Mono is
required for positioning. 44.1 kHz matches the music and every common output rate; synthesised
content gains nothing at 48 kHz. Static sources give zero decode latency. The files are small (§3.3).

**Loudness targets:**

- Sample peak ≤ −1.0 dBFS for every file.
- Per cue, a maximum momentary loudness (LUFS-M, 400 ms window) from the class target, with a
  tolerance of ±1.5 LU:

| Class | LUFS-M target |
|---|---|
| critical stingers | −14 |
| explosions | −16 |
| shots | −20 |
| impacts | −22 |
| minor | −24 |

### 3.1 Cue table

Abbreviations: **sq** square/pulse, **tri** triangle, **sin** sine (table), **nz** noise (xorshift),
**FM** two-operator phase modulation, **LP/HP/BP** state-variable filter, **env** amplitude envelope,
**→** pitch sweep. Durations include the tail. "Var" is the number of pre-rendered variants (S-5).

| id | Trigger (event, condition) | Character | Recipe | Dur s | Pri | Group | Var | Target |
|---|---|---|---|---|---|---|---|---|
| `shot_player` | `shot`, tank id ∈ {1, 2}, shooter level < fast-bullet level | short, punchy "thoomp" | sq 50 % 300 → 120 Hz exp in 60 ms + nz HP 1.8 kHz burst 20 ms; env A 1 ms D 110 ms; LP 4 kHz | 0.14 | 60 | weapon | 3 | −20 |
| `shot_player_fast` | `shot`, player, level ≥ fast-bullet level | brighter, snappier | as above + sq 25 % 900 → 400 Hz layer −8 dB; LP 6 kHz | 0.14 | 60 | weapon | 3 | −20 |
| `shot_enemy` | `shot`, tank id ≥ 3, archetype ≠ power | duller, lower | tri 220 → 90 Hz exp 70 ms + nz BP 900 Hz 25 ms; LP 2.5 kHz | 0.14 | 40 | weapon | 3 | −21 |
| `shot_enemy_power` | `shot`, archetype = power (fast bullets) | sharper crack | tri 260 → 100 Hz + nz HP 2.5 kHz 15 ms −4 dB | 0.14 | 40 | weapon | 2 | −20 |
| `bullet_cancel` | `bullet_cancel` | glassy "tink" | FM sin 1.8 kHz : 2.7 kHz index 1.5, env D 90 ms | 0.10 | 40 | weapon | 2 | −24 |
| `hit_bound` | `bullet_hit_solid`, kind = bound or terrain = block | dull thud | nz LP 700 Hz, env D 60 ms + sin 90 Hz 40 ms | 0.08 | 40 | impact | 3 | −24 |
| `hit_steel` | `bullet_hit_solid`, terrain = steel, no `terrain_destroyed` for the bullet this tick | metallic ping | FM sin 1.2 kHz : 3.37 kHz (inharmonic) index 2 → 0.3; env D 160 ms; + nz HP 4 kHz 10 ms | 0.18 | 60 | impact | 3 | −22 |
| `hit_brick` | `bullet_hit_solid`, terrain = brick, no destruction this tick | dry knock | nz BP 1.1 kHz Q 2, env D 80 ms + tri 160 Hz 30 ms | 0.12 | 40 | impact | 3 | −23 |
| `brick_break` | `terrain_destroyed`, terrain = brick (coalesced per half) | crumbling | 3 nz grains BP 500 Hz–1.6 kHz at 0/40/90 ms, each D 70 ms; + sin 110 → 70 Hz 80 ms | 0.22 | 60 | impact | 3 | −21 |
| `steel_break` | `terrain_destroyed`, terrain = steel | heavy clank + debris | FM sin 420 Hz : 1.13 kHz index 3 → 0, D 250 ms + nz LP 2 kHz grains | 0.35 | 60 | impact | 2 | −19 |
| `hit_armor` | `tank_hit`, enemy, `hp_left` > 0 | armour clang, lower than steel | FM sin 650 Hz : 1.9 kHz index 2.5, D 120 ms + nz BP 2 kHz 15 ms | 0.14 | 60 | impact | 2 | −21 |
| `shield_deflect` | `tank_hit`, `shielded` = true | shimmering "bwong" | sin 880 Hz with vibrato 18 Hz ±40 cents + sin 1.32 kHz, D 200 ms, HP 300 Hz | 0.22 | 60 | impact | 2 | −22 |
| `explode_small` | `tank_destroyed`, bullet kill, archetype basic or fast | crisp explosion | nz LP 3 kHz → 400 Hz over 400 ms, env A 2 ms D 480 ms + sin 80 → 40 Hz 200 ms; soft-clip 0.7 | 0.50 | 80 | explosion | 3 | −16 |
| `explode_heavy` | `tank_destroyed`, bullet kill, archetype power or armor | deeper, longer | as small, LP 2 kHz → 250 Hz over 600 ms, sub sin 60 → 30 Hz 350 ms, crackle grains | 0.70 | 80 | explosion | 2 | −15.5 |
| `grenade_blast` | `tank_destroyed`, cause = grenade (all of the tick coalesced) | big wide boom | 3 layered explosions offset 0/60/130 ms, sub sin 50 Hz 500 ms, nz tail LP 600 Hz | 1.00 | 80 | explosion | 1 | −15 |
| `player_destroyed` | `tank_hit`, no archetype, not friendly, not shielded (player death; suppresses `player_life_lost`) | explosion + falling tone (loss) | `explode_heavy` recipe + sq 25 % 660 → 110 Hz exp over 700 ms −6 dB | 1.00 | 100 | critical | 1 | −14 |
| `hq_hit` | `bullet_hit_hq`, destroyed = false | warning clank | FM sin 500 Hz : 1.25 kHz, D 180 ms | 0.20 | 60 | impact | 1 | −21 |
| `hq_destroyed` | `hq_destroyed` | long collapse, the "you lost" moment | low boom (sin 45 Hz 900 ms) + 6 debris grains over 1.2 s + falling sq 2-note minor third, 2 × 250 ms | 1.80 | 100 | critical | 1 | −14 |
| `spawn_marker` | `enemy_spawn_marker` | rising materialise shimmer | sin 400 → 1.2 kHz over 500 ms, tremolo 12 Hz, + nz HP 6 kHz −18 dB; A 100 ms | 0.60 | 40 | spawn | 2 | −26 |
| `carrier_spawn` | `tank_spawn` where the spawned tank has `carrier` (world read) | short alert blip pair | sq 25 % 1.05 kHz 60 ms, gap 40 ms, 1.4 kHz 80 ms | 0.30 | 80 | spawn | 1 | −22 |
| `player_respawn` | `tank_respawn` | positive rising arpeggio | tri arpeggio on scale degrees 1–3–5–8 of D, 4 × 110 ms, + sin shimmer | 0.55 | 80 | spawn | 1 | −21 |
| `powerup_spawned` | `powerup_spawned` | bright two-tone chime | sin+sq 12.5 % 1.32 kHz 150 ms then 1.76 kHz 300 ms, light echo 90 ms −10 dB | 0.60 | 80 | pickup | 1 | −20 |
| `powerup_removed` | `powerup_removed` (any reason) | soft "poof" | nz BP 2 kHz → 600 Hz 200 ms, −6 dB | 0.25 | 20 | pickup | 1 | −28 |
| `pickup_generic` | `powerup_taken`, kind ∈ {grenade, tank} | collect "bling" | sq 12.5 % 990 Hz 70 ms → 1.48 kHz 200 ms | 0.40 | 80 | pickup | 1 | −19 |
| `pickup_star` | `powerup_taken`, kind = star, no `player_upgraded` changed = true this tick | rising power-up | sq 50 % sweep 330 → 990 Hz 300 ms + octave layer −8 dB | 0.50 | 80 | pickup | 1 | −19 |
| `pickup_helmet` | `powerup_taken`, kind = helmet | shield-on hum swell | sin 220 Hz + 330 Hz, A 120 ms, vibrato 6 Hz; HP 150 Hz | 0.45 | 80 | pickup | 1 | −20 |
| `pickup_clock` | `powerup_taken`, kind = clock | "freeze" tick-tock | 4 × FM clicks 2 kHz alternating 1.6 kHz at 120 ms + descending sin 1 kHz → 500 Hz | 0.60 | 80 | pickup | 1 | −20 |
| `pickup_shovel` | `powerup_taken`, kind = shovel | construction clank | 3 × `hit_steel`-like FM hits at 0/110/220 ms rising | 0.50 | 80 | pickup | 1 | −20 |
| `player_upgraded` | `player_upgraded`, changed = true | three-step rise | sq 25 % notes 5–8–10 of D, 3 × 120 ms + final 180 ms | 0.50 | 80 | pickup | 1 | −19 |
| `extra_life` | `extra_life`, granted = true | the "1-UP" jingle (original, built on the leitmotif head, §5.2) | sq 50 % lead + tri bass, 6 notes, 1.2 s, echo | 1.20 | 100 | critical | 1 | −15 |
| `clock_end` | `effect_expired`, effect = clock | "unfreeze" | sin 500 → 1 kHz 250 ms + 2 clicks | 0.40 | 40 | pickup | 1 | −23 |
| `shield_end` | `effect_expired`, effect = shield, slot present | shield-down | sin 330 → 165 Hz 250 ms, −6 dB | 0.30 | 20 | pickup | 1 | −26 |
| `shovel_warning` | `shovel_warning` | three short beeps | sq 50 % 1.2 kHz 3 × 90 ms, gap 70 ms | 0.60 | 60 | pickup | 1 | −21 |
| `shovel_end` | `effect_expired`, effect = shovel | steel reverts to brick | FM 420 Hz downward + `hit_brick` grain | 0.35 | 40 | pickup | 1 | −22 |
| `player_stunned` | `player_stunned` (rules 3); `refreshed` = true picks variant 2 (shorter re-zap) | electric zap | sq 12.5 % 110 Hz with fast random-step pitch (xorshift, 40 steps/s) + nz HP 3 kHz, bitcrush 6 bit | 0.50 | 80 | pickup | 2 | −20 |
| `stun_end` | `effect_expired`, effect = stun | "reboot" blip | sq 25 % 440 → 880 Hz 80 ms + 1.32 kHz 120 ms | 0.25 | 40 | pickup | 1 | −23 |
| `player_eliminated` | `player_eliminated` | low final tone | tri 147 Hz → 98 Hz over 900 ms, vibrato slowing, LP 1.5 kHz | 1.00 | 100 | critical | 1 | −17 |
| `ice_skid` | derived: a player's `slide_dir` nil → non-nil (read-only, as `render/anim.lua`) | scrape | nz BP 3 kHz Q 4 with a falling centre to 1.5 kHz 250 ms | 0.30 | 20 | movement | 2 | −26 |
| `tread_loop` | derived: a player tank moved this tick (S-7) | soft engine/tread rumble, seamless loop | sq 50 % 56 Hz LP 300 Hz + nz LP 400 Hz amplitude-modulated at 16 Hz (4 tread links); loop length = 22,050 samples (0.5 s), whole periods only | 0.50 loop | 20 | movement | 1 | −30 |

**Deliberately unmapped** (silence is the design): `score`, `respawn_blocked`, `spawn_blocked`,
`powerup_failed`, `terrain_changed`, `player_life_lost` (covered by `player_destroyed`), and enemy
`tank_spawn` without a carrier (the marker covers it). `stage_clear` and `game_over` sim events only
drive the music (§6.5). `tank_hit` with `friendly = true` plays nothing itself; under rules 3 the
`player_stunned` event of the same tick carries the sound, and under rules 1/2 friendly hits have no
effect, so silence is correct.

### 3.2 Tread loop details (S-7)

- Two loop voices are reserved, one per player slot, created at stage start and stopped at install
  and quit.
- The gain target is the bus gain when the tank's `x, y` changed since the previous tick (audio keeps
  the previous position as its own state), and silent otherwise. Attack 6 ticks, release 10 ticks.
- A slide (ice) counts as moving.
- Each voice is panned with its tank (updated per tick).

### 3.3 Totals

| Measure | Value |
|---|---|
| Cues | 39 |
| Files (with variants) | 64 |
| Total duration | 23.9 s |
| Disk and decoded RAM (16-bit mono, 44 B headers) | **2,062 KiB (2.01 MiB)** |

All cues are resident for the whole session: about 2 MiB, with no per-stage loading.

### 3.4 Synthesiser and reproducibility

**Tool:** `tools/sfx/` (pure LuaJIT, run with `luajit tools/sfx/main.lua [--check] [cue…]`), excluded
from the `.love`.

| Module | Content |
|---|---|
| `tools/audio_lib/fixed.lua` | Q15/Q16 helpers; **all per-sample arithmetic uses integer values held in doubles below 2^53**, with scaling only by powers of two (exact) |
| `tools/audio_lib/tables.lua` | data: a 4,096-entry Q15 sine table and a 1,024-entry soft-clip table, committed as data and checked by a spec against `math.sin`/`tanh` to ±1 LSB. libm is never called while rendering |
| `tools/audio_lib/osc.lua` | phase accumulators (32-bit wrap), square/pulse, triangle, sine (table), band-limited saw via a 2-step polyBLEP in fixed point, noise (`src/core/rng` xorshift, seeded per layer) |
| `tools/audio_lib/filter.lua` | one-pole LP/HP and Chamberlin state-variable filter; coefficients from the sine table at set-up |
| `tools/audio_lib/env.lua` | piecewise-linear ADSR in Q15 per sample; exponential sweeps by a precomputed per-sample Q16 ratio |
| `tools/audio_lib/fx.lua` | bitcrush, sample-and-hold rate reduction, echo (integer ring buffer, Q15 feedback), soft clip (table) |
| `tools/audio_lib/wav.lua` | RIFF writer: PCM, 16-bit, fixed 44-byte header, no extra chunks |
| `tools/audio_lib/loudness.lua` | BS.1770-style K-weighting, 400 ms blocks (75 % overlap), LUFS-M maximum, integrated LUFS (gated), sample peak and a 4× oversampled true-peak estimate. This is a **measurement only**: its float results never feed rendered bytes |

**Why integers:** LuaJIT on arm64 may fuse multiply-add, and libm differs across platforms. Exact
integer products and power-of-two scaling give the same bytes on Linux arm64 (sandbox), macOS arm64
(owner) and x86-64.

**Parameter file** `art/audio/sfx/<id>.lua` (data only, read with `serialize.decode`):

```lua
return {
  id = "shot_player",
  generator = 1,              -- tools/sfx generator version; a bump re-renders and is called out
  seed = 1101,
  length_ms = 140,
  variants = { { cents = 0 }, { cents = -60, seed = 1 }, { cents = 70, seed = 2 } },
  layers = {
    {
      osc = "pulse", duty = 0.5,
      freq = { from = 300, to = 120, ms = 60, curve = "exp" },
      env = { a = 1, d = 110, s = 0, r = 0 },
      gain_q16 = 32768, lp_hz = 4000,
    },
    {
      osc = "noise",
      env = { a = 0, d = 20, s = 0, r = 0 },
      gain_q16 = 20675, hp_hz = 1800,
    },
  },
  post = { soft_clip = true, fade_out_ms = 5 },
  -- authoring-time normalisation, stored as an integer so render bytes never depend on a float
  -- measurement; audio-check re-measures and checks the target within tolerance
  norm_gain_q16 = 61210,
  target = { lufs_m_max = -20, peak_dbfs = -1.0 },
}
```

**Checks:**

- `make audio-check` (in `make check`) re-renders every cue in memory and compares bytes with
  `assets/audio/sfx/<id>[_<n>].wav`.
- It re-measures loudness and peak against `target`: LUFS-M within ±1.5 LU, peak ≤ −1.0 dBFS.
- It validates every parameter file. Unknown keys are errors.

**Manifest and provenance** (fields per G7_PLAN §5.4):

- `generator = "tools/sfx (generator 1)"`, `params = "art/audio/sfx/<id>.lua"`,
  `reproducibility = "bit-exact"`, `sha256`, `ai_assisted = true`, `third_party = {}`.
- `assets/PROVENANCE.md` gets an "SFX" table and AI-register rows (author agent, reviewer, approval
  date).

**PLACEHOLDER rule:** interim cues committed before the listening review carry `PLACEHOLDER` in the
file name and the manifest entry. The approval PR renames them, so their manifest flags change.

---

## 4. Gain staging

| Stage | Value |
|---|---|
| Master | 1.0 (G8 adds a setting) |
| SFX bus | 1.0 |
| Music bus | 0.56 (−5 dB) relative to the file level |
| Per-cue gain | 0 dB by default; the listening review adjusts it in `config/audio.lua` only (no re-render) |
| Coalescing boost | ≤ +3 dB |
| Density compensation | ≤ −4.8 dB |
| Ducking | −9 dB (critical), −4 dB (pickups) |

Music files are rendered at an integrated −19 LUFS. With the −5 dB bus, music sits about −24 LUFS
under SFX bursts in the −20 to −14 LUFS-M range, so effects stay on top. The offline mix scene
(§9.1) verifies the summed peak.

---

## 5. Music identity

### 5.1 Direction

**Military retro-electronic:** chip-style pulse and triangle voices, noise percussion, simple FM
bells and brass, an echo. The palette sits between an 8-bit console and an early-90s tracker. It
should be energetic, march-like and loopable without fatigue. Five environment themes share **one
original leitmotif**, varied in mode, rhythm and orchestration.

### 5.2 The leitmotif ("Eagle call")

Written for this game, in scale degrees and rhythm, with no reference melody:

```text
degrees:  1    ♭3   5    ♭7   6    5   |  (rest)  4   ♭3   1
rhythm:   ♪.   ♬    ♩    ♩    ♪    ♪→𝅗𝅥 |  𝄽       ♪   ♪    ♩.
```

- A rising minor arpeggio to the ♭7.
- Its colour note is the **Dorian major sixth** (6), falling back to 5, then a stepwise answer
  resolving to the tonic.
- The head (the first four notes) is the short form used by `extra_life` and the stingers.

| Environment | Variation of the leitmotif |
|---|---|
| Classic Brick | D Dorian; full statement in the lead, march snare, the reference form |
| Countryside | G Mixolydian (major third replaces ♭3: 1 3 5 ♭7 6 5); lilting 6/8; pulse 25 % lead with echo |
| Industrial | E Phrygian (♭2 colour in the answer); head fragmented into a repeated rhythmic ostinato over a driving bass; metallic percussion |
| Winter | B Aeolian (♭6 replaces 6); augmented, half speed; FM bells and soft pad; sparse percussion |
| Stronghold | C harmonic minor (raised 7 leading back to 1); full statement plus a countermelody; double-time drums; the most intense theme |
| Campaign complete | D major (parallel major of the reference form), fanfare tempo, brass-like FM lead |

### 5.3 Anti-resemblance process

1. Compose from the motif rules above, with no reference listening and no transcription of any
   existing music (game, film, anthem or bugle call).
2. Record the derivation in the track source's header comment: motif form, mode, chord plan.
3. An internal check (`music_spec`) verifies that each theme states the motif. It catches drift, not
   resemblance.
4. The listening review asks the owner explicitly: "Does any theme or cue remind you of an existing
   piece?" Any yes is rewritten in the fix pass. It is never argued away.
5. Recognisable public-domain bugle calls are avoided too, so the identity stays the game's own.

---

## 6. Music inventory, data, renderer and transitions

### 6.1 Inventory

| Track | Key / mode | Tempo | Meter | Instruments (channels) | Mood | Length (loop) | Form |
|---|---|---|---|---|---|---|---|
| `theme_classic` | D Dorian | 132 BPM | 4/4 | lead sq 50 %, counter sq 25 %, bass tri, kick (sin drop), snare (nz), hat (nz HP) | determined, march | 52 bars ≈ 94.5 s | A A' B A'' C (motif in A, development in B, breakdown C) |
| `theme_countryside` | G Mixolydian | ♩. = 84 | 6/8 | lead sq 25 % + echo, pluck tri, bass tri, light snare, shaker (nz) | open, warm, lilting | 64 bars ≈ 91.4 s | A B A C A' |
| `theme_industrial` | E Phrygian | 140 BPM | 4/4 | bass saw (polyBLEP, bitcrush 7-bit), lead sq 12.5 %, FM metal hits, kick/snare/hat | mechanical, tense | 56 bars ≈ 96.0 s | ostinato A, B, A', bridge, A'' |
| `theme_winter` | B Aeolian | 96 BPM | 3/4 | FM bells, pad (two detuned tri), bass tri, brushed nz, echo | cold, wide, quiet tension | 48 bars ≈ 90.0 s | A B A' coda-into-loop |
| `theme_stronghold` | C harmonic minor | 152 BPM | 4/4 | lead FM brass, counter sq 50 %, bass sq 25 % octave ostinato, full kit, timpani (sin drop) | climactic, heroic | 64 bars ≈ 101.1 s | A B A' C (motif augmentation) A'' |
| `stinger_start_<env>` × 5 | per environment | per theme | — | the theme's set | "get ready" (motif head) | 3.5 s (210 ticks), one-shot | — |
| `jingle_clear` | D major | 132 | — | lead, bass, drums | triumph | 4.0 s, one-shot | — |
| `jingle_over` | D minor | 90 | — | lead, bass | defeat, the motif inverted and falling | 5.0 s, one-shot | — |
| `fanfare_complete` | D major | 120 | 4/4 | FM brass, sq, timpani, cymbal (nz) | celebration | 24 s, one-shot | — |

- Themes are stereo at 44.1 kHz. Each channel has a fixed integer pan (lead centre, counter ±0.3,
  echo returns wide).
- Each theme is a **whole-file loop** (G7_PLAN §5.3): LÖVE 11.5 has no loop points. Intros live in
  the separate stingers.
- **Optional layers** (S-2) would add an "intensity" stem per theme. That means two synchronised
  streams with no sample-accurate sync in LÖVE 11.5, double the stream memory, and twice the
  rendering and review work. They are not recommended in G7.

### 6.2 Data format (in-repo tracker data)

`art/audio/music/<track>.lua` is **data only**, parsed by `serialize.decode` (no code execution;
limits 1 MiB and depth 32, which is ample: a theme is about 15–40 KB).

```lua
return {
  format = 1,
  id = "theme_classic",
  -- header comment in the file records the motif derivation (§5.3)
  rate = 44100, channels = 2,
  tempo = 132, rows_per_beat = 4, meter = { 4, 4 },
  loop = "whole",                       -- whole-file loop; "none" for stingers and jingles
  gain_q16 = 65536,                     -- authoring-time normalisation to -19 LUFS (integer)
  instruments = {
    lead  = { osc = "pulse", duty = 0.5, env = { a = 2, d = 80, s = 0.6, r = 60 }, lp_hz = 5000, pan = 0 },
    count = { osc = "pulse", duty = 0.25, env = { a = 2, d = 60, s = 0.4, r = 40 }, pan = -0.3 },
    bass  = { osc = "triangle", env = { a = 1, d = 0, s = 1, r = 20 }, pan = 0 },
    kick  = { osc = "sine", freq = { from = 150, to = 45, ms = 60, curve = "exp" }, env = { a = 0, d = 140, s = 0, r = 0 } },
    snare = { osc = "noise", hp_hz = 900, env = { a = 0, d = 110, s = 0, r = 0 } },
    hat   = { osc = "noise", hp_hz = 7000, env = { a = 0, d = 30, s = 0, r = 0 } },
  },
  fx = { echo = { ms = 341, feedback_q15 = 9830, mix_q15 = 6554, send = { lead = 1, count = 1 } } },
  patterns = {
    -- one token per row: NOTE+octave ("D-4", "F#4"), "..." = continue, "===" = note off,
    -- optional "/v" volume 0..15 and "!fx" (a = arpeggio, s = slide, v = vibrato, r = retrigger, c = cut)
    A1 = {
      lead = "D-4/12 ... ... F-4 A-4 ... ... ... C-5 ... ... ... B-4 ... A-4 ...",
      bass = "D-2 ... ... ... D-3 ... ... ... D-2 ... ... ... C-3 ... ... ...",
      kick = "C-4 ... ... ... ... ... ... ... C-4 ... ... ... ... ... ... ...",
    },
  },
  order = { "A1", "A2", "A1", "A3", "B1", "B2", "A4", "C1", "C2" },
}
```

**Validation** (`tools/music/tracker.lua`, `music_spec`):

- Known keys only.
- Every pattern row count is a multiple of `rows_per_beat × meter[1]`, and all channels of a pattern
  have equal length.
- Notes lie in the range C-1..B-7, and volumes in 0..15.
- Every instrument referenced exists, and every pattern in `order` exists.
- The total length is a whole number of bars.

### 6.3 Offline renderer

`tools/music/` (pure LuaJIT, shares `tools/audio_lib`):

- Row length in samples comes from an integer accumulator (Bresenham), so rounding never drifts and
  the loop length is exact. The tempo deviation is ≤ 1 sample per row.
- Rendering uses fixed-point oscillators, envelopes and filters (as SFX), integer channel pan gains,
  an integer echo ring buffer, and a stereo integer mix with soft-clip-table limiting.
- **Seamless loops by construction:** a looping theme is rendered **twice in sequence and the second
  pass is kept**. Echo tails and released notes from the end of the loop are thus already present at
  its start, so the wrap is sample-continuous. A spec checks that the last-to-first sample step is
  within the signal's normal step distribution (no click spike).
- Output: PCM (in memory), its sha256 (`music-check` compares it with the value recorded in
  `config/audio.lua` and the manifest), a 16-bit stereo WAV in `build/music/` (not committed), and a
  loudness report (integrated LUFS, LUFS-M maximum, sample peak, true-peak estimate).
- Targets: integrated **−19 LUFS ±1 LU** per theme; cues match their theme within ±1 LU, except the
  fanfare at −17; sample peak ≤ −1.0 dBFS, true-peak estimate ≤ −0.5 dBTP.

### 6.4 Encoding (S-1)

G7_PLAN T-6/T-7 specify OGG Vorbis encoded with a pinned authoring-time encoder.

**Facts:**

- No Vorbis encoder exists in the sandbox or in `bootstrap.sh`.
- LÖVE 11.5 cannot encode.
- OGG decode has not yet been probed in the sandbox.
- FLAC decode and streaming **were** verified (§1.2), and a FLAC encoder is small enough to write in
  pure Lua (verbatim and fixed-predictor Rice coding, as the probe file demonstrated).

| Option | Size for 5 themes (≈ 96 s each) | Reproducibility | Tooling |
|---|---|---|---|
| (a) OGG Vorbis q≈4 (~128 kbps), pinned encoder (reference `oggenc` build, version and command line recorded, run on the owner's Mac or installed into `.tools/` by bootstrap from a pinned, checksummed source) | **≈ 7.2 MiB** (473 s of themes; +0.4 MiB fanfare) | PCM bit-exact; OGG bytes recorded by sha256 and reproducible only with the same encoder build | one dev-only authoring tool, never shipped; installing it needs owner approval of the tool and its download |
| (b) FLAC via an in-repo pure-Lua encoder | ≈ 40–56 MiB (lossless stereo, 0.5–0.7× of the 79.6 MiB of theme PCM) | fully bit-exact on every machine | no external tool; verified decodable in LÖVE 11.5 (sandbox) |
| (c) WAV | ≈ 80 MiB (+4 MiB fanfare) | bit-exact | none |
| (d) runtime synthesis (`QueueableSource`) | ≈ 0 | per-frame DSP | rejected: CPU on the frame loop, timing coupling |

**Recommended (a)**, as in T-6/T-7. G7-E's first task is the OGG probe: encode a renderer test tone
with the pinned encoder, then in the sandbox and natively verify:

- `love.sound.newSoundData` decodes it;
- the decoded sample count equals the PCM length;
- the SNR against the PCM is ≥ 30 dB;
- a `stream` source plays and loops.

**Fallback (b)** applies if (a)'s tool is not approved or the probe fails. It costs about 33–48 MiB
more in the package, which needs the owner's acceptance.

### 6.5 Transitions and sequencing

```text
stage_start(env, fresh)
  stop SFX; if the theme of a different env is playing -> fade out 20 ticks, release it
  play stinger_start_<env> (static, 210 ticks)
  at stinger end -> theme_<env>: fresh or env changed -> from 0
                                 same env, campaign continue -> resume at the next bar after the
                                 stored position (S-4)
sim stage_clear      -> theme fade-out 60 ticks, store the position (bar-aligned)
signal tally         -> jingle_clear (static); if the fade is still running, finish it in 10 ticks
sim game_over        -> theme fade-out 30 ticks (hq_destroyed / player_destroyed SFX already ducking)
signal over          -> jingle_over
signal complete      -> fanfare_complete (stream, one-shot); then silence (the end screen is G8)
prepare(env)         -> open the next env's stream (no play); release the previous one at install
```

- **Chapter boundaries** (10→11, 20→21, 30→31, 40→41): the old theme has already faded at
  `stage_clear`. During tally the next environment's stream is prepared. At install, the new
  environment's stinger plays, then its theme from 0. A crossfade is not needed because the tally sits
  between the two; this is the "chapter crossfade" of the brief, realised as fade-out → jingle →
  stinger.
- **Resume (S-4):** within a chapter, the theme continues where the previous stage faded, at the next
  bar. Across a 10-stage chapter of roughly 2–4 minutes per stage, players therefore hear the whole
  theme rather than its first minute ten times. `Source:seek` on a stream is used; bar positions in
  samples come from the track's tempo data (`config/audio.lua`).
- F2 retry, F6/F7 and R are fresh sessions and **restart** from 0 after the stinger.
- Stingers and jingles are unpanned stereo and not ducked. The theme is never playing while they
  play, so there is no musical overlap.
- **Streaming vs static:** the five themes and `fanfare_complete` stream (decode buffers only, a few
  hundred KiB each). Stingers and jingles are static. Only the current and the next environment's
  stinger are resident.

| Audio memory | Value |
|---|---|
| SFX | 2.0 MiB |
| Stingers (2 resident × 0.59 MiB) | 1.18 MiB |
| `jingle_clear` + `jingle_over` | 1.51 MiB |
| Streams | 2 × small buffers |
| **Resident total** | **≈ 4.7–5 MiB** |

| Disk (option a) | Value |
|---|---|
| Themes and fanfare | ≈ 7.6 MiB |
| Stingers and jingles | ≈ 0.4 MiB |
| SFX | 2.0 MiB |
| **Total** | **≈ 10.0 MiB** (G7_PLAN §7.2 estimate: 9–14 MB) |

### 6.6 Variety inside a 10-stage chapter

- Resume (S-4) plays the full ≈ 95 s form across stages.
- Each theme has at least three contrasting sections (A/B/C) and one breakdown.
- Stage-start stingers change the texture at every stage.
- Event SFX dominate during play anyway.
- Two themes per environment (10 themes) were considered and rejected for G7 (S-3): double the
  composition and review cost for a marginal gain.

### 6.7 Music reproducibility and provenance

- Manifest per track:
  - `generator = "tools/music (renderer N)"`;
  - `params = "art/audio/music/<track>.lua"`;
  - `reproducibility = "pcm-exact; encoded by <encoder> <version> <settings>"`;
  - `sha256` of the OGG;
  - `pcm_sha256`, stored in `config/audio.lua`, or in the manifest if G7-A's schema allows it;
  - `ai_assisted = true`;
  - `third_party = { { name = "<encoder>", license = "<licence>", role = "authoring tool" } }`.
- `make audio-check` (in `make check`) parses every track source and renders a short excerpt of each
  (the first 4 bars) against a recorded excerpt hash. `make music-check` (G7-E and G7-F gates only)
  renders every track in full and compares the PCM sha256.
- The AI register in `assets/PROVENANCE.md` records, per track, the composing agent, the motif
  derivation reference, the reviewer and the approval date.

---

## 7. Determinism isolation (summary)

| Guarantee | How |
|---|---|
| Audio cannot alter the simulation | it reads events and the world read-only (purity scan); `src/sim` and `src/core` cannot require it |
| The cue stream is frame-rate independent | one call per sim tick; cooldowns and fades in ticks; the cadence spec |
| No hidden randomness | variants from an FNV-1a hash of event fields; no RNG state; no wall clock |
| Audio-off equals audio-on for everything but sound | `--audio=off` runs the same mapping (null backend); smoke and replay hashes are equal |
| Offline assets are reproducible | integer DSP; bit-exact SFX and PCM checks |

---

## 8. Native-only items

These are checked only in the native listening review and the G7 native session (G7_PLAN §6.7 rows
E1–E5, A1, A2), and recorded as observed:

- audibility and balance of each cue over music;
- fatigue of repeated shots;
- panning direction and width;
- loop seams on the real device;
- latency feel;
- behaviour when no device exists or the output changes;
- the actual OpenAL source limit on the owner's machine.

---

## 9. Consolidated listening review

### 9.1 Deliverables (the listening bundle)

`make listening-bundle` (G7-D for the SFX part, G7-E for the music part) writes to
`build/listening/`. It is not committed: the audio is large and the shipped files are in `assets/`
already. A committed `docs/evidence/G7/audio/README.md` lists every file with its sha256 and the
loudness report.

| Item | Content |
|---|---|
| `sfx/` | every cue and every variant as WAV; plus `sfx_tour.wav`, every cue in table order with 300 ms gaps |
| `sfx_repeat/` | `shot_player`, `shot_enemy`, `hit_bound` and `brick_break` repeated 20× at their real cooldown rate (fatigue check) |
| `music/` | every theme as shipped (OGG), and `<theme>_seam.wav`: the last 6 s + the first 6 s, played across the loop point twice |
| `cues/` | the five stingers, both jingles and the fanfare |
| `sequences/` | rendered sequences: stinger → theme 20 s; stage clear (fade + jingle); game over; the chapter boundary 10→11 (fade → jingle → Countryside stinger → theme) |
| `mix_scene.wav` | **an offline mix**: a deterministic 30 s of intense stage play (the busiest window of a `_g7_` golden or of `stage02_g6_stun_hostile`, chosen by a scan of cue density), driven through `cues.lua` and the **same** `mixer.lua` policy with a PCM backend, including theme, ducking, panning, coalescing and density compensation |
| `event_to_cue.md` | generated table of every event condition → cue, with priority, group and gain |
| `loudness.md` | per file: LUFS-M maximum, integrated LUFS (music), sample peak, true-peak estimate; the mix-scene peak |

**Automated pass conditions before the bundle goes out** (OFFLINE RENDER):

- every target in §3 and §6.3 is met;
- the mix-scene sample peak is ≤ −1.0 dBFS with no clipped sample;
- every seam excerpt is free of a click spike.

### 9.2 Checklist for the owner (one sitting, about 30–40 minutes, own equipment recorded as observed)

1. Each SFX is identifiable without seeing the screen: shot (player vs enemy), hit steel vs brick,
   explosion size, pickup kind, warning.
2. Nothing is harsh, piercing or fatiguing when repeated (`sfx_repeat/`).
3. Critical cues (HQ destroyed, player destroyed, extra life) stand out from everything else.
4. Each theme fits its environment and still sounds like the same game (leitmotif heard).
5. The loop seams are inaudible (`*_seam.wav`).
6. Stingers, jingles and the fanfare feel right in their sequences.
7. In the mix scene, gameplay cues stay audible over music and nothing clips or pumps.
8. Panning is plausible: left events left, right events right, not extreme.
9. Nothing resembles an existing piece of music or another game's sounds.

### 9.3 Pass criteria and the fix pass

- The owner returns **pass**, or **one list of changes** (per item: cue id or track, the problem, and
  the desired direction).
- **One fix pass**:
  - gain changes go to `config/audio.lua` only;
  - recipe or composition changes re-render and update hashes and the manifest;
  - the bundle is regenerated and the changed items re-sent.
- A second full review is not planned. Any remaining items go to the native session (E1–E5, A1) for
  confirmation.
- Sandbox vs native split: the bundle is OFFLINE RENDER evidence; the owner's listening is NATIVE
  evidence on the recorded device; the dummy-driver runs are SANDBOX evidence with no audible claim.

---

## 10. Sound decisions (S-n)

Approving the plan approves the recommended defaults.

| ID | Decision | Options | Recommended | Consequence |
|---|---|---|---|---|
| **S-1** | Music encoding and encoder policy | (a) OGG Vorbis ~128 kbps via a pinned authoring-time encoder (dev tool, never shipped), PCM bit-exact, OGG recorded by sha256; (b) FLAC via an in-repo pure-Lua encoder (verified decodable); (c) WAV; (d) runtime synthesis | **(a)**, with (b) as the fallback | (a) needs owner approval of the encoder tool and its install path (owner's Mac or a pinned `.tools/` build); OGG decode is probed first. (b) adds ≈ 33–48 MiB to the package. (c) adds ≈ 76 MiB. (d) is rejected |
| **S-2** | Layered vs flat music | (a) flat: one stream per theme; (b) an intensity layer per theme | **(a)** | (b) doubles stream memory and rendering, and LÖVE 11.5 cannot sync two streams sample-accurately |
| **S-3** | Theme length and cue set | (a) one theme per environment, 90–105 s whole-file loop; 5 start stingers (3.5 s), shared clear and over jingles, one 24 s fanfare; (b) two themes per environment; (c) 60 s themes | **(a)** | (b) doubles composition and review; (c) repeats audibly within a stage |
| **S-4** | Music continuity between stages of one environment | (a) resume at the next bar; restart on environment change and on fresh sessions; (b) always restart | **(a)** | (b) is simpler, but players hear the first minute of the theme up to ten times per chapter |
| **S-5** | SFX variation | (a) 1–3 pre-rendered variants per cue, chosen deterministically; no runtime pitch; (b) runtime `setPitch` ±3 % | **(a)** | (b) is cheaper on disk (≈ 1 MiB less) but changes duration and timbre at run time and cannot be reviewed as files |
| **S-6** | Stereo panning | (a) mono SFX panned by battlefield x, width 0.5 (±45°); music unpanned; (b) no panning; (c) width 1.0 | **(a)** | (c) hard-pans edge events into one ear; (b) loses co-op orientation. Natively unverified until review and A1 |
| **S-7** | Player tread loop | (a) a quiet loop per player while moving; (b) none | **(a)** | (a) costs 2 reserved voices and about 40 lines; (b) leaves movement silent |
| **S-8** | Focus loss | (a) keep playing (the simulation keeps running, G6 C2); (b) duck −12 dB while unfocused; (c) mute | **(a)** | (b) and (c) would be a new behaviour better placed with G8's pause and settings |
| **S-9** | Loudness targets | (a) music −19 LUFS integrated with a −5 dB bus; SFX per-class LUFS-M targets; sample peak −1 dBFS; (b) music −16 LUFS; (c) −23 LUFS | **(a)** | (b) masks SFX; (c) sounds quiet against other games without a settings UI |
| **S-10** | Audio in arenas | (a) SFX only, no music; (b) the Classic theme | **(a)** | arenas are test and benchmark tools; music there adds nothing |
| **S-11** | Listening bundle location | (a) generated into `build/listening/`, with a committed README of hashes and loudness; (b) commit the bundle | **(a)** | (b) adds tens of MiB of review-only binaries to git history |

---

## 11. Risks

| Risk | Effect | Mitigation |
|---|---|---|
| No OGG encoder approved or the OGG probe fails | music format blocked | S-1 fallback (b), already verified for decode and streaming |
| Stream loop seam audible natively | a click every ~95 s | double-pass rendering, seam spec, seam excerpts, native check |
| Voice cap lower natively than in the sandbox | dropped sounds | 27 voices maximum by design; the native limit is recorded; caps are data |
| Summed SFX clip on dense frames | distortion | per-tick caps, coalescing, density compensation, mix-scene peak gate |
| Repetition fatigue | players mute the game | variants, cooldowns, the `sfx_repeat` review item |
| Music resembles existing work | IP risk | §5.3 process, owner question, rewrite policy |
| Determinism leak (wall clock, RNG) | replay divergence | purity scan, cadence spec, purity spec with audio on |
| Device loss or absence | crash or noise | null backend, pcall guards, one notice |
| Audio specs inflate gate time | slower `make check` | pure specs are fast; full `music-check` stays outside `make check` (T-10) |
| Panning law differs by device or HRTF | odd placement | width 0.5; native observation; a G8 setting can add a mono option |

## 12. Complexity estimate

| Package | Size | Content |
|---|---|---|
| **G7-D audio runtime + SFX** | L (2,000–2,800 lines) | `src/audio/*` ≈ 700; `tools/sfx` + `tools/audio_lib` ≈ 700; 39 parameter files ≈ 500; tests ≈ 800; app wiring, `config/audio.lua`, manifest, provenance, listening bundle (SFX part) |
| **G7-E music** | L (2,000–4,000 lines) | `tools/music` renderer and tracker parser ≈ 900; five themes, five stingers, two jingles and the fanfare as tracker data ≈ 1,500–3,000; OGG probe and encoding; `music-check`; listening bundle (music part, sequences, mix scene) |
| Listening review and fix pass | S | one bundle, one verdict, one fix pass |
