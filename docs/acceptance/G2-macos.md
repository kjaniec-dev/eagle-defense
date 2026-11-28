# G2 — native macOS acceptance (terrain, destruction, ice)

Fill this in on a real Mac. Sandbox evidence (Linux, Xvfb, software GL) does **not** count here. Plan: `docs/plans/G2_PLAN.md` §16 and §19. The owner's native acceptance **includes** the brick-destruction feel and the ice-slide tuning. The brick strip was signed off as **4 × 2, TUNED (owner, 2026-11-28)** after native manual playtesting, and the ice slide as **192 u, TUNED (owner, 2026-11-28)** (§3).

**Status: PASS** (owner, 2026-11-28). Native automated acceptance PASS (§1); native manual acceptance **9/9 PASS** as reported by the owner (§2); independent technical review PASS. The owner authorized the G2 closure and the merge of PR #4. Native artifacts: `docs/evidence/G2-native-macos.md`.

## Environment

| Field | Value |
|---|---|
| Date | 2026-11-28 (`make check` 18:34–18:35 local time) |
| Mac model / chip | MacBook Pro, Apple M3 Pro |
| macOS version | not reported (the SMOKE lines say `os=OS X`) |
| Display / refresh rate | Retina, DPI 2.00 (from the SMOKE lines); refresh rate not reported |
| LÖVE version (`love --version`) | not reported; renderer `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro` |
| Commit SHA (`git rev-parse HEAD`) | `d61a3704e80f9c9782c7d535203233aa09e9d474`, the reviewed HEAD. The log does not print it; the shared working tree's reflog shows HEAD at `d61a370` from 15:24 with no later move, and a clean tree (see the evidence folder's `README.txt`) |

## 1. Automated gate (Terminal, repo root)

```sh
git fetch origin && git checkout g2/battlefield && git pull --ff-only
git rev-parse HEAD
make check 2>&1 | tee build/native-check.log; echo "make check exit=${PIPESTATUS[0]}"
grep -E '^SMOKE (OK|FAIL)' build/smoke*.log | sed 's/ out=.*//'
grep -E '^(CASE|hidpi-sim:)' build/native-check.log
```

Expected:
- `make check exit=0`, with the golden replays (G1 and G2) matching natively in `make test`.
- 6 × `SMOKE OK`, at 800x600, 1024x640 and 1280x720, with `problems=none`:
  - 3 × `p1=1408,2688 p2=1664,2652 hash=581f15d4 arena=g1_arena` (the G1 smoke, unchanged);
  - 3 × `p1=512,2688 p2=2304,3072 hash=ac2a42a0 arena=g2_terrain` (the terrain smoke, updated for the 4 × 2 brick strip; it was `4b7aaef1` at 2 × 1).
- `hidpi-sim: OK` with 8 × `CASE … PASS`. If its 1366×768 window does not fit, run `HIDPI_SIM_INTEGER_SIZE=1280x720 make hidpi-sim`.

| Check | Result |
|---|---|
| `make check` exit code | **0** (`make check exit=0`, captured) |
| Fmt / lint / shellcheck | PASS; lint 0 warnings / 0 errors in 163 files; shellcheck OK |
| Busted (successes / failures) | **430 / 0** (0 errors, 0 pending); the G1 and G2 golden replays match natively |
| Validate | boundaries OK (18 pure files), assets OK (2 files), DPI OK (33 files), levels OK (1 file) |
| Smoke G1 × 3 (hash `581f15d4`) | **PASS**: `p1=1408,2688 p2=1664,2652 hash=581f15d4` at 800x600, 1024x640, 1280x720 (physical 2×), mismatches 0, letterbox_bad 0, `problems=none` |
| Smoke terrain × 3 (hash `ac2a42a0`) | **PASS**: `p1=512,2688 p2=2304,3072 hash=ac2a42a0` at the same sizes, mismatches 0, letterbox_bad 0, `problems=none` |
| hidpi-sim 8/8 | **PASS** 8/8 (integer window 1280x720, fit 900x600). SIMULATED resource DPI on a real DPI-2 window, **not** native fractional-DPI testing |

## 2. Manual checks (`love .`, the terrain arena opens by default)

F6 switches to the G1 arena and back. F7 sets the players' level (shown on the HUD as `LEVEL n (F7)`).

