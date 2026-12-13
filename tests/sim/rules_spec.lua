-- The rules-profile registry and its entry points (G5_PLAN §4.1, §7.1, §10
-- C1; G6_PLAN §6.1, C4: rules 3 added, 4 is the next unknown): every unknown profile
-- is rejected with a message that names the value
-- and the supported set, and nothing ever falls back to a default. Replay
-- header validation of rules, carry and item_kinds.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local rules = require("src.sim.rules")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local args = require("src.app.args")
local update_goldens = require("tools.update_goldens")

local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }
local DIR = "tests/fixtures/replays/"

local function load(name)
  return assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
end

-- Values that are not a supported profile, with the text the message must show.
local UNKNOWN = {
  { 0, "0" },
  { 4, "4" },
  { 2.5, "2.5" },
  { "2", '"2"' },
  { "3", '"3"' },
  { true, "true" },
  { false, "false" },
  { -1, "-1" },
  { 2 ^ 40, "1099511627776" },
  { math.huge, "inf" },
  { 0 / 0, "nan" },
}

local function assert_rejected(err, shown)
  assert.is_string(err)
  assert.is_truthy(err:find("unsupported rules profile " .. shown, 1, true), err)
  assert.is_truthy(err:find("(supported: 1, 2, 3)", 1, true), err)
end

-- A short rules-2 stage replay: the first ticks of stage 01 (2P), with the
-- active tuning's rules-2 id.
local function stage_replay(extra)
  local r = load("stage01_win")
  local codes = replay.expand(r.frames)
  local short = {}
  for i = 1, 90 do
    short[i] = codes[i]
  end
  r.frames = replay.compress(short)
  r.checkpoints = {}
  r.rules = 2
  r.tuning_id = ACTIVE.ids[2]
  for k, v in pairs(extra or {}) do
    r[k] = v
  end
  return r
end

local function carry(lives, score, level_, kills, pickups)
  return {
    lives = lives,
    score = score,
    level = level_,
    kills = kills or { 0, 0, 0, 0 },
    pickups = pickups or 0,
  }
end

describe("rules registry", function()
  it("supports exactly 1, 2 and 3, default 1", function()
    assert.are.same({ 1, 2, 3 }, rules.SUPPORTED)
    assert.are.equal(1, rules.DEFAULT)
  end)

  it("capability predicates: progression from rules 2, stun from rules 3", function()
    assert.are.same(
      { false, true, true },
      { rules.has_progression(1), rules.has_progression(2), rules.has_progression(3) }
    )
    assert.are.same(
      { false, false, true },
      { rules.has_stun(1), rules.has_stun(2), rules.has_stun(3) }
    )
    -- no profile (an arena) has neither
    assert.is_false(rules.has_progression(nil))
    assert.is_false(rules.has_stun(nil))
  end)

  it("resolves nil to the default and a supported integer to itself", function()
    assert.are.equal(1, rules.resolve(nil))
    assert.are.equal(1, rules.resolve(1))
    assert.are.equal(2, rules.resolve(2))
    assert.are.equal(3, rules.resolve(3))
  end)

  it("rejects everything else with a message naming the value and the supported set", function()
    for _, case in ipairs(UNKNOWN) do
      local v, err = rules.resolve(case[1])
      assert.is_nil(v, case[2])
      assert_rejected(err, case[2])
    end
  end)
end)

