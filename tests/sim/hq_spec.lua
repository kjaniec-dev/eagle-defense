-- HQ collision contract (G4_PLAN §15.3, clarification C2): the HQ blocks
-- tanks and bullets (also after destruction); the terrain takes precedence
-- in the same resolution step; in-flight and point-blank muzzle hits;
-- simultaneous impacts are all consumed with one deterministic attribution;
-- defeat in the same tick and a frozen world afterwards.

local move = require("src.sim.move")
local units = require("src.sim.units")
local S = require("tests.sim.stage_helpers")
local H = S.H

local HQX, HQY = 1536, 3072

-- Clears the enclosure brick above the HQ (cell columns 24-27, rows 46-47).
local function open_top(w)
  H.fill(w, 24, 46, 27, 47, "empty")
end

-- Clears the enclosure brick right of the HQ (cell columns 28-29, rows
-- 46-51).
local function open_right(w)
  H.fill(w, 28, 46, 29, 51, "empty")
end

local function place(t, x, y, facing)
  t.x, t.y, t.facing = x, y, facing
end

local function fire(dir)
  return { dir = dir, press = true }
end

describe("the HQ (C2)", function()
  it(
    "blocks tanks: movement clamps to contact; boxes over it are blocked, alive or destroyed",
    function()
      local w = S.world({ spawner = false })
      open_top(w)
      local p1 = w.tanks[1]
      place(p1, HQX, 2560, "down")
      S.run(w, 60, H.frame("down"))
      assert.are.equal(HQY - units.TANK, p1.y) -- contact with the HQ's top edge
      assert.is_true(move.box_blocked(w, HQX, HQY - 255, p1))
      assert.is_false(move.box_blocked(w, HQX, HQY - 256, p1))
      -- destroyed: still blocking (checked on the movement primitives)
      w.hq.alive = false
      assert.is_true(move.box_blocked(w, HQX + 100, HQY - 200, p1))
      assert.are.equal(0, move.free_distance(w, p1, units.DIRS.down, 7))
    end
  )

  it(
    "a player bullet in flight destroys it: defeat in the same tick, then a frozen world",
    function()
      local w = S.world({ spawner = false })
      open_top(w)
      local p1 = w.tanks[1]
      place(p1, HQX, 2304, "down")
      local events = S.run(w, 1, H.frame(fire(nil)))
      local hit_tick
      for _ = 1, 60 do
        events = S.run(w, 1, nil)
        if #H.of_type(events, "hq_destroyed") > 0 then
          hit_tick = w.tick
          break
        end
      end
      assert.is_truthy(hit_tick)
      local d = H.of_type(events, "hq_destroyed")
      assert.are.equal(1, #d)
      assert.are.same(
        { 1, "player", 1, HQX, HQY },
        { d[1].by, d[1].by_kind, d[1].by_slot, d[1].x, d[1].y }
      )
      local hits = H.of_type(events, "bullet_hit_hq")
      assert.are.equal(1, #hits)
      assert.is_true(hits[1].destroyed)
      assert.is_false(hits[1].at_spawn)
      local over = H.of_type(events, "game_over")
      assert.are.equal(1, #over)
      assert.are.same({ 1, 1, "hq_destroyed" }, { over[1].stage, over[1].players, over[1].reason })
      assert.are.equal("defeat", w.outcome)
      assert.are.equal(hit_tick, w.outcome_tick)
      assert.are.equal(hit_tick, w.hq.destroyed_tick)
      -- frozen: only the tick advances, no events, no input is applied
      local x, y = p1.x, p1.y
      local after = S.run(w, 30, H.frame(fire("up")))
      assert.are.same({}, after)
      assert.are.same({ x, y }, { p1.x, p1.y })
      assert.are.equal(hit_tick + 30, w.tick)
    end
  )

  it("an enemy bullet destroys it, attributed to the enemy's archetype", function()
    local w =
      S.world({ spawner = false, tuning = { enemy_fire_permille = { 1000, 1000, 1000, 1000 } } })
    open_top(w)
    S.enemy(w, "power", HQX, 2304, { dir = "down", fire_in = 1 })
    local events = S.run(w, 40, nil)
    local d = H.of_type(events, "hq_destroyed")
    assert.are.equal(1, #d)
    assert.are.same({ 3, "enemy", "power" }, { d[1].by, d[1].by_kind, d[1].by_archetype })
    assert.is_nil(d[1].by_slot)
    assert.are.equal("defeat", w.outcome)
  end)

  it("an intact brick enclosure protects it; shot open, the next shot destroys it", function()
    local w = S.world({ spawner = false })
    local p1 = w.tanks[1]
    place(p1, HQX, 2304, "down")
    local events = S.run(w, 40, function(tick)
      return tick == 1 and H.frame(fire(nil)) or nil
    end)
    assert.is_true(w.hq.alive)
    assert.are.equal(0, #H.of_type(events, "bullet_hit_hq"))
    local solid = H.of_type(events, "bullet_hit_solid")
    assert.are.equal(1, #solid)
    assert.are.equal("brick", solid[1].terrain)
    -- the 4 x 2 strip opened the enclosure above the HQ; the next shot hits it
    for c = 24, 27 do
      for r = 46, 47 do
        assert.are.equal(H.CODE.empty, H.cell(w, c, r))
      end
    end
    events = S.run(w, 40, function(tick)
      return tick == 41 and H.frame(fire(nil)) or nil
    end)
    assert.are.equal(1, #H.of_type(events, "hq_destroyed"))
  end)

  it(
    "a bullet overlapping a brick and the HQ in one step hits the brick (terrain first)",
    function()
      for _, owner in ipairs({ "player", "enemy" }) do
        local w = S.world({ spawner = false })
        local id = 1
        if owner == "enemy" then
          id = S.enemy(w, "basic", 0, 1024).id
        end
        -- footprint x 1520..1552 spans the enclosure column (cells 22-23,
        -- x 1408..1536) and the HQ (x >= 1536), at y >= 3072
        local b = H.add_bullet(w, id, 1520, 3100, "down", 1)
        local events = S.run(w, 1, nil)
        assert.is_false(b.alive)
        assert.is_true(w.hq.alive, owner)
        assert.are.equal(0, #H.of_type(events, "bullet_hit_hq"), owner)
        local solid = H.of_type(events, "bullet_hit_solid")
        assert.are.equal(1, #solid, owner)
        assert.are.equal("brick", solid[1].terrain)
        assert.is_true(#H.of_type(events, "terrain_destroyed") >= 1)
      end
    end
  )

  it(
    "a point-blank muzzle shot destroys it at once; with the brick in place, the brick takes it",
    function()
      local w = S.world({ spawner = false })
      open_top(w)
      local p1 = w.tanks[1]
      place(p1, HQX, HQY - 256, "down") -- touching the HQ's top edge
      local events = S.run(w, 1, H.frame(fire(nil)))
      local hits = H.of_type(events, "bullet_hit_hq")
      assert.are.equal(1, #hits)
      assert.is_true(hits[1].at_spawn)
      assert.are.equal(1, #H.of_type(events, "hq_destroyed"))
      assert.are.equal("defeat", w.outcome)
      assert.are.equal(1, w.tick)
      -- the same shot through an intact enclosure: a muzzle brick impact
      local w2 = S.world({ spawner = false })
      place(w2.tanks[1], HQX, 2944 - 256, "down") -- touching the enclosure
      local e2 = S.run(w2, 1, H.frame(fire(nil)))
      assert.is_true(w2.hq.alive)
      local solid = H.of_type(e2, "bullet_hit_solid")
      assert.are.equal(1, #solid)
      assert.is_true(solid[1].at_spawn)
    end
  )

  it(
    "simultaneous in-flight hits: all consumed, one hq_destroyed, the first in bullet order",
    function()
      local w = S.world({ spawner = false, players = 2 })
      open_top(w)
      local e = S.enemy(w, "basic", 0, 1024)
      -- three bullets that all reach the HQ in sub-step 1: enemy, P2, P1
      local a = H.add_bullet(w, e.id, HQX + 20, HQY - 40, "down", 17)
      local b = H.add_bullet(w, 2, HQX + 120, HQY - 40, "down", 17)
      local c = H.add_bullet(w, 1, HQX + 200, HQY - 40, "down", 17)
      local events = S.run(w, 1, nil)
      assert.is_false(a.alive or b.alive or c.alive)
      local d = H.of_type(events, "hq_destroyed")
      assert.are.equal(1, #d)
      assert.are.same(
        { e.id, "enemy", "basic", a.id },
        { d[1].by, d[1].by_kind, d[1].by_archetype, d[1].bullet }
      )
      local hits = H.of_type(events, "bullet_hit_hq")
      assert.are.same({ a.id, b.id, c.id }, { hits[1].bullet, hits[2].bullet, hits[3].bullet })
      assert.are.same(
        { true, false, false },
        { hits[1].destroyed, hits[2].destroyed, hits[3].destroyed }
      )
      assert.are.equal(1, #H.of_type(events, "game_over"))
      assert.are.equal("defeat", w.outcome)
    end
  )

  it("simultaneous muzzle hits: attribution follows tank order (P1 before P2)", function()
    local w = S.world({ spawner = false, players = 2 })
    open_top(w)
    open_right(w)
    place(w.tanks[1], HQX, HQY - 256, "down")
    place(w.tanks[2], HQX + 256, HQY, "left")
    local events = S.run(w, 1, H.frame(fire(nil), fire(nil)))
    local d = H.of_type(events, "hq_destroyed")
    assert.are.equal(1, #d)
    assert.are.same({ 1, 1 }, { d[1].by, d[1].by_slot })
    local hits = H.of_type(events, "bullet_hit_hq")
    assert.are.equal(2, #hits)
    assert.are.same({ true, false }, { hits[1].destroyed, hits[2].destroyed })
    assert.are.same({ 1, 2 }, { hits[1].by, hits[2].by })
  end)

  it("a destroyed HQ still consumes bullets in later sub-steps of the defeat tick", function()
    local w = S.world({ spawner = false, players = 2 })
    open_top(w)
    -- 100 u/tick bullets move in 2 sub-steps of 50 u (MAX_SUBSTEP 64): the
    -- first reaches the HQ in sub-step 1, the second (60 u behind) only in
    -- sub-step 2, after the HQ is already destroyed
    local first = H.add_bullet(w, 1, HQX + 100, HQY - 60, "down", 100)
    local second = H.add_bullet(w, 2, HQX + 100, HQY - 120, "down", 100)
    local events = S.run(w, 1, nil)
    assert.is_false(first.alive)
    assert.is_false(second.alive)
    local hits = H.of_type(events, "bullet_hit_hq")
    assert.are.equal(2, #hits)
    assert.are.same({ first.id, true }, { hits[1].bullet, hits[1].destroyed })
    assert.are.same({ second.id, false }, { hits[2].bullet, hits[2].destroyed })
    assert.are.equal(1, #H.of_type(events, "hq_destroyed"))
  end)
end)
