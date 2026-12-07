# G3 — native macOS acceptance (final visual vertical slice, R3)

Fill this in on the owner's MacBook Pro (Apple M3 Pro). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) does **not** count here: it proves structure (passes, pixels, canvases, draw calls) but never native rendering, GPU performance, frame pacing, ProMotion or controller behaviour. Plan: `docs/plans/G3_PLAN.md` §10, §12, §14 and §18.14; shader contracts `docs/shaders/CONTRACTS.md`; review material `docs/art/g3-r3/README.md`.

**Status (2026-12-06): G3 ACCEPTED by the owner — complete, pending merge.**
- The final native gate (§A) **passed** at the reviewed HEAD `52f3be807d41371ef700758488c11796be9c3043` on 2026-12-06: runner exit 0, set `native-evidence/g3-r3-native-52f3be807d41-20261206-111840/` (evidence §8).
- The owner's consolidated manual playtest (§D) passed: **D1–D8 all PASS**, owner manual acceptance **APPROVED** 2026-12-06 (§C, §4, §5).
- The F-02 exception conditions (§B1) are unchanged: historical timing FAIL verdicts and the global 4 ms budget stay; the exception does not carry into G4.
- Merge of PR #5 only on a separate, explicit owner authorisation. G4 is not started.

**Earlier status (2026-12-05).**
- The full matrix (§1–3) ran at `b571bf0`: at 120 Hz on 2026-12-03, and targeted at 60 Hz on 2026-12-04.
- The targeted validation ran at `ae1c0da` on 2026-12-05 (`gate soak`, 60 Hz, set `…-20261205-154057`). Runner exit 1:
  - the gate stopped at one unit test, a test defect, fixed in the test (F-01);
  - the soak passed every budget except draw submission p95: 4.492 ms against 4 ms (F-02);
  - the 68.16 ms interval of `b571bf0` did not recur (max 47.268 ms, PASS).
- The investigation also found F-03, a nondeterministic assertion in `tests/app/perf_spec.lua`.

Details and evidence: `docs/evidence/G3-native-macos.md` §7.

**Owner decisions (2026-12-06), after an independent review of `8e0e26c` (PASS).** Recorded in §B and `docs/plans/G3_PLAN.md` §18.16:
- F-01 fix approved;
- F-03: §B2 option A approved, implemented test-only in `2ad6f8f`;
- F-02: §B1 option A approved, the narrow exception exactly as written;
- G3 mandatory performance acceptance is evaluated at 60 Hz; the 120 Hz FAIL results stay recorded as FAIL;
- every other passing soak budget at `ae1c0da` and the native captures at `b571bf0` are accepted.

What remained (both done on 2026-12-06, see the status above):
1. the gate-only native validation in §A, at the HEAD named in the review request;
2. the consolidated manual playtest in §D (the remaining visual items, P3-1 and the art rulings), collected in the final checklist §C.

G3 cannot close without the owner's explicit approval, recorded here: **recorded 2026-12-06** (§C item 11).

## A. Remaining native validation: the gate only (about 15 minutes)

**Result (2026-12-06): PASS** at `52f3be807d41371ef700758488c11796be9c3043`, set `g3-r3-native-52f3be807d41-20261206-111840`, runner exit 0, failed steps 0. Busted 718 / 0 failures / 0 errors / 0 pending; lint 262 files, 0 warnings / 0 errors; smoke 13/13 from this execution; sim hashes `581f15d4`, `ac2a42a0`, `615951bb` unchanged; native Retina `dpi=2.00`, `mismatches=0`; injected keys `keys_ignored=7 overlay=off`; shader-check GL 28/28 and 4 fallbacks OK; render-check OK; hidpi-sim 8/8 (SIMULATED); isolation OK; 4 displays online; `luajit -v`: LuaJIT 2.1.1795119671 (owner-reported). Checksums 82/82, archive and provenance verified: `docs/evidence/G3-native-macos.md` §8.

