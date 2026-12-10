-- G5 lives, respawn, spawn shield, elimination and the defeat reasons
-- (G5_PLAN §5.2, §5.2.1, §10; GAME_DESIGN §10 invariants 4, 4b, 11, 13).
-- Every scenario drives sim.step with InputFrames and hostile bullets and
-- asserts observable outcomes; S.run asserts every invariant on every tick
-- (including the bullet-count transition 4b under rules 2).

local sim = require("src.sim.sim")
local S = require("tests.sim.stage_helpers")
local H = S.H

local TU = H.tuning()
local DELAY = TU.player_respawn_delay
local SHIELD = TU.spawn_shield_ticks

local function fire()
  return { press = true }
end

-- A rules-2 stage with the spawner off and one far, holding enemy that owns
-- every hostile bullet of a scenario (it never moves, fires or draws).
local function stage(opts)
  opts = opts or {}
  opts.rules = 2
  opts.spawner = false
  local w = S.world(opts)
  local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
  return w, shooter
end

-- A hostile bullet that reaches tank t in the next tick's bullet phase.
local function shoot_at(w, shooter, t)
  return H.add_bullet(w, shooter.id, t.x - 37, t.y + 100, "right", 17)
end

local function tank(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- Steps until the player's shield is gone (a hit then counts).
local function unshield(w, t)
  while t.shield > 0 do
    S.run(w, 1, nil)
  end
end

-- One hostile hit in the next tick; returns that tick's events.
local function hit(w, shooter, t)
  shoot_at(w, shooter, t)
  return S.run(w, 1, nil)
end

local function one(events, kind)
  local list = H.of_type(events, kind)
  assert.are.equal(1, #list, kind)
  return list[1]
end

local function bullets_of(w, owner)
  local n = 0
  for _, b in ipairs(w.bullets) do
    if b.owner == owner and b.alive then
      n = n + 1
    end
  end
  return n
end

describe("G5 lives and respawn (rules 2)", function()
  it("starts every participating player with start_lives, shield and level 0", function()
    local w = stage({ players = 2 })
    for slot = 1, 2 do
      local t, p = tank(w, slot), w.prog.players[slot]
      assert.are.same(
        { TU.start_lives, false, SHIELD, 0, true },
        { p.lives, p.out, t.shield, t.level, t.present }
      )
    end
    assert.are.equal(2, w.rules)
    -- a 1P stage has no slot 2 anywhere
    local w1 = stage({ players = 1 })
    assert.is_nil(w1.prog.players[2])
    assert.is_nil(tank(w1, 2))
  end)

  it("three lives are exactly two respawns, each after the 60-tick delay", function()
    local w, shooter = stage({ players = 2 })
    local p1, prog = tank(w, 1), w.prog.players[1]
    unshield(w, p1)
    local respawns = {}
    for life = 1, 2 do
      unshield(w, p1)
      local events = hit(w, shooter, p1)
      local hit_tick = w.tick
      local lost = one(events, "player_life_lost")
      assert.are.same({ 1, TU.start_lives - life, 1 }, { lost.slot, lost.lives, lost.tank })
      assert.are.equal(TU.start_lives - life, prog.lives)
      assert.is_false(p1.present)
      assert.are.equal(hit_tick + DELAY, p1.respawn_tick)
      assert.are.equal(0, #H.of_type(events, "player_eliminated"))
      -- nothing before the delay, the respawn exactly at it
      events = S.run(w, DELAY - 1, nil)
      assert.are.equal(0, #H.of_type(events, "tank_respawn"))
      assert.is_false(p1.present)
      events = S.run(w, 1, nil)
      local r = one(events, "tank_respawn")
      assert.are.same({ 1, hit_tick + DELAY, SHIELD }, { r.tank, r.tick, r.shield })
      assert.are.same({ true, 0, SHIELD }, { p1.present, p1.level, p1.shield })
      respawns[#respawns + 1] = r.tick
    end
    assert.are.equal(2, #respawns)
    -- the third hit is the last life: eliminated, game over in the same tick
    unshield(w, p1)
    local events = hit(w, shooter, p1)
    local lost = one(events, "player_life_lost")
    assert.are.equal(0, lost.lives)
    one(events, "player_eliminated")
    assert.is_false(p1.present)
    assert.is_nil(p1.respawn_tick)
    assert.is_true(prog.out)
    -- player 2 still lives: the stage goes on, and player 1 never returns
    assert.is_nil(w.outcome)
    events = S.run(w, 4 * DELAY, nil)
    assert.are.equal(0, #H.of_type(events, "tank_respawn"))
    assert.is_false(p1.present)
  end)

  it("the last life of the last player is defeat players_out in the same tick", function()
    local w, shooter = stage({ players = 1, carry = { S.carry(1, 4200) } })
    local p1 = tank(w, 1)
    unshield(w, p1)
    local events = hit(w, shooter, p1)
    one(events, "player_eliminated")
    local over = one(events, "game_over")
    assert.are.same({ 1, 1, "players_out" }, { over.stage, over.players, over.reason })
    assert.are.same({ [1] = 4200 }, over.score)
    assert.are.equal("defeat", w.outcome)
    assert.are.equal(w.tick, w.outcome_tick)
    assert.is_true(w.hq.alive)
    -- frozen afterwards; no respawn, no spawn
    local t = w.tick
    assert.are.same({}, S.run(w, 2 * DELAY, nil))
    assert.are.equal(t + 2 * DELAY, w.tick)
    assert.is_false(p1.present)
  end)

  it("no enemy is placed in the tick every player is out (the stage is terminal)", function()
    local w, shooter = stage({ players = 1, carry = { S.carry(1) } })
    local p1 = tank(w, 1)
    unshield(w, p1)
    -- a marker that would place its enemy in exactly the tick of the last hit
    local sp = w.spawner
    local point = sp.points[2]
    sp.marker = {
      roster = sp.next,
      archetype = sp.roster[sp.next],
      point = 2,
      x = point.x,
      y = point.y,
      left = 1,
      deferred = false,
    }
    sp.next = sp.next + 1
    local spawned = sp.spawned
    local events = hit(w, shooter, p1)
    one(events, "game_over")
    assert.are.equal(0, #H.of_type(events, "tank_spawn"))
    assert.are.equal(spawned, sp.spawned)
    assert.is_table(sp.marker)
  end)

  it("the HQ reason wins a same-tick tie with the last player's elimination", function()
    local w, shooter = stage({ players = 1, carry = { S.carry(1) } })
    H.fill(w, 24, 46, 27, 47, "empty") -- open the enclosure above the HQ
    local p1 = tank(w, 1)
    unshield(w, p1)
    H.add_bullet(w, shooter.id, 1536 + 100, 3072 - 37, "down", 17) -- reaches the HQ
    shoot_at(w, shooter, p1) -- and the last life, in the same tick
    local events = S.run(w, 1, nil)
    one(events, "hq_destroyed")
    one(events, "player_eliminated")
    local over = one(events, "game_over")
    assert.are.equal("hq_destroyed", over.reason)
    assert.are.equal("defeat", w.outcome)
  end)

  it("defeat by players_out beats the pending victory, also on the deadline tick", function()
    for _, early in ipairs({ true, false }) do
      local w, shooter = stage({ players = 1, carry = { S.carry(1) } })
      local p1 = tank(w, 1)
      unshield(w, p1)
      -- an enemy bullet of an enemy that is about to be spent kills the player
      local b = shoot_at(w, shooter, p1)
      assert.are.equal(3, b.owner)
      -- the roster is spent: a victory is armed (spawner_spec's synthetic state)
      w.spawner.next, w.spawner.spawned, w.spawner.destroyed = 21, 20, 20
      for i = #w.tanks, 1, -1 do
        if w.tanks[i].kind == "enemy" then
          table.remove(w.tanks, i)
        end
      end
      w.clear_at = w.tick + (early and 100 or 1)
      local events = S.run(w, 130, nil)
      assert.are.equal(1, #H.of_type(events, "game_over"))
      assert.are.equal(0, #H.of_type(events, "stage_clear"))
      assert.are.equal("defeat", w.outcome)
      assert.are.equal(0, #H.of_type(events, "tank_respawn"))
    end
  end)

  it("2P continues while one player lives; an eliminated player stays out for good", function()
    local w, shooter = stage({ players = 2, carry = { S.carry(1), S.carry(2) } })
    local p1, p2 = tank(w, 1), tank(w, 2)
    unshield(w, p1)
    local events = hit(w, shooter, p1)
    one(events, "player_eliminated")
    assert.are.equal(0, #H.of_type(events, "game_over"))
    assert.is_nil(w.outcome)
    assert.is_true(w.prog.players[1].out)
    -- P1's inputs are ignored from now on; P2 plays on; no respawn for P1
    local moved_from = p2.x
    events = S.run(w, 5 * DELAY, H.frame({ dir = "right", press = true }, "right"))
    assert.are.equal(0, #H.of_type(events, "tank_respawn"))
    assert.is_false(p1.present)
    assert.is_nil(p1.respawn_tick)
    assert.is_true(p2.x > moved_from)
    assert.is_nil(w.outcome)
    -- P2's last tank falls: now the stage is lost, players_out, in that tick
    events = hit(w, shooter, p2)
    assert.are.equal(1, one(events, "player_life_lost").lives)
    assert.is_nil(w.outcome)
    S.run(w, DELAY, nil) -- respawn
    unshield(w, p2)
    events = hit(w, shooter, p2)
    one(events, "player_eliminated")
    local over = one(events, "game_over")
    assert.are.equal("players_out", over.reason)
    assert.are.same({ [1] = 0, [2] = 0 }, over.score)
  end)

  it("a carry with an out player builds no tank for that slot", function()
    local w = stage({ players = 2, carry = { S.carry(0), S.carry(3, 700, 2) } })
    assert.is_nil(tank(w, 1))
    assert.are.equal(2, tank(w, 2).id) -- a player's id is its slot
    assert.are.equal(2, tank(w, 2).level)
    local p1 = w.prog.players[1]
    assert.are.same({ 0, true, 0 }, { p1.lives, p1.out, p1.score })
    assert.is_false(w.prog.players[2].out)
    local events =
      S.run(w, 4 * DELAY, H.frame({ dir = "right", press = true }, { dir = "up", press = true }))
    assert.are.equal(0, #H.of_type(events, "tank_respawn"))
    assert.is_nil(tank(w, 1))
    local shots = H.of_type(events, "shot")
    assert.is_true(#shots > 0)
    for _, e in ipairs(shots) do
      assert.are.equal(2, e.tank)
    end
    assert.is_nil(w.outcome)
  end)

  it("a hit resets the level at once; the carry sees it before the respawn", function()
    local w, shooter = stage({ players = 1, carry = { S.carry(3, 0, 3) } })
    local p1 = tank(w, 1)
    assert.are.equal(3, p1.level)
    unshield(w, p1)
    assert.are.equal(3, p1.level)
    hit(w, shooter, p1)
    assert.are.equal(0, p1.level) -- in the hit tick itself, while absent
    assert.is_false(p1.present)
    S.run(w, DELAY, nil)
    assert.are.equal(0, p1.level)
  end)

  it(
    "the respawn is deferred while its box is occupied: one respawn_blocked, then placed",
    function()
      local w, shooter = stage({ players = 1 })
      local p1 = tank(w, 1)
      unshield(w, p1)
      hit(w, shooter, p1)
      local hit_tick = w.tick
      -- an enemy driving left across the spawn box (x 1024..1280)
      S.enemy(w, "basic", 1100, 3072, { dir = "left" })
      local events = S.run(w, 200, nil)
      local blocked = H.of_type(events, "respawn_blocked")
      assert.are.equal(1, #blocked)
      assert.are.equal(hit_tick + DELAY, blocked[1].tick)
      local r = one(events, "tank_respawn")
      -- free once the enemy's box (x, x + 256) clears x = 1024, i.e. x <= 768
      assert.are.equal(hit_tick + math.ceil((1100 - 768) / TU.enemy_speed[1]), r.tick)
      assert.are.equal(SHIELD, r.shield)
      assert.are.equal(math.max(0, SHIELD - (w.tick - r.tick)), p1.shield) -- counting from R
      assert.is_true(p1.present)
    end
  )
end)

describe("G5 spawn shield (rules 2)", function()
  it("stage start: absorbed on ticks 1..180, a hit counts from tick 181", function()
    local w, shooter = stage({ players = 1 })
    local p1, prog = tank(w, 1), w.prog.players[1]
    local expired = {}
    for tick = 1, SHIELD + 1 do
      -- the three boundary ticks and the first tick; the others idle
      if tick == 1 or tick >= SHIELD - 1 then
        local events = hit(w, shooter, p1)
        local th = one(events, "tank_hit")
        if tick <= SHIELD then
          assert.are.same({ false, true }, { th.friendly, th.shielded }, "tick " .. tick)
          assert.are.equal(0, p1.hits)
          assert.is_true(p1.present)
          assert.are.equal(TU.start_lives, prog.lives)
          assert.are.equal(0, #w.bullets) -- consumed, not passed through
          assert.are.equal(0, #H.of_type(events, "player_life_lost"))
        else
          assert.are.same({ false, false }, { th.friendly, th.shielded })
          assert.are.equal(1, p1.hits)
          assert.is_false(p1.present)
          assert.are.equal(TU.start_lives - 1, prog.lives)
        end
        for _, e in ipairs(H.of_type(events, "effect_expired")) do
          expired[#expired + 1] = { e.tick, e.effect, e.slot }
        end
      else
        S.run(w, 1, nil)
      end
    end
    assert.are.same({ { SHIELD, "shield", 1 } }, expired)
  end)

  it("after a respawn at tick R: absorbed on R+1..R+180, a hit counts at R+181", function()
    local w, shooter = stage({ players = 1 })
    local p1 = tank(w, 1)
    unshield(w, p1)
    hit(w, shooter, p1)
    local events = S.run(w, DELAY, nil)
    local r = one(events, "tank_respawn")
    assert.are.equal(SHIELD, p1.shield)
    S.run(w, SHIELD - 3, nil) -- tick R + 177
    assert.are.equal(r.tick + SHIELD - 3, w.tick)
    local seen = {}
    for k = SHIELD - 2, SHIELD + 1 do -- R+178 .. R+181
      events = hit(w, shooter, p1)
      assert.are.equal(r.tick + k, w.tick)
      local th = one(events, "tank_hit")
      seen[#seen + 1] = th.shielded
      for _, e in ipairs(H.of_type(events, "effect_expired")) do
        assert.are.same({ r.tick + SHIELD, "shield", 1 }, { e.tick, e.effect, e.slot })
      end
    end
    assert.are.same({ true, true, true, false }, seen)
    assert.is_false(p1.present) -- the R+181 hit took the second life
    assert.are.equal(1, w.prog.players[1].lives)
  end)

  it("a partner's bullet is still a friendly hit on a shielded player (G4 behaviour)", function()
    local w = stage({ players = 2 })
    local p1 = tank(w, 1)
    assert.are.equal(SHIELD, p1.shield)
    -- P2's bullet reaching P1
    H.add_bullet(w, 2, p1.x - 37, p1.y + 100, "right", 17)
    local events = S.run(w, 1, nil)
    local th = one(events, "tank_hit")
    assert.are.same({ true, false }, { th.friendly, th.shielded })
    assert.are.equal(0, p1.hits)
    assert.is_true(p1.present)
  end)
end)

-- The §5.2.1 table: bullets belong to the slot and outlive the life; the
-- fire limit is the current life's, validated at the muzzle (F1).
describe("G5 bullets across a player's death (C4, F1)", function()
  local SLOW = { bullet_speed_normal = 8, bullet_speed_fast = 8 }

  -- A level `level` player fires at `fires` (ticks), is hit at `hit_tick`
  -- (a hostile bullet in that tick's phase 5), respawns, then presses fire
  -- every tick. Returns the world, the hit tick, the respawn event and the
  -- per-tick record { tick, count, shot } of the new life.
  local function scenario(level, fires, hit_tick, carry_lives)
    local w, shooter = stage({
      players = 1,
      carry = { S.carry(carry_lives or 3, 0, level) },
      tuning = SLOW,
    })
    local p1 = tank(w, 1)
    local fire_at = {}
    for _, tk in ipairs(fires) do
      fire_at[tk] = true
    end
    S.run(w, hit_tick - 1, function(tick)
      return H.frame(fire_at[tick] and fire() or nil)
    end)
    shoot_at(w, shooter, p1) -- reaches the player in phase 5 of hit_tick
    local events = S.run(w, 1, H.frame(fire_at[hit_tick] and fire() or nil))
    assert.are.equal(hit_tick, w.tick)
    one(events, "player_life_lost")
    return w, p1, bullets_of(w, 1)
  end

  local function new_life_log(w, p1)
    -- respawn
    local events = S.run(w, DELAY, nil)
    local r = one(events, "tank_respawn")
    assert.are.equal(0, p1.level)
    local log = {}
    for _ = 1, 700 do
      local before = bullets_of(w, 1)
      local ev = S.run(w, 1, H.frame(fire()))
      log[#log + 1] = {
        tick = w.tick,
        before = before,
        after = bullets_of(w, 1),
        shot = #H.of_type(ev, "shot"),
      }
      if log[#log].shot > 0 then
        break
      end
    end
    return r, log
  end

  -- Asserts the new life fired only at the first tick its slot's live
  -- bullets were below the level-0 limit.
  local function assert_fires_when_drained(log, limit)
    local fired = log[#log]
    assert.are.equal(1, fired.shot)
    for i = 1, #log - 1 do
      assert.are.equal(0, log[i].shot, "fired at tick " .. log[i].tick)
      assert.is_true(log[i].before >= limit, "refused below the limit at " .. log[i].tick)
    end
    -- the first tick whose muzzle phase saw a count below the limit
    assert.is_true(fired.before < limit)
  end

  it("F1: fires at level 3 and dies in the same tick: level 0 with 2 bullets, all legal", function()
    -- bullet A at tick 1, then, in tick 200, B leaves the muzzle (phase 4:
    -- count 1 < limit 2) and the hostile bullet hits in phase 5
    local w, p1, alive = scenario(3, { 1, 200 }, 200)
    assert.are.equal(2, alive)
    assert.are.equal(0, p1.level)
    assert.is_false(p1.present)
    for _, b in ipairs(w.bullets) do
      assert.are.equal(TU.bullet_limit[4], b.cap) -- the limit of level 3 at the muzzle
      assert.are.equal(1, b.owner)
    end
    assert.are.equal(0, #sim.violations(w)) -- legal: no end-of-tick level comparison
    local r, log = new_life_log(w, p1)
    assert.are.equal(SHIELD, r.shield)
    -- count 2 then 1 (both >= the level-0 limit 1): no shot; fires at 0
    local saw = {}
    for _, e in ipairs(log) do
      saw[e.before] = true
    end
    assert.is_true(saw[2] and saw[1] and saw[0])
    assert_fires_when_drained(log, TU.bullet_limit[1])
    assert.are.equal(0, log[#log].before)
  end)

  it("died at level 3 with 2 bullets in flight: no fire until both are gone", function()
    local w, p1, alive = scenario(3, { 1, 5 }, 200)
    assert.are.equal(2, alive)
    local _, log = new_life_log(w, p1)
    assert_fires_when_drained(log, 1)
    assert.are.equal(0, log[#log].before)
  end)

  it("died at level 3 with 1 bullet in flight: no fire until it ends", function()
    local w, p1, alive = scenario(3, { 1 }, 200)
    assert.are.equal(1, alive)
    local _, log = new_life_log(w, p1)
    assert_fires_when_drained(log, 1)
    assert.are.equal(0, log[#log].before)
    assert.is_true(#log > 100) -- the bullet was still flying well after the respawn
  end)

  it("died at level 0 with 1 bullet in flight: no fire until it ends", function()
    local w, p1, alive = scenario(0, { 1 }, 200)
    assert.are.equal(1, alive)
    local _, log = new_life_log(w, p1)
    assert_fires_when_drained(log, 1)
    assert.are.equal(0, log[#log].before)
  end)

  it("the bullets of an eliminated player keep flying and keep their owner", function()
    local w, p1 = scenario(0, { 1 }, 200, 1) -- last life
    assert.is_true(w.prog.players[1].out)
    assert.are.equal(1, bullets_of(w, 1))
    assert.are.equal("defeat", w.outcome) -- the world froze at the outcome
    assert.is_false(p1.present)
  end)

  it("rules 1 keeps the exact old check: more bullets than the limit now is a violation", function()
    local w = S.world({ spawner = false, players = 1 }) -- rules 1, level 0
    assert.are.equal(0, #sim.violations(w))
    H.add_bullet(w, 1, 100, 100, "up", 1)
    H.add_bullet(w, 1, 200, 100, "up", 1)
    local v = sim.violations(w)
    assert.are.equal(1, #v)
    assert.matches("2 active bullets, limit 1", v[1])
  end)

  it("rules 2 flags a count above the cap of the newest bullet (a firing bug)", function()
    local w = stage({ players = 1 })
    local b1 = H.add_bullet(w, 1, 100, 100, "up", 1)
    local b2 = H.add_bullet(w, 1, 200, 100, "up", 1)
    b1.cap, b2.cap = 1, 1
    local v = sim.violations(w)
    assert.are.equal(1, #v)
    assert.matches("2 active bullets, cap 1", v[1])
    b2.cap = 2 -- a level-3 firing: legal
    assert.are.equal(0, #sim.violations(w))
  end)

  it("4b: a count that rises without a shot is reported", function()
    local w = stage({ players = 1 })
    local world = require("src.sim.world")
    local before = world.bullet_counts(w)
    H.add_bullet(w, 1, 100, 100, "up", 1)
    assert.are.equal(1, #world.bullet_rise_violations(w, before, {}))
    assert.are.equal(0, #world.bullet_rise_violations(w, before, { { type = "shot", tank = 1 } }))
  end)
end)
