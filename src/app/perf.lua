-- Performance capture (G3_PLAN §12.4, clarification C7; R3). Debug and
-- evidence mode only; never on in play.
--
--   love . --perf=<frames> [--arena=g3_showcase] [--window=WxH]
--          [--vsync=on|off] [--post=on|off] [--perf-out=PATH]
--   love . --soak=<seconds> ...            (the 10-minute soak: --soak=600)
--
-- The app runs its normal real-time loop (fixed 60 Hz simulation, one
-- render per frame) on a stress script: both players drive and fire
-- continuously, the turret fires on its period, and presentation-only
-- explosions with a bullet cancel and an impact are injected every
-- STRESS_PERIOD ticks at fixed open-ground positions (maximum particles and
-- lights; the simulation never sees them). After WARMUP frames, each frame
-- records:
--   interval   wall time between two presents (frame pacing)
--   update     CPU time of the fixed-step update (sim + presentation)
--   draw       CPU time of command submission (state draw + post + HUD +
--              upscale), up to but excluding love.graphics.present
--   stats      love.graphics.getStats(): draw calls, canvas switches,
--              shader switches, texture memory
-- A frame whose interval exceeds 1.5 x the display refresh interval counts
-- as a missed vsync. The simulation must never drop a tick: the loop's
-- dropped time stays 0 and ticks executed match the elapsed wall time.
-- Retained memory is measured after a controlled GC (two full cycles) at
-- the start and at the end of the sample (C7: Lua heap growth <= 256 KiB,
-- texture memory unchanged).
--
-- LÖVE 11.5 has no GPU timers: every time here is CPU-side submission or
-- frame pacing, never GPU execution time. Sandbox (llvmpipe) numbers are
-- structural only (draw calls, canvas switches, allocations), never
-- performance evidence.
--
-- The statistics helpers are pure and tested (tests/app/perf_spec.lua).

local M = {}

M.WARMUP = 120
M.STRESS_PERIOD = 40
M.FAKE = 9
M.MISSED_FACTOR = 1.5
M.HEAP_GROWTH_MAX_KIB = 256
M.SOAK_MAX_INTERVAL_MS = 50
M.BUDGET = { update_p95_ms = 2, draw_p95_ms = 4, draw_calls = 100, canvas_switches = 12 }

-- Open-ground explosion sites (field pixels, the showcase arena): each
-- injected explosion takes the next one.
M.SITES = { { 60, 60 }, { 156, 108 }, { 252, 60 }, { 60, 204 }, { 156, 180 }, { 240, 216 } }

-- p-th percentile (0..100) of a sorted array (nearest rank).
function M.percentile(sorted, p)
  local n = #sorted
  if n == 0 then
    return 0
  end
  local k = math.max(1, math.min(n, math.ceil(p / 100 * n)))
  return sorted[k]
end

