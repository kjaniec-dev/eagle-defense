local audio_mod = require("src.audio")
-- Application wiring: the LÖVE callbacks, the fixed-step loop, input, the
-- state machine, presentation and smoke mode.

local loop_mod = require("src.core.loop")
local statemachine = require("src.core.statemachine")
local mapper_mod = require("src.input.mapper")
local devices_mod = require("src.input.devices")
local screen_mod = require("src.render.screen")
local overlay = require("src.render.debug_overlay")
local args_mod = require("src.app.args")
local upscale_check = require("src.app.upscale_check")
local fit_check = require("src.app.fit_check")
local replay_store = require("src.app.replay_store")
local bindings = require("config.bindings")
local render_check = require("src.app.render_check")

local App = {}

function App.load(argv)
  App.opts = args_mod.parse(argv)
  App.product, App.product_smoke = nil, nil
  local product = args_mod.product(App.opts)
  if App.opts.product_smoke then
    assert(product, "Product smoke needs the product route")
    local id = os.getenv("EAGLE_SMOKE_ID") or tostring(os.time())
    assert(id:match("^[%w_]+$"), "Invalid product smoke identity")
    love.filesystem.setIdentity("eagle-defense-product-smoke-" .. id)
    App.product_smoke = require("src.app.product_smoke").new()
  end
  if App.opts.render_check then
    App.rc = render_check.new(App.opts.render_check, { ticks = App.opts.render_check_ticks })
    -- one full frame through the real screen and state (the scenarios draw
    -- and count frames of their own)
    App.rc.draw_frame = function()
      App.screen:begin()
      App.machine:dispatch("draw")
      App.screen:finish()
      App.screen:present()
    end
    if App.rc.replay.stage then
      -- a stage golden opens its campaign stage (G4 review P2-3), under the
      -- rules profile the golden was recorded with (absent: 1)
      App.opts.stage = App.rc.replay.stage
      App.opts.players = App.rc.replay.players
      App.opts.rules = App.rc.replay.rules or 1
    else
      App.opts.arena = App.rc.replay.arena
    end
  end
  App.perf_mode = App.opts.perf or App.opts.soak
  -- automated modes ignore keyboard shortcuts (N1; src/app/args.lua)
  App.automated = args_mod.automated(App.opts)
  App.keys_ignored = 0
  if
    App.opts.smoke
    or App.opts.product_smoke
    or App.rc
    or App.opts.shader_check
    or App.perf_mode
  then
    io.stdout:setvbuf("no")
    -- In smoke runs an error must fail the process instead of showing the
    -- interactive error screen.
    love.errorhandler = function(msg)
      local tag = App.rc and "RENDER-CHECK FAIL "
        or (App.opts.shader_check and "SHADER-CHECK FAIL " or "SMOKE FAIL ")
      print(tag .. debug.traceback(tostring(msg), 2))
      return function()
        return 1
      end
    end
  end
  App.loop = loop_mod.new()
  -- optional frame limiter (rendering only; off unless --fps-limit=N)
  App.pacer = App.opts.fps_limit and require("src.core.pacer").new(App.opts.fps_limit) or nil
  App.limiter_s = 0
  App.mapper = mapper_mod.new(bindings)
  App.devices = devices_mod.new(bindings)
  App.screen = screen_mod.new()
  if App.opts.scale_mode then
    App.screen.mode = App.opts.scale_mode
  end
  App.overlay_on = false
  App.last_frame = mapper_mod.empty_frame()
  App.stats = { sim_ms = 0, ticks_last = 0, frame_ms = 0 }
  App.exit_code = nil

  local ctx = {}
  local trace
  if App.opts.audio_log then
    trace = assert(io.open(App.opts.audio_log, "wb"))
    assert(trace:write("return {\n"))
  end
  App.audio_log = trace
  App.audio = audio_mod.new({
    audio = App.opts.audio,
    music = App.opts.music,
    notice = function(message)
      print(message)
    end,
    trace = trace
      and function(action, request, slot, tick)
        local format = '  { tick = %d, sim_tick = %d, cue = "%s", variant = %d, '
          .. 'pan = %.9f, gain_db = %.9f, action = "%s", slot = %d },\n'
        assert(
          trace:write(
            format:format(
              tick,
              request.tick or 0,
              request.cue,
              request.variant,
              request.pan,
              request.gain_db,
              action,
              slot or 0
            )
          )
        )
      end,
  })
  ctx.audio = App.audio
  ctx.audio_status = not App.automated
  ctx.stage = App.opts.stage
  ctx.env = App.opts.env -- G7 dev selector: presentation only
  ctx.environments = require("src.render.env").new()
  ctx.players = App.opts.players
  -- the rules profile of a stage: absent means the live default (2, G5);
  -- the benchmark keeps the frozen G4 workload unless --rules says otherwise
  ctx.rules = App.opts.rules
  if App.perf_mode and ctx.stage and ctx.rules == nil then
    ctx.rules = 1
  end
  -- dev entry (G5_PLAN §6.5): the fresh session's carry and the forced drops
  ctx.lives = App.opts.lives
  ctx.score = App.opts.score
  ctx.level = App.opts.level
  ctx.powerups = App.opts.powerups
  -- --restart-profile (G5 F5): phase timing of every stage start, app only
  ctx.restart_profile = App.opts.restart_profile or App.opts.product_smoke
  ctx.clock = love.timer.getTime
  ctx.warm = {
    -- GL warm-up steps of a stage start, run by the arena state in the draw
    -- callback (the prepared successor of a tally; --restart-profile)
    derived = function(_, world)
      local view = require("src.render.arena_view")
      local skin_flash = require("src.render.skin_flash")
      if world.mode == "campaign" then
        for _, sv in ipairs(view.enemy_sprites()) do
          skin_flash.get(sv[1], sv[2])
          if world.prog then
            skin_flash.get_tint(sv[1], sv[2])
          end
        end
      end
      if require("src.sim.rules").has_stun(world.rules) then
        for _, sv in ipairs(require("src.render.arena_view").player_sprites()) do
          require("src.render.skin_flash").get_tint(sv[1], sv[2])
        end
      end
      if world.prog then
        require("src.render.items_view").prepare(love.graphics)
      end
    end,
    terrain = function(pres, world)
      require("src.render.terrain_view").sync(pres.terrain, love.graphics, world.cells)
      if App.product then
        require("src.render.arena_view").prepare(love.graphics, App.product.settings)
      end
    end,
  }
  ctx.arena = not ctx.stage
      and (App.opts.arena or (App.perf_mode and "g3_showcase") or args_mod.DEFAULT_ARENA)
    or nil
  ctx.flash = App.opts.flash
  -- G6: controller notices and the participating player count (src/input/slots.lua)
  ctx.take_notices = function()
    return App.devices:take_notices()
  end
  ctx.set_participants = function(n)
    App.devices:set_players(n)
  end
  ctx.debug_hud = App.opts.debug_hud
  if product and ctx.debug_hud == nil then
    ctx.debug_hud = false
  end
  ctx.hud_preview = App.opts.hud_preview
  ctx.faults = App.opts.faults
  ctx.post = {
    lights = App.opts.lights,
    bloom = App.opts.bloom,
    crt = App.opts.crt,
    preset = App.opts.preset,
  }
  require("src.render.arena_view").configure({ faults = App.opts.shader_faults })
  if App.perf_mode then
    local perf = require("src.app.perf")
    App.cap = perf.new(App.opts)
    -- reused every frame, so the recording itself allocates nothing
    App.perf_f = { stats = {} }
    App.perf_env = {
      gc = collectgarbage,
      refresh = App.perf_refresh,
      vsync = App.perf_vsync,
      clock = love.timer.getTime,
    }
    ctx.debug_hud = false
    if ctx.stage then
      -- the stage workload (G4 C6): the real stage with its bot players,
      -- benchmark-only restarts, coverage counted over the sample; no
      -- presentation-only events are injected
      App.cov = perf.coverage_new(perf.workload_name(ctx.stage, ctx.players, ctx.rules), ctx.rules)
      App.bot = perf.stage_bot_new(ctx.rules)
      ctx.auto_restart = true
      ctx.frame_for = function(world)
        return perf.stage_frame(App.bot, world)
      end
      ctx.present_extra = function(_, events, world)
        perf.coverage_tick(App.cov, world, events, App.cap.started)
        return events, world
      end
    else
      ctx.present_extra = perf.stress_events
    end
  end
  if App.rc then
    ctx.player_level = App.rc.replay.player_level
    ctx.debug_hud = false
    if require("src.sim.rules").has_progression(App.rc.replay.rules) then
      -- a rules-2 or rules-3 golden starts from its recorded entry state
      ctx.entry = {
        carry = App.rc.replay.carry,
        item_kinds = App.rc.replay.item_kinds,
        seed = App.rc.replay.seed,
      }
    end
  end
  -- Level-format arenas: levels/arenas/<name>.lua through love.filesystem
  -- (src/sim never reads files).
  ctx.read_level = function(name)
    return love.filesystem.read("levels/arenas/" .. name .. ".lua")
  end
  -- Campaign stages: levels/NN.lua (G4).
  ctx.read_stage = function(id)
    return love.filesystem.read(("levels/%02d.lua"):format(id))
  end
  ctx.quit = function()
    App.exit_code = 0
  end
  -- Writes a replay recording into the save directory under a new file
  -- name; returns its path, or nil and an error message.
  ctx.save_replay = function(rec)
    return replay_store.save(love.filesystem, rec, os.date("%Y%m%d-%H%M%S"))
  end
  local states = {
    boot = require("src.app.states.boot").new(ctx),
    arena = require("src.app.states.arena").new(ctx),
  }
  local transitions = { boot = { arena = true } }
  if product then
    local model = require("src.app.profile").new(
      require("config.campaign"),
      require("src.sim.tuning").load().values.score_max,
      function(bytes)
        local digest = love.data.hash("sha256", bytes)
        return love.data.encode("string", "hex", digest)
      end
    )
    local store = require("src.app.profile_store").open(love.filesystem, model)
    ctx.alpha = function()
      return App.loop:alpha()
    end
    ctx.display = function(settings)
      App.screen.mode = settings.scale_mode
      App.pacer = settings.fps_limit > 0 and require("src.core.pacer").new(settings.fps_limit)
        or nil
    end
    App.devices.strict_neutral = true
    App.product = require("src.app.states.menu").new(
      ctx,
      store,
      love.window,
      App.opts,
      App.devices,
      love.keyboard.isDown
    )
    ctx.product = App.product
    states.menu = App.product
    transitions.boot.menu = true
    transitions.menu = { arena = true }
    transitions.arena = { menu = true, arena = true }
    local applied, err = App.product:apply(store.value.settings)
    if not applied then
      store.notice = err
      local fallback = require("src.app.settings").defaults()
      local _, _, current = love.window.getMode()
      fallback.fullscreen, fallback.vsync = current.fullscreen == true, current.vsync ~= 0
      -- Use the observed display mode after a launch-time refusal.
      App.product.settings = require("src.app.settings").effective(fallback, {})
      App.product:apply(fallback)
    end
  end
  App.machine = statemachine.new({ states = states, transitions = transitions })
  ctx.machine = App.machine
  App.machine:start("boot")

  love.graphics.setDefaultFilter("nearest", "nearest")
  if not product and (App.opts.window_w or App.opts.vsync ~= nil) then
    local w, h, flags = love.window.getMode()
    if App.opts.vsync ~= nil then
      flags.vsync = App.opts.vsync and 1 or 0
    end
    love.window.setMode(App.opts.window_w or w, App.opts.window_h or h, flags)
  end
  if App.opts.smoke then
    print(("SMOKE start ticks=%d"):format(App.opts.smoke))
  end
