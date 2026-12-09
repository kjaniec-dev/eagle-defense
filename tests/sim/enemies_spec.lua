-- Enemy archetypes and damage (G4_PLAN §15.4, clarification C3): speeds,
-- hit points, Hammer's fast non-steel-breaking bullets, enemy-on-enemy hits,
-- per-sub-step and muzzle damage granularity, hostile precedence and the
-- removal boundary of a destroyed enemy.

local units = require("src.sim.units")
local S = require("tests.sim.stage_helpers")
local H = S.H

local TU = H.tuning()

local function fire(dir)
  return { dir = dir, press = true }
end

describe("enemy archetypes (C3)", function()
  it("drive at 3/6/4/3 u per tick and carry 1/1/1/4 hit points", function()
    local speeds, hps = {}, {}
    for i, a in ipairs({ "basic", "fast", "power", "armor" }) do
      local w = S.world({ spawner = false })
      local t = S.enemy(w, a, 0, 1024, { dir = "right" })
      S.run(w, 20, nil)
      speeds[i] = (t.x - 0) / 20
      hps[i] = t.hp
    end
    assert.are.same({ 3, 6, 4, 3 }, speeds)
    assert.are.same({ 1, 1, 1, 4 }, hps)
  end)

  it("Hammer fires fast bullets that never break steel; the others fire normal ones", function()
    -- a steel band with a gap at the right edge (the HQ stays reachable)
    local rows = S.map({ [9] = string.rep("S", 24) .. "..", [10] = string.rep("S", 24) .. ".." })
    for _, a in ipairs({ "basic", "fast", "power", "armor" }) do
      local w = S.world({
        rows = rows,
        spawner = false,
        tuning = { enemy_fire_permille = { 1000, 1000, 1000, 1000 } },
      })
      local t = S.enemy(w, a, 1536, 512, { dir = "down", fire_in = 1 })
      local events = S.run(w, 1, nil)
      assert.are.equal(1, #H.of_type(events, "shot"), a)
      t.ai_fire_in = 1000000000 -- one shot only
      local b = w.bullets[1]
      local want = a == "power" and TU.bullet_speed_fast or TU.bullet_speed_normal
      assert.are.equal(want, b.speed, a)
      assert.is_nil(b.power, a)
      assert.are.equal(a, b.archetype)
      assert.are.equal(t.id, b.owner)
      -- the bullet reaches the steel band and stops there; nothing breaks
      local steel = H.count(w, "steel")
      events = S.run(w, 30, nil)
      local solid = H.of_type(events, "bullet_hit_solid")
      assert.are.equal(1, #solid, a)
      assert.are.equal("steel", solid[1].terrain)
      assert.are.equal(0, #H.of_type(events, "terrain_destroyed"), a)
      assert.are.equal(steel, H.count(w, "steel"), a)
    end
    -- positive control: a player at the steel-break level does break it
    local w = S.world({ rows = rows, spawner = false, player_level = TU.steel_break_level })
    local p1 = w.tanks[1]
    p1.x, p1.y, p1.facing = 1536, 1280, "up"
    local events = S.run(w, 30, function(tick)
      return tick == 1 and H.frame(fire(nil)) or nil
    end)
    assert.is_true(#H.of_type(events, "terrain_destroyed") >= 1)
  end)

  it(
    "an enemy bullet reaching another enemy is consumed without damage and does not pass",
    function()
      local w = S.world({ spawner = false })
      local shooter = S.enemy(w, "basic", 1536, 0)
      local mid = S.enemy(w, "armor", 1536, 768, { hold = true })
      local p1 = w.tanks[1]
      p1.x, p1.y = 1536, 1536 -- behind the armor, in the bullet's line
      local b = H.add_bullet(w, shooter.id, 1536 + 112, 700, "down", TU.bullet_speed_normal)
      local events = S.run(w, 20, nil)
      assert.is_false(b.alive)
      local hits = H.of_type(events, "tank_hit")
      assert.are.equal(1, #hits)
      assert.are.same(
        { mid.id, true, "armor", 4 },
        { hits[1].tank, hits[1].friendly, hits[1].archetype, hits[1].hp_left }
      )
      assert.are.equal(4, mid.hp)
      assert.is_true(p1.present)
      assert.are.equal(0, #H.of_type(events, "tank_destroyed"))
    end
  )

  it("Bastion takes four hostile hits: hp_left 3, 2, 1, then destroyed with attribution", function()
    local w = S.world({ spawner = false })
    local a = S.enemy(w, "armor", 1536, 768, { hold = true })
    local p1 = w.tanks[1]
    p1.x, p1.y, p1.facing = 1536, 1792, "up"
    -- 768 u at 17 u/tick: each bullet lands within 46 ticks, before the next press
    local events = S.run(w, 240, function(tick)
      return tick % 60 == 1 and H.frame(fire(nil)) or nil
    end)
    local hits = H.of_type(events, "tank_hit")
    assert.are.equal(4, #hits)
    local left = {}
    for i, e in ipairs(hits) do
      left[i] = e.hp_left
      assert.is_false(e.friendly)
    end
    assert.are.same({ 3, 2, 1, 0 }, left)
    local d = H.of_type(events, "tank_destroyed")
    assert.are.equal(1, #d)
    assert.are.same({ a.id, "armor", 1536, 768, 1, "player", 1, 1 }, {
      d[1].tank,
      d[1].archetype,
      d[1].x,
      d[1].y,
      d[1].by,
      d[1].by_kind,
      d[1].by_slot,
      d[1].roster,
    })
    assert.is_nil(S.tank(w, a.id))
    assert.are.equal(1, w.spawner.destroyed)
    -- the next spawned enemy gets a new id, never a reused one
    local n = S.enemy(w, "basic", 0, 0)
    assert.are.equal(a.id + 1, n.id)
  end)

  it("two player bullets entering an Armor in one sub-step cost 1 HP", function()
    local w = S.world({ spawner = false, players = 2 })
    local a = S.enemy(w, "armor", 1536, 768, { hold = true })
    local b1 = H.add_bullet(w, 1, 1536 + 20, 1024 + 4, "up", TU.bullet_speed_normal)
    local b2 = H.add_bullet(w, 2, 1536 + 200, 1024 + 4, "up", TU.bullet_speed_normal)
    local events = S.run(w, 1, nil)
    assert.is_false(b1.alive or b2.alive)
    assert.are.equal(3, a.hp)
    local hits = H.of_type(events, "tank_hit")
    assert.are.equal(1, #hits)
    assert.are.equal(b1.id, hits[1].bullet)
  end)

  it("a friendly bullet never suppresses a hostile one in the same sub-step", function()
    local w = S.world({ spawner = false })
    local e = S.enemy(w, "basic", 0, 0)
    local a = S.enemy(w, "armor", 1536, 768, { hold = true })
    -- the enemy bullet comes first in bullet order, the player bullet second
    local fb = H.add_bullet(w, e.id, 1536 + 20, 1024 + 4, "up", TU.bullet_speed_normal)
    local hb = H.add_bullet(w, 1, 1536 + 200, 1024 + 4, "up", TU.bullet_speed_normal)
    local events = S.run(w, 1, nil)
    assert.is_false(fb.alive or hb.alive)
    assert.are.equal(3, a.hp)
    local hits = H.of_type(events, "tank_hit")
    assert.are.equal(1, #hits)
    assert.are.same({ hb.id, false }, { hits[1].bullet, hits[1].friendly })
  end)

  it(
    "two point-blank shots of one spawn phase cost 2 HP (each muzzle hit resolves at once)",
    function()
      local w = S.world({ spawner = false, players = 2 })
      local a = S.enemy(w, "armor", 1536, 768, { hold = true })
      local p1, p2 = w.tanks[1], w.tanks[2]
      p1.x, p1.y, p1.facing = 1536, 1024, "up"
      p2.x, p2.y, p2.facing = 1792, 768, "left"
      local events = S.run(w, 1, H.frame(fire(nil), fire(nil)))
      assert.are.equal(2, a.hp)
      local hits = H.of_type(events, "tank_hit")
      assert.are.equal(2, #hits)
      assert.are.same({ 3, 2 }, { hits[1].hp_left, hits[2].hp_left })
      assert.are.same({ 1, 2 }, { hits[1].by, hits[2].by })
    end
  )

  it(
    "a destroyed enemy stops blocking at the end of its sub-step and leaves in the removals",
    function()
      -- 100 u/tick bullets move in 2 sub-steps of 50 u (MAX_SUBSTEP 64): the
      -- first kills a Basic in sub-step 1; the second, 56 u behind, first
      -- overlaps the box in sub-step 2, finds no target and flies on
      local w = S.world({ spawner = false, players = 2 })
      local e = S.enemy(w, "basic", 1536, 768, { hold = true })
      local first = H.add_bullet(w, 1, 1536 + 100, 1024 + 10, "up", 100)
      local second = H.add_bullet(w, 2, 1536 + 100, 1024 + 66, "up", 100)
      local events = S.run(w, 1, nil)
      assert.is_false(first.alive)
      assert.is_true(second.alive)
      assert.are.equal(1, #H.of_type(events, "tank_destroyed"))
      assert.are.equal(1, #H.of_type(events, "tank_hit"))
      assert.is_nil(S.tank(w, e.id))
      -- a tank can drive into the former box on the next tick
      local p1 = w.tanks[1]
      p1.x, p1.y = 1536, 1024
      S.run(w, 10, H.frame("up"))
      assert.is_true(p1.y < 1024)
    end
  )

  it("an enemy destroyed at the muzzle does not fire later in the same spawn phase", function()
    local w =
      S.world({ spawner = false, tuning = { enemy_fire_permille = { 1000, 1000, 1000, 1000 } } })
    local e = S.enemy(w, "basic", 1536, 768, { dir = "down", fire_in = 1 })
    e.facing = "down"
    local p1 = w.tanks[1]
    p1.x, p1.y, p1.facing = 1536, 1024, "up"
    -- the AI requests fire this tick; P1 (earlier in tank order) kills it first
    local events = S.run(w, 1, H.frame(fire(nil)))
    assert.are.equal(1, #H.of_type(events, "tank_destroyed"))
    local shots = H.of_type(events, "shot")
    assert.are.equal(1, #shots)
    assert.are.equal(1, shots[1].tank)
    assert.is_true(p1.present)
  end)

  it(
    "an enemy bullet hits a player: the player leaves and respawns after the stage delay",
    function()
      local w = S.world({ spawner = false })
      local e = S.enemy(w, "basic", 1536, 768, { hold = true })
      local p1 = w.tanks[1]
      p1.x, p1.y = 1536, 1280
      H.add_bullet(w, e.id, 1536 + 112, 1100, "down", TU.bullet_speed_normal)
      local events = S.run(w, 30, nil)
      assert.are.equal(1, #H.of_type(events, "tank_hit"))
      assert.is_false(p1.present)
      local hit_tick = H.of_type(events, "tank_hit")[1].tick
      events = S.run(w, 60, nil)
      local r = H.of_type(events, "tank_respawn")
      assert.are.equal(1, #r)
      assert.are.equal(hit_tick + TU.player_respawn_delay, r[1].tick)
      assert.are.same({ 1, 1024 * 3 }, { r[1].tank, p1.y })
      assert.are.equal(units.TANK, 256)
    end
  )
end)
