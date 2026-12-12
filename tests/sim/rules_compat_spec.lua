-- Legacy (rules 1) compatibility proof (G5_PLAN §4.1, §7.2, §10 C1).
--
-- G5 keeps all 11 golden replays untouched. They stay valid because rules 1
-- behaves exactly as the G4 simulation did. This spec recomputes, on every
-- run and from the golden files themselves, everything observable about each
-- run and compares it with data frozen from main 00ca8a3 by
-- tools/freeze_legacy.lua: checkpoint hashes, the RNG state at every
-- checkpoint tick, the number of RNG draws, the final hash and a digest of
-- the complete event stream (every event, every field).

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local freeze = require("tools.lib.legacy_freeze")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")

local DIR = "tests/fixtures/replays/"
local FROZEN = require("tests.fixtures.legacy_frozen")
local FROZEN_CHECKPOINTS = require("tests.sim.g4_frozen_checkpoints")
local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }

-- The tuning id every legacy golden recorded (G4 baseline).
local LEGACY_ID = "26a231f3"

local NAMES = {}
-- The rules-2 G5 goldens (named *_g5_*, tests/sim/g5_golden_spec.lua) and the
-- rules-3 G6 fixtures (*_g6_*, tests/sim/g6_golden_spec.lua) are not legacy
-- fixtures; any other file in the directory must be one of the 11.
for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
  if not path:find("_g5_", 1, true) and not path:find("_g6_", 1, true) then
    NAMES[#NAMES + 1] = path:match("([^/]+)%.lua$")
  end
end
table.sort(NAMES)

local function load(name)
  return assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
end

local function probe(name, active)
  return assert(freeze.probe(load(name), active or ACTIVE, OPTS))
end

describe("legacy rules-1 compatibility", function()
  it("covers exactly the 11 golden fixtures, none of them carrying G5 header fields", function()
    assert.are.equal(11, #NAMES)
    local frozen_names = {}
    for name in pairs(FROZEN) do
      frozen_names[#frozen_names + 1] = name
    end
    table.sort(frozen_names)
    assert.are.same(NAMES, frozen_names)
    for _, name in ipairs(NAMES) do
      local r = load(name)
      assert.is_nil(r.rules, name)
      assert.is_nil(r.carry, name)
      assert.is_nil(r.item_kinds, name)
      assert.are.equal(LEGACY_ID, r.tuning_id, name)
    end
  end)

  it("keeps the legacy tuning id: 26a231f3 for the current values, rules 1", function()
    assert.are.equal(LEGACY_ID, ACTIVE.id)
    assert.are.equal(LEGACY_ID, tuning.id(ACTIVE.values, ACTIVE.version))
    assert.are.equal(LEGACY_ID, tuning.id(ACTIVE.values, ACTIVE.version, 1))
    assert.are.equal(LEGACY_ID, ACTIVE.ids[1])
    assert.are_not.equal(LEGACY_ID, ACTIVE.ids[2])
  end)

  for _, name in ipairs(NAMES) do
    describe(name, function()
      local rec

      setup(function()
        rec = probe(name)
      end)

      it("keeps every checkpoint hash (stored, recomputed and frozen)", function()
        local stored = {}
        for i, cp in ipairs(load(name).checkpoints) do
          stored[i] = ("%d:%s"):format(cp[1], cp[2])
        end
        assert.are.same(FROZEN_CHECKPOINTS[name], FROZEN[name].checkpoints)
        assert.are.same(FROZEN[name].checkpoints, stored)
        assert.are.same(FROZEN[name].checkpoints, rec.checkpoints)
        assert.are.equal(FROZEN[name].final, rec.final)
      end)

      it("keeps the RNG state at every checkpoint tick and the draw count", function()
        assert.are.same(FROZEN[name].rng, rec.rng)
        assert.are.equal(FROZEN[name].rng_draws, rec.rng_draws)
      end)

      it("keeps the complete event stream (count and digest)", function()
        assert.are.equal(FROZEN[name].events, rec.events)
        assert.are.equal(FROZEN[name].events_digest, rec.events_digest)
      end)
    end)
  end

  it("the event digest is sensitive to every field, order and tick", function()
    local a = freeze.canonical({ type = "shot", tick = 5, x = 1, y = 2 })
    assert.are.equal(a, freeze.canonical({ y = 2, x = 1, tick = 5, type = "shot" }))
    assert.are_not.equal(a, freeze.canonical({ type = "shot", tick = 5, x = 1, y = 3 }))
    assert.are_not.equal(
      a,
      freeze.canonical({ type = "shot", tick = 5, x = 1, y = 2, shielded = false })
    )
    assert.are_not.equal(
      freeze.canonical({ type = "t", cells = { 1, 2 } }),
      freeze.canonical({ type = "t", cells = { 2, 1 } })
    )
  end)

  it("never reads the G5 tuning keys: garbage in every one leaves all 11 goldens intact", function()
    local garbage = tuning.copy(ACTIVE.values)
    local junk = { -7, "x", 1e9, {}, 3.5, true }
    local n = 0
    for key in pairs(tuning.G5_KEYS) do
      n = n + 1
      garbage[key] = junk[n % #junk + 1]
    end
    assert.are.equal(11, n)
    assert.is_nil(tuning.check_values(garbage)) -- really invalid
    -- the id over the legacy key set does not move
    assert.are.equal(LEGACY_ID, tuning.id(garbage, ACTIVE.version, 1))
    for _, with_id in ipairs({ true, false }) do
      local active = { values = garbage, version = ACTIVE.version }
      if with_id then
        active.id = tuning.id(garbage, ACTIVE.version, 1)
      end
      for _, name in ipairs(NAMES) do
        local rec = probe(name, active)
        assert.are.equal(FROZEN[name].final, rec.final, name)
        assert.are.equal(FROZEN[name].events_digest, rec.events_digest, name)
        assert.are.same(FROZEN[name].rng, rec.rng, name)
        assert.are.equal(FROZEN[name].rng_draws, rec.rng_draws, name)
      end
    end
  end)

  it("changing a legacy key still changes the rules-1 id (and breaks the replay)", function()
    local changed = tuning.copy(ACTIVE.values)
    changed.enemy_speed[1] = changed.enemy_speed[1] + 1
    assert.are_not.equal(LEGACY_ID, tuning.id(changed, ACTIVE.version, 1))
    local r = load("stage01_win")
    local _, err = replay.run(r, { values = changed, version = ACTIVE.version }, OPTS)
    assert.matches("tuning_id mismatch", err)
  end)

  it(
    "a rules-1 stage world is the legacy world: no prog, no item stream, nothing appended",
    function()
      local built = level.load_stage(1, levels.read_stage)
      local function make(rules)
        return sim.new({
          arena = built,
          tuning = ACTIVE.values,
          seed = 1,
          players = 2,
          rules = rules,
        })
      end
      local implicit, explicit = make(nil), make(1)
      for _, w in ipairs({ implicit, explicit }) do
        assert.are.equal(1, w.rules)
        assert.is_nil(w.prog)
        assert.is_nil(w.item_kinds)
      end
      assert.are.equal(sim.hash(implicit), sim.hash(explicit))
      assert.are.equal(implicit.rng:get_state(), explicit.rng:get_state())
      -- step both for a while with the same inputs: identical hashes throughout
      local frame = { { dir = "up", fire = true, fire_pressed = true }, {} }
      for _ = 1, 120 do
        sim.step(implicit, frame)
        sim.step(explicit, frame)
        assert.are.equal(sim.hash(implicit), sim.hash(explicit))
        assert.are.equal(implicit.rng:get_state(), explicit.rng:get_state())
      end
      assert.are.same(implicit.events:drain(), explicit.events:drain())
    end
  )
end)
