# G7-E original music review

The soundtrack contains 13 original tracks. The owner approved the soundtrack and all SFX in the consolidated listening review. [Closure and frozen inventory](closure.md) All shipped files use stereo 44.1 kHz OGG Vorbis. The themes and campaign fanfare stream, and the five stingers and two jingles use stereo static Sources. [G7-D technical closure](../audio/closure.md)

## Compositions

| Theme | Mode, tempo and meter | Form and development | Length |
|---|---|---|---:|
| Classic Brick | D Dorian, 132 BPM, 4/4 | A A′ B A″ C. Centered 50% square carries the Eagle call above triangle bass and march snare. A pitched square answer grows out of the III–VII development. The reprise climbs before a half-time breakdown. | 52 bars, 94.545 s |
| Countryside | G Mixolydian, dotted quarter = 84, 6/8 | A B A C A′. A major-third pulse call and triangle pluck trade across two groups of three. The relative-minor bridge and thin IV–I breakdown leave room for the delayed lead. | 64 bars, 91.429 s |
| Industrial | E Phrygian, 140 BPM, 4/4 | Ostinato A, B, A′, bridge, A″. A 12.5% pulse fragments the call over a 7-bit corrected saw, then returns with a higher answer and a lowered-second cadence. FM metal hits leave space around the bridge. | 56 bars, 96.000 s |
| Winter | B Aeolian, 96 BPM, 3/4 | A B A′ and coda. The augmented call crosses four bars on FM bells over a detuned triangle pad and brushed noise. The VI–III ascent falls into a sparse coda. | 48 bars, 90.000 s |
| Stronghold | C harmonic minor, 152 BPM, 4/4 | A B A′ C A″. Raised-seventh FM brass and a square counter lead toward a dominant, augmented call, and an upper-register return. Double-time percussion and timpani drive the arrival. | 64 bars, 101.053 s |

The five **start stingers** each state the first four notes of the call in the chapter mode and palette and end at 3.5 seconds. The **stage-clear jingle** answers with a four-second D-major cadence. The **game-over jingle** inverts the call into a five-second D-minor descent with no percussion. The **campaign-complete fanfare** builds over 12 bars in D major at 120 BPM. Brass, square counterpoint, timpani and a noise cymbal articulate its 24-second arc.

## Authoring and runtime evidence

- **Offline rendering.** Versioned, data-only tracker scores use integer note gates, channel gains, envelopes and oscillator phases. The row accumulator preserves every fractional sample through the composition. The loop renderer warms the first cycle, keeps the second and checks the wrap step against nearby samples. The parser accepts explicit note on, hold and gate-off rows. [Encoder preflight](encoder.md) · [Source PCM measurements](source-pcm.md) · [Full regeneration log](music-check.log) · [PCM and Vorbis hashes](music-sha256.md)
- **Mocked policies and deterministic app tests.** Includes stinger and result sequencing, exact next-bar resume and wrap, restart, F12 and flags, fallback, frozen overlays, critical ducking, 24-slot accounting including treads and retiring voices, and audio-on/off simulation equivalence. [Consolidated regression gate](make-check.log.gz)
- **Sandbox silent-driver playback.** LÖVE 11.5 decodes all 13 files. The decoder compares the sample data at each of the 284 bar-frame seeks against a full decode. A real streaming Source plays, seeks and loops each theme. The production campaign tests drive the real arena and actual Sources across 10→11, 20→21, 30→31 and 40→41 in both player modes. They set the outcome at the arena boundary to exercise tally, preparation, release, install and playback deterministically. They also cover continuation from the Source cursor, F2 and R, defeat, fanfare, critical ducking, F12 and both audio flags, and shutdown. A separate Source stress pass reaches the hard 24-SFX limit with both treads, a retiring voice and two music Sources. [LÖVE probe](music-probe.log)
- **Sandbox device failure.** An invalid OpenAL driver forced the real app to fall back. The stage 01 rules-2 smoke reached the existing `ba390cdb` hash. Audio-on and audio-off runs in the regular gate also compare the historical rules-3 hash, canvas and cue log. [Device probe](missing-device.log) · [Compatibility](compatibility.log)
- **Native evidence.** Native in-game playback, perceived balance, spatial placement, audible seams, latency and fatigue remain pending the native session.

## Sandbox toolchain

Linux aarch64, LÖVE 11.5, Xvfb, software GL and the OpenAL silent driver. The existing LuaSystem 0.7.1 Busted dependency was rebuilt locally against the installed glibc 2.41 after the mounted binary required glibc 2.42. Busted remained at 2.3.0. The first consolidated run found that the provenance register required full asset paths. The focused fix passed, followed by a full green recovery gate with 1,813 tests and 33 smoke runs.

## Consolidated listening archive

The owner archive is `build/g7-d-e-listening.zip` in the shared project workspace. It includes the checklist, 64 SFX variants, fatigue repeats, five complete tracks, five double-wrap excerpts, eight music cues, nine transition files, two combat mixes, and measurement and checksum reports. `make listening-bundle` recreates the archive using the shipped OGGs and LÖVE 11.5 decoding. [Archive checksum](listening-archive.sha256) · [Listening checklist](listening-checklist.md) · [Per-file checksums](listening-SHA256SUMS) · [Decoded loudness, loop seams and raw mix peaks](listening-loudness.md)

The combat scene selects the busiest 30-second window of the existing stage 02 hostile-stun replay. The offline backend receives the production cue mapping, mixer allocation, bus attenuation, critical ducking and music sequencing. The sum is checked before edit-edge fades. All mixed scene levels come from the runtime policy. The approved shipped audio files are identified by their frozen SHA-256 values. [Approved inventory](approved-audio.sha256)
