-- The three rules-2 golden replays of G5 (G5_PLAN §10, WP7a): what each one
-- proves, the header and identity checks, the carry chain between stage 01
-- and stage 02, the per-profile tuning id, determinism in a second LuaJIT
-- process, and that tools/update_goldens.lua refuses to rewrite a legacy
-- fixture. Every tick of every replay runs with all invariants asserted by
-- replay.run (3-13, 4b, amended 9). The legacy goldens are covered by
-- stage_replay_spec, replay_spec and rules_compat_spec and are untouched.
--
--   stage01_g5_clear   2P, fresh session: a death and respawn, carrier drops,
--                      pickups (a Helmet and a Star that is kept), victory
--   stage02_g5_defeat  1P, fresh session: the three lives run out while the
--                      HQ stands (players_out)
--   stage02_g5_carry   2P, entered with the carry_out of stage01_g5_clear
--                      (the chain) and a drop script; a Shovel is picked up
--                      and runs out, both players are eliminated (players_out)

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local campaign = require("src.sim.campaign")
local update_goldens = require("tools.update_goldens")

local DIR = "tests/fixtures/replays/"
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
local ACTIVE = tuning.load()
local NAMES = { "stage01_g5_clear", "stage02_g5_defeat", "stage02_g5_carry" }
local LEGACY_ID = "26a231f3"
local CARRIER_ROSTER = { [4] = true, [11] = true, [18] = true }

local function load(name)
  return assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
end

