-- G7 development selectors and environment metadata (G7_PLAN §2.6): the
-- chapter jump (Shift+F6), environment overrides and production campaign flow.

local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local args = require("src.app.args")
local sim = require("src.sim.sim")
local campaign = require("src.sim.campaign")
local config = require("config.campaign")
local arena_state = require("src.app.states.arena")
local bot = require("src.app.stage_bot")
local S = require("tests.sim.stage_helpers")

local function idle()
  return {
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  }
end

local function new_state(extra)
  local ctx = {
    stage = 1,
    players = 1,
    rules = 3,
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
  }
  for k, v in pairs(extra or {}) do
    ctx[k] = v
  end
  if extra and extra.arena then
    ctx.stage = nil
  end
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

-- Runs `body` with the campaign order 1..n.
local function with_order(n, body)
  local saved, order = config.stages, {}
  for i = 1, n do
    order[i] = i
  end
  config.stages = order
  local ok, err = pcall(body)
  config.stages = saved
  assert(ok, err)
end

-- Ends the live stage in a victory through the outcome phase itself (the
-- victory deadline), without playing it: these specs test the flow between
-- stages, not combat.
local function force_victory(st)
  st.world.clear_at = st.world.tick + 1
  for _ = 1, 5 do
    if st.phase ~= "play" then
      return
    end
    st:tick(idle())
  end
  error("no victory")
end

local function continue_to(st, stage)
  for _ = 1, arena_state.TALLY_MIN_TICKS do
    st:tick(idle())
  end
  st:keypressed("return")
  for _ = 1, 600 do
    if st.stage == stage and st.phase == "play" then
      return
    end
    st:tick(idle())
  end
  error("stage " .. stage .. " not reached")
end

describe("the production campaign", function()
  it("opens all 50 stages directly with their production identities and environments", function()
    local candidate = assert(loadfile("tests/fixtures/campaign_v1.candidate.lua"))()
    for players = 1, 2 do
      for stage = 1, 50 do
        local st = new_state({ stage = stage, players = players })
        local expected = candidate.stages[stage]
        assert.equal(stage, st.world.stage)
        assert.equal(players, st.world.players)
        assert.equal(expected.name, st:view_model().stage_name)
        assert.equal(expected.env, st:view_model().env)
        assert.equal(expected[("stage_id_%dp"):format(players)], st.recording.header.stage_id)
      end
    end
  end)

  for players = 1, 2 do
    for _, last in ipairs({ 10, 20, 30, 40 }) do
      it(
        ("carries the exact %dP state across %02d -> %02d"):format(players, last, last + 1),
        function()
          local carry = { S.carry(5, 19800, 2, { 9, 8, 7, 6 }, 4) }
          if players == 2 then
            local lives, level = 2, 3
            if last == 40 then
              lives, level = 0, 0
            end
            carry[2] = S.carry(lives, 29000, level, { 4, 3, 2, 1 }, 2)
          end
          local st = new_state({
            stage = last,
            players = players,
            entry = { carry = carry, seed = campaign.stage_seed(11, last) },
          })
          local _, from = campaign.chapter_of(last)
          assert.equal(from, st:view_model().env)
          force_victory(st)
          assert.equal("tally", st.phase)
          assert.same(carry, st.result.carry_out)
          continue_to(st, last + 1)
          local _, to = campaign.chapter_of(last + 1)
          assert.equal(to, st:view_model().env)
          assert.equal(0, st.world.tick)
          assert.same(carry, st.session.carry)
          assert.same(carry, st.recording.header.carry)
          for slot, expected in ipairs(carry) do
            local actual = st.world.prog.players[slot]
            assert.equal(expected.lives, actual.lives)
            assert.equal(expected.score, actual.score)
            assert.equal(slot * 20000, actual.next_extra)
            assert.same(expected.kills, actual.kills)
            assert.equal(expected.pickups, actual.pickups)
            assert.equal(expected.lives == 0, actual.out)
            local tank = S.player(st.world, slot)
            if actual.out then
              assert.is_nil(tank)
            else
              assert.equal(expected.level, tank.level)
            end
          end
        end
      )
    end

    it(("completes at stage 50 in %dP and wraps to stage 01 with F6"):format(players), function()
      local st = new_state({ stage = 50, players = players })
      assert.equal("Eagle's Keep", st:view_model().stage_name)
      force_victory(st)
      assert.equal("complete", st.phase)
      assert.equal("campaign_complete", st.overlay.kind)
      assert.equal(50, st.world.stage)
      st:keypressed("f6")
      assert.equal(1, st.world.stage)
      assert.equal("classic", st:view_model().env)
      assert.equal("play", st.phase)
    end)
  end

  it("visits stages 01 through 50 in order with F6 and returns to stage 01", function()
    local st = new_state()
    for stage = 2, 50 do
      st:keypressed("f6")
      assert.equal(stage, st.world.stage)
      assert.equal(0, st.world.tick)
    end
    st:keypressed("f6")
    assert.equal(1, st.world.stage)
  end)
end)

