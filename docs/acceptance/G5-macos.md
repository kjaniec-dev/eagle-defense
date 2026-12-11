# G5 — native macOS acceptance (progression and power-ups)

One gameplay session, about 20 minutes, at the reviewed HEAD (G5_PLAN §11). Run it on your normal hardware configuration, exactly as it is: **do not change any display setting, resolution, refresh rate or monitor setup, and do not disconnect anything** (`docs/HARDWARE_INDEPENDENCE.md`). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) proves structure, determinism and draw-call counts; it never proves native rendering, timing or feel, and that is what this session judges. Plan: `docs/plans/G5_PLAN.md` §5 (contracts), §8.7 (art review), §9 (restart), §11 (this session). Sandbox evidence: `docs/evidence/G5.md`.

Not part of this session (do not add): a native soak or any repeated gate, a 1440p run, gamepad testing (G6), any display change. If you want an optional 60-second performance preflight at the end, it is `love . --perf=3600 --stage=2 --players=2 --rules=2` (the runner is unchanged; the benchmark default stays the frozen rules-1 workload). Budgets are unchanged and there is no waiver: draw calls <= 100, canvas switches <= 12, draw submission p95 <= 4 ms.

## Setup

```sh
git fetch origin && git checkout g5/progression-powerups && git pull --ff-only
love .   # LÖVE 11.5; every run below starts from the repo root
```

Observed display facts (record what you see; nothing here is a precondition and nothing is rejected because of it):

| Fact | Observed |
|---|---|
| Display the window opened on (name) | |
| Refresh rate the display reports (Hz), VRR / ProMotion on or off | |
| Window logical size, backing scale (1x / 2x) | |
| Number of displays connected | |
| LÖVE version, macOS version | |

## Controls

P1 **WASD** + **Space**; P2 **arrow keys** + **Right Ctrl** (or keypad Enter). On the tally: the **fire** key of a player that is not out, or **Enter**, continues (after about 1.5 s). **R** restarts after `GAME OVER` or `CAMPAIGN COMPLETE` (a new session with fresh lives). **F2** retries the current stage from its entry state. **F6** starts a fresh session at the next stage. **F7** cycles the fresh-session start level 0 > 1 > 2 > 3 and restarts. **F8** saves a recording of the current stage (`REPLAY SAVED` on the HUD; the file is in the LÖVE save directory, `replays/`). **F10** cycles the flash mode: full > reduced > off (or start with `--flash=full|reduced|off`). **F11** or Alt+Enter toggles fullscreen, **Esc** quits. Press **F9** to hide the debug strip if it is in the way.

## Checks

Fill in the Result column: PASS, FAIL (say what you saw) or NOT TESTED. Anything that looks wrong: press **F8** and note the file name.

| # | Check | How | Expected | Result |
|---|---|---|---|---|
| 1a | Lives, hit and respawn | `love . --stage=1 --players=2` ; let an enemy shot hit one player | The HUD life count drops by one. The player reappears at its spawn about 1 s later, with a shimmering shield ring for about 3 s, and its upgrade level is back at 0 (star count on the HUD). Enemy shots absorbed by the ring do nothing. | |
| 1b | Game over (1P) | `love . --stage=1 --lives=1` ; get hit once | `GAME OVER` with its reason and your final score, no respawn. **R** starts a new session with 3 lives, score 0. | |
| 1c | One player out (2P) | `love . --stage=1 --players=2 --lives=1` ; lose one player only | That player's panel shows `OUT`; the other keeps playing and the stage continues. Both out: `GAME OVER`. | |
| 2 | Scoring and the extra life | `love . --stage=1 --score=19800` ; destroy enemies of each kind you can reach (stage 02 has the fast, power and armor kinds); take a power-up | Kills add 100 / 200 / 300 / 400 by kind, a power-up 500. The HUD score (six digits) updates at once. Crossing 20,000 adds one life. | |
| 3a | Carriers and the first set | `love . --stage=1 --powerups=helmet,shovel,clock` ; the 4th, 11th and 18th enemies are carriers | A carrier flashes red/white and is easy to tell apart. Destroying it with your bullet drops a power-up on the field (readable, above forests, pulsing). **Helmet**: a shield ring for about 10 s with a HUD bar. **Shovel**: the base walls turn to steel for about 20 s; in the last 3 s the walls blink between steel and brick; afterwards they are fresh brick. **Clock**: enemies stop and show a cold tint for about 10 s, shots in flight keep going, spawning continues. | |
| 3b | The second set, 2P | `love . --stage=1 --players=2 --powerups=grenade,star,tank` | **Grenade**: every enemy on the field explodes at once with a short field flash, no kill points. **Star**: the HUD star count rises (level 1 faster shots, 2 two bullets, 3 breaks steel). **Tank**: one extra life. Either player can take any power-up. | |
| 3c | Steel breaking | `love . --stage=2 --level=3` ; shoot a steel wall | A level-3 shot breaks steel; a lower level does not. | |
| 3d | Hidden under forest | stage 02, an enemy carrier or frozen enemy under a forest tile | Carrier flash, cold tint and shield are not visible under the canopy. The power-up itself is still visible above it. | |
| 4a | Campaign carry | `love . --stage=1 --players=2` ; clear stage 01 | `STAGE CLEAR` with a tally per player (kills by kind, points, stage and total score). **Fire** or Enter continues to stage 02 with lives, score and upgrade level kept. | |
| 4b | Game over and complete | lose all lives in stage 02, then clear stage 02 in another run | `GAME OVER` shows the reason and the stage reached; `CAMPAIGN COMPLETE` appears after stage 02 (provisional end screen). **R** restarts the session. | |
| 5a | Art review sheet verdict | open `docs/evidence/G5/art/review_sheet.png` (1x) and `review_sheet-3x.png` (3x) first, then judge the same things in the live game | Verdict on the whole sheet: approve, or list the changes wanted: the six power-up icons (both pulse frames), the carrier flash, the shield on P1 gold and P2 teal tanks, the Clock tint, the Shovel look and blink, the HUD and the overlays (1P and 2P). | |
| 5b | Flash modes | `love . --stage=1 --powerups=helmet,shovel,clock` with `--flash=full`, then `--flash=reduced`, then `--flash=off` (or F10 in the game) | `full`: red/white carrier pulse, grenade flash, shovel and bar blink. `reduced`: no full-bright frames (red/crimson carrier, dim grenade flash, slower blink). `off`: no transient flashes, but the carrier keeps a steady red accent and the power-up stays visible. | |
| 5c | Presentation on a real display | all of the above | Icons, shields, tint, tally and overlays are sharp (pixel-perfect scaling), readable and the HUD does not collide with the field. | |
| 6 | Restart feel | press **F2**, and **Fire** on a tally, a few times; optionally run with `--restart-profile` and copy the `restart-profile:` lines from the terminal | One line: does a restart or a stage change hitch (compare the F2 restart with the continue from the tally)? | |

Anything else that looked wrong (with the F8 file name):

## Owner sign-off

- Reviewed HEAD (full SHA):
- Display facts: as recorded in Setup.
- Results: 1a, 1b, 1c, 2, 3a, 3b, 3c, 3d, 4a, 4b, 5a, 5b, 5c, 6.
- Art review verdict (whole sheet): approve / changes wanted (list):
- Restart observation (`--restart-profile` lines if used):
- Tuning changes requested (exact values, if any):
- Owner acceptance: PENDING

Merge only on a separate, explicit owner authorisation. G6 is not started.
