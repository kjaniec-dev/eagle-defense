-- Perf diagnostics for the G3 native soak (N2, src/app/perf.lua): the
-- controlled GC at the start of the sample is instrumentation and never a
-- frame interval, genuine runtime stalls (a GC pause in update, a stall in
-- present) are always counted, the 32 longest intervals are kept in bounded
-- preallocated storage with their breakdown, and the report names the
-- missed-vsync proxy, the display and the overlay state explicitly.

local perf = require("src.app.perf")

local function field(rep, name)
  for _, f in ipairs(rep.fields) do
    if f[1] == name then
      return f[2]
    end
  end
end

local STATS = { texturememory = 100, drawcalls = 40, canvasswitches = 10, shaderswitches = 6 }

-- A simulated app loop with a fake clock. Each frame: events, update, draw,
-- getStats, present (vsync: present returns on the next refresh boundary
-- after the submitted work), then the recording and M.mark_end, exactly as
-- src/app/app.lua orders them. The update runs the fixed 60 Hz step like
-- src/core/loop.lua: it catches up the elapsed time, at most MAX_STEPS
-- ticks per frame (0.1 ms each), and drops the rest. `spec(k)` (k = sampled
-- frame number, 0 before the sample) may return extra time per span:
-- { events, update, draw, present, gap }. `gc_ms` is the time one full
-- "collect" takes.
local STEP, MAX_STEPS = 1 / 60, 5
local function simulate(opts)
  local hz = opts.hz or 60
  local period = 1 / hz
  local now = 0
  local heap = 1000
  local env = {
    gc = function(what)
      if what == "collect" then
        now = now + (opts.gc_ms or 0) / 1000
      elseif what == "count" then
        return heap
      end
    end,
    refresh = function()
      return hz
    end,
    clock = function()
      return now
    end,
  }
  local cap = perf.new(opts.cap)
  local n = 0
  local done = false
  local acc, last, tick, dropped = 0, 0, 0, 0
  local function sampled()
    return cap.started and cap.interval.n + 1 or 0
  end
  while not done do
    n = n + 1
    local k = sampled()
    local x = (opts.spec and opts.spec(k)) or {}
    now = now + (x.gap or 0) / 1000
    local tl = now
    now = now + 0.00002 + (x.events or 0) / 1000
    local t0 = now
    acc = acc + (now - last)
    last = now
    local steps = 0
    while acc >= STEP and steps < MAX_STEPS do
      acc = acc - STEP
      steps = steps + 1
    end
    if acc >= STEP then
      dropped = dropped + acc
      acc = 0
    end
    tick = tick + steps
    now = now + 0.0001 + steps * 0.0001 + (x.update or 0) / 1000
    local t1 = now
    now = now + 0.002 + (x.draw or 0) / 1000
    local t2 = now
    now = now + 0.00001
    local t3 = now
    -- vsync: the present returns at the next refresh boundary
    local boundary = math.ceil(now / period + 1e-9) * period
    now = boundary + (x.present or 0) / 1000
    local t4 = now
    done = perf.record(cap, {
      presented = t4,
      events = t0 - tl,
      update = t1 - t0,
      draw = t2 - t1,
      stats_time = t3 - t2,
      present = t4 - t3,
      tick = tick,
      dropped = dropped,
      stats = STATS,
      overlay = x.overlay,
    }, env)
    now = now + 0.00003 -- the recording itself
    perf.mark_end(cap, now)
  end
  local rep = perf.report(cap, {
    vsync = true,
    post = "on",
    window = "1x1",
    native = true,
    display = "1 of 1 (Built-in) desktop=1728x1117",
    keys_ignored = opts.keys_ignored or 0,
  })
  return cap, rep
end

describe("perf: the controlled GC at the sample start (N2)", function()
  it("never lands in a frame interval and is reported on its own", function()
    -- 40 ms per full cycle: 80 ms for the two start cycles
    local cap, rep = simulate({ cap = { perf = 600 }, gc_ms = 40 })
    local iv = perf.hist_summary(cap.interval)
    assert.is_true(iv.max < 17, ("max interval %.3f ms includes the controlled GC"):format(iv.max))
    assert.are.equal(0, cap.missed)
    assert.is_true(math.abs(cap.gc_start_ms - 80) < 1e-6)
    assert.is_true(math.abs(cap.gc_end_ms - 80) < 1e-6)
    assert.truthy(field(rep, "controlled_gc_ms"):find("^start=80%.000 end=80%.000"))
    assert.are.equal("PASS", rep.timing.verdict)
  end)

  it("the frame after the GC (its catch-up ticks, dropped time) is not sampled", function()
    -- 2 x 60 ms: more than MAX_STEPS ticks behind, so the loop drops time
    local cap, rep = simulate({ cap = { perf = 600 }, gc_ms = 60 })
    assert.are.same({}, rep.problems)
    assert.are.equal("PASS", rep.timing.verdict)
    assert.are.equal(cap.dropped_start, cap.dropped_end)
    assert.is_true(cap.dropped_start > 0) -- the instrumentation's drop, before the sample
    local up = perf.hist_summary(cap.update)
    assert.is_true(
      up.max < 0.35,
      ("update max %.3f ms: a catch-up frame was sampled"):format(up.max)
    )
  end)

  it("the first sampled interval is a normal frame", function()
    local cap = simulate({ cap = { perf = 10 }, gc_ms = 40 })
    local long = perf.long_intervals(cap)
    local first
    for _, e in ipairs(long) do
      if e.frame == 1 then
        first = e
      end
    end
    assert.is_not_nil(first)
    -- a normal frame: the 80 ms GC is not in it, and nothing is unaccounted
    assert.is_true(first.interval < 17)
    assert.is_true(math.abs(first.unaccounted) < 1e-6)
    assert.is_true(first.instr < 0.1)
  end)
end)