describe("every entry point rejects an unknown profile and never falls back", function()
  local built = level.load_stage(1, levels.read_stage)

  it("world.new", function()
    for _, case in ipairs(UNKNOWN) do
      local ok, err = pcall(sim.new, {
        arena = built,
        tuning = ACTIVE.values,
        players = 1,
        rules = case[1],
      })
      assert.is_false(ok, case[2])
      assert_rejected(err, case[2])
    end
  end)

  it("tuning.id and tuning.id_for", function()
    for _, case in ipairs(UNKNOWN) do
      local ok, err = pcall(tuning.id, ACTIVE.values, ACTIVE.version, case[1])
      assert.is_false(ok, case[2])
      assert_rejected(err, case[2])
      ok, err = pcall(tuning.id_for, ACTIVE, case[1])
      assert.is_false(ok, case[2])
      assert_rejected(err, case[2])
    end
  end)

  it("replay.check and replay.run (stage replays)", function()
    for _, case in ipairs(UNKNOWN) do
      local r = stage_replay({ rules = case[1] })
      local ok, err = replay.check(r)
      assert.is_nil(ok, case[2])
      assert_rejected(err, case[2])
      local res, run_err = replay.run(r, ACTIVE, OPTS)
      assert.is_nil(res, case[2])
      assert_rejected(run_err, case[2])
    end
  end)

  it("a future rules = 4 replay is rejected, with every known tuning id", function()
    for _, id in ipairs({ ACTIVE.ids[1], ACTIVE.ids[2], ACTIVE.ids[3] }) do
      local res, err = replay.run(stage_replay({ rules = 4, tuning_id = id }), ACTIVE, OPTS)
      assert.is_nil(res)
      assert_rejected(err, "4")
    end
  end)

  it("--rules=", function()
    for _, bad in ipairs({
      "0",
      "4",
      "2.5",
      "02",
      "03",
      "+2",
      "+3",
      "-1",
      "1e0",
      "0x2",
      "0x3",
      "two",
      "",
      " 2",
    }) do
      local ok, err = pcall(args.parse, { "--stage=1", "--rules=" .. bad })
      assert.is_false(ok, bad)
      assert.is_truthy(err:find("--rules: unsupported rules profile", 1, true), err)
      assert.is_truthy(err:find("(supported: 1, 2, 3)", 1, true), err)
    end
  end)
end)

describe("the rules-aware tuning id", function()
  it("pins all three identities literally (G7_PLAN §2.7)", function()
    local want = { "26a231f3", "15bc6fa1", "cb459ac5" }
    for r = 1, 3 do
      assert.are.equal(want[r], ACTIVE.ids[r])
      assert.are.equal(want[r], tuning.id(ACTIVE.values, ACTIVE.version, r))
    end
    -- G7 adds no tuning key: the key set is the G6 one
    local keys = 0
    for _ in pairs(ACTIVE.values) do
      keys = keys + 1
    end
    assert.are.equal(44, keys)
  end)

  it("keeps the frozen ids and gives rules 3 its own (G6_PLAN §6.2)", function()
    assert.are.equal("26a231f3", ACTIVE.ids[1])
    assert.are.equal("15bc6fa1", ACTIVE.ids[2])
    assert.are_not.equal(ACTIVE.ids[2], ACTIVE.ids[3])
    assert.are_not.equal(ACTIVE.ids[1], ACTIVE.ids[3])
    -- stun_ticks is in the rules-3 id and in neither of the others
    for _, garbage in ipairs({ 1, 7, 6000, 180.5, "x", true }) do
      local v = tuning.copy(ACTIVE.values)
      v.stun_ticks = garbage
      assert.are.equal("26a231f3", tuning.id(v, ACTIVE.version, 1))
      assert.are.equal("15bc6fa1", tuning.id(v, ACTIVE.version, 2))
    end
    local v = tuning.copy(ACTIVE.values)
    v.stun_ticks = 181
    assert.are_not.equal(ACTIVE.ids[3], tuning.id(v, ACTIVE.version, 3))
    -- a G5 key still moves rules 2 and 3 and never rules 1
    local g5 = tuning.copy(ACTIVE.values)
    g5.helmet_ticks = g5.helmet_ticks + 1
    assert.are.equal("26a231f3", tuning.id(g5, ACTIVE.version, 1))
    assert.are_not.equal(ACTIVE.ids[2], tuning.id(g5, ACTIVE.version, 2))
    assert.are_not.equal(ACTIVE.ids[3], tuning.id(g5, ACTIVE.version, 3))
    assert.are.equal(ACTIVE.ids[3], tuning.id_for(ACTIVE, 3))
  end)

  it("validates stun_ticks (an integer 1..6000)", function()
    local v = tuning.copy(ACTIVE.values)
    assert.are.equal(180, v.stun_ticks)
    assert.is_true(tuning.G6_KEYS.stun_ticks)
    for _, bad in ipairs({ 0, -1, 6001, 2.5, "180" }) do
      local c = tuning.copy(v)
      c.stun_ticks = bad
      assert.is_nil(tuning.check_values(c), tostring(bad))
    end
    local c = tuning.copy(v)
    c.stun_ticks = nil
    assert.is_nil(tuning.check_values(c))
    for _, ok in ipairs({ 1, 6000 }) do
      c = tuning.copy(v)
      c.stun_ticks = ok
      assert.is_true(tuning.check_values(c))
    end
  end)

  it("rules 1 ignores the G5 keys, rules 2 covers every key", function()
    local v = tuning.copy(ACTIVE.values)
    local id1, id2 = tuning.id(v, 1, 1), tuning.id(v, 1, 2)
    assert.are_not.equal(id1, id2)
    for key in pairs(tuning.G5_KEYS) do
      local changed = tuning.copy(v)
      changed[key] = type(v[key]) == "table" and { 1, 2, 3, 4 } or v[key] + 1
      assert.are.equal(id1, tuning.id(changed, 1, 1), key)
      assert.are_not.equal(id2, tuning.id(changed, 1, 2), key)
    end
    -- a legacy key changes both
    local changed = tuning.copy(v)
    changed.player_speed = changed.player_speed + 1
    assert.are_not.equal(id1, tuning.id(changed, 1, 1))
    assert.are_not.equal(id2, tuning.id(changed, 1, 2))
  end)

  it("omitting rules means rules 1; the active tuning carries both ids", function()
    assert.are.equal(
      tuning.id(ACTIVE.values, ACTIVE.version, 1),
      tuning.id(ACTIVE.values, ACTIVE.version)
    )
    assert.are.equal("26a231f3", ACTIVE.id)
    assert.are.equal(ACTIVE.id, ACTIVE.ids[1])
    assert.are.equal(ACTIVE.ids[2], tuning.id_for(ACTIVE, 2))
    assert.are.equal(
      ACTIVE.ids[2],
      tuning.id_for({ values = ACTIVE.values, version = ACTIVE.version }, 2)
    )
  end)

  it("validates the G5 keys", function()
    local v = tuning.copy(ACTIVE.values)
    assert.is_true(tuning.check_values(v))
    for key in pairs(tuning.G5_KEYS) do
      local bad = tuning.copy(v)
      bad[key] = type(v[key]) == "table" and { 1, 2 } or 2.5
      assert.is_nil(tuning.check_values(bad), key)
      bad[key] = nil
      assert.is_nil(tuning.check_values(bad), key)
    end
    local bad = tuning.copy(v)
    bad.start_lives, bad.max_lives = 5, 3
    assert.is_nil(tuning.check_values(bad))
    bad = tuning.copy(v)
    bad.shovel_warning_ticks = bad.shovel_ticks + 1
    assert.is_nil(tuning.check_values(bad))
    assert.are.same({ 3, 9, 180 }, { v.start_lives, v.max_lives, v.spawn_shield_ticks })
    assert.are.same({ 100, 200, 300, 400 }, v.score_kill)
    assert.are.same({ 500, 20000, 999999, 600, 600, 1200, 180 }, {
      v.score_powerup,
      v.extra_life_score,
      v.score_max,
      v.helmet_ticks,
      v.clock_ticks,
      v.shovel_ticks,
      v.shovel_warning_ticks,
    })
  end)
end)

