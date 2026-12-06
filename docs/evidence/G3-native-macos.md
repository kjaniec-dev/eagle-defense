# G3 R3 — native macOS evidence and the N1/N2 acceptance-tooling corrections

**Evidence classes are kept apart.** The native sets below were produced by the owner on the MacBook Pro (Apple M3 Pro, macOS 27.2, LÖVE 11.5, renderer `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro`) at the reviewed HEAD `b571bf082825c3040b58e5043b5a744aa89079cc`. They are preserved unchanged in `native-evidence/` (ignored by Git, never removed by `make clean`). Everything this document says about the tooling corrections themselves is SANDBOX evidence (Linux, Xvfb, Mesa llvmpipe) until the targeted native validation in `docs/acceptance/G3-macos.md` §A has been run. §7 records the native run of that validation at `ae1c0daf36ce38b5c1fc7f6245f5b4623c774563` (2026-12-05) and the findings F-01 to F-03. §8 records the final native gate at `52f3be807d41371ef700758488c11796be9c3043` (2026-12-06), which passed, and the owner's manual acceptance of G3.

## 1. Preserved native sets

Each set's full per-file manifest is committed in `docs/evidence/native-sums/<set>.SHA256SUMS`. `make evidence` verifies every set against it and fails closed if a hash is not recorded here.

| Set | What it is | Files | Manifest | Archive (owner-made) |
|---|---|---|---|---|
| `g3-r3-native-b571bf082825-20261203-224039` | Full R3 acceptance run at 120 Hz (4 displays online). Runner exit 1, 5 failed steps. Investigated on 2026-12-03 (findings N1, N2). The `gate/` copy includes stale Linux sandbox artifacts from the shared `build/`: the defect fixed by N1 item 1. | 232 | own `SHA256SUMS`, 232/232 verified 2026-12-04 | `.tar.gz` sha256 `514064f94a866b1d22e74be1d2c248b61e167dbd5e92fdfdd7a5710e87e75a14` |
| `g3-r3-native60-b571bf082825-20261204-185712` | 60 Hz retest attempt 1. It stopped at the setup check `SETUP INVALID: not on AC power` before any LÖVE run. | 4 | **post hoc**: the run stopped before sealing; manifest computed 2026-12-04 from the untouched folder | none |
| `g3-r3-native60-b571bf082825-20261204-185810` | 60 Hz retest attempt 2. The Cinematic t406 capture passed (`mismatches=0`; PNGs byte-identical to attempt 3). Both 1440p perf runs exited 0 within about 1 s, with **no output and no report**. The retest script classified them `SETUP INVALID` and stopped. The cause is not recorded (the logs hold only the command line). The folder has no `SHA256SUMS` or archive. | 12 | **post hoc**, as above | none |
| `g3-r3-native60-b571bf082825-20261204-185843` | 60 Hz retest attempt 3, **the retest result** (§2). | 20 | own `SHA256SUMS`, 20/20 verified 2026-12-04 | `.tar.gz` sha256 `af2b89bc697a1fb0eb59f77c7c9be644bdcf104e1a451f13f29c92ebbc9fb188`; its contents equal the folder (only macOS AppleDouble `._*` entries added by `tar`) |
| `g3-r3-native-ae1c0daf36ce-20261205-154057` | Targeted native validation (§A) at `ae1c0da`, steps `gate soak`, 60 Hz, 1 display online. Runner exit 1, 3 failed steps: the gate stopped at one unit test (F-01), so the smoke count found no smoke run, and the soak failed one timing budget (F-02). §7. | 10 (and the empty `gate/build/`) | own `SHA256SUMS`, 10/10 verified 2026-12-05; committed copy in `native-sums/` | `.tar.gz` sha256 `736d679c893fbd61dd8a53b3ab3d10f7d76d4fb871066d9ee509804f1e315c91`; its contents equal the folder (only macOS AppleDouble `._*` entries added by `tar`) |
| `g3-r3-native-52f3be807d41-20261206-111840` | **Final native gate** (§A) at `52f3be8`, step `gate`, 4 displays online. **Runner exit 0, 0 failed steps.** §8. | 83 (82 listed in `SHA256SUMS`, plus `SHA256SUMS`) | own `SHA256SUMS`, 82/82 verified 2026-12-06; committed copy in `native-sums/` | `.tar.gz` sha256 `e25c5ee7af833074de1a7d6e82127a230fd9edb2e44854afd959c4cc8ce1c3b8`; its contents equal the folder (only macOS AppleDouble `._*` entries added by `tar`; 82/82 verify inside the extracted copy) |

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

