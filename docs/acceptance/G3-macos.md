# G3 — native macOS acceptance (final visual vertical slice, R3)

Fill this in on the owner's MacBook Pro (Apple M3 Pro). Sandbox evidence (Linux, Xvfb, Mesa llvmpipe software GL) does **not** count here: it proves structure (passes, pixels, canvases, draw calls) but never native rendering, GPU performance, frame pacing, ProMotion or controller behaviour. Plan: `docs/plans/G3_PLAN.md` §10, §12, §14 and §18.14; shader contracts `docs/shaders/CONTRACTS.md`; review material `docs/art/g3-r3/README.md`.

**Status: NOT RUN.** Every result below is to be filled in by the owner. G3 cannot close without the owner's explicit approval of the visual vertical slice (§11.3), recorded here.

## Environment

| Field | Value |
|---|---|
| Date | |
| Mac model / chip | MacBook Pro, Apple M3 Pro (expected) |
| macOS version | |
| Displays used (built-in Retina; external 1080p / 1440p) and refresh rates | |
| LÖVE version (`love --version`, 11.5 expected) | |
| Renderer (from the SMOKE / SHADER-CHECK / PERF lines) | |
| Commit SHA (`git rev-parse HEAD`) | |

## 1. Automated gate (Terminal, repo root)

```sh
git fetch origin && git checkout g3/visual-slice && git pull --ff-only
git rev-parse HEAD
make check 2>&1 | tee build/native-check.log; echo "make check exit=${PIPESTATUS[0]}"
grep -E '^SMOKE (OK|FAIL)' build/smoke*.log | sed 's/ out=.*//'
grep -E '^SHADER-CHECK|^shader-check\[' build/native-check.log
grep -E '^(CASE|hidpi-sim:)' build/native-check.log
```

Expected:
- `make check exit=0` (fmt, lint, busted incl. the nine golden replays, validate, art-check with all four frozen atlases, smoke, render-check, shader-check, hidpi-sim).
- `SMOKE OK … problems=none` for all three arenas at 800x600, 1024x640 and 1280x720 with post on (`passes=bloom_blur+bloom_blur+bloom_down+composite+bloom_add`), plus one post-off run per arena at 800x600 (`passes=blit`):
  - `p1=1408,2688 p2=1664,2652 hash=581f15d4 arena=g1_arena` (unchanged since G1);
  - `p1=512,2688 p2=2304,3072 hash=ac2a42a0 arena=g2_terrain` (unchanged since G2);
  - `p1=1024,2652 p2=2176,2816 hash=615951bb arena=g3_showcase` (new, R3).
- `shader-check[gl]: SHADER-CHECK OK suite=all` with `renderer=OpenGL / 4.1 Metal …` (the GLES run is Linux-only), and the four `fallback-*` runs OK.
- `hidpi-sim: OK` (SIMULATED).

| Check | Result |
|---|---|
| `make check` exit code | |
| Busted (successes / failures) | |
| Smoke: 9 post-on (3 arenas × 3 sizes) + 3 post-off runs OK, hashes as above | |
| Shader check (GL, native): checks / problems / renderer | |
| Induced fallbacks (4) OK | |
| hidpi-sim | |

## 2. Shader-on review captures (native)

```sh
SMOKE_SIZES="960x540 1280x720" SMOKE_ARENAS=g3_showcase ./tools/smoke.sh 120 build/native-r3/showcase.png
for preset in subtle balanced cinematic; do
  love . --smoke=406 --script=showcase --window=960x540 --debug-hud=off --preset=$preset \
    --smoke-out=build/native-r3/showcase-t406-$preset.png \
    --smoke-window-out=build/native-r3/showcase-t406-$preset-window.png | grep '^SMOKE'
done
love . --smoke=406 --script=showcase --window=1280x720 --debug-hud=off \
  --smoke-out=build/native-r3/showcase-t406-1440p.png \
  --smoke-window-out=build/native-r3/showcase-t406-1440p-window.png | grep '^SMOKE'
love . --smoke=406 --script=showcase --window=960x540 --debug-hud=off --post=off \
  --smoke-out=build/native-r3/showcase-t406-off.png | grep '^SMOKE'
```

On Retina (DPI 2) the logical `960x540` window is a physical 1920 × 1080 at 3×, and `1280x720` is 2560 × 1440 at 4×; the SMOKE line's `physical=` and `scale=` fields prove which one ran. Native shader-on canvases may differ from the sandbox only within the C5 tolerance (max per-channel Δ ≤ 8/255, ≤ 2 % of pixels); shader-off canvases are palette-index identical (1/255 rounding allowed).

| Check | Result |
|---|---|
| 1080p (3×) and 1440p (4×) captures `SMOKE OK`, `problems=none` | |
| Shader-on vs sandbox canvas within tolerance (optional) | |