Run it at the HEAD named in the review request (the F-03 decision, §B2 option A, is implemented there). This is the only remaining native command.

**What it covers:**
- **F-01:** the recorder memory spec inside the full suite, the context in which it failed;
- every regression test, including `perf_spec`;
- the changed acceptance tooling on the gate path:
  - `make check` with its build directory inside this execution's folder;
  - the smoke count from this execution's logs (`runs=13`);
  - the isolation seal;
- the injected-F3 regression run (`smoke-injected-keys`);
- smoke at three arenas and three sizes, post on and off;
- render-check, shader-check GL with its 4 fallbacks, validate, art-check and hidpi-sim (SIMULATED).

**What it does not repeat, and why:**
- **The soak and the perf runs.** `git diff ae1c0da..<HEAD>` touches only `tests/` and `docs/`, so the game code the soak measured at `ae1c0da` is unchanged. That soak also exercised every N2 diagnostic natively (§7.1 of the evidence).
- **The captures.** The rendering code is unchanged since `b571bf0`, where they ran natively.

**Setup: your normal multi-monitor setup.**
- No refresh-rate requirement: `G3_ACCEPT_EXPECT_HZ` applies only to the `perf` and `soak` steps.
- No AC power or Low Power Mode requirement: the runner checks those only for `perf` and `soak`.
- The gate passed natively at `b571bf0` with 4 displays online.

**Display-specific, and not a requirement:**
- The smoke windows open on the main display (the one with the menu bar). That display must fit 1280×720 points, as every display recorded at `b571bf0` does.
- Each `SMOKE` line reports that display's DPI. The built-in Retina display gives `dpi=2.00`, as at `b571bf0`. Another main display gives its own DPI. The smoke still checks every pixel, but the line is then not a new Retina DPI record.

Do not run a sandbox session meanwhile: the checkout is shared. Keys are ignored in the automated modes, but leave the keyboard alone anyway.

```sh
cd /Volumes/kjdisk/projects/eagle-defense
REVIEWED=<NEW_HEAD from the review request>
git fetch origin && git checkout g3/visual-slice && git pull --ff-only
git rev-parse HEAD            # must print the reviewed SHA
git status --porcelain        # must print nothing
luajit -v                     # record it: the LuaJIT busted runs (not recorded at ae1c0da)
caffeinate -dims /bin/bash tools/g3_native_acceptance.sh "$REVIEWED" gate; echo "runner exit=$?"
```

| Item | Expected in `native-evidence/g3-r3-native-<sha12>-<stamp>/SUMMARY.txt` |
|---|---|
| Gate | `step gate (make check): exit=0`; `gate/make-check.log` has `0 failures / 0 errors` and `make check exit=0` |
| F-01 | `tests/app/session_recorder_spec.lua` among the successes (no `Failure →` line) |
| Smoke count, this execution only | `gate: smoke runs reported by tools/smoke.sh: 13; logs of this execution: 13; with one SMOKE OK: 13; SMOKE FAIL: 0` and `step gate smoke count (this execution only): exit=0` |
| Injected F3 | `gate: injected keys: overlay=off keys_ignored=7`; every line of `gate/smoke-lines.txt` has `overlay=off`. `display=I/C` is diagnostic: with several displays, C is their number. |
| Shader check | `shader-check[gl]: SHADER-CHECK OK suite=all checks=28 problems=0 … Metal …` and the four `fallback-*` runs OK |
| hidpi-sim | `hidpi-sim: OK …` (SIMULATED HiDPI, not native DPI evidence) |
| Isolation | `isolation: OK (every file written by this execution …)` |
| End | `native-acceptance: every step exited 0` |

If the gate fails, send the folder name; no rerun without a decision.

`gate/make-check.log` also contains two `perf_spec diagnostic (not asserted, F-03)` lines, one per length: the JIT heap growth of the two JIT runs. They are diagnostics, not pass/fail, and not a measurement of the native F-01 figure.

