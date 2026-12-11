-- G5 carriers, drops, the item RNG stream and power-up placement
-- (G5_PLAN §5.4, §10; GAME_DESIGN §10 invariants 5 and 13). Scenarios drive
-- sim.step with InputFrames and player bullets; S.run asserts every
-- invariant (including 5, 11, 12, 13) on every tick.
--
-- F3: the independent item stream guarantees RNG *consumption* only (a drop
-- draws 0 or 2 values from its own stream and never from the AI stream); no
-- test here claims that AI trajectories stay identical once a gameplay
-- effect has changed the world.

local rng_mod = require("src.core.rng")
local sim = require("src.sim.sim")
local powerups = require("src.sim.powerups")
local S = require("tests.sim.stage_helpers")
local H = S.H

local QUIET = { 0, 0, 0, 0 }

-- A rules-2 stage, spawner off unless asked, one player unless asked.
local function stage(opts)
  opts = opts or {}
  opts.rules = 2
  if opts.spawner == nil then
    opts.spawner = false
  end
  return S.world(opts)
end

-- A world with a carrier (roster position 4) of `archetype` at (1280, 1024).
local function carrier_world(opts, archetype)
  local w = stage(opts)
  S.skip_roster(w, 3)
  local c = S.enemy(w, archetype or "basic", 1280, 1024, { hold = true })
  assert(c.carrier, "roster position 4 must be a carrier")
  return w, c
end

local function hit_events(w, e)
  S.shoot_enemy(w, 1, e)
  return S.run(w, 1, nil)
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

