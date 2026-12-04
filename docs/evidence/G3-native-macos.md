# G3 R3 — native macOS evidence and the N1/N2 acceptance-tooling corrections

**Evidence classes are kept apart.** The native sets below were produced by the owner on the MacBook Pro (Apple M3 Pro, macOS 27.2, LÖVE 11.5, renderer `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro`) at the reviewed HEAD `b571bf082825c3040b58e5043b5a744aa89079cc`. They are preserved unchanged in `native-evidence/` (ignored by Git, never removed by `make clean`). Everything this document says about the tooling corrections themselves is SANDBOX evidence (Linux, Xvfb, Mesa llvmpipe) until the targeted native validation in `docs/acceptance/G3-macos.md` §A has been run.

## 1. Preserved native sets

Each set's full per-file manifest is committed in `docs/evidence/native-sums/<set>.SHA256SUMS`. `make evidence` verifies every set against it and fails closed if a hash is not recorded here.

| Set | What it is | Files | Manifest | Archive (owner-made) |
|---|---|---|---|---|
| `g3-r3-native-b571bf082825-20261203-224039` | Full R3 acceptance run at 120 Hz (4 displays online). Runner exit 1, 5 failed steps. Investigated on 2026-12-03 (findings N1, N2). The `gate/` copy includes stale Linux sandbox artifacts from the shared `build/`: the defect fixed by N1 item 1. | 232 | own `SHA256SUMS`, 232/232 verified 2026-12-04 | `.tar.gz` sha256 `514064f94a866b1d22e74be1d2c248b61e167dbd5e92fdfdd7a5710e87e75a14` |
| `g3-r3-native60-b571bf082825-20261204-185712` | 60 Hz retest attempt 1. It stopped at the setup check `SETUP INVALID: not on AC power` before any LÖVE run. | 4 | **post hoc**: the run stopped before sealing; manifest computed 2026-12-04 from the untouched folder | none |
| `g3-r3-native60-b571bf082825-20261204-185810` | 60 Hz retest attempt 2. The Cinematic t406 capture passed (`mismatches=0`; PNGs byte-identical to attempt 3). Both 1440p perf runs exited 0 within about 1 s, with **no output and no report**. The retest script classified them `SETUP INVALID` and stopped. The cause is not recorded (the logs hold only the command line). The folder has no `SHA256SUMS` or archive. | 12 | **post hoc**, as above | none |
| `g3-r3-native60-b571bf082825-20261204-185843` | 60 Hz retest attempt 3, **the retest result** (§2). | 20 | own `SHA256SUMS`, 20/20 verified 2026-12-04 | `.tar.gz` sha256 `af2b89bc697a1fb0eb59f77c7c9be644bdcf104e1a451f13f29c92ebbc9fb188`; its contents equal the folder (only macOS AppleDouble `._*` entries added by `tar`) |

**Provenance.**
- All three 60 Hz attempts were made by the targeted retest script `build/g3_60hz_retest.sh`, which is gitignored and was handed to the owner for investigation N3. The sandbox copy has sha256 `1f03318474011d7859d2d5d47878dcf1af050baa7f77cece43ff934642a3c0ea`. The summaries match its output format line for line. The copy the owner ran is not in the evidence, so its hash is not proven.
- Each `SUMMARY.txt` records the reviewed HEAD with a clean worktree, and LÖVE 11.5 at `/Applications/love.app`.
- `env/displays.txt` shows a single display online: the built-in Liquid Retina XDR, 3456 × 2234 Retina.
- `env/machine.txt` shows AC power and Low Power Mode 0 for attempts 2 and 3.
- The perf reports state `refresh_hz: 60 (reported by the display mode)` and a measured 60.0 Hz.

## 2. The 60 Hz retest (attempt 3, `…-185843`)