describe("world.new and the profile", function()
  local built = level.load_stage(1, levels.read_stage)
  local function new(opts)
    opts.arena = opts.arena or built
    opts.tuning = ACTIVE.values
    opts.players = opts.players or 2
    return sim.new(opts)
  end

  it("a rules-1 world has prog == nil, no item_kinds and the legacy hash", function()
    local w = new({ rules = 1 })
    assert.are.equal(1, w.rules)
    assert.is_nil(w.prog)
    assert.is_nil(w.item_kinds)
    assert.are.equal(sim.hash(new({})), sim.hash(w))
  end)

  it("rules 2 is accepted for campaign battlefields only", function()
    local w = new({ rules = 2 })
    assert.are.equal(2, w.rules)
    assert.is_table(w.prog)
    assert.are.same({}, w.item_kinds)
    for _, r in ipairs({ 1, 2, 3, 0 }) do
      local ok, err = pcall(sim.new, { arena = "g1_arena", tuning = ACTIVE.values, rules = r })
      assert.is_false(ok, r)
      assert.is_truthy(err:find("rules", 1, true), err)
    end
    assert.is_false(pcall(sim.new, { arena = "g1_arena", tuning = ACTIVE.values, carry = {} }))
    assert.is_nil(sim.new({ arena = "g1_arena", tuning = ACTIVE.values }).prog)
  end)

  it(
    "rules 3 builds the rules-2 world plus the stun state, and hashes apart from rules 2",
    function()
      local w2, w3 = new({ rules = 2 }), new({ rules = 3 })
      assert.are.equal(3, w3.rules)
      assert.is_table(w3.prog)
      assert.are.same({}, w3.item_kinds)
      for _, t in ipairs(w3.tanks) do
        assert.are.equal(0, t.stun)
        assert.is_false(t.stun_pending)
      end
      -- the profile participates in the hash (no claim about a finite hash)
      assert.are_not.equal(sim.hash(w2), sim.hash(w3))
      assert.are.equal(sim.hash(w3), sim.hash(new({ rules = 3 })))
      -- carry and item_kinds are accepted under rules 3 as under rules 2
      local c = { carry(2, 100, 1), carry(3, 0, 0) }
      local w = new({ rules = 3, carry = c, item_kinds = { "helmet" } })
      assert.are.same({ "helmet" }, w.item_kinds)
      assert.are.equal(2, w.prog.players[1].lives)
    end
  )

  it("validates carry and item_kinds, copying item_kinds", function()
    local kinds = { "helmet", "shovel" }
    local w = new({ rules = 2, item_kinds = kinds })
    assert.are.same({ "helmet", "shovel" }, w.item_kinds)
    kinds[1] = "tank"
    assert.are.same({ "helmet", "shovel" }, w.item_kinds)
    new({ rules = 2, carry = { carry(2, 100, 1), carry(0, 50, 0) } })
    local function bad(opts)
      opts.rules = opts.rules or 2
      assert.is_false(pcall(new, opts))
    end
    bad({ carry = { carry(2, 100, 1) } }) -- 2P needs both slots
    bad({ carry = { carry(0, 0, 0), carry(0, 0, 0) } }) -- nobody alive
    bad({ carry = { carry(2, 100, 1), carry(1, 0, 0) }, player_level = 1 })
    bad({ item_kinds = { "star", "star", "star", "star" } })
    bad({ item_kinds = { "gun" } })
    bad({ rules = 1, carry = { carry(2, 100, 1), carry(1, 0, 0) } })
    bad({ rules = 1, item_kinds = { "star" } })
  end)
end)

