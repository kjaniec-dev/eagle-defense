-- The G4 stage benchmark workload in pure simulation (G4_PLAN §15.7, C6):
-- the real app state in stage mode, wired as src/app/app.lua wires perf
-- mode (the stage bot as the player script, benchmark-only restarts, the
-- coverage counter on every tick), without drawing. Proves coverage before
-- any native run: the stage02-2p workload reaches the 6-enemy cap, kills,
-- armor hits, terrain destruction and spawns, with terminal ticks within
-- 1 %; restarts happen only with ctx.auto_restart and use seed + restart
-- count; and the coverage gate rejects an idle (dominated-by-terminal) run.

local levels = require("tools.lib.levels")
local arena_state = require("src.app.states.arena")
local perf = require("src.app.perf")
local sim = require("src.sim.sim")

local IDLE = {
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
}

-- The app state for a stage benchmark; `bot` false gives an idle player.
local function workload(stage, players, opts)
  opts = opts or {}
  local cov = perf.coverage_new(perf.workload_name(stage, players))
  local bot = perf.stage_bot_new()
  local ctx = {
    stage = stage,
    players = players,
    rules = 1, -- the frozen G4 benchmark workload (the app default for --perf)
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
    auto_restart = opts.auto_restart ~= false,
    present_extra = function(_, events, world)
      perf.coverage_tick(cov, world, events, true)
      return events, world
    end,
  }
  if opts.bot ~= false then
    ctx.frame_for = function(world)
      return perf.stage_frame(bot, world)
    end
  end
  local st = arena_state.new(ctx)
  st:enter()
  return st, cov
end

describe("the stage02-2p benchmark workload (C6)", function()
  it("covers the cap, kills, armor, terrain and spawns with terminal ticks <= 1 %", function()
    local st, cov = workload(2, 2)
    local seeds = { [st.world.rng:get_state()] = true }
    for _ = 1, 9000 do
      local before = st.world
      st:tick(IDLE)
      if st.world ~= before then
        seeds[st.world.rng:get_state()] = true
      end
    end
    assert.are.equal("stage02-2p", cov.workload)
    assert.are.same({}, perf.coverage_problems(cov))
    assert.are.equal(9000, cov.ticks)
    assert.are.equal(cov.ticks, cov.active_ticks + cov.terminal_ticks)
    assert.are.equal(6, cov.cap)
    assert.are.equal(6, cov.occupancy_max)
    assert.is_true(cov.cap_ticks > 0)
    assert.is_true(cov.kills >= 10, "kills " .. cov.kills)
    assert.is_true(cov.armor_hits >= 1)
    assert.is_true(cov.cells >= 10)
    -- every restart is counted, one terminal tick each, a new seed each
    assert.are.equal(st.restarts, cov.restarts)
    assert.is_true(cov.terminal_ticks <= cov.restarts + 1)
    assert.are.equal(cov.victories + cov.defeats, cov.terminal_ticks)
    local n = 0
    for _ in pairs(seeds) do
      n = n + 1
    end
    assert.is_true(n >= cov.restarts + 1)
    -- the report carries the coverage fields and accepts the run
    local rep = perf.report(perf.new({ perf = 1 }), { coverage = cov })
    local names = {}
    for _, f in ipairs(rep.fields) do
      names[f[1]] = f[2]
    end
    assert.are.equal("stage02-2p", names.workload)
    for _, k in ipairs({ "active_ticks", "terminal_ticks", "restarts", "occupancy", "combat" }) do
      assert.is_not_nil(names[k], k)
    end
    for _, p in ipairs(rep.problems) do
      assert.is_nil(p:find("invalid workload", 1, true), p)
    end
  end)

  it("restarts only in the benchmark: without auto_restart the world stays frozen", function()
    local st = workload(2, 1, { auto_restart = false, bot = false })
    while not st.world.outcome do
      st:tick(IDLE)
    end
    local w, tick = st.world, st.world.tick
    local h = sim.hash(w)
    for _ = 1, 120 do
      st:tick(IDLE)
    end
    assert.are.equal(w, st.world)
    assert.are.equal(0, st.restarts)
    assert.are.equal(tick + 120, w.tick)
    w.tick = tick
    assert.are.equal(h, sim.hash(w))
  end)

  it("a benchmark restart reuses the presentation's terrain canvases", function()
    local st = workload(2, 2, { bot = false })
    local canvas = {}
    st.pres.terrain.canvas, st.pres.terrain.canopy = canvas, canvas
    while not st.world.outcome do
      st:tick(IDLE)
    end
    st:tick(IDLE) -- the restart tick
    assert.are.equal(1, st.restarts)
    assert.is_nil(st.world.outcome)
    assert.are.equal(canvas, st.pres.terrain.canvas)
    assert.are.equal(canvas, st.pres.terrain.canopy)
    assert.are.equal(st.world.tick, 1)
  end)

  it("the coverage gate rejects an idle run dominated by terminal ticks", function()
    local st, cov = workload(2, 2, { auto_restart = false, bot = false })
    for _ = 1, 6000 do
      st:tick(IDLE)
    end
    local problems = table.concat(perf.coverage_problems(cov), "; ")
    assert.matches("terminal ticks", problems)
    assert.matches("no enemy destroyed", problems)
    -- and the report turns it into a structural failure
    local rep = perf.report(perf.new({ perf = 1 }), { coverage = cov })
    local status, code = perf.status(rep, "perf")
    assert.matches("structural=FAIL", status)
    assert.are.equal(1, code)
  end)
end)
