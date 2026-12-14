-- F5 restart instrumentation (G5_PLAN §9, F5): `--restart-profile` is opt-in,
-- app and presentation only, splits a stage start into named phases and logs
-- their durations, and changes no simulation state. The bounded preparation
-- of the successor behind the tally is deterministic and never touches sim
-- timing. Sandbox constructor timings are not evidence of the native cause
-- of a stall (F5); these tests prove the instrument, not a number.

local levels = require("tools.lib.levels")
local sim = require("src.sim.sim")
local arena_state = require("src.app.states.arena")
local bot = require("src.app.stage_bot")
local C = require("tests.sim.campaign_helpers")

local function idle()
  return {
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  }
end

-- A state with a fake clock that advances 2 ms per reading and a log sink.
local function new_state(stage, players, extra)
  local log, t = {}, 0
  local ctx = {
    stage = stage,
    players = players,
    rules = 2, -- the G5 restart profile (rules 2); rules 3 shares the code path
    arena = not stage and "g2_terrain" or nil,
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
    log = function(line)
      log[#log + 1] = line
    end,
    clock = function()
      t = t + 0.002
      return t
    end,
  }
  for k, v in pairs(extra or {}) do
    ctx[k] = v
  end
  local st = arena_state.new(ctx)
  st:enter()
  return st, ctx, log
end

local function spy_hooks(calls)
  local hooks = {}
  for _, name in ipairs(arena_state.WARM_STEPS) do
    hooks[name] = function(pres, world)
      calls[#calls + 1] = { name = name, pres = pres, world = world }
    end
  end
  return hooks
end

local function until_tally(st)
  local state = bot.new()
  for _ = 1, 30000 do
    if st.phase == "tally" then
      return
    end
    st:tick(bot.frame(state, st.world))
  end
  error("no tally")
end

describe("--restart-profile", function()
  local seed0
  before_each(function()
    seed0 = arena_state.SEED
    arena_state.SEED = C.CHAIN_SEED
  end)
  after_each(function()
    arena_state.SEED = seed0
  end)

  it("is off by default: no log line, no hook call, nothing timed", function()
    local calls = {}
    local st, _, log = new_state(1, 2, { restart_profile = nil, warm = spy_hooks(calls) })
    st:keypressed("f2")
    st:keypressed("f7")
    st:warm_frame()
    assert.are.same({}, log)
    assert.are.same({}, calls) -- (the warm hooks serve a prepared successor only)
  end)

  it("logs the named phases of every stage start", function()
    local st, _, log = new_state(1, 2, { restart_profile = true })
    assert.are.equal(1, #log)
    assert.matches("^restart%-profile: stage 01 enter read_parse=2%.00ms world=2%.00ms", log[1])
    assert.matches("presentation=2%.00ms environment=2%.00ms total=8%.00ms$", log[1])
    st:keypressed("f2")
    st:keypressed("f6")
    st:keypressed("f7")
    assert.are.equal(4, #log)
    assert.matches("stage 01 F2 retry ", log[2])
    assert.matches("stage 02 F6 stage ", log[3])
    assert.matches("stage 02 F7 level ", log[4])
  end)

  it(
    "adds the GL warm-up phases (derived flash images, terrain canvas) at the first draw",
    function()
      local calls = {}
      local st, _, log = new_state(1, 2, { restart_profile = true, warm = spy_hooks(calls) })
      assert.are.same({}, log) -- not complete before the draw-side phases ran
      st:warm_frame()
      assert.are.equal(1, #log)
      assert.matches(
        "read_parse=.-world=.-presentation=.-environment=.-derived=2%.00ms"
          .. " terrain=2%.00ms total=12%.00ms$",
        log[1]
      )
      assert.are.same({ "derived", "terrain" }, { calls[1].name, calls[2].name })
      assert.are.equal(st.pres, calls[1].pres)
      assert.are.equal(st.world, calls[2].world)
      st:warm_frame() -- only once per start
      assert.are.equal(1, #log)
      assert.are.equal(2, #calls)
    end
  )

  it("profiles arenas too", function()
    local _, _, log = new_state(nil, nil, { restart_profile = true })
    assert.are.equal(1, #log)
    assert.matches("^restart%-profile: arena g2_terrain enter read_parse=", log[1])
  end)

  it("changes no simulation state: a profiled and a plain run are identical", function()
    local a = new_state(1, 2, { restart_profile = true, warm = spy_hooks({}) })
    local b = new_state(1, 2, {})
    local sa, sb = bot.new(), bot.new()
    for tick = 1, 1500 do
      a:tick(bot.frame(sa, a.world))
      b:tick(bot.frame(sb, b.world))
      a:warm_frame()
      if tick % 100 == 0 then
        assert.are.equal(sim.hash(b.world), sim.hash(a.world))
      end
    end
    assert.are.equal(sim.hash(b.world), sim.hash(a.world))
    assert.are.same(b.recording.header, a.recording.header)
    local ra, rb =
      require("src.app.session_recorder").full(a.recording),
      require("src.app.session_recorder").full(b.recording)
    assert.are.same(rb.frames, ra.frames)
    assert.are.same(rb.checkpoints, ra.checkpoints)
  end)
end)

describe("the prepared successor behind the tally", function()
  local seed0
  before_each(function()
    seed0 = arena_state.SEED
    arena_state.SEED = C.CHAIN_SEED
  end)
  after_each(function()
    arena_state.SEED = seed0
  end)

  it("builds in slices (one per tick), then warms one GL step per drawn frame", function()
    local calls = {}
    local st = new_state(1, 2, { warm = spy_hooks(calls) })
    until_tally(st)
    st:warm_frame() -- the slices are not done: no warm-up of the successor yet
    assert.are.same({}, calls)
    st:tick(idle())
    st:tick(idle())
    local parts = st.prep.parts
    st:warm_frame() -- environment preparation precedes shared assets and terrain
    assert.are.same({}, calls)
    st:warm_frame()
    assert.are.equal(1, #calls)
    assert.are.equal("derived", calls[1].name)
    assert.are.equal(parts.pres, calls[1].pres) -- the successor's, never the live stage's
    assert.are.equal(parts.world, calls[1].world)
    st:warm_frame()
    assert.are.equal("terrain", calls[2].name)
    st:warm_frame()
    assert.are.equal(2, #calls) -- nothing left to warm
  end)

  it("logs the prepared stage with its slices, the warm-up and the swap", function()
    local calls = {}
    local st, _, log = new_state(1, 2, { restart_profile = true, warm = spy_hooks(calls) })
    st:warm_frame()
    assert.are.equal(1, #log) -- the first stage's start
    until_tally(st)
    st:tick(idle())
    st:tick(idle())
    for _ = 1, #arena_state.WARM_STEPS do
      st:warm_frame()
    end
    assert.are.equal(1, #log) -- logged when it swaps
    for _ = 1, arena_state.TALLY_MIN_TICKS do
      st:tick(idle())
    end
    st:tick({ { fire_pressed = true }, {} })
    assert.are.equal(2, #log)
    assert.matches(
      "^restart%-profile: stage 02 prepared read_parse=.-world=.-presentation=.-"
        .. "environment=.-derived=.-terrain=.-swap=",
      log[2]
    )
  end)

  it("never changes the finished stage's simulation or the new stage's timing", function()
    local st = new_state(1, 2, { warm = spy_hooks({}) })
    until_tally(st)
    local old = st.world
    local before = sim.hash(old)
    local tick = old.tick
    st:tick(idle())
    -- G5 review P2-3: the finished stage is frozen at its outcome: not even
    -- its tick advances while the successor is built
    assert.are.equal(tick, st.world.tick)
    for _ = 1, 20 do
      st:tick(idle())
      st:warm_frame()
    end
    assert.are.equal("victory", old.outcome)
    assert.are.equal(tick, old.tick)
    assert.are.equal(before, sim.hash(old)) -- the same simulation hash as at the outcome
    assert.are.equal(0, st.prep.parts.world.tick) -- the successor does not tick in the overlay
    for _ = 1, arena_state.TALLY_MIN_TICKS do
      st:tick(idle())
    end
    st:tick({ { fire_pressed = true }, {} })
    assert.are.equal(0, st.world.tick)
  end)
end)