describe("perf: the warm-up is discarded (N2)", function()
  it("runs the recording warm but keeps nothing of it", function()
    -- 100 ms intervals in warm-up frames (before the sample starts)
    local cap, rep = simulate({
      cap = { perf = 300 },
      spec = function(k)
        if k == 0 then
          return { gap = 100 }
        end
      end,
    })
    assert.are.equal(300, cap.interval.n)
    assert.are.equal(0, cap.missed)
    assert.is_true(perf.hist_summary(cap.interval).max < 17)
    assert.are.equal("PASS", rep.timing.verdict)
  end)
end)

describe("perf: genuine runtime stalls are always counted (N2)", function()
  it("a 45 ms GC pause inside update is a long interval, attributed to update", function()
    local cap, rep = simulate({
      cap = { soak = 30 },
      gc_ms = 2,
      spec = function(k)
        if k == 500 then
          return { update = 45 }
        end
      end,
    })
    local long = perf.long_intervals(cap)
    local e = long[1]
    assert.are.equal(500, e.frame)
    assert.is_true(e.interval > 45 and e.interval < 51, ("interval %.3f"):format(e.interval))
    assert.is_true(math.abs(e.update - 45.2) < 1e-6)
    assert.are.equal("update", perf.dominant(e))
    assert.are.equal(1, cap.missed)
    assert.truthy(field(rep, "long_interval_01"):find("frame=500 ", 1, true))
    assert.truthy(
      field(rep, "long_intervals"):find(
        "1 of all frames over the 25.00 ms limit, 1 of them kept; largest part of the kept"
          .. " ones over the limit: present=0 unaccounted=0 update=1",
        1,
        true
      )
    )
  end)

  it("a stall in present or outside the measured spans fails the soak above 50 ms", function()
    local cap, rep = simulate({
      cap = { soak = 30 },
      spec = function(k)
        if k == 100 then
          return { present = 52 }
        elseif k == 200 then
          return { gap = 60 }
        end
      end,
    })
    local by = {}
    for _, e in ipairs(perf.long_intervals(cap)) do
      by[e.frame] = e
    end
    -- 16.67 + 52 ms in present; 60 ms outside every span, then the next vsync
    assert.is_true(math.abs(by[100].interval - (1000 / 60 + 52)) < 1e-6)
    assert.are.equal("present", perf.dominant(by[100]))
    assert.is_true(by[200].interval > 60 and by[200].interval < 67)
    assert.are.equal("unaccounted", perf.dominant(by[200]))
    assert.are.equal(2, cap.missed)
    assert.are.equal("FAIL", rep.timing.verdict)
    assert.truthy(table.concat(rep.timing.failures, ";"):find("soak: frame interval", 1, true))
  end)

  it(
    "the breakdown adds up to the interval; the recording is charged as instrumentation",
    function()
      local cap = simulate({
        cap = { perf = 300 },
        spec = function(k)
          if k == 50 then
            return { events = 3, draw = 20, present = 1 }
          end
        end,
      })
      for _, e in ipairs(perf.long_intervals(cap)) do
        local sum = e.instr + e.events + e.update + e.draw + e.present + e.unaccounted
        assert.is_true(math.abs(sum - e.interval) < 1e-9)
        if e.frame > 1 then
          -- the previous frame's recording (0.03 ms) and getStats (0.01 ms)
          assert.is_true(math.abs(e.instr - 0.04) < 1e-6, ("instr %.6f"):format(e.instr))
        end
      end
    end
  )
end)

