# G8 native macOS acceptance

**Status — owner session pending.** Use the independently reviewed HEAD and LÖVE 11.5 on the Mac's normal hardware configuration. Allow about 30 minutes for the UI/art review and gameplay rows together. [G8 sandbox evidence](../evidence/G8.md) · [Hardware independence policy](../HARDWARE_INDEPENDENCE.md)

## Run the reviewed build with a disposable profile

From a Terminal in the checkout, set `g8_head` to the final reviewed commit from the implementation Draft PR. This makes a disposable archive with a unique LÖVE save identity. The archive's `conf.lua` change affects the save folder name only.

```sh
g8_head="$(git rev-parse HEAD)"  # verify this is the reviewed PR HEAD
g8_session="$(mktemp -d)"
g8_id="eagle-defense-g8-acceptance-$(basename "$g8_session" | tr -cd '[:alnum:]')"
g8_love=/Applications/love.app/Contents/MacOS/love
git archive "$g8_head" main.lua conf.lua src config levels assets | tar -xf - -C "$g8_session"
sed "s/\"eagle-defense\"/\"$g8_id\"/" "$g8_session/conf.lua" > "$g8_session/conf-acceptance.lua"
mv "$g8_session/conf-acceptance.lua" "$g8_session/conf.lua"
git rev-parse "$g8_head" "$g8_head^{tree}"
"$g8_love" --version
"$g8_love" "$g8_session"
```

Relaunch with the last command to check persistence. Record the Mac model, macOS and LÖVE versions, observed display and physical framebuffer size, refresh and scale, connected controllers and audio output. Note any hardware facts you cannot observe as unknown. Use the same hardware configuration throughout the session.

After N1 and N2, you can seed Stage 40 in the disposable profile to exercise Continue late in the campaign. Close the game first and run the block from the repository root with LuaJIT. This replaces the disposable campaign profile with an isolated Stage 40 fixture.

```sh
g8_save="$HOME/Library/Application Support/LOVE/$g8_id"
mkdir -p "$g8_save"
luajit - "$g8_save" <<'LUA'
local p = require("src.app.profile").new(require("config.campaign"),
  require("src.sim.tuning").load().values.score_max, require("tools.lib.sha256").hex)
local v = p.defaults()
p.install(v, 1, 40)
p.install(v, 2, 40)
local file = assert(io.open(arg[1] .. "/profile-a.lua", "wb"))
assert(file:write(p.encode(v, 1000000)))
assert(file:close())
LUA
"$g8_love" "$g8_session"
```

## Owner checklist

| Row | Action and acceptance condition | Result |
|---|---|---|
| N1 | Play Solo with a keyboard. Pause, resume, navigate back, check confirmation and apply a setting. Relaunch and verify persistence. | NOT TESTED |
| N2 | Play Local Co-op with keyboards. Check either player can pause. Switch focus and resume without accidental fire. Retry from stage entry and check result eligibility and mode separation. | NOT TESTED |
| N3 | Navigate with one supported pad. Assign it to P2, keep P1 on keyboard, pause with Start, rebind an action and check neutral recovery after a held-button reconnect. | NOT TESTED |
| N4 | With two supported controllers, check stable ownership, explicit swap, fallback on unplug, and reconnect while the other pad remains stable. Record observed device models and connections. | NOT TESTED |
| N5 | Review title, mode, pause, controls, results and scores for readability and focus. Listen to pause/resume and change music and SFX gains. Check reduced motion and optionally assess Smooth Tanks at the observed refresh rate. | NOT TESTED |
| N6 | Check Continue starts with default lives, zero score and base upgrades. Observe a prepared handoff, retry and terminal screen as time permits. Describe perceived delay or measured delay as observed. | NOT TESTED |

The sandbox exercises all four chapter handoffs and Stage 50 completion. Keep unavailable physical controller rows at **NOT TESTED**. Record any failure with the reviewed commit, stage, mode, and observed steps.
