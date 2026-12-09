-- Enemy AI (G4_PLAN §15.2, clarification C1): weights, the exact RNG draw
-- order with a stub RNG, target choice and tie-breaking, block handling,
-- ice, liveness under controlled conditions and cross-process determinism.

local ai = require("src.sim.ai")
local sim = require("src.sim.sim")
local S = require("tests.sim.stage_helpers")
local H = S.H

-- A stub RNG: records every range(lo, hi) call and returns the next
-- scripted value (or lo when the script is exhausted).
local function stub(values)
  local s = { calls = {}, values = values or {} }
  function s:range(lo, hi)
    self.calls[#self.calls + 1] = ("%d..%d"):format(lo, hi)
    local v = self.values[#self.calls]
    if v == nil then
      return lo
    end
    assert(v >= lo and v <= hi, "stub value out of range")
    return v
  end
  return s
end

local TU = H.tuning()

describe("enemy AI (C1)", function()
  it("weights the directions toward the target, unbiased on an aligned axis", function()
    local t = { x = 1536, y = 0 } -- centre 1664, 128
    -- target below and to the right
    assert.are.same(
      { TU.ai_bias_other, TU.ai_bias_target, TU.ai_bias_target, TU.ai_bias_other },
      ai.weights(t, 1664 + 512, 128 + 1024, nil, TU)
    )
    -- x aligned (|dx| < 128): only down is biased
    assert.are.same(
      { TU.ai_bias_other, TU.ai_bias_other, TU.ai_bias_target, TU.ai_bias_other },
      ai.weights(t, 1664 + 127, 3200, nil, TU)
    )
    -- exactly 128 is not aligned
    assert.are.same(
      { TU.ai_bias_other, TU.ai_bias_target, TU.ai_bias_target, TU.ai_bias_other },
      ai.weights(t, 1664 + 128, 3200, nil, TU)
    )
    -- both aligned: uniform
    assert.are.same(
      { TU.ai_bias_other, TU.ai_bias_other, TU.ai_bias_other, TU.ai_bias_other },
      ai.weights(t, 1664 - 127, 128 + 127, nil, TU)
    )
    -- the excluded (blocked) direction gets 0, even when it is the biased one
    assert.are.same(
      { TU.ai_bias_other, TU.ai_bias_other, 0, TU.ai_bias_other },
      ai.weights(t, 1664, 3200, "down", TU)
    )
  end)

  it("picks by cumulative weight in the order up, right, down, left", function()
    local w = { 1, 2, 0, 3 }
    assert.are.equal("up", ai.pick(w, 1))
    assert.are.equal("right", ai.pick(w, 2))
    assert.are.equal("right", ai.pick(w, 3))
    assert.are.equal("left", ai.pick(w, 4)) -- a 0 weight is never picked
    assert.are.equal("left", ai.pick(w, 6))
    assert.has_error(function()
      ai.pick(w, 7)
    end)
  end)

  it("draws focus, direction and timer on a decision, and fire on the fire period", function()
    local w = S.world({ spawner = false })
    local t = S.enemy(w, "basic", 1536, 0, { turn = 0, fire_in = 3 })
    local r = stub({ 1000, 1, 50, 1000 })
    -- tick 1: ai_turn 0 -> -1: a decision (3 draws); fire_in 3 -> 2
    ai.decide_tank(w, t, r)
    assert.are.same({ "1..1000", ("1..%d"):format(5), "48..160" }, r.calls)
    -- focus 1000 > 250: the HQ (straight below): down is biased: weights
    -- up 1, right 1, down 2, left 1 = 5; roll 1 -> up
    assert.are.equal("up", t.ai_dir)
    assert.are.equal(50, t.ai_turn)
    assert.are.equal(2, t.ai_fire_in)
    -- tick 2: nothing drawn; tick 3: the fire roll only
    ai.decide_tank(w, t, r)
    assert.are.equal(3, #r.calls)
    ai.decide_tank(w, t, r)
    assert.are.same({ "1..1000", "1..5", "48..160", "1..1000" }, r.calls)
    assert.is_false(t.ai_fire) -- 1000 > 300
    assert.are.equal(TU.ai_decision_period, t.ai_fire_in)
    assert.are.equal(48, t.ai_turn)
    -- a fire roll at the threshold fires; one above does not
    t.ai_fire_in = 1
    ai.decide_tank(w, t, stub({ 300 }))
    assert.is_true(t.ai_fire)
    t.ai_fire_in = 1
    ai.decide_tank(w, t, stub({ 301 }))
    assert.is_false(t.ai_fire)
  end)

  it("draws the fire roll even when the bullet slot is busy", function()
    local w = S.world({ spawner = false })
    local t = S.enemy(w, "basic", 1536, 0, { fire_in = 1 })
    H.add_bullet(w, t.id, 100, 100, "down", 17)
    local r = stub({ 1 })
    ai.decide_tank(w, t, r)
    assert.are.same({ "1..1000" }, r.calls)
    assert.is_true(t.ai_fire) -- requested; try_fire refuses at the limit
  end)

  it("a block triggers one decision that excludes the blocked direction", function()
    local w = S.world({ spawner = false })
    local t = S.enemy(w, "basic", 1536, 0, { dir = "down", turn = 100 })
    t.ai_blocked = true
    -- focus 1000 -> HQ below; weights up 1, right 1, down 0, left 1 = 3
    local r = stub({ 1000, 3, 60 })
    ai.decide_tank(w, t, r)
    assert.are.same({ "1..1000", "1..3", "48..160" }, r.calls)
    assert.are.equal("left", t.ai_dir)
    assert.is_false(t.ai_blocked)
    assert.are.equal(60, t.ai_turn)
    -- a timer expiry on the same tick as a block is still one decision
    t.ai_turn, t.ai_blocked = 1, true
    local r2 = stub({ 1000, 1, 70 })
    ai.decide_tank(w, t, r2)
    assert.are.equal(3, #r2.calls)
  end)

  it("targets the nearest present player on a focus roll, ties to P1, else the HQ", function()
    local w = S.world({ spawner = false, players = 2 })
    local p1, p2 = w.tanks[1], w.tanks[2]
    local t = S.enemy(w, "basic", 1536, 1024)
    p1.x, p1.y = 1536 - 512, 1024
    p2.x, p2.y = 1536 + 512, 1024
    local _, _, target = ai.target(w, t, TU.ai_player_focus) -- at the threshold
    assert.are.equal(p1, target) -- a tie: P1
    p1.x = 1536 - 640
    _, _, target = ai.target(w, t, 1)
    assert.are.equal(p2, target)
    -- above the threshold: the HQ
    local tx, ty
    tx, ty, target = ai.target(w, t, TU.ai_player_focus + 1)
    assert.is_nil(target)
    assert.are.same({ 1664, 3200 }, { tx, ty })
    -- no player present: the HQ even on a focus roll
    p1.present, p2.present = false, false
    tx, ty, target = ai.target(w, t, 1)
    assert.is_nil(target)
    assert.are.same({ 1664, 3200 }, { tx, ty })
  end)

  it("in 1P only P1 can be a target (P2 does not exist)", function()
    local w = S.world({ spawner = false, players = 1 })
    assert.are.equal(1, #w.tanks)
    local t = S.enemy(w, "basic", 1536 + 1024, 1024)
    local _, _, target = ai.target(w, t, 1)
    assert.are.equal(w.tanks[1], target)
  end)

  it("marks a blocked snap and a 0 u move as blocked, never a slide tick", function()
    -- an enemy facing a brick wall below it: blocked on the first tick,
    -- then it re-picks with down excluded
    local rows = S.map({ [5] = string.rep("B", 26) })
    local w = S.world({ rows = rows, spawner = false })
    local t = S.enemy(w, "basic", 1536, 256, { dir = "down", turn = 1000 })
    S.run(w, 1, nil)
    assert.are.same({ 1536, 256 }, { t.x, t.y })
    assert.is_true(t.ai_blocked)
    S.run(w, 1, nil)
    assert.are_not.equal("down", t.ai_dir)
    -- a slide tick is not blocked even when the slide ends at contact
    local w2 = S.world({ spawner = false, rows = S.map({ [6] = string.rep("I", 26) }) })
    local e = S.enemy(w2, "basic", 1536, 640, { dir = "down", turn = 1000 })
    e.slide_dir, e.slide_rem = "right", 64
    local x0 = e.x
    S.run(w2, 1, nil)
    assert.is_true(e.x > x0)
    assert.is_false(e.ai_blocked)
    -- a slide stopped by a wall with no progress at all is not a block
    -- either: the enemy keeps its direction and drives on next tick
    -- (regression: G4 mutation ai-blocked-while-sliding)
    local band = string.rep("I", 14) .. "SS" .. string.rep("I", 10)
    local w3 = S.world({ spawner = false, rows = S.map({ [6] = band, [7] = band }) })
    local s = S.enemy(w3, "basic", 1536, 640, { dir = "down", turn = 1000 })
    s.slide_dir, s.slide_rem = "right", 64
    S.run(w3, 1, nil)
    assert.are.same({ 1536, 640 }, { s.x, s.y })
    assert.is_false(s.ai_blocked)
    S.run(w3, 1, nil)
    assert.are.equal("down", s.ai_dir)
    assert.are.same({ 1536, 643 }, { s.x, s.y })
  end)

  it(
    "liveness: an enemy boxed on three sides leaves by the free side within a few ticks",
    function()
      -- steel on the left, right and below a 1-tile pocket open upward
      for seed = 1, 16 do
        -- the pocket is half-tile columns 11-12, rows 8-9 (1-based rows 9-10)
        local rows = S.map({
          [9] = "..........S..S............",
          [10] = "..........S..S............",
          [11] = "..........SSSS............",
        })
        local w = S.world({ rows = rows, spawner = false, seed = seed })
        local t = S.enemy(w, "basic", 1408, 1024, { dir = "down", turn = 1000 })
        local left_at
        for tick = 1, 40 do
          S.run(w, 1, nil)
          if t.y < 1024 then
            left_at = tick
            break
          end
        end
        assert.is_truthy(left_at, "seed " .. seed .. ": still boxed after 40 ticks")
      end
    end
  )

  it("never re-picks the direction that just failed", function()
    -- every decision after a blocked tick excludes the blocked direction
    -- a steel band with a gap at the right edge (the HQ stays reachable)
    local rows = S.map({ [12] = string.rep("S", 24) .. ".." })
    for seed = 1, 8 do
      local w = S.world({ rows = rows, spawner = false, seed = seed })
      local t = S.enemy(w, "basic", 1536, 1152 - 256, { dir = "down", turn = 0 })
      for _ = 1, 300 do
        local blocked, before = t.ai_blocked, t.ai_dir
        S.run(w, 1, nil)
        if blocked and t.present then
          assert.are_not.equal(before, t.ai_dir, "seed " .. seed .. " tick " .. w.tick)
        end
      end
    end
  end)

  it("draws nothing in an arena world and nothing at spawn", function()
    local w = H.world()
    local state = w.rng:get_state()
    H.run(w, 120, nil)
    assert.are.equal(state, w.rng:get_state())
    local s = S.world({ spawner = false })
    local before = s.rng:get_state()
    S.enemy(s, "basic", 1536, 0)
    assert.are.equal(before, s.rng:get_state())
  end)

  it("consumes the world RNG exactly as specified in a live stage", function()
    -- every range call of a full stage world goes through a recording proxy;
    -- the count per tick must equal 3 per decision plus 1 per fire roll
    local w = S.world({ stage = 2, players = 2, seed = 5 })
    local real = w.rng
    local calls = 0
    w.rng = setmetatable({}, {
      __index = function(_, k)
        if k == "range" then
          return function(_, lo, hi)
            calls = calls + 1
            return real:range(lo, hi)
          end
        end
        local v = real[k]
        if type(v) == "function" then
          return function(_, ...)
            return v(real, ...)
          end
        end
        return v
      end,
    })
    for _ = 1, 1500 do
      local expected = 0
      for _, t in ipairs(w.tanks) do
        if t.kind == "enemy" and t.present then
          if t.ai_turn - 1 <= 0 or t.ai_blocked then
            expected = expected + 3
          end
          if t.ai_fire_in - 1 <= 0 then
            expected = expected + 1
          end
        end
      end
      calls = 0
      sim.step(w, nil)
      w.events:drain()
      assert.are.equal(expected, calls, "tick " .. w.tick)
      if w.outcome then
        break
      end
    end
  end)

  it("same seed, same hashes in a second LuaJIT process; different seeds diverge", function()
    local function run_here(seed)
      local w = S.world({ stage = 2, players = 2, seed = seed })
      for _ = 1, 1200 do
        sim.step(w, nil)
      end
      return sim.hash(w)
    end
    local script = [[
      package.path = "./?.lua;" .. package.path
      local level = require("src.sim.level")
      local levels = require("tools.lib.levels")
      local sim = require("src.sim.sim")
      local tu = require("src.sim.tuning").load().values
      for _, seed in ipairs({ 3, 4 }) do
        local w = sim.new({ arena = level.load_stage(2, levels.read_stage), tuning = tu,
          seed = seed, players = 2 })
        for _ = 1, 1200 do sim.step(w, nil) end
        io.write(sim.hash(w), "\n")
      end
    ]]
    local path = os.tmpname()
    local f = assert(io.open(path, "wb"))
    f:write(script)
    f:close()
    local p = assert(io.popen("luajit " .. path))
    local out = p:read("*a")
    p:close()
    os.remove(path)
    local a, b = run_here(3), run_here(4)
    assert.are.equal(a .. "\n" .. b .. "\n", out)
    assert.are_not.equal(a, b)
  end)
end)
