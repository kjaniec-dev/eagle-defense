-- luacheck configuration. Gameplay-pure modules (src/core, src/sim) must not
-- see the `love` global; everything else may.
std = "luajit+love"
max_line_length = 100
codes = true
self = false -- unused implicit `self` in methods is fine

exclude_files = { ".rocks/", ".tools/", ".worktrees/", "build/", "dist/" }

files["src/core/"] = { std = "luajit" }
files["src/sim/"] = { std = "luajit" }
-- Presentation animation state: pure Lua, ticked from the sim (G3 plan §7.3).
files["src/render/anim.lua"] = { std = "luajit" }
files["tools/"] = { std = "luajit" }
files["tests/"] = { std = "luajit+busted" }
-- Golden replays: canonical data written by tools/update_goldens.lua.
files["tests/fixtures/replays/"] = { max_line_length = false }
-- Level fixtures: map data, including a deliberately oversized file.
files["tests/fixtures/levels/"] = { max_line_length = false }
files["conf.lua"] = { globals = { "love" } }
files["main.lua"] = { globals = { "love" } }
-- HiDPI simulation entry point: a LÖVE game directory that wraps
-- love.graphics constructors (tools/hidpi_sim.sh).
files["tools/hidpi_sim/"] = { std = "luajit+love", globals = { "love" } }
-- G1 mockup renderer: a headless LÖVE app directory (CPU-only, no window).
files["tools/mockup/"] = { std = "luajit+love", globals = { "love" } }
-- G3 asset builder: a headless LÖVE app directory (CPU-only, no window).
files["tools/build_sprites/"] = { std = "luajit+love", globals = { "love" } }
-- Review-capture verifier: a headless LÖVE app directory (PNG decode only).
files["tools/review_verify/"] = { std = "luajit+love", globals = { "love" } }
-- G3 R3 APNG assembler for the animation previews (LÖVE, CPU only).
files["tools/r3_anim/"] = { std = "luajit+love", globals = { "love" } }
-- G3 art sources: data-only tables (long pixel rows).
files["art/"] = { max_line_length = false }

-- G3 R2 art generators share one signature gen(spec, ctx); not every
-- generator needs its spec.
files["tools/lib/artgen/*.lua"] = { unused_args = false }
files["tools/music_probe/"] = { std = "luajit+love", globals = { "love" } }