## 3. Performance (G3-D7 / C7 budgets)

LÖVE 11.5 has no GPU timers: every number is CPU submission time or frame pacing. Each run prints a report (also written to the `--perf-out` file) with the warm-up (120 frames), the sample size, the refresh rate and vsync state, interval p50/p95/p99/max, missed vsyncs, update and draw-submission CPU time, draw calls, canvas and shader switches, texture memory and the Lua heap growth after a controlled GC, and `problems: none` when the structural checks pass. Close other heavy apps; plug in power.

```sh
mkdir -p build/native-perf
L=love   # or /Applications/love.app/Contents/MacOS/love
# stable 60 FPS (and 120 Hz ProMotion on the built-in display), vsync on, all effects
$L . --perf=3600 --window=960x540  --vsync=on  --perf-out=build/native-perf/1080p-vsync-post-on.txt
$L . --perf=3600 --window=1280x720 --vsync=on  --perf-out=build/native-perf/1440p-vsync-post-on.txt
$L . --perf=3600 --window=1280x720 --vsync=on  --post=off --perf-out=build/native-perf/1440p-vsync-post-off.txt
# uncapped headroom (optimisation target >= 240 FPS mean at 1440p, not a release blocker)
$L . --perf=3600 --window=1280x720 --vsync=off --perf-out=build/native-perf/1440p-uncapped-post-on.txt
$L . --perf=3600 --window=1280x720 --vsync=off --post=off --perf-out=build/native-perf/1440p-uncapped-post-off.txt
# the 10-minute soak (no frame interval > 50 ms, Lua heap growth <= 256 KiB after GC, texture memory unchanged)
$L . --soak=600 --window=1280x720 --vsync=on --perf-out=build/native-perf/soak-600s.txt
grep -H -E '^(problems|interval_ms|missed_vsync|update_ms|draw_submit_ms|draw_calls|canvas_switches|fps_mean|lua_heap|sim_ticks|refresh_hz|timing_budgets)' build/native-perf/*.txt
```

| Budget (C7) | 1080p vsync | 1440p vsync | 1440p vsync post off | 1440p uncapped | Soak 600 s |
|---|---|---|---|---|---|
| Refresh rate reported (Hz) | | | | — | |
| Missed vsyncs ≤ 0.1 % | | | | — | |
| No dropped sim ticks (`sim_ticks … dropped 0.000 s`) | | | | | |
| Update p95 ≤ 2 ms | | | | | |
| Draw submission p95 ≤ 4 ms | | | | | |
| Draw calls ≤ 100, canvas switches ≤ 12 | | | | | |
| Mean FPS (uncapped; target ≥ 240 at 1440p) | — | — | — | | — |
| Max frame interval ≤ 50 ms (soak) | — | — | — | — | |
| Lua heap growth ≤ 256 KiB, texture memory unchanged | | | | | |

## 4. Manual review on real displays

Start with `love .` (opens the G2 terrain arena); **F6** cycles G2 terrain → G1 arena → G3 showcase. Keys: **1** lighting, **2** bloom, **3** CRT (off by default), **4** all post effects, **5** preset (subtle → balanced → cinematic), **F10** flash (full → reduced → off), **F9** debug strip, **F4** integer/fit scaling.

| # | Check | Result |
|---|---|---|
| 1 | Showcase at 3× (1080p) and 4× (1440p) and on the built-in Retina display, shader-on: crisp pixel art, no blur, not too dark | |
| 2 | Lighting visibly lights nearby terrain during combat (muzzle, impacts, explosions, projectiles, the HQ beacon) while everything stays readable | |
| 3 | Bloom is restrained and only around projectiles, flashes, explosions and the beacon; the HUD never glows or darkens | |
| 4 | Presets subtle / balanced / cinematic compared; balanced proposed as the default | |
| 5 | Toggles 1–5 work during an active explosion; post off (4) is a complete, readable game | |
| 6 | Flash reduced / off also removes light and bloom impulses (no flash comes back through the lighting) | |
| 7 | Forest: no light, glow or trail gives away a tank or shell inside the forest | |
| 8 | Projectiles stay readable through explosions, at forest edges and over every terrain | |
| 9 | CRT on (3) looks intentional and optional; off by default | |
| 10 | Gameplay feel unchanged (no extra playtest needed unless something feels different) | |

## 5. Owner art approval (G3_PLAN §11.3)

| Decision | Owner ruling |
|---|---|
| R3 visual vertical slice | approve / change list |
| Default lighting preset (proposed: balanced) | |
| Outline colours never brighten under light (R3 implementation decision, `docs/shaders/CONTRACTS.md` §7) | |
| Cinematic preset tuning (bloom 1.15 / 0.28 to meet C1) | |
| Native performance within budget | |
