-- Rules-2 compatibility proof (G6_PLAN §6.4, owner clarification C4).
--
-- G6 adds rules 3 on top of the shared engine; the three rules-2 goldens of
-- G5 must behave exactly as they did. tests/fixtures/rules2_frozen.lua holds
-- everything observable about them, taken from the UNMODIFIED G5 baseline
-- (main 6bfb3d8) by tools/freeze_g6_baseline.lua: the checkpoints, the world
-- RNG state and the item-stream RNG state at every checkpoint tick, the RNG
-- draw count, the final hash and a digest of the complete event stream. This
-- spec recomputes all of it on every run. It also proves that rules 3 is
-- rules 2 plus the stun and nothing else (a differential run) and that
-- `stun_ticks` is never read by rules 1 or 2.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local freeze = require("tools.lib.legacy_freeze")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")

local DIR = "tests/fixtures/replays/"
local FROZEN = require("tests.fixtures.rules2_frozen")
local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
local RULES2_ID = "15bc6fa1"
local NAMES = { "stage01_g5_clear", "stage02_g5_carry", "stage02_g5_defeat" }

local function load(name)
  return assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
end

local function probe(name, active)
  return assert(freeze.probe(load(name), active or ACTIVE, OPTS))
end

-- The item-stream RNG state at every checkpoint tick.
local function item_rng(name, active)
  local r = load(name)
  local states, last = {}, 0
  for _, run in ipairs(r.frames) do
    last = last + run[2]
  end
  assert(replay.run(r, active or ACTIVE, {
    resolve_arena = levels.read_arena,
    resolve_stage = levels.read_stage,
    on_tick = function(w, tick)
      if tick % r.checkpoint_every == 0 or tick == last then
        states[#states + 1] = ("%d:%d"):format(tick, w.prog.rng:get_state())
      end
    end,
  }))
  return states
end

-- One tick of "what the world is, without the profile": the tanks, bullets,
-- power-up, progression, RNG streams and the terrain, in canonical form.
local function state_digest(w)
  local cells = {}
  for i = 1, #w.cells do
    cells[i] = w.cells[i]
  end
  return freeze.canonical({
    tick = w.tick,
    tanks = w.tanks,
    bullets = w.bullets,
    prog = {
      players = w.prog.players,
      powerup = w.prog.powerup or false,
      clock = w.prog.clock,
      shovel = w.prog.shovel,
      grenaded = w.prog.grenaded,
      drops = w.prog.drops,
      carriers = w.prog.carriers_spawned,
      item_rng = w.prog.rng:get_state(),
    },
    rng = w.rng:get_state(),
    cells = cells,
    outcome = w.outcome or false,
  })
end

-- Per tick: the state digest and the canonical events, of a replay run.
local function trace(r, active)
  local out = {}
  assert(replay.run(r, active, {
    resolve_arena = levels.read_arena,
    resolve_stage = levels.read_stage,
    on_tick = function(w, tick, events)
      local evs = {}
      for i, e in ipairs(events) do
        evs[i] = freeze.canonical(e)
      end
      out[tick] = { state_digest(w), table.concat(evs, "|") }
    end,
  }))
  return out
end

-- The number of friendly bullet hits on a player (player ids are their slots).
local function friendly_player_hits(name)
  local n = 0
  assert(replay.run(load(name), ACTIVE, {
    resolve_arena = levels.read_arena,
    resolve_stage = levels.read_stage,
    on_tick = function(_, _, events)
      for _, e in ipairs(events) do
        if e.type == "tank_hit" and e.friendly and e.tank <= 2 then
          n = n + 1
        end
      end
    end,
  }))
  return n
end

describe("rules-2 compatibility (the G5 goldens, frozen from main 6bfb3d8)", function()
  it("covers exactly the three G5 goldens and keeps tuning id 15bc6fa1", function()
    local frozen = {}
    for name in pairs(FROZEN) do
      frozen[#frozen + 1] = name
    end
    table.sort(frozen)
    assert.are.same(NAMES, { "stage01_g5_clear", "stage02_g5_carry", "stage02_g5_defeat" })
    assert.are.same({ "stage01_g5_clear", "stage02_g5_carry", "stage02_g5_defeat" }, frozen)
    assert.are.equal(RULES2_ID, ACTIVE.ids[2])
    assert.are.equal(RULES2_ID, tuning.id(ACTIVE.values, ACTIVE.version, 2))
    for _, name in ipairs(NAMES) do
      local r = load(name)
      assert.are.equal(2, r.rules, name)
      assert.are.equal(RULES2_ID, r.tuning_id, name)
      assert.are.equal(FROZEN[name].tuning_id, r.tuning_id, name)
    end
  end)

  for _, name in ipairs(NAMES) do
    describe(name, function()
      local rec

      setup(function()
        rec = probe(name)
      end)

      it("keeps every checkpoint hash and the final hash", function()
        local stored = {}
        for i, cp in ipairs(load(name).checkpoints) do
          stored[i] = ("%d:%s"):format(cp[1], cp[2])
        end
        assert.are.same(FROZEN[name].checkpoints, stored)
        assert.are.same(FROZEN[name].checkpoints, rec.checkpoints)
        assert.are.equal(FROZEN[name].final, rec.final)
      end)

      it("keeps the world and item-stream RNG states and the draw count", function()
        assert.are.same(FROZEN[name].rng, rec.rng)
        assert.are.same(FROZEN[name].item_rng, item_rng(name))
        assert.are.equal(FROZEN[name].rng_draws, rec.rng_draws)
      end)

      it("keeps the complete event stream (count and digest)", function()
        assert.are.equal(FROZEN[name].events, rec.events)
        assert.are.equal(FROZEN[name].events_digest, rec.events_digest)
      end)
    end)
  end

  it("never reads stun_ticks: garbage in it leaves rules 1 and rules 2 intact", function()
    local garbage = tuning.copy(ACTIVE.values)
    garbage.stun_ticks = "garbage"
    assert.is_nil(tuning.check_values(garbage)) -- really invalid
    assert.are.equal("26a231f3", tuning.id(garbage, ACTIVE.version, 1))
    assert.are.equal(RULES2_ID, tuning.id(garbage, ACTIVE.version, 2))
    local active = { values = garbage, version = ACTIVE.version }
    for _, name in ipairs(NAMES) do
      local rec = probe(name, active)
      assert.are.equal(FROZEN[name].final, rec.final, name)
      assert.are.equal(FROZEN[name].events_digest, rec.events_digest, name)
      assert.are.same(FROZEN[name].rng, rec.rng, name)
      assert.are.equal(FROZEN[name].rng_draws, rec.rng_draws, name)
    end
    -- and a legacy golden too
    local legacy = assert(freeze.probe(load("stage01_win"), active, OPTS))
    assert.are.equal(require("tests.fixtures.legacy_frozen").stage01_win.final, legacy.final)
  end)
end)

describe("rules 3 is rules 2 plus the stun and nothing else (differential)", function()
  -- Goldens that contain no friendly hit on a player: under rules 3 the same
  -- InputFrames must give the same events and the same state on every tick.
  -- stage01_g5_clear has 2P friendly fire and is excluded by the precondition.
  for _, name in ipairs({ "stage02_g5_carry", "stage02_g5_defeat" }) do
    it(name .. ": identical state and events on every tick", function()
      assert.are.equal(0, friendly_player_hits(name), "precondition: no friendly hit on a player")
      local r2 = load(name)
      local r3 = load(name)
      r3.rules, r3.tuning_id = 3, ACTIVE.ids[3]
      local a, b = trace(r2, ACTIVE), trace(r3, ACTIVE)
      local ticks = 0
      for tick, row in pairs(a) do
        assert.are.equal(row[1], b[tick][1], "state at tick " .. tick)
        assert.are.equal(row[2], b[tick][2], "events at tick " .. tick)
        ticks = ticks + 1
      end
      assert.is_true(ticks > 600)
      assert.are.equal(ticks, #b)
    end)
  end

  it("the profile still separates the hashes: same run, different checkpoints", function()
    local r3 = load("stage02_g5_defeat")
    r3.rules, r3.tuning_id = 3, ACTIVE.ids[3]
    local res3 = assert(replay.run(r3, ACTIVE, OPTS))
    local res2 = assert(replay.run(load("stage02_g5_defeat"), ACTIVE, OPTS))
    assert.are.equal(#res2.checkpoints, #res3.checkpoints)
    for i = 1, #res2.checkpoints do
      assert.are_not.equal(res2.checkpoints[i][2], res3.checkpoints[i][2], "checkpoint " .. i)
    end
  end)

  it("a friendly-fire golden does diverge: the stun is the difference", function()
    local hits = friendly_player_hits("stage01_g5_clear")
    assert.is_true(hits >= 10, "stage01_g5_clear has heavy friendly fire: " .. hits)
    local r3 = load("stage01_g5_clear")
    r3.rules, r3.tuning_id = 3, ACTIVE.ids[3]
    local stunned = 0
    assert(replay.run(r3, ACTIVE, {
      resolve_arena = levels.read_arena,
      resolve_stage = levels.read_stage,
      on_tick = function(_, _, events)
        for _, e in ipairs(events) do
          if e.type == "player_stunned" then
            stunned = stunned + 1
          end
        end
      end,
    }))
    assert.is_true(stunned >= 1)
  end)
end)
