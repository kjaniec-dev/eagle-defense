local H = require("tests.sim.helpers")
local S = require("tests.sim.stage_helpers")
local units = require("src.sim.units")

local HALF = units.SNAP

local function drive(w, ticks, direction, shoot)
  S.run(w, ticks, function(i)
    return H.frame({ dir = direction, press = shoot and i % 2 == 1 })
  end)
end

describe("production battlefield routes", function()
  it("stage 28 opens its center gate with basic fire and keeps its windows impassable", function()
    local w = S.world({ stage = 28, rules = 3, spawner = false })
    local p1 = S.player(w, 1)
    p1.x, p1.y = 4 * HALF, 15 * HALF
    drive(w, 40, "up", true)
    assert.equal(15 * HALF, p1.y)

    p1.x = 12 * HALF
    drive(w, 1, "up")
    assert.equal(15 * HALF, p1.y)
    drive(w, 180, "up", true)
    assert.is_true(p1.y < 13 * HALF)
  end)

  it("stage 32 carries momentum on the rink after release", function()
    local w = S.world({ stage = 32, rules = 3, spawner = false })
    local p1 = S.player(w, 1)
    p1.x, p1.y = 11 * HALF, 11 * HALF
    drive(w, 12, "right")
    local release = p1.x
    drive(w, 40)
    assert.equal(release + w.tuning.ice_slide_distance, p1.x)
    assert.equal(11 * HALF, p1.y)
  end)

  it("stage 48 admits tanks at both bridge types and stops them at the moat", function()
    for _, route in ipairs({ { 2, true }, { 12, true }, { 20, false }, { 22, true } }) do
      local w = S.world({ stage = 48, rules = 3, spawner = false })
      local p1 = S.player(w, 1)
      p1.x, p1.y = route[1] * HALF, 14 * HALF
      drive(w, 60, "up")
      if route[2] then
        assert.is_true(p1.y < 12 * HALF, "bridge at column " .. route[1])
      else
        assert.equal(14 * HALF, p1.y)
      end
    end
  end)
end)
