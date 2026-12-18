local interpolation = require("src.render.interpolation")
local terrain = require("src.sim.terrain")

local function fixture()
  local cells = {}
  for i = 1, 52 * 52 do
    cells[i] = terrain.EMPTY
  end
  local t = { id = 1, x = 686, y = 640, facing = "right", present = true }
  return { tanks = { t }, cells = cells, tuning = { player_speed = 7, enemy_speed = { 7 } } }, t
end

local function position(state, board)
  local t = board.tanks[1]
  local visible = { id = t.id, x = math.floor(t.x * 24 / 256), y = math.floor(t.y * 24 / 256) }
  interpolation.place(state, { visible }, board.cells, 0.25, 24, 0, 0)
  return visible.x
end

describe("optional tank interpolation", function()
  it("snaps between consecutive centers while leaving coordinates and cells intact", function()
    local board, t = fixture()
    local state = interpolation.new()
    interpolation.capture(state, board, {}, 24)
    assert.are.equal(64, position(state, board))
    t.x = t.x + 7
    interpolation.capture(state, board, {}, 24)
    assert.are.equal(64, position(state, board))
    assert.are.equal(693, t.x)
    assert.are.equal(terrain.EMPTY, board.cells[1])
  end)

  local cases = { "turn", "respawn", "absence", "teleport", "forest", "occluded corridor" }
  for _, fall in ipairs(cases) do
    it("uses the current position when a " .. fall .. " breaks continuity", function()
      local board, t = fixture()
      local state = interpolation.new()
      if fall == "absence" then
        t.present = false
      end
      if fall == "forest" then
        board.cells[10 * 52 + 11] = terrain.CODE.forest
      end
      interpolation.capture(state, board, {}, 24)
      t.x, t.present = t.x + 7, true
      local events = {}
      if fall == "turn" then
        t.facing = "down"
      end
      if fall == "respawn" then
        events = { { type = "tank_respawn", tank = 1 } }
      end
      if fall == "teleport" then
        t.x = 800
      end
      -- This canopy is clear of the tank endpoints, but intersects the
      -- swept box used by attached visual layers.
      if fall == "occluded corridor" then
        board.cells[9 * 52 + 11] = terrain.CODE.forest
      end
      interpolation.capture(state, board, events, 24)
      assert.are.equal(math.floor(t.x * 24 / 256), position(state, board))
    end)
  end
end)