| Run | `PERF` line | Interval p50 / p95 / p99 / max (ms) | Missed-vsync proxy | Update p95 | Draw submission p95 | Lua heap growth | Sim |
|---|---|---|---|---|---|---|---|
| Cinematic t406 capture, 960x540 (1920 × 1080 at DPI 2) | `SMOKE OK … mismatches=0 … problems=none` | — | — | — | — | — | hash `328211a4` |
| 1440p, vsync, post on (3600 frames) | `PERF OK … timing=PASS` | 16.67 / 17.51 / 17.80 / 18.54 | 0 | 0.236 ms | 3.729 ms | 27.8 KiB | 3600 ticks, 0 dropped |
| 1440p, vsync, post off | `PERF OK … timing=PASS` | 16.67 / 17.48 / 17.82 / 33.50 | 1 (0.028 %) | 0.408 ms | 3.526 ms | 26.9 KiB | 3601 ticks, 0 dropped |
| 1080p, vsync, post on | `PERF OK … timing=PASS` | 16.66 / 17.51 / 17.78 / 18.26 | 0 | 0.237 ms | 3.762 ms | 27.1 KiB | 3600 ticks, 0 dropped |
| **Soak 600 s**, 1440p, vsync, post on | `PERF FAIL … structural=OK problems=0 timing=FAIL` | 16.66 / 18.36 / 18.73 / **68.16** | 18 (0.050 %) | 0.296 ms | 3.635 ms | 75.2 KiB | 36,000 ticks in 600.00 s, 0 dropped |

The soak fails on one budget only: `soak: frame interval 68.2 ms > 50 ms`. Every other budget passes, and so does structure: draw calls max 76, canvas switches max 11, texture memory 9.38 MiB unchanged.

N1 is confirmed closed natively: the Cinematic t406 capture that failed at 120 Hz (`mismatches:180320`, the F3 overlay) passes with zero mismatches when the keyboard is untouched.

## 3. The remaining soak condition: investigation

**Did the controlled GC at the start of the sample contaminate the first measured interval? Yes, by construction.** In `b571bf0`, `perf.record` ran in this order:
1. It stored the first sampled frame's present time as the interval baseline.
2. It ran the controlled GC (two full `collectgarbage("collect")` cycles) for the heap baseline.
3. It returned.

The next interval was measured from that stored present time, so it contained the whole controlled GC.

How large was it? We cannot say for the native soak; the bounds and estimates are:
- `b571bf0` recorded neither the GC's duration nor per-frame data, so the native soak does not show how long the GC took or which frame was 68.16 ms. Nothing in the preserved sets can attribute it.
- The three 60 s runs started from the same state: the same 120-frame warm-up, script, arena and preset, and for 1440p post-on the same window. Their maxima were 18.54, 33.50 and 18.26 ms. Each maximum bounds that run's contaminated first interval. There, the GC stayed within one or two refresh periods.
- In the sandbox (llvmpipe, x86-64 host CPU, the same Lua heap) the controlled GC measures 2.1 ms at the start and 2.4 ms at the end (`controlled_gc_ms`, §4).
- So the start GC is an unlikely explanation for a 68 ms interval. That is not proven. The diagnostics below will settle it.

**Correction (instrumentation only, thresholds unchanged).**
- **The controlled GC is the measurement's own work, so it is timed on its own:** `controlled_gc_ms: start=… end=…`.
- **The GC now sits between the warm-up and the sample.** It runs after the last warm-up frame's present.
- **The frame after the GC is not sampled either.** Its interval contains the GC, and its update runs the catch-up ticks the GC delayed. If the GC is longer than five ticks, the loop also drops time in that frame (independent review finding).
- **The sample starts at that frame's present.** Intervals, elapsed time, ticks, dropped time, texture memory and the refresh rate are all counted from there.
- **The end GC runs after the last sampled frame, as before.**
- **Nothing genuine is excluded.** A Lua GC step triggered by the game runs inside the allocation that triggers it, so it stays in `events`, `update` or `draw`. An OS, driver or compositor stall stays in `present` or `unaccounted`. Tests cover a 45 ms pause in update, a 52 ms stall in present, and a 60 ms gap outside every span.
- **The warm-up now runs the same accumulation code as the sample, and its results are thrown away.** The accumulators are reset at warm-up frame 60 and at frame 120. This way most of the recording is compiled before the heap baseline is taken, the same as the game's own warm code, but not all of it. LuaJIT compiles side traces from data-driven exits as they become hot. On game-like runs that never flush, the reviewer measured 6–26 KiB of growth after the baseline from an empty trace cache, and 17–27 KiB without the flush. The comparable figure at `b571bf0` was 5–14 KiB.

**New bounded diagnostics (`src/app/perf.lua`).**
- Every sampled frame is split into these parts:
  - `instrumentation`: the previous frame's recording and `love.graphics.getStats`;
  - `events`: the event pump and the handlers;
  - `update`: the fixed-step simulation and presentation update;
  - `draw`: command submission;
  - `present`: wall time inside `love.graphics.present`, which blocks on vsync;
  - `unaccounted`: the rest of the interval.

  The parts add up to the interval exactly (tested).
