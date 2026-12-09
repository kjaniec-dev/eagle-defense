-- The optional frame limiter (src/core/pacer.lua): a grid of frame starts
-- at the limit, no burst after a stall, oversleep absorbed, and it never
-- touches the simulation (the loop still ticks at 60 Hz under any limit).

local pacer = require("src.core.pacer")
local loop_mod = require("src.core.loop")

-- Simulates frames that each take `work(i)` seconds after their start,
-- with the limiter's sleep (plus `oversleep(i)`) after each present.
-- Returns the frame start times.
local function run(limit, n, work, oversleep)
  local p = pacer.new(limit)
  local now, starts = 0, {}
  for i = 1, n do
    starts[i] = now
    now = now + work(i)
    local wait = p:delay(now)
    assert(wait >= 0)
    now = now + wait + (wait > 0 and oversleep and oversleep(i) or 0)
  end
  return starts
end

describe("core.pacer (optional frame limiter)", function()
  it("rejects limits outside 30..1000 Hz", function()
    assert.has_error(function()
      pacer.new(10)
    end)
    assert.has_error(function()
      pacer.new(2000)
    end)
    assert.has_error(function()
      pacer.new("60")
    end)
  end)

  it("starts frames exactly one period apart when frames are short", function()
    for _, hz in ipairs({ 30, 60, 120, 144, 240 }) do
      local starts = run(hz, 200, function()
        return 0.002
      end)
      for i = 3, #starts do
        assert.is_true(math.abs(starts[i] - starts[i - 1] - 1 / hz) < 1e-9, hz .. " Hz")
      end
    end
  end)

  it("keeps the average rate when the sleep overshoots", function()
    local starts = run(60, 601, function()
      return 0.003
    end, function(i)
      return (i % 3) * 0.0007 -- up to 1.4 ms late
    end)
    local rate = 600 / (starts[601] - starts[1])
    assert.is_true(math.abs(rate - 60) < 0.1, ("rate %.3f"):format(rate))
  end)

  it("never sleeps when frames are slower than the limit", function()
    local p = pacer.new(120)
    local now = 0
    p:delay(now)
    for _ = 1, 50 do
      now = now + 0.020 -- 50 FPS, under the 120 Hz limit
      assert.are.equal(0, p:delay(now))
    end
  end)

  it("restarts the grid after a stall: no burst of unthrottled frames", function()
    local p = pacer.new(60)
    local now = 0
    p:delay(now)
    now = 0.5 -- a 500 ms stall
    assert.are.equal(0, p:delay(now))
    -- the following short frames are paced at once, one period apart
    now = now + 0.001
    local wait = p:delay(now)
    assert.is_true(math.abs(now + wait - (0.5 + 1 / 60)) < 1e-9)
  end)

  it("a limit never changes the simulation's 60 Hz tick rate", function()
    for _, hz in ipairs({ 30, 50, 60, 90, 144 }) do
      local starts = run(hz, hz * 10 + 1, function()
        return 0.001
      end)
      local loop = loop_mod.new()
      for i = 2, #starts do
        loop:advance(starts[i] - starts[i - 1], function() end)
      end
      local elapsed = starts[#starts] - starts[1]
      assert.is_true(math.abs(loop.tick - elapsed * 60) <= 1, hz .. " Hz: " .. loop.tick)
      assert.are.equal(0, loop.dropped)
    end
  end)
end)