No other native run is requested: no soak, perf run, capture, monitor disconnection or repeated memory test.

## B. Owner decisions

Claude grants no exception and changes no assertion that these decisions cover. Both decisions below were taken by the owner on 2026-12-06.

### B1. F-02: a narrow G3 exception for draw submission p95?

**Owner decision (2026-12-06): option A, the narrow exception exactly as documented.** The recorded text:

> G3 exception, owner, 2026-12-06: the measured draw-submission p95 of 4.492 ms (budget 4 ms) in native set `g3-r3-native-ae1c0daf36ce-20261205-154057` is accepted for G3 closure only. It covers this measurement and later G3 heads whose diff from `ae1c0da` touches no game code (`src/`, `config/`, `levels/`, `art/`, `assets/`, shaders). It does not cover any other budget, machine or mode, and it does not carry into G4. The global 4 ms budget, `src/app/perf.lua` and the recorded FAIL verdict stay unchanged. The next native soak that includes renderer changes is judged against 4 ms.

The soak verdict at `ae1c0da` stays `timing=FAIL`; the exception accepts it for G3 closure, it does not turn it into a pass.

The analysis presented for the decision:

**Measured (native, `ae1c0da`, set `…-20261205-154057`):**
- draw submission p95 **4.492 ms** against the 4 ms budget: 0.492 ms or 12.3 % over;
- p50 2.937 ms, max 6.901 ms;
- 600 s soak, 60 Hz, 2560×1440 at DPI 2, preset balanced, post on, Apple M3 Pro.

Every other budget of the same soak passed: update p95 0.293 ms, no dropped sim time, missed-vsync proxy 0.006 %, max interval 47.268 ms, structural OK. The same code measured 3.635 ms in the 600 s soak at `b571bf0`, and 3.53–3.76 ms in three 60 s runs at 60 Hz. The cause is not established (evidence §7.4).

| Option | Meaning |
|---|---|
| **A. Grant the narrow exception (recommended)** | Text to record: *"G3 exception, owner, <date>: the measured draw-submission p95 of 4.492 ms (budget 4 ms) in native set `g3-r3-native-ae1c0daf36ce-20261205-154057` is accepted for G3 closure only. It covers this measurement and later G3 heads whose diff from `ae1c0da` touches no game code (`src/`, `config/`, `levels/`, `art/`, `assets/`, shaders). It does not cover any other budget, machine or mode, and it does not carry into G4. The global 4 ms budget, `src/app/perf.lua` and the recorded FAIL verdict stay unchanged. The next native soak that includes renderer changes is judged against 4 ms."* |
| B. Refuse | G3 stays open on this budget. The next step would need its own authorisation: a measurement-only investigation (for example a CPU profile of a 60 s run at 60 Hz) and, if it finds a cause, a scoped renderer change. Both are outside the current Fast Track scope. |

Recommendation: **A**.
- The overrun is 0.49 ms at the p95, with no visible symptom in the same soak: 60.0 FPS, 0 dropped time, max interval within budget.
- The measured span did not change since `b571bf0`, where the same soak measured 3.635 ms, so the difference is within the run-to-run variation of this machine.
- Optimising without a cause would be speculative work, which the brief excludes.

### B2. F-03: the two JIT heap assertions in `tests/app/perf_spec.lua`?

**Owner decision (2026-12-06): option A. Implemented in `2ad6f8f` (test-only).**
- Removed: the two JIT heap-growth assertions (traces freed `< 1 KiB`, traces counted `< 32 KiB`).
- Unchanged: the interpreter retention assertion `< 1 KiB` at 36,000 and 72,000 samples; both positive controls at both lengths; the exact 200 / 300 KiB budget test; `perf.HEAP_GROWTH_MAX_KIB = 256`.
- The two JIT runs still execute at both lengths. They assert both sample counts and `problems = {}`, which includes the 256 KiB production budget. Their heap growth is written to stderr as a diagnostic.
- Sandbox: 40 of 40 isolated runs pass (was 31 of 40). Their diagnostics ranged −0.3 to 0.8 KiB with traces freed and 5.9 to 107.2 KiB with traces counted; the latter would have failed the removed `< 32 KiB` assertion. Evidence §7.3.