describe("perf: the 32 longest intervals, bounded storage (N2)", function()
  it(
    "keeps exactly the longest 32 (0.01 ms ranks; ties: the earlier frame), preallocated",
    function()
      local cap = perf.new({ perf = 3000 })
      local slots = {}
      for i, s in ipairs(cap.top) do
        slots[i] = s
      end
      assert.are.equal(perf.TOP_N, #cap.top)
      local e = {
        gc = function(what)
          return what == "count" and 0 or nil
        end,
      }
      local t, x = 0, 7
      local list = {}
      local n = 0
      repeat
        n = n + 1
        x = (x * 1103515245 + 12345) % 2147483648
        local tprev = t
        t = t + 0.016 + (x % 1000) / 1000 * 0.01
        local done = perf.record(cap, {
          presented = t,
          update = 0.001,
          draw = 0.002,
          tick = n,
          dropped = 0,
          stats = STATS,
        }, e)
        if cap.interval.n > #list then
          -- the same arithmetic as the recording: (present - previous) in ms
          local iv = (t - tprev) * 1000
          -- ranked at the histogram's 0.01 ms resolution, like the capture
          list[#list + 1] = { interval = iv, rank = math.floor(iv * 100), frame = cap.interval.n }
        end
      until done
      table.sort(list, function(a, b)
        if a.rank ~= b.rank then
          return a.rank > b.rank
        end
        return a.frame < b.frame
      end)
      local got = perf.long_intervals(cap)
      assert.are.equal(perf.TOP_N, #got)
      for i = 1, perf.TOP_N do
        assert.are.equal(list[i].frame, got[i].frame)
        assert.are.equal(list[i].interval, got[i].interval)
      end
      -- the same 32 tables, no new slot ever
      assert.are.equal(perf.TOP_N, #cap.top)
      for i, s in ipairs(cap.top) do
        assert.are.equal(slots[i], s)
      end
    end
  )

  it("exact ties: the earliest frames are kept, the latest evicted", function()
    -- binary-exact times: every interval is 15.625 ms, except 40 frames at
    -- exactly 31.25 ms; only 32 fit
    local cap = perf.new({ perf = 400 })
    local e = {
      gc = function(what)
        return what == "count" and 0 or nil
      end,
    }
    local long = {}
    for k = 1, 40 do
      long[k * 7] = true
    end
    local t, n = 0, 0
    repeat
      n = n + 1
      local k = cap.started and cap.interval.n + 1 or 0
      t = t + (long[k] and 2 or 1) / 64
      local done = perf.record(cap, {
        presented = t,
        update = 0.001,
        draw = 0.002,
        tick = n,
        dropped = 0,
        stats = STATS,
      }, e)
    until done
    local got = perf.long_intervals(cap)
    for i = 1, perf.TOP_N do
      assert.are.equal(31.25, got[i].interval)
      assert.are.equal(i * 7, got[i].frame) -- frames 7, 14, ..., 224; not 231..280
    end
  end)

  it("reports each kept interval with its frame, tick, time and breakdown", function()
    local _, rep = simulate({ cap = { perf = 100 } })
    local lines = 0
    for _, f in ipairs(rep.fields) do
      if f[1]:find("^long_interval_%d%d$") then
        lines = lines + 1
        for _, k in ipairs({
          "interval=",
          "frame=",
          "tick=",
          "elapsed_s=",
          "instrumentation=",
          "events=",
          "update=",
          "draw=",
          "present=",
          "unaccounted=",
          "heap_kib=",
        }) do
          assert.truthy(f[2]:find(k, 1, true), k .. " missing in " .. f[2])
        end
      end
    end
    assert.are.equal(perf.TOP_N, lines)
  end)
end)

describe("perf: explicit acceptance diagnostics (N1/N2)", function()
  it("names the missed-vsync proxy as a CPU-side long-interval count", function()
    local _, rep = simulate({ cap = { perf = 100 } })
    assert.is_nil(field(rep, "missed_vsync"))
    local text = field(rep, "missed_vsync_proxy")
    assert.truthy(text:find("CPU-side present-to-present intervals", 1, true))
    assert.truthy(text:find("not confirmed display misses", 1, true))
  end)

  it("records the active display, the display count, the overlay and ignored keys", function()
    local _, rep = simulate({ cap = { perf = 100 }, keys_ignored = 2 })
    assert.are.equal("1 of 1 (Built-in) desktop=1728x1117", field(rep, "display"))
    assert.are.equal("off", field(rep, "overlay"))
    assert.are.equal("2", field(rep, "keys_ignored"))
  end)

  it("a debug overlay drawn in a sampled frame is a structural failure", function()
    local _, rep = simulate({
      cap = { perf = 100 },
      spec = function(k)
        return { overlay = k >= 10 and k < 13 }
      end,
    })
    assert.are.equal("ON in 3 frames", field(rep, "overlay"))
    assert.truthy(
      table.concat(rep.problems, ";"):find("debug overlay drawn in 3 sampled frames", 1, true)
    )
    local _, code = perf.status(rep, "perf")
    assert.are.equal(1, code)
  end)
end)
