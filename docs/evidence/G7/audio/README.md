# G7-D audio runtime and SFX review

The G7-D package consumes the same drained events as visual presentation, once per app tick. Audio owns its previous tank positions, cue cooldowns, voices and transition state. The rules-3 replay tests pin the ordered cue requests, and the historical presentation-purity tests compare simulation state, RNG and events around the full presentation update.

## Runtime

- The mapper chooses variants with FNV-1a, sorts by priority, cue, pan and key, and suppresses redundant event pairs before enforcing cooldowns and per-tick caps. Battlefield coordinates place the mono sources within ±45°. The tread loops use six-tick attacks and ten-tick releases, and ice slide onset produces one skid.
- The mixer owns 24 slots. Two slots are reserved for treads. A retiring Source occupies its original slot throughout the two-tick fade. Its replacement waits for release before allocation. LÖVE static Sources bind permanently to their samples, so the adapter predecodes 64 SoundData objects and creates Sources only for occupied slots. Policy age uses app ticks, independent of the playback clock.
- For the candidate mix, frequent shot, impact and stun cues use smaller pools and explicit gain trims in `config/audio.lua`. Master and SFX bus gains remain 1.0. The listening mixes use this policy without output normalization or a limiter.
- Music infrastructure warms, releases and switches streams, starts stingers and result cues, stores same-environment resume positions on bar boundaries, and fades during frozen overlays. Tests use synthetic track descriptors. The production catalog has no music tracks in G7-D.
- The null backend supports audio-off runs and device or source failure. Focus loss keeps playback ticking. Quit releases Sources and decoded data. F12 cycles the available modes and is ignored in automated or unfocused runs. `--audio-log=PATH` records mixer actions in Lua form.

## Compatibility and packaging

The 50-stage candidate manifest and historical lock both validate. The 17 historical replay files, six smoke pins, frozen atlas and tuning files, simulation code, and accepted early-HQ-defeat assertions match the reviewed integration base. The compiled `.love` contains 236 entries and all 113 required runtime files, including the 64 SFX variants. [Identity checks](compatibility.log) · [Package check](package.log) · [Device probes](device-smoke.log)

## Offline listening bundle

Run `make listening-bundle` from the review checkout. It writes the following to `build/listening/`.

- `sfx/` holds all 64 mono WAVs and the full inventory tour.
- `weapons_and_impacts.wav` and `pickups_and_critical.wav` compare the first variant in each cue.
- `sfx_repeat/` cycles variants through 20 repetitions of each frequent sound.
- `treads_and_ice.wav` demonstrates a movement ramp, stereo traverse, skid onset, and stopped tread.
- `mix_scene.wav` uses the densest 30-second window of `stage02_g6_stun_hostile` (ticks 482–2281, 878 cue requests). Its sample peak is −1.21 dBFS.
- `mix_classic.wav` uses `stage01_g6_friendly_fire` (ticks 1–817, 84 cue requests, followed by padding). Its sample peak is −3.57 dBFS.

The bundle runs the runtime allocation policy with an offline equal-power stereo backend. All 64 mono candidates passed their individual LUFS-M targets and −1 dBFS sample ceiling. The 22,050-sample tread loop also passed the seam transient check. The owner listening review takes place after G7-E.

[Event-to-cue inventory](event_to_cue.md) · [Loudness, peaks and individual asset hashes](loudness.md) · [Bundle checksums](SHA256SUMS) · [Provenance](../../../../assets/PROVENANCE.md)

## Consolidated sandbox gate

Linux aarch64, LÖVE 11.5, Xvfb, Mesa llvmpipe and silent audio drivers. The consolidated run on `4a2551c` passed formatting, lint, validation, art, offline audio, all 33 smoke runs, the 50-stage render sweep, GL and GLES shader checks, and simulated HiDPI. Two LuaJIT assertions required per-file AI-register paths and guarded writes in the listening generator. The focused fixes passed both affected specs and reproduced the listening checksums. The full recovery on `4231983` passed **1,806 tests with zero failures, errors or pending**, along with formatting, lint, validation and `audio-check`. Both runs used the sandbox LuaJIT preload for the Debian C modules. [Combined gate and recovery output](make-check.log.gz)

## Evidence and open items

- **Mocked.** Event and real InputFrame scenario specs cover weapon and impact cues, duplicate suppression, priority and the hard cap during fades, runtime panning parameters, movement, outcomes, music transitions, focus, quit, controls and initialization/playback failures.
- **Offline render.** PCM bytes, the stereo preview, measured loudness and peaks, and the seam bound are reproducible. The preview uses an equal-power panning law.
- **Sandbox dummy-driver.** LÖVE 11.5 runs the real Source backend through its silent device. Scripted audio-on and audio-off runs compare cue logs, canvas bytes and the historical rules-3 smoke outcome.
- **Sandbox device failure.** An invalid OpenAL driver forced a real device-open failure. LÖVE reported the failure, the app emitted one fallback notice, and the rules-3 smoke reproduced `45a24c9c`. A separate silent-driver stage-41 run observed `cc1e64dd`; the campaign smoke pin remains deferred to G7-F.
- **Native.** Listening, auditory balance and fatigue, native panning and loop seams, latency, output-device behaviour, and native performance are pending. Live device switching is deferred. Human campaign balance remains open for G7-F.