describe("replay header: rules", function()
  it("an absent rules means rules 1 and runs under the rules-1 id", function()
    local r = stage_replay()
    r.rules = nil
    r.tuning_id = ACTIVE.ids[1]
    assert.is_true(replay.check(r))
    assert.is_table(replay.run(r, ACTIVE, OPTS))
    -- an explicit 1 is the same
    r.rules = 1
    assert.is_table(replay.run(r, ACTIVE, OPTS))
    assert.are.equal(1, replay.rules_of(r))
  end)

  it("a rules-2 stage replay checks the per-profile tuning id", function()
    local r = stage_replay()
    assert.is_true(replay.check(r))
    assert.is_table(replay.run(r, ACTIVE, OPTS))
    r.tuning_id = ACTIVE.ids[1]
    local res, err = replay.run(r, ACTIVE, OPTS)
    assert.is_nil(res)
    assert.matches("tuning_id mismatch", err)
    assert.matches(ACTIVE.ids[2], err)
    local legacy = stage_replay({ rules = 1, tuning_id = ACTIVE.ids[2] })
    res, err = replay.run(legacy, ACTIVE, OPTS)
    assert.is_nil(res)
    assert.matches("tuning_id mismatch", err)
  end)

  it(
    "a rules-3 stage replay checks the rules-3 tuning id and accepts carry and item_kinds",
    function()
      local r = stage_replay({ rules = 3, tuning_id = ACTIVE.ids[3] })
      r.carry = { carry(2, 100, 1), carry(3, 0, 0) }
      r.item_kinds = { "star" }
      assert.is_true(replay.check(r))
      local res = assert(replay.run(r, ACTIVE, OPTS))
      assert.are.equal(3, res.world.rules)
      for _, id in ipairs({ ACTIVE.ids[1], ACTIVE.ids[2] }) do
        local bad, err = replay.run(stage_replay({ rules = 3, tuning_id = id }), ACTIVE, OPTS)
        assert.is_nil(bad)
        assert.matches("tuning_id mismatch", err)
        assert.matches(ACTIVE.ids[3], err)
      end
    end
  )

  it("arena replays must not carry rules, whatever its value", function()
    for _, v in ipairs({ 1, 2, 3 }) do
      local r = load("movement_tour")
      r.rules = v
      local ok, err = replay.check(r)
      assert.is_nil(ok)
      assert.matches("arena replay must not carry rules", err)
    end
    local r = load("movement_tour")
    r.carry = { carry(3, 0, 0) }
    assert.is_nil(replay.check(r))
    r = load("movement_tour")
    r.item_kinds = { "star" }
    assert.is_nil(replay.check(r))
  end)

  it("a rules-2 replay without stage is not a replay", function()
    local r = load("movement_tour")
    r.rules = 2
    assert.is_nil(replay.check(r))
  end)

  it("carry and item_kinds are not allowed under rules 1", function()
    local c = { carry(3, 0, 0), carry(3, 0, 0) }
    for _, extra in ipairs({ { carry = c }, { item_kinds = { "star" } } }) do
      for _, v in ipairs({ 1, false }) do
        local r = stage_replay(extra)
        r.rules = v or nil -- absent and explicit 1
        r.tuning_id = ACTIVE.ids[1]
        local ok, err = replay.check(r)
        assert.is_nil(ok)
        assert.matches("belong to rules 2", err)
      end
    end
  end)
end)