-- Summary of a sample list: n, mean, p50, p95, p99, max.
function M.summarize(list)
  local s = {}
  local sum = 0
  for i, v in ipairs(list) do
    s[i] = v
    sum = sum + v
  end
  table.sort(s)
  return {
    n = #s,
    mean = #s > 0 and sum / #s or 0,
    p50 = M.percentile(s, 50),
    p95 = M.percentile(s, 95),
    p99 = M.percentile(s, 99),
    max = s[#s] or 0,
  }
end

-- Missed vsyncs: intervals longer than factor x the refresh interval.
function M.missed(intervals_ms, refresh_hz, factor)
  factor = factor or M.MISSED_FACTOR
  local limit = 1000 / refresh_hz * factor
  local n = 0
  for _, v in ipairs(intervals_ms) do
    if v > limit then
      n = n + 1
    end
  end
  return n, limit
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

-- A capture: mode "perf" (frames after warm-up) or "soak" (seconds).
function M.new(opts)
  return {
    mode = opts.soak and "soak" or "perf",
    frames = opts.perf or 0,
    seconds = opts.soak or 0,
    seen = 0,
    interval = {},
    update = {},
    draw = {},
    drawcalls = {},
    canvas = {},
    shader = {},
    last_present = nil,
    t_start = nil,
    tick_start = nil,
    dropped_start = nil,
  }
end

-- Records one frame (times in seconds). Returns true when the capture is
-- complete. `gc` and `mem` are injected (tests); the app passes
-- collectgarbage and love.graphics.getStats.
function M.record(cap, f, env)
  cap.seen = cap.seen + 1
  local prev = cap.last_present
  cap.last_present = f.presented
  if cap.seen <= M.WARMUP then
    return false
  end
  if not cap.t_start then
    -- start of the sample: controlled GC, memory baselines
    env.gc("collect")
    env.gc("collect")
    cap.heap_start = env.gc("count")
    cap.tex_start = f.stats.texturememory
    cap.t_start = f.presented
    cap.tick_start = f.tick
    cap.dropped_start = f.dropped
    return false
  end
  local n = #cap.interval + 1
  cap.interval[n] = (f.presented - prev) * 1000
  cap.update[n] = f.update * 1000
  cap.draw[n] = f.draw * 1000
  cap.drawcalls[n] = f.stats.drawcalls
  cap.canvas[n] = f.stats.canvasswitches
  cap.shader[n] = f.stats.shaderswitches
  cap.tex_end = f.stats.texturememory
  cap.tick_end = f.tick
  cap.dropped_end = f.dropped
  cap.t_end = f.presented
  local done
  if cap.mode == "soak" then
    done = cap.t_end - cap.t_start >= cap.seconds
  else
    done = n >= cap.frames
  end
  if done then
    env.gc("collect")
    env.gc("collect")
    cap.heap_end = env.gc("count")
  end
  return done
end

-- The capture's report: { lines = {...}, problems = {...}, fields = {...} }.
-- `info`: refresh (Hz), vsync (bool), post settings text, window, renderer.
function M.report(cap, info)
  local iv = M.summarize(cap.interval)
  local up = M.summarize(cap.update)
  local dr = M.summarize(cap.draw)
  local dc = M.summarize(cap.drawcalls)
  local cs = M.summarize(cap.canvas)
  local ss = M.summarize(cap.shader)
  local missed, limit = M.missed(cap.interval, info.refresh)
  local elapsed = (cap.t_end or 0) - (cap.t_start or 0)
  local ticks = (cap.tick_end or 0) - (cap.tick_start or 0)
  local dropped = (cap.dropped_end or 0) - (cap.dropped_start or 0)
  local heap_kib = (cap.heap_end or 0) - (cap.heap_start or 0)
  local problems = {}
  local function check(cond, msg)
    if not cond then
      problems[#problems + 1] = msg
    end
  end
  check(dropped == 0, ("sim dropped %.3f s (accumulator clamped)"):format(dropped))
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
  if cap.mode == "soak" then
    check(
      iv.max <= M.SOAK_MAX_INTERVAL_MS,
      ("soak: frame interval %.1f ms > %d ms"):format(iv.max, M.SOAK_MAX_INTERVAL_MS)
    )
  end
  -- timing budgets are native evidence only; reported, judged by the owner
  local timing = {}
  if info.native then
    timing[#timing + 1] = up.p95 <= M.BUDGET.update_p95_ms and "update OK" or "update OVER"
    timing[#timing + 1] = dr.p95 <= M.BUDGET.draw_p95_ms and "draw OK" or "draw OVER"
    if info.vsync then
      timing[#timing + 1] = missed <= 0.001 * iv.n and "missed OK" or "missed OVER"
    end
  end
  local fields = {
    { "mode", cap.mode },
    { "frames", iv.n },
    { "warmup", M.WARMUP },
    { "seconds", ("%.1f"):format(elapsed) },
    { "refresh_hz", info.refresh },
    { "vsync", info.vsync and "on" or "off" },
    { "post", info.post },
    { "window", info.window },
    {
      "interval_ms",
      ("mean=%.2f p50=%.2f p95=%.2f p99=%.2f max=%.2f"):format(
        iv.mean,
        iv.p50,
        iv.p95,
        iv.p99,
        iv.max
      ),
    },
    { "fps_mean", ("%.1f"):format(iv.mean > 0 and 1000 / iv.mean or 0) },
    {
      "missed_vsync",
      ("%d (%.3f%%, limit %.2f ms)"):format(missed, iv.n > 0 and 100 * missed / iv.n or 0, limit),
    },
    { "update_ms", ("p50=%.3f p95=%.3f max=%.3f"):format(up.p50, up.p95, up.max) },
    { "draw_submit_ms", ("p50=%.3f p95=%.3f max=%.3f"):format(dr.p50, dr.p95, dr.max) },
    { "draw_calls", ("mean=%.1f max=%d"):format(dc.mean, dc.max) },
    { "canvas_switches", ("mean=%.1f max=%d"):format(cs.mean, cs.max) },
    { "shader_switches", ("mean=%.1f max=%d"):format(ss.mean, ss.max) },
    { "texture_mib", ("%.2f"):format((cap.tex_end or 0) / 1048576) },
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
    { "timing_budgets", info.native and table.concat(timing, ",") or "not judged (sandbox)" },
  }
  return { fields = fields, problems = problems }
end

return M
