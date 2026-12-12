-- Performance capture (G3_PLAN §12.4, clarification C7; R3). Debug and
-- evidence mode only; never on in play.
--
--   love . --perf=<frames> [--arena=g3_showcase] [--window=WxH]
--          [--vsync=on|off] [--post=on|off] [--perf-out=PATH]
--   love . --soak=<seconds> ...            (the 10-minute soak: --soak=600)
--   love . --perf=<frames> --stage=2 --players=2   (the G4 stage workload)
--
-- Stage workload (G4_PLAN §15.7, C6): the real stage (AI, spawner, armor,
-- projectiles, terrain destruction, VFX, lighting) with both players driven
-- by the deterministic stage bot (src/app/stage_bot.lua); no
-- presentation-only events are injected. In this benchmark only, a stage
-- that reaches its outcome restarts on the next tick (seed + restart
-- count, the presentation's GPU resources reused). Coverage is counted over
-- the sampled ticks and judged structurally: terminal ticks above
-- COVERAGE.terminal_max_permille of the sample, an enemy cap never reached,
-- or no kills, armor hits, terrain destruction or spawns make the run an
-- invalid workload (a structural failure), whatever its timings.
--
-- Rules 2 (G5_PLAN §12): `--rules=2` runs the same workload under the G5
-- rules (the default of a benchmark stays the frozen rules-1 workload). The
-- bot also collects power-ups in line of sight, restarts begin a fresh
-- session (benchmark only), and the report adds the counters carrier_drops,
-- pickups by kind, shield_player_ticks, clock_ticks, shovel_ticks and
-- lives_lost. Its structural criteria need a carrier drop, a pickup and
-- shielded ticks; none needs the stage to be won. The workload is named
-- e.g. stage02-2p-r2.
--
-- The app runs its normal real-time loop (fixed 60 Hz simulation, one
-- render per frame) on a stress script: both players drive and fire
-- continuously, the turret fires on its period, and presentation-only
-- explosions with a bullet cancel and an impact are injected every
-- STRESS_PERIOD ticks at fixed open-ground positions (maximum particles and
-- lights; the simulation never sees them). After WARMUP frames, each frame
-- records:
--   interval   wall time between two presents (frame pacing)
--   events     CPU time of the event pump and the event handlers
--   update     CPU time of the fixed-step update (sim + presentation)
--   draw       CPU time of command submission (state draw + post + HUD +
--              upscale), up to but excluding love.graphics.present
--   present    wall time inside love.graphics.present (it blocks on vsync)
--   limiter    the optional frame limiter's sleep (--fps-limit; 0 without)
--   instrumentation  this capture's own work inside the interval: the
--              previous frame's recording and love.graphics.getStats
--   unaccounted  interval - (instrumentation + events + update + draw +
--              present + limiter): the loop's own overhead and anything the
--              process did not spend in the measured spans
--   stats      love.graphics.getStats(): draw calls, canvas switches,
--              shader switches, texture memory
-- A genuine runtime stall is never excluded: a Lua GC step runs inside the
-- allocation that triggers it, so it is part of events, update or draw; an
-- OS or driver stall is part of present or unaccounted.
--
-- missed_vsync_proxy: a frame whose interval exceeds 1.5 x the target
-- frame interval: the display refresh interval, or the frame limit's when
-- a limit below the refresh rate (or with vsync off) is active. It is a
-- CPU-side long-interval proxy measured between the returns of
-- love.graphics.present, NOT a confirmed display miss (LÖVE 11.5 has no
-- presentation feedback).
--
-- Refresh-rate independence (owner decision 2026-12-09, G4_PLAN §19): the
-- game runs at the player's refresh rate, so the report classifies the
-- run's pacing (M.pacing): fixed refresh (presenting at the rate the
-- display reports), variable or unmatched refresh (presenting at another
-- rate: VRR, or frames not held at the display rate; LÖVE 11.5 cannot tell
-- them apart, so such a run is INCOMPLETE, never PASS), an intentional
-- frame-rate limit, or uncapped. The update budget is judged over the
-- frames that ran at least one simulation tick: above 60 Hz many frames run
-- none, and counting their near-zero update time would lower the p95 (a
-- silently looser budget at a higher refresh rate).
--
-- Long intervals (N2): the TOP_N longest intervals of the sample are kept
-- in TOP_N slots preallocated by M.new, each with its frame, simulation
-- tick, elapsed time, the breakdown above and the Lua heap when the slot
-- is taken. Nothing else is read per frame: no collectgarbage call (a C
-- call in every frame breaks LuaJIT traces and adds trace memory to the
-- heap measurement); a GC step shows in the span it ran in.
--
-- The simulation must never drop a tick: the loop's dropped time stays 0
-- and ticks executed match the elapsed wall time.
-- Retained memory is measured after a controlled GC (two full cycles) at
-- the start and at the end of the sample (C7: Lua heap growth <= 256 KiB,
-- texture memory unchanged). The controlled GC is instrumentation, timed
-- on its own (controlled_gc_ms) and never part of a sampled frame: it runs
-- after the last warm-up frame's present, and the frame after it (whose
-- interval holds the GC and whose update catches up the ticks it delayed)
-- is not sampled either; the sample starts at that frame's present. The
-- end GC runs after the last sampled frame.
--
-- The warm-up frames run the same accumulation code as the sampled frames
-- and are then discarded, so most of the recording is compiled (LuaJIT
-- traces, which collectgarbage("count") includes) before the heap
-- baseline, like the game's own warm code; side traces from data-driven
-- exits may still compile later (a few KiB, counted in the growth).
--
-- Bounded storage (R3 review P2-1). The capture never retains per-frame
-- samples: the times go into fixed-size histograms and the counts into
-- running sums, all allocated by M.new before the warm-up. Recording a frame
-- only increments numbers in place, so the storage between the two heap
-- baselines is the same for 600 frames and for a 600 s soak at 120 Hz
-- (72,000 frames), and the measured growth is the game's own retained
-- memory. Percentiles are the upper edge of the nearest-rank bin: never
-- below the true value and at most one bin width above it (0.01 ms for
-- frame intervals, 0.001 ms for update and draw); a value past the last bin
-- is counted in `over` and reported by the exact maximum.
--
-- Two verdicts, never merged:
--   structural  draw calls, canvas switches, Lua heap growth, texture
--               memory: judged everywhere (the sandbox evidence)
--   timing      update (frames with a tick) and draw p95, missed vsyncs,
--               dropped sim time, the soak's longest interval: judged only
--               on the native platform (macOS);
--               elsewhere reported as NOT-JUDGED, never as a pass
-- Exit codes: 0 = everything judged passed (sandbox: structural only, with
-- timing NOT-JUDGED in the PERF line), 1 = a structural problem, 2 = a
-- native timing failure or an incomplete timing judgement.
--
-- LÖVE 11.5 has no GPU timers: every time here is CPU-side submission or
-- frame pacing, never GPU execution time. Sandbox (llvmpipe) numbers are
-- structural only (draw calls, canvas switches, allocations), never
-- performance evidence.
--
-- The statistics helpers are pure and tested (tests/app/perf_spec.lua).

