-- Performance capture helpers (src/app/perf.lua; G3_PLAN §12.4, C7): the
-- bounded statistics, the missed-vsync rule, warm-up and controlled-GC
-- baselines, the structural problems and native timing verdicts, retained
-- memory with the real GC over 36,000 and 72,000 samples (R3 review P2-1)
-- and the presentation-only stress events.

local perf = require("src.app.perf")

-- Exact nearest-rank percentile of a list (the reference for the histogram).
local function exact_percentile(list, p)
  local s = {}
  for i, v in ipairs(list) do
    s[i] = v
  end
  table.sort(s)
  return s[math.max(1, math.min(#s, math.ceil(p / 100 * #s)))]
end

describe("perf statistics (bounded histograms)", function()
  it("percentiles are the upper bin edge: never below the exact value, <= one bin above", function()
    local h = perf.hist_new(0.01, 250)
    local list = {}
    local x = 12345
    for i = 1, 36000 do
      x = (x * 1103515245 + 12345) % 2147483648 -- deterministic LCG
      local v = 8 + (x % 1000000) / 1000000 * 10 + (i % 997 == 0 and 30 or 0)
      list[i] = v
      perf.hist_add(h, v)
    end
    for _, p in ipairs({ 50, 95, 99, 100 }) do
      local exact = exact_percentile(list, p)
      local got = perf.hist_percentile(h, p)
      assert.is_true(got >= exact, ("p%d %.5f < exact %.5f"):format(p, got, exact))
      assert.is_true(got - exact <= 0.01 + 1e-9, ("p%d %.5f vs exact %.5f"):format(p, got, exact))
    end
    local r = perf.hist_summary(h)
    assert.are.equal(36000, r.n)
    assert.are.equal(exact_percentile(list, 100), r.max)
  end)

  it("small cases: nearest rank, the exact maximum, an empty histogram", function()
    local h = perf.hist_new(0.001, 25)
    for _, v in ipairs({ 3, 1, 2, 10 }) do
      perf.hist_add(h, v)
    end
    local r = perf.hist_summary(h)
    assert.are.equal(4, r.n)
    assert.are.equal(4, r.mean)
    assert.are.equal(2.001, r.p50) -- 2 lies in the bin [2.000, 2.001)
    assert.are.equal(10, r.max)
    assert.are.equal(10, r.p99)
    assert.are.equal(0, perf.hist_percentile(perf.hist_new(1, 10), 50))
  end)

  it("values past the last bin are counted and reported by the exact maximum", function()
    local h = perf.hist_new(0.01, 250)
    for _ = 1, 98 do
      perf.hist_add(h, 16.7)
    end
    perf.hist_add(h, 400)
    perf.hist_add(h, 900)
    local r = perf.hist_summary(h)
    assert.are.equal(2, r.over)
    assert.are.equal(900, r.max)
    assert.are.equal(900, perf.hist_percentile(h, 100))
    assert.are.equal(900, perf.hist_percentile(h, 99.5))
    assert.is_true(math.abs(r.p95 - 16.7) < 0.011)
  end)

  it("adding values never grows the histogram", function()
    local h = perf.hist_new(0.01, 250)
    local nbins = h.nbins
    for i = 1, 1000 do
      perf.hist_add(h, i * 0.37)
    end
    assert.are.equal(25000, nbins)
    assert.are.equal(nbins, #h.counts)
  end)

  it("the missed-vsync limit is 1.5 x the refresh interval", function()
    assert.are.equal(25, perf.missed_limit(60))
    assert.are.equal(12.5, perf.missed_limit(120))
  end)
end)

-- One stress frame of `dt` seconds presented at `t`.
local function frame(n, t, tex)
  return {
    presented = t,
    update = 0.001,
    draw = 0.002,
    tick = n,
    dropped = 0,
    stats = {
      texturememory = tex or 100,
      drawcalls = 40,
      canvasswitches = 10,
      shaderswitches = 6,
    },
  }
end

local INFO = { vsync = true, post = "on", window = "1x1" }

local function field(rep, name)
  for _, f in ipairs(rep.fields) do
    if f[1] == name then
      return f[2]
    end
  end
end

describe("perf capture", function()
  local function env()
    local heap = 1000
    return {
      gc = function(what)
        if what == "count" then
          return heap
        end
      end,
      refresh = function()
        return 60
      end,
      grow = function(k)
        heap = heap + k
      end,
    }
  end

  it("skips the warm-up, takes GC baselines and stops after the frames", function()
    local e = env()
    local cap = perf.new({ perf = 10 })
    local done, n = false, 0
    while not done do
      n = n + 1
      done = perf.record(cap, frame(n, n / 60), e)
    end
    -- warm-up, the controlled-GC frame, the frame after it, 10 samples
    assert.are.equal(perf.WARMUP + 2 + 10, n)
    assert.are.equal(10, cap.interval.n)
    local rep = perf.report(cap, INFO)
    assert.are.same({}, rep.problems)
    assert.are.equal("60 (reported by the display mode)", field(rep, "refresh_hz"))
  end)

  it("reports heap growth, texture changes and budget overruns as problems", function()
    local e = env()
    local cap = perf.new({ perf = 5 })
    local n = 0
    repeat
      n = n + 1
      local f = frame(n, n / 60, n > perf.WARMUP + 3 and 200 or 100)
      f.stats.drawcalls = n > perf.WARMUP + 2 and 150 or 40
      f.stats.canvasswitches = n > perf.WARMUP + 2 and 13 or 10
      if n == perf.WARMUP + 5 then
        e.grow(1024)
      end
      local done = perf.record(cap, f, e)
    until done
    local rep = perf.report(cap, INFO)
    local text = table.concat(rep.problems, "\n")
    assert.truthy(text:find("draw calls max 150", 1, true))
    assert.truthy(text:find("canvas switches max 13", 1, true))
    assert.truthy(text:find("Lua heap grew", 1, true))
    assert.truthy(text:find("texture memory changed", 1, true))
    local line, code = perf.status(rep, cap.mode)
    assert.are.equal(1, code)
    assert.truthy(line:find("^PERF FAIL mode=perf structural=FAIL"))
  end)

  it("counts missed vsyncs exactly against the refresh read at the sample start", function()
    local e = env()
    e.refresh = function()
      return 120
    end
    local cap = perf.new({ perf = 100 })
    local n, t = 0, 0
    repeat
      n = n + 1
      local k = n - perf.WARMUP - 1
      t = t + ((k == 10 or k == 20) and 0.0126 or (k == 30 and 0.0125 or 1 / 120))
      local done = perf.record(cap, frame(n, t), e)
    until done
    assert.are.equal(12.5, cap.missed_limit)
    assert.are.equal(2, cap.missed) -- 12.6 ms twice; 12.5 ms is not above the limit
  end)
end)

describe("perf verdicts (structural vs native timing)", function()
  local function run(opts, step, mutate)
    local heap = 0
    local e = {
      gc = function(what)
        if what == "count" then
          return heap
        end
      end,
      refresh = opts.refresh or function()
        return 60
      end,
    }
    local cap = perf.new(opts)
    local n, t = 0, 0
    repeat
      n = n + 1
      t = t + step(n - perf.WARMUP - 1)
      local f = frame(n, t)
      if mutate then
        mutate(f, n - perf.WARMUP - 1)
      end
      local done = perf.record(cap, f, e)
    until done
    return cap
  end
  local function steady()
    return 1 / 60
  end

  it("off the native platform timing is NOT-JUDGED, never a pass", function()
    local cap = run({ perf = 50 }, steady, function(f)
      f.update = 0.005 -- over the update budget
    end)
    local rep = perf.report(cap, { vsync = true, post = "on", window = "1x1", native = false })
    assert.are.equal("NOT-JUDGED", rep.timing.verdict)
    local line, code = perf.status(rep, cap.mode)
    assert.are.equal(0, code)
    assert.truthy(line:find("^PERF STRUCTURAL%-ONLY "))
    assert.truthy(line:find("timing=NOT-JUDGED (sandbox: NOT native acceptance)", 1, true))
    assert.falsy(line:find("PERF OK", 1, true))
  end)

  it("a native timing failure is FAIL with exit code 2 even when structure is fine", function()
    local cap = run({ perf = 50 }, steady, function(f, k)
      f.update = k % 10 == 0 and 0.0025 or 0.001 -- p95 over 2 ms
      f.draw = 0.0045
      if k >= 40 then
        f.dropped = 0.05 -- the loop's cumulative dropped time
      end
    end)
    local rep = perf.report(cap, { vsync = true, post = "on", window = "1x1", native = true })
    assert.are.same({}, rep.problems)
    assert.are.equal("FAIL", rep.timing.verdict)
    local text = table.concat(rep.timing.failures, "\n")
    assert.truthy(text:find("update p95", 1, true))
    assert.truthy(text:find("draw submission p95", 1, true))
    assert.truthy(text:find("sim dropped 0.050 s", 1, true))
    local line, code = perf.status(rep, cap.mode)
    assert.are.equal(2, code)
    assert.truthy(line:find("^PERF FAIL mode=perf structural=OK problems=0 timing=FAIL"))
    assert.truthy(field(rep, "timing_budgets"):find("^FAIL; update p95"))
  end)

  it("native missed vsyncs over 0.1 % fail; a soak interval over 50 ms fails", function()
    local cap = run({ perf = 1000 }, function(k)
      return (k == 100 or k == 200) and 0.034 or 1 / 60
    end)
    local rep = perf.report(cap, { vsync = true, post = "on", window = "1x1", native = true })
    assert.are.equal("FAIL", rep.timing.verdict)
    assert.truthy(rep.timing.failures[1]:find("missed-vsync proxy 2 of 1000", 1, true))
    local soak = run({ soak = 2 }, function(k)
      return k == 30 and 0.06 or 1 / 60
    end)
    local srep = perf.report(soak, { vsync = false, post = "on", window = "1x1", native = true })
    assert.truthy(table.concat(srep.timing.failures, "\n"):find("soak: frame interval", 1, true))
  end)

  it("an unknown or mismatched refresh rate is INCOMPLETE, never PASS", function()
    local cap = run({
      perf = 200,
      refresh = function()
        return 0
      end,
    }, steady)
    local rep = perf.report(cap, { vsync = true, post = "on", window = "1x1", native = true })
    assert.are.equal("INCOMPLETE", rep.timing.verdict)
    assert.truthy(field(rep, "refresh_hz"):find("ASSUMED", 1, true))
    local line, code = perf.status(rep, cap.mode)
    assert.are.equal(2, code)
    assert.truthy(line:find("^PERF INCOMPLETE"))
    -- a 120 Hz display that really presents at 60 Hz: every frame is missed
    local cap2 = run({
      perf = 200,
      refresh = function()
        return 120
      end,
    }, steady)
    local rep2 = perf.report(cap2, { vsync = true, post = "on", window = "1x1", native = true })
    assert.are.equal("FAIL", rep2.timing.verdict)
    assert.truthy(table.concat(rep2.timing.notes, "\n"):find("measured 60.0 Hz differs", 1, true))
  end)

  it("native, everything within budget: PERF OK, exit code 0", function()
    local cap = run({ perf = 300 }, steady)
    local rep = perf.report(cap, { vsync = true, post = "on", window = "1x1", native = true })
    local line, code = perf.status(rep, cap.mode)
    assert.are.equal("PASS", rep.timing.verdict)
    assert.are.equal(0, code)
    assert.truthy(line:find("^PERF OK mode=perf structural=OK problems=0 timing=PASS$"))
  end)
end)

-- Long-duration regression with the REAL Lua GC (R3 review P2-1): a 600 s
-- soak at 60 Hz (36,000 samples) and at 120 Hz (72,000 samples). The
-- capture's own storage must not show up as retained memory, and a genuine
-- leak in the game must.
describe("perf retained memory, real collectgarbage", function()
  local real = {
    gc = collectgarbage,
    refresh = function()
      return 60
    end,
  }

  -- The real GC, but every controlled collection first frees LuaJIT's
  -- compiled traces: collectgarbage("count") includes trace memory, which
  -- grows and shrinks with compilation (one-off, data-driven, not retained
  -- data), so both heap baselines are then taken without any trace memory
  -- and the growth between them is retained Lua data only, measured while
  -- the JIT runs the recording.
  local jit_free = {
    gc = function(what)
      if what == "collect" then
        jit.flush()
      end
      return collectgarbage(what)
    end,
    refresh = real.refresh,
  }

  -- Runs a soak of `seconds` at `hz` with the real GC; `game(k)` runs once
  -- per sampled frame (the stand-in for the game loop).
  local function soak(seconds, hz, game, env)
    local cap = perf.new({ soak = seconds })
    local n = 0
    repeat
      n = n + 1
      local k = n - perf.WARMUP - 2 -- 1 = the first sampled frame
      if k >= 1 and game then
        game(k)
      end
      local done = perf.record(cap, frame(n, n / hz), env or real)
    until done
    return cap, perf.report(cap, { vsync = true, post = "on", window = "1x1", native = false })
  end

  local function growth(rep)
    return tonumber(field(rep, "lua_heap_growth_kib"))
  end

  for _, case in ipairs({ { hz = 60, samples = 36000 }, { hz = 120, samples = 72000 } }) do
    it(
      ("%d samples (600 s at %d Hz): instrumentation adds no retained memory"):format(
        case.samples,
        case.hz
      ),
      function()
        -- Interpreter: nothing retained between the two baselines (LuaJIT's
        -- GC may shrink its string buffer by a fraction of a KiB). The trace
        -- cache is flushed first: traces compiled by earlier tests are freed
        -- or relinked during the run and would show up as heap changes that
        -- are not this capture's data.
        --
        -- The heap is settled first (full collections until the count is
        -- stable): the specs that run before this one in the same process
        -- (tests/app/cadence_spec.lua hashes every tick) leave an oversized
        -- string table, and one cycle only halves it, so the capture's own
        -- two baseline cycles would leave up to tens of KiB of shrinking
        -- for the end count (-24 KiB observed): residue of earlier tests,
        -- not this capture's data (the same cause as session_recorder_spec,
        -- F-01). The bound below is unchanged.
        jit.flush()
        jit.off()
        local count
        for _ = 1, 64 do
          local last = count
          collectgarbage("collect")
          count = collectgarbage("count")
          if count == last then
            break
          end
        end
        local ok, cap, rep = pcall(soak, 600, case.hz)
        jit.on()
        assert(ok, cap)
        assert.are.equal(case.samples, cap.interval.n)
        assert.are.equal(case.samples, cap.drawcalls.n)
        assert.are.same({}, rep.problems)
        assert.is_true(math.abs(growth(rep)) < 1, "growth " .. growth(rep) .. " KiB")
        -- JIT on (as in the game), twice: with trace memory freed before
        -- both baselines (jit_free above), and exactly as the game measures
        -- (traces compiled after the baseline count). Both recordings run
        -- compiled and must stay structurally clean, including the
        -- production heap budget (perf.HEAP_GROWTH_MAX_KIB) in `problems`.
        --
        -- Their heap growth is NOT asserted (F-03, owner decision B2 option
        -- A, docs/acceptance/G3-macos.md): collectgarbage("count") also
        -- counts LuaJIT compiler memory (traces and grow-only compiler
        -- buffers), which differs between identical runs (sandbox: 22-67 KiB
        -- with traces freed, 5-108 KiB with traces counted). Retention is
        -- asserted exactly by the interpreter measurement above and by the
        -- positive controls below; the JIT figures are diagnostics only.
        local cap2, rep2 = soak(600, case.hz, nil, jit_free)
        local cap3, rep3 = soak(600, case.hz)
        for _, r in ipairs({ { cap2, rep2 }, { cap3, rep3 } }) do
          assert.are.equal(case.samples, r[1].interval.n)
          assert.are.equal(case.samples, r[1].drawcalls.n)
          assert.are.same({}, r[2].problems)
          assert.is_number(growth(r[2])) -- reported, not bounded
        end
        io.stderr:write(
          ("perf_spec diagnostic (not asserted, F-03): %d samples, JIT heap growth"):format(
            case.samples
          )
            .. (" %.1f KiB traces freed, %.1f KiB traces counted\n"):format(
              growth(rep2),
              growth(rep3)
            )
        )
      end
    )

    it(
      ("%d samples: per-frame sample arrays (the old method) would exceed the budget alone"):format(
        case.samples
      ),
      function()
        -- control: six growing per-frame arrays, as before the P2-1 fix
        local arrays = { {}, {}, {}, {}, {}, {} }
        local _, rep = soak(600, case.hz, function(k)
          for i = 1, 6 do
            arrays[i][k] = k * 0.5
          end
        end)
        assert.is_true(growth(rep) > perf.HEAP_GROWTH_MAX_KIB, "growth " .. growth(rep) .. " KiB")
        assert.truthy(table.concat(rep.problems, "\n"):find("Lua heap grew", 1, true))
        assert.are.equal(case.samples, #arrays[1])
      end
    )

    it(
      ("%d samples: a genuine game leak is detected (positive control)"):format(case.samples),
      function()
        -- a game that keeps a small table every 8th frame
        local leak = {}
        local _, rep = soak(600, case.hz, function(k)
          if k % 8 == 0 then
            leak[#leak + 1] = { k }
          end
        end)
        assert.is_true(growth(rep) > perf.HEAP_GROWTH_MAX_KIB, "growth " .. growth(rep) .. " KiB")
        assert.truthy(table.concat(rep.problems, "\n"):find("Lua heap grew", 1, true))
        assert.is_true(#leak > 0)
      end
    )
  end

  it("the budget is exact: a 200 KiB leak passes and is reported, 300 KiB fails", function()
    local table_new = require("table.new")
    jit.flush() -- no earlier test's traces in the measurement
    jit.off() -- interpreter: the measured growth is exactly the leak
    local ok, err = pcall(function()
      for _, kib in ipairs({ 200, 300 }) do
        local keep
        local _, rep = soak(60, 60, function(k)
          if k == 1800 then
            keep = table_new(kib * 128, 0) -- kib KiB of array slots
            for i = 1, kib * 128 do
              keep[i] = i
            end
          end
        end)
        local g = growth(rep)
        assert(g > kib - 1 and g < kib + 1, ("%d KiB leak measured as %.3f KiB"):format(kib, g))
        assert((kib > perf.HEAP_GROWTH_MAX_KIB) == (#rep.problems > 0), "budget verdict")
        assert(#keep == kib * 128)
      end
    end)
    jit.on()
    assert(ok, err)
  end)
end)

describe("perf stress script", function()
  it("both players fire every 8 ticks, out of phase, and sweep their lanes", function()
    local presses1, presses2 = 0, 0
    for t = 1, 80 do
      local f = perf.stress_frame(t)
      presses1 = presses1 + (f[1].fire_pressed and 1 or 0)
      presses2 = presses2 + (f[2].fire_pressed and 1 or 0)
      assert.is_not_nil(f[1].dir)
    end
    assert.are.equal(10, presses1)
    assert.are.equal(10, presses2)
  end)

  it("injects a presentation-only explosion through a read-only proxy world", function()
    local world = { tanks = { { id = 1 }, { id = 2 } }, tick = 40 }
    local events = { { type = "shot" } }
    local out, fw = perf.stress_events(perf.STRESS_PERIOD, events, world)
    assert.are.equal(1, #events) -- the drained list is not modified
    assert.are.equal(4, #out)
    assert.are.equal("tank_hit", out[2].type)
    assert.are.equal(perf.FAKE, out[2].tank)
    assert.is_nil(rawget(world.tanks, perf.FAKE)) -- the world is not written
    assert.are.equal("player", fw.tanks[perf.FAKE].kind)
    assert.are.equal(40, fw.tick)
    local same, w2 = perf.stress_events(perf.STRESS_PERIOD + 1, events, world)
    assert.are.equal(events, same)
    assert.are.equal(world, w2)
  end)
end)

-- Refresh-rate independence (owner decision 2026-12-09, G4_PLAN §19): the
-- report classifies a run's pacing and judges it against the right frame
-- interval at any refresh rate, and the update budget is not loosened by
-- the frames that run no tick above 60 Hz.
describe("perf pacing at any refresh rate", function()
  local loop_mod = require("src.core.loop")

  -- A sampled run: frames of `interval(k)` seconds; the real fixed-step
  -- loop decides which frames run a tick; a tick frame's update takes
  -- `opts.update` (default 0.3 ms), a frame without one 0.002 ms.
  local function cadence_run(opts)
    local refresh = opts.refresh or 60
    local e = {
      gc = function(what)
        if what == "count" then
          return 0
        end
      end,
      refresh = function()
        return refresh
      end,
      vsync = function()
        return opts.vsync ~= false
      end,
    }
    local cap = perf.new({ perf = opts.frames or 2000, fps_limit = opts.limit })
    local loop = loop_mod.new()
    local n, t = 0, 0
    repeat
      n = n + 1
      local k = n - perf.WARMUP - 1
      local dt = opts.interval(k)
      t = t + dt
      local ran = loop:advance(dt, function() end)
      local f = frame(n, t)
      f.tick = loop.tick
      f.update = ran > 0 and (opts.update or 0.0003) or 0.000002
      f.limiter = opts.limiter and opts.limiter(k) or 0
      local done = perf.record(cap, f, e)
    until done
    local info = { vsync = opts.vsync ~= false, post = "on", window = "1x1", native = true }
    return cap, perf.report(cap, info)
  end

  local function every(s)
    return function()
      return s
    end
  end

  it("classifies fixed, variable, limited, uncapped and unknown pacing", function()
    for _, hz in ipairs({ 60, 75, 100, 120, 144, 165, 240 }) do
      local p = perf.pacing(hz, true, 0, hz * 1.01, hz)
      assert.are.equal("fixed", p.kind, hz .. " Hz")
      assert.are.equal(hz, p.target_hz)
    end
    local vrr = perf.pacing(120, true, 0, 90, 90)
    assert.are.equal("variable", vrr.kind)
    assert.truthy(vrr.text:find("cannot tell them apart", 1, true))
    local lim = perf.pacing(120, true, 60, 60, 60)
    assert.are.equal("limit", lim.kind)
    assert.are.equal(60, lim.target_hz)
    -- a limit at or above the refresh rate with vsync on does nothing
    assert.are.equal("fixed", perf.pacing(120, true, 144, 120, 120).kind)
    -- with vsync off the limit is the pacing
    assert.are.equal("limit", perf.pacing(60, false, 144, nil, 144).kind)
    assert.are.equal("uncapped", perf.pacing(60, false, 0, nil, 400).kind)
    assert.are.equal("unknown", perf.pacing(0, true, 0, 60, 60).kind)
    assert.are.equal(60, perf.target_hz(120, true, 60))
    assert.are.equal(144, perf.target_hz(144, true, 0))
    assert.are.equal(60, perf.target_hz(0, true, 0))
  end)

  it("passes a clean run at every fixed refresh rate from 60 to 240 Hz", function()
    for _, hz in ipairs({ 60, 75, 100, 120, 144, 165, 240 }) do
      local cap, rep = cadence_run({ refresh = hz, interval = every(1 / hz) })
      assert.are.equal("PASS", rep.timing.verdict, hz .. " Hz")
      assert.truthy(field(rep, "pacing"):find("^fixed refresh: presenting at the display's " .. hz))
      assert.are.equal(perf.missed_limit(hz), cap.missed_limit)
      assert.are.equal(0, cap.missed)
      -- the update histogram holds the tick frames only
      local ticks = cap.tick_end - cap.tick_start
      assert.is_true(math.abs(cap.update.n - ticks) <= 1, hz .. " Hz: " .. cap.update.n)
      assert.are.equal(cap.interval.n, cap.update.n + cap.idle_frames)
      if hz > 60 then
        assert.is_true(cap.idle_frames > 0)
      end
      assert.truthy(field(rep, "update_ms"):find("frames that ran a tick", 1, true))
    end
  end)

  it("does not loosen the update budget above 60 Hz", function()
    -- every tick frame takes 2.5 ms: over the 2 ms budget at any rate,
    -- although at 240 Hz three frames in four run no tick
    for _, hz in ipairs({ 60, 120, 240 }) do
      local _, rep = cadence_run({ refresh = hz, interval = every(1 / hz), update = 0.0025 })
      assert.are.equal("FAIL", rep.timing.verdict, hz .. " Hz")
      assert.truthy(rep.timing.failures[1]:find("^update p95 2%.50"), rep.timing.failures[1])
    end
  end)

  it("judges an intentional frame limit against the limit's interval", function()
    -- 60 Hz limit on a 120 Hz display: 16.7 ms frames are on time
    local cap, rep = cadence_run({
      refresh = 120,
      limit = 60,
      interval = every(1 / 60),
      limiter = function()
        return 0.012
      end,
    })
    assert.are.equal(25, cap.missed_limit)
    assert.are.equal("PASS", rep.timing.verdict)
    assert.truthy(field(rep, "pacing"):find("^frame%-rate limit 60 Hz %(intentional"))
    assert.truthy(field(rep, "fps_limit"):find("^60 Hz"))
    assert.truthy(field(rep, "limiter_ms"):find("^mean=12%.000"))
    -- the limiter's sleep is its own part of the breakdown, not unaccounted
    assert.truthy(field(rep, "long_interval_01"):find(" limiter=12.000 ", 1, true))
    -- 16.667 ms - update 0.3 - draw 2 - limiter 12 (without the limiter
    -- span it would be 14.367)
    assert.truthy(
      field(rep, "unaccounted_ms"):find("^mean=2%.36[67]"),
      field(rep, "unaccounted_ms")
    )
    -- frames missed against the limit fail; a limit not held is INCOMPLETE
    local _, late = cadence_run({
      refresh = 120,
      limit = 60,
      interval = function(k)
        return (k == 100 or k == 200 or k == 300) and 0.034 or 1 / 60
      end,
    })
    assert.are.equal("FAIL", late.timing.verdict)
    assert.truthy(late.timing.failures[1]:find("missed-frame proxy 3 of 2000", 1, true))
    local _, slow = cadence_run({ refresh = 120, limit = 60, interval = every(1 / 50) })
    assert.are.equal("INCOMPLETE", slow.timing.verdict)
    assert.truthy(slow.timing.notes[1]:find("60 Hz frame limit was not held", 1, true))
  end)

  it("never passes a run presenting at another rate than the display reports", function()
    -- 90 Hz on a 120 Hz display: variable refresh or not held, unknowable
    local _, rep = cadence_run({ refresh = 120, interval = every(1 / 90) })
    assert.are_not.equal("PASS", rep.timing.verdict)
    assert.truthy(field(rep, "pacing"):find("^variable or unmatched refresh: measured 90"))
  end)

  it("reports the sample's wall-clock start for matching system logs", function()
    local cap = cadence_run({ interval = every(1 / 60), frames = 10 })
    local rep = perf.report(cap, {
      vsync = true,
      post = "on",
      window = "1x1",
      sample_started = "2026-12-09 10:00:00 +0100",
    })
    assert.are.equal("2026-12-09 10:00:00 +0100", field(rep, "sample_started"))
  end)
end)
