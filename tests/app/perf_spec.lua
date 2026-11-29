-- Performance capture helpers (src/app/perf.lua; G3_PLAN §12.4, C7): the
-- statistics, the missed-vsync rule, warm-up and controlled-GC baselines,
-- the budget problems and the presentation-only stress events.

local perf = require("src.app.perf")

describe("perf statistics", function()
  it("percentiles use the nearest rank", function()
    local s = {}
    for i = 1, 100 do
      s[i] = i
    end
    assert.are.equal(50, perf.percentile(s, 50))
    assert.are.equal(95, perf.percentile(s, 95))
    assert.are.equal(100, perf.percentile(s, 100))
    assert.are.equal(0, perf.percentile({}, 50))
  end)

  it("summarize gives mean, p50, p95, p99 and max", function()
    local r = perf.summarize({ 3, 1, 2, 10 })
    assert.are.equal(4, r.n)
    assert.are.equal(4, r.mean)
    assert.are.equal(2, r.p50)
    assert.are.equal(10, r.max)
  end)

  it("a missed vsync is an interval above 1.5 x the refresh interval", function()
    local n, limit = perf.missed({ 16.6, 16.7, 25.1, 33.4, 24.9 }, 60)
    assert.are.equal(25, limit)
    assert.are.equal(2, n)
    assert.are.equal(1, (perf.missed({ 8.3, 12.6 }, 120)))
  end)
end)

describe("perf capture", function()
  local function env()
    local heap = 1000
    return {
      gc = function(what)
        if what == "count" then
          return heap
        end
      end,
      grow = function(k)
        heap = heap + k
      end,
    }
  end

  local function frame(t, tex)
    return {
      presented = t / 60,
      update = 0.001,
      draw = 0.002,
      tick = t,
      dropped = 0,
      stats = {
        texturememory = tex or 100,
        drawcalls = 40,
        canvasswitches = 10,
        shaderswitches = 6,
      },
    }
  end

  it("skips the warm-up, takes GC baselines and stops after the frames", function()
    local e = env()
    local cap = perf.new({ perf = 10 })
    local done, n = false, 0
    while not done do
      n = n + 1
      done = perf.record(cap, frame(n), e)
    end
    assert.are.equal(perf.WARMUP + 1 + 10, n)
    assert.are.equal(10, #cap.interval)
    local rep = perf.report(cap, { refresh = 60, vsync = true, post = "on", window = "1x1" })
    assert.are.same({}, rep.problems)
  end)

  it("reports heap growth, texture changes and budget overruns as problems", function()
    local e = env()
    local cap = perf.new({ perf = 5 })
    local n = 0
    repeat
      n = n + 1
      local f = frame(n, n > perf.WARMUP + 3 and 200 or 100)
      f.stats.drawcalls = n > perf.WARMUP + 2 and 150 or 40
      if n == perf.WARMUP + 5 then
        e.grow(1024)
      end
      local done = perf.record(cap, f, e)
    until done
    local rep = perf.report(cap, { refresh = 60, vsync = true, post = "on", window = "1x1" })
    local text = table.concat(rep.problems, "\n")
    assert.truthy(text:find("draw calls max 150", 1, true))
    assert.truthy(text:find("Lua heap grew", 1, true))
    assert.truthy(text:find("texture memory changed", 1, true))
  end)

  it("a soak fails on a frame interval above 50 ms", function()
    local e = env()
    local cap = perf.new({ soak = 1 })
    local n, t = 0, 0
    repeat
      n = n + 1
      t = t + (n == perf.WARMUP + 20 and 0.06 or 1 / 60)
      local f = frame(n)
      f.presented = t
      local done = perf.record(cap, f, e)
    until done
    local rep = perf.report(cap, { refresh = 60, vsync = true, post = "on", window = "1x1" })
    assert.truthy(table.concat(rep.problems, "\n"):find("soak: frame interval", 1, true))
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
