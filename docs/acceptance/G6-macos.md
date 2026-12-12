# G6 — native macOS acceptance (local co-op: friendly-fire stun and controller slots)

**One concise session, about 15 minutes**, at the reviewed HEAD, on your normal hardware exactly as it is (G6_PLAN §12, owner clarification C5). **Do not change any display setting, resolution, refresh rate or monitor setup, do not disconnect or buy anything** (`docs/HARDWARE_INDEPENDENCE.md`). Use only the controllers you already own. No native benchmark, soak or full gate is part of this session.

Sandbox evidence (Linux, Xvfb, llvmpipe) and **mocked** joystick tests prove structure, determinism and the slot logic; they are not controller validation and never replace this session. Plan: `docs/plans/G6_PLAN.md` §5 (stun), §7 (input), §12 (this session), §17 (owner clarifications). Sandbox evidence: `docs/evidence/G6.md`.

Each row is **PASS**, **FAIL** or **NOT TESTED**. Any row you cannot run (no second controller, say) is recorded NOT TESTED and stays an open pre-release requirement (G6_PLAN §16); G6 can be accepted with NOT TESTED hardware rows.

## Setup

```sh
git fetch origin && git checkout g6/local-coop && git pull --ff-only
love .                                  # LÖVE 11.5
love . --stage=1 --players=2            # the live default is rules 3: two players, the stun
love . --stage=1 --players=1            # one player: only slot 1 takes part
```

| Fact (record what you see; nothing is a precondition) | Observed |
|---|---|
| Display, refresh rate, window size / scale | |
| LÖVE and macOS versions | |
| Controllers present (model, USB / Bluetooth) | |

## Controls

Keyboard: P1 **WASD** + **Space**; P2 **arrows** + **Right Ctrl** (or keypad Enter). **F10** cycles the flash mode (full, reduced, off). **Esc** quits. A pad drives its slot with the D-pad or the left stick; **A** or **B** fires. **Start does nothing** until the G8 pause screen. Notices (`P1 PAD READY`, `P2 PAD LOST`, `PAD 1 SPARE: PRESS FIRE TO JOIN`, `PAD NEUTRAL FIRST`) appear for about 4 s in the strip at the bottom (F9 shows or hides it).

## A. Friendly-fire stun (keyboard only)

`love . --stage=1 --players=2`

| # | Check | Expected | Result |
|---|---|---|---|
| A1 | P1 shoots P2 (after the spawn shield ring is gone) | P2 turns ice-blue, the HUD status reads **STUNNED** (not READY) and the effect row shows **STUN** with a draining bar; P2 can neither move, turn nor fire for about 3 s; lives and score do not change; at the end P2 moves and fires again | **PASS** (owner, native) |
| A2 | P2 holds a direction and the fire key through the stun, then releases | nothing happens while stunned and no shot appears on release | **PASS** (owner, native) |
| A3 | P1 shoots P2 while P2 still shows its spawn shield (right after the stage start or a respawn) | no stun (the shield absorbs the shot); a hostile shot after a stun still destroys the player | **PASS** (owner, native) |
| A4 | The cue in **F10** full, reduced and off | the ice tint and the STUN row read the same in all three (steady, no flashing); under a forest tile only the HUD shows it (NOT TESTED if no forest tile is reachable) | **PASS** (owner, native) |
| A5 | Both players fire at each other from point-blank range | both are stunned together; neither life count changes | **PASS** (owner, native) |
| A6 | Feel: is about 3 s right for a stun that is a penalty, not a punishment? | recorded as an observation only; `stun_ticks` is UNV until gameplay acceptance and tuning is the owner's call (F5 edits a debug copy) | **APPROVED** (owner, native): 180 ticks (3 s) is appropriate; no tuning change |

## B. One pad and the keyboard

`love . --stage=1 --players=2` with one pad connected.