describe("replay header: carry", function()
  local function check(c, extra)
    local r = stage_replay(extra)
    r.carry = c
    return replay.check(r)
  end
  local ok2 = function()
    return { carry(2, 3400, 1, { 12, 4, 1, 0 }, 2), carry(3, 2100, 0, { 8, 3, 1, 0 }, 1) }
  end

  it("accepts the Appendix B shape and runs it", function()
    assert.is_true(check(ok2()))
    local r = stage_replay()
    r.carry = ok2()
    local res = assert(replay.run(r, ACTIVE, OPTS))
    assert.are.equal(90, res.world.tick)
  end)

  it("accepts an out player and a 1P carry with exactly slot 1", function()
    assert.is_true(check({ carry(2, 10, 3), carry(0, 500, 0) }))
    local r = load("stage02_loss") -- a 1P stage replay
    r.rules, r.tuning_id, r.carry = 2, ACTIVE.ids[2], { carry(3, 0, 2) }
    assert.is_true(replay.check(r))
    r.carry = { carry(3, 0, 2), carry(3, 0, 2) }
    assert.is_nil(replay.check(r)) -- keys must be exactly the participating slots
  end)

  it("rejects the wrong slots", function()
    assert.is_nil(check({ carry(2, 0, 0) })) -- 2P missing slot 2
    assert.is_nil(check({ [2] = carry(2, 0, 0) }))
    assert.is_nil(check({ carry(2, 0, 0), carry(2, 0, 0), carry(2, 0, 0) }))
    assert.is_nil(check({ [1] = carry(2, 0, 0), [2] = carry(2, 0, 0), [3] = carry(2, 0, 0) }))
    assert.is_nil(check({ [1] = carry(2, 0, 0), [2] = carry(2, 0, 0), x = carry(2, 0, 0) }))
    assert.is_nil(check("carry"))
    assert.is_nil(check({}))
  end)

  it("rejects out-of-range and ill-typed values", function()
    local max = ACTIVE.values
    local cases = {
      carry(max.max_lives + 1, 0, 0),
      carry(-1, 0, 0),
      carry(1.5, 0, 0),
      carry(2, max.score_max + 1, 0),
      carry(2, -1, 0),
      carry(2, 1.5, 0),
      carry(2, 0, 4),
      carry(2, 0, -1),
      carry(2, 0, 0.5),
      carry(2, 0, 0, { 0, 0, 0 }),
      carry(2, 0, 0, { 0, 0, 0, 0, 0 }),
      carry(2, 0, 0, { 0, 0, 0, -1 }),
      carry(2, 0, 0, { 0, 0, 0, max.score_max + 1 }),
      carry(2, 0, 0, { 0, 0, 0, 1.5 }),
      carry(2, 0, 0, { 0, 0, 0, "1" }),
      carry(2, 0, 0, nil, -1),
      carry(2, 0, 0, nil, max.score_max + 1),
      carry(2, 0, 0, nil, 0.5),
      carry(2, 0, 0, { x = 1 }),
      { lives = 2, score = 0, level = 0, kills = { 0, 0, 0, 0 } }, -- pickups missing
      { score = 0, level = 0, kills = { 0, 0, 0, 0 }, pickups = 0 }, -- lives missing
    }
    for i, bad in ipairs(cases) do
      assert.is_nil(check({ bad, carry(2, 0, 0) }), i)
    end
    -- the boundaries themselves are fine
    assert.is_true(check({
      carry(max.max_lives, max.score_max, 3, { 0, 1, max.score_max, 7 }, max.score_max),
      carry(0, 0, 0),
    }))
  end)

  it("requires level 0 when lives = 0", function()
    assert.is_nil(check({ carry(0, 100, 1), carry(2, 0, 0) }))
    assert.is_true(check({ carry(0, 100, 0), carry(2, 0, 0) }))
  end)

  it("rejects unknown fields", function()
    local c = carry(2, 0, 0)
    c.shield = 5
    assert.is_nil(check({ c, carry(2, 0, 0) }))
    c = carry(2, 0, 0)
    c.next_extra = 20000
    assert.is_nil(check({ carry(2, 0, 0), c }))
  end)

  it("needs at least one participating slot with lives >= 1", function()
    local ok, err = check({ carry(0, 10, 0), carry(0, 20, 0) })
    assert.is_nil(ok)
    assert.matches("lives >= 1", err)
  end)

  it("is mutually exclusive with player_level", function()
    local ok, err = check(ok2(), { player_level = 2 })
    assert.is_nil(ok)
    assert.matches("mutually exclusive", err)
    -- player_level alone stays legal under rules 2
    assert.is_true(replay.check(stage_replay({ player_level = 2 })))
  end)
end)

