# G4 — native macOS acceptance (enemies and HQ defense)

Fill this in on the owner's MacBook Pro (Apple M3 Pro), in **one session** at the reviewed HEAD (G4_PLAN §15.9). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) does **not** count here: it proves structure (rules, determinism, coverage, passes, draw calls) but never native rendering, GPU timing, frame pacing or controller behaviour. Plan: `docs/plans/G4_PLAN.md` §15 (contract) and §16 (as built); sandbox evidence: `docs/evidence/G4.md`.

**Status:** first native run at `f44dd22` (2026-12-08): gate **accepted**; soak **FAIL / SETUP INVALID** (120 Hz display; draw calls max 102). Fixed in the native findings pass (G4_PLAN §18: N1 setup preflight, N2 stamp atlas). Two soak attempts at `59a1c8c` (2026-12-09 09:44 and 09:50) stopped at the preflight: **SETUP INVALID: reported 120 Hz (expected 60)**, as the rule then required; the measured soak was not run. Those verdicts stand. **Owner decision 2026-12-09 (G4_PLAN §19): refresh-rate independence.** The 60 Hz requirement is removed: the soak runs at the display's own refresh rate with every monitor connected. Next: **one** final native soak in the normal workstation configuration (§A).

**Final native soak, 2026-12-09, at `321aea6` (set `g4-native-321aea6b854c-20261209-134736`; G4_PLAN §20, `docs/evidence/G4.md` § Final native soak):** runner **exit 1**; `PERF FAIL structural=OK problems=0 timing=FAIL` (missed-vsync proxy 1.017 % > 0.1 %, longest interval 80.772 ms > 50 ms, 31 of the 32 longest present-dominated) and **SETUP INVALID** (preflight on display 1 at physical 2560 × 1440 @ 2, soak on display 4 at physical 1280 × 720 @ 1). These verdicts stand. The owner accepted the structural, simulation and workload results (36,000 ticks, 0 dropped, draw calls max 81, heap 97.7 KiB) and granted the narrow **G4-only exception D-R1** for the recorded presentation timing failures and the missing 1440p proof; no budget is lowered and no 1440p soak is claimed. Final 1440p performance validation and a frame-pacing investigation remain required before release. **No further native soak or gate for G4.** **Owner manual gameplay acceptance: APPROVED 2026-12-09 at `992f9e5` (§B results, §C sign-off).** Only the merge authorisation remains, and it must be separate and explicit.

## A. Automated part: the final soak (about 12 minutes)

Preconditions: AC power, Low Power Mode off, a clean checkout of the reviewed HEAD, LÖVE 11.5 in `/Applications`. **The normal workstation configuration:** all four monitors connected, every display at its native refresh rate (the built-in ProMotion display at its default), no display setting changed for the test. The window opens on the main display (the one with the menu bar), whatever its refresh rate.

```sh
git fetch origin && git checkout g4/enemies-hq && git pull --ff-only
/bin/bash tools/g4_native_acceptance.sh <REVIEWED_HEAD_SHA> soak
```

Only the `soak` step is required (owner decision 2026-12-09): the native gate was accepted at `f44dd22` and the simulation has not changed since (G4_PLAN §19.4). Do not set `G4_ACCEPT_EXPECT_HZ` (it would make any other refresh rate SETUP INVALID; it is for targeted checks only).

