local retained_heap = require("tools.lib.retained_heap")

local function enqueue_finalizer()
  local data = string.rep("f", 400 * 1024)
  local token = newproxy(true)
  getmetatable(token).__gc = function()
    return #data
  end
end

describe("settled Lua heap measurement", function()
  it("collects data released by a finalizer before counting retained bytes", function()
    local before = retained_heap.measure()
    enqueue_finalizer()
    local growth = retained_heap.measure() - before
    assert.is_true(growth < 256, ("finalizer data still counted: %.2f KiB"):format(growth))
  end)

  it("still counts a live retained allocation against the cycle budget", function()
    local before = retained_heap.measure()
    local data = string.rep("r", 400 * 1024)
    local growth = retained_heap.measure() - before
    assert.are.equal(400 * 1024, #data)
    assert.is_true(growth > 256, ("live data disappeared: %.2f KiB"):format(growth))
  end)
end)
