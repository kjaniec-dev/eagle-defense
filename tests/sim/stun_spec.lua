-- The friendly-fire stun of rules 3 (G6_PLAN §5, §17.5, owner decisions D1-D10
-- and clarification C4). Every scenario drives sim.step with InputFrames and
-- asserts observable outcomes; S.run asserts invariants 3-14 on every tick
-- (14b, a stunned tank neither moves, turns nor fires, included).
--
-- Notation: T is the tick in which a friendly bullet hits (phase 5); the stun
-- applies in phase 6.5 of T; the victim is stunned for exactly the ticks
-- T+1 .. T+D (D = stun_ticks); its own actions of tick T are unaffected.

local S = require("tests.sim.stage_helpers")
local H = S.H
local sim = require("src.sim.sim")
local stun = require("src.sim.stun")
local campaign = require("src.sim.campaign")
local tuning = require("src.sim.tuning")

local D = tuning.load().values.stun_ticks

-- A 2P stage on rules `rules` (default 3), no spawner; both players unshielded
-- unless opts.shielded (the spawn shield of a fresh stage is kept).
local function duel(opts)
  opts = opts or {}
  local w = S.world({
    rules = opts.rules or 3,
    players = 2,
    spawner = false,
    player_level = opts.player_level,
    carry = opts.carry,
    tuning = opts.tuning,
    rows = opts.rows,
  })
  local p1, p2 = S.player(w, 1), S.player(w, 2)
  if not opts.shielded then
    p1.shield, p2.shield = 0, 0
  end
  return w, p1, p2
end