- The 32 longest intervals are kept in 32 slots allocated before the warm-up (`long_interval_01` … `_32`). Each slot has:
  - the frame, simulation tick and elapsed time;
  - the breakdown above;
  - the Lua heap, read only when the slot is taken.

  Nothing is read from the GC on every frame. A `collectgarbage` call in each frame breaks LuaJIT traces, and the extra trace memory then shows up in the heap measurement. A finalizer-based GC-cycle counter was tried and rejected for the same reason: finalizers run inside traces.
- Ranking is at the interval histogram's resolution of 0.01 ms; the values reported are exact. On equal ranks the earlier frame is kept.
- `long_intervals` gives two counts: how many of all frames exceed the missed limit, and how many of those are among the kept ones. For the kept ones, it also counts which part dominates.
- Aggregates: `present_ms` (histogram), and `events_ms`, `instrumentation_ms` and `unaccounted_ms` (mean and max).
- `missed_vsync_proxy` replaces `missed_vsync`. It is explicitly a CPU-side present-to-present long-interval count, not confirmed display misses. LÖVE 11.5 has no presentation feedback.
- `display` records the active display, the display count, its name and its desktop size.

Interpreting the targeted soak:
- If the 68 ms class of interval recurs with `present` or `unaccounted` dominant, the stall is outside the game's CPU work.
- If `update`, `draw` or `events` dominates, it is game work or a runtime GC step: the game's GC runs inside those spans. It counts against the budget either way.
- The budget (`SOAK_MAX_INTERVAL_MS = 50`) is unchanged. Any decision about a genuine stall belongs to the owner.

