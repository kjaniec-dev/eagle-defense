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
local powerups = require("src.sim.powerups")
local stage_bot = require("src.app.stage_bot")
local C = require("tests.sim.campaign_helpers")

local IDLE = {
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
}

-- The app state for a stage benchmark; `bot` false gives an idle player;
-- opts.rules = 2 is the G5 workload (the app's `--perf --rules=2`).
local function workload(stage, players, opts)
  opts = opts or {}
  local rules = opts.rules or 1
  local cov = perf.coverage_new(perf.workload_name(stage, players, rules), rules)
  local bot = perf.stage_bot_new(rules)
  local ctx = {
    stage = stage,
    players = players,
    rules = rules, -- 1: the frozen G4 benchmark workload (the app default for --perf)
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

describe("the stage02-2p rules-2 benchmark workload (G5_PLAN §12)", function()
  it("is named apart and keeps the rules-1 name and counters unchanged", function()
    assert.are.equal("stage02-2p", perf.workload_name(2, 2))
    assert.are.equal("stage02-2p", perf.workload_name(2, 2, 1))
    assert.are.equal("stage02-2p-r2", perf.workload_name(2, 2, 2))
    local rep = perf.report(perf.new({ perf = 1 }), { coverage = perf.coverage_new("x") })
    for _, f in ipairs(rep.fields) do
      assert.are_not.equal("rules2", f[1]) -- a rules-1 report has no G5 counters
    end
  end)

  it("collects power-ups, drops, shields and keeps a valid workload without winning", function()
    local st, cov = workload(2, 2, { rules = 2 })
    for _ = 1, 12000 do
      st:tick(IDLE)
    end
    assert.are.equal(2, st.world.rules)
    assert.is_not_nil(st.world.prog)
    assert.are.equal("stage02-2p-r2", cov.workload)
    assert.are.same({}, perf.coverage_problems(cov))
    assert.is_true(cov.drops >= 1, "drops " .. cov.drops)
    assert.is_true(cov.pickups >= 1, "pickups " .. cov.pickups)
    local by_kind = 0
    for _, k in ipairs(powerups.KINDS) do
      by_kind = by_kind + cov.pickup_kinds[k]
    end
    assert.are.equal(cov.pickups, by_kind)
    assert.is_true(cov.shield_ticks > 0)
    assert.are.equal(6, cov.cap)
    assert.is_true(cov.terminal_ticks * 1000 <= cov.ticks * perf.COVERAGE.terminal_max_permille)
    -- the report carries the G5 counters, and no workload problem
    local rep = perf.report(perf.new({ perf = 1 }), { coverage = cov })
    local names = {}
    for _, f in ipairs(rep.fields) do
      names[f[1]] = f[2]
    end
    assert.matches("carrier_drops=%d+", names.rules2)
    assert.matches(
      "pickups=%d+ %(star=%d+ grenade=%d+ helmet=%d+ clock=%d+ shovel=%d+ tank=%d+%)",
      names.rules2
    )
    assert.matches("shield_player_ticks=%d+", names.rules2)
    for _, p in ipairs(rep.problems) do
      assert.is_nil(p:find("invalid workload", 1, true), p)
    end
  end)

  it("rejects a rules-2 run that never drops, collects or shields", function()
    local cov = perf.coverage_new("stage02-2p-r2", 2)
    cov.ticks, cov.active_ticks, cov.cap, cov.occupancy_max = 100, 100, 6, 6
    cov.kills, cov.armor_hits, cov.cells, cov.spawns = 1, 1, 1, 1
    local problems = table.concat(perf.coverage_problems(cov), "; ")
    assert.matches("no carrier dropped a power%-up", problems)
    assert.matches("no power%-up collected", problems)
    assert.matches("no shielded player tick", problems)
    -- the rules-1 record needs none of them
    local cov1 = perf.coverage_new("stage02-2p")
    cov1.ticks, cov1.active_ticks, cov1.cap, cov1.occupancy_max = 100, 100, 6, 6
    cov1.kills, cov1.armor_hits, cov1.cells, cov1.spawns = 1, 1, 1, 1
    assert.are.same({}, perf.coverage_problems(cov1))
  end)
end)

describe("the stage bot's power-up collection (rules 2 workload)", function()
  -- stage 01, 1P, rules 2: the player at its spawn, no enemy yet
  local function world()
    local session = C.session({ players = 1 })
    local _, w = C.begin(session)
    return w
  end

  local function player_of(w)
    for _, t in ipairs(w.tanks) do
      if t.kind == "player" then
        return t
      end
    end
  end

  -- Stage 01's player spawns at (1024, 3072) facing up; the lane to its left
  -- is clear ground (the plain bot goes up, toward its guard post).
  it("drives straight at a power-up in line of sight, only with collect", function()
    local w = world()
    local me = player_of(w)
    powerups.place(w, "helmet", me.x - 3 * 256, me.y)
    local frame = stage_bot.frame(stage_bot.new({ collect = true }), w)
    assert.are.equal("left", frame[1].dir)
    -- the default bot (every G4 benchmark and golden input) ignores it
    local plain = stage_bot.frame(stage_bot.new(), w)
    assert.are.equal("up", plain[1].dir)
    assert.are.same(stage_bot.frame(stage_bot.new(), world()), plain)
  end)

  it("collects it in the simulation: the helmet is taken and the shield refilled", function()
    local w = world()
    local me = player_of(w)
    powerups.place(w, "helmet", me.x - 3 * 256, me.y)
    local state = stage_bot.new({ collect = true })
    local taken
    for _ = 1, 240 do
      sim.step(w, stage_bot.frame(state, w))
      for _, e in ipairs(w.events:drain()) do
        taken = taken or (e.type == "powerup_taken" and e.kind)
      end
      if taken then
        break
      end
    end
    assert.are.equal("helmet", taken)
    -- (the tick's own timer step has run)
    assert.are.equal(w.tuning.helmet_ticks - 1, player_of(w).shield)
  end)

  it("fires only along a clear line of sight; otherwise it just lines up", function()
    local w = world()
    local me = player_of(w)
    me.facing = "left" -- already facing the lane: step 0 would press fire
    local function collect_frame()
      return stage_bot.frame(stage_bot.new({ collect = true }), w)[1]
    end
    powerups.place(w, "helmet", me.x - 3 * 256, me.y)
    assert.are.same({ dir = "left", fire = true, fire_pressed = true }, collect_frame())
    -- off every axis (both offsets at least ALIGN): no straight drive, no shot;
    -- the player moves toward it like toward a target enemy
    powerups.place(w, "helmet", me.x - 3 * 256, me.y - 3 * 256)
    local f = collect_frame()
    assert.is_false(f.fire)
    assert.is_truthy(f.dir == "left" or f.dir == "up")
    -- a steel wall in the corridor breaks the line of sight: no shot at it
    local terrain = require("src.sim.terrain")
    local col = math.floor((me.x - 2 * 256) / 64)
    for row = math.floor(me.y / 64), math.floor((me.y + 255) / 64) do
      w.cells[row * 52 + col + 1] = terrain.CODE.steel
    end
    powerups.place(w, "helmet", me.x - 3 * 256, me.y)
    local walled = collect_frame()
    assert.is_false(walled.fire)
    assert.are.equal("left", walled.dir) -- lining up, not the step-0 drive
    -- and the default bot never looks at power-ups at all
    local plain = stage_bot.frame(stage_bot.new(), w)
    assert.are.equal("up", plain[1].dir)
  end)
end)