-- Runs a golden (every invariant on every tick inside replay.run) and
-- collects what happened.
local cache = {}
local function census(name)
  if cache[name] then
    return cache[name].c, cache[name].res, cache[name].events
  end
  local c = { picked = {}, spawned = {}, lost = {}, eliminated = {}, respawn = 0, points = {} }
  local events = {}
  local res = assert(replay.run(load(name), ACTIVE, {
    resolve_arena = levels.read_arena,
    resolve_stage = levels.read_stage,
    on_tick = function(_, _, evs)
      for _, e in ipairs(evs) do
        events[#events + 1] = e
        local k = e.type
        c[k] = (c[k] or 0) + 1
        if k == "effect_expired" then
          c["effect_expired_" .. e.effect] = (c["effect_expired_" .. e.effect] or 0) + 1
        end
        if k == "powerup_taken" then
          c.picked[#c.picked + 1] = e
        elseif k == "powerup_spawned" then
          c.spawned[#c.spawned + 1] = e
        elseif k == "player_life_lost" then
          c.lost[e.slot] = (c.lost[e.slot] or 0) + 1
        elseif k == "player_eliminated" then
          c.eliminated[#c.eliminated + 1] = e.slot
        elseif k == "tank_respawn" then
          c.respawn = c.respawn + 1
        elseif k == "score" then
          c.points[e.slot] = (c.points[e.slot] or 0) + e.points
        end
      end
    end,
  }))
  cache[name] = { c = c, res = res, events = events }
  return c, res, events
end

describe("G5 golden replays (rules 2)", function()
  it("are exactly the three G5 fixtures, rules 2, with the per-profile tuning id", function()
    local found = {}
    for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
      local n = path:match("([^/]+)%.lua$")
      if n:find("_g5_", 1, true) then
        found[#found + 1] = n
      end
    end
    table.sort(found)
    assert.are.same({ "stage01_g5_clear", "stage02_g5_carry", "stage02_g5_defeat" }, found)
    assert.are_not.equal(LEGACY_ID, ACTIVE.ids[2])
    for _, name in ipairs(NAMES) do
      local r = load(name)
      assert.are.equal(name, r.name)
      assert.are.equal(2, r.rules)
      assert.are.equal(ACTIVE.ids[2], r.tuning_id, name)
      assert.are.equal(ACTIVE.version, r.tuning_version)
      assert.is_false(r.debug_tuned)
      assert.is_nil(r.player_level) -- the entry state is `carry` or a fresh session
      assert.is_nil(r.arena)
      assert.is_true(replay.check(r, ACTIVE))
      assert.is_true(#r.checkpoints >= 40, name)
      local built = level.load_stage(r.stage, levels.read_stage)
      assert.are.equal(level.stage_id(built, r.players), r.stage_id)
      assert.is_nil(r.arena_id)
    end
  end)

  it("match their checkpoint hashes with every invariant held on every tick", function()
    for _, name in ipairs(NAMES) do
      assert.is_true(replay.verify(load(name), ACTIVE, OPTS), name)
    end
  end)

  it("stage01_g5_clear: a death and respawn, carrier drops, pickups, victory", function()
    local r = load("stage01_g5_clear")
    assert.are.same({ 1, 2 }, { r.stage, r.players })
    assert.is_nil(r.carry) -- a fresh session
    assert.is_nil(r.item_kinds) -- natural, seeded drops
    local c, res = census("stage01_g5_clear")
    local w = res.world
    assert.are.equal("victory", w.outcome)
    assert.are.equal(w.outcome_tick + 60, w.tick) -- the frozen tail
    assert.are.equal(1, c.stage_clear)
    assert.is_nil(c.game_over)
    assert.are.equal(20, c.tank_spawn)
    assert.are.equal(20, c.tank_destroyed)
    -- P2 charged the enemy: one life lost and a respawn
    assert.are.equal(1, c.lost[2])
    assert.is_true(c.respawn >= 1)
    assert.is_true(c.respawn <= (c.lost[1] or 0) + c.lost[2]) -- at most one respawn per loss
    assert.is_nil(c.player_eliminated)
    -- carriers 4, 11, 18 dropped: three drops, only at carrier roster positions
    assert.are.equal(3, #c.spawned)
    for _, e in ipairs(c.spawned) do
      assert.is_true(CARRIER_ROSTER[e.roster], "drop by roster " .. tostring(e.roster))
    end
    -- at least two pickups (each one is 500 points and an effect)
    assert.is_true(#c.picked >= 2)
    local kinds = {}
    for _, e in ipairs(c.picked) do
      kinds[e.kind] = true
    end
    assert.is_true(kinds.helmet and kinds.star, "the bot collected a Helmet and a Star")
    assert.are.equal(1, c.player_upgraded) -- the Star, kept to the end: it is carried
    -- the score of each player is exactly its events (kills and pickups)
    for slot = 1, 2 do
      assert.are.equal(c.points[slot] or 0, w.prog.players[slot].score)
    end
    assert.is_true(w.prog.players[1].score + w.prog.players[2].score > 0)
    -- the finished world yields a valid carry for the next stage, holding the upgrade
    local result = campaign.finish_stage(w)
    assert.are.equal("victory", result.outcome)
    assert.is_true(campaign.check_carry(result.carry_out, 2, ACTIVE.values))
    assert.is_true(result.carry_out[1].level + result.carry_out[2].level >= 1)
  end)

  it("stage02_g5_defeat: the lives run out, players_out with the HQ standing", function()
    local r = load("stage02_g5_defeat")
    assert.are.same({ 2, 1 }, { r.stage, r.players })
    assert.is_nil(r.carry)
    local c, res, events = census("stage02_g5_defeat")
    local w = res.world
    assert.are.equal("defeat", w.outcome)
    assert.are.equal(w.outcome_tick + 60, w.tick)
    assert.are.equal(1, c.game_over)
    assert.is_nil(c.stage_clear)
    assert.is_nil(c.hq_destroyed)
    assert.is_true(w.hq.alive)
    local game_over
    for _, e in ipairs(events) do
      if e.type == "game_over" then
        game_over = e
      end
    end
    assert.are.equal("players_out", game_over.reason)
    assert.are.equal(w.outcome_tick, game_over.tick)
    assert.are.same({ [1] = w.prog.players[1].score }, game_over.score)
    -- three lives, two respawns, the third hit eliminates (same tick as the defeat)
    assert.are.equal(3, c.lost[1])
    assert.are.equal(2, c.respawn)
    assert.are.same({ 1 }, c.eliminated)
    assert.is_true(w.prog.players[1].out)
    assert.are.equal(0, w.prog.players[1].lives)
    -- 1P: no P2 tank ever existed, and nothing of P2 in the inputs (check)
    for _, t in ipairs(w.tanks) do
      assert.are_not.equal(2, t.id)
    end
    -- the finished world is not a carry (everyone is out)
    local result = campaign.finish_stage(w)
    assert.are.equal("players_out", result.reason)
    assert.are.equal(0, result.carry_out[1].lives)
    assert.are.equal(0, result.carry_out[1].level)
  end)

  it(
    "stage02_g5_carry: starts from the carry derived by campaign.finish_stage (the chain)",
    function()
      local first = load("stage01_g5_clear")
      local r = load("stage02_g5_carry")
      assert.are.same({ 2, 2 }, { r.stage, r.players })
      local _, clear_res = census("stage01_g5_clear")
      local result = campaign.finish_stage(clear_res.world)
      -- the header carries exactly carry_out of the finished stage 01 world
      assert.are.same(result.carry_out, r.carry)
      assert.is_true(campaign.check_carry(r.carry, 2, ACTIVE.values))
      -- ... and the seeds are those of one campaign session
      local cs
      for candidate = 1, 400 do
        if campaign.stage_seed(candidate, 1) == first.seed then
          cs = candidate
          break
        end
      end
      assert.is_number(cs, "stage 01's seed is campaign.stage_seed(cs, 1) for some cs")
      assert.are.equal(campaign.stage_seed(cs, 2), r.seed)
      -- what the carry means: lives, scores, kills and pickups of stage 01
      assert.are.same({ "shovel", "star", "helmet" }, r.item_kinds)
      for slot = 1, 2 do
        local p = clear_res.world.prog.players[slot]
        assert.are.equal(p.lives, r.carry[slot].lives)
        assert.are.equal(p.score, r.carry[slot].score)
        assert.are.same(p.kills, r.carry[slot].kills)
        assert.are.equal(p.pickups, r.carry[slot].pickups)
      end
      assert.is_true(r.carry[1].level + r.carry[2].level >= 1) -- an upgrade is carried
      -- the world built from the header starts from the carry, with derived fields
      local built = level.load_stage(r.stage, levels.read_stage)
      local w0 = sim.new({
        arena = built,
        tuning = ACTIVE.values,
        seed = r.seed,
        players = r.players,
        rules = r.rules,
        carry = r.carry,
        item_kinds = r.item_kinds,
      })
      for slot = 1, 2 do
        local p = w0.prog.players[slot]
        assert.are.equal(r.carry[slot].lives, p.lives)
        assert.are.equal(r.carry[slot].score, p.score)
        assert.are.equal(r.carry[slot].score, p.entry_score)
        assert.are.equal(20000, p.next_extra)
        assert.are.same({ 0, 0, 0, 0 }, p.stage_kills)
        assert.are.equal(0, p.stage_pickups)
        assert.is_false(p.capped)
      end
      assert.are.same({ "shovel", "star", "helmet" }, w0.item_kinds)
      for slot = 1, 2 do -- the carried upgrade is on the tank at tick 0
        local tank
        for _, t in ipairs(w0.tanks) do
          if t.kind == "player" and t.slot == slot then
            tank = t
          end
        end
        assert.are.equal(r.carry[slot].level, tank.level)
      end
      -- the run: the bot does not clear stage 02 with this carry: both players
      -- run out of lives; the drops follow the script
      local c, res = census("stage02_g5_carry")
      local w = res.world
      assert.are.equal("defeat", w.outcome)
      assert.is_true(w.hq.alive)
      assert.are.equal(1, c.game_over)
      assert.is_nil(c.stage_clear)
      assert.are.same({ 1, 2 }, c.eliminated)
      assert.is_true(w.prog.players[1].out and w.prog.players[2].out)
      assert.are.equal(2, #c.spawned) -- carriers 4 and 11 were killed
      for i = 1, #c.spawned do
        assert.are.equal(r.item_kinds[i], c.spawned[i].kind)
        assert.is_true(CARRIER_ROSTER[c.spawned[i].roster])
      end
      -- the Shovel was picked up, fortified, and ran out: restored to brick
      local shovel_pick
      for _, e in ipairs(c.picked) do
        if e.kind == "shovel" then
          shovel_pick = e
        end
      end
      assert.is_table(shovel_pick)
      assert.are.equal(1, c.shovel_warning)
      assert.are.equal(16, c.terrain_changed) -- 8 blocks fortified, 8 restored
      assert.are.equal(1, c.effect_expired_shovel)
      -- the lifetime statistics accumulate on top of the carry
      local finished = campaign.finish_stage(w)
      assert.are.equal("players_out", finished.reason)
      for slot = 1, 2 do
        for i = 1, 4 do
          assert.are.equal(
            r.carry[slot].kills[i] + w.prog.players[slot].stage_kills[i],
            finished.carry_out[slot].kills[i]
          )
        end
        assert.are.equal(0, finished.carry_out[slot].lives)
        assert.are.equal(0, finished.carry_out[slot].level) -- an out player carries level 0
      end
    end
  )

  it("header fields matter: a changed carry, item_kinds, seed or rules is detected", function()
    local base = load("stage02_g5_carry")
    local function mutate(f)
      local r = load("stage02_g5_carry")
      f(r)
      return r
    end
    local cases = {
      {
        "carried lives",
        function(r)
          r.carry[2].lives = r.carry[2].lives + 1
        end,
      },
      {
        "carried score",
        function(r)
          r.carry[1].score = r.carry[1].score + 100
        end,
      },
      {
        "carried level",
        function(r)
          r.carry[2].level = 3
        end,
      },
      {
        "item_kinds",
        function(r)
          r.item_kinds = { "tank", "star", "helmet" }
        end,
      },
      {
        "seed",
        function(r)
          r.seed = r.seed + 1
        end,
      },
    }
    for _, case in ipairs(cases) do
      local ok, err = replay.verify(mutate(case[2]), ACTIVE, OPTS)
      assert.is_nil(ok, case[1])
      assert.matches("differs", err, case[1])
    end
    -- under rules 1 the header fields are illegal (and `rules` cannot be dropped silently)
    local legacy = mutate(function(r)
      r.rules = nil
    end)
    local ok, err = replay.check(legacy, ACTIVE)
    assert.is_nil(ok)
    assert.matches("belong to rules 2", err)
    local bad_id = mutate(function(r)
      r.tuning_id = LEGACY_ID
    end)
    local res, id_err = replay.run(bad_id, ACTIVE, OPTS)
    assert.is_nil(res)
    assert.matches("tuning_id mismatch", id_err)
    assert.is_true(replay.verify(base, ACTIVE, OPTS))
  end)

  it("update_goldens reproduces the fixtures byte for byte and never writes identity", function()
    for _, name in ipairs(NAMES) do
      local r = load(name)
      local regenerated = assert(update_goldens.regenerate(r, ACTIVE, OPTS))
      assert.are.equal(r.stage_id, regenerated.stage_id)
      assert.are.equal(r.rules, regenerated.rules)
      assert.are.same(r.carry, regenerated.carry)
      assert.are.same(r.item_kinds, regenerated.item_kinds)
      assert.are.equal(fs.read(DIR .. name .. ".lua"), serialize.encode(regenerated))
      local bad = load(name)
      bad.stage_id = "00000000"
      local res, err = update_goldens.regenerate(bad, ACTIVE, OPTS)
      assert.is_nil(res)
      assert.matches("stage_id mismatch", err)
    end
  end)

  it(
    "tools/update_goldens.lua refuses to rewrite a legacy fixture (and only reports it)",
    function()
      local function run(path)
        local p =
          assert(io.popen("luajit tools/update_goldens.lua " .. path .. " 2>&1; echo rc=$?"))
        local out = p:read("*a")
        p:close()
        return out
      end
      local text = assert(fs.read(DIR .. "stage01_win.lua"))
      local tmp = os.tmpname()
      local function put(s)
        local f = assert(io.open(tmp, "wb"))
        f:write(s)
        f:close()
      end
      -- unchanged: reported up to date, exit 0
      put(text)
      assert.matches("up to date", run(tmp))
      assert.matches("rc=0", run(tmp))
      -- a stale checkpoint: a regeneration would rewrite it, so it is refused
      local stale = load("stage01_win")
      stale.checkpoints[3][2] = "00000000"
      local stale_text = serialize.encode(stale)
      put(stale_text)
      local out = run(tmp)
      assert.matches("refusing to rewrite a legacy %(rules 1%) golden", out)
      assert.matches("rc=1", out)
      assert.are.equal(stale_text, assert(fs.read(tmp))) -- untouched
      -- a rules-2 fixture in the same state IS regenerated
      local g5 = load("stage02_g5_defeat")
      g5.checkpoints[3][2] = "00000000"
      put(serialize.encode(g5))
      out = run(tmp)
      assert.matches("REGENERATED", out)
      assert.are.equal(fs.read(DIR .. "stage02_g5_defeat.lua"), fs.read(tmp))
      os.remove(tmp)
    end
  )

  it("gives identical hashes in a second LuaJIT process", function()
    local script = [[
      package.path = "./?.lua;" .. package.path
      local fs = require("tools.lib.fs")
      local s = require("src.core.serialize")
      local replay = require("src.sim.replay")
      local active = require("src.sim.tuning").load()
      local levels = require("tools.lib.levels")
      local opts = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
      for _, n in ipairs({ "stage01_g5_clear", "stage02_g5_defeat", "stage02_g5_carry" }) do
        local r = s.decode(fs.read("tests/fixtures/replays/" .. n .. ".lua"))
        local res = assert(replay.run(r, active, opts))
        io.write(n, " ", res.final, " ", res.world.tick, "\n")
      end
    ]]
    local path = os.tmpname()
    local f = assert(io.open(path, "wb"))
    f:write(script)
    f:close()
    local p = assert(io.popen("luajit " .. path))
    local out = p:read("*a")
    p:close()
    os.remove(path)
    local expected = {}
    for _, name in ipairs(NAMES) do
      local _, res = census(name)
      expected[#expected + 1] = ("%s %s %d"):format(name, res.final, res.world.tick)
    end
    assert.are.equal(table.concat(expected, "\n") .. "\n", out)
  end)

  it("different seeds diverge: the goldens are not insensitive to the world seed", function()
    local a = load("stage01_g5_clear")
    local b = load("stage01_g5_clear")
    b.seed = b.seed + 1
    local ra = assert(replay.run(a, ACTIVE, OPTS))
    local rb = assert(replay.run(b, ACTIVE, OPTS))
    assert.are_not.equal(ra.final, rb.final)
  end)
end)