## 7. Final native run at `ae1c0da` (`…-20261205-154057`)

The owner ran §A of `docs/acceptance/G3-macos.md` on 2026-12-05 at `ae1c0daf36ce38b5c1fc7f6245f5b4623c774563`:
- command: `G3_ACCEPT_EXPECT_HZ=60 … tools/g3_native_acceptance.sh … gate soak`;
- machine: Apple M3 Pro, macOS 27.2, LÖVE 11.5, renderer `OpenGL / 4.1 Metal - 91.7`;
- displays: the built-in display only, at 60 Hz; AC power, Low Power Mode 0;
- runner exit 1, 3 failed steps.

The set is preserved unchanged. Its runner-written `SHA256SUMS` verifies 10/10. The archive's contents equal the folder.

### 7.1 Native results

| Item | Result |
|---|---|
| Lint | 262 files, 0 warnings, 0 errors |
| Busted | **716 successes / 1 failure** (F-01, §7.2). `make check exit=2`. |
| Not run (the gate stopped at `make test`) | validate, art-check, smoke and its injected-key run, render-check, shader-check, hidpi-sim. The smoke count (`step … exit=5`) found no smoke run as a consequence. It is not a separate defect. |
| Isolation | `isolation: OK (every file written by this execution, after env/run-start.stamp)` |
| Soak, structural | OK: draw calls mean 62.0, max 76; canvas switches max 11; shader switches 7; texture 9.38 MiB; Lua heap growth 75.2 KiB (≤ 256) |
| Soak, timing | **FAIL** on one budget only: `draw submission p95 4.492 ms > 4 ms` (F-02, §7.4) |
| Mean FPS, measured refresh | 60.0, 60.0 Hz (reported 60) |
| Max frame interval | 47.268 ms, PASS (≤ 50 ms). The 68.16 ms of the `b571bf0` 60 Hz soak did not recur. This is one run, and no game code changed between the two. |
| Missed-vsync proxy | 2 of 35,998 (0.006 %), PASS |
| Update p95, dropped sim time | 0.293 ms PASS; 36,000 ticks in 600.00 s, dropped 0.000 s |
| Controlled GC | start 2.915 ms, end 2.754 ms (outside every interval) |
| N2 diagnostics on the native window | all present: `display: 1 of 1`, `overlay: off`, `keys_ignored: 0`, `missed_vsync_proxy`, `present_ms`, `controlled_gc_ms`, `long_intervals` and 32 `long_interval_NN` lines with breakdowns |

**The two intervals over the 25 ms proxy limit.**
- `long_interval_01`: 47.268 ms at 405.0 s; `present` 43.328 ms.
- `long_interval_02`: 33.344 ms at 27.7 s; `present` 15.792 ms **and `events` 14.498 ms**.

The runner classifies both as present-dominated, because `present` is the largest part of each. For the second, that is true only narrowly: 43 % of it was spent in the event pump and its handlers. Neither interval establishes an OS, driver or game cause.

**Not recorded natively:** the LuaJIT version used by `busted --lua=luajit`. The runner does not record it.

### 7.2 F-01: the world-only memory control (test defect, fixed in the test)

**The failure.** `tests/app/session_recorder_spec.lua:161: world alone grew 46.6 KiB` (limit 32), in the 36,000-tick case. That control runs the `g3_showcase` world under the stress script with no recorder. The 72,000-tick case uses the same method and ran right after it in the same process. It passed.

**Mechanism (supported by the sandbox investigation; no defect found in the simulation or the recorder).** `collectgarbage("count")` counts LuaJIT's compiler memory as well as Lua data:
- **Compiled traces.** The control took both heap baselines under the JIT, with traces in. Every trace compiled between the two counts read as world growth. That includes code paths that first get hot after the 3000-tick warm-up.
- **Grow-only compiler buffers.** `jit.flush()` frees the traces but not these buffers. They grow in steps of 8 or 16 KiB.

Both depend on what the process compiled before, and they differ between identical runs.

Measurements (sandbox: Linux arm64, LuaJIT 2.1.1761786044; the same world and script):