end

local function on_tick(tick)
  local frame
  if App.product then
    App.machine:flush()
    frame = App.product:tick(App.loop.step)
    if frame then
      App.last_frame = frame
      App.machine:dispatch("tick", frame)
    end
    return
  elseif App.rc then
    frame = render_check.frame(App.rc, tick)
  elseif App.opts.script then
    frame = args_mod.SCRIPTS[App.opts.script].frame(tick)
  elseif App.perf_mode then
    frame = require("src.app.perf").stress_frame(tick)
  elseif App.opts.smoke and App.opts.stage then
    frame = args_mod.stage_smoke_frame(tick)
  elseif App.opts.smoke then
    frame = args_mod.smoke_frame(tick, App.opts.arena or args_mod.DEFAULT_ARENA)
  else
    frame = App.mapper:update(App.devices:sample())
  end
  App.last_frame = frame
  App.machine:flush()
  App.machine:dispatch("tick", frame)
end

function App.frame(dt)
  if App.opts.smoke or App.rc or App.opts.product_smoke then
    dt = App.loop.step -- one tick per frame: deterministic, independent of the clock
  end
  local t0 = love.timer.getTime()
  App.stats.ticks_last = App.loop:advance(dt, on_tick)
  App.stats.sim_ms = (love.timer.getTime() - t0) * 1000
  App.stats.frame_ms = dt * 1000
  local inj = App.opts.inject_keys
  if inj and not App.injected and App.loop.tick >= inj.tick then
    -- test only: through the real event queue, handled next frame
    App.injected = true
    for _, k in ipairs(inj.keys) do
      love.event.push("keypressed", k, k, false)
    end
  end
