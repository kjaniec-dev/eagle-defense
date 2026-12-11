# G5 — native macOS acceptance (progression and power-ups)

One gameplay session of about 15 minutes (two short runs and the art sheet), at the reviewed HEAD (G5_PLAN §11). Run it on your normal hardware configuration, exactly as it is: **do not change any display setting, resolution, refresh rate or monitor setup, and do not disconnect anything** (`docs/HARDWARE_INDEPENDENCE.md`). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) proves structure, determinism and draw-call counts; it never proves native rendering, timing or feel, and that is what this session judges. Plan: `docs/plans/G5_PLAN.md` §5 (contracts), §8.7 (art review), §9 (restart), §11 (this session). Sandbox evidence: `docs/evidence/G5.md`.

The dev-entry options below put you in every state in seconds. **You do not need to clear stages repeatedly:** each rule is already proved by deterministic scenario tests, and this session judges feel, readability and the real display. Not part of this session (do not add): a native soak or any repeated gate, a 1440p run, gamepad testing (G6), any display change. If you want an optional 60-second performance preflight at the end, it is `love . --perf=3600 --stage=2 --players=2 --rules=2` (the runner is unchanged; the benchmark default stays the frozen rules-1 workload). Budgets are unchanged and there is no waiver: draw calls <= 100, canvas switches <= 12, draw submission p95 <= 4 ms.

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

P1 **WASD** + **Space**; P2 **arrow keys** + **Right Ctrl** (or keypad Enter). On the tally: the **fire** key of a player that is not out, or **Enter**, continues (after about 1.5 s). **R** after `GAME OVER` or `CAMPAIGN COMPLETE` starts a **new campaign** at the stage you entered: default lives (3), score 0, level 0, whatever `--lives/--score/--level` said (a `--powerups` script stays). **F2** retries the current stage from its exact entry state. **F6** starts a fresh session at the next stage. **F7** cycles the fresh-session start level 0 > 1 > 2 > 3 and restarts. **F8** saves a recording of the stage (`REPLAY SAVED` on the HUD; file in the LÖVE save directory, `replays/`). **F10** cycles the flash mode: full > reduced > off. **F11** or Alt+Enter toggles fullscreen, **Esc** quits. **F9** hides the debug strip.

## Run 1: powers, scoring, tally (2P, about 8 minutes)

`love . --stage=1 --players=2 --score=19800 --powerups=helmet,shovel,clock`

Play stage 01 once, naturally, to its tally. The 4th, 11th and 18th enemies are carriers and drop Helmet, Shovel and Clock in that order. Press **F10** twice during play to see all three flash modes.

| # | Check | Expected | Result |
|---|---|---|---|
| 1 | Carriers and the first set | A carrier flashes red/white and is easy to tell apart. Its power-up drops readable and pulsing, also above forests. **Helmet**: a shield ring about 10 s with a HUD bar. **Shovel**: base walls turn to steel about 20 s, blink steel/brick in the last 3 s, then fresh brick. **Clock**: enemies stop with a cold tint about 10 s, shots in flight keep going, spawning continues. | **PASS** (owner, native): Helmet, Shovel, Clock. |
| 2 | Scoring and the extra life | Kills add 100 (basic) or 200 (fast) and a power-up 500; the HUD score (six digits) updates at once. Crossing 20,000 gives one extra life. | **PASS** (owner, native): scoring and extra lives. |
| 3 | Flash modes | `full`: red/white carrier pulse, shovel and bar blink. `reduced`: no full-bright frames (red/crimson carrier, slower blink). `off`: no transient flashes, the carrier keeps a steady red accent, the power-up stays visible. | **PASS** (owner, native): full, reduced and off flash modes. |
| 4 | Tally and carry | `STAGE CLEAR` shows a per-player tally (kills by kind, points, stage and total score); the two player columns are clearly separated. **Fire** or Enter continues to stage 02 with lives, score and level kept. Press **F2** and continue from the tally a few times: does a restart or the stage change hitch? (optionally start with `--restart-profile` and paste the `restart-profile:` lines) | **PASS** (owner, native): stage tally and campaign progression. Restart observation: **no noticeable hitch** (subjective, see sign-off). |

## Run 2: lives, game over, restart (2P, stage 02, about 5 minutes)

`love . --stage=2 --players=2 --lives=1 --score=19800 --level=2 --powerups=grenade,star,tank`

