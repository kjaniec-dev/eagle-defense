-- The G4 fuzz gate tier (G4_PLAN §15.8, C7): both stages, 1P and 2P, two
-- seeds, 3000 ticks each, every invariant on every tick. Positive controls
-- prove the fuzz detects an injected spawner bug and an injected outcome
-- bug instead of passing vacuously. The G5 block below does the same for
-- `--rules=2` (WP7a): random dev carries, forced power-ups and enclosure
-- damage, every invariant (3-13, 4b, amended 9, the Shovel block table) on
-- every tick, coverage counters and a determinism pass.

local fuzz = require("tools.g4_fuzz")
local stage = require("src.sim.stage")
local sim = require("src.sim.sim")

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

  it("fuzzes the stages it is given (--stages), by default 01 and 02", function()
    assert.are.same({ 1, 2 }, fuzz.stages(nil))
    assert.are.same({ 2 }, fuzz.stages("2"))
    assert.are.same({ 2, 1 }, fuzz.stages("2,1"))
    assert.are.same(require("src.sim.campaign").stages(), fuzz.stages("all"))
    for _, bad in ipairs({ "", "0", "51", "1,,2", "x" }) do
      assert.is_nil(fuzz.stages(bad), bad)
    end
    local s = fuzz.tier("gate", { stages = { 2 } })
    assert.are.equal(4, #s.cells)
    for _, c in ipairs(s.cells) do
      assert.are.equal(2, c.stage)
    end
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

describe("G5 fuzz (rules 2 gate tier)", function()
  local summary

  it("runs 2 stages x 1P/2P x 2 seeds x 3000 ticks with every invariant held", function()
    summary = fuzz.tier("gate", { rules = 2 })
    assert.are.equal(2, summary.rules)
    assert.are.equal(8, #summary.cells)
    assert.are.equal(8 * 3000, summary.totals.ticks)
    local seen = {}
    for _, c in ipairs(summary.cells) do
      seen[("%d:%d"):format(c.stage, c.players)] = true
      assert.are.equal(3000, c.ticks)
    end
    assert.are.same({ ["1:1"] = true, ["1:2"] = true, ["2:1"] = true, ["2:2"] = true }, seen)
    -- the first seed of every cell was re-run and matched at every checkpoint
    assert.are.equal(4, summary.determinism_cells)
  end)

  it("exercises the G5 rules, not an idle field (coverage counters)", function()
    summary = summary or fuzz.tier("gate", { rules = 2 })
    local n = summary.totals.counts
    for _, kind in ipairs({ "star", "grenade", "helmet", "clock", "shovel", "tank" }) do
      assert.is_true((n["pickup:" .. kind] or 0) >= 1, "no " .. kind .. " pickup")
    end
    assert.is_true((n.drop or 0) >= 1, "no carrier drop")
    assert.is_true((n.grenade_kill or 0) >= 1, "no grenade kill")
    assert.is_true((n.shield_absorb or 0) >= 1, "no shield absorb")
    assert.is_true((n.life_lost or 0) >= 1, "no life lost")
    assert.is_true((n.eliminated or 0) >= 1, "no elimination")
    assert.is_true((n["extra_life:score"] or 0) + (n["extra_life:powerup"] or 0) >= 1)
    assert.is_true((n.shovel_shovel or 0) >= 1, "no fortify")
    assert.is_true((n.shovel_shovel_end or 0) >= 1, "no restore")
    assert.is_true((n["expired:shovel"] or 0) >= 1, "no shovel expiry")
    assert.is_true((n["shovel_enter:wait_steel"] or 0) >= 1, "no block ever waited for steel")
    assert.is_true((n["defeat:players_out"] or 0) >= 1, "no players_out defeat")
    assert.is_true((n["defeat:hq_destroyed"] or 0) >= 1, "no hq_destroyed defeat")
    assert.is_true((n.clock_active_ticks or 0) >= 100)
  end)

  it("is deterministic: the same cell gives the same checkpoints, hashes and counters", function()
    local a = fuzz.cell2(2, 2, 1, 1500)
    local b = fuzz.cell2(2, 2, 1, 1500)
    assert.are.same(a.checkpoints, b.checkpoints)
    assert.are.same(a.hashes, b.hashes)
    assert.are.same(a.counts, b.counts)
    assert.is_true(#a.checkpoints >= 25)
  end)

  -- Positive controls: a corruption injected after a real step must make the
  -- fuzz fail with the invariant's message, so no check passes vacuously.
  local function corrupted(at_tick, corrupt, stage_id, players)
    local real = sim.step
    sim.step = function(w, frame)
      real(w, frame)
      if w.tick == at_tick and w.prog and not w.outcome then
        corrupt(w)
      end
    end
    local ok, err = pcall(fuzz.cell2, stage_id or 1, players or 2, 1, 400)
    sim.step = real
    return ok, err
  end

  it("positive control: detects lives above the cap (invariant 11)", function()
    local ok, err = corrupted(40, function(w)
      w.prog.players[1].lives = w.tuning.max_lives + 1
    end)
    assert.is_false(ok)
    assert.matches("g4_fuzz: rules 2 stage 01 2P seed 1", err)
    assert.matches("lives", err)
  end)

  it("positive control: detects a wrong next_extra (invariant 12)", function()
    local ok, err = corrupted(40, function(w)
      w.prog.players[1].next_extra = 5
    end)
    assert.is_false(ok)
    assert.matches("next_extra", err)
  end)

  it("positive control: detects a silent terrain change (invariant 9)", function()
    local ok, err = corrupted(40, function(w)
      for i = 1, #w.cells do
        if w.cells[i] == 0 then
          w.cells[i] = require("src.sim.terrain").CODE.steel -- unannounced, anywhere
          return
        end
      end
    end)
    assert.is_false(ok)
    assert.matches("terrain: cell", err)
  end)

  it("positive control: detects bullets appearing without a shot (invariant 4b)", function()
    local ok, err = corrupted(40, function(w)
      for _ = 1, 3 do
        w.bullets[#w.bullets + 1] = {
          id = w.next_bullet_id,
          owner = 1,
          faction = "player",
          x = 100,
          y = 100,
          size = w.tuning.bullet_size,
          dir = "up",
          speed = 17,
          alive = true,
          cap = 9,
        }
        w.next_bullet_id = w.next_bullet_id + 1
      end
    end)
    assert.is_false(ok)
    assert.matches("active bullets rose", err)
  end)

  it("positive control: detects an illegal Shovel block transition", function()
    local ok, err = corrupted(40, function(w)
      w.prog.shovel.blocks[1] = "wait_brick" -- idle -> wait_brick, no expiry
    end)
    assert.is_false(ok)
    assert.matches("shovel block 1: idle %-> wait_brick", err)
  end)

  it("positive control: detects a power-up outside the field (invariant 5)", function()
    local ok, err = corrupted(40, function(w)
      w.prog.powerup = { id = w.prog.next_powerup_id, kind = "star", x = -5, y = 0 }
      w.prog.next_powerup_id = w.prog.next_powerup_id + 1
    end)
    assert.is_false(ok)
    assert.matches("invariant 5", err)
  end)

  it(
    "positive control: detects a carrier at a non-carrier roster position (invariant 13)",
    function()
      local ok, err = corrupted(400, function(w)
        for _, t in ipairs(w.tanks) do
          if t.kind == "enemy" and not t.carrier then
            t.carrier = true
            t.roster = 5
            return
          end
        end
        w.prog.drops = 4 -- no enemy yet: break the drop bound instead
      end)
      assert.is_false(ok)
      assert.matches("carrier", err)
    end
  )

  it("positive control: detects the same tank destroyed twice by a grenade", function()
    -- a Grenade pickup that leaves the enemy alive after announcing it
    local progress = require("src.sim.progress")
    local real = progress.pickup_phase
    local done = false
    progress.pickup_phase = function(w, emit)
      real(w, emit)
      if not done and w.prog.clock > 0 then
        done = true
        for _, t in ipairs(w.tanks) do
          if t.kind == "enemy" and t.present then
            emit(
              w,
              { type = "tank_destroyed", tank = t.id, cause = "grenade", by_kind = "powerup" }
            )
            emit(
              w,
              { type = "tank_destroyed", tank = t.id, cause = "grenade", by_kind = "powerup" }
            )
            return
          end
        end
        done = false
      end
    end
    local ok, err = pcall(fuzz.cell2, 1, 2, 1, 3000)
    progress.pickup_phase = real
    assert.is_false(ok)
    assert.matches("destroyed twice", err)
  end)
end)

describe("G6 fuzz (rules 3 gate tier)", function()
  local summary

  it(
    "runs 2 stages x 1P/2P x 2 seeds x 3000 ticks with every invariant held, 14b included",
    function()
      summary = fuzz.tier("gate", { rules = 3 })
      assert.are.equal(3, summary.rules)
      assert.are.equal(8, #summary.cells)
      assert.are.equal(8 * 3000, summary.totals.ticks)
      assert.are.equal(4, summary.determinism_cells)
    end
  )

  it("stuns for real: friendly fire stuns, refreshes, and the G5 systems still run", function()
    summary = summary or fuzz.tier("gate", { rules = 3 })
    local n = summary.totals.counts
    assert.is_true((n.stun or 0) >= 1, "no stun")
    assert.is_true((n.stun_refresh or 0) >= 1, "no refresh")
    assert.is_true((n.life_lost or 0) >= 1, "no life lost")
    assert.is_true((n.drop or 0) >= 1, "no carrier drop")
  end)

  it("positive control: detects a stunned tank that moved (invariant 14b)", function()
    local real = sim.step
    local moved
    sim.step = function(w, frame)
      real(w, frame)
      if not moved then
        for _, t in ipairs(w.tanks) do
          if t.kind == "player" and t.stun >= 1 and t.stun < w.tuning.stun_ticks then
            t.x = t.x + 8 -- corrupt AFTER the step: it was stunned and held, now it moved
            moved = true
            return
          end
        end
      end
    end
    local ok, err
    for _, cell in ipairs({ { 1, 2, 1 }, { 1, 2, 2 }, { 2, 2, 1 }, { 2, 2, 2 } }) do
      ok, err = pcall(fuzz.cell2, cell[1], cell[2], cell[3], 3000, nil, 3)
      if moved then
        break
      end
    end
    sim.step = real
    assert.is_true(moved, "no stun happened to corrupt")
    assert.is_false(ok)
    assert.matches("g4_fuzz: rules 3 stage %d%d 2P seed %d", err)
  end)
end)