local rules_mod = require("src.sim.rules")

local M = {}

M.WARMUP = 120
-- The warm-up's accumulation is discarded here and at its end.
M.WARMUP_HALF = 60
M.STRESS_PERIOD = 40
M.FAKE = 9
M.MISSED_FACTOR = 1.5
M.HEAP_GROWTH_MAX_KIB = 256
M.SOAK_MAX_INTERVAL_MS = 50
M.BUDGET = { update_p95_ms = 2, draw_p95_ms = 4, draw_calls = 100, canvas_switches = 12 }
-- Stage workload coverage gate (C6): terminal ticks at most 1 % of the
-- sampled ticks.
M.COVERAGE = { terminal_max_permille = 10 }
-- The longest frame intervals kept with their breakdown (N2).
M.TOP_N = 32
-- The numeric fields of one long-interval slot (all ms, except frame, tick,
-- elapsed_s and the heap in KiB).
M.TOP_FIELDS = {
  "interval",
  "frame",
  "tick",
  "elapsed_s",
  "instr",
  "events",
  "update",
  "draw",
  "present",
  "limiter",
  "unaccounted",
  "heap_kib",
  "rank",
}

-- Open-ground explosion sites (field pixels, the showcase arena): each
-- injected explosion takes the next one.
M.SITES = { { 60, 60 }, { 156, 108 }, { 252, 60 }, { 60, 204 }, { 156, 180 }, { 240, 216 } }

-- Histogram bins (ms): frame intervals and present times in 0.01 ms bins
-- up to 250 ms; update and draw CPU times in 0.001 ms bins up to 25 ms.
M.HIST = {
  interval = { width = 0.01, limit = 250 },
  update = { width = 0.001, limit = 25 },
  draw = { width = 0.001, limit = 25 },
  present = { width = 0.01, limit = 250 },
}

-- A fixed-size histogram: every bin exists from the start, so adding a
-- value never allocates.
-- Bin i holds [(i-1)/scale, i/scale) with scale = 1/width bins per ms
-- (an integer, so the edges are exact).
function M.hist_new(width, limit)
  local scale = math.floor(1 / width + 0.5)
  local nbins = math.floor(limit * scale + 0.5)
  local counts = {}
  for i = 1, nbins do
    counts[i] = 0
  end
  return {
    width = width,
    scale = scale,
    nbins = nbins,
    counts = counts,
    over = 0,
    n = 0,
    sum = 0,
    max = 0,
  }
end

-- (math.max instead of branches: fewer LuaJIT side traces)
function M.hist_add(h, v)
  v = math.max(v, 0)
  local i = math.floor(v * h.scale) + 1
  if i > h.nbins then
    h.over = h.over + 1
  else
    h.counts[i] = h.counts[i] + 1
  end
  h.n = h.n + 1
  h.sum = h.sum + v
  h.max = math.max(h.max, v)
end

-- p-th percentile (0..100), nearest rank: the upper edge of the bin holding
-- the k-th smallest value, capped by the exact maximum (>= the true value,
-- at most one bin width above it); in the overflow, the exact maximum.
function M.hist_percentile(h, p)
  if h.n == 0 then
    return 0
  end
  local k = math.max(1, math.min(h.n, math.ceil(p / 100 * h.n)))
  local cum = 0
  for i = 1, h.nbins do
    cum = cum + h.counts[i]
    if cum >= k then
      return math.min(i / h.scale, h.max)
    end
  end
  return h.max
end

-- Summary of a histogram: n, mean, p50, p95, p99, max, over.
function M.hist_summary(h)
  return {
    n = h.n,
    mean = h.n > 0 and h.sum / h.n or 0,
    p50 = M.hist_percentile(h, 50),
    p95 = M.hist_percentile(h, 95),
    p99 = M.hist_percentile(h, 99),
    max = h.max,
    over = h.over,
  }
end

-- A running count summary (draw calls, switches): n, sum, max.
local function counter()
  return { n = 0, sum = 0, max = 0 }
end

local function count_add(c, v)
  c.n = c.n + 1
  c.sum = c.sum + v
  c.max = math.max(c.max, v)
end

local function count_mean(c)
  return c.n > 0 and c.sum / c.n or 0
end

-- The missed-vsync limit (ms) for a refresh rate (Hz).
function M.missed_limit(refresh_hz, factor)
  return 1000 / refresh_hz * (factor or M.MISSED_FACTOR)
end

-- The intended presentation rate (Hz) a run's frame pacing is judged
-- against: the frame limit when one is active below the refresh rate (or
-- with vsync off, or an unknown refresh rate), else the reported refresh
-- rate (60 when the display reports none; the proxy is then not judged).
function M.limit_active(refresh, vsync, limit)
  return (limit or 0) > 0 and (not vsync or refresh <= 0 or limit < refresh)
end

function M.target_hz(refresh, vsync, limit)
  if M.limit_active(refresh, vsync, limit) then
    return limit
  end
  return refresh > 0 and refresh or 60