You start with one life each. Let an enemy hit you.

| # | Check | Expected | Result |
|---|---|---|---|
| 5 | The second set and scoring by kind | **Grenade**: every enemy explodes at once with a short field flash, no kill points. **Star**: the HUD star count rises from 2 to 3. **Tank**: one extra life, so a player that was hit can respawn: the player reappears about 1 s later with a shimmering shield ring for about 3 s and its level back at 0. Kills add 100 / 200 / 300 / 400 by kind (stage 02 has all four). After the Star (level 3) a shot breaks a steel wall; at level 2 it does not. A carrier, frozen enemy or shield under a forest tile is not visible through the canopy (if none happens to hide, mark that part NOT TESTED). | **PASS** (owner, native): Grenade, Star, Tank. |
| 6 | One player out, game over, R | A player with no life left shows `OUT` while the other keeps playing. Both out: `GAME OVER` with its reason and both scores. **R** starts a **new campaign**: the HUD shows 3 lives each, score `000000` and level 0 (no stars), back on stage 02, the stage you entered. | **PASS** (owner, native): elimination, Game Over and restart. |

## Campaign Complete and the art

| # | Check | How | Result |
|---|---|---|---|
| 7 | Campaign Complete | Clearing stage 02 naturally is **optional**. If you reach it, `CAMPAIGN COMPLETE` (provisional screen) appears and **R** restarts as in check 6. If you do not, judge the screen from `docs/evidence/G5/art/review_overlays.png`; it is also covered by the deterministic app-flow tests. Record which one you did: reached in game / judged from the sheet only. Final polish of this screen belongs to G8. | **APPROVED from the art sheet only** (`review_overlays.png`); native Campaign Complete was **not reached**. |
| 8 | Art verdict | Open `docs/evidence/G5/art/review_sheet.png` (1x) and `review_sheet-3x.png` (3x), then compare with the live game: the six power-up icons (helmet, grenade and tank icon were redrawn after the review), carrier flash, shield on P1 gold and P2 teal tanks, Clock tint, Shovel look, HUD and overlays. Icons, shield, tint, tally and overlays sharp (pixel-perfect), readable, HUD not colliding with the field. Verdict: approve, or list the changes wanted. | **NOT TESTED** (separate native art assessment not performed). The updated artwork was approved by the independent reviewer from the actual sandbox PNG sheets; that evidence is accepted for G5 (see sign-off). It is not native art validation. |

Anything else that looked wrong (with the F8 file name): none (owner notes: none).

## Owner sign-off

Recorded 2026-12-11 from the owner's final acceptance message.

- Reviewed HEAD (full SHA): `84726035c3b2dd2c1941106c9efde4d20198e777` (Draft PR #8).
- Display facts: **not supplied** in the owner's acceptance message, so the Setup table above stays blank. Nothing is assumed or inferred about the display, refresh rate or monitor setup, and no untested hardware configuration is claimed validated (`docs/HARDWARE_INDEPENDENCE.md`).
- Results (owner, native gameplay): 1 PASS, 2 PASS, 3 PASS, 4 PASS, 5 PASS, 6 PASS; 7 APPROVED **from the art sheet only** (native Campaign Complete not reached); 8 NOT TESTED (separate native art assessment).
- Art review verdict (whole sheet): no separate native art verdict was given. The independent reviewer previously approved the updated artwork from the actual sandbox PNG sheets (`docs/evidence/G5/art/`); the owner accepts that evidence for G5. This is sandbox composition evidence only, **not** native art validation.
- Restart observation: **no noticeable hitch**. This is a subjective gameplay observation from one session. It is **not** a measurement and **not** proof that the historical stage-restart hitch (D-R3) is resolved or attributed; no `--restart-profile` lines were supplied.
- Balance: challenging but fair.
- Tuning changes requested: none.
- Owner acceptance: **APPROVED** (gameplay acceptance, 2026-12-11).

Evidence classes, kept separate: **native gameplay** = checks 1–6 above (owner, native session); **sandbox artwork** = the PNG sheets (check 7 sheet-only, check 8 via the independent reviewer); **automated tests** = `make check` in `docs/evidence/G5.md` (sandbox, Linux/Xvfb/llvmpipe). None substitutes for another.

Merge only on a separate, explicit owner authorisation. G6 is not started.
