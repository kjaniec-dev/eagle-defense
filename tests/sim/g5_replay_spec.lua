-- G5 rules-2 state hash and progression invariants (G5_PLAN §5.9, §10; F3).
-- Every hashed progression field must change the hash (the G4 stage_replay
-- spec does the same for the G4 fields), the immutable item_kinds
-- configuration is part of it (F3), and the invariant checks of
-- GAME_DESIGN §10 (11, 12, 13) are live: each one fires on a corrupted
-- state. WP3 and WP4 extend this spec with the power-up and shovel runs.

local sim = require("src.sim.sim")
local powerups = require("src.sim.powerups")
local S = require("tests.sim.stage_helpers")

local function world(opts)
  opts = opts or {}
  opts.rules = 2
  opts.spawner = false
  opts.players = opts.players or 2
  return S.world(opts)
end

describe("rules-2 state hash (G5_PLAN §5.9)", function()
  it("is deterministic and differs from the same stage under rules 1", function()
    local a, b = world(), world()
    assert.are.equal(sim.hash(a), sim.hash(b))
    local legacy = S.world({ spawner = false, players = 2 })
    assert.are_not.equal(sim.hash(legacy), sim.hash(a))
  end)

  it("F3: the same seed with different forced item_kinds hashes differently", function()
    local none = world({ seed = 7 })
    local helmet = world({ seed = 7, item_kinds = { "helmet" } })
    local shovel = world({ seed = 7, item_kinds = { "shovel" } })
    local two = world({ seed = 7, item_kinds = { "helmet", "shovel" } })
    local order = world({ seed = 7, item_kinds = { "shovel", "helmet" } })
    local hashes = {}
    for _, w in ipairs({ none, helmet, shovel, two, order }) do
      hashes[sim.hash(w)] = true
    end
    local n = 0
    for _ in pairs(hashes) do
      n = n + 1
    end
    assert.are.equal(5, n)
    -- the world's copy is its own: editing the caller's list changes nothing
    local kinds = { "helmet" }
    local w = world({ seed = 7, item_kinds = kinds })
    local before = sim.hash(w)
    kinds[1] = "clock"
    kinds[2] = "tank"
    assert.are.equal(before, sim.hash(w))
    assert.are.same({ "helmet" }, w.item_kinds)
  end)

  -- field name -> a function that changes one hashed field; the hash must
  -- move, and move back when the field is restored.
  local function fields(w)
    local prog, p1, p2 = w.prog, w.prog.players[1], w.prog.players[2]
    local enemy = S.enemy(w, "basic", 1280, 1024, { hold = true })
    local player = w.tanks[1]
    local list = {}
    local function add(name, owner, key, value)
      list[#list + 1] = { name = name, owner = owner, key = key, value = value }
    end
    add("rules", w, "rules", 1)
    for _, slot in ipairs({ { "p1", p1 }, { "p2", p2 } }) do
      local tag, p = slot[1], slot[2]
      add(tag .. ".lives", p, "lives", p.lives + 1)
      add(tag .. ".out", p, "out", true)
      add(tag .. ".score", p, "score", p.score + 5)
      add(tag .. ".next_extra", p, "next_extra", p.next_extra + 20000)
      for i = 1, 4 do
        add(("%s.kills[%d]"):format(tag, i), p.kills, i, p.kills[i] + 1)
        add(("%s.stage_kills[%d]"):format(tag, i), p.stage_kills, i, p.stage_kills[i] + 1)
      end
      add(tag .. ".pickups", p, "pickups", p.pickups + 1)
      add(tag .. ".stage_pickups", p, "stage_pickups", p.stage_pickups + 1)
      add(tag .. ".entry_score", p, "entry_score", p.entry_score + 1)
      add(tag .. ".capped", p, "capped", true)
    end
    add("next_powerup_id", prog, "next_powerup_id", prog.next_powerup_id + 1)
    add("carriers_spawned", prog, "carriers_spawned", 1)
    add("drops", prog, "drops", 1)
    add("clock", prog, "clock", 5)
    add("shovel.left", prog.shovel, "left", 5)
    for i = 1, 8 do
      for _, state in ipairs({ "steel", "wait_steel", "wait_brick" }) do
        add(("shovel.blocks[%d]=%s"):format(i, state), prog.shovel.blocks, i, state)
      end
    end
    for i = 1, 4 do
      add(("grenaded[%d]"):format(i), prog.grenaded, i, 1)
    end
    add("player shield (tag 141)", player, "shield", player.shield - 1)
    add("player shield cleared", player, "shield", 0)
    add("enemy carrier (tag 131)", enemy, "carrier", true)
    return list
  end

  it("every hashed progression field changes the hash", function()
    local w = world()
    local list = fields(w)
    local base = sim.hash(w)
    assert.is_true(#list > 60)
    for _, f in ipairs(list) do
      local old = f.owner[f.key]
      f.owner[f.key] = f.value
      assert.are_not.equal(base, sim.hash(w), f.name)
      f.owner[f.key] = old
      assert.are.equal(base, sim.hash(w), f.name .. " restored")
    end
  end)

  it("the power-up and the item RNG stream are hashed", function()
    local w = world()
    assert.are.equal(powerups.item_seed(1), w.prog.rng:get_state()) -- created with the world
    local base = sim.hash(w)
    local seen = { [base] = true }
    local function distinct(label)
      local h = sim.hash(w)
      assert.is_nil(seen[h], label)
      seen[h] = true
    end
    w.prog.powerup = { id = 1, kind = "star", x = 128, y = 256 }
    distinct("present")
    w.prog.powerup.id = 2
    distinct("id")
    w.prog.powerup.kind = "tank"
    distinct("kind")
    w.prog.powerup.x = 256
    distinct("x")
    w.prog.powerup.y = 384
    distinct("y")
    w.prog.powerup = nil
    assert.are.equal(base, sim.hash(w))
    w.prog.rng:next_u32()
    distinct("rng state")
    w.prog.rng = nil -- (never so in play: the hash still reads it as "no stream")
    distinct("rng absent")
  end)

  it("a drop, a pickup, a Clock and a Grenade each move the hash; replays agree", function()
    local function play(seed, kinds, skip)
      local w = world({ players = 1, seed = seed, item_kinds = kinds })
      S.skip_roster(w, 3)
      local c = S.enemy(w, "basic", 1280, 1024, { hold = true })
      local trace = { sim.hash(w) }
      local function step(frame)
        S.run(w, 1, frame)
        trace[#trace + 1] = sim.hash(w)
      end
      step()
      S.shoot_enemy(w, 1, c) -- the carrier dies and drops
      step()
      local u = w.prog.powerup
      assert.is_truthy(u)
      local p1 = S.player(w, 1)
      if skip ~= "clock" then
        powerups.place(w, "clock", p1.x, p1.y) -- a Clock: the counter is hashed
      end
      step()
      step()
      S.enemy(w, "armor", 1280, 1600, { hold = true })
      if skip ~= "grenade" then
        powerups.place(w, "grenade", p1.x, p1.y)
      end
      step() -- a Grenade: grenaded[] is hashed
      return trace, w
    end
    local a, b = play(17, { "tank" }), play(17, { "tank" })
    assert.are.same(a, b) -- the same run, the same hash at every tick
    assert.are.equal(a[3], (play(17, { "tank" }, "clock"))[3])
    assert.are_not.equal(a[4], (play(17, { "tank" }, "clock"))[4]) -- the Clock pickup
    assert.are_not.equal(a[6], (play(17, { "tank" }, "grenade"))[6]) -- the Grenade pickup
    assert.are_not.same(a, (play(18, { "tank" }))) -- another seed: another item stream
    assert.are_not.same(a, (play(17, { "star" }))) -- F3: another script
    assert.are_not.same(a, (play(17, {})))
  end)

  it("a two-player and a one-player world hash differently; slot 2 is hashed only in 2P", function()
    assert.are_not.equal(sim.hash(world({ players = 1 })), sim.hash(world({ players = 2 })))
  end)

  it("different carries hash differently at tick 0 (carry becomes hashed counters)", function()
    local a = world({ carry = { S.carry(3, 100), S.carry(3) } })
    local b = world({ carry = { S.carry(3, 100, 1), S.carry(3) } }) -- the level is on the tank
    local c = world({ carry = { S.carry(3, 100, 0, { 1, 0, 0, 0 }), S.carry(3) } })
    local d = world({ carry = { S.carry(3, 100, 0, nil, 1), S.carry(3) } })
    local seen = {}
    for _, w in ipairs({ a, b, c, d, (world()) }) do
      assert.is_nil(seen[sim.hash(w)])
      seen[sim.hash(w)] = true
    end
  end)
end)

describe("rules-2 progression invariants 11, 12, 13 are live", function()
  local function has(w, pattern)
    for _, v in ipairs(sim.violations(w)) do
      if v:match(pattern) then
        return true
      end
    end
    return false
  end

  it("a clean world has none", function()
    assert.are.same({}, sim.violations(world()))
    assert.are.same({}, sim.violations(world({ carry = { S.carry(0), S.carry(2, 41000, 3) } })))
  end)

  it("11: lives, out, presence and timers", function()
    local w = world()
    local p = w.prog.players[1]
    p.lives = w.tuning.max_lives + 1
    assert.is_true(has(w, "lives %(0%.%."))
    p.lives = 3
    p.out = true
    assert.is_true(has(w, "out=true with 3 lives"))
    p.lives, p.out = 0, true
    assert.is_true(has(w, "out but present"))
    p.lives, p.out = 3, false
    w.tanks[1].present = false
    assert.is_true(has(w, "absent without a respawn"))
    w.tanks[1].present = true
    w.tanks[1].shield = -1
    assert.is_true(has(w, "shield %-1"))
    w.tanks[1].shield = 0
    w.prog.clock = w.tuning.clock_ticks + 1
    assert.is_true(has(w, "clock"))
    w.prog.clock = 0
    w.prog.shovel.left = 5
    assert.is_true(has(w, "shovel block"))
    w.prog.shovel.left = 0
    assert.are.same({}, sim.violations(w))
  end)

  it("12: next_extra, the cap and the tally identity", function()
    local w = world()
    local p = w.prog.players[1]
    p.next_extra = 40000
    assert.is_true(has(w, "next_extra 40000 for score 0"))
    p.next_extra = 20000
    p.score = w.tuning.score_max + 1
    assert.is_true(has(w, "score .* outside"))
    p.score = 300
    p.next_extra = 20000
    assert.is_true(has(w, "score gained 300, tally 0"))
    p.stage_kills[3] = 1
    assert.are.same({}, sim.violations(w))
    p.capped = true -- the identity is off once the cap was hit
    p.stage_kills[3] = 0
    assert.are.same({}, sim.violations(w))
  end)

  it("5: at most one power-up, a known kind, inside the field", function()
    local w = world()
    w.prog.powerup = { id = 1, kind = "star", x = 3328 - 255, y = 0 }
    w.prog.next_powerup_id = 2
    assert.is_true(has(w, "outside the field"))
    w.prog.powerup.x = 3072
    assert.are.same({}, sim.violations(w))
    w.prog.powerup.y = -1
    assert.is_true(has(w, "outside the field"))
    w.prog.powerup.y = 0
    w.prog.powerup.kind = "gun"
    assert.is_true(has(w, "unknown kind"))
    w.prog.powerup.kind = "star"
    w.prog.next_powerup_id = 1
    assert.is_true(has(w, "next_powerup_id"))
  end)

  it("11: a shield above both durations is a violation", function()
    local w = world()
    w.tanks[1].shield = math.max(w.tuning.helmet_ticks, w.tuning.spawn_shield_ticks) + 1
    assert.is_true(has(w, "shield"))
  end)

  it("13: carriers, drops and the defeat reason", function()
    local w = world()
    w.prog.carriers_spawned = 4
    assert.is_true(has(w, "carriers 4"))
    w.prog.carriers_spawned, w.prog.drops = 1, 2
    assert.is_true(has(w, "drops 2"))
    w.prog.carriers_spawned, w.prog.drops = 0, 0
    local e = S.enemy(w, "basic", 1280, 1024, { hold = true })
    e.carrier = true
    assert.is_true(has(w, "carrier at roster position 1"))
    e.carrier = nil
    -- defeat needs the HQ destroyed or every player out
    w.outcome, w.outcome_tick = "defeat", 0
    w.spawner.next, w.spawner.spawned = 2, 1
    assert.is_true(has(w, "invariant 13"))
    w.prog.players[1].lives, w.prog.players[1].out = 0, true
    w.prog.players[2].lives, w.prog.players[2].out = 0, true
    w.tanks[1].present, w.tanks[2].present = false, false
    assert.is_false(has(w, "invariant 13"))
  end)
end)