| Measurement of the world alone, 36,000 ticks | Result |
|---|---|
| Interpreter, in a fresh process, 3 repetitions | −0.063 KiB each time |
| Interpreter, in the spec, GC settled (below), 30 runs (also at 72,000 ticks) | **0.000 KiB every time** |
| JIT, traces counted (the original method), 100 fresh processes, first measurement | median 538 KiB, max 1580 KiB |
| … the same process, second / third measurement | median 76 / 2.8 KiB, max 233 / 32.0 KiB |
| JIT, traces counted, in the full sandbox suite at `ae1c0da` | −0.785 KiB, with 2 traces compiled in the window (why the sandbox passed) |
| JIT, traces freed before both counts, 100 fresh processes × 3 | −1.4 to 19.0 KiB (p95 8–10 KiB, discrete 8 / 16 KiB steps) |
| JIT, traces freed, in the spec, 70 runs | −0.2 to 19.3 KiB (36,000 ticks); −1.9 to 8.0 KiB (72,000) |
| Positive control: one small table kept every 8th tick, interpreter / JIT with traces freed | 450.4–450.7 / 449.9–453.9 KiB |

The native 46.6 KiB is consistent with the "traces counted" rows: a first long measurement in a process whose earlier specs had compiled most, but not all, of these paths. **It is not conclusively attributed to JIT traces:** the native trace memory in that window was not measured, and no further native memory test is requested (owner, 2026-12-06). The native vs sandbox difference (LuaJIT build, OS, code-memory allocation) is not established.

**A second measurement defect.** Two full collections do not settle the heap after the string-heavy specs that run before this one: each GC cycle halves an oversized string table only once. The interpreter then read −1.938 KiB instead of 0. That drift would hide the same amount of real growth. The controlled GC now collects until the count is stable (at most 64 cycles, otherwise an error).

**Fix (`tests/app/session_recorder_spec.lua` only; no production code changed).** Every measurement of the three sessions (world only, compact recorder, `replay.record`) is made twice:
1. **Interpreter (exact).** All original bounds: world `|growth| < 32`, `replay.record` > 4 × 256 KiB, compact recorder < 128 KiB. Plus a new exact bound: world `|growth| < 1` KiB.
2. **JIT on, as in the game.** The same original bounds, with traces freed before each count. The 3000-tick trace warm-up is removed: it existed only to pre-compile traces.

The recorded content checks are unchanged: `r.ticks` and frames and checkpoints identical to `replay.record`, under both measurements.

A new positive control keeps 40 KiB on the world at tick 1800, less than the 46.6 KiB of F-01:
- interpreter: measured 40.070 KiB (asserted 40 ± 1), and it fails the world-only control;
- JIT: measured 38.2–41.1 KiB in 70 sandbox runs, and it fails the world-only control (≥ 32).

Nothing is subtracted from an inflated baseline. The JIT world baseline is now −1.9 to 19.3 KiB, and the compact recorder is bounded exactly in the interpreter: 67.359 KiB at 36,000 ticks and 73.887 KiB at 72,000 ticks.

**Proof (sandbox).**
- The spec passes 30 of 30 runs in isolation.
- Temporary mutations, all reverted, are each detected:

| Mutation | Detected by |
|---|---|
| The simulation keeps a small table every 64 ticks | world 56.2 / 112.6 KiB (interpreter); positive control 96.2 |
| The simulation keeps one number every 16 ticks | world 31.5 / 63.5 KiB (interpreter). The old test would have passed the 31.5. |
| The simulation keeps 8 KiB once, at tick 5000 | world 8.070 KiB (interpreter). The old test would have passed. |
| The recorder keeps one number per tick | recorder 579.4 / 1098.0 KiB (interpreter) |
| The old controlled GC (two collections, traces counted) | JIT world 542.1 / 789.6 KiB; positive control 38.133 (interpreter) |

### 7.3 F-03 (new): `tests/app/perf_spec.lua` JIT heap assertions are not deterministic

The F-01 investigation found the same defect class in `perf retained memory, real collectgarbage` (`tests/app/perf_spec.lua`). It passed in the native run. It also passed in an earlier and a later sandbox `make check`.

It failed in this session's sandbox full suite at `ae1c0da` (`perf_spec.lua:382: growth 86.1 KiB`). The file was unmodified at that `ae1c0da` test run. The only modified file was a diagnostic copy of the recorder spec, and it runs after `perf_spec`, because busted sorts the files.

40 isolated runs of the unmodified `perf_spec` (filter `instrumentation`) at `ae1c0da` gave **9 failing runs**:

| Assertion | Bound | Failures | Values |
|---|---|---|---|
| Interpreter (`:371`) | < 1 KiB | 0 | — |
| JIT, traces freed before both counts (`:377`) | < 1 KiB | 3 | 22.3, 66.9, 66.9 KiB |
| JIT, traces counted, "exactly as the game measures" (`:382`) | < 32 KiB | 8 | 32.5 to 108 KiB |

In 60 instrumented runs, the "as the game measures" figure ranged 5.5–105.1 KiB at 36,000 samples and 5.8–42.5 KiB at 72,000 samples.

§4 claimed −0.2 to 0.2 KiB for the trace-freed measurement and 5.8–20.1 KiB over 10 runs for the trace-counted one. Those samples were too small, and §4 is corrected here.

The interpreter assertion, the positive controls (six per-frame arrays, one small table every 8th frame) and the budget-exactness test (200 / 300 KiB) are exact and unaffected.

The two JIT assertions were kept at the independent review's explicit request (§4). Changing them was therefore an owner decision (`docs/acceptance/G3-macos.md` §B2).

**Resolution: owner decision 2026-12-06, option A, implemented test-only in `2ad6f8f`.**
- Only the two JIT heap-growth assertions (`:377`, `:382` at `ae1c0da`) are removed.
- Unchanged: the interpreter assertion at 36,000 and 72,000 samples, both positive controls at both lengths, the 200 / 300 KiB budget-exactness test, `perf.HEAP_GROWTH_MAX_KIB = 256`.
- The two JIT runs still execute and assert their sample counts (`interval.n`, `drawcalls.n`) and `problems = {}` (which includes the 256 KiB budget). Their growth is printed to stderr as `perf_spec diagnostic (not asserted, F-03): …`.
- Sandbox at `2ad6f8f` (Linux arm64, LuaJIT 2.1.1761786044): **40 of 40** isolated runs of the whole `perf_spec.lua` pass (22 successes each). The diagnostics over those 80 measurements: −0.3 to 0.8 KiB with traces freed, **5.9 to 107.2 KiB with traces counted**. The removed `< 32 KiB` assertion would have failed some of them again.
- Comment-only correction in the same commit: `tests/app/session_recorder_spec.lua` no longer states that the native 46.6 KiB was trace memory.
- Sandbox `make check` at `2ad6f8f` (Linux arm64, Xvfb, Mesa llvmpipe): `make check exit=0`, **718 successes / 0 failures / 0 errors**, smoke `runs=16`, render-check, shader-check, hidpi-sim (SIMULATED) OK. Its diagnostics: 0.0 / 23.1 KiB (36,000 samples) and 0.0 / 19.0 KiB (72,000 samples), traces freed / counted.
- `tools/g3_mutations.sh` at `2ad6f8f`: **74 of 74 mutations detected**, including `perf-retains-samples` and `perf-heap-budget-relaxed` against `perf_spec.lua`.
- `git diff --name-only ae1c0da..<final HEAD>` lists only `tests/` and `docs/` files, so the F-02 exception's no-game-code condition holds.

### 7.4 F-02: draw submission p95 4.492 ms (budget 4 ms)

Draw submission is CPU wall time inside `App.draw()`. LÖVE 11.5 has no GPU timers. The timer brackets exactly the same code as at `b571bf0`. Between `b571bf0` and `ae1c0da`:
- `src/render`, `src/ui`, `src/sim`, `config`, `art` and `assets` are unchanged;
- `src/app/app.lua` changed only outside the timed span (event timing, key filtering, the `getStats` table).

Every native measurement of the same post-on scene on this machine:

| Run (HEAD, refresh) | Window | Frames | Draw p50 / p95 / max (ms) |
|---|---|---|---|
| **Soak 600 s (`ae1c0da`, 60 Hz)** | 2560×1440 @2 | 35,998 | 2.937 / **4.492** / 6.901 |
| Soak 600 s (`b571bf0`, 60 Hz) | 2560×1440 @2 | 35,980 | 2.341 / 3.635 / 6.967 |
| 1440p post on (`b571bf0`, 60 Hz) | 2560×1440 @2 | 3600 | 2.357 / 3.729 / 5.648 |
| 1080p post on (`b571bf0`, 60 Hz) | 1920×1080 @2 | 3600 | 2.502 / 3.762 / 5.167 |
| Soak 600 s (`b571bf0`, 120 Hz) | 2560×1440 @2 | 71,610 | 1.719 / 2.605 / 6.660 |
| 1440p post on, vsync (`b571bf0`, 120 Hz) | 2560×1440 @2 | 3600 | 1.891 / 3.133 / 6.446 |
| 1440p post on, uncapped (`b571bf0`) | 2560×1440 @2 | 3600 | 1.525 / 2.995 / 17.054 |

