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
-- Retained memory is measured after a controlled GC
-- (two full cycles) at the start and at the end of the sample (C7: Lua heap
-- growth <= 256 KiB, texture memory unchanged).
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
--   timing      update/draw p95, missed vsyncs, dropped sim time, the soak's
--               longest interval: judged only on the native platform (macOS);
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

-- Histogram bins (ms): frame intervals in 0.01 ms bins up to 250 ms; update
-- and draw CPU times in 0.001 ms bins up to 25 ms.
M.HIST = {
  interval = { width = 0.01, limit = 250 },
  update = { width = 0.001, limit = 25 },
  draw = { width = 0.001, limit = 25 },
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

function M.hist_add(h, v)
  if v < 0 then
    v = 0
  end
  local i = math.floor(v * h.scale) + 1
  if i > h.nbins then
    h.over = h.over + 1
  else
    h.counts[i] = h.counts[i] + 1
  end
  h.n = h.n + 1
  h.sum = h.sum + v
  if v > h.max then
    h.max = v
  end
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
  if v > c.max then
    c.max = v
  end
end

local function count_mean(c)
  return c.n > 0 and c.sum / c.n or 0
end

-- The missed-vsync limit (ms) for a refresh rate (Hz).
function M.missed_limit(refresh_hz, factor)
  return 1000 / refresh_hz * (factor or M.MISSED_FACTOR)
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

-- A capture: mode "perf" (frames after warm-up) or "soak" (seconds). Every
-- field the recording writes exists here, so recording never grows a table.
function M.new(opts)
  local H = M.HIST
  return {
    mode = opts.soak and "soak" or "perf",
    frames = opts.perf or 0,
    seconds = opts.soak or 0,
    seen = 0,
    started = false,
    interval = M.hist_new(H.interval.width, H.interval.limit),
    update = M.hist_new(H.update.width, H.update.limit),
    draw = M.hist_new(H.draw.width, H.draw.limit),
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

-- Records one frame (times in seconds). Returns true when the capture is
-- complete. `env.gc` is collectgarbage (tests may inject a counter) and
-- `env.refresh`, if given, returns the refresh rate the display reports
-- (0 when unknown); it is read once, at the start of the sample.
function M.record(cap, f, env)
  cap.seen = cap.seen + 1
  local prev = cap.last_present
  cap.last_present = f.presented
  if cap.seen <= M.WARMUP then
    return false
  end
  if not cap.started then
    -- start of the sample: refresh rate, controlled GC, memory baselines
    cap.started = true
    local reported = env.refresh and env.refresh() or 0
    cap.refresh_reported = reported
    cap.refresh = reported > 0 and reported or 60
    cap.missed_limit = M.missed_limit(cap.refresh)
    cap.tex_start = f.stats.texturememory
    cap.t_start = f.presented
    cap.tick_start = f.tick
    cap.dropped_start = f.dropped
    env.gc("collect")
    env.gc("collect")
    cap.heap_start = env.gc("count")
    return false
  end
  local interval = (f.presented - prev) * 1000
  M.hist_add(cap.interval, interval)
  M.hist_add(cap.update, f.update * 1000)
  M.hist_add(cap.draw, f.draw * 1000)
  if interval > cap.missed_limit then
    cap.missed = cap.missed + 1
  end
  count_add(cap.drawcalls, f.stats.drawcalls)
  count_add(cap.canvas, f.stats.canvasswitches)
  count_add(cap.shader, f.stats.shaderswitches)
  cap.tex_end = f.stats.texturememory
  cap.tick_end = f.tick
  cap.dropped_end = f.dropped
  cap.t_end = f.presented
  local done
  if cap.mode == "soak" then
    done = cap.t_end - cap.t_start >= cap.seconds
  else
    done = cap.interval.n >= cap.frames
  end
  if done then
    env.gc("collect")
    env.gc("collect")
    cap.heap_end = env.gc("count")
  end
  return done
end

-- The capture's report:
--   fields     { {name, text}, ... } for the report file
--   problems   structural problems (judged everywhere)
--   timing     { verdict = "PASS" | "FAIL" | "INCOMPLETE" | "NOT-JUDGED",
--                failures = {...}, notes = {...} }
-- `info`: vsync (bool), post settings text, window, native (bool: the
-- acceptance platform, macOS).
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

  -- Timing budgets (C7): native evidence only.
  local measured_hz = (info.vsync and iv.p50 > 0) and 1000 / iv.p50 or nil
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
  if info.vsync then
    if cap.refresh_reported <= 0 then
      notes[#notes + 1] = "missed vsyncs not judged: the display reported no refresh rate"
    else
      judge(cap.missed <= 0.001 * iv.n, ("missed vsyncs %d of %d > 0.1%%"):format(cap.missed, iv.n))
      if measured_hz and math.abs(measured_hz - cap.refresh) > 0.05 * cap.refresh then
        local fmt = "measured %.1f Hz differs from the reported %d Hz:"
          .. " the missed-vsync limit may not match the real refresh"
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
    { "frames", iv.n },
    { "warmup", M.WARMUP },
    { "seconds", ("%.1f"):format(elapsed) },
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
      "missed_vsync",
      ("%d (%.3f%%, limit %.2f ms)"):format(
        cap.missed,
        iv.n > 0 and 100 * cap.missed / iv.n or 0,
        cap.missed_limit
      ),
    },
    {
      "update_ms",
      ("p50=%.3f p95=%.3f max=%.3f%s"):format(up.p50, up.p95, up.max, over(up)),
    },
    {
      "draw_submit_ms",
      ("p50=%.3f p95=%.3f max=%.3f%s"):format(dr.p50, dr.p95, dr.max, over(dr)),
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
    {
      "stats_storage",
      ("bounded: %d histogram bins + 3 counters, preallocated before the warm-up"):format(
        cap.interval.nbins + cap.update.nbins + cap.draw.nbins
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
