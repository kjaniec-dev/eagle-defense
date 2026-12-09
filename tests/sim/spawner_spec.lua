-- Enemy spawner, world lifecycle and stage outcome (G4_PLAN §15.5, §15.3,
-- clarification C4): marker schedule and rotation, the cap, deferred spawns
-- without duplicates, loss or bursts, the roster, 1P without P2, terminal
-- stages, victory deadline and defeat precedence. Every scenario asserts all
-- invariants (including the roster invariants) on every tick.

local stage = require("src.sim.stage")
local sim = require("src.sim.sim")
local S = require("tests.sim.stage_helpers")
local H = S.H

local TU = H.tuning()

-- Enemies that never fire, so a long scenario cannot end by an HQ hit.
local QUIET = { 0, 0, 0, 0 }

-- Spawn point x positions sorted left to right in S.map(): 0, 1536, 3072.
local LEFT, CENTER, RIGHT = 0, 1536, 3072

-- A frame_of that kills every present enemy on sight: a P1 bullet placed
-- inside each enemy's box before the step (the enemy is hit in sub-step (c)
-- of that step). Enemies with `spare` set are left alone.
local function killer(w)
  return function()
    for _, t in ipairs(w.tanks) do
      if t.kind == "enemy" and t.present and not t.dead and not t.spare then
        local p1 = w.tanks[1]
        if p1.kind == "player" then
          local busy = false
          for _, b in ipairs(w.bullets) do
            busy = busy or (b.alive and b.target == t.id)
          end
          if not busy then
            local b = H.add_bullet(w, 1, t.x + 112, t.y + 112, "up", 1)
            b.target = t.id
          end
        end
      end
    end
    return nil
  end
end