-- A player bullet of `from` that reaches `target` from the left in the next
-- tick (dy: offset of the bullet's row inside the tank box).
local function shoot(w, from, target, dy)
  return S.player_bullet(w, from, target.x - 37, target.y + (dy or 100), "right", 17)
end

local function of_type(events, kind)
  return H.of_type(events, kind)
end

local function one(events, kind)
  local list = of_type(events, kind)
  assert.are.equal(1, #list, kind .. " events")
  return list[1]
end

local IDLE = H.frame(nil, nil)

-- Steps n idle ticks.
local function idle(w, n)
  return S.run(w, n, IDLE)
end

-- A hostile shooter parked out of the way (never fires on its own).
local function parked_enemy(w)
  return S.enemy(w, "basic", 1500, 128, { hold = true, facing = "down" })
end

local function pos(t)
  return { t.x, t.y, t.facing }
end

describe("friendly fire stuns the partner (rules 3)", function()
  it("starts on the next tick and lasts exactly D ticks, with the events in order", function()
    local w, p1, p2 = duel()
    shoot(w, 1, p2)
    local y0 = p2.y
    -- tick T: the victim's own action is unaffected (it moves up)
    local ev = S.run(w, 1, H.frame(nil, "up"))
    assert.are.equal(y0 - w.tuning.player_speed, p2.y)
    assert.are.equal(D, p2.stun)
    assert.is_false(p2.stun_pending)
    local hit, st = one(ev, "tank_hit"), one(ev, "player_stunned")
    assert.is_true(hit.friendly)
    assert.is_false(hit.shielded)
    assert.are.same(
      { 2, 2, 1, 1, D, false, p2.x, p2.y },
      { st.tank, st.slot, st.by, st.by_slot, st.ticks, st.refreshed, st.x, st.y }
    )
    assert.are.equal(w.tick, st.tick)
    local order = {}
    for _, e in ipairs(ev) do
      order[#order + 1] = e.type
    end
    assert.are.same({ "tank_hit", "player_stunned" }, order)
    assert.is_nil(p1.stun_by)
    assert.is_nil(p2.stun_by)

    -- ticks T+1 .. T+D: held direction and fire presses change nothing
    local frozen = pos(p2)
    local bullets_before = #w.bullets
    for k = 1, D do
      local events = S.run(w, 1, H.frame(nil, { dir = "left", fire = true, press = true }))
      assert.are.same(frozen, pos(p2), "tick T+" .. k)
      assert.are.equal(D - k, p2.stun, "tick T+" .. k)
      assert.are.equal(0, #of_type(events, "shot"), "tick T+" .. k)
      if k == D then
        local exp = one(events, "effect_expired")
        assert.are.same({ "stun", 2 }, { exp.effect, exp.slot })
      else
        assert.are.equal(0, #of_type(events, "effect_expired"), "tick T+" .. k)
      end
    end
    assert.are.equal(bullets_before, #w.bullets)

    -- tick T+D+1: free again; the held direction moves it and turns it
    S.run(w, 1, H.frame(nil, "left"))
    assert.are.equal(frozen[1] - w.tuning.player_speed, p2.x)
    assert.are.equal("left", p2.facing)
  end)

  it("pins D-1, D and D+1 for both the movement and the firing boundary", function()
    local w, _, p2 = duel()
    shoot(w, 1, p2)
    idle(w, 1) -- tick T
    idle(w, D - 1) -- T+1 .. T+D-1: still stunned
    assert.are.equal(1, p2.stun)
    local x = p2.x
    S.run(w, 1, H.frame(nil, { dir = "right", press = true })) -- T+D: the last stunned tick
    assert.are.equal(0, p2.stun)
    assert.are.equal(x, p2.x)
    assert.are.equal(0, #w.bullets)
    S.run(w, 1, H.frame(nil, { dir = "right", press = true })) -- T+D+1: moves and fires
    assert.are.equal(x + w.tuning.player_speed, p2.x)
    assert.are.equal(1, #w.bullets)
  end)

  it(
    "loses a fire press during the stun and does not auto-repeat a held fire afterwards",
    function()
      local w, _, p2 = duel()
      shoot(w, 1, p2)
      idle(w, 1)
      for _ = 1, D - 1 do
        S.run(w, 1, H.frame(nil, { fire = true, press = true }))
      end
      -- the press of the last stunned tick is lost too, and nothing was buffered
      local ev = S.run(w, 1, H.frame(nil, { fire = true, press = true }))
      assert.are.equal(0, #of_type(ev, "shot"))
      -- fire only HELD (no new press) after the stun: still no shot
      ev = S.run(w, 5, H.frame(nil, { fire = true }))
      assert.are.equal(0, #of_type(ev, "shot"))
      -- a fresh press shoots
      ev = S.run(w, 1, H.frame(nil, { fire = true, press = true }))
      assert.are.equal(1, #of_type(ev, "shot"))
      assert.are.equal(2, of_type(ev, "shot")[1].tank)
    end
  )

  it("does not turn the tank in place and does not snap it", function()
    local w, _, p2 = duel()
    p2.x = p2.x + 5 -- off the snap grid: a normal move would snap it first
    shoot(w, 1, p2)
    idle(w, 1)
    local frozen = pos(p2)
    for _, dir in ipairs({ "left", "down", "right", "up" }) do
      S.run(w, 30, H.frame(nil, dir))
      assert.are.same(frozen, pos(p2))
    end
  end)

  it("keeps lives, score, level, hits, kills and pickups; the victim stays a body", function()
    local w, p1, p2 = duel({ player_level = 2 })
    local before = {}
    for slot = 1, 2 do
      local p = w.prog.players[slot]
      before[slot] = { p.lives, p.score, p.kills[1], p.pickups, S.player(w, slot).level }
    end
    shoot(w, 1, p2)
    idle(w, D + 5)
    for slot = 1, 2 do
      local p = w.prog.players[slot]
      assert.are.same(
        before[slot],
        { p.lives, p.score, p.kills[1], p.pickups, S.player(w, slot).level }
      )
    end
    assert.are.equal(0, p2.hits)
    assert.is_true(p2.present)
    assert.are.equal(w.prog.players[1].lives, w.prog.players[2].lives)
    assert.is_not_nil(p1)
  end)

  it("a stunned tank stays a collision body: the partner stops against it", function()
    local w, p1, p2 = duel()
    p1.x, p1.y, p1.facing = 1400, 1024, "right"
    p2.x, p2.y = 2048, 1024
    shoot(w, 1, p2)
    idle(w, 1)
    assert.is_true(p2.stun > 100)
    S.run(w, 90, H.frame("right", nil)) -- 90 * 7 u would carry P1 well past P2's box
    assert.are.equal(2048 - 256, p1.x) -- clamped to contact
    assert.is_true(p2.present)
  end)

  it("works end to end: P1 shoots P2 across the field", function()
    local w, p1, p2 = duel()
    p1.x, p1.y, p1.facing = 256, 1024, "right"
    p2.x, p2.y, p2.facing = 2048, 1024, "up"
    local stunned_at
    local ticks = S.run(w, 1, H.frame({ press = true }, nil))
    assert.are.equal(1, #of_type(ticks, "shot"))
    for _ = 1, 140 do
      local ev = S.run(w, 1, IDLE)
      if #of_type(ev, "player_stunned") == 1 then
        stunned_at = stunned_at or w.tick
      end
    end
    assert.is_truthy(stunned_at)
    assert.is_true(stunned_at > 60) -- the bullet needed time to cross the field
    assert.are.equal(0, p1.stun)
    assert.is_true(w.prog.players[2].lives == w.tuning.start_lives)
  end)
end)

describe("repeated friendly hits refresh the stun and never stack", function()
  local cases = { 1, D - 1, D, D + 1 }
  for _, k in ipairs(cases) do
    it(("a second hit at T+%d"):format(k), function()
      local w, _, p2 = duel()
      shoot(w, 1, p2)
      idle(w, 1) -- tick T
      idle(w, k - 1) -- ticks T+1 .. T+k-1
      local x0 = p2.x
      shoot(w, 1, p2)
      local ev = S.run(w, 1, H.frame(nil, "right")) -- tick T+k
      local st = one(ev, "player_stunned")
      assert.are.equal(D, p2.stun) -- a full refresh, never 2 * D
      assert.are.equal(k <= D - 1, st.refreshed)
      if k <= D - 1 then
        assert.are.equal(0, #of_type(ev, "effect_expired"))
        assert.are.equal(x0, p2.x)
      elseif k == D then
        -- the last stunned tick: the old stun expires, the new one follows at
        -- once, and the world never shows a gap
        local types = {}
        for _, e in ipairs(ev) do
          types[#types + 1] = e.type
        end
        assert.are.same({ "tank_hit", "effect_expired", "player_stunned" }, types)
        assert.are.equal(x0, p2.x)
      else
        -- T+D+1: the stun was over, the tank acted normally in this tick
        assert.are.equal(0, #of_type(ev, "effect_expired"))
        assert.are.equal(x0 + w.tuning.player_speed, p2.x)
      end
      -- exactly D more stunned ticks from the latest hit
      local frozen = pos(p2)
      for i = 1, D do
        S.run(w, 1, H.frame(nil, "left"))
        assert.are.same(frozen, pos(p2), "tick " .. i)
      end
      assert.are.equal(0, p2.stun)
      S.run(w, 1, H.frame(nil, "left"))
      assert.are_not.equal(frozen[1], p2.x)
    end)
  end

  it("two friendly bullets in one sub-step give one stun and one event", function()
    local w, _, p2 = duel()
    shoot(w, 1, p2, 30)
    shoot(w, 1, p2, 150)
    local ev = S.run(w, 1, IDLE)
    assert.are.equal(1, #of_type(ev, "tank_hit")) -- one effective hit per sub-step
    assert.are.equal(1, #of_type(ev, "player_stunned"))
    assert.are.equal(D, p2.stun)
  end)

  it("attributes the stun to the first effective impact of the tick across sub-steps", function()
    local w, _, p2 = duel()
    -- a fast bullet forces two sub-steps (ceil(100 / 64)); two friendly bullets
    -- reach the victim in different sub-steps of the same tick
    local first = shoot(w, 1, p2, 30)
    local second = S.player_bullet(w, 1, p2.x - 45, p2.y + 150, "right", 17)
    S.player_bullet(w, 1, 0, 3200, "up", 100) -- (a far bullet only to set n = 2)
    local ev = S.run(w, 1, IDLE)
    local hits = of_type(ev, "tank_hit")
    assert.are.equal(2, #hits)
    assert.are.equal(first.id, hits[1].bullet)
    assert.are.equal(second.id, hits[2].bullet)
    local st = one(ev, "player_stunned")
    assert.are.same({ 1, 1 }, { st.by, st.by_slot })
    assert.are.equal(D, p2.stun)
  end)

  it("a mutual stun is symmetric and reports one event per player in slot order", function()
    local w, p1, p2 = duel()
    shoot(w, 1, p2)
    S.player_bullet(w, 2, p1.x + 256 + 5, p1.y + 100, "left", 17)
    local ev = S.run(w, 1, IDLE)
    local list = of_type(ev, "player_stunned")
    assert.are.equal(2, #list)
    assert.are.same({ 1, 2 }, { list[1].slot, list[2].slot })
    assert.are.same({ 2, 1 }, { list[1].by_slot, list[2].by_slot })
    assert.are.same({ D, D }, { p1.stun, p2.stun })
    idle(w, D)
    assert.are.same({ 0, 0 }, { p1.stun, p2.stun })
  end)

  it("a mutual muzzle stun does not depend on tank order", function()
    for _, swap in ipairs({ false, true }) do
      local w, p1, p2 = duel()
      p1.x, p1.y, p1.facing = 1024, 1024, "right"
      p2.x, p2.y, p2.facing = 1280, 1024, "left"
      if swap then -- the same fight with the roles of the two slots exchanged
        p1.x, p1.facing, p2.x, p2.facing = 1280, "left", 1024, "right"
      end
      local ev = S.run(w, 1, H.frame({ press = true }, { press = true }))
      assert.are.equal(2, #of_type(ev, "shot"), "both fire in the hit tick")
      assert.are.equal(2, #of_type(ev, "player_stunned"))
      assert.are.same({ D, D }, { p1.stun, p2.stun })
    end
  end)

  it("a muzzle impact stuns the partner on the next tick like a flying bullet", function()
    local w, p1, p2 = duel()
    p1.x, p1.y, p1.facing = 1024, 1024, "right"
    p2.x, p2.y, p2.facing = 1280, 1024, "up"
    local ev = S.run(w, 1, H.frame({ press = true }, { dir = "down" }))
    assert.are.equal(1, #of_type(ev, "player_stunned"))
    assert.are.equal(D, p2.stun)
    assert.are.equal(1024 + w.tuning.player_speed, p2.y) -- its own move in tick T happened
    local frozen = pos(p2)
    S.run(w, 10, H.frame(nil, "down"))
    assert.are.same(frozen, pos(p2))
  end)
end)

describe("shields block the friendly stun (spawn protection and Helmet)", function()
  it("a fresh spawn shield absorbs the friendly bullet: no stun, tank_hit shielded", function()
    local w, _, p2 = duel({ shielded = true })
    assert.are.equal(180, p2.shield)
    shoot(w, 1, p2)
    local ev = S.run(w, 1, IDLE)
    local hit = one(ev, "tank_hit")
    assert.is_true(hit.friendly)
    assert.is_true(hit.shielded)
    assert.are.equal(0, #of_type(ev, "player_stunned"))
    assert.are.equal(0, p2.stun)
    local x = p2.x
    S.run(w, 1, H.frame(nil, "right"))
    assert.are_not.equal(x, p2.x) -- free to move at once
  end)

  it("the shield value at the impact decides: 1 blocks, 0 does not", function()
    local w, _, p2 = duel()
    p2.shield = 1
    shoot(w, 1, p2)
    local ev = S.run(w, 1, IDLE)
    assert.is_true(one(ev, "tank_hit").shielded)
    assert.are.equal(0, p2.stun)
    assert.are.equal(0, p2.shield) -- the timer ran after the impact
    shoot(w, 1, p2)
    ev = S.run(w, 1, IDLE)
    assert.is_false(one(ev, "tank_hit").shielded)
    assert.are.equal(D, p2.stun)
  end)

  it("a Helmet protects for its full duration and does not refresh a running stun", function()
    local w, _, p2 = duel()
    shoot(w, 1, p2)
    idle(w, 1) -- stunned, D left
    idle(w, 9)
    assert.are.equal(D - 9, p2.stun)
    -- the stunned player collects a Helmet (a positional pickup is allowed)
    w.prog.powerup = { id = 1, kind = "helmet", x = p2.x, y = p2.y }
    w.prog.next_powerup_id = 2
    local ev = idle(w, 1)
    assert.are.equal(2, one(ev, "powerup_taken").slot)
    assert.is_true(p2.shield > 500)
    assert.are.equal(D - 10, p2.stun) -- the stun keeps counting, the Helmet does not cure it
    shoot(w, 1, p2)
    ev = idle(w, 1)
    assert.is_true(one(ev, "tank_hit").shielded)
    assert.are.equal(0, #of_type(ev, "player_stunned"))
    assert.are.equal(D - 11, p2.stun) -- no refresh through a shield
  end)

  it("a stunned player can still collect a pickup and the effect applies", function()
    local w, _, p2 = duel()
    shoot(w, 1, p2)
    idle(w, 1)
    w.prog.powerup = { id = 1, kind = "star", x = p2.x, y = p2.y }
    w.prog.next_powerup_id = 2
    local score = w.prog.players[2].score
    local ev = idle(w, 1)
    assert.are.equal(2, one(ev, "powerup_taken").slot)
    assert.are.equal(1, p2.level)
    assert.are.equal(score + 500, w.prog.players[2].score)
    assert.are.equal(D - 1, p2.stun)
  end)
end)

describe("rules 1 and 2 keep the G1 friendly hit: no effect", function()
  for _, rules in ipairs({ 1, 2 }) do
    it(("rules %d: consumed, reported, nothing else"):format(rules), function()
      local w, _, p2 = duel({ rules = rules })
      shoot(w, 1, p2)
      local ev = S.run(w, 1, H.frame(nil, "up"))
      local hit = one(ev, "tank_hit")
      assert.is_true(hit.friendly)
      assert.are.equal(0, #of_type(ev, "player_stunned"))
      assert.are.equal(0, p2.stun)
      assert.is_false(p2.stun_pending)
      local y = p2.y
      local shots = S.run(w, 3, H.frame(nil, { dir = "up", press = true }))
      assert.are.equal(y - 3 * w.tuning.player_speed, p2.y)
      assert.are.equal(1, #of_type(shots, "shot"))
      assert.are.equal(0, #of_type(shots, "effect_expired"))
    end)
  end

  it("rules 2 keeps shielded = false for a friendly hit on a shielded player (G5)", function()
    local w, _, p2 = duel({ rules = 2, shielded = true })
    shoot(w, 1, p2)
    local hit = one(S.run(w, 1, IDLE), "tank_hit")
    assert.is_true(hit.friendly)
    assert.is_false(hit.shielded)
  end)

  it("a rules-2 world never hashes a stun field and never reads stun_ticks", function()
    local w2 = duel({ rules = 2 })
    local before = sim.hash(w2)
    S.player(w2, 2).stun = 77 -- state a rules-2 world can never reach: the guard ignores it
    assert.are.equal(before, sim.hash(w2))
    local w3 = duel({ rules = 3 })
    local h3 = sim.hash(w3)
    S.player(w3, 2).stun = 77
    assert.are_not.equal(h3, sim.hash(w3))
  end)
end)

describe("precedence between a friendly and a hostile bullet (G1 clarification 4)", function()
  local function hostile(w, e, target, dx, dy, speed)
    return H.add_bullet(w, e.id, target.x - dx, target.y + dy, "right", speed or 17)
  end

  for _, friendly_first in ipairs({ true, false }) do
    it(
      ("same sub-step, friendly %s: the hostile hit counts, no stun"):format(
        friendly_first and "first" or "second"
      ),
      function()
        local w, _, p2 = duel()
        local e = parked_enemy(w)
        if friendly_first then
          shoot(w, 1, p2, 30)
          hostile(w, e, p2, 37, 170)
        else
          hostile(w, e, p2, 37, 170)
          shoot(w, 1, p2, 30)
        end
        local ev = S.run(w, 1, IDLE)
        local hits = of_type(ev, "tank_hit")
        assert.are.equal(1, #hits) -- the friendly bullet is consumed silently
        assert.is_false(hits[1].friendly)
        assert.are.equal(0, #of_type(ev, "player_stunned"))
        assert.are.equal(w.tuning.start_lives - 1, w.prog.players[2].lives)
        assert.are.equal(0, p2.stun)
        assert.is_false(p2.present)
      end
    )
  end

  it(
    "friendly in sub-step 1, hostile in sub-step 2 of the same tick: life lost, no stun",
    function()
      local w, _, p2 = duel()
      local e = parked_enemy(w)
      shoot(w, 1, p2, 30)
      hostile(w, e, p2, 92, 170, 100) -- speed 100: two sub-steps, reaches in the second
      local ev = S.run(w, 1, IDLE)
      local hits = of_type(ev, "tank_hit")
      assert.are.equal(2, #hits)
      assert.is_true(hits[1].friendly)
      assert.is_false(hits[2].friendly)
      assert.are.equal(0, #of_type(ev, "player_stunned"))
      assert.are.equal(w.tuning.start_lives - 1, w.prog.players[2].lives)
      assert.are.equal(0, p2.stun)
      assert.is_false(p2.stun_pending)
    end
  )

  it("hostile in sub-step 1, friendly later: the friendly bullet passes through", function()
    local w, _, p2 = duel()
    local e = parked_enemy(w)
    hostile(w, e, p2, 70, 170, 100)
    local friendly = S.player_bullet(w, 1, p2.x - 45, p2.y + 30, "right", 17)
    local ev = S.run(w, 1, IDLE)
    local hits = of_type(ev, "tank_hit")
    assert.are.equal(1, #hits)
    assert.is_false(hits[1].friendly)
    assert.are.equal(0, #of_type(ev, "player_stunned"))
    assert.is_true(friendly.alive) -- not consumed by the absent tank
    assert.are.equal(w.tuning.start_lives - 1, w.prog.players[2].lives)
  end)

  it("a stunned player is still a target: a hostile bullet kills it and clears the stun", function()
    local w, _, p2 = duel()
    local e = parked_enemy(w)
    shoot(w, 1, p2)
    idle(w, 10)
    assert.are.equal(D - 9, p2.stun)
    hostile(w, e, p2, 37, 170)
    local ev = S.run(w, 1, IDLE)
    assert.is_false(one(ev, "tank_hit").friendly)
    one(ev, "player_life_lost")
    assert.are.equal(0, p2.stun)
    assert.is_false(p2.present)
    assert.are.equal(0, #of_type(ev, "effect_expired")) -- cleared, not expired
    assert.are.equal(w.tuning.start_lives - 1, w.prog.players[2].lives)
    -- the respawn is unstunned and shielded
    local respawn
    for _ = 1, 80 do
      local events = idle(w, 1)
      if #of_type(events, "tank_respawn") == 1 then
        respawn = true
        break
      end
    end
    assert.is_true(respawn)
    assert.are.equal(0, p2.stun)
    assert.are.equal(w.tuning.spawn_shield_ticks, p2.shield)
    local x = p2.x
    S.run(w, 1, H.frame(nil, "left"))
    assert.are_not.equal(x, p2.x) -- free to move at once
  end)

  it("a hostile bullet absorbed by a shield, then a friendly one: nothing happens", function()
    local w, _, p2 = duel({ shielded = true })
    local e = parked_enemy(w)
    hostile(w, e, p2, 37, 170)
    shoot(w, 1, p2, 30)
    local ev = S.run(w, 1, IDLE)
    assert.are.equal(1, #of_type(ev, "tank_hit")) -- one effective hit per sub-step
    assert.are.equal(0, #of_type(ev, "player_stunned"))
    assert.are.equal(0, p2.stun)
    assert.are.equal(w.tuning.start_lives, w.prog.players[2].lives)
  end)

  it("a friendly bullet passes through a respawning (absent) player", function()
    local w, _, p2 = duel()
    local e = parked_enemy(w)
    hostile(w, e, p2, 37, 170)
    idle(w, 1)
    assert.is_false(p2.present)
    local bullet = S.player_bullet(w, 1, p2.x - 37, p2.y + 30, "right", 17)
    local ev = idle(w, 3)
    assert.are.equal(0, #of_type(ev, "tank_hit"))
    assert.are.equal(0, #of_type(ev, "player_stunned"))
    assert.is_true(bullet.alive or bullet.x > p2.x)
  end)

  it("a friendly bullet passes through an eliminated player's slot", function()
    local w, _, p2 = duel({ carry = { S.carry(3), S.carry(1) } })
    p2.shield = 0
    local e = parked_enemy(w)
    hostile(w, e, p2, 37, 170)
    local ev = idle(w, 1)
    one(ev, "player_eliminated")
    shoot(w, 1, p2)
    ev = idle(w, 5)
    assert.are.equal(0, #of_type(ev, "tank_hit"))
    assert.are.equal(0, #of_type(ev, "player_stunned"))
    assert.are.equal(0, p2.stun)
  end)
end)

describe("ice, stage end and carry", function()
  it("a stun cancels an ice slide: the tank stops dead and never resumes", function()
    local w, _, p2 = duel()
    H.fill(w, 30, 44, 45, 51, "ice")
    S.run(w, 5, H.frame(nil, "right"))
    assert.is_truthy(p2.ice_dir)
    idle(w, 1)
    assert.is_truthy(p2.slide_dir) -- the slide is running
    shoot(w, 1, p2)
    S.run(w, 1, IDLE) -- tick T: the slide step still happened in phase 3
    assert.is_nil(p2.slide_dir)
    assert.is_nil(p2.ice_dir)
    assert.are.equal(0, p2.slide_rem)
    local frozen = pos(p2)
    idle(w, D)
    assert.are.same(frozen, pos(p2))
    idle(w, 30) -- no resumed slide afterwards: it starts from rest
    assert.are.same(frozen, pos(p2))
    S.run(w, 1, H.frame(nil, "right")) -- and an ordinary move works again
    assert.are.equal(frozen[1] + w.tuning.player_speed, p2.x)
  end)

  it("a stun on ice without a slide leaves the tank where it stands", function()
    local w, _, p2 = duel()
    H.fill(w, 30, 44, 45, 51, "ice")
    shoot(w, 1, p2)
    idle(w, 1)
    local frozen = pos(p2)
    S.run(w, D, H.frame(nil, "right"))
    assert.are.same(frozen, pos(p2))
  end)

  it("freezes with the world at an outcome; a new world starts unstunned", function()
    local w, _, p2 = duel()
    shoot(w, 1, p2)
    idle(w, 1)
    assert.are.equal(D, p2.stun)
    w.outcome = "victory" -- (what stage.outcome_phase sets)
    sim.step(w, IDLE)
    assert.are.equal(D, p2.stun)
    local fresh, _, f2 = duel()
    assert.are.equal(0, f2.stun)
    assert.are.equal(0, S.player(fresh, 1).stun)
  end)

  it("the stage result carries no stun: carry_out has the G5 fields only", function()
    local w, _, p2 = duel()
    shoot(w, 1, p2)
    idle(w, 1)
    local res = campaign.finish_stage(w)
    for slot = 1, 2 do
      local keys = {}
      for k in pairs(res.carry_out[slot]) do
        keys[#keys + 1] = k
      end
      table.sort(keys)
      assert.are.same({ "kills", "level", "lives", "pickups", "score" }, keys)
    end
    -- a world built from that carry starts unstunned and with the rules-3 profile
    local session = campaign.new_session({ values = w.tuning, seed = 1, stage = 1, players = 2 })
    assert.are.equal(3, campaign.world_opts(session, 3).rules)
    assert.are.equal(2, campaign.world_opts(session).rules) -- the G5 default
  end)
end)

describe("the stun state hash and the invariant checks", function()
  it("folds stun into the hash (rules 3) and not stun_pending", function()
    local a, b = duel(), duel()
    assert.are.equal(sim.hash(a), sim.hash(b))
    S.player(b, 2).stun = 1
    assert.are_not.equal(sim.hash(a), sim.hash(b))
    S.player(a, 2).stun = 1
    assert.are.equal(sim.hash(a), sim.hash(b))
    S.player(a, 2).stun_pending = true -- transient: never hashed
    assert.are.equal(sim.hash(a), sim.hash(b))
  end)

  it("detects every way a stun state can be wrong (invariant 14a)", function()
    local function bad(mutate)
      local w, _, p2 = duel()
      mutate(w, p2)
      return table.concat(sim.violations(w), "; ")
    end
    assert.are.equal("", bad(function() end))
    assert.matches(
      "stun %d+ outside",
      bad(function(w, p2)
        p2.stun = w.tuning.stun_ticks + 1
      end)
    )
    assert.matches(
      "stun %-1 outside",
      bad(function(_, p2)
        p2.stun = -1
      end)
    )
    assert.matches(
      "stun_pending left over",
      bad(function(_, p2)
        p2.stun_pending = true
      end)
    )
    assert.matches(
      "stunned but not present",
      bad(function(_, p2)
        p2.stun, p2.present = 5, false
      end)
    )
    -- under rules 2 any stun at all is a violation
    local w2 = duel({ rules = 2 })
    S.player(w2, 2).stun = 3
    assert.matches("outside 0..0", table.concat(sim.violations(w2), "; "))
  end)

  it("detects a stunned tank that moved, turned or fired (invariant 14b)", function()
    local w, _, p2 = duel()
    p2.stun = 50
    local before = stun.snapshot(w)
    assert.are.equal(1, #before)
    assert.are.same({}, stun.hold_violations(w, before, {}))
    p2.x = p2.x + 1
    assert.matches("moved or turned", stun.hold_violations(w, before, {})[1])
    p2.x = before[1].x
    p2.facing = "left"
    assert.matches("moved or turned", stun.hold_violations(w, before, {})[1])
    p2.facing = before[1].facing
    assert.matches(
      "fired while stunned",
      stun.hold_violations(w, before, { { type = "shot", tank = 2 } })[1]
    )
    -- a tank lost in that tick is exempt
    p2.x = p2.x + 9
    assert.are.same(
      {},
      stun.hold_violations(w, before, { { type = "player_life_lost", slot = 2 } })
    )
    assert.is_nil(stun.snapshot(duel()))
  end)
end)
