local P = require("tests.app.product_helpers")
local arena = require("src.app.states.arena")
local campaign = require("src.sim.campaign")
local mapper = require("src.input.mapper")
local storage = require("src.app.profile_store")
local sim = require("src.sim.sim")
local args = require("src.app.args")

local function tap_next(x, player)
  local frame = mapper.empty_frame()
  frame[player].fire_pressed = true
  x:tick(frame)
end

local function clear_stage(x, scoring_player)
  P.last_enemy(x.arena.world, scoring_player or 1)
  for _ = 1, P.tuning.stage_clear_delay + 2 do
    x:tick()
    if x.arena.world.outcome then
      break
    end
  end
  assert.are.equal("victory", x.arena.world.outcome)
end

local function enter_tally(x, scoring_player)
  clear_stage(x, scoring_player)
  assert.are.equal("tally", x.arena.phase)
end

local function finish_tally(x)
  for _ = 1, arena.TALLY_MIN_TICKS do
    x:tick()
  end
  tap_next(x, 1)
end

describe("G8 product campaign flow", function()
  local original
  before_each(function()
    original = _G.love
  end)
  after_each(function()
    _G.love = original
  end)

  it("selects the product only for launches without a direct or diagnostic workload", function()
    assert.is_true(args.product(args.parse({})))
    assert.is_true(
      args.product(args.parse({ "--vsync=off", "--fps-limit=off", "--flash=reduced" }))
    )
    for _, flags in ipairs({
      { "--stage=1" },
      { "--arena=g2_terrain" },
      { "--smoke=120" },
      { "--rules=3" },
      { "--script=explosion" },
      { "--perf=10" },
      { "--restart-profile" },
      { "--shader-check=quick" },
      { "--render-check=fixture.lua" },
      { "--capture=1-2" },
    }) do
      assert.is_false(args.product(args.parse(flags)))
    end
  end)

  it("drives title, scores, setup, settings and cancel via keyboard and a supported pad", function()
    local pad = P.pad()
    local x = P.new(nil, { pad })
    x:tick()
    assert.are.equal("title", x.menu:model().id)
    x:button("High Scores", pad)
    assert.are.equal("scores", x.menu:model().id)
    x:pad_tap(pad, "dpright")
    assert.are.equal("Local Co-op", x.menu:model().rows[1].value)
    x:pad_tap(pad, "b")
    x:button("Settings", pad)
    x:button("Display", pad)
    x:pad_tap(pad, "b")
    x:pad_tap(pad, "b")
    x:button("Quit", pad)
    assert.are.equal("Cancel", x.menu:model().rows[x.menu:model().focus].label)
    x:pad_tap(pad, "a")
    assert.is_nil(x.quit)
    x:button("Play", pad)
    x:button("Local Co-op", pad)
    x:button("P2 device", pad)
    assert.are.equal("Keyboard", x.menu:model().rows[1].value)
    x:button("New Game", pad)
    x:settle()
    assert.are.equal(2, x.arena.world.players)
    assert.are.equal(pad, x.devices.slots.owner[2])
    assert.is_nil(x.devices.slots.owner[1])
    assert.is_true(x.arena.ranked)
  end)

  for _, stage in ipairs({ 10, 20, 30, 40 }) do
    it(
      ("installs Stage %02d with exact carry and opens only that mode's unlock"):format(stage + 1),
      function()
        local x = P.new()
        x.store:mutate(function(v)
          return P.model.install(v, 1, stage)
        end)
        x.store:flush()
        x:start(1, true)
        assert.is_false(x.arena.ranked)
        enter_tally(x)
        local old = x.arena.world
        local carry = x.arena.result.carry_out
        assert.is_true(carry[1].score > 0)
        tap_next(x, 1)
        assert.is_nil(x.arena.transition)
        finish_tally(x)
        assert.are.equal(stage + 1, x.arena.transition.stage)
        assert.are.equal(stage, x.store.value.progress[1].highest_stage)
        assert.are.equal(old, x.arena.world)
        x:settle()
        assert.are.equal(stage + 1, x.arena.world.stage)
        assert.are.equal(stage + 1, x.store.value.progress[1].highest_stage)
        assert.are.equal(1, x.store.value.progress[2].highest_stage)
        assert.are.equal(0, x.arena.world.tick)
        assert.are.same(carry, x.arena.recording.header.carry)

        local again = P.new(x.fs)
        again:start(1, true)
        local defaults = campaign.default_start(P.tuning)
        assert.are.equal(stage + 1, again.arena.stage)
        assert.are.equal(defaults.lives, again.arena.world.prog.players[1].lives)
        assert.are.equal(0, again.arena.world.prog.players[1].score)
        assert.are.equal(0, again.arena.world.tanks[1].level)
        assert.is_false(again.arena.ranked)
      end
    )
  end

  it("ranks a normal co-op result using the authoritative sum and commits it once", function()
    local x = P.new()
    x:start(2)
    enter_tally(x, 2)
    finish_tally(x)
    x:settle()
    P.defeat(x)
    local result = x.menu:model().result
    assert.are.equal(1, result.rank)
    assert.are.equal(0, result.scores[1])
    assert.is_true(result.scores[2] > 0)
    assert.are.equal(result.scores[2], x.store.value.scores[2][1].score)
    assert.are.same({}, x.store.value.scores[1])
    x.menu:terminal_result(x.arena)
    assert.are.equal(1, #storage.open(x.fs, P.model).value.scores[2])
  end)

  it("completes Stage 50 exactly once on a continued run and offers a fresh Continue", function()
    local x = P.new()
    x.store:mutate(function(v)
      return P.model.install(v, 1, 50)
    end)
    x.store:flush()
    x:start(1, true)
    clear_stage(x, 1)
    assert.are.equal("complete", x.arena.phase)
    assert.is_true(x.menu:model().result.completed)
    assert.is_nil(x.arena.transition)
    assert.is_true(x.store.value.progress[1].completed)
    assert.are.same({}, x.store.value.scores[1])
    local sequence = x.store.sequence
    x.menu:terminal_result(x.arena)
    assert.are.equal(sequence, x.store.sequence)
    x:button("Continue")
    x:settle()
    assert.are.equal(50, x.arena.stage)
    assert.are.equal(0, x.arena.world.prog.players[1].score)
  end)

  it(
    "records one ranked completion when a Stage 01 run reaches its Stage 50 terminal boundary",
    function()
      local x = P.new()
      x:start(1)
      -- Fast-forward the campaign app fixture to the final entry while
      -- keeping the original New Game's run and eligibility.
      x.arena.session.stage = 50
      x.arena:begin_transition("entry", x.arena.session)
      x:settle()
      clear_stage(x, 1)
      local sequence = x.store.sequence
      x.menu:terminal_result(x.arena)
      local value = storage.open(x.fs, P.model).value
      assert.are.equal(sequence, x.store.sequence)
      assert.are.equal(50, value.scores[1][1].stage)
      assert.is_true(value.scores[1][1].completed)
      assert.is_true(value.progress[1].completed)
      assert.is_nil(value.scores[1][2])
    end
  )

  it(
    "recovers a canceled and a failed successor without advancing the old world or unlock",
    function()
      local read = require("tools.lib.levels").read_stage
      local broken = true
      local x = P.new(nil, nil, function(stage)
        return stage == 2 and broken and "return invalid" or read(stage)
      end)
      x:start(1)
      enter_tally(x)
      finish_tally(x)
      local before = sim.hash(x.arena.world)
      x:tap("escape")
      assert.is_nil(x.arena.transition)
      assert.are.equal("tally", x.arena.phase)
      assert.are.equal(before, sim.hash(x.arena.world))
      tap_next(x, 1)
      x:settle()
      assert.matches("Stage could not load", x.menu.error)
      assert.are.equal(1, x.store.value.progress[1].highest_stage)
      assert.are.equal(before, sim.hash(x.arena.world))
      broken = false
      tap_next(x, 1)
      x:settle()
      assert.are.equal(2, x.arena.stage)
    end
  )

  it(
    "allows unrestricted Retry with exact entry seed and carry, then continues progress unranked",
    function()
      local x = P.new()
      x:start(1)
      local header = x.arena.recording.header
      x:tap("p")
      x:button("Retry Stage")
      x:button("Confirm")
      x:settle()
      assert.is_false(x.arena.ranked)
      assert.are.same(header.carry, x.arena.recording.header.carry)
      assert.are.equal(header.seed, x.arena.recording.header.seed)
      enter_tally(x)
      finish_tally(x)
      x:settle()
      P.defeat(x)
      assert.are.equal(2, x.store.value.progress[1].highest_stage)
      assert.are.same({}, x.store.value.scores[1])
      assert.is_false(x.menu:model().result.ranked)
    end
  )

  it("blocks developer stage and tuning manipulation on the product route", function()
    local x = P.new()
    x:start(1)
    local world = x.arena.world
    for _, key in ipairs({ "f2", "f5", "f6", "shift_f6", "f7", "r", "=" }) do
      x.arena:keypressed(key)
      assert.are.equal(world, x.arena.world)
    end
    assert.are.equal(1, x.store.value.progress[1].highest_stage)
    assert.are.same({}, x.store.value.scores[1])
  end)
end)