The runner's steps (`all` runs both):
1. **gate**: `make check` in its own build directory (22.5 minutes in the sandbox under software GL; the G3 native gate took about 15): fmt-check, lint, the full busted suite (including the G4 fuzz gate tier), level validation and the smoke at every size: G1, G2, G3 and the new `stage01` target, post on and off, plus the injected-keys run. The G1–G3 smoke hashes must stay `581f15d4`, `ac2a42a0` and `615951bb`; the stage pin is `f6f0f0c0`.
2. **soak**: first a **setup preflight** (native findings N1, about 20 s): a 5 s soak with the soak's own arguments. Its report shows the refresh rate the window's display reports, the rate it actually presents at and the pacing class, the physical pixels, post and vsync; anything other than physical 2560 × 1440, post on with Balanced and vsync on stops the runner with **SETUP INVALID** before the measured soak (exit 1, `step setup preflight: exit=3`): fix the setup and run `... tools/g4_native_acceptance.sh <SHA> soak` again. The refresh rate is reported, never rejected. Then the measured soak `love . --soak=600 --stage=2 --players=2 --window=1280x720 --vsync=on --post=on --preset=balanced`, the real stage 02 in 2P (6-enemy cap) driven by the stage bot, with benchmark-only restarts; its own report is checked the same way afterwards.

**Required setup (G4 review):** the soak counts only at a **physical 2560 × 1440** window with post-processing on (lights and bloom) and the **Balanced** preset, vsync on. `1280x720` is in points: a Retina display at 2× makes it 2560 × 1440 physical. The runner reads the report's physical `window:` line and marks any other size (or post off, another preset, vsync off) **SETUP INVALID** (exit 3); such a run does not count. On a display at 1× scale set `G4_ACCEPT_WINDOW=2560x1440`.

Evidence goes to `native-evidence/g4-native-<sha12>-<stamp>/` (SUMMARY.txt, SHA256SUMS, .tar.gz). Send the archive or the SUMMARY.txt.

