# G8 native macOS acceptance

**Owner native acceptance and UI/art review APPROVED on 2026-12-19.** The owner gave one overall approval and authorized the squash merge of PR #23. The approved build is pinned to the independently reviewed commit `ac10737852ee21c095b7f0dd433d50c332e83669`, tree `29e97be56279cd6193d801c25baed346a8368472`.

Individual N1–N6 verdicts, device and display details, audio observations, and frame-pacing and handoff results were unreported. The row statuses below record that evidence gap. Physical controller validation remains open, including the two-pad requirement. [PR #23](https://github.com/kjaniec-dev/eagle-defense/pull/23) · [Sandbox evidence](../evidence/G8.md) · [Hardware independence policy](../HARDWARE_INDEPENDENCE.md)

For a reproduction, allow about 30 minutes on the usual Mac setup with LÖVE 11.5. Keep the existing OS display settings, monitors and dock.

## Launch and relaunch

Paste this block into a macOS Terminal in the Eagle Defense checkout. It verifies the exact commit and tree, then exports the reviewed build to a temporary directory. The copy of `conf.lua` in that directory gets a unique LÖVE save identity for this session. Relaunch with `g8_play` in the same Terminal to reuse the disposable profile.

```sh
g8_setup() {
  [ "$(uname -s)" = Darwin ] || { printf '%s\n' 'Run on macOS.' >&2; return 1; }
  g8_repo="$(git rev-parse --show-toplevel)" || return 1
  g8_head=ac10737852ee21c095b7f0dd433d50c332e83669
  g8_tree=29e97be56279cd6193d801c25baed346a8368472
  if ! git -C "$g8_repo" cat-file -e "$g8_head^{commit}" 2>/dev/null; then
    git -C "$g8_repo" fetch origin refs/pull/23/head || return 1
  fi
  if [ "$(git -C "$g8_repo" rev-parse --verify "$g8_head^{tree}")" != "$g8_tree" ]; then
    printf '%s\n' 'Could not verify the reviewed G8 tree.' >&2
    return 1
  fi

  g8_love=/Applications/love.app/Contents/MacOS/love
  if [ ! -x "$g8_love" ]; then
    g8_love="$(command -v love)" || { printf '%s\n' 'Install LÖVE 11.5.' >&2; return 1; }
  fi
  g8_version="$("$g8_love" --version)" || return 1
  if ! printf '%s\n' "$g8_version" | grep -Eq '^LOVE 11\.5([[:space:]]|$)'; then
    printf '%s\n' 'This session requires LÖVE 11.5.' >&2
    return 1
  fi

  g8_session="$(mktemp -d "${TMPDIR:-/tmp}/eagle-defense-g8.XXXXXXXX")" || return 1
  g8_game="$g8_session/game"
  g8_id="$(basename "$g8_session")"
  g8_save="$HOME/Library/Application Support/LOVE/$g8_id"
  mkdir -p "$(dirname "$g8_save")" || return 1
  mkdir "$g8_game" "$g8_save" || return 1
  git -C "$g8_repo" archive --format=tar --output="$g8_session/reviewed.tar" "$g8_head" \
    main.lua conf.lua src config levels assets tools/lib/sha256.lua || return 1
  tar -xf "$g8_session/reviewed.tar" -C "$g8_game" || return 1
  sed "s/^  t\.identity = \"eagle-defense\"$/  t.identity = \"$g8_id\"/" \
    "$g8_game/conf.lua" > "$g8_session/conf.lua" || return 1
  grep -Fxq "  t.identity = \"$g8_id\"" "$g8_session/conf.lua" || return 1
  mv "$g8_session/conf.lua" "$g8_game/conf.lua" || return 1

  {
    printf 'HEAD %s\nTree %s\nLÖVE %s\n' "$g8_head" "$g8_tree" "$g8_version"
    sw_vers
    uname -m
    sysctl -n hw.model
    printf 'Session %s\nProfile %s\n' "$g8_session" "$g8_save"
  } | tee "$g8_session/session.txt"
  system_profiler SPDisplaysDataType SPAudioDataType > "$g8_session/display-audio.txt" ||
    printf '%s\n' 'System Profiler was unavailable. Record observed display and audio details manually.' >&2
}

g8_play() (
  cd "${g8_game:?Run g8_setup first}" || exit 1
  grep -Fxq "  t.identity = \"$g8_id\"" conf.lua || exit 1
  "$g8_love" .
)

g8_setup && g8_play
```

Menus use arrows, Enter or Space, and Escape. On a pad, use the D-pad or left stick and the south/east buttons. P1 uses WASD, Space and P to pause. P2 uses arrows, Right Ctrl or keypad Enter to fire, and Backspace to pause. A pad uses Start to pause by default.

## Optional late-stage fixture for N6

Finish the fresh-profile observations and quit the game first. This block uses LuaJIT and the reviewed profile encoder to seed Solo Stage 09 and Local Co-op Stage 40. It replaces the active disposable snapshot with default settings and empty scoreboards. Run it once per session. If you have time for a handoff, try 09→10 for the same-environment observation or 40→41 for a chapter change. With only one player, use Solo Stage 09. Record any unplayed transition or result as **NOT TESTED**.

```sh
g8_seed_late() (
  cd "${g8_game:?Run g8_setup first}" || exit 1
  grep -Fxq "  t.identity = \"$g8_id\"" conf.lua || exit 1
  command -v luajit >/dev/null || { printf '%s\n' 'LuaJIT is required for the optional fixture.' >&2; exit 1; }
  [ ! -e "$g8_session/seeded" ] || { printf '%s\n' 'This session already used the fixture.' >&2; exit 1; }
  luajit - "$g8_save" <<'LUA'
local p = require("src.app.profile").new(require("config.campaign"),
  require("src.sim.tuning").load().values.score_max, require("tools.lib.sha256").hex)
local v = p.defaults()
assert(p.install(v, 1, 9))
assert(p.install(v, 2, 40))
local path = arg[1] .. "/profile-a.lua"
local file = assert(io.open(path .. ".tmp", "wb"))
assert(file:write(p.encode(v, 1000000)))
assert(file:close())
assert(os.rename(path .. ".tmp", path))
LUA
  [ "$?" -eq 0 ] && touch "$g8_session/seeded"
)

g8_seed_late && g8_play
```

## Owner checklist

| Row | Action and acceptance condition | Reported owner result |
|---|---|---|
| N1 · Solo and persistence | Launch to Title, navigate Play → Solo → New Game by keyboard and check focus, Back and Cancel on a confirmation. Pause and resume the same battle. Change a setting from Pause, choose Apply, then quit and run `g8_play` again. Confirm the applied value survives relaunch. Check that Continue starts locked in a fresh mode. | NOT REPORTED |
| N2 · Keyboard co-op | Launch Local Co-op with P1 and P2 on keyboards. Check simultaneous movement and fire and that either player can pause. Switch away while live, return holding a movement or fire key and explicitly Resume. Check that the held input has no effect until release and a fresh press. Confirm Retry Stage returns to its entry lives, upgrades and score. On defeat, check stage, player scores, team total and unranked result. Verify Retry adds no leaderboard entry. If you advance and relaunch, check that only the played mode's Continue advances. | NOT REPORTED |
| N3 · One physical pad | Navigate Title through setup and settings. Assign the supported pad to P2, keep P1 on keyboard and check Start opens Pause. In Settings → Controls, rebind a P2 pad action, apply and try it in play. Unplug and reconnect with a button held. Check that the button does nothing until neutral and then responds to a fresh press. Record the model and connection. | NOT REPORTED |
| N4 · Two physical pads | Verify P1 and P2 ownership, explicitly swap devices and confirm the new roles. Unplug one pad, check that its keyboard fallback works and the other pad retains its slot, then reconnect and check recovery. Record each model and connection. If identical-model reverse-order reconnect is observed, report the outcome as informational. | NOT REPORTED |
| N5 · UI/art, accessibility, audio and motion | Review Title, mode/setup, Pause, settings/Controls, a reached result and High Scores for legibility, focus, disabled states, prompts and stage/result hierarchy. Review the sandbox captures for any screens you did not reach and label them as capture review. In play, compare flash settings and Reduced Motion while checking that steady combat cues remain legible. Hear music pause and resume, and change Music volume and Effects volume independently on the active output. If you try Smooth tanks with Reduced Motion off, compare off/on for perceived judder and response at the observed refresh. Record UI/art approval or specific screens that need changes. | NOT REPORTED |
| N6 · Continue, transitions and perceived pacing | Continue at the mode's unlocked stage and check three starting lives including the tank in play, base upgrades and zero score per player. Observe a prepared handoff, Retry and a terminal screen as time permits. At a handoff, check the tally and stage/chapter card, one successor install, and carry of lives, upgrades and score. At 40→41, if reached, also check terrain, chapter label and theme change. Record perceived pacing during ordinary play, stage entry, Retry and reached handoffs, especially 09→10. Report elapsed time only when measured and describe the method. Report Campaign Complete only if reached. | NOT REPORTED |

## Return the results

For each row, use **PASS**, **FAIL** or **NOT TESTED**. Mark any unexercised hardware or subcheck **NOT TESTED**, including a missing supported controller or co-op partner. For failures, include the reviewed SHA, stage, mode, steps and actual result. Report UI/art separately from native play and include which screens were assessed in captures. For audio and pacing, describe what you heard or felt and identify any measurements separately. The sandbox covers all four chapter handoffs and Stage 50 completion. [UI review sheet](../evidence/G8/ui-review-1x.png) · [Other captures](../evidence/G8.md#ui-review-captures)

Use the session files to record the Mac model, architecture, macOS and LÖVE versions, the active display and its observed resolution, refresh and scale, the game window mode and physical framebuffer size, keyboard and pad models/connections, and the active audio output. Use **unknown** for hardware facts you cannot observe. A display resolution alone does not establish the game's framebuffer size. [Open native observations and release risks](../evidence/G8.md#release-carry-forward)
