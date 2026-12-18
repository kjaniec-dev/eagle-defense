-- G5 campaign progression (G5_PLAN §4.4, §6, §7.1, §10): the stage seed, the
-- session and the carry, finish_stage, the stage chain, the reset of
-- everything that is not carried, and the replay header validation.

local sim = require("src.sim.sim")
local replay = require("src.sim.replay")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local campaign = require("src.sim.campaign")
local powerups = require("src.sim.powerups")
local validate = require("tools.validate_levels")
local S = require("tests.sim.stage_helpers")
local C = require("tests.sim.campaign_helpers")

local ACTIVE, OPTS = C.ACTIVE, C.OPTS
local TU = ACTIVE.values

local function rules2(opts)
  opts = opts or {}
  opts.rules = 2
  opts.spawner = false
  return S.world(opts)
end

local function tank(w, slot)
  return S.player(w, slot)
end

local ENVS = { "classic", "countryside", "industrial", "winter", "stronghold" }

local function chapters()
  local out = {}
  for i, env in ipairs(ENVS) do
    out[i] = { env = env, first = 10 * (i - 1) + 1, last = 10 * i }
  end
  return out
end

-- a well-formed catalog; `over` replaces fields (`false` removes one)
local function catalog(over)
  local cfg = { version = 1, stages = { 1, 2 }, target = 50, chapters = chapters() }
  for k, v in pairs(over or {}) do
    cfg[k] = v or nil
  end
  return cfg
end

local function all_files()
  return true
end

local function order(n)
  local out = {}
  for i = 1, n do
    out[i] = i
  end
  return out
end