end

-- Within 5 % of a rate.
local function near(hz, want)
  return hz ~= nil and math.abs(hz - want) <= 0.05 * want
end

-- The pacing of a run (pure): refresh = the rate the display mode reports
-- (0: unknown), vsync, limit (Hz, 0: none), measured_hz (from the median
-- frame interval) and mean_hz (frames per second over the sample).
-- Returns { kind = "fixed" | "variable" | "limit" | "uncapped" | "unknown",
-- target_hz (nil when not judged), text }.
function M.pacing(refresh, vsync, limit, measured_hz, mean_hz)
  limit = limit or 0
  local meas = measured_hz and ("%.1f Hz"):format(measured_hz) or "n/a"
  local mean = ("%.1f Hz"):format(mean_hz or 0)
  if M.limit_active(refresh, vsync, limit) then
    return {
      kind = "limit",
      target_hz = limit,
      text = ("frame-rate limit %d Hz (intentional; vsync %s, display %s): mean %s"):format(
        limit,
        vsync and "on" or "off",
        refresh > 0 and ("%d Hz"):format(refresh) or "rate unknown",
        mean
      ),
    }
  elseif not vsync then
    return {
      kind = "uncapped",
      text = ("uncapped: vsync off, no frame-rate limit (mean %s)"):format(mean),
    }
  elseif refresh <= 0 then
    return {
      kind = "unknown",
      text = ("unknown: vsync on, the display reported no refresh rate (measured %s)"):format(meas),
    }
  elseif near(measured_hz, refresh) then
    return {
      kind = "fixed",
      target_hz = refresh,
      text = ("fixed refresh: presenting at the display's %d Hz (measured %s)"):format(
        refresh,
        meas
      ),
    }
  end
  return {
    kind = "variable",
    target_hz = refresh,
    text = (
      "variable or unmatched refresh: measured %s on a display reporting %d Hz"
      .. " (variable refresh, or frames not held at the display rate:"
      .. " LÖVE 11.5 cannot tell them apart)"
    ):format(meas, refresh),
  }
end

-- The stress input of tick t: P1 and P2 sweep up and down their lanes and
-- fire every 8 ticks (held 3 ticks), out of phase.
function M.stress_frame(t)
  local phase = math.floor(t / 90) % 2
  local function fire(offset)
    local k = (t + offset) % 8
    return k < 3, k == 0
  end
  local f1, p1 = fire(0)
  local f2, p2 = fire(4)
  return {
    { dir = phase == 0 and "up" or "down", fire = f1, fire_pressed = p1, pause_pressed = false },
    { dir = phase == 0 and "down" or "up", fire = f2, fire_pressed = p2, pause_pressed = false },
  }
end