describe("the enemy spawner (C4)", function()
  it(
    "begins a marker on tick 1 at the center, spawns it 60 ticks later, then every interval",
    function()
      local w = S.world({
        sequence = "BFPABFPABFPABFPABFPA",
        roster = { basic = 5, fast = 5, power = 5, armor = 5 },
      })
      local events = S.run(w, 600, nil)
      local marks = H.of_type(events, "enemy_spawn_marker")
      local spawns = H.of_type(events, "tank_spawn")
      local interval = stage.interval(TU, 1, 1)
      assert.are.equal(180, interval)
      local mt, mx, ma, mr = {}, {}, {}, {}
      for i, e in ipairs(marks) do
        mt[i], mx[i], ma[i], mr[i] = e.tick, e.x, e.archetype, e.roster
      end
      assert.are.same({ 1, 181, 361, 541 }, mt)
      assert.are.same({ CENTER, RIGHT, LEFT, CENTER }, mx)
      assert.are.same({ "basic", "fast", "power", "armor" }, ma)
      assert.are.same({ 1, 2, 3, 4 }, mr)
      assert.are.same(
        { 2, 3, 1, 2 },
        { marks[1].point, marks[2].point, marks[3].point, marks[4].point }
      )
      local st, si = {}, {}
      for i, e in ipairs(spawns) do
        st[i], si[i] = e.tick, e.tank
      end
      assert.are.same({ 61, 241, 421 }, st)
      assert.are.same({ 3, 4, 5 }, si)
      assert.are.same({ "basic", 0 }, { spawns[1].archetype, spawns[1].y })
    end
  )

  it("computes the interval per stage and player count, clamped at the minimum", function()
    assert.are.same({ 180, 135 }, { stage.interval(TU, 1, 1), stage.interval(TU, 1, 2) })
    assert.are.same({ 176, 132 }, { stage.interval(TU, 2, 1), stage.interval(TU, 2, 2) })
    assert.are.same({ 60, 45 }, { stage.interval(TU, 50, 1), stage.interval(TU, 50, 2) })
    local w = S.world({ players = 2 })
    assert.are.same({ 135, 6 }, { w.spawner.interval, w.spawner.cap })
    local w1 = S.world({ players = 1 })
    assert.are.same({ 180, 4 }, { w1.spawner.interval, w1.spawner.cap })
  end)

  for _, players in ipairs({ 1, 2 }) do
    it(
      ("never exceeds the cap (%dP) and begins exactly one marker when a slot frees"):format(
        players
      ),
      function()
        local w = S.world({
          players = players,
          tuning = {
            spawn_interval_base = 61,
            spawn_interval_min = 1,
            enemy_fire_permille = QUIET,
          },
        })
        local cap = w.spawner.cap
        local events = S.run(w, 61 * (cap + 3), nil)
        local enemies = {}
        for _, t in ipairs(w.tanks) do
          if t.kind == "enemy" then
            enemies[#enemies + 1] = t
          end
        end
        assert.are.equal(cap, #enemies)
        assert.are.equal(cap, #H.of_type(events, "enemy_spawn_marker"))
        -- long after the cooldown expired: still nothing pending
        assert.is_nil(w.spawner.marker)
        assert.are.equal(0, w.spawner.cooldown)
        -- free one slot: exactly one marker begins, on the next tick
        local victim = enemies[1]
        H.add_bullet(w, 1, victim.x + 112, victim.y + 112, "up", 1)
        events = S.run(w, 1, nil)
        assert.are.equal(1, #H.of_type(events, "tank_destroyed"))
        assert.are.equal(1, #H.of_type(events, "enemy_spawn_marker"))
        -- the freed slot is refilled once (after 60 ticks, or later if a
        -- wandering enemy defers it) and no further marker begins
        events = S.run(w, 600, nil)
        assert.are.equal(0, #H.of_type(events, "enemy_spawn_marker"))
        assert.are.equal(1, #H.of_type(events, "tank_spawn"))
        assert.is_true(H.of_type(events, "tank_spawn")[1].tick >= w.tick - 600 + 60)
        assert.are.equal(cap, stage.on_field(w))
      end
    )
  end

  it("defers a blocked spawn: one spawn_blocked, no duplicate, no lost entry, no burst", function()
    local w = S.world({
      tuning = { spawn_interval_base = 70, spawn_interval_min = 1, enemy_fire_permille = QUIET },
    })
    local p1 = w.tanks[1]
    p1.x, p1.y = CENTER, 0 -- sitting on the first marker's spawn box
    local events = S.run(w, 200, nil)
    local blocked = H.of_type(events, "spawn_blocked")
    assert.are.equal(1, #blocked)
    assert.are.same(
      { 61, 2, CENTER, 1 },
      { blocked[1].tick, blocked[1].point, blocked[1].x, blocked[1].roster }
    )
    assert.are.equal(1, #H.of_type(events, "enemy_spawn_marker")) -- the deferred one only
    assert.are.equal(0, #H.of_type(events, "tank_spawn"))
    local sp = w.spawner
    assert.are.same({ 2, 2, 0, 0 }, { sp.next, sp.rot, sp.spawned, sp.cooldown })
    assert.is_true(sp.marker.deferred)
    -- P1 leaves: the deferred tank is placed, and exactly one new marker
    -- begins in the same tick (the expired cooldown allows one begin)
    p1.x, p1.y = 512, 1536
    events = S.run(w, 1, nil)
    local spawns = H.of_type(events, "tank_spawn")
    assert.are.equal(1, #spawns)
    assert.are.same({ 3, CENTER, 1 }, { spawns[1].tank, spawns[1].x, spawns[1].roster })
    local marks = H.of_type(events, "enemy_spawn_marker")
    assert.are.equal(1, #marks)
    assert.are.same({ RIGHT, 2 }, { marks[1].x, marks[1].roster })
    events = S.run(w, 69, nil)
    assert.are.equal(0, #H.of_type(events, "enemy_spawn_marker"))
  end)

  it("a marker waiting on an enemy-occupied spawn point is placed once the box clears", function()
    local w = S.world({
      tuning = { spawn_interval_base = 61, spawn_interval_min = 1, enemy_fire_permille = QUIET },
    })
    local blocker = S.enemy(w, "armor", RIGHT, 0, { hold = true })
    blocker.spare = true
    -- roster entry 1 was taken by the blocker: entry 2 begins at the center
    local events = S.run(w, 130, nil)
    local blocked = H.of_type(events, "spawn_blocked")
    assert.are.equal(1, #blocked)
    assert.are.equal(RIGHT, blocked[1].x)
    -- clear the blocker (4 HP): its slot and the spawn box are freed
    blocker.hp = 1
    H.add_bullet(w, 1, blocker.x + 112, blocker.y + 112, "up", 1)
    events = S.run(w, 1, nil)
    local spawns = H.of_type(events, "tank_spawn")
    assert.are.equal(1, #spawns)
    assert.are.equal(RIGHT, spawns[1].x)
  end)

  it(
    "uses the level sequence verbatim, else a seeded Fisher-Yates permutation of the roster",
    function()
      local seq = "ABBBFBBPBBFBBBFBPBFA"
      local w = S.world({ sequence = seq, roster = { basic = 12, fast = 4, power = 2, armor = 2 } })
      local chars = {}
      for i, a in ipairs(w.spawner.roster) do
        chars[i] = ({ basic = "B", fast = "F", power = "P", armor = "A" })[a]
      end
      assert.are.equal(seq, table.concat(chars))
      -- shuffled: a permutation with the roster counts, 19 draws, per seed
      local roster = { basic = 8, fast = 5, power = 4, armor = 3 }
      local function order(seed)
        local s = S.world({ roster = roster, seed = seed })
        return table.concat(s.spawner.roster, ","), s
      end
      local a, wa = order(11)
      local b = order(11)
      local c = order(12)
      assert.are.equal(a, b)
      assert.are_not.equal(a, c)
      local counts = {}
      for _, name in ipairs(wa.spawner.roster) do
        counts[name] = (counts[name] or 0) + 1
      end
      assert.are.same(roster, counts)
      local rng = require("src.core.rng").new(11)
      local draws = 0
      local proxy = {
        range = function(_, lo, hi)
          draws = draws + 1
          return rng:range(lo, hi)
        end,
      }
      local built =
        assert(require("src.sim.level").parse(S.text(S.map(), { roster = roster }), "campaign"))
      local r = stage.roster(built.meta, proxy)
      assert.are.equal(19, draws)
      assert.are.equal(a, table.concat(r, ","))
    end
  )

  it("in 1P, P2 does not exist and its input is ignored", function()
    local w = S.world({ players = 1, spawner = false })
    assert.are.equal(1, #w.tanks)
    local events = S.run(w, 30, H.frame(nil, { dir = "up", press = true }))
    assert.are.equal(0, #H.of_type(events, "shot"))
    assert.are.equal(0, #w.bullets)
    for _, t in ipairs(w.tanks) do
      assert.are_not.equal(2, t.slot)
    end
  end)
end)

describe("stage outcome (C2, C4)", function()
  for _, players in ipairs({ 1, 2 }) do
    for _, id in ipairs({ 1, 2 }) do
      it(
        ("stage %02d %dP: all 20 spawn once and die once; victory exactly at the deadline"):format(
          id,
          players
        ),
        function()
          local w = S.world({ stage = id, players = players, seed = 3 })
          local track = {}
          local events = S.run(w, 12000, killer(w), track)
          assert.are.same({}, track.errors)
          local spawned, removed = 0, 0
          for _ in pairs(track.spawned) do
            spawned = spawned + 1
          end
          for _ in pairs(track.removed) do
            removed = removed + 1
          end
          assert.are.same({ 20, 20 }, { spawned, removed })
          assert.are.equal("victory", w.outcome)
          local clear = H.of_type(events, "stage_clear")
          assert.are.equal(1, #clear)
          assert.are.same(
            { id, players, "roster_destroyed" },
            { clear[1].stage, clear[1].players, clear[1].reason }
          )
          local last = 0
          for _, e in ipairs(H.of_type(events, "tank_destroyed")) do
            last = math.max(last, e.tick)
          end
          assert.are.equal(last + TU.stage_clear_delay, clear[1].tick)
          assert.are.equal(clear[1].tick, w.outcome_tick)
          assert.are.equal(0, #H.of_type(events, "game_over"))
          -- ids 3..22, in spawn order
          local ids = {}
          for i, e in ipairs(H.of_type(events, "tank_spawn")) do
            ids[i] = e.tank
          end
          for i = 1, 20 do
            assert.are.equal(i + 2, ids[i])
          end
          assert.are.equal(23, w.next_tank_id)
          -- the roster entries in spawn order are 1..20
          local marks = H.of_type(events, "enemy_spawn_marker")
          assert.are.equal(20, #marks)
          for i, e in ipairs(marks) do
            assert.are.equal(i, e.roster)
          end
        end
      )
    end
  end

  it("defeat wins over a pending victory on the exact deadline tick", function()
    local w = S.world({ spawner = false })
    H.fill(w, 24, 46, 27, 47, "empty")
    local sp = w.spawner
    sp.next, sp.spawned, sp.destroyed = 21, 20, 20
    w.clear_at = 30
    -- a P1 bullet reaching the HQ exactly on tick 30
    local p1 = w.tanks[1]
    local b = H.add_bullet(w, 1, 1536 + 100, 3072 - 32 - 29, "down", 1)
    assert.are.equal(1, b.speed)
    local events = S.run(w, 40, nil)
    assert.are.equal(30, w.hq.destroyed_tick)
    assert.are.equal("defeat", w.outcome)
    assert.are.equal(30, w.outcome_tick)
    assert.are.equal(1, #H.of_type(events, "game_over"))
    assert.are.equal(0, #H.of_type(events, "stage_clear"))
    assert.is_true(p1.present)
  end)

  it("one tick earlier, the same victory stands and the world freezes before the hit", function()
    local w = S.world({ spawner = false })
    H.fill(w, 24, 46, 27, 47, "empty")
    local sp = w.spawner
    sp.next, sp.spawned, sp.destroyed = 21, 20, 20
    w.clear_at = 29
    H.add_bullet(w, 1, 1536 + 100, 3072 - 32 - 29, "down", 1)
    local events = S.run(w, 40, nil)
    assert.are.equal("victory", w.outcome)
    assert.are.equal(29, w.outcome_tick)
    assert.is_true(w.hq.alive)
    assert.are.equal(0, #H.of_type(events, "game_over"))
  end)

  it("a terminal stage begins, advances and places nothing, and respawns no player", function()
    local w = S.world({ tuning = { spawn_interval_base = 61, spawn_interval_min = 1 } })
    H.fill(w, 24, 46, 27, 47, "empty")
    S.run(w, 30, nil) -- a marker is pending (tick 1, places at 61)
    assert.is_truthy(w.spawner.marker)
    local p1 = w.tanks[1]
    p1.x, p1.y, p1.facing = 1536, 2816, "down"
    -- P1 shoots the HQ point blank
    local events = S.run(w, 1, H.frame({ press = true }))
    assert.are.equal("defeat", w.outcome)
    assert.are.equal(1, #H.of_type(events, "hq_destroyed"))
    assert.are.equal(1, #H.of_type(events, "game_over"))
    local before = sim.hash(w)
    local sp = w.spawner
    local snap = { sp.next, sp.rot, sp.cooldown, sp.spawned, sp.marker.left }
    events = S.run(w, 300, nil)
    assert.are.same({}, events)
    assert.are.same(snap, { sp.next, sp.rot, sp.cooldown, sp.spawned, sp.marker.left })
    assert.are_not.equal(before, sim.hash(w)) -- only the tick advanced
    w.tick = w.tick - 300
    assert.are.equal(before, sim.hash(w))
  end)

  it("no respawn and no spawn in the tick the HQ falls (terminal within the tick)", function()
    local w = S.world({ tuning = { spawn_interval_base = 61, spawn_interval_min = 1 } })
    H.fill(w, 24, 46, 27, 47, "empty")
    local p1 = w.tanks[1]
    -- P1 is out, due to respawn on tick 61, the same tick the marker places
    p1.present, p1.respawn_tick = false, 61
    S.run(w, 59, nil)
    local e = S.enemy(w, "basic", 0, 1536, { hold = true })
    e.spare = true
    -- an enemy bullet reaches the HQ on tick 61
    H.add_bullet(w, e.id, 1536 + 100, 3072 - 32 - 1, "down", 1)
    local events = S.run(w, 2, nil)
    assert.are.equal(61, w.outcome_tick)
    assert.are.equal(0, #H.of_type(events, "tank_spawn"))
    assert.are.equal(0, #H.of_type(events, "tank_respawn"))
    assert.is_false(p1.present)
  end)
end)