The analysis presented for the decision:

At unchanged `ae1c0da`, 9 of 40 isolated sandbox runs fail:
- the JIT assertion with traces freed (`< 1 KiB`): 22.3–66.9 KiB;
- the JIT assertion with traces counted (`< 32 KiB`): 32.5–108 KiB.

The sandbox full suite failed once (86.1 KiB). Natively it passed once. Both assertions measure LuaJIT compiler memory, not retained data (evidence §7.3). The independent review asked for them to be kept, so changing them is your call.

| Option | Meaning |
|---|---|
| **A. Same correction as F-01 (recommended)** | Retention stays asserted exactly in the interpreter: the unchanged `< 1 KiB`, both lengths. The positive controls and the 200 / 300 KiB budget-exactness test are unchanged. The two JIT runs keep their `problems = {}` and sample-count assertions; their heap growth is no longer asserted. One test-only commit, then §A at that HEAD. |
| B. Keep them unchanged | The native gate can fail spuriously. In the sandbox, 9 of 40 runs fail in isolation; the rate inside the full suite and natively is unknown. A failure there alone is reported as F-03, and there is no rerun without your decision. |
| C. Keep them with the C7 bound / 2 (128 KiB) | Not recommended. It is still compiler memory, and the sandbox maximum of 108 KiB leaves 20 KiB of margin. |

Recommendation: **A**. Retention detection is unchanged: the exact interpreter measurement and the three positive controls stay. Only two measurements of non-deterministic compiler memory stop being pass/fail.

## C. Consolidated final manual acceptance checklist (G3)

| # | Item | Where | Owner result |
|---|---|---|---|
| 1 | F-03 decision | §B2 | **A**, 2026-12-06 (implemented in `2ad6f8f`) |
| 2 | Native gate at the reviewed HEAD: runner exit 0, `make check exit=0`, 0 test failures, smoke 13/13 from this execution, injected keys `keys_ignored=7 overlay=off`, shader-check GL OK with 4 fallbacks, isolation OK; and the `luajit -v` output | §A | **PASS** at `52f3be8`, 2026-12-06: all items as listed; 718 / 0 / 0 / 0; LuaJIT 2.1.1795119671 |
| 3 | Evidence folder name and `.tar.gz` handed to Claude, to be recorded in `docs/evidence/` | §A | `g3-r3-native-52f3be807d41-20261206-111840` + `.tar.gz` (sha256 `e25c5ee7…c3b8`); 82/82 verified, recorded in evidence §8 and `native-sums/` |
| 4 | F-02 decision | §B1 | **A**, exception as written, 2026-12-06 |
| 5 | The rest of the `ae1c0da` soak accepted as recorded: max interval 47.268 ms, missed-vsync proxy 0.006 %, update p95 0.293 ms, 0 dropped, heap 75.2 KiB, draw calls ≤ 76, canvas switches ≤ 11, texture 9.38 MiB | evidence §7.1 | **Accepted**, 2026-12-06 |
| 6 | G3 timing judged at 60 Hz. The 120 Hz (ProMotion target) results at `b571bf0` remain FAIL on the missed-vsync proxy and the soak maximum (N2), not re-judged. | evidence §1, §6 | **60 Hz is the mandatory G3 acceptance rate**; 120 Hz FAILs stay recorded, 2026-12-06 |
| 7 | Captures at `b571bf0` accepted for G3: 60 Hz cinematic `mismatches=0`. The rendering code is unchanged since. | evidence §2 | **Accepted**, 2026-12-06 |
| 8 | Consolidated manual playtest, items D1–D8 | §D | **D1–D8 all PASS**, 2026-12-06 |
| 9 | P3-1: projectile contrast inside full-flash explosions, acceptable or the bounded bloom correction | §D item D6 | **Accepted as documented**; no shader correction, 2026-12-06 |
| 10 | Art approval: the R3 vertical slice, default preset (balanced proposed), outline never brightens, cinematic tuning | §D item D8 | **Approved**: R3 slice; balanced default; outline colours stay dark; cinematic 1.15 / 0.28; CRT optional, off by default; no further art changes, 2026-12-06 |
| 11 | G3 closure, recorded here; merge of PR #5 only on a separate, explicit authorisation | — | **Owner manual acceptance APPROVED 2026-12-06. G3 acceptance complete, pending merge** (no merge authorisation yet) |