-- What the item stream must produce for its next drop: the kind, then the
-- position among the n candidates (the two draws, in that order).
local function replica(seed)
  local rng = rng_mod.new(powerups.item_seed(seed))
  return {
    rng = rng,
    draw = function(self, list)
      local kind = powerups.KINDS[self.rng:range(1, #powerups.KINDS)]
      return kind, list[self.rng:range(1, #list)]
    end,
  }
end

-- Hits player 1 (so it waits to respawn) and walls its spawn tile with
-- steel: no player has a node to start the flood fill from. Returns the
-- hostile shooter's id owner tank.
local function wall_in_dead_p1(w, shooter)
  local p1 = S.player(w, 1)
  S.unshield(w, p1)
  S.shoot_player(w, shooter, p1)
  S.run(w, 1, nil)
  assert.is_false(p1.present)
  H.fill(w, 16, 48, 19, 51, "steel")
  assert.are.equal(0, #powerups.candidates(w))
end

local function has_tile(list, tx, ty)
  for _, c in ipairs(list) do
    if c.x == tx * 256 and c.y == ty * 256 then
      return true
    end
  end
  return false
end

describe("G5 carriers (rules 2)", function()
  it("are exactly roster positions 4, 11 and 18 of the real spawner, incl. an Armor", function()
    local w = stage({
      spawner = true,
      sequence = "BFPABFPABFPABFPABFPA", -- 4 = armor, 11 = power, 18 = fast
      roster = { basic = 5, fast = 5, power = 5, armor = 5 },
      tuning = { enemy_fire_permille = QUIET },
    })
    local carriers, archetype, drops = {}, {}, {}
    local function killer()
      for _, t in ipairs(w.tanks) do
        if t.kind == "enemy" and t.present and not t.dead then
          local busy = false
          for _, b in ipairs(w.bullets) do
            busy = busy or (b.alive and b.target == t.id)
          end
          if not busy then
            H.add_bullet(w, 1, t.x + 112, t.y + 112, "up", 1).target = t.id
          end
        end
      end
    end
    for _ = 1, 4400 do
      local events = S.run(w, 1, killer)
      for _, t in ipairs(w.tanks) do
        if t.kind == "enemy" and t.carrier then
          carriers[t.roster], archetype[t.roster] = (carriers[t.roster] or 0) + 1, t.archetype
        end
      end
      for _, e in ipairs(of(events, "powerup_spawned")) do
        drops[#drops + 1] = e.roster
      end
    end
    local seen = {}
    for roster in pairs(carriers) do
      seen[#seen + 1] = roster
    end
    table.sort(seen)
    assert.are.same({ 4, 11, 18 }, seen)
    assert.are.same({ "armor", "power", "fast" }, { archetype[4], archetype[11], archetype[18] })
    assert.are.equal(20, w.spawner.destroyed)
    assert.are.equal(3, w.prog.carriers_spawned)
    assert.are.equal(3, w.prog.drops)
    -- one drop per carrier, in roster order (the Armor needed four hits)
    assert.are.same({ 4, 11, 18 }, drops)
  end)

  it("a rules-1 world has no carriers, no item stream and no drops", function()
    local w = S.world({ spawner = false })
    assert.is_nil(w.prog)
    assert.is_nil(w.item_kinds)
    S.skip_roster(w, 3)
    local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
    assert.is_nil(c.carrier)
    local events = hit_events(w, c)
    assert.are.equal(1, #of(events, "tank_destroyed"))
    for _, kind in ipairs({ "powerup_spawned", "powerup_removed", "powerup_failed", "score" }) do
      assert.are.equal(0, #of(events, kind), kind)
    end
  end)

  it("the item stream is seeded from the world seed and is not the world stream", function()
    local a, b, c = stage({ seed = 5 }), stage({ seed = 5 }), stage({ seed = 6 })
    assert.are.equal(a.prog.rng:get_state(), b.prog.rng:get_state())
    assert.are_not.equal(a.prog.rng:get_state(), c.prog.rng:get_state())
    assert.are_not.equal(a.rng:get_state(), a.prog.rng:get_state())
    assert.are.equal(powerups.item_seed(5), a.prog.rng:get_state())
    assert.are_not.equal(0, powerups.item_seed(5))
    assert.are_not.equal(powerups.item_seed(5), powerups.item_seed(5 + 4294967296 + 1))
    -- negative seeds map into range without error
    assert.is_true(powerups.item_seed(-1) > 0)
  end)
end)

describe("G5 drops (rules 2)", function()
  it("the first effective hit on an Armor carrier drops once, later hits do nothing", function()
    local w, c = carrier_world({ seed = 11 }, "armor")
    local expected_kind, expected_at
    do
      local rep = replica(11)
      expected_kind, expected_at = rep:draw(powerups.candidates(w))
    end
    local world_before = w.rng:get_state()
    local events = hit_events(w, c)
    local hit, spawned = of(events, "tank_hit")[1], of(events, "powerup_spawned")
    assert.are.equal(1, #spawned)
    assert.are.equal(4 - 1, hit.hp_left)
    assert.is_true(index_of(events, "tank_hit") < index_of(events, "powerup_spawned"))
    local u = w.prog.powerup
    assert.are.same({ 1, expected_kind, expected_at.x, expected_at.y }, { u.id, u.kind, u.x, u.y })
    assert.are.same({ 1, expected_kind, expected_at.x, expected_at.y, c.id, 4 }, {
      spawned[1].id,
      spawned[1].kind,
      spawned[1].x,
      spawned[1].y,
      spawned[1].by,
      spawned[1].roster,
    })
    assert.is_nil(c.carrier)
    assert.are.same({ 1, 2, 1 }, { w.prog.drops, w.prog.next_powerup_id, w.prog.carriers_spawned })
    -- exactly the two item draws (kind, position) and none from the AI stream
    local rep = replica(11)
    rep:draw(powerups.candidates(w))
    assert.are.equal(rep.rng:get_state(), w.prog.rng:get_state())
    assert.are.equal(world_before, w.rng:get_state())
    -- the 2nd and 3rd hits and the killing 4th hit drop nothing more
    for _ = 1, 3 do
      events = hit_events(w, c)
      assert.are.equal(0, #of(events, "powerup_spawned") + #of(events, "powerup_failed"))
    end
    assert.are.equal(1, #of(events, "tank_destroyed"))
    assert.are.same({ 1, 1 }, { w.prog.drops, w.prog.powerup.id })
  end)

  it("a hit that kills the carrier drops in the same tick, in order, at 6.2", function()
    local w, c = carrier_world({ seed = 3 }, "basic")
    local events = hit_events(w, c)
    local i_dead = index_of(events, "tank_destroyed")
    local i_score = index_of(events, "score")
    local i_drop = index_of(events, "powerup_spawned")
    assert.is_true(i_dead < i_score and i_score < i_drop)
    assert.is_nil(S.tank(w, c.id)) -- removed from the field
    assert.is_truthy(w.prog.powerup) -- and the power-up stays
    assert.are.equal(1, w.prog.drops)
  end)

  it("a point-blank shot at the muzzle drops like any hit", function()
    local w = stage({ seed = 4 })
    S.skip_roster(w, 3)
    local p1 = S.player(w, 1)
    local c = S.enemy(w, "basic", p1.x, p1.y - 256, { hold = true })
    S.run(w, 1, function()
      return H.frame({ press = true })
    end)
    assert.is_nil(S.tank(w, c.id))
    assert.are.same({ 1, "powerup" }, { w.prog.drops, w.prog.powerup and "powerup" })
  end)

  it("an enemy bullet hitting a carrier is a friendly hit and drops nothing", function()
    local w, c = carrier_world({ players = 1 }, "armor")
    local other = S.enemy(w, "basic", 2560, 2200, { hold = true })
    H.add_bullet(w, other.id, c.x - 37, c.y + 100, "right", 17)
    local events = S.run(w, 1, nil)
    local hit = of(events, "tank_hit")[1]
    assert.are.same({ true, 4 }, { hit.friendly, c.hp })
    assert.is_true(c.carrier)
    assert.are.same({ 0, 0 }, { w.prog.drops, #of(events, "powerup_spawned") })
    assert.is_nil(w.prog.powerup)
    -- the first player hit afterwards still drops
    events = hit_events(w, c)
    assert.are.equal(1, #of(events, "powerup_spawned"))
  end)

  it("a new power-up replaces an uncollected one, removal first", function()
    local w = stage({ seed = 2, item_kinds = { "star", "clock" } })
    S.skip_roster(w, 3)
    local a = S.enemy(w, "basic", 1280, 1024, { hold = true })
    S.skip_roster(w, 6)
    local b = S.enemy(w, "basic", 1280, 1600, { hold = true })
    assert.are.same({ 4, 11 }, { a.roster, b.roster })
    hit_events(w, a)
    assert.are.same({ "star", 1 }, { w.prog.powerup.kind, w.prog.powerup.id })
    local events = hit_events(w, b)
    local removed, spawned = of(events, "powerup_removed"), of(events, "powerup_spawned")
    assert.are.same(
      { 1, "star", "replaced" },
      { removed[1].id, removed[1].kind, removed[1].reason }
    )
    assert.are.same(
      { 2, "clock", b.id, 11 },
      { spawned[1].id, spawned[1].kind, spawned[1].by, spawned[1].roster }
    )
    assert.is_true(index_of(events, "powerup_removed") < index_of(events, "powerup_spawned"))
    assert.are.same({ 2, "clock" }, { w.prog.powerup.id, w.prog.powerup.kind })
  end)

  it(
    "two carriers dying in one tick: drops in tank order, the second replaces the first",
    function()
      local w = stage({ seed = 8 })
      S.skip_roster(w, 3)
      local a = S.enemy(w, "basic", 1280, 1024, { hold = true })
      S.skip_roster(w, 6)
      local b = S.enemy(w, "basic", 1280, 1600, { hold = true })
      local list = powerups.candidates(w)
      local rep = replica(8)
      local k1, p1 = rep:draw(list)
      local k2, p2 = rep:draw(list)
      S.shoot_enemy(w, 1, b) -- bullet order is irrelevant: tank order decides
      S.shoot_enemy(w, 1, a)
      local events = S.run(w, 1, nil)
      local spawned, removed = of(events, "powerup_spawned"), of(events, "powerup_removed")
      assert.are.equal(2, #spawned)
      assert.are.same({ a.id, b.id }, { spawned[1].by, spawned[2].by })
      assert.are.same({ k1, p1.x, p1.y }, { spawned[1].kind, spawned[1].x, spawned[1].y })
      assert.are.same({ k2, p2.x, p2.y }, { spawned[2].kind, spawned[2].x, spawned[2].y })
      assert.are.same({ 1, "replaced" }, { removed[1].id, removed[1].reason })
      assert.are.equal(2, w.prog.drops)
      assert.are.equal(rep.rng:get_state(), w.prog.rng:get_state()) -- two draw pairs
      assert.are.equal(2, w.prog.powerup.id)
    end
  )

  it("a placed carrier removes the uncollected power-up before tank_spawn", function()
    local w = stage({ spawner = true, tuning = { enemy_fire_permille = QUIET } })
    S.skip_roster(w, 3) -- the first marker is roster position 4
    powerups.place(w, "star", 2048, 1024)
    local events = S.run(w, 61, nil)
    local removed = of(events, "powerup_removed")
    assert.are.equal(1, #removed)
    assert.are.same({ 1, "star", "carrier_spawned", 61 }, {
      removed[1].id,
      removed[1].kind,
      removed[1].reason,
      removed[1].tick,
    })
    assert.is_true(index_of(events, "powerup_removed") < index_of(events, "tank_spawn"))
    assert.is_nil(w.prog.powerup)
    local spawned = S.tank(w, of(events, "tank_spawn")[1].tank)
    assert.are.same({ true, 1 }, { spawned.carrier, w.prog.carriers_spawned })
    assert.are.equal(0, w.prog.drops)
  end)

  it("a placed non-carrier leaves the uncollected power-up alone", function()
    local w = stage({ spawner = true, tuning = { enemy_fire_permille = QUIET } })
    S.skip_roster(w, 4) -- roster position 5
    powerups.place(w, "star", 2048, 1024)
    local events = S.run(w, 61, nil)
    assert.are.equal(0, #of(events, "powerup_removed"))
    assert.are.equal(1, #of(events, "tank_spawn"))
    assert.are.equal(1, w.prog.powerup.id)
  end)

  it(
    "no candidate: no draw, powerup_failed, the drop is spent, an existing power-up stays",
    function()
      local w = stage({ seed = 9 })
      local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
      S.skip_roster(w, 2)
      local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
      assert.is_true(c.carrier)
      wall_in_dead_p1(w, shooter)
      local kept = powerups.place(w, "helmet", 2048, 1024)
      local own, world = w.prog.rng:get_state(), w.rng:get_state()
      local events = hit_events(w, c)
      local failed = of(events, "powerup_failed")
      assert.are.equal(1, #failed)
      assert.are.same({ "no_location", 4 }, { failed[1].reason, failed[1].roster })
      assert.are.equal(0, #of(events, "powerup_spawned") + #of(events, "powerup_removed"))
      assert.are.equal(own, w.prog.rng:get_state())
      assert.are.equal(world, w.rng:get_state())
      assert.are.same({ 1, kept }, { w.prog.drops, w.prog.powerup })
      assert.is_nil(c.carrier) -- spent
    end
  )

  it(
    "a drop consumes two item draws and leaves the AI stream alone (F3: consumption only)",
    function()
      -- Two worlds with the same inputs; in A the hit armor is a carrier, in B
      -- it is not. A roaming enemy draws from the AI stream in both. The AI
      -- stream's state is the same at every tick; only A's item stream moved.
      local function build(skip)
        local w = stage({ seed = 21, tuning = { enemy_fire_permille = QUIET } })
        S.skip_roster(w, skip)
        local c = S.enemy(w, "armor", 1280, 1600, { hold = true })
        local r = S.enemy(w, "basic", 2300, 700, { dir = "left", turn = 5, fire_in = 7 })
        return w, c, r
      end
      local a, ca, ra = build(3)
      local b, cb, rb = build(4)
      assert.are.same({ true, nil }, { ca.carrier, cb.carrier })
      local start = a.rng:get_state()
      for tick = 1, 300 do
        if tick == 5 then
          S.shoot_enemy(a, 1, ca)
          S.shoot_enemy(b, 1, cb)
        end
        S.run(a, 1, nil)
        S.run(b, 1, nil)
        assert.are.equal(b.rng:get_state(), a.rng:get_state(), "AI stream at tick " .. tick)
        assert.are.same({ rb.x, rb.y }, { ra.x, ra.y })
      end
      assert.are_not.equal(start, a.rng:get_state()) -- the roamer did draw
      assert.are.same({ 1, 0 }, { a.prog.drops, b.prog.drops })
      assert.are.equal(powerups.item_seed(21), b.prog.rng:get_state())
      local rep = replica(21)
      rep:draw(powerups.candidates(a))
      assert.are.equal(rep.rng:get_state(), a.prog.rng:get_state())
      assert.are_not.equal(b.prog.rng:get_state(), a.prog.rng:get_state())
    end
  )

  it("item_kinds forces the kind of the 1st, 2nd and 3rd drop; the draws still happen", function()
    local function run_three(kinds)
      local w = stage({ seed = 33, item_kinds = kinds })
      S.skip_roster(w, 3)
      local a = S.enemy(w, "basic", 1280, 1024, { hold = true })
      S.skip_roster(w, 6)
      local b = S.enemy(w, "basic", 1280, 1600, { hold = true })
      S.skip_roster(w, 6)
      local c = S.enemy(w, "basic", 1280, 2200, { hold = true })
      assert.are.same({ 4, 11, 18 }, { a.roster, b.roster, c.roster })
      local spawned = {}
      for _, e in ipairs({ a, b, c }) do
        local events = hit_events(w, e)
        spawned[#spawned + 1] = of(events, "powerup_spawned")[1]
      end
      return w, spawned
    end
    local free, forced = {}, {}
    local wf, sf = run_three({})
    local wc, sc = run_three({ "tank", "helmet", "clock" })
    local wp, sp = run_three({ "shovel" })
    for i = 1, 3 do
      free[i], forced[i] = sf[i], sc[i]
    end
    assert.are.same({ "tank", "helmet", "clock" }, { sc[1].kind, sc[2].kind, sc[3].kind })
    assert.are.same({ "shovel", sf[2].kind, sf[3].kind }, { sp[1].kind, sp[2].kind, sp[3].kind })
    for i = 1, 3 do
      -- positions and the stream state never depend on the script
      assert.are.same({ free[i].x, free[i].y }, { forced[i].x, forced[i].y })
      assert.are.same({ free[i].x, free[i].y }, { sp[i].x, sp[i].y })
    end
    assert.are.equal(wf.prog.rng:get_state(), wc.prog.rng:get_state())
    assert.are.equal(wf.prog.rng:get_state(), wp.prog.rng:get_state())
    -- F3: the script is part of the hash
    assert.are_not.equal(sim.hash(wf), sim.hash(wc))
    assert.are_not.equal(sim.hash(wc), sim.hash(wp))
  end)

  it("a spent (failed) drop still counts as the drop of its position in item_kinds", function()
    -- UNV reading: item_kinds indexes the stage's drops, spent ones included
    local w = stage({ seed = 9, item_kinds = { "star", "tank" } })
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    S.skip_roster(w, 2)
    local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
    S.skip_roster(w, 6)
    local d = S.enemy(w, "basic", 1280, 1600, { hold = true })
    assert.are.same({ 4, 11 }, { c.roster, d.roster })
    wall_in_dead_p1(w, shooter)
    local events = hit_events(w, c)
    assert.are.equal(1, #of(events, "powerup_failed"))
    assert.is_nil(w.prog.powerup)
    H.fill(w, 16, 48, 19, 51, "empty") -- the way back is open again
    S.run(w, 70, nil) -- the respawn happens
    assert.is_true(S.player(w, 1).present)
    events = hit_events(w, d)
    assert.are.equal("tank", of(events, "powerup_spawned")[1].kind) -- the 2nd drop's kind
    assert.are.equal(2, w.prog.drops)
  end)
end)

describe("G5 placement candidates (G5_PLAN §5.4)", function()
  it("on an open stage: all tiles but the HQ and the enclosure, in row-major order", function()
    local w = stage()
    local list = powerups.candidates(w)
    assert.are.equal(163, #list)
    local last = -1
    for _, c in ipairs(list) do
      assert.are.same({ 0, 0 }, { c.x % 256, c.y % 256 })
      local key = (c.y / 256) * 13 + c.x / 256
      assert.is_true(key > last)
      last = key
    end
    for _, t in ipairs({ { 5, 11 }, { 6, 11 }, { 7, 11 }, { 5, 12 }, { 6, 12 }, { 7, 12 } }) do
      assert.is_false(has_tile(list, t[1], t[2]), ("tile %d,%d"):format(t[1], t[2]))
    end
    assert.is_true(has_tile(list, 4, 12)) -- the player's own tile is valid (tanks are ignored)
    assert.is_true(has_tile(list, 0, 0))
    -- shot-away enclosure bricks do not make those tiles candidates
    H.fill(w, 22, 46, 29, 51, "empty")
    assert.are.equal(163, #powerups.candidates(w))
  end)

  -- A one-tile ring of `ch` around tile (3, 5); `skip` = { tx, ty } leaves
  -- one ring tile open.
  local function ringed(ch, skip)
    local rows = S.map()
    for ty = 4, 6 do
      for tx = 2, 4 do
        local inside = tx == 3 and ty == 5
        if not inside and not (skip and skip[1] == tx and skip[2] == ty) then
          S.put(rows, 2 * ty + 1, 2 * tx, ch .. ch)
          S.put(rows, 2 * ty + 2, 2 * tx, ch .. ch)
        end
      end
    end
    return stage({ rows = rows })
  end

  it("brick is passable (it can be shot away), steel and water are not", function()
    local brick = powerups.candidates(ringed("B"))
    assert.is_true(has_tile(brick, 3, 5))
    assert.is_false(has_tile(brick, 2, 4)) -- but the brick tiles themselves are not
    assert.is_false(has_tile(powerups.candidates(ringed("S")), 3, 5))
    assert.is_false(has_tile(powerups.candidates(ringed("W")), 3, 5))
  end)

  it("a gap of a full tile lets the tank in, half a tile does not", function()
    assert.is_true(has_tile(powerups.candidates(ringed("S", { 3, 4 })), 3, 5))
    local rows = S.map()
    for ty = 4, 6 do
      for tx = 2, 4 do
        if not (tx == 3 and ty == 5) then
          S.put(rows, 2 * ty + 1, 2 * tx, "SS")
          S.put(rows, 2 * ty + 2, 2 * tx, "SS")
        end
      end
    end
    S.put(rows, 9, 7, ".") -- one half-tile of the north wall opened: too narrow
    S.put(rows, 10, 7, ".")
    local list = powerups.candidates(stage({ rows = rows }))
    assert.is_false(has_tile(list, 3, 5))
  end)

  it("forest and ice tiles are valid candidates", function()
    local rows = S.map()
    S.put(rows, 11, 6, "FFII")
    S.put(rows, 12, 6, "FFII")
    local list = powerups.candidates(stage({ rows = rows }))
    assert.is_true(has_tile(list, 3, 5)) -- forest
    assert.is_true(has_tile(list, 4, 5)) -- ice
  end)

  it("only players that are not out start the flood fill", function()
    local function rows()
      local r = S.map()
      S.put(r, 24, 16, "SS") -- walls P2 (half-tile columns 16-17) in
      S.put(r, 25, 15, "S")
      S.put(r, 26, 15, "S")
      S.put(r, 25, 18, "S")
      S.put(r, 26, 18, "S")
      return r
    end
    local alive = stage({ rows = rows(), players = 2 })
    assert.is_true(has_tile(powerups.candidates(alive), 8, 12)) -- P2's own cell block
    local out = stage({
      rows = rows(),
      players = 2,
      carry = { S.carry(3), S.carry(0) },
    })
    assert.is_false(has_tile(powerups.candidates(out), 8, 12))
    assert.is_true(has_tile(powerups.candidates(out), 4, 12))
  end)

  it("the placed power-up always lies on a candidate tile inside the field", function()
    local w = stage({ seed = 77, rows = S.walled_p1_map() })
    S.skip_roster(w, 3)
    local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
    hit_events(w, c)
    local u = w.prog.powerup
    assert.are.same({ 1024, 3072 }, { u.x, u.y }) -- the only candidate: tile (4, 12)
  end)
end)