describe("replay header: item_kinds", function()
  local function check(kinds)
    return replay.check(stage_replay({ item_kinds = kinds }))
  end

  it("accepts up to three of the six kinds, in any order, repeated", function()
    assert.is_true(check({}))
    assert.is_true(check({ "star" }))
    assert.is_true(check({ "helmet", "shovel", "clock" }))
    assert.is_true(check({ "tank", "tank", "grenade" }))
    local res =
      assert(replay.run(stage_replay({ item_kinds = { "helmet", "shovel" } }), ACTIVE, OPTS))
    assert.are.same({ "helmet", "shovel" }, res.world.item_kinds)
  end)

  it("rejects more than three, unknown kinds and non-lists", function()
    assert.is_nil(check({ "star", "star", "star", "star" }))
    assert.is_nil(check({ "gun" }))
    assert.is_nil(check({ "ship" }))
    assert.is_nil(check({ 1 }))
    assert.is_nil(check({ "Star" }))
    assert.is_nil(check({ [2] = "star" }))
    assert.is_nil(check({ "star", x = "tank" }))
    assert.is_nil(check("star"))
  end)
end)

describe("recordings carry the G5 header fields additively", function()
  local base = {
    name = "rec",
    stage = 1,
    players = 2,
    stage_id = "00000000",
    seed = 1,
    tuning_id = "26a231f3",
    tuning_version = 1,
  }

  it("a legacy recording has none of them", function()
    local rec = replay.new_recording(base)
    assert.is_nil(rec.rules)
    assert.is_nil(rec.carry)
    assert.is_nil(rec.item_kinds)
    assert.are.equal(1, rec.format)
  end)

  it("new_recording and snapshot copy rules, carry and item_kinds", function()
    local meta = {}
    for k, v in pairs(base) do
      meta[k] = v
    end
    meta.rules = 2
    meta.carry = { carry(2, 100, 1), carry(0, 0, 0) }
    meta.item_kinds = { "clock" }
    local rec = replay.new_recording(meta)
    assert.are.equal(2, rec.rules)
    assert.are.same(meta.carry, rec.carry)
    assert.are.same({ "clock" }, rec.item_kinds)
    meta.carry[1].lives = 9
    assert.are.equal(2, rec.carry[1].lives) -- independent copy
    local w = { tick = 0 }
    local snap = replay.snapshot(rec, w)
    assert.are.equal(2, snap.rules)
    assert.are.same(rec.carry, snap.carry)
    snap.carry[1].lives = 1
    assert.are.equal(2, rec.carry[1].lives)
  end)
end)

describe("tools/update_goldens with rules", function()
  it("writes the per-profile id and passes the header through, leaving legacy ids alone", function()
    local r = stage_replay()
    r.carry = { carry(2, 100, 1), carry(3, 0, 0) }
    r.item_kinds = { "tank" }
    r.tuning_id = "00000000"
    local out = assert(update_goldens.regenerate(r, ACTIVE, OPTS))
    assert.are.equal(ACTIVE.ids[2], out.tuning_id)
    assert.are.equal(2, out.rules)
    assert.are.same(r.carry, out.carry)
    assert.are.same({ "tank" }, out.item_kinds)
    local legacy = load("stage01_win")
    legacy.tuning_id = "00000000"
    out = assert(update_goldens.regenerate(legacy, ACTIVE, OPTS))
    assert.are.equal("26a231f3", out.tuning_id)
    assert.is_nil(out.rules)
    assert.are.same(load("stage01_win"), out)
  end)
end)
