local H = require("tests.sim.helpers")
local S = require("tests.sim.stage_helpers")
local terrain = require("src.sim.terrain")
local units = require("src.sim.units")

local HALF = units.SNAP

local function drive(w, ticks, direction, shoot)
  S.run(w, ticks, function(i)
    return H.frame({ dir = direction, press = shoot and i % 2 == 1 })
  end)
end

describe("production battlefield routes", function()
  it(
    "stage 08 has a shoot-free center crossing while the water and brick on each side stop tanks",
    function()
      for _, route in ipairs({
        { 4, false },
        { 8, false },
        { 12, true },
        { 16, false },
        { 20, false },
      }) do
        local w = S.world({ stage = 8, rules = 3, spawner = false })
        local tank = S.player(w, 1)
        tank.x, tank.y = route[1] * HALF, 13 * HALF
        drive(w, 60, "up")
        if route[2] then
          assert.is_true(tank.y < 11 * HALF)
        else
          assert.equal(13 * HALF, tank.y)
        end
      end
    end
  )

  for _, route in ipairs({
    { stage = 22, col = 4, start = 13, pass = 11 },
    { stage = 26, col = 8, start = 17, pass = 14 },
    { stage = 46, col = 4, start = 8, pass = 5 },
  }) do
    it(("stage %02d provides a flank route without shooting"):format(route.stage), function()
      local w = S.world({ stage = route.stage, rules = 3, spawner = false })
      local tank = S.player(w, 1)
      tank.x, tank.y = route.col * HALF, route.start * HALF
      drive(w, 60, "up")
      assert.is_true(tank.y < route.pass * HALF)
    end)
  end

  it("stage 21's forward cover intercepts hostile fire before the original lintel", function()
    local w = S.world({ stage = 21, rules = 3, spawner = false })
    local enemy = S.enemy(w, "power", 12 * HALF, 15 * HALF, { hold = true })
    H.add_bullet(w, enemy.id, 13 * HALF - w.tuning.bullet_size / 2, 17 * HALF, "down", 17)
    local events = S.run(w, 60, H.frame())
    local hit
    for _, event in ipairs(events) do
      if event.type == "terrain_destroyed" then
        hit = event
      end
    end
    assert.is_truthy(hit)
    assert.is_true(w.hq.alive)
    assert.equal(terrain.CODE.empty, H.cell(w, 25, 38))
    assert.equal(terrain.CODE.brick, H.cell(w, 25, 40))
  end)

  for _, stage in ipairs({ 9, 15, 44 }) do
    it(
      ("stage %02d places its first carrier as Armor on the center lane in both modes"):format(
        stage
      ),
      function()
        for players = 1, 2 do
          local w = S.world({ stage = stage, players = players, rules = 3 })
          local first_carrier
          for _, event in ipairs(S.run(w, 1000, H.frame())) do
            if event.type == "tank_spawn" and event.roster == 4 then
              first_carrier = event
              break
            end
          end
          assert.is_truthy(first_carrier)
          assert.equal("armor", first_carrier.archetype)
          assert.equal(12 * HALF, first_carrier.x)
        end
      end
    )
  end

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