**Sandbox observation (not native evidence, not acted on).** The stress script allocates about 350 KiB of Lua garbage per frame in the sandbox; the heap rises by about 350 KiB between records. A full LuaJIT GC cycle completes about every 10–12 frames, and its work lands in `draw` (the sandbox's longest frame: `draw=17.8 ms`, the heap down by 4.2 MiB from the frame before, measured with the intermediate per-frame heap read since removed). No optimisation was made: the brief excludes speculative performance work.

## 4. N1/N2 tooling corrections (sandbox evidence)

| # | Correction | Where | Proof |
|---|---|---|---|
| 1 | Acceptance artifacts isolated per execution: the gate runs `make check BUILD=<execution>/gate/build`; nothing is copied from the shared `build/`; the seal fails if any file in the folder is not newer than `env/run-start.stamp` (`STALE-FILES.txt`) | `tools/g3_native_acceptance.sh` | runner self-test (below) |
| 2 | Smoke results counted only from this execution: the gate's smoke logs must equal `tools/smoke.sh`'s `runs=N`, each with exactly one `SMOKE OK`; a LÖVE run that exits 0 without its `SMOKE OK` / `PERF` line or report is a failed step (as in the aborted attempt `…-185810`) | runner, `tools/smoke.sh` | runner self-test |
| 3 | Shortcuts ignored in automated modes (smoke, render-check, shader-check, perf, soak): counted as `keys_ignored`, logged, never handled (F3/F4/F11/Alt+Enter, the arena's F-keys, 1–5) | `src/app/app.lua`, `src/app/args.lua` | injected-key smoke run; mutation `automated-mode-takes-shortcuts` |
| 4 | Explicit overlay diagnostics + injected F3 regression: `overlay=off|on` in every SMOKE line (on = `problems=debug_overlay_drawn`), `overlay:` in every perf report (drawn in a sampled frame = structural failure); `tools/smoke.sh` injects F3 F4 F11 F6 F2 F5 1 through the real LÖVE event queue halfway through the run (tick 60 of 120) and requires `keys_ignored=7 overlay=off` with every other expectation intact | app, perf, smoke | mutations `smoke-overlay-not-reported`, `perf-overlay-not-a-problem` |
| 5 | `missed_vsync` → `missed_vsync_proxy`, labelled a CPU-side long-interval proxy | `src/app/perf.lua` | `tests/app/perf_diagnostics_spec.lua`; mutation `perf-missed-proxy-unlabelled` |
| 6 | Active display and display count: `display=I/C` in SMOKE lines, `display: I of C (name) desktop=WxH` in perf reports; the runner records displays online, AC power and Low Power Mode; `G3_ACCEPT_EXPECT_HZ` makes a wrong refresh rate a failed step (SETUP INVALID) | app, perf, runner | tests; runner self-test |
| 7 | The 32 longest frame intervals in bounded, preallocated storage, with breakdown | `src/app/perf.lua` | tests: the exact top 32 against brute force over 3000 frames; the same 32 tables throughout; exact binary ties keep the earliest frames; mutations `perf-long-ties-keep-later` and `perf-long-evicts-earlier-tie` |
| — | Controlled GC and the frame after it outside the sample; warm-up discarded; breakdown | `src/app/perf.lua` | mutations `perf-gc-frame-sampled`, `perf-warmup-not-discarded`, `perf-present-not-in-breakdown`, `perf-recording-not-charged` |

**Retained-memory tests (changed after the independent review; called out).** These tests in `tests/app/perf_spec.lua` read `collectgarbage("count")`, and LuaJIT includes compiled trace memory in that count. Trace memory grows with compilation: one-off, data-driven, and not retained data.

My first change compiled the traces first with a warm-up soak. The independent review rightly called that a weakening, and it was removed. The test now makes three measurements, all with unchanged or tighter bounds:
- **Interpreter:** `jit.flush()` first, then the unchanged < 1 KiB bound. Measured: −0.4 to 0.0 KiB.
- **JIT on, data only (new):** the recording runs compiled, and the injected `env.gc` frees all traces before each controlled collection. Both heap baselines then exclude trace memory, so the growth is retained Lua data only, against a < 1 KiB bound. Measured: −0.2 to 0.2 KiB.
- **JIT on, exactly as the game measures (the original assertion, unchanged):** no flush, < 32 KiB. Trace memory compiled after the baseline counts here. Measured over 10 runs: 5.8–20.1 KiB at HEAD. The reviewer measured 16.7–26.9 KiB at HEAD and 4.6–14.3 KiB at `b571bf0`.

The budget-exactness test (200/300 KiB) is unchanged, except that it runs `jit.flush()` first before running interpreted.

The native `lua_heap_growth_kib` (C7, ≤ 256 KiB) is unchanged: it still includes any trace memory compiled after the baseline. The extended recording adds roughly 5–15 KiB of that trace memory compared with `b571bf0`, which is well inside the budget (above).

A committed copy of a sealed set's own `SHA256SUMS` in `native-sums/` counts as recording its hashes: the runner wrote that manifest, and Git pins the copy. An unsealed set's manifest is ours, so its hashes must also appear in this report (appendix).

**Results at the new HEAD:** §5.

## 5. Results at `acdf609` (sandbox: Linux arm64, Xvfb, Mesa llvmpipe)

| Check | Result |
|---|---|
| `make check` | exit 0. 717 tests / 0 failures. Smoke `runs=16`, including the injected-key run: `keys_ignored=7 overlay=off`, G1 expectation `hash=581f15d4` unchanged. render-check OK, shader-check GL + GLES 28/28 with 4 fallbacks OK, hidpi-sim OK (SIMULATED). Run at `7d686ea`; `acdf609` re-verified by `make evidence`, below. |
| Mutations (`tools/g3_mutations.sh`) | **74/74 detected** at `acdf609`: 64 earlier, plus 10 N1/N2 (`automated-mode-takes-shortcuts`, `smoke-overlay-not-reported`, `perf-gc-frame-sampled`, `perf-warmup-not-discarded`, `perf-overlay-not-a-problem`, `perf-long-ties-keep-later`, `perf-long-evicts-earlier-tie`, `perf-present-not-in-breakdown`, `perf-recording-not-charged`, `perf-missed-proxy-unlabelled`) |
| Runner self-test, `gate soak`, under **bash 3.2.57** built from `apple-oss-distributions/bash` | every step exit 0. A stale `build/smoke-PLANTED-STALE.log` containing `SMOKE OK` was planted in the shared `build/` beforehand. Gate counted 16 logs of this execution = `runs=16`, 16 SMOKE OK, 0 FAIL, and the planted file was not counted. `injected keys: overlay=off keys_ignored=7`. `isolation: OK`. The soak report has 32 `long_interval_NN` lines, `display: 1 of 1`, `overlay: off`, and `controlled_gc_ms: start=2.3 end=2.0`. (`build/native-acceptance-selftest/g3-r3-SANDBOX-acdf609c00a4-20261204-214444`) |
| Runner self-test, `G3_ACCEPT_EXPECT_HZ=60 … soak` (Xvfb reports no refresh) | `SETUP INVALID: reported none Hz (expected 60)`, step exit 3, runner exit 1 (fail-closed) |
| Bash 3.2 emulation caveat | The first emulated build segfaulted in the `printf` builtin: Apple's `fmtcheck` was implicitly declared, so its pointer was truncated. Those two self-test folders were discarded, and the build was fixed with a prototype and verified (`printf "%s|%5.2f|%d"`, `$( … )`, `tools/platform.sh`). It is still emulation on Linux, not macOS userland. |
| Invariants | `git diff b571bf0..HEAD` touches no file under `src/sim`, `src/core`, `src/render` (shaders included), `config`, `levels`, `assets`, `art`, `tests/fixtures` or `tools/lib/smoke_expect.sh`. The nine golden fixtures and the three smoke hashes are unchanged. No acceptance threshold changed. |
| Independent review (Opus, read-only) | First pass on `69ec054`: 2 blockers, both fixed: the JIT warm-up soak in the test (B1), and the tie mutation, which was not detected (B2). 3 should-fix (S3–S5) and 5 nits, all fixed. Re-review: no blockers; its 2 should-fix items fixed in `acdf609`. |

## 6. What is not claimed

- The tooling corrections are not natively validated until `docs/acceptance/G3-macos.md` §A has run.
- No native claim is made for the injected-key run, the isolation seal or the long-interval diagnostics.
- The soak condition remains **FAIL** at `b571bf0`, and no cause is asserted.
- The 120 Hz matrix is not re-judged: its timing failures were investigated as N2, and nothing here changes them.

## Appendix: per-file hashes of the two unsealed attempts

These runs stopped before sealing. The hashes were computed on 2026-12-04 from the untouched folders; the folders themselves were not modified. `tools/evidence.sh` requires every hash of an unsealed set to appear in a report here, not only in `native-sums/`.

`g3-r3-native60-b571bf082825-20261204-185712`:

```
be6c8e66d73f540344aa335ef7c4d9618e83fcf2297028b3f34e518aec589a4d  ./SUMMARY.txt
b64e20a3c11ef35185d886bc31365ff0709ffdd4cd897910468ed6f6d748c3e9  ./env/displays.txt
b79c9a9ecbd33a007e1dd7f5f25223d4e621f34eec0c1140e9e9eea04f318031  ./env/machine.txt
f5b6a3f1086b62213d2eaf32fa83efb2b0020cda31f6a1b5e70f2342f7acd98f  ./env/processes-start.txt
```

`g3-r3-native60-b571bf082825-20261204-185810`:

```
47091df7218032f741bb6ea09f29f98d918dbac9dc2575e333b99e7ef94ab501  ./SUMMARY.txt
12d5aed4f0bd013338cd155fc8bc391ea47965f2e2adffb413e7b609ad7a2d42  ./captures/showcase-t406-cinematic-window.png
77400fcc65ce91d411e4b7a503e21de17257c1412adc338a7cb30c5f0645f35b  ./captures/showcase-t406-cinematic.log
f70927706202c1b335c338000170320069b4d3d7486f96b09b5061bb8c067c80  ./captures/showcase-t406-cinematic.png
b64e20a3c11ef35185d886bc31365ff0709ffdd4cd897910468ed6f6d748c3e9  ./env/displays.txt
43063d18ba12f1ac095a7a42aa9f2345b1874b0145a49edb9edda49caac24de3  ./env/machine.txt
a1cf32a89d51b5322d48ced574e48e6e28f638e823acf2cf07b80416a2a391df  ./env/processes-before-60hz-1440p-vsync-post-off.txt
c392179bff2079077b37263ce454eb9e0c6e2d6d6bd127bde5f7a7b2f5dc431c  ./env/processes-before-60hz-1440p-vsync-post-on.txt
fb60474bb784c17816445396839a5b816d610316c79d5165ea800aecf8491a80  ./env/processes-end.txt
e0fe9afd300eda30059f306f92bcf01b32ea3ca2561243e22ea5ea90c7e60093  ./env/processes-start.txt
654516cdc8e3bc533751a37a77197d3ae7193fc719f0f730039a2bce310b67b9  ./perf/60hz-1440p-vsync-post-off.log
15929f457211ca4799fa1862f4a49d76ee2d207919427794cccfd010d9929212  ./perf/60hz-1440p-vsync-post-on.log
```