describe("campaign order (config/campaign.lua)", function()
  it("lists existing stages in order, target 50, campaign v1 and five chapters", function()
    local cfg = require("config.campaign")
    assert.are.same(order(50), cfg.stages)
    assert.are.equal(50, cfg.target)
    assert.are.equal(1, cfg.version)
    assert.are.same(chapters(), cfg.chapters)
    assert.are.same({}, validate.check_campaign())
    assert.are.same(cfg.stages, campaign.stages())
    campaign.stages()[1] = 99 -- a copy
    assert.are.equal(1, require("config.campaign").stages[1])
  end)

  it("rejects an entry without a level file, duplicates, bad ids and bad targets", function()
    local function problem(over, exists)
      local found = validate.check_campaign(catalog(over), exists or all_files)
      assert.are.equal(1, #found)
      return found[1]
    end
    local two = function(id)
      return id <= 2
    end
    assert.matches("stage 3 has no file", problem({ stages = { 1, 2, 3 } }, two))
    assert.matches("stage 3 has no file", problem({ stages = { 1, 3 } }, two))
    assert.matches("listed twice", problem({ stages = { 1, 1 } }))
    assert.matches("non%-empty list", problem({ stages = {} }))
    assert.matches("non%-empty list", problem({ stages = false }))
    for _, bad in ipairs({ { 0 }, { 51 }, { 1.5 } }) do
      assert.matches("integer 1..50", problem({ stages = bad }))
    end
    assert.matches("target", problem({ target = 1 }))
    assert.matches("target", problem({ stages = { 1 }, target = 51 }))
    assert.matches("target", problem({ target = false }))
  end)

  it("requires position to equal the stage number (identity = position)", function()
    for _, bad in ipairs({ { 2 }, { 2, 1 }, { 1, 3 }, { 1, 2, 4 } }) do
      local ok, err = campaign.check_config(catalog({ stages = bad }), all_files)
      assert.is_nil(ok)
      assert.matches("must equal its position", err)
    end
  end)

  it("requires a positive integer content version", function()
    for _, bad in ipairs({ false, 0, -1, 1.5, "1" }) do
      local ok, err = campaign.check_config(catalog({ version = bad }), all_files)
      assert.is_nil(ok)
      assert.matches("version", err)
    end
    assert.is_true(campaign.check_config(catalog({ version = 2 }), all_files))
  end)

  it("requires the five chapters of ten stages in the approved order", function()
    local function broken(edit)
      local list = chapters()
      edit(list)
      local ok, err = campaign.check_config(catalog({ chapters = list }), all_files)
      assert.is_nil(ok)
      assert.matches("chapter", err)
    end
    broken(function(c)
      c[5] = nil
    end)
    broken(function(c)
      c[6] = { env = "classic", first = 51, last = 60 }
    end)
    broken(function(c)
      c[1].env, c[2].env = c[2].env, c[1].env
    end)
    broken(function(c)
      c[3].first = 22 -- a gap
    end)
    broken(function(c)
      c[2].last = 19
    end)
    broken(function(c)
      c[4].boss = true
    end)
    local ok, err = campaign.check_config(catalog({ chapters = false }), all_files)
    assert.is_nil(ok)
    assert.matches("chapter", err)
  end)

  it("accepts a partial catalog; the completeness rule needs all 50 (G7-F)", function()
    assert.is_true(campaign.check_config(catalog(), all_files))
    local ok, err = campaign.check_config(catalog(), all_files, { complete = true })
    assert.is_nil(ok)
    assert.matches("complete", err)
    assert.is_true(
      campaign.check_config(catalog({ stages = order(50) }), all_files, { complete = true })
    )
  end)

  it("applies the completeness rule to the production catalog by default", function()
    local cfg = require("config.campaign")
    local original = cfg.stages
    cfg.stages = order(49)
    local ok, problems = pcall(validate.check_campaign, nil, all_files)
    cfg.stages = original
    assert.is_true(ok, tostring(problems))
    assert.are.same(
      { "config/campaign.lua: campaign: not complete: 49 of 50 stages listed (all 50 required)" },
      problems
    )
  end)

  it("maps a stage number to its chapter and environment", function()
    for n = 1, 50 do
      local index, env = campaign.chapter_of(n)
      assert.are.equal(math.floor((n - 1) / 10) + 1, index)
      assert.are.equal(ENVS[index], env)
    end
    for _, bad in ipairs({ 0, 51, 1.5, "1" }) do
      assert.is_false(pcall(campaign.chapter_of, bad))
    end
  end)

  it("jumps to the first stage of the next chapter, wrapping (Shift+F6)", function()
    local function jump(stages, from)
      return campaign.next_chapter_stage({ stages = stages }, from)
    end
    local full = order(50)
    assert.are.equal(11, jump(full, 1))
    assert.are.equal(11, jump(full, 10))
    assert.are.equal(21, jump(full, 11))
    assert.are.equal(31, jump(full, 29))
    assert.are.equal(41, jump(full, 40))
    assert.are.equal(1, jump(full, 41))
    assert.are.equal(1, jump(full, 50))
    -- a partial catalog: the first listed stage of a later chapter, else the first
    assert.are.equal(1, jump({ 1, 2 }, 1))
    assert.are.equal(1, jump({ 1, 2 }, 2))
    assert.are.equal(11, jump(order(12), 5))
    assert.are.equal(1, jump(order(12), 11))
  end)

  it("runs a 50-entry order to its end and wraps F6 from 50 to 1", function()
    local s = campaign.new_session({
      values = TU,
      stage = 49,
      players = 1,
      stages = order(50),
    })
    assert.are.equal(50, campaign.next_stage(s))
    s.stage = 50
    assert.is_nil(campaign.next_stage(s))
    assert.are.equal(1, campaign.cycle_stage(s, 50))
  end)
end)

describe("stage_seed", function()
  it("is deterministic, never zero and depends on both inputs", function()
    assert.are.equal(campaign.stage_seed(1, 2), campaign.stage_seed(1, 2))
    assert.are_not.equal(campaign.stage_seed(1, 1), campaign.stage_seed(1, 2))
    assert.are_not.equal(campaign.stage_seed(1, 1), campaign.stage_seed(2, 1))
    for seed = 0, 300 do
      for stage = 1, 50 do
        local v = campaign.stage_seed(seed, stage)
        assert.is_true(v >= 1 and v < 4294967296 and v == math.floor(v))
      end
    end
    assert.is_false(pcall(campaign.stage_seed, 1.5, 1))
    assert.is_false(pcall(campaign.stage_seed, 1, 0))
  end)

  it("maps a zero hash to 1", function()
    local hash = require("src.core.hash")
    local real_new = hash.new
    hash.new = function()
      local h = {}
      function h:int()
        return self
      end
      function h:value()
        return 0
      end
      return h
    end
    local ok, v = pcall(campaign.stage_seed, 1, 1)
    hash.new = real_new
    assert.is_true(ok)
    assert.are.equal(1, v)
  end)

  it("is independent of the path: stage 02 has one seed from stage 01 or directly", function()
    local viaone = C.session({ seed = 7, stage = 1 })
    local res = campaign.finish_stage((function()
      local w = rules2({ players = 2, seed = 1 })
      w.outcome = "victory" -- a finished stage (only the session cares here)
      w.stage = 1
      return w
    end)())
    assert.are.equal(2, campaign.advance(viaone, res))
    local direct = C.session({ seed = 7, stage = 2 })
    assert.are.equal(campaign.world_opts(direct).seed, campaign.world_opts(viaone).seed)
    assert.are.equal(campaign.stage_seed(7, 2), campaign.world_opts(viaone).seed)
    -- a different campaign seed is a different stage seed
    assert.are_not.equal(
      campaign.world_opts(C.session({ seed = 8, stage = 2 })).seed,
      campaign.world_opts(direct).seed
    )
  end)
end)

describe("session", function()
  it("starts fresh from the tuning and the dev entry", function()
    local s = C.session({ players = 2 })
    assert.are.equal(1, s.stage)
    assert.are.equal(1, s.entry_stage)
    assert.are.same({ lives = TU.start_lives, score = 0, level = 0 }, s.start)
    for slot = 1, 2 do
      assert.are.same(S.carry(TU.start_lives, 0, 0), s.carry[slot])
    end
    local dev = C.session({
      players = 1,
      stage = 2,
      lives = 1,
      score = 19800,
      level = 3,
      item_kinds = { "helmet", "shovel" },
    })
    assert.are.same(S.carry(1, 19800, 3), dev.carry[1])
    assert.is_nil(dev.carry[2])
    assert.are.same({ "helmet", "shovel" }, dev.item_kinds)
    assert.are.same({ "helmet", "shovel" }, campaign.world_opts(dev).item_kinds)
    assert.is_nil(campaign.world_opts(C.session()).item_kinds)
  end)

  it("rejects an invalid start", function()
    local function new(o)
      o.values, o.players, o.stage = TU, o.players or 1, o.stage or 1
      return campaign.new_session(o)
    end
    assert.is_false(pcall(new, { lives = TU.max_lives + 1 }))
    assert.is_false(pcall(new, { level = 4 }))
    assert.is_false(pcall(new, { score = TU.score_max + 1 }))
    assert.is_false(pcall(new, { stage = 51 })) -- not in the campaign order
    assert.is_false(pcall(new, { players = 3 }))
    assert.is_false(pcall(new, { item_kinds = { "gun" } }))
    assert.is_false(pcall(new, { item_kinds = { "star", "star", "star", "star" } }))
  end)

  it("restarts fresh at the entry stage, keeping the seed, dev entry and drop kinds", function()
    local s = C.session({ seed = 3, lives = 2, item_kinds = { "tank" } })
    s.stage = 2
    s.carry[1].score = 4000
    local r = campaign.restart(s, TU)
    assert.are.equal(1, r.stage)
    assert.are.equal(3, r.seed)
    assert.are.same(S.carry(2, 0, 0), r.carry[1])
    assert.are.same({ "tank" }, r.item_kinds)
    local f6 = campaign.restart(s, TU, campaign.cycle_stage(s, s.stage))
    assert.are.equal(3, f6.stage)
    local f7 = campaign.restart(s, TU, 2, { lives = 2, score = 0, level = 3 })
    assert.are.equal(3, f7.carry[1].level)
    assert.are.equal(2, f7.entry_stage)
  end)

  it("next_stage follows the order and ends after the last stage", function()
    local s = C.session()
    for id = 1, 49 do
      s.stage = id
      assert.are.equal(id + 1, campaign.next_stage(s))
    end
    s.stage = 50
    assert.is_nil(campaign.next_stage(s))
    assert.are.equal(1, campaign.cycle_stage(s, s.stage))
  end)
end)

describe("finish_stage: the carry", function()
  it("carries lives, score, level, lifetime kills and pickups", function()
    local w = rules2({
      players = 2,
      carry = {
        [1] = S.carry(2, 3400, 1, { 12, 4, 1, 0 }, 2),
        [2] = S.carry(3, 2100, 3, { 8, 3, 1, 0 }, 1),
      },
    })
    local r = campaign.finish_stage(w)
    assert.are.equal(1, r.stage)
    assert.is_nil(r.outcome)
    assert.are.same({
      [1] = S.carry(2, 3400, 1, { 12, 4, 1, 0 }, 2),
      [2] = S.carry(3, 2100, 3, { 8, 3, 1, 0 }, 1),
    }, r.carry_out)
    -- an independent copy: nothing aliases the world's counters
    r.carry_out[1].kills[1] = 99
    assert.are.equal(12, w.prog.players[1].kills[1])
    assert.is_true(campaign.check_carry(campaign.copy_carry(r.carry_out), 2, TU))
  end)

  it("adds this stage's kills and pickups and reports the tally", function()
    local w = rules2({ players = 2 })
    local e = S.enemy(w, "power", 2560, 1600, { hold = true })
    S.unshield(w, tank(w, 1))
    S.shoot_enemy(w, 1, e)
    S.run(w, 2, nil)
    powerups.place(w, "star", tank(w, 2).x, tank(w, 2).y)
    S.run(w, 1, nil)
    local r = campaign.finish_stage(w)
    local p1, p2 = r.tally.players[1], r.tally.players[2]
    assert.are.same({ 0, 0, 1, 0 }, p1.kills)
    assert.are.same({ 0, 0, TU.score_kill[3], 0 }, p1.points)
    assert.are.equal(0, p1.pickups)
    assert.are.equal(TU.score_kill[3], p1.stage_score)
    assert.are.equal(TU.score_kill[3], p1.total_score)
    assert.are.equal(1, p2.pickups)
    assert.are.equal(TU.score_powerup, p2.pickup_points)
    assert.are.equal(TU.score_powerup, p2.stage_score)
    -- the tally equals the score gained in the stage
    assert.are.equal(w.prog.players[1].score - w.prog.players[1].entry_score, p1.stage_score)
    assert.are.same({ 0, 0, 1, 0 }, r.carry_out[1].kills)
    assert.are.equal(1, r.carry_out[2].pickups)
    assert.are.equal(1, r.carry_out[2].level) -- the Star
    assert.are.equal(0, r.tally.grenade)
  end)

  it("lists Grenade kills separately, without points", function()
    local w = rules2({ players = 1 })
    S.enemy(w, "basic", 2560, 1600, { hold = true })
    S.enemy(w, "fast", 2560, 2200, { hold = true })
    local t = tank(w, 1)
    powerups.place(w, "grenade", t.x, t.y)
    S.run(w, 2, nil)
    local r = campaign.finish_stage(w)
    assert.are.same({ 1, 1, 0, 0 }, r.tally.grenaded)
    assert.are.equal(2, r.tally.grenade)
    assert.are.equal(TU.score_powerup, r.tally.players[1].stage_score) -- no kill points
  end)

  it("carries the level of the tank at the end, 0 for one awaiting respawn", function()
    local w = rules2({ players = 1, carry = { [1] = S.carry(2, 0, 3) } })
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    assert.are.equal(3, campaign.finish_stage(w).carry_out[1].level)
    S.unshield(w, tank(w, 1))
    S.shoot_player(w, shooter, tank(w, 1))
    S.run(w, 1, nil)
    assert.is_false(tank(w, 1).present) -- awaiting respawn
    local c = campaign.finish_stage(w).carry_out[1]
    assert.are.equal(1, c.lives)
    assert.are.equal(0, c.level)
  end)

  it("keeps an out player out: lives 0, level 0, no tank in the next world", function()
    local carry = { [1] = S.carry(1, 500, 0, { 1, 0, 0, 0 }), [2] = S.carry(0, 800, 0) }
    local w = rules2({ players = 2, carry = carry })
    assert.is_nil(tank(w, 2))
    local r = campaign.finish_stage(w)
    assert.are.same(S.carry(0, 800, 0), r.carry_out[2])
    -- player 1 loses its last life during the stage
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    S.unshield(w, tank(w, 1))
    S.shoot_player(w, shooter, tank(w, 1))
    S.run(w, 1, nil)
    assert.are.equal("defeat", w.outcome) -- every player out
    local res = campaign.finish_stage(w)
    assert.are.equal("defeat", res.outcome)
    assert.are.equal("players_out", res.reason)
    assert.are.equal(0, res.carry_out[1].lives)
    assert.is_nil(campaign.check_carry(res.carry_out, 2, TU)) -- no next stage to enter
    -- the next world of a surviving partner keeps the out slot out
    local nxt = rules2({
      players = 2,
      carry = { [1] = S.carry(2, 500, 1), [2] = r.carry_out[2] },
    })
    assert.is_nil(tank(nxt, 2))
    assert.is_true(nxt.prog.players[2].out)
    S.run(nxt, 30, nil)
    assert.is_nil(tank(nxt, 2))
  end)

  it("reports the defeat reason: the HQ wins over players_out", function()
    local w = rules2({ players = 1 })
    w.hq.alive = false
    w.outcome = "defeat"
    assert.are.equal("hq_destroyed", campaign.finish_stage(w).reason)
    w.hq.alive = true
    assert.are.equal("players_out", campaign.finish_stage(w).reason)
    w.outcome = "victory"
    assert.is_nil(campaign.finish_stage(w).reason)
  end)

  it("needs a rules-2 stage world", function()
    assert.is_false(pcall(campaign.finish_stage, S.world({ players = 1 })))
  end)
end)

describe("the next stage's world: what is not carried", function()
  it("resets shields, Clock, Shovel, power-up, item stream, counters and capped", function()
    local w = rules2({
      players = 2,
      seed = 5,
      item_kinds = { "tank" },
      carry = {
        [1] = S.carry(2, TU.score_max - 100, 2, { 5, 0, 0, 0 }, 1),
        [2] = S.carry(3, 0, 1),
      },
    })
    -- play: a Helmet (shield 600), the Clock, the Shovel, an uncollected power-up and a
    -- capped score, each through the real rules
    local t1 = tank(w, 1)
    powerups.place(w, "helmet", t1.x, t1.y)
    S.run(w, 1, nil)
    powerups.place(w, "clock", t1.x, t1.y)
    S.run(w, 1, nil)
    powerups.place(w, "shovel", t1.x, t1.y)
    S.run(w, 1, nil)
    local e = S.enemy(w, "power", 2560, 1600, { hold = true })
    S.shoot_enemy(w, 1, e)
    S.run(w, 2, nil)
    powerups.place(w, "tank", 1500, 1500)
    assert.is_true(w.prog.players[1].capped)
    assert.is_true(w.prog.clock > 0 and w.prog.shovel.left > 0 and t1.shield > 0)
    local r = campaign.finish_stage(w)
    assert.are.equal(TU.score_max, r.carry_out[1].score)
    assert.are.equal(2, r.carry_out[1].lives)
    assert.are.equal(2, r.carry_out[1].level)
    -- the next world, built the way the app builds it
    local s = C.session({ seed = 5, item_kinds = { "tank" } })
    s.carry = r.carry_out
    s.stage = 2
    local o = campaign.world_opts(s)
    local built = require("src.sim.level").load_stage(2, require("tools.lib.levels").read_stage)
    o.arena, o.tuning = built, TU
    local nxt = sim.new(o)
    local fresh = C.progression(nxt)
    assert.are.equal(0, fresh.clock)
    assert.are.equal(0, fresh.shovel_left)
    assert.are.same(
      { "idle", "idle", "idle", "idle", "idle", "idle", "idle", "idle" },
      fresh.blocks
    )
    assert.is_false(fresh.powerup)
    assert.are.equal(1, fresh.next_powerup_id)
    assert.are.equal(0, fresh.carriers_spawned)
    assert.are.equal(0, fresh.drops)
    assert.are.same({ 0, 0, 0, 0 }, fresh.grenaded)
    assert.are.same({ "tank" }, fresh.item_kinds)
    for slot = 1, 2 do
      local p = fresh.players[slot]
      assert.is_false(p.capped)
      assert.are.same({ 0, 0, 0, 0 }, p.stage_kills)
      assert.are.equal(0, p.stage_pickups)
      assert.are.equal(p.score, p.entry_score)
      assert.are.equal(20000 * (math.floor(p.score / 20000) + 1), p.next_extra)
      assert.are.equal(TU.spawn_shield_ticks, fresh.tanks[slot].shield) -- not the Helmet's 600
    end
    assert.are.equal(2, fresh.tanks[1].level)
    -- the item stream is re-seeded from the stage seed, not continued
    local o2 = campaign.world_opts(s)
    o2.arena, o2.tuning = built, TU
    local twin = sim.new(o2)
    assert.are.equal(C.progression(twin).rng, fresh.rng)
    assert.are.equal(sim.hash(twin), sim.hash(nxt))
  end)
end)

describe("the stage chain", function()
  local function chain()
    local s1 = C.session({ seed = C.CHAIN_SEED, stage = 1, players = 2 })
    local rec1, w1 = C.play(s1)
    return s1, rec1, w1
  end

  it(
    "stage 01's replay yields the carry in stage 02's header, and stage 02 runs from it",
    function()
      local s, rec1, w1 = chain()
      assert.are.equal("victory", w1.outcome)
      -- 1. run the recording; its final world gives carry_out
      local run1 = assert(replay.run(rec1, ACTIVE, OPTS))
      assert.are.equal(sim.hash(w1), run1.final)
      local res = campaign.finish_stage(run1.world)
      assert.are.same(campaign.finish_stage(w1), res)
      assert.are.equal("victory", res.outcome)
      -- the stage is interesting: an out player, an upgrade and a pickup are carried
      assert.are.equal(0, res.carry_out[2].lives)
      assert.are.equal(0, res.carry_out[2].level)
      assert.is_true(res.carry_out[1].lives >= 1)
      -- 2. the session moves on; the new header carries exactly carry_out
      assert.are.equal(2, campaign.advance(s, res))
      local rec2, w2 = C.play(s, 1200)
      assert.are.same(res.carry_out, rec2.carry)
      assert.are.equal(2, rec2.stage)
      assert.are.equal(2, rec2.rules)
      assert.are.equal(campaign.stage_seed(C.CHAIN_SEED, 2), rec2.seed)
      assert.is_nil(rec2.player_level)
      -- 3. stage 02 replays alone from its header (also through a file round trip)
      assert.is_true(replay.verify(rec2, ACTIVE, OPTS))
      local file = assert(serialize.decode(serialize.encode(rec2)))
      assert.is_true(replay.verify(file, ACTIVE, OPTS))
      local run2 = assert(replay.run(rec2, ACTIVE, OPTS))
      assert.are.equal(sim.hash(w2), run2.final)
      -- the out player stayed out through the whole of stage 02
      assert.is_nil(tank(run2.world, 2))
      assert.is_true(run2.world.prog.players[2].out)
    end
  )

  it(
    "a world built from the header equals the world built by continuing, field by field",
    function()
      local s, rec1, w1 = chain()
      local res = campaign.finish_stage(assert(replay.run(rec1, ACTIVE, OPTS)).world)
      campaign.advance(s, res)
      local rec2 = C.begin(s)
      -- (a) built from the stage-02 header (what a replay does)
      local built = require("src.sim.level").load_stage(2, require("tools.lib.levels").read_stage)
      local from_header = sim.new({
        arena = built,
        tuning = TU,
        seed = rec2.seed,
        players = rec2.players,
        rules = rec2.rules,
        carry = rec2.carry,
        item_kinds = rec2.item_kinds,
      })
      -- (b) built by the session's continue
      local o = campaign.world_opts(s)
      o.arena, o.tuning = built, TU
      local from_session = sim.new(o)
      local a, b = C.progression(from_header), C.progression(from_session)
      assert.are.same(a, b)
      assert.are.equal(sim.hash(from_header), sim.hash(from_session))
      -- (c) against the world reached by playing stage 01: every carried field
      local old = C.progression(w1)
      for slot = 1, 2 do
        local from, to = old.players[slot], a.players[slot]
        assert.are.equal(from.lives, to.lives)
        assert.are.equal(from.out, to.out)
        assert.are.equal(from.score, to.score)
        assert.are.same(from.kills, to.kills)
        assert.are.equal(from.pickups, to.pickups)
        assert.are.equal(from.score, to.entry_score) -- derived
        assert.are.same({ 0, 0, 0, 0 }, to.stage_kills)
        assert.are.equal(0, to.stage_pickups)
        assert.is_false(to.capped)
      end
      assert.are.equal(old.tanks[1].level, a.tanks[1].level)
      assert.is_nil(a.tanks[2]) -- out in the carry: no tank
    end
  )

  it("a direct stage 02 entry with the same carry is the same world", function()
    local s, rec1 = chain()
    local res = campaign.finish_stage(assert(replay.run(rec1, ACTIVE, OPTS)).world)
    campaign.advance(s, res)
    local direct = C.session({ seed = C.CHAIN_SEED, stage = 2, players = 2 })
    direct.carry = campaign.copy_carry(res.carry_out)
    local a, wa = C.begin(s)
    local b, wb = C.begin(direct)
    assert.are.same(a, b)
    assert.are.equal(sim.hash(wa), sim.hash(wb))
  end)

  it("a defeat does not move the session", function()
    local s = C.session({ seed = 2, stage = 1, players = 2 })
    local _, w = C.play(s)
    assert.are.equal("defeat", w.outcome)
    local res = campaign.finish_stage(w)
    assert.is_nil(campaign.advance(s, res))
    assert.are.equal(1, s.stage)
    assert.are.same(S.carry(TU.start_lives, 0, 0), s.carry[1])
    assert.are.equal(res, s.results[1])
  end)

  it("the last stage ends the campaign", function()
    local s = C.session({ seed = 1, stage = 50, players = 1 })
    local res = campaign.finish_stage((function()
      local w = rules2({ players = 1, stage = 50 })
      w.outcome = "victory"
      return w
    end)())
    assert.are.equal(50, res.stage)
    assert.is_nil(campaign.next_stage(s))
    assert.is_nil(campaign.advance(s, res))
    assert.are.equal(50, s.stage)
    assert.are.equal(res, s.results[50])
  end)
end)

describe("replay header validation (G5_PLAN §7.1)", function()
  local function header(extra)
    local r = replay.new_recording({
      name = "hdr",
      stage = 1,
      players = 2,
      stage_id = "00000000",
      rules = 2,
      carry = { [1] = S.carry(3, 0, 0), [2] = S.carry(3, 0, 0) },
      seed = 1,
      tuning_id = tuning.id(TU, ACTIVE.version, 2),
      tuning_version = ACTIVE.version,
    })
    for k, v in pairs(extra or {}) do
      if v == false then
        r[k] = nil -- `false` removes the field
      else
        r[k] = v
      end
    end
    return r
  end

  local function bad(r, needle)
    local ok, err = replay.check(r, ACTIVE)
    assert.is_nil(ok)
    assert.is_truthy(err:find(needle, 1, true), tostring(err))
  end

  it("accepts a valid header", function()
    assert.is_true(replay.check(header(), ACTIVE))
    assert.is_true(replay.check(header({ carry = false }), ACTIVE)) -- a fresh session
    assert.is_true(replay.check(header({ item_kinds = { "star", "tank" } }), ACTIVE))
  end)

  it("rejects carry keys that are not exactly the participating slots", function()
    bad(header({ carry = { [1] = S.carry(3) } }), "slot 2 missing")
    bad(header({ carry = { [2] = S.carry(3) } }), "slot 1 missing")
    bad(
      header({ players = 1, carry = { [1] = S.carry(3), [2] = S.carry(3) } }),
      "does not participate"
    )
    bad(
      header({ carry = { [1] = S.carry(3), [2] = S.carry(3), [3] = S.carry(3) } }),
      "does not participate"
    )
    bad(header({ carry = { S.carry(3), S.carry(3), foo = S.carry(3) } }), "does not participate")
  end)

  it("rejects out-of-range values", function()
    local function with(fix)
      local c = { [1] = S.carry(3), [2] = S.carry(3) }
      fix(c[1])
      return header({ carry = c })
    end
    bad(
      with(function(c)
        c.lives = TU.max_lives + 1
      end),
      "lives"
    )
    bad(
      with(function(c)
        c.lives = -1
      end),
      "lives"
    )
    bad(
      with(function(c)
        c.score = TU.score_max + 1
      end),
      "score"
    )
    bad(
      with(function(c)
        c.score = 1.5
      end),
      "score"
    )
    bad(
      with(function(c)
        c.level = 4
      end),
      "level"
    )
    bad(
      with(function(c)
        c.kills = { 1, 2, 3 }
      end),
      "kills"
    )
    bad(
      with(function(c)
        c.kills = { 1, 2, 3, -1 }
      end),
      "kills"
    )
    bad(
      with(function(c)
        c.pickups = TU.score_max + 1
      end),
      "pickups"
    )
  end)

  it("rejects level > 0 at lives = 0 and a carry in which every player is out", function()
    bad(header({ carry = { [1] = S.carry(3), [2] = S.carry(0, 0, 2) } }), "level must be 0")
    bad(header({ carry = { [1] = S.carry(0), [2] = S.carry(0) } }), "lives >= 1")
    assert.is_true(replay.check(header({ carry = { [1] = S.carry(3), [2] = S.carry(0) } }), ACTIVE))
  end)

  it("rejects unknown fields, also of the carry", function()
    local c = { [1] = S.carry(3), [2] = S.carry(3) }
    c[1].shield = 600
    bad(header({ carry = c }), "unknown field shield")
    local c2 = { [1] = S.carry(3), [2] = S.carry(3) }
    c2[2].next_extra = 20000
    bad(header({ carry = c2 }), "unknown field next_extra")
  end)

  it("rejects carry with player_level, and carry or item_kinds under rules 1", function()
    bad(header({ player_level = 1 }), "mutually exclusive")
    bad(header({ rules = false }), "belong to rules 2")
    bad(header({ rules = 1 }), "belong to rules 2")
    bad(header({ rules = 2, carry = false, item_kinds = { "gun" } }), "unknown power-up kind")
    bad(header({ item_kinds = { "star", "star", "star", "star" } }), "at most 3")
    bad(header({ rules = false, carry = false, item_kinds = { "star" } }), "belong to rules 2")
  end)
end)

-- G5 review P2-2: item_kinds and the carry's kills are STRICT lists (keys
-- exactly 1..n). `count == #v` accepted some sparse tables and the copy with
-- ipairs then truncated or emptied the rest silently. The same validator
-- guards the world, the session and the replay header.
describe("strict list validation (G5 review P2-2)", function()
  -- invalid shapes of item_kinds, each with the reason it is invalid
  local function sparse()
    local t = {}
    t[1], t[3] = "star", "tank" -- a hole at 2
    return t
  end
  -- Keys {2, 5} (and {2, 3, 5}) assigned in order: pairs counts 2 (3) and
  -- LuaJIT's #v is 2 (3) too, so the old `count == #v` check ACCEPTED these
  -- holey tables and ipairs then yielded an empty list.
  local function fooled_length(...)
    local t = {}
    for i, k in ipairs({ ... }) do
      t[k] = i == 1 and "star" or "tank"
    end
    return t
  end
  local SHAPES = {
    { "a hole before a valid name", sparse() },
    { "a hole before an INVALID name", { [1] = "star", [3] = "gun" } },
    { "a hole at index 1", { [2] = "star" } },
    { "a hole at 1 that fools count == #v", fooled_length(2, 5) },
    { "a hole at 1 and a gap that fool count == #v", fooled_length(2, 3, 5) },
    { "a mixed key", { "star", extra = "tank" } },
    { "only a string key", { star = true } },
    { "a zero key", { [0] = "star", "tank" } },
    { "a negative key", { [-1] = "star" } },
    { "a fractional key", { [1.5] = "star" } },
    { "a non-name element", { "star", false } },
    { "a number element", { "star", 7 } },
    { "a table element", { { "star" } } },
    { "explicit false", false },
    { "a string", "star" },
    { "a number", 1 },
    { "true", true },
  }

  it("check_item_kinds accepts only exact lists of valid kinds", function()
    assert.is_true(campaign.check_item_kinds({}))
    assert.is_true(campaign.check_item_kinds({ "star" }))
    assert.is_true(campaign.check_item_kinds({ "star", "tank", "helmet" }))
    for _, shape in ipairs(SHAPES) do
      local ok, err = campaign.check_item_kinds(shape[2])
      assert.is_nil(ok, shape[1])
      assert.is_string(err, shape[1])
    end
    -- the cap still applies
    local ok, err = campaign.check_item_kinds({ "star", "star", "star", "star" })
    assert.is_nil(ok)
    assert.is_truthy(err:find("at most 3", 1, true))
  end)

  it("a hole in the carry's kills is rejected (not just a wrong length)", function()
    local function carry_with(kills)
      local c = S.carry(3)
      c.kills = kills
      return { [1] = c }
    end
    assert.is_true(campaign.check_carry(carry_with({ 1, 2, 3, 4 }), 1, TU))
    local hole = {}
    hole[1], hole[2], hole[4] = 1, 2, 4 -- three entries, #hole may be 4 or 2
    assert.is_nil((campaign.check_carry(carry_with(hole), 1, TU)))
    local fooled = {}
    fooled[2], fooled[3], fooled[4], fooled[6] = 1, 2, 3, 4 -- four entries, none at 1
    assert.is_nil((campaign.check_carry(carry_with(fooled), 1, TU)))
    assert.is_nil((campaign.check_carry(carry_with({ 1, 2, 3, 4, extra = 5 }), 1, TU)))
    assert.is_nil((campaign.check_carry(carry_with({ [1] = 1, [2] = 2, [3] = 3, [5] = 5 }), 1, TU)))
    assert.is_nil((campaign.check_carry(carry_with(false), 1, TU)))
  end)

  it("world construction rejects them instead of normalising", function()
    for _, shape in ipairs(SHAPES) do
      local ok = pcall(rules2, { item_kinds = shape[2] })
      assert.is_false(ok, shape[1])
    end
    -- absent is "no script"; a valid list is kept as given
    assert.are.same({}, rules2({}).item_kinds)
    assert.are.same({ "star", "tank" }, rules2({ item_kinds = { "star", "tank" } }).item_kinds)
  end)

  it("session construction rejects them instead of normalising", function()
    for _, shape in ipairs(SHAPES) do
      local ok = pcall(C.session, { item_kinds = shape[2] })
      assert.is_false(ok, shape[1])
    end
    assert.are.same({}, C.session({}).item_kinds)
    assert.are.same({}, C.session({ item_kinds = {} }).item_kinds)
    -- a restart carries the validated list over unchanged
    local s = C.session({ item_kinds = { "tank", "star" } })
    assert.are.same({ "tank", "star" }, campaign.restart(s, TU).item_kinds)
  end)

  it("replay validation rejects them, a valid legacy header still passes", function()
    local function header(kinds)
      local r = replay.new_recording({
        name = "hdr",
        stage = 1,
        players = 2,
        stage_id = "00000000",
        rules = 2,
        carry = { [1] = S.carry(3, 0, 0), [2] = S.carry(3, 0, 0) },
        seed = 1,
        tuning_id = tuning.id(TU, ACTIVE.version, 2),
        tuning_version = ACTIVE.version,
      })
      r.item_kinds = kinds
      return r
    end
    for _, shape in ipairs(SHAPES) do
      local ok, err = replay.check(header(shape[2]), ACTIVE)
      assert.is_nil(ok, shape[1])
      assert.is_truthy(err:find("item_kinds", 1, true), shape[1])
    end
    assert.is_true(replay.check(header(nil), ACTIVE)) -- absent: natural drops
    assert.is_true(replay.check(header({}), ACTIVE))
    assert.is_true(replay.check(header({ "shovel", "star", "helmet" }), ACTIVE))
    -- a hole in the header's carry kills
    local r = header(nil)
    local hole = {}
    hole[1], hole[2], hole[4] = 0, 0, 0
    r.carry[1].kills = hole
    local ok, err = replay.check(r, ACTIVE)
    assert.is_nil(ok)
    assert.is_truthy(err:find("kills", 1, true))
  end)

  it("the committed rules-2 replay fixture still verifies (legacy behaviour unchanged)", function()
    local r = require("tests.fixtures.replays.stage02_g5_carry")
    assert.is_true(replay.check(r, ACTIVE))
  end)
end)