end

-- The active display, the display count, its name and desktop size.
function App.display_info()
  local _, _, flags = love.window.getMode()
  local idx = flags.display or 0
  local count = love.window.getDisplayCount()
  local ok, name = pcall(love.window.getDisplayName, idx)
  local dw, dh = love.window.getDesktopDimensions(idx)
  return idx, count, ok and name or "?", dw, dh
end

local function write_file(path, bytes)
  local f, err = io.open(path, "wb")
  if not f then
    return false, err
  end
  f:write(bytes)
  f:close()
  return true
end

-- Evidence: writes the canvas of every tick in --capture=A-B (cropped by
-- --capture-rect, enlarged by --capture-zoom) as <dir>/tick-NNNN.png.
local function capture_tick()
  local c = App.opts.capture
  local tick = App.loop.tick
  App.captured = App.captured or {}
  if tick < c[1] or tick > c[2] or App.captured[tick] then
    return
  end
  App.captured[tick] = true
  local src = App.screen.canvas:newImageData()
  local r = App.opts.capture_rect or { 0, 0, src:getWidth(), src:getHeight() }
  local z = App.opts.capture_zoom or 1
  local out = love.image.newImageData(r[3] * z, r[4] * z)
  out:mapPixel(function(x, y)
    return src:getPixel(r[1] + math.floor(x / z), r[2] + math.floor(y / z))
  end)
  local dir = App.opts.capture_dir or love.filesystem.getSaveDirectory()
  local f = io.open(("%s/tick-%04d.png"):format(dir, tick), "wb")
  if f then
    f:write(out:encode("png"):getString())
    f:close()
  else
    print("capture: cannot write to " .. dir)
  end
