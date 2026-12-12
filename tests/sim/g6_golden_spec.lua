-- The three rules-3 golden replays of G6 (G6_PLAN §6.5): what each proves,
-- the header and identity checks, the per-profile tuning id and that the
-- replays really play the stun (checkpoints are verified with every
-- invariant, including 14a/14b, asserted on every tick by replay.run).
--
--   stage01_g6_friendly_fire  2P: a shielded hit (no stun), a stun with the
--                             controls held through it, a refresh, a mutual
--                             stun; no life, score or level change
--   stage02_g6_stun_hostile   2P from a carry: a stunned P2 is destroyed by an
--                             enemy bullet; stun cleared, respawn clean
--   stage01_g6_solo           1P (1800 ticks): no stun possible; the same inputs
--                             under rules 2 give the same run

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local update_goldens = require("tools.update_goldens")

local DIR = "tests/fixtures/replays/"
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
local ACTIVE = tuning.load()
local NAMES = { "stage01_g6_friendly_fire", "stage01_g6_solo", "stage02_g6_stun_hostile" }

local function load(name)
  return assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
end

local cache = {}
local function census(name)
  if cache[name] then
    return cache[name]
  end
  local c = { stunned = {}, hit = {}, lost = {}, respawn = {}, refreshed = 0, shielded = 0 }
  local res = assert(replay.run(load(name), ACTIVE, {
    resolve_arena = levels.read_arena,
    resolve_stage = levels.read_stage,
    on_tick = function(w, tick, events)
      for _, e in ipairs(events) do
        c[e.type] = (c[e.type] or 0) + 1
        if e.type == "player_stunned" then
          c.stunned[#c.stunned + 1] =
            { tick = tick, tank = e.tank, by = e.by, refreshed = e.refreshed }
          if e.refreshed then
            c.refreshed = c.refreshed + 1
          end
        elseif e.type == "tank_hit" and e.friendly and e.shielded then
          c.shielded = c.shielded + 1
        elseif e.type == "player_life_lost" then
          c.lost[#c.lost + 1] = { tick = tick, slot = e.slot, stun = w.tanks[e.slot].stun }
        elseif e.type == "tank_respawn" then
          c.respawn[#c.respawn + 1] = { tick = tick, tank = e.tank, stun = w.tanks[e.tank].stun }
        end
      end
    end,
  }))
  c.res = res
  cache[name] = c
  return c
end

describe("G6 golden replays (rules 3)", function()
  it("are exactly the three G6 fixtures, rules 3, with the per-profile tuning id", function()
    local found = {}
    for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
      local n = path:match("([^/]+)%.lua$")
      if n:find("_g6_", 1, true) then
        found[#found + 1] = n
      end
    end
    table.sort(found)
    assert.are.same(NAMES, found)
    assert.are_not.equal(ACTIVE.ids[2], ACTIVE.ids[3])
    assert.are_not.equal("26a231f3", ACTIVE.ids[3])
    for _, name in ipairs(NAMES) do
      local r = load(name)
      assert.are.equal(name, r.name)
      assert.are.equal(3, r.rules)
      assert.are.equal(ACTIVE.ids[3], r.tuning_id, name)
      assert.are.equal(ACTIVE.version, r.tuning_version)
      assert.is_false(r.debug_tuned)
      assert.is_nil(r.arena)
      assert.is_true(replay.check(r, ACTIVE))
      assert.is_true(#r.checkpoints >= 10, name)
    end
  end)

  for _, name in ipairs(NAMES) do
    it(name .. " matches its checkpoint hashes, invariants on every tick", function()
      assert.is_true(replay.verify(load(name), ACTIVE, OPTS))
    end)

    it(name .. " is up to date and never rewritten by tools/update_goldens", function()
      local r = load(name)
      local updated = assert(update_goldens.regenerate(r, ACTIVE, OPTS))
      assert.are.equal(serialize.encode(r), serialize.encode(updated))
    end)
  end

  it("a rules-3 replay with a rules-2 tuning id is rejected", function()
    local r = load("stage01_g6_solo")
    r.tuning_id = ACTIVE.ids[2]
    local res, err = replay.run(r, ACTIVE, OPTS)
    assert.is_nil(res)
    assert.matches("tuning_id mismatch", err)
  end)

  it("stage01_g6_friendly_fire: shield block, stun, refresh, mutual stun, nothing lost", function()
    local c = census("stage01_g6_friendly_fire")
    assert.are.equal(1, c.shielded) -- the first hit lands on P2's spawn shield
    assert.is_true(#c.stunned >= 4)
    assert.is_true(c.refreshed >= 1)
    local same_tick = {}
    for _, s in ipairs(c.stunned) do
      same_tick[s.tick] = (same_tick[s.tick] or 0) + 1
    end
    local mutual = false
    for _, n in pairs(same_tick) do
      mutual = mutual or n == 2
    end
    assert.is_true(mutual)
    assert.are.equal(0, #c.lost)
    assert.is_nil(c.res.world.outcome)
    local carry = c.res.world.prog.players
    assert.are.equal(0, carry[1].score)
    assert.are.equal(0, carry[2].score)
    assert.are.equal(ACTIVE.values.start_lives, carry[1].lives)
    assert.are.equal(ACTIVE.values.start_lives, carry[2].lives)
    -- the stun ends: no player is stunned at the end of the run
    for _, t in ipairs(c.res.world.tanks) do
      if t.kind == "player" then
        assert.are.equal(0, t.stun)
      end
    end
  end)

  it("stage02_g6_stun_hostile: a stunned P2 is destroyed; the stun is not carried", function()
    local c = census("stage02_g6_stun_hostile")
    assert.is_true(#c.stunned >= 1)
    local found
    for _, l in ipairs(c.lost) do
      -- the stun counter is already cleared when the event is observed
      assert.are.equal(0, l.stun)
      found = found or l.slot == 2
    end
    assert.is_truthy(found)
    for _, r in ipairs(c.respawn) do
      assert.are.equal(0, r.stun)
    end
    assert.is_nil(c.res.world.outcome)
    assert.is_false(c.res.world.prog.players[1].out)
  end)

  it("stage01_g6_solo: no stun in 1P; the same inputs under rules 2 are the same run", function()
    local c = census("stage01_g6_solo")
    assert.are.equal(0, #c.stunned)
    assert.is_nil(c.res.world.outcome)
    assert.are.equal(1800, c.res.world.tick)
    for _, t in ipairs(c.res.world.tanks) do
      assert.is_false(t.kind == "player" and t.slot == 2) -- 1P: no second player exists
    end
    -- rules 2 differs from rules 3 only by the hash tag of the profile: same
    -- events, same final world
    local r2 = load("stage01_g6_solo")
    r2.rules, r2.tuning_id = 2, ACTIVE.ids[2]
    local res2 = assert(replay.run(r2, ACTIVE, OPTS))
    assert.are.equal(c.res.world.outcome, res2.world.outcome)
    assert.are.equal(c.res.world.tick, res2.world.tick)
    assert.are.equal(c.res.world.prog.players[1].score, res2.world.prog.players[1].score)
  end)

  it("gives identical results in a second LuaJIT process", function()
    local script = [[
      package.path = "./?.lua;" .. package.path
      local fs = require("tools.lib.fs")
      local s = require("src.core.serialize")
      local replay = require("src.sim.replay")
      local active = require("src.sim.tuning").load()
      local levels = require("tools.lib.levels")
      local opts = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
      local names = { "stage01_g6_friendly_fire", "stage01_g6_solo", "stage02_g6_stun_hostile" }
      for _, n in ipairs(names) do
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
      local res = census(name).res
      expected[#expected + 1] = ("%s %s %d"):format(name, res.final, res.world.tick)
    end
    assert.are.equal(table.concat(expected, "\n") .. "\n", out)
  end)
end)