**Observations.**
- The same code, the same scene and the same window measured p95 3.635 ms in one 600 s soak at 60 Hz and 4.492 ms in the other. The whole distribution moved, not only the tail: p50 2.341 → 2.937 ms.
- Every 60 Hz run is slower than every 120 Hz run, for identical work.
- The background process lists differ between the runs (`env/processes-before-*`).

These observations are consistent with system-level variation: CPU clock and power state, or background load. That is not established: no CPU frequency or scheduling data was recorded. GC work triggered by the game's own allocations also lands in `draw` (§3). How much it contributes natively is not measured.

The rest of the frame at the p95: update 0.293 ms plus draw 4.492 ms = 4.8 ms of the 16.67 ms frame, mean 60.0 FPS, 0 dropped sim time. Nothing was optimised (no speculative renderer or shader work). The global 4 ms budget, `src/app/perf.lua` and the FAIL verdict are unchanged.

**Owner decision 2026-12-06: the narrow G3 exception (option A), exactly as documented** in `docs/acceptance/G3-macos.md` §B1 and `docs/plans/G3_PLAN.md` §18.16. It covers this one measurement for G3 closure and later G3 heads whose diff from `ae1c0da` touches no game code. The verdict recorded here stays `timing=FAIL`. G3 performance acceptance is judged at 60 Hz; the 120 Hz results at `b571bf0` stay FAIL (§1, §6).

### 7.5 What is not claimed

- The F-01 fix (approved by the owner on 2026-12-06) and the F-03 change are sandbox evidence until the native gate in `docs/acceptance/G3-macos.md` §A has passed. *(The gate passed natively at `52f3be8` on 2026-12-06, §8.)*
- The native 46.6 KiB of F-01 is not attributed conclusively to JIT traces (§7.2).
- The JIT residual of the world-only control (at most 19.3 KiB in 370 sandbox runs) is not measured natively.
- The native smoke, the injected-F3 run, render-check, shader-check and hidpi-sim at `ae1c0da` or later are NOT RUN. The last native gate pass was `b571bf0`. *(Superseded on 2026-12-06: the native gate passed at `52f3be8`, §8.)*
- F-02 is a native **FAIL** at `ae1c0da`. No cause is asserted. The owner's narrow G3 exception (2026-12-06) accepts it for G3 closure only; it is not a pass.
- F-03 is resolved test-only (§7.3). Its native pass rate is not measured separately; the gate runs it once.

## 8. Final native gate at `52f3be8` (`…-20261206-111840`) and owner acceptance

The owner ran §A of `docs/acceptance/G3-macos.md` on 2026-12-06 at `52f3be807d41371ef700758488c11796be9c3043`, the reviewed HEAD:
- command: `caffeinate -dims /bin/bash tools/g3_native_acceptance.sh 52f3be807d41371ef700758488c11796be9c3043 gate`;
- machine: MacBook Pro `Mac15,7`, Apple M3 Pro, macOS 27.2 (26B123), LÖVE 11.5 at `/Applications/love.app`, renderer `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro`;
- displays: 4 online (`env/displays.txt`: the built-in 3456 × 2234 Retina, a 5120 × 2880 display, a 1440 × 2560 portrait display and a 2560 × 1440 display); AC power, Low Power Mode 0 (not required for the gate);
- started 11:18:41, finished 11:33:48 +0100; **runner exit 0, failed steps 0**.

### 8.1 Verification of the set (2026-12-06)

- `SUMMARY.txt` and `env/git.txt` name the reviewed HEAD `52f3be807d41371ef700758488c11796be9c3043` with a clean worktree, the same SHA as the expected one.
- The runner-written `SHA256SUMS` verifies **82/82**. Every file of the folder except `SHA256SUMS` itself is listed; none is missing.
- The archive `g3-r3-native-52f3be807d41-20261206-111840.tar.gz` (sha256 `e25c5ee7af833074de1a7d6e82127a230fd9edb2e44854afd959c4cc8ce1c3b8`) was extracted to a scratch folder. Its contents equal the folder byte for byte except for 89 macOS AppleDouble `._*` entries added by `tar`, and `SHA256SUMS` verifies 82/82 inside the extracted copy.
- No file in the folder predates `env/run-start.stamp` (2026-12-06 11:18:40 +0100), consistent with the runner's `isolation: OK`.
- The manifest is committed in `docs/evidence/native-sums/g3-r3-native-52f3be807d41-20261206-111840.SHA256SUMS`, identical to the set's own.

