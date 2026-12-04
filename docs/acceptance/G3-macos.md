# G3 — native macOS acceptance (final visual vertical slice, R3)

Fill this in on the owner's MacBook Pro (Apple M3 Pro). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) does **not** count here: it proves structure (passes, pixels, canvases, draw calls) but never native rendering, GPU performance, frame pacing, ProMotion or controller behaviour. Plan: `docs/plans/G3_PLAN.md` §10, §12, §14 and §18.14; shader contracts `docs/shaders/CONTRACTS.md`; review material `docs/art/g3-r3/README.md`.

**Status.** The full matrix (§1–3) ran at `b571bf0` at 120 Hz on 2026-12-03 and again, targeted, at 60 Hz on 2026-12-04. The 60 Hz results:
- Cinematic capture, 1440p post on and post off, and 1080p post on: PASS.
- Soak: FAIL, solely on the 68.16 ms maximum interval (50 ms budget).

The sets are recorded in `docs/evidence/G3-native-macos.md`. The N1/N2 acceptance-tooling corrections and the remaining soak condition need only the **targeted native validation in §A**. §4 and §5 remain open. G3 cannot close without the owner's explicit approval of the visual vertical slice (§11.3), recorded here.

## A. Targeted native validation (N1/N2 tooling + the soak), about 20 minutes

This one run covers everything that changed after `b571bf0`, and the one failed condition. **Do not repeat the full matrix.** The captures and the three short 60 Hz perf runs passed at `b571bf0`. Their code paths changed only by the added diagnostic fields, and the gate and the soak below exercise those fields on the native window.

**Setup** (as in the 60 Hz retest):
- Built-in display only: disconnect the external displays.
- In System Settings → Displays, set the refresh rate to 60 Hz.
- AC power, Low Power Mode off, other heavy apps closed.
- Do not touch the keyboard or mouse during the run.

```sh
cd /Volumes/kjdisk/projects/eagle-defense
REVIEWED=<NEW_HEAD from the review request>
git fetch origin && git checkout g3/visual-slice && git pull --ff-only
git rev-parse HEAD            # must print the reviewed SHA
git status --porcelain        # must print nothing
G3_ACCEPT_EXPECT_HZ=60 caffeinate -dims /bin/bash tools/g3_native_acceptance.sh "$REVIEWED" gate soak; echo "runner exit=$?"
```

What it validates, and what to expect in `native-evidence/g3-r3-native-<sha12>-<stamp>/SUMMARY.txt`:

| Item | Expected line(s) |
|---|---|
| Setup | `displays online: 1; lowpowermode: 0; AC power: yes; expected refresh: 60` |
| N1.1 isolation per execution | `make check` ran with `BUILD=<folder>/gate/build`; `isolation: OK (every file written by this execution …)` |
| N1.2 counting from this execution | `gate: smoke runs reported by tools/smoke.sh: 13; logs of this execution: 13; with one SMOKE OK: 13; SMOKE FAIL: 0` and `step gate smoke count (this execution only): exit=0` |
| N1.3/N1.4 shortcuts ignored, overlay diagnostics, injected F3 | `gate: injected keys: overlay=off keys_ignored=7`; every line of `gate/smoke-lines.txt` has `overlay=off … display=1/1` |
| Gate | `step gate (make check): exit=0` |
| N2.5–N2.7 diagnostics | the soak lines carry `display: 1 of 1 (…)`, `overlay: off`, `keys_ignored: 0`, `missed_vsync_proxy: …`, `present_ms: …`, `controlled_gc_ms: start=… end=…`, `long_intervals: …` and the longest interval with its breakdown; `perf/soak-600s.txt` has all 32 `long_interval_NN` lines |
| The soak condition | `PERF OK … timing=PASS` closes it. `PERF FAIL … timing=FAIL` does not. In that case send the folder: the `long_interval_NN` lines show which part of each long frame took the time (present / unaccounted = outside the game's CPU work; update / draw / events = game work or a runtime GC step, which runs inside those spans). No rerun without a decision. |

The last line is `native-acceptance: every step exited 0` or `native-acceptance: N step(s) FAILED`. Give Claude the folder name: its checksums are recorded in `docs/evidence/`.

## Environment

| Field | Value |
|---|---|
| Date | |
| Mac model / chip | MacBook Pro, Apple M3 Pro (expected) |
| macOS version | |
| Displays used and refresh rates (`env/displays.txt`; reported and measured rates in the perf reports) | |
| Low Power Mode off, on power (`env/machine.txt`) | |
| LÖVE version (`love --version`, 11.5 expected) | |
| Renderer (from the SMOKE / SHADER-CHECK / PERF lines) | |
| Commit SHA: the reviewed HEAD (first lines of `SUMMARY.txt`; the runner refuses any other) | |
| Evidence folder (`native-evidence/g3-r3-native-…`) | |

## 0. Before you start

- Use the **exact reviewed HEAD** of Draft PR #5, the one named in the review request. The runner refuses any other commit and a worktree that is not clean.
- The sandbox and the Mac share this checkout. **Do not run anything in a sandbox session while the native run is in progress.** The runner writes everything into a new folder `native-evidence/g3-r3-native-<sha12>-<date-time>/`. No sandbox tool writes there, and `make clean` does not remove it. Its `make check` runs with its build directory inside that folder (`gate/build/`), so nothing from an earlier run in the shared `build/` can be read, copied or counted. The seal fails if any file in the folder predates the execution (N1).
- Plug in power, turn **Low Power Mode off** (it can cap the display at 60 Hz), and close other heavy apps. Run on the built-in Retina display unless a row below says otherwise. Do not touch the machine during the perf runs and the soak.
- The runner calls `/bin/bash` explicitly, with `set -o pipefail`. Every command's exit status is captured and written to `SUMMARY.txt`. LÖVE is `/Applications/love.app/Contents/MacOS/love`, or `LOVE=...` when it is somewhere else.

## 1–3. One run: gate, captures, performance, soak (about 30 minutes)

Paste this into Terminal (zsh or bash), replacing `<REVIEWED_HEAD>` with the full SHA from the review request:

```sh
cd /Volumes/kjdisk/projects/eagle-defense
REVIEWED=<REVIEWED_HEAD>
git fetch origin && git checkout g3/visual-slice && git pull --ff-only
git rev-parse HEAD            # must print the reviewed SHA
git status --porcelain        # must print nothing
/bin/bash tools/g3_native_acceptance.sh "$REVIEWED"; echo "runner exit=$?"
```

To repeat a single part, add it as a step: `gate`, `captures`, `perf` or `soak`, for example `/bin/bash tools/g3_native_acceptance.sh "$REVIEWED" perf`. Each run creates a new folder; nothing is overwritten.

The runner:
1. **Preflight.** It checks that HEAD is the reviewed SHA, that the worktree is clean and that LÖVE reports 11.5. It records the macOS version, the model and chip, `pmset` (Low Power Mode, power source) and `system_profiler SPDisplaysDataType` (every display's resolution and refresh rate) in `env/`.
2. **Gate.** It runs `make check LOVE=… BUILD=<folder>/gate/build` and tees it to `gate/make-check.log`, with `make check exit=N` captured. It then counts the smoke results from that directory only: the number of logs and of `SMOKE OK` lines must equal the `runs=N` that `tools/smoke.sh` reports. `hidpi-sim` output in `gate/build/hidpi-sim/` is SIMULATED.
3. **Captures.** It runs the showcase smoke at `960x540` and `1280x720`, then the shader-on captures at t406 for the three presets, at 1440p, and with post off. All go to `captures/`.
4. **Perf.** It makes five 3600-frame runs: 1080p and 1440p with vsync on, 1440p with post off, and 1440p uncapped with post on and off. Each run writes a report (`perf/<run>.txt`) and a log.
5. **Soak.** It runs `--soak=600` at 1440p with vsync on.
6. **Seal.** It writes `SUMMARY.txt` (every step, its command's exit status and its key lines), `SHA256SUMS`, and the archive `native-evidence/g3-r3-native-….tar.gz`.

The last line is `native-acceptance: every step exited 0` or `native-acceptance: N step(s) FAILED`. **Neither line is the acceptance.** It only says the evidence was collected. Acceptance needs §4 and your decision in §5. Afterwards, give Claude the folder name: it will be recorded with its checksums in `docs/evidence/`, as in G1 and G2.

### Expected results

- `gate/make-check.log` ends with `make check exit=0`. That covers fmt, lint, busted with the nine golden replays, validate, art-check with all four frozen atlases, smoke, render-check, shader-check and hidpi-sim.
- `gate/smoke-lines.txt` holds 13 lines of `SMOKE OK … overlay=off … display=… problems=none`:
  - 9 post-on runs: 3 arenas at 800x600, 1024x640 and 1280x720, with `passes=bloom_blur+bloom_blur+bloom_down+composite+bloom_add`;
  - 3 post-off runs at 800x600, with `passes=blit`;
  - 1 injected-key run (`smoke-injected-keys.log`, G1 arena at 800x600): F3 F4 F11 F6 F2 F5 1 pushed through the event queue at tick 60, `keys_ignored=7 overlay=off`, the G1 expectation unchanged;
  - and the arena expectations:
    - `p1=1408,2688 p2=1664,2652 hash=581f15d4 arena=g1_arena` (unchanged since G1);
    - `p1=512,2688 p2=2304,3072 hash=ac2a42a0 arena=g2_terrain` (unchanged since G2);
    - `p1=1024,2652 p2=2176,2816 hash=615951bb arena=g3_showcase` (R3).
- `shader-check[gl]: SHADER-CHECK OK suite=all … renderer=OpenGL / 4.1 Metal …` and the four `fallback-*` runs OK. The GLES run is Linux-only.
- **DPI: native vs simulated.** The SMOKE lines (`logical=… physical=… dpi=2.00`) come from the real Retina window and are the **native** DPI evidence: logical `960x540` is a physical 1920 × 1080 at 3×, and `1280x720` is 2560 × 1440 at 4×. `hidpi-sim: OK` is **SIMULATED** HiDPI (simulated resource DPI 1 / 1.25 / 1.5 / 2 on the real DPI-2 window). It is not native fractional-DPI testing.
- Native shader-on canvases may differ from the sandbox only within the C5 tolerance (max per-channel Δ ≤ 8/255, ≤ 2 % of pixels). Shader-off canvases are palette-index identical (1/255 rounding allowed).

| Check | Result |
|---|---|
| Runner: reviewed HEAD, clean tree, LÖVE version (`SUMMARY.txt`) | |
| `make check` exit code | |
| Busted (successes / failures) | |
| Smoke: 9 post-on + 3 post-off + 1 injected-key runs OK, hashes as above, `runs=13` counted from this execution | |
| Shader check (GL, native): checks / problems / renderer | |
| Induced fallbacks (4) OK | |
| hidpi-sim (SIMULATED) | |
| Captures (`captures/smoke-lines.txt`, 9 lines): showcase smoke at 960x540 and 1280x720, its post-off run at 800x600 and its injected-key run, t406 × 3 presets, t406 at 1440p, t406 post off: all `SMOKE OK`; `physical=` / `dpi=2.00` as expected | |
| Evidence folder name and `.tar.gz` | |

### Performance report (G3-D7 / C7 budgets)

LÖVE 11.5 has no GPU timers, so every number is CPU submission time or frame pacing. Each report gives:
- the warm-up (120 frames) and the sample size;
- the refresh rate the display mode **reports** and the rate **measured** from the median frame interval (vsync on);
- vsync state, window and DPI;
- interval p50/p95/p99/max and the missed-vsync proxy (`missed_vsync_proxy`: CPU-side present-to-present intervals over 1.5 refresh periods, not confirmed display misses);
- update and draw-submission CPU time, the time inside `love.graphics.present`, and the event, instrumentation and unaccounted time;
- the controlled GC's duration (`controlled_gc_ms`; instrumentation, outside every frame interval);
- the active display and the display count, the overlay state, the keys ignored;
- the 32 longest intervals, each with frame, tick, elapsed time, breakdown and the Lua heap at that frame (`long_interval_NN`);
- draw calls, canvas and shader switches;
- texture memory and the Lua heap growth after a controlled GC;
- two separate verdicts, then the `PERF` line.

**The two verdicts.**
- `structural`: draw calls ≤ 100, canvas switches ≤ 12, Lua heap growth ≤ 256 KiB after GC, texture memory unchanged.
- `timing_budgets`: update p95 ≤ 2 ms, draw-submission p95 ≤ 4 ms, no dropped sim time, missed-vsync proxy ≤ 0.1 % with vsync on, and in the soak no frame interval > 50 ms. Timing is judged only on macOS. (Unchanged by N1/N2.)

| `PERF` line | Meaning | Exit |
|---|---|---|
| `PERF OK … structural=OK … timing=PASS` | every budget met (native) | 0 |
| `PERF FAIL … structural=FAIL …` | a structural problem (listed under `problems:`) | 1 |
| `PERF FAIL … structural=OK … timing=FAIL` | a native **timing budget failure** (listed under `timing_budgets:`); not acceptance | 2 |
| `PERF INCOMPLETE … timing=INCOMPLETE` | the timing could not be judged, for example the display reported no refresh rate; not acceptance | 2 |
| `PERF STRUCTURAL-ONLY … timing=NOT-JUDGED (sandbox: NOT native acceptance)` | off macOS: the sandbox; never acceptance | 0 |

**Retained memory (R3 review P2-1).** The capture keeps no per-frame samples. Times go into fixed-size histograms and counts into running sums, all allocated before the warm-up. A 3600-frame run and a 600 s soak at 120 Hz (72,000 frames) therefore have the same instrumentation footprint, and the measured heap growth is the game's own. That includes the F8 live session recording, which grows with play by design. It is now packed (`src/app/session_recorder.lua`, about 1 byte per tick under the stress script; it was 78 bytes in plain replay tables). Percentiles are upper bin edges: never below the true value, at most 0.01 ms above it for intervals and 0.001 ms for CPU times.

**Refresh-rate limitations.**
- ProMotion is variable refresh. SDL reports the display mode's nominal rate (120 Hz on the built-in display), and LÖVE 11.5 cannot read the rate macOS actually presents at.
- The report therefore states both the reported rate and the rate measured from the median interval. When they differ by more than 5 %, it notes this under `timing_budgets`. A display that reports 120 Hz but presents at 60 Hz fails the missed-vsync budget: every frame is late against the 12.5 ms limit. Check Low Power Mode and the display settings (`env/displays.txt`).
- If the display reports no rate, the report says `ASSUMED` and the timing is `INCOMPLETE`.
- External 1080p and 1440p monitors were not part of the runner. If you test one, move the window there before the run starts; the report records its reported rate.

| Budget (C7) | 1080p vsync | 1440p vsync | 1440p vsync post off | 1440p uncapped | Soak 600 s |
|---|---|---|---|---|---|
| `PERF` line (verdict, exit) | | | | | |
| Refresh rate reported / measured (Hz) | | | | — | |
| Missed vsyncs ≤ 0.1 % | | | | — | |
| No dropped sim ticks (`sim_ticks … dropped 0.000 s`) | | | | | |
| Update p95 ≤ 2 ms | | | | | |
| Draw submission p95 ≤ 4 ms | | | | | |
| Draw calls ≤ 100, canvas switches ≤ 12 | | | | | |
| Mean FPS (uncapped; target ≥ 240 at 1440p, not a blocker) | — | — | — | | — |
| Max frame interval ≤ 50 ms (soak) | — | — | — | — | |
| Lua heap growth ≤ 256 KiB, texture memory unchanged | | | | | |

## 4. Manual review on real displays

Start with `/Applications/love.app/Contents/MacOS/love .` (opens the G2 terrain arena); **F6** cycles G2 terrain → G1 arena → G3 showcase. Keys: **1** lighting, **2** bloom, **3** CRT (off by default), **4** all post effects, **5** preset (subtle → balanced → cinematic), **F10** flash (full → reduced → off), **F9** debug strip, **F4** integer/fit scaling.

| # | Check | Result |
|---|---|---|
| 1 | Showcase at 3× (1080p) and 4× (1440p) and on the built-in Retina display, shader-on: crisp pixel art, no blur, not too dark | |
| 2 | Lighting visibly lights nearby terrain during combat (muzzle, impacts, explosions, projectiles, the HQ beacon) while everything stays readable | |
| 3 | Bloom is restrained and only around projectiles, flashes, explosions and the beacon; the HUD never glows or darkens | |
| 4 | Presets subtle / balanced / cinematic compared; balanced proposed as the default | |
| 5 | Toggles 1–5 work during an active explosion; post off (4) is a complete, readable game | |
| 6 | Flash reduced / off also removes light and bloom impulses (no flash comes back through the lighting) | |
| 7 | Forest: no light, glow or trail gives away a tank or shell inside the forest | |
| 8 | Projectiles stay readable through explosions, at forest edges and over every terrain | |
| 8a | **Known limitation (R3 review P3-1).** A shell right inside a full-flash explosion with bloom on reaches 5.28 : 1 core/outline contrast (sandbox; 7.36 : 1 with flash reduced, 7.53 : 1 with flash off). This case is outside the C1 gate, which measures the shell against the terrain under it, and the shell is never obscured (occlusion streak 0). Look at it in the showcase: run `/Applications/love.app/Contents/MacOS/love . --arena=g3_showcase` (F6), watch shells crossing the explosions, then press F10 for flash reduced. Acceptable / not acceptable. If not acceptable, see the bounded bloom correction in `docs/evidence/G3-R3.md`. | |
| 9 | CRT on (3) looks intentional and optional; off by default | |
| 10 | Gameplay feel unchanged (no extra playtest needed unless something feels different) | |

## 5. Owner art approval (G3_PLAN §11.3)

| Decision | Owner ruling |
|---|---|
| R3 visual vertical slice | approve / change list |
| Default lighting preset (proposed: balanced) | |
| Outline colours never brighten under light (R3 implementation decision, `docs/shaders/CONTRACTS.md` §7) | |
| Cinematic preset tuning (bloom 1.15 / 0.28 to meet C1) | |
| Native performance within budget (every `PERF` line `OK`; a `timing=FAIL` or `INCOMPLETE` line is not acceptance) | |
| Projectile contrast inside full-flash explosions (P3-1): accept as documented, or ask for the bounded bloom correction | |
