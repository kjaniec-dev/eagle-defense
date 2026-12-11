-- G5 scoring, attribution, extra lives and the score cap (G5_PLAN §5.3,
-- §10; GAME_DESIGN §10 invariant 12). Scenarios drive sim.step; kills come
-- from player bullets (and one real shot), and S.run asserts every
-- invariant on every tick, including the tally identity
-- score - entry_score = sum(stage_kills * score_kill) + ...

local S = require("tests.sim.stage_helpers")
local H = S.H

local TU = H.tuning()
local ARCH = { "basic", "fast", "power", "armor" }
local POINTS = TU.score_kill

local function stage(opts)
  opts = opts or {}
  opts.rules = 2
  opts.spawner = false
  local w = S.world(opts)
  return w
end

local function tank(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- A far, holding enemy that owns the hostile bullets of a scenario.
local function shooter(w)
  return S.enemy(w, "basic", 2560, 1600, { hold = true })
end

-- A player bullet inserted directly (the player's tank may be absent or out).
local function player_bullet(w, slot, x, y, dir, speed)
  local b = {
    id = w.next_bullet_id,
    owner = slot,
    faction = "player",
    x = x,
    y = y,
    size = w.tuning.bullet_size,
    dir = dir,
    speed = speed,
    alive = true,
  }
  w.next_bullet_id = w.next_bullet_id + 1
  w.bullets[#w.bullets + 1] = b
  return b
end

-- A player bullet that reaches enemy e from the left in the next tick.
local function shoot_enemy(w, slot, e)
  return player_bullet(w, slot, e.x - 37, e.y + 100, "right", 17)
end

local function unshield(w, t)
  while t.shield > 0 do
    S.run(w, 1, nil)
  end
end

local function of(events, kind)
  return H.of_type(events, kind)
end

local function index_of(events, kind)
  for i, e in ipairs(events) do
    if e.type == kind then
      return i
    end
  end
end

describe("G5 scoring (rules 2)", function()
  it("awards 100 / 200 / 300 / 400 to the shooter's slot, per archetype", function()
    for i, a in ipairs(ARCH) do
      local w = stage({ players = 2 })
      local e = S.enemy(w, a, 1280, 1024, { hold = true })
      -- the Armor tank needs four hits; the score arrives with the last
      local hits = TU.enemy_hp[i]
      for k = 1, hits do
        shoot_enemy(w, 2, e)
        local events = S.run(w, 1, nil)
        if k < hits then
          assert.are.equal(0, #of(events, "score"), a)
          assert.are.equal(0, w.prog.players[2].score, a)
        else
          local sc = of(events, "score")
          assert.are.equal(1, #sc, a)
          assert.are.same({ 2, POINTS[i], "kill", a, POINTS[i], 1280, 1024 }, {
            sc[1].slot,
            sc[1].points,
            sc[1].reason,
            sc[1].archetype,
            sc[1].total,
            sc[1].x,
            sc[1].y,
          }, a)
        end
      end
      local p2, p1 = w.prog.players[2], w.prog.players[1]
      assert.are.equal(POINTS[i], p2.score, a)
      assert.are.equal(1, p2.kills[i], a)
      assert.are.equal(1, p2.stage_kills[i], a)
      assert.are.equal(0, p1.score, a) -- the other slot is untouched
      assert.are.equal(0, #w.tanks - 2) -- the enemy left the list
    end
  end)

  it("a real shot from P1's tank scores for P1 when it lands", function()
    local w = stage({ players = 1 })
    S.enemy(w, "fast", 1024, 1800, { hold = true })
    local p1 = tank(w, 1)
    assert.are.equal("up", p1.facing)
    local events = S.run(w, 1, H.frame({ press = true }))
    assert.are.equal(1, #of(events, "shot"))
    events = S.run(w, 100, nil)
    local d = of(events, "tank_destroyed")
    assert.are.equal(1, #d)
    assert.are.equal(1, d[1].by_slot)
    local sc = of(events, "score")
    assert.are.same(
      { 1, 200, "fast", 200 },
      { sc[1].slot, sc[1].points, sc[1].archetype, sc[1].total }
    )
    assert.are.equal(200, w.prog.players[1].score)
  end)

  it("a kill by a bullet whose shooter is dead or out still scores for that slot", function()
    -- P1 (last life) is hit; its bullet in flight then kills an enemy.
    local w = stage({ players = 2, carry = { S.carry(1, 19900), S.carry(3) } })
    local p1 = tank(w, 1)
    local hostile = shooter(w)
    local victim = S.enemy(w, "basic", 1280, 1024, { hold = true })
    unshield(w, p1)
    -- P1's bullet is ~10 ticks from the victim; P1 is eliminated in the next tick
    player_bullet(w, 1, victim.x - 37 - 170, victim.y + 100, "right", 17)
    H.add_bullet(w, hostile.id, p1.x - 37, p1.y + 100, "right", 17)
    local events = S.run(w, 1, nil)
    assert.are.equal(1, #of(events, "player_eliminated"))
    assert.is_false(p1.present)
    assert.is_true(w.prog.players[1].out)
    events = S.run(w, 30, nil)
    local sc = of(events, "score")
    assert.are.equal(1, #sc)
    assert.are.same({ 1, 100, 20000 }, { sc[1].slot, sc[1].points, sc[1].total })
    -- the threshold advanced but an out player gets no life
    local ex = of(events, "extra_life")
    assert.are.equal(1, #ex)
    assert.are.same(
      { 1, 0, false, "out", "score" },
      { ex[1].slot, ex[1].lives, ex[1].granted, ex[1].reason, ex[1].source }
    )
    local p = w.prog.players[1]
    assert.are.same({ 0, 40000, 20000 }, { p.lives, p.next_extra, p.score })
    assert.are.equal(1, p.stage_kills[1])
  end)

  it("a respawning (absent, not out) shooter's bullet also scores for its slot", function()
    local w = stage({ players = 1 })
    local p1 = tank(w, 1)
    local hostile = shooter(w)
    local victim = S.enemy(w, "power", 1280, 1024, { hold = true })
    unshield(w, p1)
    player_bullet(w, 1, victim.x - 37 - 170, victim.y + 100, "right", 17)
    H.add_bullet(w, hostile.id, p1.x - 37, p1.y + 100, "right", 17)
    S.run(w, 1, nil)
    assert.is_false(p1.present)
    assert.is_false(w.prog.players[1].out)
    local events = S.run(w, 30, nil)
    assert.are.equal(1, #of(events, "score"))
    assert.are.equal(300, w.prog.players[1].score)
    assert.is_false(p1.present) -- still waiting for its respawn
  end)

  it("two bullets in one sub-step: the first in bullet order is the effective hit", function()
    local w = stage({ players = 2 })
    local e = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local first = shoot_enemy(w, 2, e) -- lower bullet id: P2's
    local second = shoot_enemy(w, 1, e)
    assert.is_true(first.id < second.id)
    local events = S.run(w, 1, nil)
    local d = of(events, "tank_destroyed")
    assert.are.equal(1, #d)
    assert.are.equal(2, d[1].by_slot)
    assert.are.equal(first.id, d[1].bullet)
    assert.are.equal(0, #w.bullets) -- both were consumed
    local sc = of(events, "score")
    assert.are.equal(1, #sc)
    assert.are.equal(2, sc[1].slot)
    assert.are.equal(0, w.prog.players[1].score)
    assert.are.equal(100, w.prog.players[2].score)
    assert.are.equal(0, w.prog.players[1].kills[1])
  end)

  it("two kills in one tick are scored in tank order, whatever the sub-step order", function()
    local w = stage({ players = 2 })
    local a = S.enemy(w, "basic", 1280, 1024, { hold = true }) -- lower id
    local b = S.enemy(w, "armor", 1280, 1600, { hold = true }) -- higher id
    b.hp = 1
    assert.is_true(a.id < b.id)
    -- speed 128 = two sub-steps of 64. B (P2's bullet) is hit in sub-step 1,
    -- A (P1's bullet) only in sub-step 2.
    player_bullet(w, 2, b.x - 80, b.y + 100, "right", 128)
    player_bullet(w, 1, a.x - 140, a.y + 100, "right", 128)
    local events = S.run(w, 1, nil)
    local d = of(events, "tank_destroyed")
    assert.are.same({ b.id, a.id }, { d[1].tank, d[2].tank }) -- sub-step order
    local sc = of(events, "score")
    assert.are.equal(2, #sc)
    -- tank order, not sub-step order
    assert.are.same({ 1, "basic", 100 }, { sc[1].slot, sc[1].archetype, sc[1].points })
    assert.are.same({ 2, "armor", 400 }, { sc[2].slot, sc[2].archetype, sc[2].points })
    assert.are.equal(100, w.prog.players[1].score)
    assert.are.equal(400, w.prog.players[2].score)
  end)

  it("a kill and the killer's death in one tick: the kill is awarded first", function()
    -- P1 at 19,900 with its last life: the 100 points buy an extra life
    -- before the hit takes one, so P1 survives with one life left
    local w = stage({ players = 1, carry = { S.carry(1, 19900) } })
    local p1 = tank(w, 1)
    local hostile = shooter(w)
    local victim = S.enemy(w, "basic", 1280, 1024, { hold = true })
    unshield(w, p1)
    shoot_enemy(w, 1, victim)
    H.add_bullet(w, hostile.id, p1.x - 37, p1.y + 100, "right", 17)
    local events = S.run(w, 1, nil)
    local i_score = index_of(events, "score")
    local i_extra = index_of(events, "extra_life")
    local i_lost = index_of(events, "player_life_lost")
    assert.is_true(i_score < i_extra and i_extra < i_lost)
    local p = w.prog.players[1]
    assert.are.same({ 1, false, 20000, 40000 }, { p.lives, p.out, p.score, p.next_extra })
    assert.is_false(p1.present)
    assert.is_nil(w.outcome)
    assert.is_truthy(p1.respawn_tick) -- the extra life made it a respawn, not game over
  end)

  it("crossing 20,000 grants one life to each player independently", function()
    local w = stage({ players = 2, carry = { S.carry(3, 19900), S.carry(2, 19950) } })
    local a = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local b = S.enemy(w, "basic", 1280, 1600, { hold = true })
    shoot_enemy(w, 1, a)
    shoot_enemy(w, 2, b)
    local events = S.run(w, 1, nil)
    local ex = of(events, "extra_life")
    assert.are.equal(2, #ex)
    assert.are.same({ 1, 4, true }, { ex[1].slot, ex[1].lives, ex[1].granted })
    assert.are.same({ 2, 3, true }, { ex[2].slot, ex[2].lives, ex[2].granted })
    local p1, p2 = w.prog.players[1], w.prog.players[2]
    assert.are.same({ 4, 20000, 40000 }, { p1.lives, p1.score, p1.next_extra })
    assert.are.same({ 3, 20050, 40000 }, { p2.lives, p2.score, p2.next_extra })
    -- a score that does not cross anything grants nothing
    local c = S.enemy(w, "basic", 1280, 2200, { hold = true })
    shoot_enemy(w, 2, c)
    events = S.run(w, 1, nil)
    assert.are.equal(0, #of(events, "extra_life"))
    assert.are.equal(3, w.prog.players[2].lives)
  end)

  it("at max_lives the threshold advances and no life is granted", function()
    local w = stage({ players = 1, carry = { S.carry(TU.max_lives, 19900) } })
    local e = S.enemy(w, "basic", 1280, 1024, { hold = true })
    shoot_enemy(w, 1, e)
    local events = S.run(w, 1, nil)
    local ex = of(events, "extra_life")
    assert.are.equal(1, #ex)
    assert.are.same(
      { false, "max_lives", TU.max_lives },
      { ex[1].granted, ex[1].reason, ex[1].lives }
    )
    local p = w.prog.players[1]
    assert.are.same({ TU.max_lives, 40000 }, { p.lives, p.next_extra })
  end)

  it("one award that crosses several thresholds grants one life per threshold", function()
    -- extra_life_score 150: the 400 points of an Armor kill cross 150 and 300
    local w = stage({ players = 1, tuning = { extra_life_score = 150 } })
    local p = w.prog.players[1]
    assert.are.equal(150, p.next_extra)
    local e = S.enemy(w, "armor", 1280, 1024, { hold = true })
    e.hp = 1
    shoot_enemy(w, 1, e)
    local events = S.run(w, 1, nil)
    local ex = of(events, "extra_life")
    assert.are.equal(2, #ex)
    assert.are.same({ 4, true }, { ex[1].lives, ex[1].granted })
    assert.are.same({ 5, true }, { ex[2].lives, ex[2].granted })
    assert.are.same({ 5, 400, 450 }, { p.lives, p.score, p.next_extra })
  end)

  it("the score caps at 999,999; the lost points disable the tally identity", function()
    local w = stage({ players = 1, carry = { S.carry(3, 999900) } })
    local p = w.prog.players[1]
    assert.are.equal(1000000, p.next_extra)
    local a = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local b = S.enemy(w, "armor", 1280, 1600, { hold = true })
    b.hp = 1
    shoot_enemy(w, 1, a)
    local events = S.run(w, 1, nil)
    assert.are.equal(999999, of(events, "score")[1].total)
    assert.is_true(p.capped)
    assert.are.equal(0, #of(events, "extra_life"))
    shoot_enemy(w, 1, b)
    events = S.run(w, 1, nil)
    assert.are.equal(999999, p.score)
    assert.are.equal(400, of(events, "score")[1].points)
    assert.are.equal(1000000, p.next_extra)
  end)

  it("the tally identity: stage kills times points equals the score gained", function()
    local w = stage({ players = 1, carry = { S.carry(3, 5000, 0, { 7, 2, 1, 0 }, 4) } })
    local p = w.prog.players[1]
    assert.are.same(
      { 5000, 5000, { 7, 2, 1, 0 }, 4 },
      { p.score, p.entry_score, p.kills, p.pickups }
    )
    for i, a in ipairs({ "basic", "fast", "power", "basic" }) do
      local e = S.enemy(w, a, 1280, 600 * (i - 1) + 400, { hold = true })
      shoot_enemy(w, 1, e)
      S.run(w, 1, nil)
    end
    assert.are.same({ 2, 1, 1, 0 }, p.stage_kills)
    assert.are.same({ 9, 3, 2, 0 }, p.kills) -- the campaign totals add up
    assert.are.equal(5000 + 2 * 100 + 200 + 300, p.score)
    local tally = 0
    for i = 1, 4 do
      tally = tally + p.stage_kills[i] * POINTS[i]
    end
    assert.are.equal(tally, p.score - p.entry_score)
  end)

  it("stage_clear carries the scores of the participating slots", function()
    local w = stage({ players = 2, carry = { S.carry(3, 700), S.carry(3, 1200) } })
    w.spawner.next, w.spawner.spawned, w.spawner.destroyed = 21, 20, 20
    w.clear_at = w.tick + 5
    local events = S.run(w, 10, nil)
    local sc = of(events, "stage_clear")
    assert.are.equal(1, #sc)
    assert.are.same({ [1] = 700, [2] = 1200 }, sc[1].score)
    assert.are.equal("victory", w.outcome)
  end)
end)
