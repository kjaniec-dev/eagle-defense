-- G5 power-ups: pickup timing and ordering, the six effects, the Helmet,
-- Clock and spawn-shield boundaries, frozen enemies and the Grenade
-- (G5_PLAN §5.5, §5.8, §10 C2/F4; GAME_DESIGN §10 invariants 5, 11).
-- Scenarios drive sim.step with InputFrames and player bullets; S.run asserts
-- every invariant on every tick. (The Shovel's rules are in shovel_spec.)

local powerups = require("src.sim.powerups")
local tuning = require("src.sim.tuning")
local S = require("tests.sim.stage_helpers")
local H = S.H

local TU = H.tuning()
local QUIET = { 0, 0, 0, 0 }
local HELMET, CLOCK, SPAWN = TU.helmet_ticks, TU.clock_ticks, TU.spawn_shield_ticks

local function stage(opts)
  opts = opts or {}
  opts.rules = 2
  if opts.spawner == nil then
    opts.spawner = false
  end
  return S.world(opts)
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

local function types(events)
  local out = {}
  for i, e in ipairs(events) do
    out[i] = e.type
  end
  return out
end

-- Puts a power-up on top of tank t; it is collected in the next tick.
local function drop_on(w, kind, t)
  return powerups.place(w, kind, t.x, t.y)
end

local function fire()
  return H.frame({ press = true })
end

describe("G5 power-up pickup (rules 2, G5_PLAN §5.5.1)", function()
  it("collects in phase 1: removed, powerup_taken, 500 points, then the effect", function()
    local w = stage()
    local p1 = S.player(w, 1)
    local u = drop_on(w, "star", p1)
    local events = S.run(w, 1, nil)
    assert.are.same({ "powerup_taken", "score", "player_upgraded" }, types(events))
    assert.are.same(
      { u.id, "star", 1, p1.x, p1.y, w.tick },
      { events[1].id, events[1].kind, events[1].slot, events[1].x, events[1].y, events[1].tick }
    )
    assert.are.same(
      { 1, 500, "powerup", 500 },
      { events[2].slot, events[2].points, events[2].reason, events[2].total }
    )
    assert.are.same({ 1, true }, { events[3].level, events[3].changed })
    local p = w.prog.players[1]
    assert.are.same({ 500, 1, 1 }, { p.score, p.pickups, p.stage_pickups })
    assert.is_nil(w.prog.powerup)
    assert.are.equal(1, p1.level)
  end)

  it("tank boxes overlap strictly: touching edges do not collect", function()
    local w = stage()
    local p1 = S.player(w, 1)
    powerups.place(w, "star", p1.x + 256, p1.y) -- shares the right edge only
    S.run(w, 5, nil)
    assert.is_truthy(w.prog.powerup)
    powerups.place(w, "star", p1.x, p1.y - 256) -- shares the top edge only
    S.run(w, 5, nil)
    assert.is_truthy(w.prog.powerup)
  end)

  it("a tank moving onto the tile in T collects in T + 1 (one tick of latency)", function()
    local w = stage()
    local p1 = S.player(w, 1)
    powerups.place(w, "tank", p1.x + 256, p1.y) -- touching at the start
    local move = function()
      return H.frame("right")
    end
    local events = S.run(w, 1, move) -- tick T: P1 drives onto the tile
    assert.are.same({}, of(events, "powerup_taken"))
    assert.is_true(p1.x + 256 > w.prog.powerup.x) -- it overlaps at the end of T
    assert.is_truthy(w.prog.powerup)
    events = S.run(w, 1, move) -- tick T + 1: phase 1 sees the tick-T position
    local taken = of(events, "powerup_taken")
    assert.are.equal(1, #taken)
    assert.are.equal(w.tick, taken[1].tick)
    assert.is_nil(w.prog.powerup)
  end)

  it("no tank can cross a power-up between two tick boundaries (displacement bound)", function()
    local fastest = TU.player_speed
    for _, v in ipairs(TU.enemy_speed) do
      fastest = math.max(fastest, v)
    end
    -- two boxes of 256 u overlap while the centres are < 512 u apart: a step
    -- of at most the schema maximum can never jump over that window
    local schema = math.max(tuning.SCHEMA.player_speed.max, tuning.SCHEMA.enemy_speed.max)
    assert.is_true(fastest < 2 * 256)
    assert.is_true(schema < 2 * 256)
    -- and a tank driving across a power-up's lane collects it
    local w = stage()
    local p1 = S.player(w, 1)
    powerups.place(w, "tank", p1.x, p1.y - 1024)
    local events = S.run(w, 200, function()
      return H.frame("up")
    end)
    assert.are.equal(1, #of(events, "powerup_taken"))
  end)

  it("the lowest slot collects when both players overlap it", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    -- both drive up into the open field, then P2 drives left until it touches P1
    S.run(w, 60, function()
      return H.frame("up", "up")
    end)
    S.run(w, 140, function()
      return H.frame(nil, "left")
    end)
    assert.are.equal(p1.x + 256, p2.x) -- touching (P2 snapped to the grid in y)
    powerups.place(w, "tank", p1.x + 128, p1.y) -- overlaps both tanks
    local events = S.run(w, 1, nil)
    local taken, score = of(events, "powerup_taken"), of(events, "score")
    assert.are.same({ 1, 1 }, { #taken, #score })
    assert.are.same({ 1, 1 }, { taken[1].slot, score[1].slot })
    assert.are.same({ 4, 3 }, { w.prog.players[1].lives, w.prog.players[2].lives })
    assert.are.same({ 500, 0 }, { w.prog.players[1].score, w.prog.players[2].score })
  end)

  it("enemies never collect and do not obstruct a collector", function()
    local w = stage()
    local e = S.enemy(w, "basic", 1280, 1024, { hold = true })
    drop_on(w, "grenade", e)
    S.run(w, 20, nil)
    assert.is_truthy(w.prog.powerup)
    assert.is_nil(w.outcome)
    assert.is_truthy(S.tank(w, e.id))
    -- an enemy standing on the tile does not stop a player taking it
    local p1 = S.player(w, 1)
    local u2 = drop_on(w, "star", p1)
    S.enemy(w, "basic", p1.x, p1.y - 256, { hold = true })
    local events = S.run(w, 1, nil)
    assert.are.equal(u2.id, of(events, "powerup_taken")[1].id)
  end)

  it("a respawning tank collects one tick after the respawn, not before", function()
    local w = stage({ carry = { S.carry(3) } })
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    local p1 = S.player(w, 1)
    S.unshield(w, p1)
    S.shoot_player(w, shooter, p1)
    S.run(w, 1, nil)
    assert.is_false(p1.present)
    local at = p1.respawn_tick
    powerups.place(w, "star", p1.spawn_x, p1.spawn_y)
    S.run(w, at - w.tick - 1, nil)
    assert.is_truthy(w.prog.powerup) -- absent: nothing collected
    local events = S.run(w, 1, nil) -- tick R: phase 7 places the tank
    assert.are.equal(1, #of(events, "tank_respawn"))
    assert.are.equal(0, #of(events, "powerup_taken"))
    events = S.run(w, 1, nil) -- R + 1
    assert.are.equal(1, #of(events, "powerup_taken"))
  end)

  it("a drop under a standing tank is collected in the next tick, not the same", function()
    local w = stage({ rows = S.walled_p1_map(), item_kinds = { "star" } })
    S.skip_roster(w, 3)
    local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
    S.shoot_enemy(w, 1, c)
    local events = S.run(w, 1, nil) -- tick T: the carrier dies, the power-up appears
    assert.are.equal(1, #of(events, "powerup_spawned"))
    assert.are.equal(0, #of(events, "powerup_taken"))
    assert.are.same({ 1024, 3072 }, { w.prog.powerup.x, w.prog.powerup.y }) -- under P1
    events = S.run(w, 1, nil) -- T + 1
    local taken = of(events, "powerup_taken")
    assert.are.same({ 1, "star" }, { taken[1].slot, taken[1].kind })
  end)
end)

describe("G5 power-up effects (rules 2, G5_PLAN §5.5.3)", function()
  it("Star: level + 1 up to 3; at 3 it is consumed, scores and reports changed = false", function()
    local w = stage()
    local p1 = S.player(w, 1)
    for level = 1, 3 do
      drop_on(w, "star", p1)
      local events = S.run(w, 1, nil)
      local up = of(events, "player_upgraded")[1]
      assert.are.same({ 1, level, true }, { up.slot, up.level, up.changed })
      assert.are.equal(level, p1.level)
    end
    drop_on(w, "star", p1)
    local events = S.run(w, 1, nil)
    local up = of(events, "player_upgraded")[1]
    assert.are.same({ 3, false }, { up.level, up.changed })
    assert.are.equal(3, p1.level)
    assert.are.equal(4 * 500, w.prog.players[1].score)
    assert.are.equal(4, w.prog.players[1].stage_pickups)
  end)

  it("Star levels 0-3 change the bullet limit, bullet speed and steel breaking", function()
    local w = stage()
    local p1 = S.player(w, 1)
    H.fill(w, 16, 32, 19, 35, "steel") -- a block above P1's lane
    local expected = {
      [0] = { limit = 1, speed = TU.bullet_speed_normal, power = false },
      [1] = { limit = 1, speed = TU.bullet_speed_fast, power = false },
      [2] = { limit = 2, speed = TU.bullet_speed_fast, power = false },
      [3] = { limit = 2, speed = TU.bullet_speed_fast, power = true },
    }
    for level = 0, 3 do
      assert.are.equal(level, p1.level)
      S.run(w, 1, fire)
      local first = w.bullets[1]
      assert.are.same(
        { expected[level].speed, expected[level].power },
        { first.speed, first.power == true }
      )
      S.run(w, 1, fire) -- a second press while the first bullet is in flight
      local live = 0
      for _, b in ipairs(w.bullets) do
        live = live + (b.owner == 1 and b.alive and 1 or 0)
      end
      assert.are.equal(expected[level].limit, live, "limit at level " .. level)
      local steel = H.count(w, "steel")
      for _ = 1, 400 do -- until the bullets are gone
        if #w.bullets == 0 then
          break
        end
        S.run(w, 1, nil)
      end
      assert.are.equal(0, #w.bullets)
      -- only a power shot opens steel
      assert.are.equal(expected[level].power and steel < 16 or steel == 16, true)
      if level < 3 then
        H.fill(w, 16, 32, 19, 35, "steel")
        drop_on(w, "star", p1)
        S.run(w, 1, nil)
      end
    end
  end)

  it("a Star taken in a tick raises the limit seen by that tick's muzzle phase", function()
    local w = stage({ carry = { S.carry(3, 0, 1) } }) -- level 1: limit 1
    local p1 = S.player(w, 1)
    S.run(w, 1, fire)
    drop_on(w, "star", p1)
    S.run(w, 1, fire) -- pickup first: level 2, so the second bullet may leave
    assert.are.equal(2, p1.level)
    assert.are.equal(2, #w.bullets)
    local w2 = stage({ carry = { S.carry(3, 0, 1) } })
    S.run(w2, 2, fire) -- the control: no Star, the second press is refused
    assert.are.equal(1, #w2.bullets)
  end)

  it("Helmet: shield = max(shield, helmet_ticks); a refresh never stacks", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    S.run(w, 60, nil)
    assert.are.equal(SPAWN - 60, p1.shield) -- 120 left of the spawn shield
    drop_on(w, "helmet", p1)
    S.run(w, 1, nil)
    assert.are.equal(HELMET - 1, p1.shield) -- 600 then the tick's decrement, not 720
    assert.are.equal(SPAWN - 61, p2.shield) -- the partner is untouched
    S.run(w, 100, nil)
    assert.are.equal(HELMET - 101, p1.shield)
    drop_on(w, "helmet", p1) -- a refresh back to the full value
    S.run(w, 1, nil)
    assert.are.equal(HELMET - 1, p1.shield)
  end)

  it("Helmet never shortens a longer shield", function()
    local w = stage({ tuning = { helmet_ticks = 100 } }) -- shorter than the spawn shield
    local p1 = S.player(w, 1)
    drop_on(w, "helmet", p1)
    S.run(w, 1, nil)
    assert.are.equal(SPAWN - 1, p1.shield)
  end)

  it("Clock: any player's pickup sets the one global counter to its full value", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    drop_on(w, "clock", p1)
    S.run(w, 1, nil)
    assert.are.equal(CLOCK - 1, w.prog.clock)
    S.run(w, 100, nil)
    drop_on(w, "clock", p2) -- the other player refreshes it, never extends it
    S.run(w, 1, nil)
    assert.are.equal(CLOCK - 1, w.prog.clock)
    assert.are.same({ 500, 500 }, { w.prog.players[1].score, w.prog.players[2].score })
  end)

  it("Tank: one life up to max_lives; at the cap it is consumed and scores", function()
    local w = stage({ carry = { S.carry(3) } })
    local p1 = S.player(w, 1)
    drop_on(w, "tank", p1)
    local events = S.run(w, 1, nil)
    assert.are.same({ "powerup_taken", "score", "extra_life" }, types(events))
    local ex = events[3]
    assert.are.same({ 1, 4, true, "powerup" }, { ex.slot, ex.lives, ex.granted, ex.source })
    assert.are.equal(4, w.prog.players[1].lives)
    local capped = stage({ carry = { S.carry(TU.max_lives) } })
    drop_on(capped, "tank", S.player(capped, 1))
    events = S.run(capped, 1, nil)
    ex = of(events, "extra_life")[1]
    assert.are.same(
      { TU.max_lives, false, "powerup", "max_lives" },
      { ex.lives, ex.granted, ex.source, ex.reason }
    )
    assert.are.equal(500, capped.prog.players[1].score)
    assert.are.equal(1, capped.prog.players[1].stage_pickups)
  end)

  it("Tank next to a score threshold: the score life, then the power-up life, in order", function()
    local w = stage({ carry = { S.carry(3, 19800) } })
    drop_on(w, "tank", S.player(w, 1))
    local events = S.run(w, 1, nil)
    local ex = of(events, "extra_life")
    assert.are.same({ "score", "powerup" }, { ex[1].source, ex[2].source })
    assert.are.same({ 4, 5 }, { ex[1].lives, ex[2].lives })
    assert.is_true(index_of(events, "score") < index_of(events, "extra_life"))
  end)

  it("Shovel: collected, scored, then fortified (the effect is in shovel_spec)", function()
    local w = stage()
    drop_on(w, "shovel", S.player(w, 1))
    local events = S.run(w, 1, nil)
    assert.are.same({ "powerup_taken", "score" }, { events[1].type, events[2].type })
    assert.are.equal("shovel", events[1].kind)
    assert.are.equal(8, #of(events, "terrain_changed")) -- the enclosure turned to steel
    assert.are.equal(TU.shovel_ticks - 1, w.prog.shovel.left)
    assert.is_nil(w.prog.powerup)
    assert.are.equal(500, w.prog.players[1].score)
  end)

  it("pickup runs first: a Helmet taken at tick start blocks that tick's hit", function()
    local w = stage()
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    local p1 = S.player(w, 1)
    S.unshield(w, p1)
    drop_on(w, "helmet", p1)
    S.shoot_player(w, shooter, p1)
    local events = S.run(w, 1, nil)
    local hit = of(events, "tank_hit")[1]
    assert.are.same({ false, true }, { hit.friendly, hit.shielded })
    assert.are.equal(0, #of(events, "player_life_lost"))
    assert.is_true(p1.present)
    assert.are.equal(3, w.prog.players[1].lives)
  end)

  it("pickup runs first: a Tank adds its life before that tick's loss", function()
    local w = stage({ carry = { S.carry(1) } })
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    local p1 = S.player(w, 1)
    S.unshield(w, p1)
    drop_on(w, "tank", p1)
    S.shoot_player(w, shooter, p1)
    local events = S.run(w, 1, nil)
    assert.is_true(index_of(events, "extra_life") < index_of(events, "player_life_lost"))
    assert.are.equal(0, #of(events, "player_eliminated"))
    assert.is_nil(w.outcome)
    assert.are.equal(1, w.prog.players[1].lives)
    assert.is_truthy(p1.respawn_tick) -- a respawn, not game over
  end)
end)

-- A hostile hit lands (or is absorbed) `k` ticks after a shield source
-- started; returns the tank_hit event and every event of the run.
local function shield_probe(w, shooter, p1, k)
  local all = S.run(w, k, nil)
  S.shoot_player(w, shooter, p1)
  local events = S.run(w, 1, nil)
  for _, e in ipairs(events) do
    all[#all + 1] = e
  end
  return of(events, "tank_hit")[1], all
end

describe("G5 timer boundaries (rules 2, G5_PLAN §5.5.4)", function()
  local function fresh(opts)
    local w = stage(opts)
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    return w, shooter, S.player(w, 1)
  end

  it("Helmet is observed by exactly helmet_ticks ticks (D - 1, D, D + 1)", function()
    for _, k in ipairs({ 0, 1, HELMET - 2, HELMET - 1, HELMET, HELMET + 1 }) do
      local w, shooter, p1 = fresh()
      S.unshield(w, p1)
      local start = w.tick + 1
      drop_on(w, "helmet", p1)
      local hit, all = shield_probe(w, shooter, p1, k)
      -- ticks start .. start + D - 1 are shielded; the hit is in tick start + k
      assert.are.equal(k <= HELMET - 1, hit.shielded, "hit at +" .. k)
      assert.are.equal(k <= HELMET - 1, p1.present, "present after +" .. k)
      local expired = {}
      for _, e in ipairs(all) do
        if e.type == "effect_expired" then
          expired[#expired + 1] = e
        end
      end
      if k >= HELMET - 1 then
        assert.are.same({ "shield", 1, start + HELMET - 1 }, {
          expired[1].effect,
          expired[1].slot,
          expired[1].tick,
        })
      else
        assert.are.equal(0, #expired)
      end
    end
  end)

  it("the stage-start spawn shield covers ticks 1 .. 180 (D - 1, D, D + 1)", function()
    for _, k in ipairs({ SPAWN - 2, SPAWN - 1, SPAWN }) do
      local w, shooter, p1 = fresh()
      local hit = shield_probe(w, shooter, p1, k) -- the hit is in tick k + 1
      assert.are.equal(k + 1 <= SPAWN, hit.shielded, "hit in tick " .. (k + 1))
      assert.are.equal(k + 1 <= SPAWN, p1.present)
    end
  end)

  it("a respawn shield covers ticks R + 1 .. R + 180 (D - 1, D, D + 1)", function()
    for _, j in ipairs({ SPAWN - 2, SPAWN - 1, SPAWN }) do
      local w, shooter, p1 = fresh({ carry = { S.carry(5) } })
      S.unshield(w, p1)
      S.shoot_player(w, shooter, p1)
      S.run(w, 1, nil)
      local r = p1.respawn_tick
      local events = S.run(w, r - w.tick, nil)
      assert.are.equal(SPAWN, of(events, "tank_respawn")[1].shield)
      local hit, all = shield_probe(w, shooter, p1, j) -- the hit is in tick R + j + 1
      assert.are.equal(j + 1 <= SPAWN, hit.shielded, "hit in R + " .. (j + 1))
      if j + 1 >= SPAWN then
        local expired = of(all, "effect_expired")[1]
        assert.are.same({ "shield", r + SPAWN }, { expired.effect, expired.tick })
      end
    end
  end)

  -- The §5.5.4 worked example: Clock, D = 600. `acting` is true when the
  -- enemy's AI ran in that tick (its ai_turn counter moved); a held enemy
  -- never draws, so the counter is the only trace.
  local T = 10
  local function observe(hooks, last)
    local w = stage()
    local e = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local p1 = S.player(w, 1)
    local acting, expired = {}, {}
    for _ = 1, last do
      local tick = w.tick + 1
      if hooks[tick] then
        drop_on(w, "clock", p1)
      end
      local before = e.ai_turn
      local events = S.run(w, 1, nil)
      acting[tick] = e.ai_turn ~= before
      for _, ev in ipairs(of(events, "effect_expired")) do
        if ev.effect == "clock" then
          expired[#expired + 1] = tick
        end
      end
    end
    return acting, expired, w
  end

  local function frozen(acting, from, to)
    for tick = from, to do
      assert.is_false(acting[tick], "tick " .. tick .. " must be frozen")
    end
    assert.is_true(acting[from - 1], "tick " .. (from - 1) .. " acts")
    assert.is_true(acting[to + 1], "tick " .. (to + 1) .. " acts")
  end

  it("worked example: a Clock taken in T freezes exactly T .. T + 599", function()
    local acting, expired, w = observe({ [T] = true }, T + 620)
    frozen(acting, T, T + CLOCK - 1)
    assert.are.same({ T + CLOCK - 1 }, expired)
    assert.are.equal(0, w.prog.clock)
  end)

  it("worked example: a refresh in T + 300 freezes through T + 899, one expiry", function()
    local acting, expired = observe({ [T] = true, [T + 300] = true }, T + 920)
    frozen(acting, T, T + 300 + CLOCK - 1)
    assert.are.same({ T + 300 + CLOCK - 1 }, expired)
  end)

  it("worked example: a refresh in the last frozen tick T + 599 emits no expiry then", function()
    local acting, expired = observe({ [T] = true, [T + 599] = true }, T + 1220)
    frozen(acting, T, T + 599 + CLOCK - 1)
    assert.are.same({ T + 599 + CLOCK - 1 }, expired) -- T + 1198
  end)

  it("worked example: a new pickup in the thaw tick T + 600 freezes the enemies again", function()
    local acting, expired = observe({ [T] = true, [T + 600] = true }, T + 1220)
    assert.is_false(acting[T + 599])
    assert.is_false(acting[T + 600]) -- never acted: frozen again in phase 1
    frozen(acting, T, T + 600 + CLOCK - 1)
    assert.are.same({ T + 599, T + 600 + CLOCK - 1 }, expired)
  end)
end)

describe("G5 frozen enemies (rules 2, G5_PLAN §5.5.5)", function()
  local PERIOD = 30

  -- A roaming enemy that would decide, move and fire every tick and a
  -- player standing by a Clock.
  local function frozen_world(opts)
    opts = opts or {}
    opts.tuning = opts.tuning
      or { clock_ticks = PERIOD, enemy_fire_permille = { 1000, 1000, 1000, 1000 } }
    local w = stage(opts)
    local e = S.enemy(w, "basic", 1536, 1024, { dir = "right", turn = 1, fire_in = 1 })
    return w, e
  end

  it("freeze: no AI draw, no movement, no fire, no ai_* change; thaw: all of it", function()
    local control = frozen_world()
    local control_rng = control.rng:get_state()
    local events = S.run(control, 1, nil)
    assert.are_not.equal(control_rng, control.rng:get_state()) -- the control acts at once
    assert.is_true(#of(events, "shot") > 0)
    local w, e = frozen_world()
    local p1 = S.player(w, 1)
    drop_on(w, "clock", p1)
    local rng0 = w.rng:get_state()
    local snap = { e.x, e.y, e.facing, e.ai_turn, e.ai_fire_in, e.ai_dir, e.ai_blocked }
    for tick = 1, PERIOD do
      local ev = S.run(w, 1, nil)
      assert.are.equal(0, #of(ev, "shot"), "no shot in tick " .. tick)
      assert.are.equal(rng0, w.rng:get_state(), "no AI draw in tick " .. tick)
      assert.are.same(snap, { e.x, e.y, e.facing, e.ai_turn, e.ai_fire_in, e.ai_dir, e.ai_blocked })
    end
    assert.are.equal(0, w.prog.clock)
    S.run(w, 1, nil) -- the thaw tick: the enemy acts as the control did in its first tick
    assert.are_not.equal(rng0, w.rng:get_state())
    assert.are_not.same(snap[1], e.x)
  end)

  it("a frozen enemy is still a target: it is hit, scores, drops and dies", function()
    local w = stage({ tuning = { clock_ticks = 100, enemy_fire_permille = QUIET } })
    S.skip_roster(w, 3)
    local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
    drop_on(w, "clock", S.player(w, 1))
    S.run(w, 2, nil)
    assert.is_true(w.prog.clock > 0)
    S.shoot_enemy(w, 1, c)
    local events = S.run(w, 1, nil)
    assert.are.equal(1, #of(events, "tank_destroyed"))
    assert.are.same(
      { "kill", 100 },
      { of(events, "score")[1].reason, of(events, "score")[1].points }
    )
    assert.are.equal(1, #of(events, "powerup_spawned"))
    assert.is_true(w.prog.clock > 0)
  end)

  it("a frozen enemy still blocks tanks", function()
    local w = stage({ tuning = { clock_ticks = 400, enemy_fire_permille = QUIET } })
    local p1 = S.player(w, 1)
    local e = S.enemy(w, "basic", p1.x, p1.y - 256 - 100, { dir = "down", turn = 1, fire_in = 1 })
    local y0 = e.y
    drop_on(w, "clock", p1)
    S.run(w, 60, function()
      return H.frame("up")
    end)
    assert.are.equal(y0, e.y) -- the frozen enemy never moved
    assert.are.equal(e.y + 256, p1.y) -- and P1 stopped in contact with it
  end)

  it("enemy bullets already in flight keep flying and can hit a player", function()
    local w = stage({ tuning = { clock_ticks = 400, enemy_fire_permille = QUIET } })
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    local p1 = S.player(w, 1)
    S.unshield(w, p1)
    drop_on(w, "clock", p1)
    S.run(w, 1, nil)
    local b = H.add_bullet(w, shooter.id, p1.x - 400, p1.y + 100, "right", 17)
    local x0 = b.x
    S.run(w, 1, nil)
    assert.are.equal(x0 + 17, b.x)
    local events = S.run(w, 40, nil)
    assert.are.equal(1, #of(events, "player_life_lost"))
    assert.is_true(w.prog.clock > 0)
  end)

  it("spawning continues during the freeze, on the same schedule", function()
    local function spawns(with_clock)
      local w = stage({
        spawner = true,
        tuning = { clock_ticks = 500, enemy_fire_permille = QUIET },
      })
      if with_clock then
        drop_on(w, "clock", S.player(w, 1))
      end
      local ticks = {}
      for _, e in ipairs(of(S.run(w, 480, nil), "tank_spawn")) do
        ticks[#ticks + 1] = e.tick
      end
      return ticks, w
    end
    local free = spawns(false)
    local frozen, w = spawns(true)
    assert.are.same({ 61, 241, 421 }, free)
    assert.are.same(free, frozen)
    assert.is_true(w.prog.clock > 0) -- still frozen at the end
  end)

  it("every enemy, old or new, acts for the first time at the same thaw tick", function()
    local w = stage({ spawner = true, tuning = { clock_ticks = 200, enemy_fire_permille = QUIET } })
    local old = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local p1 = S.player(w, 1)
    local new
    local acted = {}
    for _ = 1, 330 do
      local tick = w.tick + 1
      if tick == 30 then
        drop_on(w, "clock", p1) -- frozen ticks 30 .. 229
      end
      local before = { old.ai_turn, new and new.ai_fire_in }
      local events = S.run(w, 1, nil)
      for _, e in ipairs(of(events, "tank_spawn")) do
        if not new then
          new = S.tank(w, e.tank) -- placed in tick 61, frozen from the next tick
          assert.are.equal(61, e.tick)
        end
      end
      if tick >= 30 and old.ai_turn ~= before[1] then
        acted.old = acted.old or tick
      end
      if tick >= 30 and new and before[2] and new.ai_fire_in ~= before[2] then
        acted.new = acted.new or tick
      end
    end
    assert.are.same({ 230, 230 }, { acted.old, acted.new })
  end)

  it("a Clock taken in the tick an enemy is placed freezes it from the next tick", function()
    local w = stage({ spawner = true, tuning = { clock_ticks = 100, enemy_fire_permille = QUIET } })
    local old = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local p1 = S.player(w, 1)
    S.run(w, 60, nil)
    drop_on(w, "clock", p1)
    local events = S.run(w, 1, nil) -- tick 61: pickup (phase 1), then the placement (phase 8)
    assert.are.equal(1, #of(events, "powerup_taken"))
    local spawn = of(events, "tank_spawn")[1]
    assert.are.equal(61, spawn.tick)
    local new = S.tank(w, spawn.tank)
    local fire_in, turn = new.ai_fire_in, old.ai_turn
    for tick = 62, 160 do
      S.run(w, 1, nil)
      assert.are.same({ fire_in, turn }, { new.ai_fire_in, old.ai_turn }, "tick " .. tick)
    end
    S.run(w, 1, nil) -- tick 161 = 61 + 100: the first acting tick for both
    assert.are.same({ fire_in - 1, turn - 1 }, { new.ai_fire_in, old.ai_turn })
  end)
end)

describe("G5 Grenade (rules 2, G5_PLAN §5.5.3, §5.8, F4)", function()
  it("destroys every enemy in tank order: no tank_hit, no kill score, grenaded counts", function()
    local w = stage({
      spawner = true,
      sequence = "BFPABFPABFPABFPABFPA",
      roster = { basic = 5, fast = 5, power = 5, armor = 5 },
      tuning = { enemy_fire_permille = QUIET },
    })
    local a = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local b = S.enemy(w, "fast", 1280, 1600, { hold = true })
    S.run(w, 199, nil) -- the 3rd enemy came at tick 61, a 2nd marker is pending
    local marker = w.spawner.marker
    assert.is_truthy(marker)
    local third = w.tanks[#w.tanks]
    assert.are.same({ "enemy", 3 }, { third.kind, third.roster })
    drop_on(w, "grenade", S.player(w, 1))
    local track = {}
    local events = S.run(w, 1, nil, track)
    local dead = of(events, "tank_destroyed")
    assert.are.same({ a.id, b.id, third.id }, { dead[1].tank, dead[2].tank, dead[3].tank })
    for _, d in ipairs(dead) do
      assert.are.same({ "powerup", "grenade", 1 }, { d.by_kind, d.cause, d.by_slot })
      assert.is_nil(d.bullet)
    end
    assert.are.same({ "basic", "fast", third.archetype }, {
      dead[1].archetype,
      dead[2].archetype,
      dead[3].archetype,
    })
    assert.are.equal(0, #of(events, "tank_hit"))
    local scores = of(events, "score")
    assert.are.equal(1, #scores) -- the pickup's 500 only
    assert.are.equal("powerup", scores[1].reason)
    assert.is_true(index_of(events, "powerup_taken") < index_of(events, "tank_destroyed"))
    assert.are.equal(500, w.prog.players[1].score)
    assert.are.same({ 0, 0, 0, 0 }, w.prog.players[1].stage_kills)
    assert.are.same({ 1, 1, 1, 0 }, w.prog.grenaded)
    assert.are.equal(3, w.spawner.destroyed)
    assert.are.equal(0, w.prog.drops)
    -- the pending marker continues and the enemy is placed later
    assert.are.equal(marker, w.spawner.marker)
    events = S.run(w, 70, nil)
    local spawn = of(events, "tank_spawn")[1]
    assert.are.equal(marker.roster, spawn.roster)
    assert.are.equal(4, w.spawner.spawned)
  end)

  it("the last enemy of the roster: destroyed reaches 20 and the 180-tick delay applies", function()
    local w = stage({ tuning = { enemy_fire_permille = QUIET } })
    S.skip_roster(w, 19)
    S.enemy(w, "basic", 1280, 1024, { hold = true })
    drop_on(w, "grenade", S.player(w, 1))
    S.run(w, 1, nil)
    local t0 = w.tick
    assert.are.equal(20, w.spawner.destroyed)
    assert.are.equal(t0 + TU.stage_clear_delay, w.clear_at)
    local events = S.run(w, TU.stage_clear_delay - 1, nil)
    assert.are.equal(0, #of(events, "stage_clear"))
    assert.is_nil(w.outcome)
    events = S.run(w, 1, nil)
    assert.are.equal(1, #of(events, "stage_clear"))
    assert.are.equal("victory", w.outcome)
    assert.are.same({ [1] = 500 }, of(events, "stage_clear")[1].score)
  end)

  it("a carrier destroyed by a Grenade drops nothing and draws nothing", function()
    local w = stage({ item_kinds = { "tank" } })
    S.skip_roster(w, 3)
    local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
    assert.is_true(c.carrier)
    drop_on(w, "grenade", S.player(w, 1))
    local own = w.prog.rng:get_state()
    local events = S.run(w, 1, nil)
    assert.are.equal(1, #of(events, "tank_destroyed"))
    assert.are.same({ 0, 0, 0 }, {
      w.prog.drops,
      #of(events, "powerup_spawned") + #of(events, "powerup_failed"),
      w.prog.carriers_spawned - 1,
    })
    assert.are.equal(own, w.prog.rng:get_state())
    assert.is_nil(w.prog.powerup)
  end)

  it("F4: a grenaded enemy takes part in nothing after phase 1", function()
    local up = function()
      return H.frame("up")
    end
    -- A stands on top of P1; it would decide (3 draws), drive and fire this tick
    local function build(grenade, hold)
      local w = stage({ tuning = { enemy_fire_permille = { 1000, 1000, 1000, 1000 } } })
      local p1 = S.player(w, 1)
      local opts = hold and { hold = true } or { dir = "right", turn = 1, fire_in = 1 }
      local a = S.enemy(w, "basic", p1.x, p1.y - 256, opts)
      local bullet
      if grenade then
        drop_on(w, "grenade", p1)
        bullet = S.shoot_enemy(w, 1, a) -- a player bullet already inside A's box
      end
      return w, a, p1, bullet
    end
    -- the controls: without the Grenade A decides, rolls and fires ...
    local cw = build(false)
    local rng0 = cw.rng:get_state()
    local cev = S.run(cw, 1, nil)
    assert.are_not.equal(rng0, cw.rng:get_state())
    assert.is_true(#of(cev, "shot") > 0)
    -- ... and, standing, it blocks P1
    local bw, _, bp1 = build(false, true)
    local by = bp1.y
    S.run(bw, 1, up)
    assert.are.equal(by, bp1.y)
    -- the Grenade world
    local w, a, p1, bullet = build(true)
    rng0 = w.rng:get_state()
    local x0, y0, turn0, fire0, py = a.x, a.y, a.ai_turn, a.ai_fire_in, p1.y
    local events = S.run(w, 1, up)
    assert.are.equal(rng0, w.rng:get_state()) -- no AI draw at all
    assert.are.same({ x0, y0, turn0, fire0 }, { a.x, a.y, a.ai_turn, a.ai_fire_in })
    assert.are.equal(0, #of(events, "shot")) -- nothing fired, A's muzzle included
    assert.are.equal(0, #of(events, "tank_hit")) -- the bullet inside A hits nothing
    assert.is_true(bullet.alive)
    assert.is_true(bullet.x > x0 - 37) -- and flew on
    assert.are.equal(1, #of(events, "tank_destroyed")) -- only the grenade event
    assert.are.equal(1, #of(events, "score")) -- the pickup's 500, no kill
    assert.are.equal(py - TU.player_speed, p1.y) -- A no longer blocks P1
    assert.are.same({ 1, 0, 0, 0 }, w.prog.grenaded)
    assert.is_nil(S.tank(w, a.id)) -- removed in 6.2
    assert.are.equal(1, w.spawner.destroyed)
  end)

  it("Clock then Grenade: frozen enemies are destroyed like any other", function()
    local w = stage({ tuning = { enemy_fire_permille = QUIET } })
    S.enemy(w, "basic", 1280, 1024, { hold = true })
    S.enemy(w, "armor", 1280, 1600, { hold = true })
    local p1 = S.player(w, 1)
    drop_on(w, "clock", p1)
    S.run(w, 5, nil)
    assert.is_true(w.prog.clock > 0)
    drop_on(w, "grenade", p1)
    local events = S.run(w, 1, nil)
    assert.are.equal(2, #of(events, "tank_destroyed"))
    assert.are.same({ 1, 0, 0, 1 }, w.prog.grenaded)
    assert.is_true(w.prog.clock > 0) -- the Clock keeps running
    assert.are.equal(2, w.spawner.destroyed)
  end)
end)
