-- Command-line parsing for game arguments (pure).
--   --smoke=N          run N fixed ticks with scripted input, capture a PNG, then exit 0
--   --smoke-out=PATH   where to write the canvas PNG (default: save dir smoke.png)
--   --smoke-window-out=PATH  also write the full window (upscaled) PNG
--   --window=WxH       initial window size in pixels
--   --scale-mode=MODE  initial presentation mode: integer (default) or fit
--   --arena=NAME       initial arena: g2_terrain (default), g1_arena or
--                      g3_showcase
--   --stage=N          play campaign stage N (levels/NN.lua; G4: 1 or 2)
--                      instead of an arena
--   --audio=on|off, --music=on|off, --audio-log=PATH (cue trace)
--   --env=NAME         dev selector (G7): show the stage with the classic,
--                      countryside, industrial, winter or stronghold
--                      environment. Presentation only: never in the
--                      simulation, the recording or a stage_id. Needs a
--                      stage; refused in automated modes
--   --players=1|2      players in a stage (default 1)
--   --rules=1|2|3      rules profile of a stage (src/sim/rules.lua; G5, G6):
--                      1 = the frozen G4 rules (no session, tally or lives),
--                      2 = G5, 3 = G6: rules 2 plus the friendly-fire stun
--                      (the app default for a stage). Without --stage
--                      it starts the campaign at its first stage; arenas have
--                      no rules profile, so --arena/--script with --rules is
--                      a usage error, as is any other value. Exposed as
--                      opts.rules; absent means the app default (3)
--   --lives=N          dev entry (rules 2 and 3): starting lives, 1..max_lives
--   --score=N          dev entry (rules 2 and 3): starting score, 0..score_max
--   --level=0..3       dev entry (rules 2 and 3): starting upgrade level
--   --powerups=K,K,K   dev entry (rules 2 and 3): forced kinds (star, grenade,
--                      helmet, clock, shovel, tank) of the 1st, 2nd and 3rd
--                      drop of every stage; the others stay random. The
--                      dev entry options need a stage (or --rules) and are
--                      recorded in each stage's replay header
--   --restart-profile  log the phases of every stage start (read and parse,
--                      world, presentation state, derived flash images,
--                      terrain canvas warm-up) with their durations; app and
--                      presentation only, changes no simulation state (G5 F5)
--   --flash=MODE       full (default), reduced or off (accessibility, C5, T1)
--   --debug-hud=on|off show the debug strip (default on)
--   --hud-preview      labelled HUD preview mode with fixture widgets (G3-D4)
--   --script=NAME      review-capture input script instead of the smoke
--                      script (evidence only, never gameplay): explosion
--   --render-check=PATH  replay a golden in the real app and check the
--                      terrain cells, palette and placement (G3 C4); a
--                      stage golden opens its campaign stage (G4 review
--                      P2-3)
--   --render-check-ticks=N  replay only the golden's first N ticks
--   --shader-check=SUITE  real-app shader checks (R3): all | quick |
--                      readability | fallback
--   --fault=NAME[,NAME]  debug-only faults for mutation proofs (G3 C4):
--                      drop-terrain-event, no-terrain-recovery,
--                      bad-shader:<pass> (an invalid GLSL source for one
--                      pass: induced fallback tests only, C5)
--   --post=on|off      all post effects (lights and bloom; R3, default on)
--   --lights=on|off    palette-ramp lighting (default on)
--   --bloom=on|off     capped emissive bloom (default on)
--   --crt=on|off       CRT pass at window resolution (default off)
--   --preset=NAME      lighting preset: subtle, balanced (default), cinematic
--   --perf=N           performance capture over N frames after warm-up
--                      (src/app/perf.lua; stress script; default arena
--                      g3_showcase; with --stage, the stage workload and
--                      its bot players, G4 C6); --soak=SECONDS for the
--                      soak test
--   --vsync=on|off     vsync (default: conf.lua, on)
--   --fps-limit=N|off  optional application frame limiter, N in 30..1000
--                      Hz (src/core/pacer.lua; default off). Rendering
--                      only: the simulation stays at its fixed 60 Hz step
--   --perf-out=PATH    write the perf report there (default: save dir)
--   --capture=A-B      evidence: also write the canvas of every tick A..B
--   --capture-dir=DIR  where (default: save dir); --capture-rect=X,Y,W,H
--                      crops, --capture-zoom=N enlarges (nearest)
--   --review-crt       evidence only: run the CRT pass in a smoke capture
--                      (the window pixel check is then not applicable)
--   --inject-keys=K[,K...]@TICK  test only (automated modes): push these
--                      keypressed events through the real event queue at
--                      TICK, to prove the automated mode ignores them
--
-- Automated modes (smoke, render check, shader check, perf, soak) take no
-- keyboard shortcuts: their input is scripted, and a key pressed during an
-- acceptance run (F3 overlay, F4 scale mode, F11/Alt+Enter fullscreen, the
-- arena's F-keys and 1-5 post toggles) must not change what is measured or
-- captured (N1). The app counts and ignores such keys (M.automated).

local viewport = require("src.render.viewport")
local pacer = require("src.core.pacer")

local rules = require("src.sim.rules")
local campaign = require("src.sim.campaign")

local M = {}

-- Arenas the app can open (F6 cycles them in this order). The first is the
-- default (G2 plan §12); the G3 showcase comes after the existing two, so
-- the default is unchanged (G3-D3).
M.ARENAS = { "g2_terrain", "g1_arena", "g3_showcase" }
M.DEFAULT_ARENA = M.ARENAS[1]

-- Campaign stages the app can open: the campaign order of
-- config/campaign.lua (G5; F6 starts a fresh session at the next one).
M.STAGES = campaign.stages()

-- Debug-only fault injections (never on in play): each makes one
-- render-check mutation observable (tools/render_check.sh).
M.FAULTS = { ["drop-terrain-event"] = true, ["no-terrain-recovery"] = true, ["stale-env"] = true }
-- Shader passes --fault=bad-shader:<pass> may break (src/render/post.lua).
M.SHADER_FAULTS = { composite = true, bloom_blur = true, bloom_down = true, bloom_add = true }
M.PRESETS = { subtle = true, balanced = true, cinematic = true }

-- The integer of a canonical decimal text ("02", "+2", "2.0" are not), or nil.
local function canonical_int(value)
  local n = tonumber(value)
  if n ~= nil and n == math.floor(n) and tostring(n) == value then
    return n
  end
  return nil
end

-- Dev entry integer option: an integer in lo..hi, or a usage error.
local function dev_int(key, value, lo, hi)
  local n = canonical_int(value)
  if n == nil or n < lo or n > hi then
    error(("--%s expects an integer %d..%d, got %s"):format(key, lo, hi, value), 0)
  end
  return n
end

local function on_off(key, value)
  if value ~= "on" and value ~= "off" then
    error("--" .. key .. " expects on or off, got " .. value, 0)
  end
  return value == "on"
end

-- The automated mode of parsed options, or nil for interactive play.
function M.automated(opts)
  if opts.render_check then
    return "render-check"
  elseif opts.shader_check then
    return "shader-check"
  elseif opts.soak then
    return "soak"
  elseif opts.perf then
    return "perf"
  elseif opts.smoke then
    return "smoke"
  end
  return nil
end

function M.product(opts)
  return not (
    M.automated(opts)
    or opts.stage
    or opts.arena
    or opts.script
    or opts.capture
    or opts.hud_preview
    or opts.restart_profile
    or opts.review_crt
    or opts.faults
    or opts.shader_faults
    or opts.audio_log
  )
end

function M.parse(argv)
  local opts = { smoke = nil, smoke_out = nil }
  for _, a in ipairs(argv or {}) do
    if a == "--hud-preview" then
      opts.hud_preview = true
    elseif a == "--restart-profile" then
      opts.restart_profile = true
    elseif a == "--product-smoke" then
      opts.product_smoke = true
    elseif a == "--review-crt" then
      opts.review_crt = true
    end
    local key, value = a:match("^%-%-([%w%-]+)=(.*)$")
    if key == "smoke" then
      local n = tonumber(value)
      if not n or n < 1 or n ~= math.floor(n) then
        error("--smoke expects a positive integer, got " .. tostring(value), 0)
      end
      opts.smoke = n
    elseif key == "smoke-out" then
      opts.smoke_out = value
    elseif key == "smoke-window-out" then
      opts.smoke_window_out = value
    elseif key == "window" then
      local w, h = value:match("^(%d+)x(%d+)$")
      if not w then
        error("--window expects WxH, got " .. tostring(value), 0)
      end
      opts.window_w, opts.window_h = tonumber(w), tonumber(h)
    elseif key == "scale-mode" then
      local known = false
      for _, m in ipairs(viewport.MODES) do
        known = known or m == value
      end
      if not known then
        error(
          "--scale-mode expects one of " .. table.concat(viewport.MODES, ", ") .. ", got " .. value,
          0
        )
      end
      opts.scale_mode = value
    elseif key == "script" then
      if not M.SCRIPTS[value] then
        error("--script: unknown script " .. value, 0)
      end
      opts.script = value
      opts.arena = M.SCRIPTS[value].arena
    elseif key == "render-check" then
      opts.render_check = value
    elseif key == "render-check-ticks" then
      local n = tonumber(value)
      if not n or n < 1 or n ~= math.floor(n) then
        error("--render-check-ticks expects a positive integer, got " .. tostring(value), 0)
      end
      opts.render_check_ticks = n
    elseif key == "shader-check" then
      local suites = { all = true, fallback = true, readability = true, quick = true }
      if not suites[value] then
        error("--shader-check expects all, quick, readability or fallback, got " .. value, 0)
      end
      opts.shader_check = value
    elseif key == "flash" then
      if value ~= "full" and value ~= "reduced" and value ~= "off" then
        error("--flash expects full, reduced or off, got " .. value, 0)
      end
      opts.flash = value
    elseif key == "debug-hud" then
      if value ~= "on" and value ~= "off" then
        error("--debug-hud expects on or off, got " .. value, 0)
      end
      opts.debug_hud = value == "on"
    elseif key == "fault" then
      opts.faults = opts.faults or {}
      for name in value:gmatch("[^,]+") do
        local pass = name:match("^bad%-shader:(.+)$")
        if pass then
          if not M.SHADER_FAULTS[pass] then
            error("--fault: unknown shader pass " .. pass, 0)
          end
          opts.shader_faults = opts.shader_faults or {}
          opts.shader_faults[pass] = true
        elseif not M.FAULTS[name] then
          error("--fault: unknown fault " .. name, 0)
        else
          opts.faults[name] = true
        end
      end
    elseif key == "audio" or key == "music" then
      opts[key] = on_off(key, value)
    elseif key == "audio-log" then
      opts.audio_log = value
    elseif key == "post" then
      local on = on_off(key, value)
      opts.lights, opts.bloom = on, on
    elseif key == "lights" then
      opts.lights = on_off(key, value)
    elseif key == "bloom" then
      opts.bloom = on_off(key, value)
    elseif key == "crt" then
      opts.crt = on_off(key, value)
    elseif key == "perf" or key == "soak" then
      local n = tonumber(value)
      if not n or n < 1 or n ~= math.floor(n) then
        error("--" .. key .. " expects a positive integer, got " .. tostring(value), 0)
      end
      opts[key] = n
    elseif key == "vsync" then
      opts.vsync = on_off(key, value)
    elseif key == "fps-limit" then
      opts.fps_explicit = true
      local n = tonumber(value)
      if value == "off" then
        opts.fps_limit = nil
      elseif not n or n ~= math.floor(n) or n < pacer.MIN_HZ or n > pacer.MAX_HZ then
        error(
          ("--fps-limit expects off or an integer in %d..%d (Hz), got %s"):format(
            pacer.MIN_HZ,
            pacer.MAX_HZ,
            tostring(value)
          ),
          0
        )
      else
        opts.fps_limit = n
      end
    elseif key == "perf-out" then
      opts.perf_out = value
    elseif key == "capture" then
      local from, to = value:match("^(%d+)%-(%d+)$")
      if not from then
        error("--capture expects A-B (ticks), got " .. value, 0)
      end
      opts.capture = { tonumber(from), tonumber(to) }
    elseif key == "capture-dir" then
      opts.capture_dir = value
    elseif key == "capture-rect" then
      local x, y, w, h = value:match("^(%d+),(%d+),(%d+),(%d+)$")
      if not x then
        error("--capture-rect expects X,Y,W,H, got " .. value, 0)
      end
      opts.capture_rect = { tonumber(x), tonumber(y), tonumber(w), tonumber(h) }
    elseif key == "capture-zoom" then
      opts.capture_zoom = tonumber(value)
    elseif key == "preset" then
      if not M.PRESETS[value] then
        error("--preset expects subtle, balanced or cinematic, got " .. value, 0)
      end
      opts.preset = value
    elseif key == "arena" then
      local known = false
      for _, name in ipairs(M.ARENAS) do
        known = known or name == value
      end
      if not known then
        error("--arena expects one of " .. table.concat(M.ARENAS, ", ") .. ", got " .. value, 0)
      end
      opts.arena = value
    elseif key == "stage" then
      local n = tonumber(value)
      local known = false
      for _, id in ipairs(M.STAGES) do
        known = known or id == n
      end
      if not known then
        local list = {}
        for i, id in ipairs(M.STAGES) do
          list[i] = tostring(id)
        end
        error("--stage expects one of " .. table.concat(list, ", ") .. ", got " .. value, 0)
      end
      opts.stage = n
    elseif key == "env" then
      local known = false
      for _, name in ipairs(campaign.CHAPTER_ENVS) do
        known = known or name == value
      end
      if not known then
        local list = table.concat(campaign.CHAPTER_ENVS, ", ")
        error("--env expects one of " .. list .. ", got " .. value, 0)
      end
      opts.env = value
    elseif key == "players" then
      if value ~= "1" and value ~= "2" then
        error("--players expects 1 or 2, got " .. value, 0)
      end
      opts.players = tonumber(value)
    elseif key == "rules" then
      -- canonical integer text only ("02", "+2", "2.0" are not 2)
      local n = tonumber(value)
      local profile, err = rules.resolve(n ~= nil and tostring(n) == value and n or value)
      if not profile then
        error("--rules: " .. err, 0)
      end
      opts.rules = profile
    elseif key == "lives" or key == "score" then
      local values = require("src.sim.tuning").load().values
      if key == "lives" then
        opts.lives = dev_int(key, value, 1, values.max_lives)
      else
        opts.score = dev_int(key, value, 0, values.score_max)
      end
    elseif key == "level" then
      opts.level = dev_int(key, value, 0, 3)
    elseif key == "powerups" then
      local kinds = {}
      for kind in (value .. ","):gmatch("([^,]*),") do
        kinds[#kinds + 1] = kind
      end
      local ok, err = campaign.check_item_kinds(kinds)
      if not ok then
        error(
          "--powerups expects up to 3 of star, grenade, helmet, clock, shovel, tank "
            .. "separated by commas ("
            .. err
            .. ")",
          0
        )
      end
      opts.powerups = kinds
    elseif key == "inject-keys" then
      local list, at = value:match("^([%w,]+)@(%d+)$")
      if not list then
        error("--inject-keys expects KEY[,KEY...]@TICK, got " .. value, 0)
      end
      local keys = {}
      for k in list:gmatch("[^,]+") do
        keys[#keys + 1] = k
      end
      opts.inject_keys = { tick = tonumber(at), keys = keys }
    end
  end
  if opts.render_check_ticks and not opts.render_check then
    error("--render-check-ticks applies to --render-check only", 0)
  end
  if opts.inject_keys and not M.automated(opts) then
    error("--inject-keys is a test option of the automated modes only", 0)
  end
  if opts.stage and opts.arena then
    error("--stage and --arena (or --script) cannot be combined", 0)
  end
  if opts.rules and not opts.stage then
    if opts.arena then
      error("--rules applies to stages only (arenas have no rules profile)", 0)
    end
    -- --rules alone opens the campaign at its first stage
    opts.stage = M.STAGES[1]
  end
  if opts.players and not opts.stage then
    error("--players applies to --stage only", 0)
  end
  if opts.env then
    if not opts.stage then
      error("--env applies to --stage only", 0)
    end
    local mode = M.automated(opts)
    if mode then
      error("--env is a development option; it cannot be combined with " .. mode, 0)
    end
  end
  local dev
  for _, k in ipairs({ "lives", "score", "level", "powerups" }) do
    if opts[k] ~= nil then
      dev = dev or k
    end
  end
  if dev then
    if not opts.stage then
      error("--" .. dev .. " needs a campaign stage (--stage=N or --rules=2|3)", 0)
    end
    if opts.rules == 1 then
      error("--" .. dev .. " is a rules 2 or 3 option (it cannot be combined with --rules=1)", 0)
    end
  end
  if opts.stage then
    opts.players = opts.players or 1
    if opts.render_check or opts.shader_check or opts.hud_preview then
      error("--stage cannot be combined with --render-check, --shader-check or --hud-preview", 0)
    end
  end
  return opts
end

-- Scripted input for smoke runs, per arena. Deterministic by tick;
-- tests/app/arena_spec.lua pins the 120-tick outcomes that tools/smoke.sh
-- checks (tools/lib/smoke_expect.sh).
--
-- G1 arena: P1 drives up, then right; P2 drives left, then up. Both press
-- fire a few times (held for 3 ticks). Unchanged from G1.
local P1_PRESSES = { [1] = true, [40] = true, [90] = true }
local P2_PRESSES = { [20] = true, [100] = true }

-- G2 terrain arena: P1 drives up onto the ice and releases (a slide), then
-- right and releases (a slide into the water column); P2 stays at its
-- brick wall and shoots it point-blank, then through the hole it digs.
local G2_P2_PRESSES =
  { [1] = true, [21] = true, [41] = true, [61] = true, [81] = true, [101] = true }

local function held(presses, tick)
  return presses[tick] or presses[tick - 1] or presses[tick - 2] or false
end

local function g2_frame(tick)
  local dir
  if tick <= 30 then
    dir = "up"
  elseif tick > 60 and tick <= 90 then
    dir = "right"
  end
  return {
    { dir = dir, fire = false, fire_pressed = false, pause_pressed = false },
    {
      dir = nil,
      fire = held(G2_P2_PRESSES, tick),
      fire_pressed = G2_P2_PRESSES[tick] == true,
      pause_pressed = false,
    },
  }
end

-- G3 showcase arena: P1 fires up its lane at the steel wall (tick 1) and
-- drives up after the shot (ticks 1-60); P2 drives up (ticks 1-30), then
-- right into the brick wall (ticks 31-60, contact) and shoots it
-- point-blank (ticks 65 and 95). The turret fires its first shot into the
-- forest at tick 60.
local G3_P1_PRESSES = { [1] = true }
local G3_P2_PRESSES = { [65] = true, [95] = true }

local function g3_frame(tick)
  local d2
  if tick <= 30 then
    d2 = "up"
  elseif tick <= 60 then
    d2 = "right"
  end
  return {
    {
      dir = tick <= 60 and "up" or nil,
      fire = held(G3_P1_PRESSES, tick),
      fire_pressed = G3_P1_PRESSES[tick] == true,
      pause_pressed = false,
    },
    {
      dir = d2,
      fire = held(G3_P2_PRESSES, tick),
      fire_pressed = G3_P2_PRESSES[tick] == true,
      pause_pressed = false,
    },
  }
end

-- Stage smoke script (G4): P1 fires up twice from its spawn (the shots
-- leave the HQ enclosure behind) and drives up then left; P2 (2P only)
-- drives up then right. The enemy spawner and AI run for real.
local STAGE_P1_PRESSES = { [1] = true, [50] = true }

function M.stage_smoke_frame(tick)
  local d1, d2
  if tick > 5 and tick <= 50 then
    d1, d2 = "up", "up"
  elseif tick > 60 and tick <= 100 then
    d1, d2 = "left", "right"
  end
  return {
    {
      dir = d1,
      fire = held(STAGE_P1_PRESSES, tick),
      fire_pressed = STAGE_P1_PRESSES[tick] == true,
      pause_pressed = false,
    },
    { dir = d2, fire = false, fire_pressed = false, pause_pressed = false },
  }
end

-- The arena is required: each arena has its own script and expectation.
function M.smoke_frame(tick, arena)
  assert(
    arena == "g1_arena" or arena == "g2_terrain" or arena == "g3_showcase",
    "smoke_frame: arena required"
  )
  if arena == "g2_terrain" then
    return g2_frame(tick)
  elseif arena == "g3_showcase" then
    return g3_frame(tick)
  end
  local first = tick <= 60
  return {
    {
      dir = first and "up" or "right",
      fire = held(P1_PRESSES, tick),
      fire_pressed = P1_PRESSES[tick] == true,
      pause_pressed = false,
    },
    {
      dir = first and "left" or "up",
      fire = held(P2_PRESSES, tick),
      fire_pressed = P2_PRESSES[tick] == true,
      pause_pressed = false,
    },
  }
end

-- Review-capture scripts (G3 R2 evidence only; no golden, no gameplay
-- change). "explosion" (G1 arena): P1 drives right, up the free column and
-- right into the turret's lane, where the turret's shot hits it (tick 493
-- in the pure simulation) and it respawns at its spawn; P1 fires on the
-- way and P2 fires up into the blocks (muzzle flashes, impacts).
local EXPLOSION_P1_FIRE = { [20] = true, [160] = true }
local EXPLOSION_P2_FIRE = { [440] = true, [470] = true }

-- "showcase" (g3_showcase arena, evidence only): P1 drives up its column
-- into the turret's lane (rows 10-11), fires twice on the way (steel
-- impacts) and is hit by the turret's shot (tick 403 in the pure
-- simulation), then respawns; P2 fires up through the forest and the water
-- at the Hammer dummy every 34 ticks (hit flashes, muzzle flashes).
local SHOWCASE_P1_FIRE = { [300] = true, [330] = true }
local SHOWCASE_P2_FIRE = {}
for t = 30, 900, 34 do
  SHOWCASE_P2_FIRE[t] = true
end

M.SCRIPTS = {
  showcase = {
    arena = "g3_showcase",
    frame = function(tick)
      return {
        {
          dir = tick <= 262 and "up" or nil,
          fire = held(SHOWCASE_P1_FIRE, tick),
          fire_pressed = SHOWCASE_P1_FIRE[tick] == true,
          pause_pressed = false,
        },
        {
          dir = nil,
          fire = held(SHOWCASE_P2_FIRE, tick),
          fire_pressed = SHOWCASE_P2_FIRE[tick] == true,
          pause_pressed = false,
        },
      }
    end,
  },
  explosion = {
    arena = "g1_arena",
    frame = function(tick)
      local d
      if tick <= 75 then
        d = "right"
      elseif tick <= 300 then
        d = "up"
      elseif tick <= 460 then
        d = "right"
      end
      return {
        {
          dir = d,
          fire = held(EXPLOSION_P1_FIRE, tick),
          fire_pressed = EXPLOSION_P1_FIRE[tick] == true,
          pause_pressed = false,
        },
        {
          dir = nil,
          fire = held(EXPLOSION_P2_FIRE, tick),
          fire_pressed = EXPLOSION_P2_FIRE[tick] == true,
          pause_pressed = false,
        },
      }
    end,
  },
}

return M
