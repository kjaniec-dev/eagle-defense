-- Rules-3 recordings of the frozen G7 campaign, one per new environment.
local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local campaign = require("src.sim.campaign")
local tuning = require("src.sim.tuning")
local replay = require("src.sim.replay")
local sim = require("src.sim.sim")
local layout = require("src.render.layout")

local DIR = "tests/fixtures/replays/"
local active = tuning.load()
local lock = assert(loadfile("tests/fixtures/campaign_v1.lock.lua"))()
local cases = {
  {
    name = "stage13_g7_countryside",
    stage = 13,
    env = "countryside",
    players = 1,
    lives = 3,
    level = 0,
    pickups = 0,
  },
  {
    name = "stage28_g7_industrial",
    stage = 28,
    env = "industrial",
    players = 2,
    lives = 4,
    level = 2,
    pickups = 0,
  },
  {
    name = "stage32_g7_winter",
    stage = 32,
    env = "winter",
    players = 1,
    lives = 4,
    level = 2,
    pickups = 0,
  },
  {
    name = "stage47_g7_stronghold",
    stage = 47,
    env = "stronghold",
    players = 2,
    lives = 5,
    level = 3,
    pickups = 1,
  },
}

local function path_of(spec)
  return DIR .. spec.name .. ".lua"
end

describe("G7 golden replays", function()
  it("includes exactly the four production chapter recordings", function()
    local paths = {}
    for _, spec in ipairs(cases) do
      paths[#paths + 1] = path_of(spec)
    end
    assert.are.same(paths, fs.list_files(DIR, "_g7_.*%.lua$"))
  end)

  for _, spec in ipairs(cases) do
    it(spec.name .. " matches its frozen entry and plays identically at 24 and 32 px", function()
      local r = assert(serialize.decode(assert(fs.read(path_of(spec)))))
      local entry = lock.stages[spec.stage]
      assert.are.equal(spec.name, r.name)
      assert.are.equal(spec.stage, r.stage)
      assert.are.equal(spec.env, entry.env)
      assert.are.equal(spec.players, r.players)
      assert.are.equal(3, r.rules)
      assert.are.equal("cb459ac5", r.tuning_id)
      assert.are.equal(campaign.stage_seed(1, spec.stage), r.seed)
      assert.are.equal(entry[("stage_id_%dp"):format(spec.players)], r.stage_id)
      assert.are.same(
        campaign.fresh_carry(spec.players, {
          lives = spec.lives,
          score = 0,
          level = spec.level,
        }),
        r.carry
      )
      assert.are.equal(1200, #replay.expand(r.frames))
      assert.are.equal(20, #r.checkpoints)
      for _, tile_px in ipairs({ 24, 32 }) do
        local counts = { tank_spawn = 0, shot = 0, terrain_destroyed = 0, powerup_taken = 0 }
        local ok, err = replay.verify(r, active, {
          resolve_stage = levels.read_stage,
          on_tick = function(world, _, events)
            local before = sim.hash(world)
            local view = layout.build(world, tile_px, 0, 0)
            local present = 0
            for _, tank in ipairs(world.tanks) do
              if tank.present then
                present = present + 1
              end
            end
            assert.are.equal(present, #view.tanks)
            assert.are.equal(before, sim.hash(world))
            for _, event in ipairs(events) do
              if counts[event.type] then
                counts[event.type] = counts[event.type] + 1
              end
            end
          end,
        })
        assert.is_true(ok, err)
        assert.is_true(counts.tank_spawn > 0)
        assert.is_true(counts.shot > 0)
        assert.is_true(counts.terrain_destroyed > 0)
        assert.are.equal(spec.pickups, counts.powerup_taken)
      end
    end)
  end

  it("reproduces the recorded checkpoints in a second LuaJIT process", function()
    local paths = {}
    for _, spec in ipairs(cases) do
      paths[#paths + 1] = path_of(spec)
    end
    local cmd = "luajit tools/update_goldens.lua --check " .. table.concat(paths, " ")
    local process = assert(io.popen(cmd .. " 2>&1; echo rc=$?"))
    local output = process:read("*a")
    process:close()
    assert.matches("rc=0", output, 1, true)
    for _, path in ipairs(paths) do
      assert.matches(path .. " up to date (20 checkpoints)", output, 1, true)
    end
  end)
end)
