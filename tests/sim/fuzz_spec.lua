-- The G4 fuzz gate tier (G4_PLAN §15.8, C7): both stages, 1P and 2P, two
-- seeds, 3000 ticks each, every invariant on every tick. Positive controls
-- prove the fuzz detects an injected spawner bug and an injected outcome
-- bug instead of passing vacuously.

local fuzz = require("tools.g4_fuzz")
local stage = require("src.sim.stage")

describe("G4 fuzz (C7 gate tier)", function()
  it("runs 2 stages x 1P/2P x 2 seeds x 3000 ticks with every invariant held", function()
    local s = fuzz.tier("gate")
    assert.are.equal(8, #s.cells)
    assert.are.equal(8 * 3000, s.totals.ticks)
    local seen = {}
    for _, c in ipairs(s.cells) do
      seen[("%d:%d"):format(c.stage, c.players)] = true
      assert.are.equal(3000, c.ticks)
    end
    assert.are.same({ ["1:1"] = true, ["1:2"] = true, ["2:1"] = true, ["2:2"] = true }, seen)
    -- the matrix exercises combat, not an idle field
    local n = s.totals.counts
    assert.is_true((n.tank_spawn or 0) >= 50)
    assert.is_true((n.tank_destroyed or 0) >= 10)
    assert.is_true((n.armor_hit or 0) >= 1)
    assert.is_true((n.terrain_destroyed or 0) >= 50)
    assert.is_true(s.totals.defeats >= 1)
  end)

  it("is deterministic: the same cell gives the same hashes", function()
    local a = fuzz.cell(2, 2, 1, 1500)
    local b = fuzz.cell(2, 2, 1, 1500)
    assert.are.same(a.hashes, b.hashes)
    assert.are.same(a.counts, b.counts)
  end)

  it("positive control: detects a spawner that places a marker twice", function()
    local real = stage.spawner_phase
    stage.spawner_phase = function(w, emit)
      local m = w.spawner.marker
      real(w, emit)
      if m and w.spawner.marker == nil and w.tick == 61 then
        -- the bug: the same roster entry is placed again
        w.spawner.marker = m
        m.left = 0
        real(w, emit)
      end
    end
    local ok, err = pcall(fuzz.cell, 1, 1, 1, 200)
    stage.spawner_phase = real
    assert.is_false(ok)
    assert.matches("g4_fuzz: stage 01 1P seed 1", err)
  end)

  it("positive control: detects an outcome event emitted twice", function()
    local real = stage.outcome_phase
    stage.outcome_phase = function(w, emit)
      local had = w.outcome
      real(w, emit)
      if w.outcome and not had then
        emit(
          w,
          { type = "game_over", stage = w.stage, players = w.players, reason = "hq_destroyed" }
        )
      end
    end
    local ok, err = pcall(fuzz.cell, 2, 1, 1, 3000)
    stage.outcome_phase = real
    assert.is_false(ok)
    assert.matches("emitted twice", err)
  end)
end)