### 8.2 Native results

| Item | Result (from `SUMMARY.txt`, `gate/make-check.log`, `gate/smoke-lines.txt`) |
|---|---|
| Gate | `step gate (make check): exit=0`; `make check exit=0` |
| Format, lint | StyLua check OK; luacheck **0 warnings / 0 errors in 262 files** |
| Busted | **718 successes / 0 failures / 0 errors / 0 pending** (632.6 s). F-01: `tests/app/session_recorder_spec.lua` passes inside the full suite. F-03 diagnostics (not asserted): JIT heap growth 0.0 KiB traces freed, 22.9 KiB traces counted, at both 36,000 and 72,000 samples. |
| Static checks | boundaries OK (18 pure files), render purity OK (25), assets OK (12, manifest consistent), dpi OK (57), levels OK (2) |
| art-check | OK: `units`, `terrain`, `fx`, `ui` match the frozen approved baselines; palette 48/48; worst IoU 0.784 (max 0.80) |
| Smoke | `smoke: OK runs=13`; the runner counted 13 logs of this execution, 13 with one `SMOKE OK`, 0 `SMOKE FAIL` (`step gate smoke count (this execution only): exit=0`) |
| Simulation hashes | unchanged: G1 `p1=1408,2688 p2=1664,2652 hash=581f15d4`; G2 `p1=512,2688 p2=2304,3072 hash=ac2a42a0`; G3 showcase `p1=1024,2652 p2=2176,2816 hash=615951bb` (G3-R3.md, G1.md) |
| Native Retina pixels | every SMOKE line at `dpi=2.00` (physical 1600×1200, 2048×1280, 2560×1440), `mismatches=0`, `letterbox_bad=0`, `problems=none`, `display=1/4` |
| Injected keys | `smoke-injected-keys`: `keys_ignored=7 overlay=off`, same hash as G1; every line of `gate/smoke-lines.txt` has `overlay=off` |
| render-check | OK (5 goldens + F6 through 3 arenas; missed-event recovery proven; stale cache detected) |
| shader-check | GL `checks=28 problems=0` on Metal-backed OpenGL 4.1; fallbacks `composite`, `bloom_blur`, `bloom_down`, `bloom_add` OK |
| hidpi-sim | OK, 8/8 `CASE … PASS` (integer 1366×768, fit 900×600; scales 1, 1.25, 1.5, 2). **SIMULATED HiDPI, not native DPI evidence.** |
| Isolation | `isolation: OK (every file written by this execution, after env/run-start.stamp)` |
| LuaJIT | `LuaJIT 2.1.1795119671`, as reported by the owner from `luajit -v` (§A). The runner does not record it, so it is **not** in the evidence set. |

The gate ran no soak, perf run or capture (§A). The game code is unchanged since `ae1c0da` (`git diff --name-only ae1c0da..52f3be8` touches only `tests/` and `docs/`), so the F-02 exception of §7.4 applies as written. The historical timing FAIL verdicts (F-02 at `ae1c0da`, the 120 Hz results at `b571bf0`) stay recorded as FAIL, and the global 4 ms budget is unchanged.

### 8.3 Owner manual acceptance (2026-12-06)

The owner ran the consolidated playtest `docs/acceptance/G3-macos.md` §D and recorded **D1–D8: all PASS**. Rulings:
- the R3 visual vertical slice is approved; no further art changes requested;
- balanced is approved as the default preset;
- outline colours stay dark (never brighten under light): approved;
- cinematic bloom tuning 1.15 / 0.28: approved;
- P3-1 (projectile visibility inside full-flash explosions) accepted as documented; no shader correction;
- CRT stays optional and off by default.

The F-02 exception conditions (§7.4, G3_PLAN §18.16) are unchanged and do not carry into G4.

### 8.4 What is not claimed

- Native fractional DPI: hidpi-sim is SIMULATED.
- Gamepad: not a G3 item, not tested.
- No soak, perf or capture ran at `52f3be8`; the performance acceptance rests on `ae1c0da` (soak, with the F-02 exception) and `b571bf0` (captures), as decided on 2026-12-06.
- The LuaJIT version is owner-reported, not part of the sealed set.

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