**Pass criteria (soak):** the summary's `setup:` line says `physical 2560x1440 (required 2560x1440); post lights=on,bloom=on,preset=balanced,…; vsync on`, and the PERF line says `structural=OK` (this includes the C6 coverage: terminal ticks ≤ 1 %, the cap of 6 reached, kills, armor hits, terrain destruction and spawns all present) and `timing=OK`: update p95 ≤ 2 ms (over the frames that ran a simulation tick), draw submission p95 ≤ 4 ms, draw calls ≤ 100, canvas switches ≤ 12, Lua heap growth ≤ 256 KiB, no dropped simulation time, the missed-vsync proxy ≤ 0.1 % of presented frames (against the display's own refresh interval) and no frame interval above 50 ms. The report's `pacing:` line must say `fixed refresh: presenting at the display's N Hz` (the rate the display reports, within 5 %); `variable or unmatched refresh` is never a pass (INCOMPLETE), because LÖVE 11.5 cannot tell variable refresh from frames not held at the display rate. `sim_ticks` must show about 60 Hz whatever the refresh rate. The G3 F-02 exception does **not** apply to G4.

**On a budget failure:** do not rerun. The runner reports it (`PERF FAIL ... timing=FAIL`); report the SUMMARY and stop for a bounded owner decision (G4 authorization: no blind reruns, no silent exceptions; prepared options in G4_PLAN §19.5). The report's `sample_started:` line gives the wall-clock start of the sample, so each `long_interval_NN` (`elapsed_s`) can be matched with the system's logs if wanted.

## B. Manual playtest: stages 01 and 02 in 1P and 2P (about 20–30 minutes)

Controls: P1 **WASD** + **Space**; P2 **arrow keys** + **Right Ctrl** (or numpad Enter). **R** restarts after a result; **F2** restarts at any time; **F6** switches stage 01 ↔ 02 (same player count); **F7** cycles the players' upgrade level (0–3; it restarts the stage); **F8** saves a recording (please save one if anything looks wrong, and note the file name); **Esc** (or P) quits (there is no pause screen yet).

Run each from the repo root:

```sh
love . --stage=1                 # B1, B2
love . --stage=1 --players=2     # B3
love . --stage=2                 # B4
love . --stage=2 --players=2     # B5
```

| # | Check | Expected | Result |
|---|---|---|---|
| B1 | Stage 01, 1P: first seconds | The HUD shows `STAGE 01` and "OPENING GATE" and the enemy plate (reserve 20 → 19 at tick 1). A spawn marker appears at the **center** top spawn; the first enemy appears about 1 s later; the next markers rotate **center → right → left**. At most **4** enemies on the field. | **PASS** (owner, 2026-12-09) |
| B2 | Stage 01, 1P: play to a result | Enemies wander with a bias toward the HQ, fire, and break brick. Destroying an enemy plays the explosion where it was; the destroyed counter rises. Let an enemy shot (or your own) reach the HQ: the HQ switches to its destroyed look, its beacon goes out, the explosion plays, and `HQ DESTROYED` / `PRESS R TO RESTART` appears; the field freezes. **R** restarts. | **PASS** (owner, 2026-12-09) |
| B3 | Stage 01, 2P: clear the stage | Both players drive and fire independently; at most **6** enemies on the field. After the 20th enemy is destroyed, `STAGE CLEAR` appears about 3 s later. A hit player reappears at its spawn about 1 s later (unlimited respawns in G4). | **PASS** (owner, 2026-12-09) |
| B4 | Stage 02, 1P: archetypes | Fast **Wasp** enemies move visibly faster; **Hammer** shots are fast, use the power projectile look, and do **not** break steel; **Bastion** takes 4 hits, flashing and changing its armor look on each hit. Enemy shots that reach another enemy vanish without damage. Ice, water, forest (enemies and their explosions hide under the canopy) behave as in G2/G3. | **PASS** (owner, 2026-12-09) |
| B5 | Stage 02, 2P: busy field | Six enemies, both players, many explosions: no hitch, no visual glitch, readable HUD. | **PASS** (owner, 2026-12-09) |
| B6 | Balance (owner judgement, not pass/fail) | Note whether stage 01 in 1P feels winnable, the enemy speed and fire rate, the spawn pace and the respawn delay. All are UNV initial values; the deterministic test bot wins stage 01 1P in 0 of 8 seeds (2P: 6 of 8), which may mean 1P is too hard for a human or only that the bot is weak. Give exact values if you want any changed. | **APPROVED** (owner, 2026-12-09): difficulty and balance appropriate; no tuning changes |
| B7 | Gamepad (if available) | P1/P2 move and fire on a controller exactly as on the keyboard. | **NOT TESTED** (optional; owner, 2026-12-09) |
| B8 | 1P recording with P2 keys (G4 review P2-1) | In `love . --stage=1` hold the arrow keys and press Right Ctrl for a few seconds while playing P1, then press **F8**: the HUD shows `REPLAY SAVED`, no P2 tank appears and nothing reacts to P2 keys. Note the file name (`stage01-…`); it must replay (the sandbox proves this automatically). | **PASS** (owner, 2026-12-09): F8 recording in 1P with P2 input |

## C. Owner sign-off

- Automated part (A): **FAIL / SETUP INVALID as recorded, closed by the owner's G4-only exception D-R1 (2026-12-09)**; set `g4-native-321aea6b854c-20261209-134736`; 120 Hz reported and measured, `pacing: fixed refresh`; soak on display 4 at physical 1280 × 720 @ 1 (not a 1440p acceptance).
- Playtest (B1–B8), reviewed HEAD `992f9e5b326a5acd2ed01ab42561d09de8e8c701` (Draft PR #6): B1 PASS, B2 PASS, B3 PASS, B4 PASS, B5 PASS, B6 APPROVED, B7 NOT TESTED (optional gamepad), B8 PASS. Notes: none.
- Tuning changes requested (exact values, if any): **none**.
- Owner acceptance: **APPROVED**, 2026-12-09 (manual gameplay acceptance). All original native verdicts above stand unchanged (FAIL / SETUP INVALID, closed only by the G4-only exception D-R1). The open pre-release risks stay open: 1440p performance validation, frame pacing, N3, restart hitch (D-R3), interpolation (D-R4); see G4_PLAN §20.3.

Merge only on a separate, explicit owner authorisation. G5 is not started.