| # | Check | Expected | Result |
|---|---|---|---|
| B1 | The pad drives **P1** (D-pad, stick, A and B fire); arrows still drive P2; **Start** does nothing; `P1 PAD READY` shows | | **NOT TESTED** |
| B2 | Unplug the pad while holding a direction | P1 stops at once (no stuck movement), WASD still works, `P1 PAD LOST` shows | **NOT TESTED** |
| B3 | Re-plug it while holding a button | ignored (`PAD NEUTRAL FIRST`) until every button is released; then `P1 PAD BACK` and it drives P1 again; no shot, move or quit from the held button | **NOT TESTED** |
| B4 | `love . --stage=1 --players=1`: unplug the pad, plug another model (if you own one), press **A** on it | it becomes P1 with no restart; it never takes slot 2 (NOT TESTED if you own one model only) | **NOT TESTED** |
| B5 | Click another window and back while holding a key or a pad button | no phantom shot, move or quit; the game keeps running (no auto-pause); keys held through the switch are ignored until released | **PASS** (owner, native): window focus loss and recovery |

## C. Two pads (NOT TESTED if you own fewer than two)

| # | Check | Expected | Result |
|---|---|---|---|
| C1 | Two pads connected | the first is P1, the second P2, each also keeps its player's keyboard keys | **NOT TESTED** |
| C2 | Unplug P1's pad, play, re-plug it | P2's pad stays P2 throughout; the returning pad is P1 again (neutral first); P2 is never disturbed | **NOT TESTED** |
| C3 | A third pad, if present | it does nothing until its **fire** press claims a vacant slot (`PAD n SPARE: PRESS FIRE TO JOIN`) | **NOT TESTED** |
| C4 | Two identical pads, optional, informational: unplug both and re-plug in the opposite order | record which slot each takes. **Known limitation:** LÖVE 11.5 identifies a pad by model, not by unit, so identical pads may swap; the game makes no physical identity guarantee | **NOT TESTED** (no observation supplied) |

## Owner sign-off

Recorded 2026-12-12 from the owner's final acceptance message.

- Reviewed HEAD (full SHA): `d716bff04a6ace5dc8174cf4f3cca3075f71bc49` (Draft PR #10).
- Display facts, LÖVE / macOS versions and controller models: **not supplied**, so the Setup table above stays blank. Nothing is assumed or inferred, and no untested hardware configuration is claimed validated (`docs/HARDWARE_INDEPENDENCE.md`).
- Results (owner, native gameplay): **A1–A5 PASS**; **A6 APPROVED** (a stun of 180 ticks, 3 s, is appropriate); **B1–B4 NOT TESTED**; **B5 PASS** (window focus loss and recovery); **C1–C3 NOT TESTED**; **C4 NOT TESTED** (no observation supplied).
- Stun presentation: the **steady ice tint is the approved final G6 presentation** (native artwork and HUD readability APPROVED by the owner).
- Physical controller models: not supplied. Notes: none. Numerical tuning changes: none.
- Tuning sign-off: `stun_ticks = 180` is **owner-approved on 2026-12-12**. Its provenance in `config/tuning.lua` changed from `UNV` to `TUNED (owner, 2026-12-12)`; the value, the tuning ids (`26a231f3`, `15bc6fa1`) and the golden replay bytes are unchanged.
- Owner gameplay and artwork acceptance: **APPROVED**.

Evidence classes, kept separate: **native gameplay** = rows A1–A6 and B5 above (owner, keyboard, native session); **mocked-controller tests** = the sandbox `tests/input` specs (`docs/evidence/G6.md` §6), which prove the slot logic only and are not controller validation; **sandbox rendering** = the review sheet and render-check (Linux, Xvfb, llvmpipe), not native rendering. None substitutes for another.

**Open pre-release requirements (not closed by this session).** Every physical-controller row stays open: B1–B4 (one pad plus keyboard, hot-plug, neutral-first, 1P replacement) and C1–C4 (two pads, slot stability, spare pad, identical-model order) are NOT TESTED. Physical two-controller validation must be PASS on the owner's hardware, or explicitly waived by the owner, before G9 (G6_PLAN §16, ROADMAP). **Known limitation, preserved:** LÖVE 11.5 identifies a pad by model, not by unit, so two identical pads can swap slots when re-plugged in the opposite order; the game makes no physical-identity guarantee.

Merge only on a separate, explicit owner authorisation. G7 is not started.
