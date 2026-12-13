-- A stage replay resolves from levels/NN.lua and its stage_id alone: the
-- campaign catalog is never read (G7_PLAN §2.2, §2.7). The eight stage
-- goldens verify with the catalog made unreadable, and with another order.

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local levels = require("tools.lib.levels")
local config = require("config.campaign")

local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }

local function stage_goldens()
  local out = {}
  for _, path in ipairs(fs.list_files("tests/fixtures/replays", "%.lua$")) do
    local r = assert(serialize.decode(assert(fs.read(path))))
    if r.stage and not path:find("_g7_", 1, true) then
      out[#out + 1] = { path = path, replay = r }
    end
  end
  return out
end

-- Runs `body` with the catalog table emptied (every read raises) and filled
-- with `fields`; restores it afterwards.
local function with_catalog(fields, body)
  local saved = {}
  for k, v in pairs(config) do
    saved[k] = v
  end
  for k in pairs(saved) do
    config[k] = nil
  end
  for k, v in pairs(fields) do
    config[k] = v
  end
  setmetatable(config, {
    __index = function(_, k)
      error("the replay runner read config.campaign." .. tostring(k))
    end,
  })
  local ok, err = pcall(body)
  setmetatable(config, nil)
  for k in pairs(fields) do
    config[k] = nil
  end
  for k, v in pairs(saved) do
    config[k] = v
  end
  assert(ok, err)
end

local function verify_all()
  local list = stage_goldens()
  assert.are.equal(8, #list)
  for _, g in ipairs(list) do
    local ok, err = replay.verify(g.replay, ACTIVE, OPTS)
    assert.is_true(ok, g.path .. ": " .. tostring(err))
  end
end

describe("replay resolution and the campaign catalog", function()
  it("never reads it", function()
    with_catalog({}, verify_all)
  end)

  it("gives the same checkpoints under orders of 1, 2 and 50 stages", function()
    for _, n in ipairs({ 1, 2, 50 }) do
      local order = {}
      for i = 1, n do
        order[i] = i
      end
      with_catalog({ version = 1, stages = order, target = 50, chapters = {} }, verify_all)
    end
  end)

  it("gives the same checkpoints under a shuffled 50-stage order", function()
    local order = {}
    for i = 1, 50 do
      order[i] = (i * 17) % 50 + 1
    end
    with_catalog({ version = 9, stages = order, target = 50, chapters = {} }, verify_all)
  end)
end)