| # | Check | Pass / fail / notes |
|---|---|---|
| 1 | **Brick (TUNED 4 × 2, owner 2026-11-28).** P2 (arrows + Right Ctrl) starts touching its 1-tile wall: each shot digs 4 cells wide × 2 cells deep, so a muzzle impact and one short shot open a tank-wide passage, and P2 drives through. Confirm that the committed build feels as in the playtest (F5 still offers 2 / 1 for comparison; any F5 change marks recordings `debug_tuned`). |**PASS** (owner) |
| 2 | **Steel.** Normal shots are absorbed by the steel band at the top right. F7 to `LEVEL 3`: each shot still breaks only 1 tile × ½ tile of steel (the steel strip stays 2 cells; it does not follow the wider brick strip), and later shots break the brick behind it. The X block (rows 6–7) never breaks, at any level. |**PASS** (owner). The owner first reported steel as not breaking, then withdrew it as a false negative; steel destruction at `LEVEL 3` passed. The F8 recordings below destroy 48 steel cells each |
| 3 | **Water.** Tanks cannot enter the channel; they pass the 1-tile gap. Bullets cross water (the turret lane, and shots fired up over the channel). |**PASS** (owner) |
| 4 | **Forest.** Tanks and bullets in the forest patches are fully hidden; tanks drive through. |**PASS** (owner) |
| 5 | **Ice feel.** P1 (WASD) drives up onto the ice and releases: it slides **192 u = ¾ tile** (UNV). Turning or reversing on the ice also slides; pressing the slide direction cancels it. Slides stop at the steel above and the water on the right, and end on leaving the ice. Sign off `ice_slide_distance` as `TUNED (owner, date)`, or ask for a change (try values with F5, step 8 u). |**PASS** (owner); `ice_slide_distance` signed off as `TUNED (owner, 2026-11-28)` (§3) |
| 6 | **Smoothness.** Motion stays smooth at 60 Hz while terrain is being destroyed (F3 shows FPS and frame time). |**PASS** (owner) |
| 7 | **Replays.** In the terrain arena at `LEVEL 3`, press F8 several times during play (`REPLAY SAVED`). Copy the saved files from the LÖVE save directory (`replays/`) for the evidence; they must replay identically (`tests/sim` runner; the sandbox can verify them). |**PASS** (owner); the two recordings were verified in the sandbox (below) |

## 3. Owner decisions recorded here

| Item | Decision |
|---|---|
| `brick_strip_cells` × `brick_strip_depth` (proposed 2 × 1, UNV) | **4 × 2, TUNED (owner, 2026-11-28)**, approved after native manual playtesting. The steel strip stays a fixed 2 cells (steel destruction unchanged). Implemented in `eeac1f5`. |
| `ice_slide_distance` (default 192 u, UNV) | **192 u (¾ tile), TUNED (owner, 2026-11-28)**, signed off after native play. Only the provenance tag changed: tuning id `949c2b01`, the eight golden fixtures and both smoke hashes are unchanged |
| Anything else to change before merge | Nothing. The owner authorized the G2 closure and the merge of PR #4; no further playtest is required while gameplay and presentation are unchanged |

## 4. Manual result and F8 recordings

The owner reports the native manual acceptance as **9/9 PASS** (all items, including steel destruction after the owner withdrew the initial false-negative report). The per-row results in §2 are owner-reported.

**F8 recordings (row 7), verified in the sandbox (not native).** The owner delivered two recordings, `arena-20261128-150914-t2575.lua` and `arena-20261128-150915-t2617.lua` (terrain arena, `LEVEL 3`, `arena_id 8b30c45c`). Both were saved at 15:09, during the brick playtest and before the tuning commit `eeac1f5`, with the F5 editor active (`debug_tuned = true`, tuning id `0eb75191`). The only F5 tuning that gives that id is the committed values with brick 4 × 2, ice 192, `bullet_size` 34 and `fast_bullet_level` 3 (search over the F5-reachable space). With that tuning `replay.verify` passes for both recordings, with every checkpoint and the every-tick invariants, on the recording-time code (`a57a5e0`) and on the reviewed HEAD `d61a370`: t2575 43 checkpoints, final `bd6e4fbc`; t2617 44 checkpoints, final `06d79b37`. Each destroys 48 brick and 48 steel cells. These are not recordings under the committed tuning `949c2b01`; native determinism under the committed tuning is shown by the golden replays in the native `make test` and by both smoke hashes. Files, scripts, logs and checksums: `docs/evidence/G2-native-macos.md`.