end

-- Perf capture: one frame's timings (see src/app/perf.lua).
-- Durations in seconds; `f` is App.perf_f with stats already filled.
local function perf_frame(t_events, t_update, t_draw, t_stats, t_present, t_presented)
  local perf = require("src.app.perf")
  local f = App.perf_f
  f.presented = t_presented
  f.events = t_events
  f.update = t_update
  f.draw = t_draw
  f.stats_time = t_stats
  f.present = t_present
  f.overlay = App.overlay_on
  f.tick = App.loop.tick
  f.dropped = App.loop.dropped
  -- the limiter's sleep after the previous present, inside this interval
  f.limiter = App.limiter_s
  local done = perf.record(App.cap, f, App.perf_env)
  if App.cap.started and not App.sample_started then
    App.sample_started = os.date("%Y-%m-%d %H:%M:%S %z")
  end
  if not done then
    return
  end
  local _, _, flags = love.window.getMode()
  local view = require("src.render.arena_view")
  local settings = App.machine.current.post or {}
  local pw, ph = love.graphics.getPixelDimensions()
  local renderer = table.concat({ love.graphics.getRendererInfo() }, " / ")
  local rep = perf.report(App.cap, {
    vsync = flags.vsync ~= 0,
    post = ("lights=%s,bloom=%s,preset=%s,passes=%s"):format(
      settings.lights and "on" or "off",
      settings.bloom and "on" or "off",
      tostring(settings.preset),
      table.concat(view.post_report(), "+")
    ),
    window = ("%dx%d@%.2f"):format(pw, ph, love.graphics.getDPIScale()),
    native = love.system.getOS() == "OS X",
    display = ("%d of %d (%s) desktop=%dx%d"):format(App.display_info()),
    keys_ignored = App.keys_ignored,
    coverage = App.cov,
    sample_started = App.sample_started,
  })
  local lines = {}
  for _, fld in ipairs(rep.fields) do
    lines[#lines + 1] = fld[1] .. ": " .. tostring(fld[2])
  end
  lines[#lines + 1] = "renderer: " .. renderer
  lines[#lines + 1] = "os: " .. love.system.getOS()
  lines[#lines + 1] = "problems: "
    .. (#rep.problems == 0 and "none" or table.concat(rep.problems, "; "))
  local status, code = perf.status(rep, App.cap.mode)
  lines[#lines + 1] = status
  local text = table.concat(lines, "\n") .. "\n"
  local out = App.opts.perf_out
  if out then
    local fh = io.open(out, "wb")
    if fh then
      fh:write(text)
      fh:close()
    end
  else
    love.filesystem.write("perf.txt", text)
  end
  io.write(text)
  App.exit_code = code
end
App.perf_frame = perf_frame

-- The refresh rate the display mode reports (0 when unknown), read once at
-- the start of the perf sample.
function App.perf_refresh()
  local _, _, flags = love.window.getMode()
  return flags.refreshrate or 0
end

-- Whether vsync is on (as the window reports it, not as requested).
function App.perf_vsync()
  local _, _, flags = love.window.getMode()
  return flags.vsync ~= 0
end

local function smoke_report(window_image)
  local screen = App.screen
  local canvas_image = screen.canvas:newImageData()
  local png = canvas_image:encode("png"):getString()
  local out = App.opts.smoke_out
  local ok, err
  if out then
    ok, err = write_file(out, png)
  else
    ok = love.filesystem.write("smoke.png", png)
    out = love.filesystem.getSaveDirectory() .. "/smoke.png"
  end
  if not ok then
    print("SMOKE FAIL cannot write " .. tostring(out) .. ": " .. tostring(err))
    App.exit_code = 1
    return
  end
  if App.opts.smoke_window_out then
    write_file(App.opts.smoke_window_out, window_image:encode("png"):getString())
  end

  -- Logical (window points) vs physical (framebuffer pixels). On HiDPI
  -- displays they differ by the DPI scale. Scaling is defined and verified
  -- in physical pixels only; the internal canvas must stay at the
  -- configured resolution with 1 texel per internal pixel.
  local lw, lh = love.graphics.getDimensions()
  local pw, ph = love.graphics.getPixelDimensions()
  local dpi = love.graphics.getDPIScale()
  local ww, wh = window_image:getDimensions()
  local cw, ch = canvas_image:getDimensions()
  local setup = {
    canvas_w = cw,
    canvas_h = ch,
    canvas_dpi = screen.canvas:getDPIScale(),
    expected_w = screen.w,
    expected_h = screen.h,
    shot_w = ww,
    shot_h = wh,
    phys_w = pw,
    phys_h = ph,
    vp = screen.vp,
  }
  local function canvas_px(x, y)
    return canvas_image:getPixel(x, y)
  end
  local function window_px(x, y)
    return window_image:getPixel(x, y)
  end

  local problems, fields
  if screen.crt_executed then
    -- evidence capture with --review-crt: the CRT pass changes the window
    -- on purpose, so the upscale pixel check does not apply to it
    problems, fields = {}, { { "crt", "on(window pixel check not applicable: evidence capture)" } }
  elseif screen.mode == "integer" then
    problems, fields = upscale_check.run(setup, canvas_px, window_px)
  else
    local pre_image = screen.prescaled:newImageData()
    setup.pre_w, setup.pre_h = pre_image:getDimensions()
    setup.pre_dpi = screen.prescaled:getDPIScale()
    problems, fields = fit_check.run(setup, canvas_px, function(x, y)
      return pre_image:getPixel(x, y)
    end, window_px)
  end

  -- Internal pixel-art canvases (G3 R2: world, terrain cache, canopy):
  -- DPI 1 and exactly their size in texels. A canvas created at the
  -- display DPI draws identically under nearest sampling, so only this
  -- audit (and tools/check_dpi.lua) can see it.
  local internal = {}
  for _, c in ipairs(require("src.render.arena_view").internal_canvases()) do
    local name, cv, ew, eh = c[1], c[2], c[3], c[4]
    local cdpi = cv:getDPIScale()
    local tw, th = cv:getPixelDimensions()
    internal[#internal + 1] = ("%s:%dx%d@%.2f"):format(name, tw, th, cdpi)
    if cdpi ~= 1 then
      problems[#problems + 1] = ("internal_dpi:%s:%s!=1"):format(name, tostring(cdpi))
    end
    if tw ~= ew or th ~= eh then
      problems[#problems + 1] = ("internal_pixels:%s:%dx%d!=%dx%d"):format(name, tw, th, ew, eh)
    end
  end
  fields[#fields + 1] = { "internal", #internal > 0 and table.concat(internal, ",") or "-" }
  if #internal < 3 then
    problems[#problems + 1] = "internal_canvases:" .. #internal .. "<3"
  end

  -- Post stack (R3, C5): the passes this frame executed; a requested pass
  -- that fell back (a shader that did not compile) fails a normal run.
  local view = require("src.render.arena_view")
  local settings = App.machine.current.post or {}
  local executed = view.post_report()
  local want = {}
  if settings.lights then
    want[#want + 1] = "composite"
  else
    want[#want + 1] = "blit"
  end
  if settings.bloom then
    want[#want + 1] = "bloom_add"
  end
  local ran = {}
  for _, name in ipairs(executed) do
    ran[name] = true
  end
  for _, name in ipairs(want) do
    if not ran[name] then
      problems[#problems + 1] = "post_missing:" .. name
    end
  end
  for _, name in ipairs(view.post_fallbacks()) do
    problems[#problems + 1] = "post_fallback:" .. name
  end
  fields[#fields + 1] = {
    "post",
    ("lights=%s,bloom=%s,preset=%s"):format(
      settings.lights and "on" or "off",
      settings.bloom and "on" or "off",
      tostring(settings.preset)
    ),
  }
  fields[#fields + 1] = { "passes", #executed > 0 and table.concat(executed, "+") or "-" }

  -- Acceptance diagnostics (N1/N2): the debug overlay must not be in the
  -- captured frame, keys pressed during the run were ignored, and the
  -- display the window is on.
  fields[#fields + 1] = { "overlay", App.overlay_on and "on" or "off" }
  if App.overlay_on then
    problems[#problems + 1] = "debug_overlay_drawn"
  end
  fields[#fields + 1] = { "keys_ignored", App.keys_ignored }
  local d_idx, d_count = App.display_info()
  fields[#fields + 1] = { "display", ("%d/%d"):format(d_idx, d_count) }

  local info = App.machine.current.smoke_info and App.machine.current:smoke_info() or {}
  local renderer = { love.graphics.getRendererInfo() }
  local passed = #problems == 0
  local parts = {
    ("SMOKE %s ticks=%d state=%s p1=%s p2=%s hash=%s arena=%s"):format(
      passed and "OK" or "FAIL",
      App.loop.tick,
      App.machine.current_name,
      info.p1 or "-",
      info.p2 or "-",
      info.hash or "-",
      info.arena or "-"
    ),
    ("logical=%dx%d physical=%dx%d dpi=%.2f screenshot=%dx%d"):format(lw, lh, pw, ph, dpi, ww, wh),
    ("mode=%s canvas=%dx%d canvas_dpi=%.2f"):format(screen.mode, cw, ch, setup.canvas_dpi),
  }
  for _, f in ipairs(fields) do
    parts[#parts + 1] = f[1] .. "=" .. tostring(f[2])
  end
  parts[#parts + 1] = "problems=" .. (passed and "none" or table.concat(problems, ";"))
  parts[#parts + 1] = "out=" .. out
  parts[#parts + 1] = "renderer=" .. table.concat(renderer, " / ")
  parts[#parts + 1] = "os=" .. love.system.getOS()
  print(table.concat(parts, " "))
  App.exit_code = passed and 0 or 1
end

-- The CRT shader (compiled on first use; nil when it fails, logged). The
-- smoke, the render check and the HiDPI harness never run it: CRT works at
-- window resolution after the pixel-perfect upscale (G3_PLAN §10.4).
local function crt_shader()
  if App.crt == nil then
    local post = require("src.render.post")
    local sh, err = post.compile(love.graphics, "crt", { faults = App.opts.shader_faults })
    App.crt = sh or false
    if not sh then
      print("post: shader crt disabled (fallback): " .. tostring(err))
    end
  end
  return App.crt or nil
end

function App.draw()
  local settings = App.product and App.product.settings
    or App.machine.current and App.machine.current.post
  local want_crt = settings
    and settings.crt
    and (App.opts.review_crt or (not App.opts.smoke and not App.rc and not App.opts.shader_check))
  App.screen:set_crt(want_crt and crt_shader() or nil)
  App.screen:begin()
  App.machine:dispatch("draw")
  if App.product and App.machine.current_name == "arena" then
    App.product:draw()
  end
  App.screen:finish()
  local gstats = love.graphics.getStats()
  App.screen:present()

  if App.rc and not App.rc.done and App.machine.current_name == "arena" then
    App.render_check_step()
  end

  if App.opts.shader_check and not App.sc_done and App.machine.current_name == "arena" then
    App.sc_done = true
    local ok = require("src.app.shader_check").run(
      App.opts.shader_check,
      App.screen.canvas,
      App.opts.shader_faults,
      App.opts.capture_dir
    )
    App.exit_code = ok and 0 or 1
  end

  if App.opts.capture then
    capture_tick()
  end

  if App.opts.smoke and not App.smoke_done and App.loop.tick >= App.opts.smoke then
    App.smoke_done = true
    -- The screenshot is taken when this frame is presented.
    love.graphics.captureScreenshot(smoke_report)
  end

  if App.product_smoke then
    require("src.app.product_smoke").frame(App.product_smoke, App, function(name)
      local base = App.opts.smoke_out
      if base then
        base = base .. "-" .. name
        assert(write_file(base .. ".png", App.screen:capture_png()))
        love.graphics.captureScreenshot(function(pixels)
          assert(write_file(base .. "-window.png", pixels:encode("png"):getString()))
        end)
      end
    end, gstats)
  end

  if App.overlay_on then
    local pw, ph = love.graphics.getPixelDimensions()
    overlay.draw({
      fps = love.timer.getFPS(),
      frame_ms = App.stats.frame_ms,
      tick = App.loop.tick,
      ticks_last = App.stats.ticks_last,
      sim_ms = App.stats.sim_ms,
      draw_calls = gstats.drawcalls,
      texture_mb = gstats.texturememory / (1024 * 1024),
      win_w = pw,
      win_h = ph,
      dpi = love.graphics.getDPIScale(),
      mode = App.screen.mode,
      scale = App.screen.vp and App.screen.vp.scale or 0,
      p1 = App.last_frame[1],
      p2 = App.last_frame[2],
    })
  end
end

-- Render check (src/app/render_check.lua): after each drawn frame; at the
-- end of the replay, F6 through every arena with a check after each.
function App.render_check_step()
  local rc, st = App.rc, App.machine.current
  local view = require("src.render.arena_view")
  local lg = love.graphics
  if not render_check.after_draw(rc, lg, st, view.world_canvas()) then
    return
  end
  rc.done = true
  local stats = {}
  for k, v in pairs(st.pres.terrain.stats) do
    stats[k] = v
  end
  -- F6 cycles the arenas, or in stage mode the stages (G4 review P2-3),
  -- through every one and back to the first
  local cycle = st.stage and args_mod.STAGES or args_mod.ARENAS
  for _ = 1, #cycle do
    st:keypressed("f6")
    st:tick(render_check.frame(rc, math.huge))
    App.screen:begin()
    App.machine:dispatch("draw")
    App.screen:finish()
    local label = st.stage and ("stage %02d"):format(st.stage) or st.arena_name
    render_check.check_frame(rc, lg, st, view.world_canvas(), "after F6 -> " .. label)
  end
  render_check.check_cycle_end(rc, st)
  local line, ok = render_check.report(rc, stats)
  print(line)
  App.exit_code = ok and 0 or 1
end

local function toggle_fullscreen()
  love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
end

function App.keypressed(key, scancode, isrepeat)
  if App.automated then
    -- scripted input only: no shortcut may change an acceptance run (N1)
    App.keys_ignored = App.keys_ignored + 1
    print(("%s: key %s ignored (automated mode)"):format(App.automated, tostring(key)))
    return
  end
  if not App.devices.focused then
    -- unfocused (G6 C2): neither gameplay input nor an application shortcut
    return
  end
  if App.product then
    if not isrepeat then
      local arena = App.product:arena()
      if key == "f8" and arena and arena.recording and not arena.transition then
        arena:keypressed(key)
      elseif #App.product.stack > 0 or arena and arena.transition then
        App.product.input:key(key, true)
      elseif arena and key == "escape" then
        App.product.focus_pause = true
      elseif arena then
        App.devices:keypressed(key, scancode, isrepeat)
      end
    end
    return
  end
  App.devices:keypressed(key, scancode, isrepeat)
  -- Alt+Enter is the fullscreen shortcut, not the tally's Enter
  local alt_enter = key == "return"
    and (love.keyboard.isDown("lalt") or love.keyboard.isDown("ralt"))
  if not isrepeat and not alt_enter then
    local sent = key
    if key == "f6" and (love.keyboard.isDown("lshift") or love.keyboard.isDown("rshift")) then
      sent = "shift_f6" -- the development chapter jump (G7)
    end
    App.machine:dispatch("keypressed", sent)
  end
  if key == "f3" then
    App.overlay_on = not App.overlay_on
  elseif key == "f4" then
    App.screen:cycle_mode()
  elseif key == "f12" and not isrepeat then
    App.audio.cycle()
  elseif key == "f11" and not isrepeat then
    toggle_fullscreen()
  elseif
    key == "return"
    and not isrepeat
    and (love.keyboard.isDown("lalt") or love.keyboard.isDown("ralt"))
  then
    toggle_fullscreen()
  end
end

function App.keyreleased(key)
  if App.product then
    App.product.input:key(key, false)
  end
  App.devices:keyreleased(key)
end

-- Window focus (LÖVE `focus`, dispatched by App.run like every event): the
-- input lifecycle of G6_PLAN §17.3. No automatic pause: the simulation keeps
-- ticking with neutral input while the window is unfocused.
function App.focus(focused)
  App.devices:focus(focused)
  if App.product then
    App.product:focus(focused)
  end
  if App.audio then
    App.audio.focus(focused)
  end
end

function App.gamepadpressed(js, button)
  if App.product then
    local arena = App.product:arena()
    if #App.product.stack > 0 or arena and arena.transition then
      App.product.input:button(js, button, true)
      return
    end
  end
  App.devices:gamepadpressed(js, button)
end

function App.gamepadreleased(js, button)
  if App.product then
    App.product.input:button(js, button, false)
  end
  App.devices:gamepadreleased(js, button)
end

function App.joystickadded(js)
  App.devices:joystick_added(js)
end

function App.joystickremoved(js)
  App.devices:joystick_removed(js)
  if App.product then
    App.product.input:removed(js)
  end
end

-- Custom main loop: fixed-step simulation, one render per frame.
-- Refresh-rate independence (G4_PLAN §19): the simulation advances only in
-- fixed 1/60 s ticks from the accumulated wall time (src/core/loop.lua),
-- input is sampled once per tick, and the presentation advances per tick;
-- a frame only draws the current state. So the display's refresh rate,
-- vsync and the optional frame limiter change how often that state is
-- drawn, never the game.
local function finish(code)
  if App.product then
    App.product.store:flush()
  end
  App.audio.quit()
  if App.audio_log then
    App.audio_log:write("}\n")
    App.audio_log:close()
    App.audio_log = nil
  end
  return code
end

function App.run()
  -- luacheck: push ignore 143 (parseGameArguments exists in LÖVE 11 but not in the luacheck std)
  App.load(love.arg.parseGameArguments(arg))
  -- luacheck: pop
  love.timer.step()

  return function()
    local tl = love.timer.getTime()
    love.event.pump()
    for name, a, b, c, d, e, f in love.event.poll() do
      if name == "quit" then
        if App.product then
          App.product:close_request()
        else
          return finish(a or 0)
        end
      else
        local handler = App[name]
        if handler then
          handler(a, b, c, d, e, f)
        end
      end
    end

    local t0 = love.timer.getTime()
    App.frame(love.timer.step())
    local t1 = love.timer.getTime()

    if love.graphics.isActive() then
      love.graphics.origin()
      App.draw()
      local t2 = love.timer.getTime()
      if App.cap then
        love.graphics.getStats(App.perf_f.stats)
      end
      local t3 = love.timer.getTime()
      love.graphics.present()
      if App.cap and App.exit_code == nil then
        local t4 = love.timer.getTime()
        App.perf_frame(t0 - tl, t1 - t0, t2 - t1, t3 - t2, t4 - t3, t4)
        require("src.app.perf").mark_end(App.cap, love.timer.getTime())
      end
    end

    if App.exit_code ~= nil then
      return finish(App.exit_code)
    end
    if App.pacer then
      -- the optional frame limiter: wait for the next frame's start
      local s0 = love.timer.getTime()
      local wait = App.pacer:delay(s0)
      if wait > 0 then
        love.timer.sleep(wait)
      end
      App.limiter_s = love.timer.getTime() - s0
    elseif not App.perf_mode then
      love.timer.sleep(0.001) -- (perf runs measure the loop without it)
    end
  end
end

return App
