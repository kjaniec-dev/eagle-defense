# G7-F native macOS acceptance

**Owner acceptance PASS (7/7)** at `a0f435cf0deafc4b540d08d08c02b859beecf1ed` (tree `2ce180930bf0c91d9dea398154535c63d364d816`). The owner approved the campaign balance at that commit and authorized the production content freeze under G7_PLAN F2. [Approved session scope](../plans/G7_PLAN.md#67-the-single-native-acceptance-session-about-40-minutes) · [Hardware independence policy](../HARDWARE_INDEPENDENCE.md)

| Native owner check | Result |
|---|---|
| N1 Classic | PASS |
| N2 Countryside | PASS |
| N3 Industrial | PASS |
| N4 Winter | PASS |
| N5 Stronghold | PASS |
| N6 Co-op | PASS |
| N7 Audio | PASS |

The owner reported the seven verdicts above. Hardware configuration, exact stage entries and modes played, per-stage ratings, device details, performance measurements, chapter-transition and completion observations, and physical-controller results were unreported.

## Reproduce the accepted checkout

The original procedure called for about 40 minutes on the owner's normal setup with LÖVE 11.5. Run this block from your local Eagle Defense checkout in a macOS Terminal to create a detached worktree at the accepted revision. [Draft PR #20](https://github.com/kjaniec-dev/eagle-defense/pull/20)

```sh
g7_setup() {
  [ "$(uname -s)" = Darwin ] || { printf '%s\n' 'Run on macOS.' >&2; return 1; }
  g7_repo="$(git rev-parse --show-toplevel)" || return 1
  g7_head=a0f435cf0deafc4b540d08d08c02b859beecf1ed
  git -C "$g7_repo" fetch origin refs/pull/20/head || return 1
  if [ "$(git -C "$g7_repo" rev-parse "${g7_head}^{tree}")" != 2ce180930bf0c91d9dea398154535c63d364d816 ]; then
    printf '%s\n' 'Could not verify the accepted tree. Check PR #20.' >&2
    return 1
  fi

  g7_love=/Applications/love.app/Contents/MacOS/love
  if [ ! -x "$g7_love" ]; then
    g7_love="$(command -v love)" || { printf '%s\n' 'Install LÖVE 11.5.' >&2; return 1; }
  fi
  if ! "$g7_love" --version | grep -Eq '^LOVE 11\.5([[:space:]]|$)'; then
    printf '%s\n' 'This session requires LÖVE 11.5.' >&2
    return 1
  fi

  mkdir -p "$g7_repo/.worktrees" || return 1
  g7_session="$(mktemp -d "$g7_repo/.worktrees/g7-f-native.XXXXXX")" || return 1
  g7_game="$g7_session/game"
  git -C "$g7_repo" worktree add --detach "$g7_game" "$g7_head" || return 1

  {
    printf 'HEAD %s\nTree %s\n' "$g7_head" "$(git -C "$g7_game" rev-parse 'HEAD^{tree}')"
    sw_vers
    uname -m
    sysctl -n hw.model
    "$g7_love" --version
  } > "$g7_session/session.txt"
  system_profiler SPDisplaysDataType SPAudioDataType > "$g7_session/display-audio.txt"
  cat "$g7_session/session.txt"
  printf 'Session files: %s\n' "$g7_session"
}

g7_play() (
  cd "${g7_game:?Run g7_setup first}" || exit 1
  [ "$(git rev-parse HEAD)" = "$g7_head" ] &&
    [ -z "$(git status --porcelain --untracked-files=all)" ] ||
    { printf '%s\n' 'Acceptance worktree HEAD or files changed.' >&2; exit 1; }
  "$g7_love" . --rules=3 "$@"
)

g7_setup
```

## Play the samples

Use the same Terminal and run one line at a time. **Esc** quits, **F2** retries from the stage entry, **F3** toggles the stats overlay, and fire or **Enter** continues from a stage tally. P1 uses WASD and Space. P2 uses arrows and Right Ctrl or keypad Enter. Pads use the D-pad or left stick and A/B to fire.

```sh
g7_play --stage=3  --players=1
g7_play --stage=8  --players=1 --level=1
g7_play --stage=13 --players=1 --level=1
g7_play --stage=22 --players=1 --lives=4 --level=2
g7_play --stage=22 --players=2 --lives=4 --level=2
g7_play --stage=36 --players=1 --lives=4 --level=2
g7_play --stage=41 --players=2 --lives=5 --level=0
g7_play --stage=46 --players=2 --lives=5 --level=3
g7_play --stage=13 --players=1 --audio=off
```

If a partner is unavailable, sample Stronghold in 1P with `g7_play --stage=41 --players=1 --lives=5 --level=0` and mark the co-op balance observations NOT TESTED.

For a chapter transition, continue naturally when available or try the optional Stage 40 entry. The forced drops help reach the tally. Record this as a transition observation. Stage 50 is an optional solo ceiling and completion sample.

```sh
g7_play --stage=40 --players=1 --lives=9 --level=3 --powerups=grenade,grenade,grenade --restart-profile 2>&1 | tee "$g7_session/transition-40-41.log"
g7_play --stage=50 --players=1 --lives=5 --level=3
```

## Record the result

Mark each row **PASS**, **FAIL** or **NOT TESTED**. For balance rows, give the mode and **too easy**, **right** or **too hard**, with a brief reason. For failures, include the stage, mode and what happened. Record the Mac/GPU, macOS and LÖVE versions, observed displays and refresh/resolution/scale, actual game window mode, input devices and active audio output. Use **unknown** for hardware facts you cannot observe.

| Sample | What to check |
|---|---|
| Classic, 1P 03 and 08 | Judge the early difficulty jump. On Steel Seam, use the open center route, try to recover a drop on the far side, and check late cleanup and whether HQ is defensible. Distinguish water windows from destructible plugs. |
| Countryside, 1P 13 | Read Fast tanks under foliage, bullets and drops against the ground. Judge whether the opening leaves time to react. |
| Industrial, 1P and 2P 22 | Compare the same entry in both modes. Check early HQ pressure, opening carrier access, side passages, rotation space and whether one player can defend HQ while the other pursues a drop. |
| Winter, 1P 36 | Judge opening pressure and movement on ice. Check that ice, forest, bullets and drops stay readable during play. |
| Stronghold, 2P 41 and 46 | On Outer Works, check tank, bullet, pickup and HQ visibility against the dusk palette and fire effects. On Siege Lines, check port rotations, crossfire, pickup sharing and the friendly-fire stun cue and recovery. Rate co-op pressure. |
| Chapter boundary and completion | If reached, check 40→41 carry, new terrain and fixtures, HUD label, and the theme change. If 50 clears, check Campaign Complete and its fanfare. Record unobserved results as NOT TESTED. |
| Native audio | Hear all five themes where played, SFX and music balance in dense combat, left/right placement, and any loop seam or start/result cue reached. From the audio-off entry, verify silence and cycle F12 through all audio, SFX only and off while firing. |
| Native performance | Briefly use F3 in each environment, including 41. Record FPS, frame time, draw calls and framebuffer size/scale as observed. Note visible hitches during dense combat, retries and any reached transition. The session uses live play with the normal display configuration. |
| Local co-op inputs | Check simultaneous movement and fire with a partner. If pads are available, record the models, connections and observed P1/P2 assignment. Mark unavailable partner or physical-controller checks NOT TESTED. |

For a reproduction, record the full HEAD and the hardware facts and results observed in that session. [Sandbox review and Stage 41 evidence](../evidence/G7/f/README.md)
