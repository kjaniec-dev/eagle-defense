-- Generates the InputFrames of the G4 golden stage replays (G4_PLAN §10,
-- §15.6). One-off authoring aid, kept for provenance. It writes the
-- fixtures with empty checkpoints; then run
--   luajit tools/update_goldens.lua tests/fixtures/replays/stage01_win.lua \
--     tests/fixtures/replays/stage02_loss.lua
-- to compute them.
--   luajit tools/gen_g4_replay_inputs.lua
-- Running it again overwrites those two fixtures, which is a golden
-- regeneration and must be called out in the PR.
--
-- The players follow the deterministic stage bot (src/app/stage_bot.lua)
-- against a live simulation at the committed tuning, until the stage's
-- outcome, then 60 more ticks (the frozen world). The generator asserts the
-- outcome each golden is named for and records the stage_id (C5).
--   stage01_win   stage 01, 2P, seed 1: the bot clears all 20 enemies
--   stage02_loss  stage 02, 1P, seed 1: the HQ falls
package.path = "./?.lua;" .. package.path
local frozen = require("tools.lib.frozen")
local replay = require("src.sim.replay")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local bot = require("src.app.stage_bot")

local ACTIVE = tuning.load()
local TAIL = 60
local LIMIT = 18000

local SPECS = {
  {
    name = "stage01_win",
    stage = 1,
    players = 2,
    seed = 1,
    outcome = "victory",
    description = "G4 golden: stage 01 in 2P; the scripted defence clears the 20-enemy roster "
      .. "(sequence order), then 60 frozen ticks after stage_clear",
  },
  {
    name = "stage02_loss",
    stage = 2,
    players = 1,
    seed = 1,
    outcome = "defeat",
    description = "G4 golden: stage 02 in 1P (seeded roster, all archetypes, steel, water, "
      .. "forest, ice); the HQ falls, then 60 frozen ticks after game_over",
  },
}

local function generate(spec)
  local built = level.load_stage(spec.stage, levels.read_stage)
  local w = sim.new({
    arena = built,
    tuning = ACTIVE.values,
    seed = spec.seed,
    players = spec.players,
  })
  local state = bot.new()
  local codes = {}
  local tail = nil
  while true do
    local frame = bot.frame(state, w)
    if spec.players == 1 then
      frame[2] = { dir = nil, fire = false, fire_pressed = false }
    end
    codes[#codes + 1] = replay.encode_frame(frame)
    sim.step(w, frame)
    local bad = sim.violations(w)
    assert(#bad == 0, spec.name .. ": " .. table.concat(bad, "; "))
    w.events:drain()
    if w.outcome and not tail then
      tail = TAIL
    elseif tail then
      tail = tail - 1
    end
    if tail == 0 then
      break
    end
    assert(w.tick < LIMIT, spec.name .. ": no outcome within " .. LIMIT .. " ticks")
  end
  assert(
    w.outcome == spec.outcome,
    ("%s: outcome %s, %s expected"):format(spec.name, tostring(w.outcome), spec.outcome)
  )
  local r = replay.new_recording({
    name = spec.name,
    description = spec.description,
    stage = spec.stage,
    players = spec.players,
    stage_id = level.stage_id(built, spec.players),
    seed = spec.seed,
    tuning_id = ACTIVE.id,
    tuning_version = ACTIVE.version,
  })
  r.frames = replay.compress(codes)
  local path = ("tests/fixtures/replays/%s.lua"):format(spec.name)
  local f = assert(frozen.open_write(path))
  f:write(serialize.encode(r))
  f:close()
  print(
    ("gen_g4: %s %s at tick %d, %d ticks, %d runs"):format(
      path,
      w.outcome,
      w.outcome_tick,
      #codes,
      #r.frames
    )
  )
end

for _, spec in ipairs(SPECS) do
  generate(spec)
end