Not covered by this checklist: gamepad (not a G3 item), and native fractional DPI (hidpi-sim is SIMULATED).

## D. Consolidated manual playtest (after the gate, about 15 minutes)

It replaces walking through §4 and §5 separately; it covers every item of both. Use your normal displays.

```sh
cd /Volumes/kjdisk/projects/eagle-defense
/Applications/love.app/Contents/MacOS/love . --arena=g3_showcase
```

Keys: **F6** cycles arenas (G2 terrain → G1 arena → G3 showcase), **1** lighting, **2** bloom, **3** CRT, **4** all post effects, **5** preset (subtle → balanced → cinematic), **F10** flash (full → reduced → off), **F4** integer/fit scaling. Play normally; drive and fire through the showcase explosions.

| # | Check (covers) | Pass / fail / note |
|---|---|---|
| D1 | Window on the built-in Retina display, then on an external 1080p or 1440p display: crisp pixels, no blur, not too dark (§4.1) | PASS |
| D2 | During combat: muzzle, impacts, explosions, shells and the HQ beacon light nearby terrain; bloom only around them; the HUD never glows or darkens (§4.2, §4.3) | PASS |
| D3 | Press **5** three times during an explosion: compare subtle / balanced / cinematic; note which should be the default (§4.4, §5) | PASS; balanced as default |
| D4 | During an explosion press **1**, **2**, **4** (on/off each): toggles act at once; with **4** off the game is complete and readable (§4.5) | PASS |
| D5 | **F10** to reduced, then off: no flash, light or bloom impulse comes back; then F10 back to full (§4.6) | PASS |
| D6 | **P3-1.** Flash full, bloom on: watch shells crossing full-flash explosions. Then F10 reduced and compare. The shell stays visible (sandbox: 5.28 : 1 at full flash, 7.36 : 1 reduced). Acceptable as documented, or ask for the bounded bloom correction (shader change, separate authorisation) (§4.8a) | PASS; accepted as documented, no correction |
| D7 | Drive into and fire from the forest: no light, glow or trail gives a tank or shell away; shells readable at forest edges and over every terrain (F6 through the arenas); **3** CRT on looks intentional, then off; gameplay feel unchanged (§4.7–4.10) | PASS; CRT optional, off by default |
| D8 | Art rulings: R3 vertical slice approved or change list; default preset; outline colours never brighten; cinematic bloom 1.15 / 0.28 (§5) | PASS; all approved, no art changes |

## A (earlier). Targeted native validation (N1/N2 tooling + the soak). RAN at `ae1c0da` on 2026-12-05; results in the status above.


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

Filled from the final native gate (§A) of 2026-12-06. The earlier full-matrix runs at `b571bf0` and `ae1c0da` are recorded in `docs/evidence/G3-native-macos.md` §1, §2 and §7.