-- Presentation-only stress events for tick t (an explosion at the next
-- site, a cancel and an impact). Returns the events and the world the
-- effects read (a read-only proxy with a fake, absent player at the site).
function M.stress_events(t, events, world)
  if t % M.STRESS_PERIOD ~= 0 then
    return events, world
  end
  local site = M.SITES[(t / M.STRESS_PERIOD) % #M.SITES + 1]
  local ux, uy = math.floor(site[1] * 256 / 24), math.floor(site[2] * 256 / 24)
  local tanks = {}
  for i, tk in ipairs(world.tanks) do
    tanks[i] = tk
  end
  tanks[M.FAKE] = { id = M.FAKE, kind = "player", x = ux, y = uy, size = 256, present = false }
  local out = {}
  for i, e in ipairs(events) do
    out[i] = e
  end
  out[#out + 1] = {
    type = "tank_hit",
    tank = M.FAKE,
    by = 1,
    bullet = -t,
    friendly = false,
    x = ux + 128,
    y = uy + 250,
  }
  out[#out + 1] = { type = "bullet_cancel", a = -t, b = -t - 1, x = ux + 600, y = uy }
  out[#out + 1] = {
    type = "bullet_hit_solid",
    bullet = -t - 2,
    kind = "solid",
    terrain = "steel",
    x = ux - 400,
    y = uy + 128,
  }
  return out, setmetatable({ tanks = tanks }, { __index = world })
end

-- The workload name of a stage benchmark, e.g. "stage02-2p" (rules 1, the
-- frozen G4 workload), "stage02-2p-r2" (rules 2, G5) or "stage02-2p-r3" (rules 3, G6).
function M.workload_name(stage, players, rules)
  return ("stage%02d-%dp%s"):format(
    stage,
    players,
    rules_mod.has_progression(rules) and ("-r%d"):format(rules) or ""
  )
end

-- A new stage-workload coverage record (all fields preallocated: counting
-- never grows a table).
-- `rules` = 2 adds the G5 counters (carrier drops, pickups by kind, shield,
-- Clock and Shovel time, lives lost) and their structural criteria.
function M.coverage_new(name, rules)
  local kinds = {}
  for _, k in ipairs(require("src.sim.powerups").KINDS) do
    kinds[k] = 0
  end
  return {
    rules = rules or 1,
    drops = 0,
    drops_failed = 0,
    pickups = 0,
    pickup_kinds = kinds,
    shield_ticks = 0,
    clock_ticks = 0,
    shovel_ticks = 0,
    lives_lost = 0,
    workload = name,
    ticks = 0,
    active_ticks = 0,
    terminal_ticks = 0,
    restarts = 0,
    occupancy_sum = 0,
    occupancy_max = 0,
    cap = 0,
    cap_ticks = 0,
    shots = 0,
    kills = 0,
    armor_hits = 0,
    player_hits = 0,
    spawns = 0,
    cells = 0,
    hq_hits = 0,
    victories = 0,
    defeats = 0,
    world = nil, -- the last world seen (a new one means a restart)
  }
end

-- Counts one simulated tick of the stage workload: its world (read only)
-- and its drained events. `sampling` is false during the warm-up, whose
-- ticks are not counted (restarts are always tracked).
function M.coverage_tick(cov, world, events, sampling)
  if cov.world and cov.world ~= world then
    if sampling then
      cov.restarts = cov.restarts + 1
    end
  end
  cov.world = world
  if not sampling then
    return
  end
  cov.ticks = cov.ticks + 1
  if world.outcome then
    cov.terminal_ticks = cov.terminal_ticks + 1
  else
    cov.active_ticks = cov.active_ticks + 1
  end
  local n = 0
  for _, t in ipairs(world.tanks) do
    if t.kind == "enemy" then
      n = n + 1
    end
  end
  cov.occupancy_sum = cov.occupancy_sum + n
  if n > cov.occupancy_max then
    cov.occupancy_max = n
  end
  cov.cap = world.spawner.cap
  if n >= cov.cap then
    cov.cap_ticks = cov.cap_ticks + 1
  end
  local prog = world.prog
  if prog then
    for _, t in ipairs(world.tanks) do
      if t.kind == "player" and t.shield > 0 then
        cov.shield_ticks = cov.shield_ticks + 1
      end
    end
    if prog.clock > 0 then
      cov.clock_ticks = cov.clock_ticks + 1
    end
    if prog.shovel.left > 0 then
      cov.shovel_ticks = cov.shovel_ticks + 1
    end
  end
  for _, e in ipairs(events) do
    local k = e.type
    if k == "shot" then
      cov.shots = cov.shots + 1
    elseif k == "tank_destroyed" then
      cov.kills = cov.kills + 1
    elseif k == "tank_hit" and not e.friendly then
      if e.archetype == "armor" then
        cov.armor_hits = cov.armor_hits + 1
      elseif not e.archetype then
        cov.player_hits = cov.player_hits + 1
      end
    elseif k == "tank_spawn" then
      cov.spawns = cov.spawns + 1
    elseif k == "terrain_destroyed" then
      cov.cells = cov.cells + #e.cells
    elseif k == "bullet_hit_hq" then
      cov.hq_hits = cov.hq_hits + 1
    elseif k == "stage_clear" then
      cov.victories = cov.victories + 1
    elseif k == "game_over" then
      cov.defeats = cov.defeats + 1
    elseif k == "powerup_spawned" then
      cov.drops = cov.drops + 1
    elseif k == "powerup_failed" then
      cov.drops_failed = cov.drops_failed + 1
    elseif k == "powerup_taken" then
      cov.pickups = cov.pickups + 1
      cov.pickup_kinds[e.kind] = cov.pickup_kinds[e.kind] + 1
    elseif k == "player_life_lost" then
      cov.lives_lost = cov.lives_lost + 1
    end
  end
end

-- Coverage problems of a stage workload (structural, C6).
function M.coverage_problems(cov)
  local out = {}
  local function need(cond, msg)
    if not cond then
      out[#out + 1] = "invalid workload " .. cov.workload .. ": " .. msg
    end
  end
  need(cov.ticks > 0, "no sampled ticks")
  need(
    cov.terminal_ticks * 1000 <= cov.ticks * M.COVERAGE.terminal_max_permille,
    ("terminal ticks %d of %d > %d permille"):format(
      cov.terminal_ticks,
      cov.ticks,
      M.COVERAGE.terminal_max_permille
    )
  )
  need(
    cov.cap > 0 and cov.occupancy_max >= cov.cap,
    ("the enemy cap %d was never reached (max %d)"):format(cov.cap, cov.occupancy_max)
  )
  need(cov.kills > 0, "no enemy destroyed")
  need(cov.armor_hits > 0, "no armor hit")
  need(cov.cells > 0, "no terrain destroyed")
  need(cov.spawns > 0, "no enemy spawned")
  if rules_mod.has_progression(cov.rules) then
    -- rules 2 and later (G5): the progression systems really ran. Nothing here needs
    -- the stage to be won.
    need(cov.drops > 0, "no carrier dropped a power-up")
    need(cov.pickups > 0, "no power-up collected")
    need(cov.shield_ticks > 0, "no shielded player tick")
  end
  return out
end

-- The stage bot of the workload (src/app/stage_bot.lua; pure, no love).
-- Under rules 2 it also collects power-ups in line of sight.
function M.stage_bot_new(rules)
  return require("src.app.stage_bot").new({ collect = rules_mod.has_progression(rules) })
end

-- The workload's InputFrame for the next tick of stage world `world`.
function M.stage_frame(bot, world)
  local frame = require("src.app.stage_bot").frame(bot, world)
  frame[1].pause_pressed = false
  frame[2].pause_pressed = false
  return frame
end

-- A capture: mode "perf" (frames after warm-up) or "soak" (seconds). Every
-- field the recording writes exists here, so recording never grows a table.
function M.new(opts)
  local H = M.HIST
  local top = {}
  for i = 1, M.TOP_N do
    local slot = {}
    for _, k in ipairs(M.TOP_FIELDS) do
      slot[k] = 0
    end
    top[i] = slot
  end
  return {
    mode = opts.soak and "soak" or "perf",
    frames = opts.perf or 0,
    seconds = opts.soak or 0,
    seen = 0,
    started = false,
    target_frames = math.huge,
    target_seconds = math.huge,
    interval = M.hist_new(H.interval.width, H.interval.limit),
    update = M.hist_new(H.update.width, H.update.limit),
    draw = M.hist_new(H.draw.width, H.draw.limit),
    present = M.hist_new(H.present.width, H.present.limit),
    events = counter(),
    instr = counter(),
    unaccounted = counter(),
    limiter = counter(),
    -- frames that ran no simulation tick (not in the update histogram)
    idle_frames = 0,
    last_tick = nil,
    fps_limit = opts.fps_limit or 0,
    vsync_on = true,
    target_hz = 60,
    top = top,
    top_used = 0,
    top_min = 1,
    gc_start_ms = -1,
    gc_end_ms = -1,
    prev_end = 0,

    overlay_frames = 0,
    drawcalls = counter(),
    canvas = counter(),
    shader = counter(),
    refresh = 60,
    refresh_reported = 0,
    missed_limit = M.missed_limit(60),
    missed = 0,
    last_present = 0,
    t_start = 0,
    t_end = 0,
    tick_start = 0,
    tick_end = 0,
    dropped_start = 0,
    dropped_end = 0,
    tex_start = 0,
    tex_end = 0,
    heap_start = 0,
    heap_end = 0,
  }
end

-- Keeps the longest intervals in the preallocated slots, ranked at the
-- interval histogram's resolution (0.01 ms; the kept values are exact): a
-- new interval takes a free slot, or replaces the lowest-ranked kept one
-- if it ranks strictly higher (ties keep the earlier frame). Never
-- allocates.
local function top_slot(cap, rank)
  local top = cap.top
  if cap.top_used < M.TOP_N then
    cap.top_used = cap.top_used + 1
    return top[cap.top_used]
  end
  local m = top[cap.top_min]
  if rank > m.rank then
    return m
  end
  return nil
end

-- The slot to evict next (once all are used): the lowest rank, and among
-- equal ranks the latest frame (so ties keep the earlier frames).
local function top_refresh_min(cap)
  if cap.top_used < M.TOP_N then
    return
  end
  local top = cap.top
  local mi = 1
  for i = 2, M.TOP_N do
    local a, b = top[i], top[mi]
    if a.rank < b.rank or (a.rank == b.rank and a.frame > b.frame) then
      mi = i
    end
  end
  cap.top_min = mi
end

-- Records one frame (times in seconds). Returns true when the capture is
-- complete. Frame fields: presented (the clock right after
-- love.graphics.present returned), update and draw (CPU durations), and
-- optionally events, present and stats_time (durations: the event pump and
-- handlers, love.graphics.present, love.graphics.getStats), overlay (the
-- debug overlay was drawn), tick, dropped and stats.
-- `env.gc` is collectgarbage (tests may inject a counter), `env.refresh`, if
-- given, returns the refresh rate the display reports (0 when unknown; read
-- once, at the start of the sample) and `env.clock`, if given, is the clock
-- (love.timer.getTime) that times the controlled GC. The caller reports the
-- clock after its own recording work with M.mark_end.
-- Accumulates one frame into the capture: the same code for the warm-up
-- frames (so it is compiled and warm, as in the game, before the baselines)
-- and for the sampled frames.
local function accumulate(cap, f, env, prev, prev_tick)
  local interval = (f.presented - prev) * 1000
  local update, draw = f.update * 1000, f.draw * 1000
  local events, present = (f.events or 0) * 1000, (f.present or 0) * 1000
  local limiter = (f.limiter or 0) * 1000
  -- the previous record (after `prev`) and this frame's getStats
  local instr = (f.stats_time or 0) * 1000
  if cap.prev_end > prev then
    instr = instr + (cap.prev_end - prev) * 1000
  end
  local unaccounted = interval - instr - events - update - draw - present - limiter
  M.hist_add(cap.interval, interval)
  -- the update budget is per frame that ran the simulation (a frame
  -- without a tick only polls the accumulator); unknown tick: counted
  if f.tick == nil or f.tick ~= prev_tick then
    M.hist_add(cap.update, update)
  else
    cap.idle_frames = cap.idle_frames + 1
  end
  M.hist_add(cap.draw, draw)
  M.hist_add(cap.present, present)
  count_add(cap.events, events)
  count_add(cap.instr, instr)
  count_add(cap.unaccounted, unaccounted)
  count_add(cap.limiter, limiter)
  if interval > cap.missed_limit then
    cap.missed = cap.missed + 1
  end
  if f.overlay then
    cap.overlay_frames = cap.overlay_frames + 1
  end
  local rank = math.floor(interval * cap.interval.scale)
  local slot = top_slot(cap, rank)
  if slot then
    slot.rank = rank
    slot.interval = interval
    slot.frame = cap.interval.n
    slot.tick = f.tick
    slot.elapsed_s = f.presented - cap.t_start
    slot.instr = instr
    slot.events = events
    slot.update = update
    slot.draw = draw
    slot.present = present
    slot.limiter = limiter
    slot.unaccounted = unaccounted
    slot.heap_kib = env.gc("count") -- read only for a kept frame
    top_refresh_min(cap)
  end
  count_add(cap.drawcalls, f.stats.drawcalls)
  count_add(cap.canvas, f.stats.canvasswitches)
  count_add(cap.shader, f.stats.shaderswitches)
  cap.tex_end = f.stats.texturememory
  cap.tick_end = f.tick
  cap.dropped_end = f.dropped
  cap.t_end = f.presented
end

-- Zeroes every accumulator in place (the end of the warm-up).
local function reset(cap)
  for _, h in ipairs({ cap.interval, cap.update, cap.draw, cap.present }) do
    local counts = h.counts
    for i = 1, h.nbins do
      counts[i] = 0
    end
    h.over, h.n, h.sum, h.max = 0, 0, 0, 0
  end
  for _, c in ipairs({
    cap.events,
    cap.instr,
    cap.unaccounted,
    cap.limiter,
    cap.drawcalls,
    cap.canvas,
    cap.shader,
  }) do
    c.n, c.sum, c.max = 0, 0, 0
  end
  for _, slot in ipairs(cap.top) do
    for _, k in ipairs(M.TOP_FIELDS) do
      slot[k] = 0
    end
  end
  cap.top_used, cap.top_min = 0, 1
  cap.missed, cap.overlay_frames, cap.idle_frames = 0, 0, 0
end

function M.record(cap, f, env)
  cap.seen = cap.seen + 1
  local prev = cap.last_present
  cap.last_present = f.presented
  local prev_tick = cap.last_tick
  cap.last_tick = f.tick
  local seen = cap.seen
  if seen == 1 then
    return false -- no previous present yet
  elseif seen == M.WARMUP_HALF or seen == M.WARMUP + 1 then
    -- discard what the warm-up accumulated (twice, so every branch of the
    -- recording has run warm, as in the sample)
    reset(cap)
    if seen == M.WARMUP_HALF then
      return false
    end
    -- end of the warm-up: the controlled GC and the heap baseline
    -- (instrumentation, timed on its own)
    local g0 = env.clock and env.clock() or 0
    env.gc("collect")
    env.gc("collect")
    cap.heap_start = env.gc("count")
    if env.clock then
      cap.gc_start_ms = (env.clock() - g0) * 1000
    end
    return false
  elseif seen == M.WARMUP + 2 then
    -- the frame after the controlled GC: its interval holds the GC and its
    -- update catches up the ticks the GC delayed, so it is not sampled; the
    -- sample (intervals, elapsed time, ticks, dropped time, texture memory,
    -- the refresh rate) starts at its present
    cap.started = true
    local reported = env.refresh and env.refresh() or 0
    cap.refresh_reported = reported
    cap.refresh = reported > 0 and reported or 60
    if env.vsync then
      cap.vsync_on = env.vsync() and true or false
    end
    cap.target_hz = M.target_hz(reported, cap.vsync_on, cap.fps_limit)
    cap.missed_limit = M.missed_limit(cap.target_hz)
    cap.tex_start = f.stats.texturememory
    cap.t_start = f.presented
    cap.tick_start = f.tick
    cap.dropped_start = f.dropped
    cap.target_frames = cap.frames
    cap.target_seconds = cap.seconds
    return false
  end
  -- warm-up and sample alike (the warm-up's targets cannot be reached)
  accumulate(cap, f, env, prev, prev_tick)
  local done
  if cap.mode == "soak" then
    done = cap.t_end - cap.t_start >= cap.target_seconds
  else
    done = cap.interval.n >= cap.target_frames
  end
  if done then
    local g0 = env.clock and env.clock() or 0
    env.gc("collect")
    env.gc("collect")
    cap.heap_end = env.gc("count")
    if env.clock then
      cap.gc_end_ms = (env.clock() - g0) * 1000
    end
  end
  return done
end

-- The clock when the caller's recording work for the last frame ended (it
-- is charged to the next interval as instrumentation).
function M.mark_end(cap, t)
  cap.prev_end = t
end

-- The kept long intervals, longest first by rank (0.01 ms; ties: earlier frame first).
function M.long_intervals(cap)
  local list = {}
  for i = 1, cap.top_used do
    list[i] = cap.top[i]
  end
  table.sort(list, function(a, b)
    if a.rank ~= b.rank then
      return a.rank > b.rank
    end
    return a.frame < b.frame
  end)
  return list
end

-- The parts of a frame interval, in the order ties are resolved.
local PARTS = { "instr", "events", "update", "draw", "present", "limiter", "unaccounted" }

-- The largest component of a long interval's breakdown.
function M.dominant(e)
  local best, name = -math.huge, nil
  for _, k in ipairs(PARTS) do
    if e[k] > best then
      best, name = e[k], k
    end
  end
  return name
end

-- The capture's report:
--   fields     { {name, text}, ... } for the report file
--   problems   structural problems (judged everywhere)
--   timing     { verdict = "PASS" | "FAIL" | "INCOMPLETE" | "NOT-JUDGED",
--                failures = {...}, notes = {...} }
-- `info`: vsync (bool), post settings text, window, native (bool: the
-- acceptance platform, macOS) and, optionally, display (text: the active
-- display and the display count) and keys_ignored (keyboard events the
-- automated mode ignored).
function M.report(cap, info)
  local iv = M.hist_summary(cap.interval)
  local up = M.hist_summary(cap.update)
  local dr = M.hist_summary(cap.draw)
  local dc, cs, ss = cap.drawcalls, cap.canvas, cap.shader
  local elapsed = cap.t_end - cap.t_start
  local ticks = cap.tick_end - cap.tick_start
  local dropped = cap.dropped_end - cap.dropped_start
  local heap_kib = cap.heap_end - cap.heap_start
  local problems = {}
  local function check(cond, msg)
    if not cond then
      problems[#problems + 1] = msg
    end
  end
  check(iv.n > 0, "no frames sampled")
  check(
    dc.max <= M.BUDGET.draw_calls,
    ("draw calls max %d > %d"):format(dc.max, M.BUDGET.draw_calls)
  )
  check(
    cs.max <= M.BUDGET.canvas_switches,
    ("canvas switches max %d > %d"):format(cs.max, M.BUDGET.canvas_switches)
  )
  check(
    heap_kib <= M.HEAP_GROWTH_MAX_KIB,
    ("Lua heap grew %.1f KiB > %d KiB after GC"):format(heap_kib, M.HEAP_GROWTH_MAX_KIB)
  )
  check(cap.tex_end == cap.tex_start, "texture memory changed")
  check(
    cap.overlay_frames == 0,
    ("debug overlay drawn in %d sampled frames"):format(cap.overlay_frames)
  )
  local cov = info.coverage
  if cov then
    for _, p in ipairs(M.coverage_problems(cov)) do
      problems[#problems + 1] = p
    end
  end

  -- Timing budgets (C7): native evidence only.
  local measured_hz = (info.vsync and iv.p50 > 0) and 1000 / iv.p50 or nil
  local mean_hz = iv.mean > 0 and 1000 / iv.mean or 0
  local pacing = M.pacing(cap.refresh_reported, info.vsync, cap.fps_limit, measured_hz, mean_hz)
  local failures, notes = {}, {}
  local function judge(cond, msg)
    if not cond then
      failures[#failures + 1] = msg
    end
  end
  judge(
    up.p95 <= M.BUDGET.update_p95_ms,
    ("update p95 %.3f ms > %d ms"):format(up.p95, M.BUDGET.update_p95_ms)
  )
  judge(
    dr.p95 <= M.BUDGET.draw_p95_ms,
    ("draw submission p95 %.3f ms > %d ms"):format(dr.p95, M.BUDGET.draw_p95_ms)
  )
  judge(dropped == 0, ("sim dropped %.3f s (accumulator clamped)"):format(dropped))
  if pacing.kind == "limit" then
    -- an intentional frame-rate limit: paced against the limit's interval
    judge(
      cap.missed <= 0.001 * iv.n,
      ("missed-frame proxy %d of %d > 0.1%% (frame limit %d Hz)"):format(
        cap.missed,
        iv.n,
        cap.fps_limit
      )
    )
    if not near(mean_hz, cap.fps_limit) then
      notes[#notes + 1] = ("the %d Hz frame limit was not held: mean %.1f Hz"):format(
        cap.fps_limit,
        mean_hz
      )
    end
  elseif info.vsync then
    if cap.refresh_reported <= 0 then
      notes[#notes + 1] = "missed-vsync proxy not judged: the display reported no refresh rate"
    else
      judge(
        cap.missed <= 0.001 * iv.n,
        ("missed-vsync proxy %d of %d > 0.1%%"):format(cap.missed, iv.n)
      )
      if measured_hz and math.abs(measured_hz - cap.refresh) > 0.05 * cap.refresh then
        local fmt = "measured %.1f Hz differs from the reported %d Hz:"
          .. " the missed-vsync limit may not match the real refresh"
          .. " (variable or unmatched refresh)"
        notes[#notes + 1] = fmt:format(measured_hz, cap.refresh)
      end
    end
  end
  if cap.mode == "soak" then
    judge(
      iv.max <= M.SOAK_MAX_INTERVAL_MS,
      ("soak: frame interval %.1f ms > %d ms"):format(iv.max, M.SOAK_MAX_INTERVAL_MS)
    )
  end
  local verdict
  if not info.native then
    verdict = "NOT-JUDGED"
  elseif #failures > 0 then
    verdict = "FAIL"
  elseif #notes > 0 then
    verdict = "INCOMPLETE"
  else
    verdict = "PASS"
  end
  local timing = { verdict = verdict, failures = failures, notes = notes }

  local function over(s)
    return s.over > 0 and (" over_limit=%d"):format(s.over) or ""
  end
  local pr = M.hist_summary(cap.present)
  local function gc_ms(v)
    return v >= 0 and ("%.3f"):format(v) or "n/a"
  end
  local function mean_max(c)
    return ("mean=%.3f max=%.3f"):format(count_mean(c), c.n > 0 and c.max or 0)
  end
  local timing_text
  if verdict == "NOT-JUDGED" then
    timing_text = "NOT-JUDGED (not the native platform: sandbox numbers are not timing evidence)"
  else
    local parts = { verdict }
    for _, m in ipairs(failures) do
      parts[#parts + 1] = m
    end
    for _, m in ipairs(notes) do
      parts[#parts + 1] = m
    end
    timing_text = table.concat(parts, "; ")
  end
  local fields = {
    { "mode", cap.mode },
    { "workload", cov and cov.workload or "arena-stress" },
    { "frames", iv.n },
    {
      "warmup",
      ("%d (+ the controlled-GC frame and the frame after it, not sampled)"):format(M.WARMUP),
    },
    { "seconds", ("%.1f"):format(elapsed) },
    -- the local wall-clock time of the sample's start, so a long
    -- interval's elapsed_s can be matched with the system's own logs
    { "sample_started", info.sample_started or "n/a" },
    {
      "refresh_hz",
      cap.refresh_reported > 0 and ("%d (reported by the display mode)"):format(
        cap.refresh_reported
      ) or "60 (ASSUMED: the display reported no refresh rate)",
    },
    {
      "refresh_measured_hz",
      measured_hz and ("%.1f (from the median frame interval)"):format(measured_hz)
        or "n/a (vsync off)",
    },
    { "vsync", info.vsync and "on" or "off" },
    {
      "fps_limit",
      cap.fps_limit > 0
          and ("%d Hz (optional application frame limiter, src/core/pacer.lua)"):format(
            cap.fps_limit
          )
        or "off",
    },
    { "pacing", pacing.text },
    { "post", info.post },
    { "window", info.window },
    {
      "interval_ms",
      ("mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f%s"):format(
        iv.mean,
        iv.p50,
        iv.p95,
        iv.p99,
        iv.max,
        over(iv)
      ),
    },
    { "fps_mean", ("%.1f"):format(iv.mean > 0 and 1000 / iv.mean or 0) },
    {
      "missed_vsync_proxy",
      (
        "%d (%.3f%%, limit %.2f ms; CPU-side present-to-present intervals over the limit,"
        .. " not confirmed display misses)"
      ):format(cap.missed, iv.n > 0 and 100 * cap.missed / iv.n or 0, cap.missed_limit),
    },
    {
      "update_ms",
      ("p50=%.3f p95=%.3f max=%.3f%s (frames that ran a tick; %d of %d frames ran none)"):format(
        up.p50,
        up.p95,
        up.max,
        over(up),
        cap.idle_frames,
        iv.n
      ),
    },
    {
      "draw_submit_ms",
      ("p50=%.3f p95=%.3f max=%.3f%s"):format(dr.p50, dr.p95, dr.max, over(dr)),
    },
    {
      "present_ms",
      ("p50=%.2f p95=%.2f max=%.2f%s (wall time in love.graphics.present)"):format(
        pr.p50,
        pr.p95,
        pr.max,
        over(pr)
      ),
    },
    { "events_ms", mean_max(cap.events) },
    { "instrumentation_ms", mean_max(cap.instr) .. " (recording + getStats, inside the interval)" },
    { "unaccounted_ms", mean_max(cap.unaccounted) },
    {
      "limiter_ms",
      cap.fps_limit > 0 and (mean_max(cap.limiter) .. " (the frame limiter's sleep)") or "n/a",
    },
    {
      "controlled_gc_ms",
      ("start=%s end=%s (2 full cycles each; instrumentation, never a frame interval)"):format(
        gc_ms(cap.gc_start_ms),
        gc_ms(cap.gc_end_ms)
      ),
    },
    { "draw_calls", ("mean=%.1f max=%d"):format(count_mean(dc), dc.max) },
    { "canvas_switches", ("mean=%.1f max=%d"):format(count_mean(cs), cs.max) },
    { "shader_switches", ("mean=%.1f max=%d"):format(count_mean(ss), ss.max) },
    { "texture_mib", ("%.2f"):format(cap.tex_end / 1048576) },
    { "lua_heap_growth_kib", ("%.1f"):format(heap_kib) },
    {
      "sim_ticks",
      ("%d in %.2f s (%.2f Hz), dropped %.3f s"):format(
        ticks,
        elapsed,
        elapsed > 0 and ticks / elapsed or 0,
        dropped
      ),
    },
    { "display", info.display or "n/a" },
    {
      "overlay",
      cap.overlay_frames == 0 and "off" or ("ON in %d frames"):format(cap.overlay_frames),
    },
    { "keys_ignored", tostring(info.keys_ignored or 0) },
    {
      "stats_storage",
      (
        "bounded: %d histogram bins + 7 counters + %d long-interval slots,"
        .. " preallocated before the warm-up"
      ):format(
        cap.interval.nbins + cap.update.nbins + cap.draw.nbins + cap.present.nbins,
        M.TOP_N
      ),
    },
    {
      "percentiles",
      ("nearest rank, upper bin edge: interval +%.2f ms, update/draw +%.3f ms at most"):format(
        cap.interval.width,
        cap.update.width
      ),
    },
    { "structural", #problems == 0 and "OK" or "FAIL" },
    { "timing_budgets", timing_text },
  }
  -- Long intervals (N2): the kept slots, longest first, each with its
  -- breakdown; then how many of those over the missed limit each component
  -- dominates.
  local long = M.long_intervals(cap)
  local dom = {
    instr = 0,
    events = 0,
    update = 0,
    draw = 0,
    present = 0,
    limiter = 0,
    unaccounted = 0,
  }
  local over_limit = 0
  for _, e in ipairs(long) do
    if e.interval > cap.missed_limit then
      over_limit = over_limit + 1
      local k = M.dominant(e)
      dom[k] = dom[k] + 1
    end
  end
  fields[#fields + 1] = {
    "long_intervals",
    (
      "%d kept of %d frames (the longest; %d preallocated slots); %d of all frames over the"
      .. " %.2f ms limit, %d of them kept; largest part of the kept ones over the limit:"
      .. " present=%d unaccounted=%d update=%d draw=%d events=%d instrumentation=%d%s"
    ):format(
      #long,
      iv.n,
      M.TOP_N,
      cap.missed,
      cap.missed_limit,
      over_limit,
      dom.present,
      dom.unaccounted,
      dom.update,
      dom.draw,
      dom.events,
      dom.instr,
      cap.fps_limit > 0 and (" limiter=%d"):format(dom.limiter) or ""
    ),
  }
  for i, e in ipairs(long) do
    fields[#fields + 1] = {
      ("long_interval_%02d"):format(i),
      (
        "interval=%.3f frame=%d tick=%d elapsed_s=%.3f instrumentation=%.3f events=%.3f"
        .. " update=%.3f draw=%.3f present=%.3f%s unaccounted=%.3f heap_kib=%.1f"
      ):format(
        e.interval,
        e.frame,
        e.tick,
        e.elapsed_s,
        e.instr,
        e.events,
        e.update,
        e.draw,
        e.present,
        cap.fps_limit > 0 and (" limiter=%.3f"):format(e.limiter) or "",
        e.unaccounted,
        e.heap_kib
      ),
    }
  end
  if cov then
    -- stage workload coverage (C6): sampled ticks only, the monotonic count
    local mean = cov.ticks > 0 and cov.occupancy_sum / cov.ticks or 0
    fields[#fields + 1] = { "active_ticks", cov.active_ticks }
    fields[#fields + 1] = { "terminal_ticks", cov.terminal_ticks }
    fields[#fields + 1] = { "restarts", cov.restarts }
    fields[#fields + 1] = {
      "occupancy",
      ("mean %.2f max %d cap %d ticks_at_cap %d"):format(
        mean,
        cov.occupancy_max,
        cov.cap,
        cov.cap_ticks
      ),
    }
    fields[#fields + 1] = {
      "combat",
      (
        "shots=%d kills=%d armor_hits=%d player_hits=%d spawns=%d cells_destroyed=%d"
        .. " hq_hits=%d victories=%d defeats=%d"
      ):format(
        cov.shots,
        cov.kills,
        cov.armor_hits,
        cov.player_hits,
        cov.spawns,
        cov.cells,
        cov.hq_hits,
        cov.victories,
        cov.defeats
      ),
    }
    if rules_mod.has_progression(cov.rules) then
      local kinds = {}
      for _, k in ipairs(require("src.sim.powerups").KINDS) do
        kinds[#kinds + 1] = ("%s=%d"):format(k, cov.pickup_kinds[k])
      end
      fields[#fields + 1] = {
        "rules2",
        (
          "carrier_drops=%d drops_failed=%d pickups=%d (%s) shield_player_ticks=%d"
          .. " clock_ticks=%d shovel_ticks=%d lives_lost=%d"
        ):format(
          cov.drops,
          cov.drops_failed,
          cov.pickups,
          table.concat(kinds, " "),
          cov.shield_ticks,
          cov.clock_ticks,
          cov.shovel_ticks,
          cov.lives_lost
        ),
      }
    end
  end
  return { fields = fields, problems = problems, timing = timing }
end

-- The final status line and the exit code of a report (see the header).
function M.status(rep, mode)
  local structural = #rep.problems == 0
  local t = rep.timing.verdict
  local word, code
  if not structural then
    word, code = "FAIL", 1
  elseif t == "FAIL" then
    word, code = "FAIL", 2
  elseif t == "INCOMPLETE" then
    word, code = "INCOMPLETE", 2
  elseif t == "NOT-JUDGED" then
    word, code = "STRUCTURAL-ONLY", 0
  else
    word, code = "OK", 0
  end
  local line = ("PERF %s mode=%s structural=%s problems=%d timing=%s%s"):format(
    word,
    mode,
    structural and "OK" or "FAIL",
    #rep.problems,
    t,
    t == "NOT-JUDGED" and " (sandbox: NOT native acceptance)" or ""
  )
  return line, code
end

return M