describe("Shift+F6 (the chapter jump)", function()
  it("goes to the first stage of the next chapter and wraps to the first", function()
    local st = new_state({ stage = 7, lives = 6 })
    local seen = {}
    for _ = 1, 6 do
      st:keypressed("shift_f6")
      seen[#seen + 1] = st.world.stage
      assert.equal(0, st.world.tick)
      assert.equal(6, st.recording.header.carry[1].lives)
    end
    assert.same({ 11, 21, 31, 41, 1, 11 }, seen)
  end)

  it("goes to the first listed stage of a partial order", function()
    with_order(2, function()
      local st = new_state({ stage = 2 })
      st:keypressed("shift_f6")
      assert.are.equal(1, st.world.stage)
      st:keypressed("shift_f6")
      assert.are.equal(1, st.world.stage)
    end)
  end)

  it("works for rules 1 stages, and switches the arena like F6 in an arena", function()
    local st = new_state({ stage = 35, rules = 1 })
    st:keypressed("shift_f6")
    assert.are.equal(41, st.world.stage)
    st:keypressed("shift_f6")
    assert.are.equal(1, st.world.stage)
    st = new_state({ arena = "g2_terrain" })
    st:keypressed("shift_f6")
    assert.are.equal("g1_arena", st.arena_name)
  end)

  it("is what the app sends for F6 with Shift held", function()
    local App = require("src.app.app")
    local saved = {}
    for _, k in ipairs({ "automated", "devices", "machine", "overlay_on" }) do
      saved[k] = App[k]
    end
    local previous, held, sent = rawget(_G, "love"), {}, {}
    rawset(_G, "love", {
      keyboard = {
        isDown = function(k)
          return held[k] == true
        end,
      },
    })
    App.automated = nil
    App.devices = { focused = true, keypressed = function() end }
    App.machine = {
      dispatch = function(_, event, key)
        sent[#sent + 1] = event .. ":" .. key
      end,
    }
    local ok, err = pcall(function()
      App.keypressed("f6", "f6", false)
      held.lshift = true
      App.keypressed("f6", "f6", false)
      held.lshift, held.rshift = nil, true
      App.keypressed("f6", "f6", false)
      App.keypressed("f2", "f2", false)
    end)
    rawset(_G, "love", previous)
    for k, v in pairs(saved) do
      App[k] = v
    end
    assert(ok, err)
    assert.are.same(
      { "keypressed:f6", "keypressed:shift_f6", "keypressed:shift_f6", "keypressed:f2" },
      sent
    )
  end)
end)

describe("environment metadata (--env)", function()
  local function play(st, ticks)
    local b = bot.new()
    for _ = 1, ticks do
      st:tick(bot.frame(b, st.world))
    end
  end

  it("shows the stage's own environment", function()
    local st = new_state({ read_stage = levels.read_stage })
    assert.are.equal("classic", st:view_model().env)
    assert.is_nil(st:view_model().env_override)
  end)

  it("overrides the presentation only: the simulation and the recording are identical", function()
    local plain = new_state({ read_stage = levels.read_stage })
    play(plain, 600)
    for _, env in ipairs(campaign.CHAPTER_ENVS) do
      local themed = new_state({ read_stage = levels.read_stage, env = env })
      assert.are.equal(env, themed:view_model().env)
      assert.are.equal(env, themed:view_model().env_override)
      play(themed, 600)
      assert.are.equal(sim.hash(plain.world), sim.hash(themed.world), env)
      assert.are.equal(
        serialize.encode(plain.recording.header),
        serialize.encode(themed.recording.header),
        env
      )
      themed:keypressed("f2")
      assert.are.equal(env, themed:view_model().env)
    end
  end)

  it("has no environment in an arena", function()
    local st = new_state({ arena = "g2_terrain", env = "winter" })
    assert.is_nil(st:view_model().env)
    assert.is_nil(st:view_model().env_override)
  end)
end)

describe("app.args --env", function()
  it("accepts the five environments for a stage", function()
    for _, env in ipairs(campaign.CHAPTER_ENVS) do
      assert.are.equal(env, args.parse({ "--stage=1", "--env=" .. env }).env)
    end
    assert.are.equal("winter", args.parse({ "--rules=3", "--env=winter" }).env)
    assert.is_nil(args.parse({ "--stage=1" }).env)
  end)

  it("needs a stage and an interactive run", function()
    local function fails(argv, what)
      local ok, err = pcall(args.parse, argv)
      assert.is_false(ok, table.concat(argv, " "))
      assert.is_truthy(err:find(what, 1, true), err)
    end
    fails({ "--stage=1", "--env=desert" }, "--env expects one of classic, countryside")
    fails({ "--env=winter" }, "--env applies to --stage only")
    fails({ "--arena=g1_arena", "--env=winter" }, "--env applies to --stage only")
    for _, mode in ipairs({ "--smoke=10", "--perf=10", "--soak=5" }) do
      fails({ "--stage=1", "--env=winter", mode }, "--env is a development option")
    end
    fails({ "--env=winter", "--shader-check=all" }, "--env applies to --stage only")
    fails({ "--env=winter", "--render-check=x.lua" }, "--env applies to --stage only")
  end)
end)