| Field | Value |
|---|---|
| Date | 2026-12-06, 11:18:41 – 11:33:48 +0100 |
| Mac model / chip | MacBook Pro `Mac15,7`, Apple M3 Pro |
| macOS version | 27.2 (26B123) |
| Displays used and refresh rates (`env/displays.txt`; reported and measured rates in the perf reports) | 4 online; smoke on display 1 of 4, the built-in 3456 × 2234 Retina (`dpi=2.00`). No perf run in the gate, so no refresh rate is judged. |
| Low Power Mode off, on power (`env/machine.txt`) | Low Power Mode 0, AC power (not required for the gate) |
| LÖVE version (`love --version`, 11.5 expected) | LÖVE 11.5 (Mysterious Mysteries), `/Applications/love.app` |
| Renderer (from the SMOKE / SHADER-CHECK / PERF lines) | `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro` |
| Commit SHA: the reviewed HEAD (first lines of `SUMMARY.txt`; the runner refuses any other) | `52f3be807d41371ef700758488c11796be9c3043`, worktree clean |
| Evidence folder (`native-evidence/g3-r3-native-…`) | `native-evidence/g3-r3-native-52f3be807d41-20261206-111840/` (+ `.tar.gz`) |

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

*The two tables below belong to the full §1–3 matrix, which ran at `b571bf0` and `ae1c0da`; its results are recorded in `docs/evidence/G3-native-macos.md` §1, §2 and §7, and are not copied here. The final gate's results are in §A.*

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
| 1 | Showcase at 3× (1080p) and 4× (1440p) and on the built-in Retina display, shader-on: crisp pixel art, no blur, not too dark | PASS (D1) |
| 2 | Lighting visibly lights nearby terrain during combat (muzzle, impacts, explosions, projectiles, the HQ beacon) while everything stays readable | PASS (D2) |
| 3 | Bloom is restrained and only around projectiles, flashes, explosions and the beacon; the HUD never glows or darkens | PASS (D2) |
| 4 | Presets subtle / balanced / cinematic compared; balanced proposed as the default | PASS; balanced approved as default (D3) |
| 5 | Toggles 1–5 work during an active explosion; post off (4) is a complete, readable game | PASS (D4) |
| 6 | Flash reduced / off also removes light and bloom impulses (no flash comes back through the lighting) | PASS (D5) |
| 7 | Forest: no light, glow or trail gives away a tank or shell inside the forest | PASS (D7) |
| 8 | Projectiles stay readable through explosions, at forest edges and over every terrain | PASS (D7) |
| 8a | **Known limitation (R3 review P3-1).** A shell right inside a full-flash explosion with bloom on reaches 5.28 : 1 core/outline contrast (sandbox; 7.36 : 1 with flash reduced, 7.53 : 1 with flash off). This case is outside the C1 gate, which measures the shell against the terrain under it, and the shell is never obscured (occlusion streak 0). Look at it in the showcase: run `/Applications/love.app/Contents/MacOS/love . --arena=g3_showcase` (F6), watch shells crossing the explosions, then press F10 for flash reduced. Acceptable / not acceptable. If not acceptable, see the bounded bloom correction in `docs/evidence/G3-R3.md`. | **Acceptable**: accepted as documented, no shader correction (D6, 2026-12-06) |
| 9 | CRT on (3) looks intentional and optional; off by default | PASS; optional, off by default (D7) |
| 10 | Gameplay feel unchanged (no extra playtest needed unless something feels different) | PASS (D7) |

## 5. Owner art approval (G3_PLAN §11.3)

| Decision | Owner ruling |
|---|---|
| R3 visual vertical slice | **approved** 2026-12-06; no change list |
| Default lighting preset (proposed: balanced) | **balanced** approved 2026-12-06 |
| Outline colours never brighten under light (R3 implementation decision, `docs/shaders/CONTRACTS.md` §7) | **approved**: outline colours stay dark, 2026-12-06 |
| Cinematic preset tuning (bloom 1.15 / 0.28 to meet C1) | **approved** 2026-12-06 |
| Native performance within budget (every `PERF` line `OK`; a `timing=FAIL` or `INCOMPLETE` line is not acceptance). At `ae1c0da` only draw submission p95 fails: **owner exception granted 2026-12-06**, §B1 (judged at 60 Hz) | decided |
| Projectile contrast inside full-flash explosions (P3-1): accept as documented, or ask for the bounded bloom correction | **accepted as documented**, no shader correction, 2026-12-06 |
