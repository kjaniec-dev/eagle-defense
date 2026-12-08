# G4 — native macOS acceptance (enemies and HQ defense)

Fill this in on the owner's MacBook Pro (Apple M3 Pro), in **one session** at the reviewed HEAD (G4_PLAN §15.9). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) does **not** count here: it proves structure (rules, determinism, coverage, passes, draw calls) but never native rendering, GPU timing, frame pacing or controller behaviour. Plan: `docs/plans/G4_PLAN.md` §15 (contract) and §16 (as built); sandbox evidence: `docs/evidence/G4.md`.

**Status:** first native run at `f44dd22` (2026-12-08): gate **accepted**; soak **FAIL / SETUP INVALID** (120 Hz display; draw calls max 102). Fixed in the native findings pass (G4_PLAN §18: N1 setup preflight, N2 stamp atlas). Next: the native regression checks and one 600 s soak at an actual 60 Hz, at the HEAD named by the owner's final decision.

## A. Automated part: gate and 60 Hz soak (about 30–40 minutes)

Preconditions: AC power, Low Power Mode off, a clean checkout of the reviewed HEAD, LÖVE 11.5 in `/Applications`, and the display the game window opens on running at **60 Hz**. The window opens on the **main display** (the one with the menu bar). On a MacBook Pro the built-in ProMotion display runs at 120 Hz by default, so either set it to 60 Hz (System Settings → Displays → built-in display → Refresh Rate: 60 Hertz) or make a 60 Hz external display the main display (System Settings → Displays → Arrange…, drag the menu bar). The first G4 native run (`f44dd22`, 2026-12-08) opened on the built-in display at 120 Hz with four displays connected and was SETUP INVALID.

```sh
git fetch origin && git checkout g4/enemies-hq && git pull --ff-only
G4_ACCEPT_EXPECT_HZ=60 /bin/bash tools/g4_native_acceptance.sh <REVIEWED_HEAD_SHA>
```

It runs:
1. **gate**: `make check` in its own build directory (22.5 minutes in the sandbox under software GL; the G3 native gate took about 15): fmt-check, lint, the full busted suite (including the G4 fuzz gate tier), level validation and the smoke at every size: G1, G2, G3 and the new `stage01` target, post on and off, plus the injected-keys run. The G1–G3 smoke hashes must stay `581f15d4`, `ac2a42a0` and `615951bb`; the stage pin is `f6f0f0c0`.
2. **soak**: first a **setup preflight** (native findings N1, about 20 s): a 5 s soak with the soak's own arguments. Its report shows the refresh rate the window's display reports and the rate it actually presents at, the physical pixels, post and vsync; anything other than 60 Hz (`G4_ACCEPT_EXPECT_HZ`, default 60 on macOS), physical 2560 × 1440, post on with Balanced and vsync on stops the runner with **SETUP INVALID** before the measured soak (exit 1, `step setup preflight: exit=3`): fix the setup and run `... tools/g4_native_acceptance.sh <SHA> soak` again. Then the measured soak `love . --soak=600 --stage=2 --players=2 --window=1280x720 --vsync=on --post=on --preset=balanced`, the real stage 02 in 2P (6-enemy cap) driven by the stage bot, with benchmark-only restarts; its own report is checked the same way afterwards.

**Required setup (G4 review):** the soak counts only at a **physical 2560 × 1440** window with post-processing on (lights and bloom) and the **Balanced** preset, vsync on. `1280x720` is in points: a Retina display at 2× makes it 2560 × 1440 physical. The runner reads the report's physical `window:` line and marks any other size (or post off, another preset, vsync off) **SETUP INVALID** (exit 3); such a run does not count. On a display at 1× scale set `G4_ACCEPT_WINDOW=2560x1440`.

Evidence goes to `native-evidence/g4-native-<sha12>-<stamp>/` (SUMMARY.txt, SHA256SUMS, .tar.gz). Send the archive or the SUMMARY.txt.

**Pass criteria (soak):** the summary's `setup:` line says `physical 2560x1440 (required 2560x1440); post lights=on,bloom=on,preset=balanced,…; vsync on`, and the PERF line says `structural=OK` (this includes the C6 coverage: terminal ticks ≤ 1 %, the cap of 6 reached, kills, armor hits, terrain destruction and spawns all present) and `timing=OK`: update p95 ≤ 2 ms, draw submission p95 ≤ 4 ms, draw calls ≤ 100, canvas switches ≤ 12, no dropped simulation time, and a present rate within 5 % of 60 Hz. The G3 F-02 exception does **not** apply to G4.

**On a budget failure:** do not rerun. The runner reports it (`PERF FAIL ... timing=FAIL`); report the SUMMARY and stop for a bounded owner decision (G4 authorization: no blind reruns, no silent exceptions).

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
| B1 | Stage 01, 1P: first seconds | The HUD shows `STAGE 01` and "OPENING GATE" and the enemy plate (reserve 20 → 19 at tick 1). A spawn marker appears at the **center** top spawn; the first enemy appears about 1 s later; the next markers rotate **center → right → left**. At most **4** enemies on the field. | |
| B2 | Stage 01, 1P: play to a result | Enemies wander with a bias toward the HQ, fire, and break brick. Destroying an enemy plays the explosion where it was; the destroyed counter rises. Let an enemy shot (or your own) reach the HQ: the HQ switches to its destroyed look, its beacon goes out, the explosion plays, and `HQ DESTROYED` / `PRESS R TO RESTART` appears; the field freezes. **R** restarts. | |
| B3 | Stage 01, 2P: clear the stage | Both players drive and fire independently; at most **6** enemies on the field. After the 20th enemy is destroyed, `STAGE CLEAR` appears about 3 s later. A hit player reappears at its spawn about 1 s later (unlimited respawns in G4). | |
| B4 | Stage 02, 1P: archetypes | Fast **Wasp** enemies move visibly faster; **Hammer** shots are fast, use the power projectile look, and do **not** break steel; **Bastion** takes 4 hits, flashing and changing its armor look on each hit. Enemy shots that reach another enemy vanish without damage. Ice, water, forest (enemies and their explosions hide under the canopy) behave as in G2/G3. | |
| B5 | Stage 02, 2P: busy field | Six enemies, both players, many explosions: no hitch, no visual glitch, readable HUD. | |
| B6 | Balance (owner judgement, not pass/fail) | Note whether stage 01 in 1P feels winnable, the enemy speed and fire rate, the spawn pace and the respawn delay. All are UNV initial values; the deterministic test bot wins stage 01 1P in 0 of 8 seeds (2P: 6 of 8), which may mean 1P is too hard for a human or only that the bot is weak. Give exact values if you want any changed. | |
| B7 | Gamepad (if available) | P1/P2 move and fire on a controller exactly as on the keyboard. | |
| B8 | 1P recording with P2 keys (G4 review P2-1) | In `love . --stage=1` hold the arrow keys and press Right Ctrl for a few seconds while playing P1, then press **F8**: the HUD shows `REPLAY SAVED`, no P2 tank appears and nothing reacts to P2 keys. Note the file name (`stage01-…`); it must replay (the sandbox proves this automatically). | |

## C. Owner sign-off

- Automated part (A): PASS / FAIL, set `g4-native-…`:
- Playtest (B1–B8):
- Tuning changes requested (exact values, if any):
- Owner acceptance: APPROVED / NOT APPROVED, date:

Merge only on a separate, explicit owner authorisation. G5 is not started.
