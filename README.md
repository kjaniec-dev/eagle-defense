# Eagle Defense

A retro top-down tank arcade game, with single player and 2-player local co-op, built with [LÖVE](https://love2d.org) 11.5. It is a commercial project targeting Steam.

> **G8 product experience.** Play the original 50-stage campaign in Solo or Local Co-op.

## Requirements

| | Linux | macOS |
|---|---|---|
| Run | `love` 11.5 | [LÖVE 11.5](https://github.com/love2d/love/releases/tag/11.5) (`love.app`, universal) |
| Develop | `luajit`, `luarocks`, `gcc`, `curl`, `unzip`, `zip`, `xvfb` (smoke tests) | `brew install luajit luarocks` |

## Run

```sh
love .                                          # Linux / love on PATH
/Applications/love.app/Contents/MacOS/love .    # macOS
love . --arena=g1_arena                         # start in the G1 combat arena
```

### Play the campaign

Use the arrow keys to navigate, Enter or Space to select, and Escape to go back. On a controller, use the D-pad or left stick, the south face button to select, and the east face button to go back.

Choose **Play**, then **Solo** or **Local Co-op**. Choose each player's device in setup or from **Pause → Devices**. The assigned player's keyboard remains available with a controller. You can edit bindings under **Settings → Controls**.

| Action | Player One | Player Two | Controller |
|---|---|---|---|
| Move | WASD | Arrow keys | D-pad or left stick |
| Fire | Space | Right Ctrl or keypad Enter | South or east face button |
| Pause | P | Backspace | Start |

Escape also opens Pause. After switching away from a live battle, choose **Resume** to return. **Retry Stage** restarts with the current stage's entry state and marks the run unranked.

**New Game** starts at Stage 01 and is eligible for the mode's local top ten. **Continue** starts a fresh, unranked session at the highest stage unlocked for that mode, with default starting lives, base upgrades and zero score. Retry and Continue can both unlock stages and complete the campaign. The game saves completion, progress, scores and applied settings in the local LÖVE profile. F8 saves the current stage's input recording.

Settings include display and render pacing, lighting and motion options, and separate music and effects volume. Use **Apply** to save changes.

### Development arenas

Controls in the test arenas (for example, `--arena=g2_terrain` or `--arena=g1_arena`):

| Action | Keys |
|---|---|
| P1 move / fire | WASD / Space |
| P2 move / fire | arrow keys / Right Ctrl or keypad Enter |
| Gamepads | the first pad of a session → P1, the next → P2 (D-pad / left stick, A or B fires); Start is unbound on the direct arena route |
| Restart the arena (keeps the arena, the level and the F5 copy) | F2 |
| Debug tuning editor (in-memory copy) | F5, then `[` `]` select, `-` `=` adjust, Backspace reset |
| Switch arena (terrain ↔ G1) | F6 |
| Players' upgrade level 0 → 1 → 2 → 3 (3 breaks steel) | F7 (restarts the arena; recorded in replays) |
| Save the input recording (replay) | F8 (a new file in the LÖVE save directory, `replays/`; never overwrites; the HUD shows `REPLAY SAVED` or `REPLAY SAVE FAILED`) |
| Fullscreen | F11 or Alt+Enter |
| Debug overlay | F3 |
| Scale mode (integer / fit) | F4 |
| Quit | Esc |

### Local co-op (G6)

In a 2P stage a **friendly bullet stuns the partner** for 3 s (`stun_ticks`, 180 ticks, owner-approved 2026-12-12):
the stunned tank turns a steady ice-blue (no blink), the HUD effect row shows `STUN`, and it can neither move, turn nor fire (presses during
the stun are lost). Lives, score and level are untouched; a repeated hit restarts the stun (never stacks); a spawn shield
or Helmet blocks it. Rules 1 and 2 behave exactly as before.

Controllers belong to a slot by the pad object, not by plug-in order: unplugging P1's pad never turns P2's into P1; a
returning pad gets its own slot back once every button is released (`PAD NEUTRAL FIRST`); a spare pad claims a vacant slot
by pressing fire; in a one-player stage a different pad can take over P1 the same way (no restart). Notices appear in the
strip at the bottom. Two identical pads can come back swapped after being re-plugged in the opposite order: LÖVE identifies a
pad by model, not by unit. The product setup and pause screens support explicit assignment.

If a pad is not recognised as a gamepad, SDL accepts extra mappings through its standard environment variable, set before
starting the game from a shell: `SDL_GAMECONTROLLERCONFIG="<guid>,<name>,a:b0,..." love .` (verified on the Linux sandbox
runtime only; a double-clicked macOS app does not inherit your shell environment, and no mapping database is bundled).

### Campaign stages (G5, development build)

```sh
love . --stage=1 --players=2      # a campaign session from stage 01 (rules 3, the default: G5 plus the friendly-fire stun)
love . --rules=3                  # the same, from the first stage of config/campaign.lua
love . --stage=1 --env=winter     # development: another environment's presentation, excluded from recordings
love . --stage=1 --rules=2        # the G5 rules (no friendly-fire stun)
love . --stage=1 --rules=1        # the frozen G4 stage rules: no lives, tally or session
love . --stage=1 --lives=1 --score=19800 --level=3 --powerups=helmet,shovel,clock
```

`--lives=N` (1..9), `--score=N`, `--level=0..3` seed the fresh session's carry; `--powerups=` forces the kinds
(star, grenade, helmet, clock, shovel, tank) of the 1st, 2nd and 3rd drop of every stage. They need a stage with rules
2 or 3 and are recorded in each stage's replay header. `--restart-profile` logs the named phases of every stage start.

| Action | Keys |
|---|---|
| Continue from the stage tally (after 90 ticks) | fire of a player that is not out, or Enter |
| Restart after `GAME OVER` or `CAMPAIGN COMPLETE` (a new campaign: default lives, score 0, level 0) | R |
| Retry the current stage from its entry state | F2 |
| Fresh session at the next stage of the campaign order | F6 |
| Fresh session at the first stage of the next chapter (development) | Shift+F6 |
| Fresh-session start level 0 → 1 → 2 → 3 (restarts at the current stage) | F7 |
| Save the current stage's recording (its entry carry; in the tally or an end screen the finished stage in full) | F8 |

## Develop

```sh
make bootstrap   # pinned local toolchain → .rocks/<platform>/, .tools/<platform>/
make check       # consolidated project gate, including direct and product smoke
make test        # LuaJIT unit and scenario tests
make love        # dist/eagle-defense.love (+ .sha256)
make evidence    # review evidence package → evidence/
make mockups     # re-render the G1 art-direction concepts (docs/art/mockups/)
luajit tools/update_goldens.lua [--check]   # regenerate / verify golden replays
luajit tools/validate_levels.lua            # validate levels/ (also in make validate)
```

Native tools are installed per platform (`make toolchain` shows the resolved key, e.g. `darwin-arm64` or `linux-arm64`). A macOS host and a Linux container can share one checkout: run `make bootstrap` once in each, and neither overwrites the other's binaries. See [docs/CI.md](docs/CI.md#toolchain-layout).

## Documentation

- [Game design](docs/GAME_DESIGN.md)
- [Technical design](docs/TECHNICAL_DESIGN.md)
- [Art direction](docs/ART_DIRECTION.md)
- [Roadmap](docs/ROADMAP.md) and the [G1 plan](docs/plans/G1_PLAN.md)
- [CI](docs/CI.md)
- [Agent instructions](AGENTS.md)

## License

- **Source code:** [PolyForm Noncommercial 1.0.0](LICENSE). Use, study, modify and share for any noncommercial purpose. Commercial use requires permission.
- **Game content** (`assets/`, `levels/`, name and logo): proprietary, all rights reserved.

See [NOTICE.md](NOTICE.md) for details and third-party licenses.
