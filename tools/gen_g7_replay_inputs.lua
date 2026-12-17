-- Author the four rules-3 inputs for the frozen campaign (G7_PLAN T-9).
-- Follow with tools/update_goldens.lua on tests/fixtures/replays/*_g7_*.lua
-- to write the checkpoints. All entries use campaign seed 1.
package.path = "./?.lua;" .. package.path

local campaign = require("src.sim.campaign")
local level = require("src.sim.level")
local replay = require("src.sim.replay")
local serialize = require("src.core.serialize")
local sim = require("src.sim.sim")
local tuning = require("src.sim.tuning")
local stage_bot = require("src.app.stage_bot")
local frozen = require("tools.lib.frozen")
local levels = require("tools.lib.levels")

local active = tuning.load()
local lock = assert(loadfile("tests/fixtures/campaign_v1.lock.lua"))()
local specs = {
  { name = "stage13_g7_countryside", stage = 13, players = 1 },
  { name = "stage28_g7_industrial", stage = 28, players = 2, lives = 4, level = 2 },
  { name = "stage32_g7_winter", stage = 32, players = 1, lives = 4, level = 2 },
  { name = "stage47_g7_stronghold", stage = 47, players = 2, lives = 5, level = 3 },
}

for _, spec in ipairs(specs) do
  local built = level.load_stage(spec.stage, levels.read_stage)
  local entry = lock.stages[spec.stage]
  local stage_id = level.stage_id(built, spec.players)
  assert(entry and stage_id == entry[("stage_id_%dp"):format(spec.players)], spec.name)
  local seed = campaign.stage_seed(1, spec.stage)
  local carry = campaign.fresh_carry(spec.players, {
    lives = spec.lives or active.values.start_lives,
    score = 0,
    level = spec.level or 0,
  })
  local world = sim.new({
    arena = built,
    tuning = active.values,
    seed = seed,
    players = spec.players,
    rules = 3,
    carry = carry,
  })
  local bot = stage_bot.new({ collect = true })
  local rec = replay.new_recording({
    name = spec.name,
    description = ("G7 rules-3 golden: %s (%dP), fixed bot input"):format(built.name, spec.players),
    stage = spec.stage,
    players = spec.players,
    stage_id = stage_id,
    rules = 3,
    carry = carry,
    seed = seed,
    tuning_id = tuning.id_for(active, 3),
    tuning_version = active.version,
  })
  local codes = {}
  for i = 1, 1200 do
    local frame = stage_bot.frame(bot, world)
    codes[i] = replay.encode_frame(frame)
    sim.step(world, frame)
    world.events:drain()
  end
  rec.frames = replay.compress(codes)
  local path = ("tests/fixtures/replays/%s.lua"):format(rec.name)
  local file = assert(frozen.open_write(path))
  assert(file:write(serialize.encode(rec)))
  assert(file:close())
  print(
    ("gen_g7: %s, stage seed %u, %d ticks, outcome %s"):format(
      rec.name,
      seed,
      #codes,
      world.outcome or "in progress"
    )
  )
end
