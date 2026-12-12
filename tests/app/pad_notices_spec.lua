-- Controller notices and the participating player count in the arena state
-- (G6_PLAN §7.5, §17.2): the state asks the app for notices once per tick and
-- shows the newest in the status strip for PAD_STATUS_TTL ticks; it tells the
-- input layer how many players take part. Sandbox evidence (mocked input).

local levels = require("tools.lib.levels")
local arena_state = require("src.app.states.arena")

local function idle()
  local f = {}
  for p = 1, 2 do
    f[p] = { dir = nil, fire = false, fire_pressed = false, pause_pressed = false }
  end
  return f
end

local function new_state(extra)
  local ctx = {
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
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

describe("arena state: controller notices and participants", function()
  it("reports 1 participant in a 1P stage, 2 in a 2P stage and in an arena", function()
    local seen = {}
    local function hook(n)
      seen[#seen + 1] = n
    end
    new_state({ stage = 1, players = 1, set_participants = hook })
    new_state({ stage = 1, players = 2, set_participants = hook })
    new_state({ arena = "g1_arena", set_participants = hook })
    assert.are.same({ 1, 2, 2 }, seen)
  end)

  it("shows a notice in the view model for exactly PAD_STATUS_TTL ticks", function()
    local queue = { { "P1 PAD LOST" } }
    local st = new_state({
      stage = 1,
      players = 1,
      take_notices = function()
        return table.remove(queue, 1) or {}
      end,
    })
    st:tick(idle())
    local vm = st:view_model()
    assert.are.equal("P1 PAD LOST", vm.pad_status.text)
    for _ = 1, arena_state.PAD_STATUS_TTL do
      st:tick(idle())
    end
    assert.is_nil(st:view_model().pad_status)
  end)

  it("joins several notices of one tick and a newer one replaces the older", function()
    local queue = { { "P1 PAD LOST", "PAD 1 SPARE: PRESS FIRE TO JOIN" }, {}, { "P1 PAD JOINED" } }
    local st = new_state({
      stage = 1,
      players = 1,
      take_notices = function()
        return table.remove(queue, 1) or {}
      end,
    })
    st:tick(idle())
    assert.are.equal(
      "P1 PAD LOST  PAD 1 SPARE: PRESS FIRE TO JOIN",
      st:view_model().pad_status.text
    )
    st:tick(idle())
    st:tick(idle())
    assert.are.equal("P1 PAD JOINED", st:view_model().pad_status.text)
  end)

  it("runs without any input hooks (smoke, render-check, tests)", function()
    local st = new_state({ stage = 1, players = 1 })
    st:tick(idle())
    assert.is_nil(st:view_model().pad_status)
  end)
end)
