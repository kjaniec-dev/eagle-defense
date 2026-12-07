-- Stage replays (G4_PLAN §15.6, clarification C5): what the G4 goldens
-- prove, the stage header and identity checks, and stage recordings.

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local update_goldens = require("tools.update_goldens")

local DIR = "tests/fixtures/replays/"
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
local ACTIVE = tuning.load()

local function load(name)
  return assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
end

local function census(r)
  local counts, last = {}, {}
  local res = assert(replay.run(r, ACTIVE, {
    resolve_arena = levels.read_arena,
    resolve_stage = levels.read_stage,
    on_tick = function(_, _, events)
      for _, e in ipairs(events) do
        local k = e.type
        if e.type == "tank_hit" and e.archetype == "armor" and not e.friendly then
          counts["armor_hit"] = (counts["armor_hit"] or 0) + 1
        end
        counts[k] = (counts[k] or 0) + 1
        last[k] = e
      end
    end,
  }))
  return counts, res, last
end

describe("stage golden replays (C5)", function()
  it("stage01_win: 2P, the full roster spawns and dies, stage_clear once, a frozen tail", function()
    local r = load("stage01_win")
    assert.are.same({ 1, 2 }, { r.stage, r.players })
    local c, res, last = census(r)
    assert.are.equal(20, c["tank_spawn"])
    assert.are.equal(20, c["enemy_spawn_marker"])
    assert.are.equal(20, c["tank_destroyed"])
    assert.are.equal(1, c["stage_clear"])
    assert.is_nil(c["game_over"])
    assert.is_nil(c["hq_destroyed"])
    assert.are.equal("victory", res.world.outcome)
    assert.are.equal(res.world.outcome_tick + 60, res.world.tick)
    assert.are.equal(last["stage_clear"].tick, res.world.outcome_tick)
    assert.is_true(c["shot"] >= 40)
  end)

  it("stage02_loss: 1P, all archetypes and armor damage, the HQ falls, game_over once", function()
    local r = load("stage02_loss")
    assert.are.same({ 2, 1 }, { r.stage, r.players })
    local c, res, last = census(r)
    assert.are.equal(1, c["hq_destroyed"])
    assert.are.equal(1, c["game_over"])
    assert.is_nil(c["stage_clear"])
    assert.are.equal("defeat", res.world.outcome)
    assert.are.equal(last["game_over"].tick, res.world.hq.destroyed_tick)
    assert.is_true(c["tank_destroyed"] >= 5)
    assert.is_true((c["armor_hit"] or 0) >= 1)
    assert.is_true((c["terrain_destroyed"] or 0) >= 1)
    local seen = {}
    for _, t in ipairs(res.world.spawner.roster) do
      seen[t] = true
    end
    assert.are.same({ basic = true, fast = true, power = true, armor = true }, seen)
    -- 1P: no P2 tank ever existed
    for _, t in ipairs(res.world.tanks) do
      assert.are_not.equal(2, t.id)
    end
  end)

  it("records the stage identity and never lets update_goldens rewrite it", function()
    for _, name in ipairs({ "stage01_win", "stage02_loss" }) do
      local r = load(name)
      local built = level.load_stage(r.stage, levels.read_stage)
      assert.are.equal(level.stage_id(built, r.players), r.stage_id)
      assert.is_nil(r.arena)
      assert.is_nil(r.arena_id)
      local regenerated = assert(update_goldens.regenerate(r, ACTIVE))
      assert.are.equal(r.stage_id, regenerated.stage_id)
      local bad = load(name)
      bad.stage_id = "00000000"
      local res, err = update_goldens.regenerate(bad, ACTIVE)
      assert.is_nil(res)
      assert.matches("stage_id mismatch", err)
    end
  end)

  it("the stage identity covers content and player count", function()
    local text = assert(levels.read_stage(2))
    local base = level.stage_id(assert(level.parse(text, "campaign")), 1)
    assert.are_not.equal(base, level.stage_id(assert(level.parse(text, "campaign")), 2))
    local variants = {
      -- a cell
      (text:gsub('"%.%.BB%.%.SS%.%.BBBBBB', '"..BB..BB..BBBBBB', 1)),
      -- the roster counts
      (text:gsub("basic = 8, fast = 5", "basic = 7, fast = 6", 1)),
      -- a sequence
      (text:gsub("  map = {", '  sequence = "AAABBBBBBBBFFFFFPPPP",\n  map = {', 1)),
      -- the level id
      (text:gsub("id = 2,", "id = 3,", 1)),
    }
    for i, v in ipairs(variants) do
      local built = assert(level.parse(v, "campaign"))
      assert.are_not.equal(base, level.stage_id(built, 1), "variant " .. i)
    end
  end)

  it("rejects a missing or bad stage header", function()
    local cases = {
      { "stage_id", nil, "stage_id %(8 hex digits%) required" },
      { "stage_id", "xyz", "stage_id %(8 hex digits%) required" },
      { "players", 3, "players must be 1 or 2" },
      { "players", nil, "players must be 1 or 2" },
      { "stage", 51, "stage must be an integer 1..50" },
      { "arena", "g1_arena", "has no arena or arena_id" },
    }
    for _, case in ipairs(cases) do
      local r = load("stage02_loss")
      r[case[1]] = case[2]
      local ok, err = replay.check(r)
      assert.is_nil(ok, case[1])
      assert.matches(case[3], err)
    end
    -- arena replays must not carry stage fields
    local a = load("movement_tour")
    a.players = 1
    local ok, err = replay.check(a)
    assert.is_nil(ok)
    assert.matches("belong to stage replays", err)
  end)

  it("records the F7 player level of a stage (G4_PLAN §8) and replays with it", function()
    local r = load("stage02_loss")
    assert.is_nil(r.player_level) -- the committed default
    r.player_level = 3
    assert.is_true(replay.check(r))
    -- a different level changes the run: the recorded checkpoints no longer hold
    local ok, err = replay.verify(r, ACTIVE, OPTS)
    assert.is_nil(ok)
    assert.matches("differs", err)
  end)

  it("rejects a 1P stage replay with any P2 input, and a player-count change", function()
    local r = load("stage02_loss")
    r.frames[#r.frames][1] = r.frames[#r.frames][1]:sub(1, 3) .. "..P"
    local res, err = replay.run(r, ACTIVE, OPTS)
    assert.is_nil(res)
    assert.matches("P2 input in a 1P stage replay", err)
    -- the same frames claimed as 2P: the identity no longer matches
    local two = load("stage02_loss")
    two.players = 2
    res, err = replay.run(two, ACTIVE, OPTS)
    assert.is_nil(res)
    assert.matches("stage_id mismatch", err)
  end)

  it("rejects a stage whose content changed since the recording", function()
    local r = load("stage01_win")
    local edited = function(id)
      local text = assert(levels.read_stage(id))
      -- one brick cell pair becomes steel (still a valid, reachable stage)
      return (text:gsub('"%.%.BBBB%.%.BB', '"..BBBB..SS', 1))
    end
    local res, err = replay.run(r, ACTIVE, { resolve_stage = edited })
    assert.is_nil(res)
    assert.matches("stage_id mismatch for stage 01 2P", err)
  end)

  it("a stage recording made while stepping replays to the same checkpoints", function()
    local r = load("stage01_win")
    local built = level.load_stage(1, levels.read_stage)
    local w = sim.new({ arena = built, tuning = ACTIVE.values, seed = r.seed, players = 2 })
    local rec = replay.new_recording({
      name = "rec",
      stage = 1,
      players = 2,
      stage_id = level.stage_id(built, 2),
      seed = r.seed,
      tuning_id = ACTIVE.id,
      tuning_version = ACTIVE.version,
    })
    assert.matches("stage 01 %(2P%)", rec.description)
    local codes = replay.expand(r.frames)
    for i = 1, 960 do -- 16 checkpoints, no extra final one
      local frame = replay.decode_frame(codes[i])
      sim.step(w, frame)
      replay.record(rec, frame, w)
    end
    local snap = replay.snapshot(rec, w)
    assert.are.same({ 1, 2, r.stage_id }, { snap.stage, snap.players, snap.stage_id })
    assert.is_true(replay.verify(snap, ACTIVE, OPTS))
    for i = 1, #snap.checkpoints do
      assert.are.same(r.checkpoints[i], snap.checkpoints[i])
    end
  end)

  it("the state hash covers every piece of campaign state (C5)", function()
    -- a stage mid-play: enemies on the field, a pending marker, an enemy
    -- bullet in flight; then the HQ and outcome fields are set by hand
    local S = require("tests.sim.stage_helpers")
    local w = S.world({ players = 2, seed = 3 })
    local e
    for _ = 1, 600 do
      S.run(w, 1, nil)
      e = S.tank(w, 3)
      if e and w.spawner.marker and #w.bullets > 0 then
        break
      end
    end
    assert.is_table(e)
    assert.is_table(w.spawner.marker)
    local bullet
    for _, b in ipairs(w.bullets) do
      if b.archetype then
        bullet = b
      end
    end
    assert.is_table(bullet, "an enemy bullet in flight")
    local hq, sp, m = w.hq, w.spawner, w.spawner.marker
    hq.by, hq.by_kind, hq.by_slot, hq.by_archetype = 3, "enemy", nil, "basic"
    hq.bullet, hq.destroyed_tick = 9, 100
    w.outcome, w.outcome_tick, w.clear_at = nil, nil, nil
    local function set(t, k, v)
      return function()
        local old = t[k]
        t[k] = v
        return function()
          t[k] = old
        end
      end
    end
    local CASES = {
      { "stage", set(w, "stage", 7) },
      { "players", set(w, "players", 1) },
      { "next_tank_id", set(w, "next_tank_id", w.next_tank_id + 1) },
      { "hq.x", set(hq, "x", hq.x + 1) },
      { "hq.y", set(hq, "y", hq.y + 1) },
      { "hq.alive", set(hq, "alive", false) },
      { "hq.by", set(hq, "by", 4) },
      { "hq.by_kind", set(hq, "by_kind", "player") },
      { "hq.by_slot", set(hq, "by_slot", 2) },
      { "hq.by_archetype", set(hq, "by_archetype", "armor") },
      { "hq.bullet", set(hq, "bullet", 10) },
      { "hq.destroyed_tick", set(hq, "destroyed_tick", 101) },
      { "roster entry", set(sp.roster, 20, sp.roster[20] == "armor" and "basic" or "armor") },
      { "spawner.next", set(sp, "next", sp.next + 1) },
      { "spawner.rot", set(sp, "rot", sp.rot % 3 + 1) },
      { "spawner.cooldown", set(sp, "cooldown", sp.cooldown + 1) },
      { "spawner.spawned", set(sp, "spawned", sp.spawned + 1) },
      { "spawner.destroyed", set(sp, "destroyed", sp.destroyed + 1) },
      { "spawner.interval", set(sp, "interval", sp.interval + 1) },
      { "spawner.cap", set(sp, "cap", sp.cap - 1) },
      { "marker", set(sp, "marker", nil) },
      { "marker.roster", set(m, "roster", m.roster + 1) },
      { "marker.archetype", set(m, "archetype", m.archetype == "armor" and "basic" or "armor") },
      { "marker.point", set(m, "point", m.point % 3 + 1) },
      { "marker.x", set(m, "x", m.x + 1) },
      { "marker.y", set(m, "y", m.y + 1) },
      { "marker.left", set(m, "left", m.left + 1) },
      { "marker.deferred", set(m, "deferred", not m.deferred) },
      { "outcome", set(w, "outcome", "defeat") },
      { "outcome_tick", set(w, "outcome_tick", 5) },
      { "clear_at", set(w, "clear_at", 5) },
      { "enemy.archetype", set(e, "archetype", e.archetype == "armor" and "basic" or "armor") },
      { "enemy.roster", set(e, "roster", e.roster + 1) },
      { "enemy.hp", set(e, "hp", e.hp + 1) },
      { "enemy.ai_dir", set(e, "ai_dir", e.ai_dir == "up" and "down" or "up") },
      { "enemy.ai_turn", set(e, "ai_turn", e.ai_turn + 1) },
      { "enemy.ai_fire_in", set(e, "ai_fire_in", e.ai_fire_in + 1) },
      { "enemy.ai_blocked", set(e, "ai_blocked", not e.ai_blocked) },
      { "enemy.ai_fire", set(e, "ai_fire", not e.ai_fire) },
      { "enemy.dead", set(e, "dead", not e.dead) },
      {
        "bullet.archetype",
        set(bullet, "archetype", bullet.archetype == "power" and "basic" or "power"),
      },
    }
    local h0 = sim.hash(w)
    for _, c in ipairs(CASES) do
      local undo = c[2]()
      assert.are_not.equal(h0, sim.hash(w), c[1] .. " is not hashed")
      undo()
      assert.are.equal(h0, sim.hash(w), c[1] .. " undo")
    end
  end)
end)
