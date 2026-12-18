-- The campaign session in the app state (G5_PLAN §6, §9, §10): rules 2 is the
-- live default of a stage, the phases play / tally / over / complete are app
-- state only, continue builds a NEW world from the carry, the dev selectors
-- F2 / F6 / F7 and R, the dev entry (--lives/--score/--level/--powerups)
-- recorded and replayable, F8 saving one stage with its ENTRY carry, and the
-- prepared successor behind the overlay. The stages are really played, by
-- the deterministic stage bot driving the app state tick by tick.

local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local fs = require("tools.lib.fs")
local args = require("src.app.args")
local replay = require("src.sim.replay")
local sim = require("src.sim.sim")
local tuning = require("src.sim.tuning")
local campaign = require("src.sim.campaign")
local arena_state = require("src.app.states.arena")
local bot = require("src.app.stage_bot")
local C = require("tests.sim.campaign_helpers")

local ACTIVE, OPTS = C.ACTIVE, C.OPTS
local TU = ACTIVE.values

-- The tank level of a slot in a world.
local function level_of(w, slot)
  return require("tests.sim.stage_helpers").player(w, slot).level
end

local function idle()
  return {
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  }
end

local function fire_frame(slot)
  local f = idle()
  f[slot].fire, f[slot].fire_pressed = true, true
  return f
end

-- An app state in stage mode; ctx fields as app.lua sets them (rules absent:
-- the live default, rules 2).
local function new_state(stage, players, extra)
  local ctx = {
    stage = stage,
    players = players,
    rules = 2, -- these specs are the G5 (rules 2) flow; rules 3 has its own describe below
    saved = {},
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
    quit = function() end,
  }
  ctx.save_replay = function(rec)
    ctx.saved[#ctx.saved + 1] = rec
    return "mem:" .. #ctx.saved
  end
  for k, v in pairs(extra or {}) do
    ctx[k] = v
  end
  local st = arena_state.new(ctx)
  st:enter()
  return st, ctx
end

-- Plays with the stage bot until `done(st)` or `limit` ticks.
local function play(st, done, limit)
  local state = bot.new()
  for _ = 1, limit or 30000 do
    if done(st) then
      return
    end
    st:tick(bot.frame(state, st.world))
  end
  error("play: condition not reached")
end

local function until_phase(st, phase, limit)
  play(st, function(s)
    return s.phase == phase
  end, limit)
end

local function ticks(st, n)
  for _ = 1, n do
    st:tick(idle())
  end
end

describe("campaign flow (rules 2)", function()
  local seed0

  before_each(function()
    seed0 = arena_state.SEED
    arena_state.SEED = C.CHAIN_SEED -- 2P stage 01: a victory with P2 out, P1 level 1
  end)

  after_each(function()
    arena_state.SEED = seed0
  end)

  describe("the live default", function()
    it(
      "ends the 120-tick stage smoke script with the rules-2 outcome tools/smoke.sh pins",
      function()
        -- the real default seed: the pin is what the real app reports
        arena_state.SEED = seed0
        local st = new_state(1, 2)
        for tick = 1, 120 do
          st:tick(args.stage_smoke_frame(tick))
        end
        local info = st:smoke_info()
        local line = ("p1=%s p2=%s hash=%s"):format(info.p1, info.p2, info.hash)
        local src = fs.read("tools/lib/smoke_expect.sh")
        assert.are.equal(src:match('SMOKE_EXPECT_STAGE01_R2_120="([^"]+)"'), line)
        assert.are.equal("stage01-2p", info.arena)
        -- a different profile: the frozen rules-1 pin differs (hash only)
        assert.are_not.equal(src:match('SMOKE_EXPECT_STAGE01_120="([^"]+)"'), line)
      end
    )

    it("runs a stage under rules 2 with a session, a carry header and its own seed", function()
      local st = new_state(1, 2)
      assert.are.equal(2, st.rules)
      assert.are.equal(2, st.world.rules)
      assert.is_not_nil(st.world.prog)
      assert.are.equal("play", st.phase)
      local h = st.recording.header
      assert.are.equal(2, h.rules)
      assert.are.same(C.session({ seed = C.CHAIN_SEED }).carry, h.carry)
      assert.is_nil(h.player_level)
      assert.is_nil(h.item_kinds)
      assert.are.equal(campaign.stage_seed(C.CHAIN_SEED, 1), h.seed)
      assert.are.equal(tuning.id(TU, ACTIVE.version, 2), h.tuning_id)
      assert.are.equal(1, st.session.stage)
      assert.is_false(h.debug_tuned)
    end)

    it("--rules=1 runs the frozen G4 rules: no session, no tally, a legacy recording", function()
      local st = new_state(1, 2, { rules = 1 })
      assert.are.equal(1, st.rules)
      assert.is_nil(st.world.prog)
      assert.is_nil(st.session)
      local h = st.recording.header
      assert.is_nil(h.rules)
      assert.is_nil(h.carry)
      assert.are.equal(arena_state.SEED, h.seed)
      assert.are.equal(ACTIVE.id, h.tuning_id)
      assert.are.equal(tuning.load().values.arena_player_level, h.player_level)
      play(st, function(s)
        return s.world.outcome
      end)
      st:tick(idle())
      assert.is_nil(st.overlay)
      assert.is_nil(st.phase)
      -- R restarts as in G4; fire does not continue
      local w = st.world
      st:tick(fire_frame(1))
      assert.are.equal(w, st.world)
      st:keypressed("r")
      assert.are_not.equal(w, st.world)
      assert.are.equal(0, st.world.tick)
    end)

    it("arenas are untouched: no rules, no session", function()
      local st = new_state(nil, nil, { arena = "g2_terrain" })
      assert.is_nil(st.rules)
      assert.is_nil(st.session)
      assert.is_nil(st.world.prog)
      st:keypressed("r")
      st:keypressed("return")
      assert.are.equal(0, st.world.tick)
    end)
  end)

  describe("victory -> tally -> the next stage", function()
    local function tally_state(extra)
      local st, ctx = new_state(1, 2, extra)
      until_phase(st, "tally")
      return st, ctx
    end

    it("shows the tally of the finished stage and ignores the input for 90 ticks", function()
      local st = tally_state()
      local w = st.world
      assert.are.equal("victory", w.outcome)
      local o = st.overlay
      assert.are.equal("tally", o.kind)
      assert.are.equal(1, o.stage)
      assert.are.equal(2, o.players)
      assert.is_false(o.ready)
      local res = campaign.finish_stage(w)
      for slot = 1, 2 do
        assert.are.same(res.tally.players[slot].kills, o.rows[slot].kills)
        assert.are.same(res.tally.players[slot].points, o.rows[slot].points)
        assert.are.equal(res.tally.players[slot].stage_score, o.rows[slot].stage_score)
        assert.are.equal(w.prog.players[slot].score, o.rows[slot].total_score)
        assert.are.equal(
          w.prog.players[slot].score - w.prog.players[slot].entry_score,
          o.rows[slot].stage_score
        )
      end
      assert.are.equal(res.tally.grenade, o.grenade)
      -- neither fire nor Enter continues before TALLY_MIN_TICKS
      for _ = 1, arena_state.TALLY_MIN_TICKS - 1 do
        st:tick(fire_frame(1))
        st:keypressed("return")
        assert.are.equal(w, st.world)
        assert.is_false(o.ready)
      end
      assert.are.equal("tally", st.phase)
      st:tick(idle()) -- the 90th tally tick: the prompt shows
      assert.is_true(o.ready)
      assert.are.equal(w, st.world)
      assert.are.equal(arena_state.TALLY_MIN_TICKS, st.phase_ticks)
    end)

    it("an out player's fire press does not continue; a present player's does", function()
      local st = tally_state()
      assert.is_true(st.world.prog.players[2].out) -- the chain seed: P2 is out
      ticks(st, arena_state.TALLY_MIN_TICKS)
      local w = st.world
      st:tick(fire_frame(2))
      assert.are.equal(w, st.world)
      st:tick(fire_frame(1))
      assert.are_not.equal(w, st.world)
    end)

    it("continue builds a NEW world from carry_out: stage 02, tick 0, the header carry", function()
      local st = tally_state()
      local old = st.world
      local res = campaign.finish_stage(old)
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      local w = st.world
      assert.are_not.equal(old, w)
      assert.are.equal(0, w.tick)
      assert.are.equal(2, w.stage)
      assert.are.equal(2, st.stage)
      assert.are.equal(2, st.session.stage)
      assert.are.equal("play", st.phase)
      assert.is_nil(st.overlay)
      assert.is_nil(w.outcome)
      assert.are.equal(campaign.stage_seed(C.CHAIN_SEED, 2), st.recording.header.seed)
      assert.are.same(res.carry_out, st.recording.header.carry)
      assert.are.equal(2, st.recording.header.stage)
      assert.are.equal(res.carry_out[1].lives, w.prog.players[1].lives)
      assert.are.equal(res.carry_out[1].level, level_of(w, 1))
      assert.is_nil(require("tests.sim.stage_helpers").player(w, 2)) -- P2 stays out
      -- the new stage's presentation and counters are fresh
      assert.are.equal(0, st.counts.shots)
      assert.are.equal(w.tick, st.pres.tick)
      -- the finished stage's world was not changed by the transition
      assert.are.equal("victory", old.outcome)
    end)

    it("Enter continues too, once the prompt shows", function()
      local st = tally_state()
      local old = st.world
      ticks(st, arena_state.TALLY_MIN_TICKS - 1)
      st:keypressed("return")
      assert.are.equal(old, st.world)
      st:tick(idle())
      st:keypressed("return")
      assert.are_not.equal(old, st.world)
      assert.are.equal(2, st.world.stage)
    end)

    it("the new stage replays alone from its header, and chains from the old recording", function()
      local st, ctx = tally_state()
      -- F8 in the tally saves the finished stage in full
      st:keypressed("f8")
      local rec1 = assert(ctx.saved[1])
      assert.are.equal(1, rec1.stage)
      assert.are.equal(2, rec1.rules)
      assert.are.same(C.session({ seed = C.CHAIN_SEED }).carry, rec1.carry) -- the entry carry
      local run1 = assert(replay.run(serialize.decode(serialize.encode(rec1)), ACTIVE, OPTS))
      assert.are.equal("victory", run1.world.outcome)
      assert.are.equal(sim.hash(st.world), run1.final)
      local res = campaign.finish_stage(run1.world)
      -- the next stage, played in the app
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      assert.are.same(res.carry_out, st.recording.header.carry)
      local state = bot.new()
      for _ = 1, 400 do
        st:tick(bot.frame(state, st.world))
      end
      st:keypressed("f8")
      local rec2 = assert(ctx.saved[2])
      assert.are.same(res.carry_out, rec2.carry)
      assert.is_true(replay.verify(serialize.decode(serialize.encode(rec2)), ACTIVE, OPTS))
    end)

    it("keeps the successor ready behind the overlay and continue only swaps", function()
      local st = tally_state()
      local prep = st.prep
      assert.is_not_nil(prep)
      -- one slice at the outcome tick, one per later tick
      assert.are.equal(2, prep.next)
      assert.is_not_nil(prep.parts.built)
      assert.is_nil(prep.parts.world)
      st:tick(idle())
      assert.are.equal(3, prep.next)
      assert.is_not_nil(prep.parts.world)
      assert.are.equal(0, prep.parts.world.tick) -- not stepped by the tally
      st:tick(idle())
      assert.are.equal(4, prep.next)
      assert.is_not_nil(prep.parts.pres)
      st:tick(idle())
      assert.are.equal(4, prep.next) -- nothing more to build
      local world, pres, recording = prep.parts.world, prep.parts.pres, prep.parts.recording
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      assert.are.equal(world, st.world) -- the pointers swapped
      assert.are.equal(pres, st.pres)
      assert.are.equal(recording, st.recording)
      assert.are.equal(0, st.world.tick)
    end)

    it("is deterministic: continuing at once or after the tally gives the same world", function()
      local early = tally_state()
      early:continue() -- the slices not built yet are built now
      local late = tally_state()
      ticks(late, arena_state.TALLY_MIN_TICKS)
      late:tick(fire_frame(1))
      assert.are.equal(sim.hash(early.world), sim.hash(late.world))
      assert.are.equal(0, early.world.tick)
      assert.are.equal(0, late.world.tick)
      -- and the world equals one built from scratch with the same arguments
      local res = campaign.finish_stage((function()
        local s = tally_state()
        return s.world
      end)())
      local s2 = C.session({ seed = C.CHAIN_SEED, stage = 1 })
      campaign.advance(s2, res)
      local _, scratch = C.begin(s2)
      assert.are.equal(sim.hash(scratch), sim.hash(late.world))
      -- the tally and the swap never touch the finished stage's simulation
      local frozen = sim.hash(late.world)
      ticks(late, 0)
      assert.are.equal(frozen, sim.hash(late.world))
    end)

    it("rebuilds the successor when the tuning changed during the tally", function()
      local st = tally_state()
      local prepared = st.prep.parts.world
      st.edit.values.player_speed = st.edit.values.player_speed + 1
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      assert.are_not.equal(prepared, st.world)
      assert.are.equal(st.edit.values.player_speed, st.world.tuning.player_speed)
      assert.is_true(st.recording.header.debug_tuned)
    end)

    it("applies the flash mode chosen during the tally to the swapped presentation", function()
      local st = tally_state()
      st:keypressed("f10") -- full -> reduced
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      assert.are.equal("reduced", st.pres.fx.flash)
    end)
  end)

  describe("the campaign end and defeat", function()
    it("victory on the last stage ends the campaign: complete overlay, R restarts", function()
      local st = new_state(1, 2)
      st.session.stages = { 1 } -- stage 01 is the last stage
      until_phase(st, "complete")
      local o = st.overlay
      assert.are.equal("campaign_complete", o.kind)
      assert.are.equal(2, o.players)
      local res = campaign.finish_stage(st.world)
      assert.are.equal(res.carry_out[1].score, o.scores[1])
      assert.are.same(res.carry_out[1].kills, o.kills[1])
      assert.is_nil(st.prep)
      -- fire and Enter do nothing
      local w = st.world
      ticks(st, arena_state.TALLY_MIN_TICKS + 5)
      st:tick(fire_frame(1))
      st:keypressed("return")
      assert.are.equal(w, st.world)
      -- R: a new session at the entry stage with fresh lives
      st:keypressed("r")
      assert.are_not.equal(w, st.world)
      assert.are.equal("play", st.phase)
      assert.are.equal(0, st.world.tick)
      assert.are.same(C.session({ seed = C.CHAIN_SEED }).carry, st.recording.header.carry)
    end)

    it("defeat shows game over; only R restarts, with fresh lives and score", function()
      arena_state.SEED = 2 -- a stage 01 defeat in 2P
      local st = new_state(1, 2)
      until_phase(st, "over")
      local o = st.overlay
      assert.are.equal("game_over", o.kind)
      assert.are.equal(campaign.finish_stage(st.world).reason, o.reason)
      assert.is_truthy(o.reason == "hq_destroyed" or o.reason == "players_out")
      assert.are.equal(1, o.stage)
      assert.are.equal(st.world.prog.players[1].score, o.scores[1])
      assert.is_nil(st.prep)
      local w = st.world
      ticks(st, arena_state.TALLY_MIN_TICKS + 5)
      st:tick(fire_frame(1))
      st:keypressed("return")
      assert.are.equal(w, st.world)
      st:keypressed("r")
      assert.are_not.equal(w, st.world)
      assert.are.equal(0, st.world.tick)
      assert.are.equal(TU.start_lives, st.world.prog.players[1].lives)
      assert.are.equal(0, st.world.prog.players[1].score)
      assert.is_nil(st.overlay)
      -- R mid-play does nothing
      local w2 = st.world
      st:keypressed("r")
      assert.are.equal(w2, st.world)
    end)

    it("F8 after a defeat saves the finished stage in full", function()
      arena_state.SEED = 2
      local st, ctx = new_state(1, 2)
      until_phase(st, "over")
      ticks(st, 30)
      st:keypressed("f8")
      local rec = ctx.saved[1]
      assert.is_true(replay.verify(serialize.decode(serialize.encode(rec)), ACTIVE, OPTS))
      local run = assert(replay.run(rec, ACTIVE, OPTS))
      assert.are.equal("defeat", run.world.outcome)
    end)
  end)

  -- G5 review P2-1: R after a Game Over / the campaign end is a NEW CAMPAIGN
  -- (default lives, score 0, level 0, fresh statistics) at the session's
  -- entry stage, whatever the dev entry started the first session with.
  describe("R begins a fresh campaign (G5 review P2-1)", function()
    local DEV = { lives = 1, score = 19800, level = 3 }

    -- idle until the stage is lost
    local function lose(st)
      for _ = 1, 30000 do
        if st.phase == "over" then
          return
        end
        st:tick(idle())
      end
      error("lose: no defeat")
    end

    local function assert_fresh_campaign(st, stage, seed)
      local fresh = campaign.default_start(TU)
      assert.are.same({ lives = TU.start_lives, score = 0, level = 0 }, fresh)
      assert.are.same(fresh, st.session.start)
      assert.are.equal(stage, st.session.entry_stage)
      assert.are.equal(stage, st.session.stage)
      assert.are.equal(stage, st.stage)
      assert.are.equal("play", st.phase)
      assert.is_nil(st.overlay)
      assert.are.equal(0, st.world.tick)
      assert.are.same(
        C.session({ seed = seed, stage = stage, players = st.players }).carry,
        st.session.carry
      )
      -- the recording header
      local h = st.recording.header
      assert.are.equal(2, h.rules)
      assert.are.equal(stage, h.stage)
      assert.are.same(st.session.carry, h.carry)
      for slot = 1, st.players do
        assert.are.same(
          { lives = TU.start_lives, score = 0, level = 0, kills = { 0, 0, 0, 0 }, pickups = 0 },
          h.carry[slot]
        )
      end
      assert.are.equal(campaign.stage_seed(seed, stage), h.seed) -- seeds stay deterministic
      -- and the world
      local p = st.world.prog.players
      for slot = 1, st.players do
        assert.are.equal(TU.start_lives, p[slot].lives)
        assert.are.equal(0, p[slot].score)
        assert.are.equal(0, p[slot].pickups)
        assert.are.same({ 0, 0, 0, 0 }, p[slot].kills)
        assert.are.equal(0, level_of(st.world, slot))
      end
    end

    it("after Game Over: lives=1 score=19800 level=3 -> default lives, 0, level 0", function()
      local st = new_state(1, 1, DEV)
      assert.are.equal(1, st.world.prog.players[1].lives)
      assert.are.equal(3, level_of(st.world, 1))
      lose(st)
      assert.are.equal("game_over", st.overlay.kind)
      st:keypressed("r")
      assert_fresh_campaign(st, 1, C.CHAIN_SEED)
      assert.is_nil(st.recording.header.item_kinds)
      -- R mid-play does nothing
      local w = st.world
      st:keypressed("r")
      assert.are.equal(w, st.world)
    end)

    it("restarts at the session's ENTRY stage (dev entry at stage 02)", function()
      local st = new_state(2, 1, DEV)
      assert.are.equal(2, st.stage)
      lose(st)
      st:keypressed("r")
      assert_fresh_campaign(st, 2, C.CHAIN_SEED)
    end)

    it("after the campaign end, too (the dev entry does not come back)", function()
      local st = new_state(1, 2, { lives = 2, score = 5000, level = 1 })
      st.session.stages = { 1 } -- stage 01 is the last stage
      until_phase(st, "complete")
      assert.are.equal("campaign_complete", st.overlay.kind)
      st:keypressed("r")
      assert_fresh_campaign(st, 1, C.CHAIN_SEED)
    end)

    it("keeps the explicit --powerups script: a development test option", function()
      local st = new_state(1, 1, { lives = 1, score = 19800, level = 3, powerups = { "tank" } })
      lose(st)
      st:keypressed("r")
      assert_fresh_campaign(st, 1, C.CHAIN_SEED)
      assert.are.same({ "tank" }, st.world.item_kinds)
      assert.are.same({ "tank" }, st.recording.header.item_kinds)
      assert.are.same({ "tank" }, st.session.item_kinds)
    end)

    it("a second Game Over and R start the same campaign again (deterministic)", function()
      local st = new_state(1, 1, DEV)
      lose(st)
      st:keypressed("r")
      local first = sim.hash(st.world)
      lose(st)
      st:keypressed("r")
      assert_fresh_campaign(st, 1, C.CHAIN_SEED)
      assert.are.equal(first, sim.hash(st.world))
    end)

    it("F7 after R cycles from the default level 0; F6 keeps the defaults", function()
      local st = new_state(1, 1, DEV)
      lose(st)
      st:keypressed("r")
      st:keypressed("f7")
      assert.are.equal(1, st.session.start.level)
      assert.are.equal(TU.start_lives, st.session.start.lives)
      assert.are.equal(0, st.session.start.score)
      assert.are.equal(1, st.recording.header.carry[1].level)
      st:keypressed("f6")
      assert.are.equal(2, st.stage)
      assert.are.equal(1, st.recording.header.carry[1].level)
      assert.are.equal(TU.start_lives, st.recording.header.carry[1].lives)
    end)

    it("F2 after a Game Over still retries from the EXACT entry carry (the dev entry)", function()
      local st = new_state(1, 1, DEV)
      lose(st)
      st:keypressed("f2")
      assert.are.equal("play", st.phase)
      assert.are.equal(0, st.world.tick)
      assert.are.same(
        C.session({ seed = C.CHAIN_SEED, players = 1, lives = 1, score = 19800, level = 3 }).carry,
        st.recording.header.carry
      )
      assert.are.equal(1, st.world.prog.players[1].lives)
      assert.are.equal(3, level_of(st.world, 1))
      -- and F2 in a later stage retries that stage's carry, never the defaults
      local st2 = new_state(1, 2)
      until_phase(st2, "tally")
      ticks(st2, arena_state.TALLY_MIN_TICKS)
      st2:tick(fire_frame(1))
      local entry = campaign.copy_carry(st2.session.carry)
      st2:keypressed("f2")
      assert.are.same(entry, st2.recording.header.carry)
    end)
  end)

  -- G5 review P2-3: a finished interactive stage is frozen: no sim.step and no
  -- recording after the outcome, however long the overlay stays up.
  describe("the finished stage is frozen (G5 review P2-3)", function()
    local function snapshot_of(ctx, st)
      st:keypressed("f8")
      return ctx.saved[#ctx.saved]
    end

    local function check_frozen(st, ctx, wait)
      local w, rec = st.world, st.recording
      local tick, hash, recorded = w.tick, sim.hash(w), rec.ticks
      st:keypressed("f8") -- immediately after the outcome
      local early = serialize.encode(ctx.saved[#ctx.saved])
      ticks(st, wait)
      assert.are.equal(w, st.world)
      assert.are.equal(tick, w.tick) -- the world's tick no longer advances
      assert.are.equal(hash, sim.hash(w))
      assert.are.equal(recorded, rec.ticks) -- nor does the recording grow
      st:keypressed("f8") -- after an arbitrary overlay delay
      local late = serialize.encode(ctx.saved[#ctx.saved])
      assert.are.equal(early, late) -- same frames, checkpoints, final hash
      local saved = serialize.decode(late)
      assert.is_true(replay.verify(saved, ACTIVE, OPTS))
      local run = assert(replay.run(saved, ACTIVE, OPTS))
      assert.are.equal(tick, run.world.tick)
      assert.are.equal(hash, run.final)
      return saved
    end

    it("tally: tick, hash and recording stay as at the outcome; F8 early == F8 late", function()
      local st, ctx = new_state(1, 2)
      until_phase(st, "tally")
      assert.are.equal("victory", st.world.outcome)
      local saved = check_frozen(st, ctx, 1500)
      assert.are.equal("victory", assert(replay.run(saved, ACTIVE, OPTS)).world.outcome)
      -- the overlay timing runs on the app counter instead
      assert.are.equal(1500, st.phase_ticks)
      assert.is_true(st.overlay.ready)
    end)

    it("Game Over: frozen; F8 early == F8 late", function()
      arena_state.SEED = 2
      local st, ctx = new_state(1, 2)
      until_phase(st, "over")
      local saved = check_frozen(st, ctx, 900)
      assert.are.equal("defeat", assert(replay.run(saved, ACTIVE, OPTS)).world.outcome)
    end)

    it("Campaign Complete: frozen; F8 early == F8 late", function()
      local st, ctx = new_state(1, 2)
      st.session.stages = { 1 }
      until_phase(st, "complete")
      check_frozen(st, ctx, 900)
    end)

    it("the frozen stage's recording equals the outcome-tick recording of the same play", function()
      local st, ctx = new_state(1, 2)
      until_phase(st, "tally")
      local at_outcome = st.world.tick
      local saved = snapshot_of(ctx, st)
      -- the last checkpoint is on the grid at or before the outcome tick
      local last = saved.checkpoints[#saved.checkpoints]
      assert.is_true(last[1] <= at_outcome)
      local total = 0
      for _, run in ipairs(saved.frames) do
        total = total + run[2]
      end
      assert.are.equal(at_outcome, total) -- exactly the played ticks, no overlay frames
    end)

    it("continue after a long delay still builds the same successor world", function()
      local early = new_state(1, 2)
      until_phase(early, "tally")
      early:continue()
      local late = new_state(1, 2)
      until_phase(late, "tally")
      ticks(late, 2000)
      late:tick(fire_frame(1))
      assert.are.equal(2, late.world.stage)
      assert.are.equal(0, late.world.tick)
      assert.are.equal(sim.hash(early.world), sim.hash(late.world))
      assert.are.same(early.recording.header.carry, late.recording.header.carry)
    end)

    it("the overlay controls and the save status keep running on app counters", function()
      local st, ctx = new_state(1, 2)
      until_phase(st, "tally")
      st:keypressed("f8")
      assert.is_not_nil(st.save_status)
      ticks(st, arena_state.SAVE_STATUS_TTL)
      assert.is_nil(st.save_status) -- expired although the world is frozen
      st:keypressed("f10") -- accessibility control works in the overlay
      assert.are.equal("reduced", st.pres.fx.flash)
      st:keypressed("f2") -- F2 retries the stage
      assert.are.equal("play", st.phase)
      assert.are.equal(0, st.world.tick)
      assert.is_true(#ctx.saved >= 1)
    end)

    it("R, F6 and F7 work from the frozen Game Over", function()
      arena_state.SEED = 2
      for _, key in ipairs({ "r", "f6", "f7" }) do
        local st = new_state(1, 2)
        until_phase(st, "over")
        ticks(st, 300)
        local w = st.world
        st:keypressed(key)
        assert.are_not.equal(w, st.world, key)
        assert.are.equal(0, st.world.tick, key)
        assert.are.equal("play", st.phase, key)
      end
    end)

    it("rules 1 is unchanged: the world keeps ticking after its outcome (frozen G4)", function()
      local st = new_state(1, 2, { rules = 1 })
      play(st, function(s)
        return s.world.outcome
      end)
      local tick = st.world.tick
      ticks(st, 50)
      assert.are.equal(tick + 50, st.world.tick)
    end)
  end)

  describe("the dev selectors", function()
    -- stage 02 reached by really clearing stage 01, so its carry is not fresh
    local function stage2()
      local st, ctx = new_state(1, 2)
      until_phase(st, "tally")
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      assert.are.equal(2, st.stage)
      return st, ctx
    end

    it("F2 retries the current stage from its entry carry", function()
      local st = stage2()
      local entry = campaign.copy_carry(st.session.carry)
      ticks(st, 200)
      local before = st.world
      st:keypressed("f2")
      assert.are_not.equal(before, st.world)
      assert.are.equal(0, st.world.tick)
      assert.are.equal(2, st.stage)
      assert.are.same(entry, st.recording.header.carry)
      assert.are.equal(entry[1].lives, st.world.prog.players[1].lives)
      -- the same stage again: the same world
      local _, again = C.begin(st.session)
      assert.are.equal(sim.hash(again), sim.hash(st.world))
    end)

    it("F2 in the tally retries the finished stage from its entry carry", function()
      local st = new_state(1, 2)
      until_phase(st, "tally")
      st:keypressed("f2")
      assert.are.equal("play", st.phase)
      assert.is_nil(st.overlay)
      assert.is_nil(st.prep)
      assert.are.equal(1, st.stage)
      assert.are.same(C.session({ seed = C.CHAIN_SEED }).carry, st.recording.header.carry)
    end)

    it("F6 starts a fresh session at the next stage of the campaign order", function()
      local st = stage2()
      st.session.stages = { 1, 2 } -- a two-stage cycle, whatever the campaign holds
      st:keypressed("f6") -- 2 -> wraps to 1
      assert.are.equal(1, st.stage)
      assert.are.equal(1, st.session.entry_stage)
      assert.are.same(C.session({ seed = C.CHAIN_SEED }).carry, st.recording.header.carry)
      assert.are.equal(campaign.stage_seed(C.CHAIN_SEED, 1), st.recording.header.seed)
      st:keypressed("f6") -- 1 -> 2, fresh
      assert.are.equal(2, st.stage)
      assert.are.equal(2, st.session.entry_stage)
      assert.are.equal(0, st.world.tick)
      assert.are.same(C.session({ seed = C.CHAIN_SEED }).carry, st.recording.header.carry)
      assert.are.equal(campaign.stage_seed(C.CHAIN_SEED, 2), st.recording.header.seed)
      -- R after a defeat returns to the stage the session was entered at
      assert.are.equal(2, st.session.entry_stage)
    end)

    it("F7 cycles the fresh-session start level 0-3 and restarts at the current stage", function()
      local st = new_state(1, 2)
      local seen = {}
      for _ = 1, 4 do
        st:keypressed("f7")
        local lvl = st.session.start.level
        seen[#seen + 1] = lvl
        assert.are.equal(1, st.stage)
        assert.are.equal(0, st.world.tick)
        assert.are.equal(lvl, st.recording.header.carry[1].level)
        assert.are.equal(lvl, level_of(st.world, 1))
        assert.is_nil(st.recording.header.player_level)
      end
      assert.are.same({ 1, 2, 3, 0 }, seen)
      -- the level survives an R after a defeat (fresh session, same start level)
      st:keypressed("f7")
      st:keypressed("f2")
      assert.are.equal(1, st.recording.header.carry[1].level)
    end)

    it("F7 starts a fresh session (lives, score back to the start) from stage 02 too", function()
      local st = stage2()
      st:keypressed("f7")
      assert.are.equal(2, st.stage)
      assert.are.equal(2, st.session.entry_stage)
      assert.are.same(
        C.session({ seed = C.CHAIN_SEED, stage = 2, level = 1 }).carry,
        st.recording.header.carry
      )
    end)
  end)

  describe("dev entry (--lives, --score, --level, --powerups)", function()
    local DEV = {
      lives = 1,
      score = 19800,
      level = 2,
      powerups = { "helmet", "shovel", "clock" },
    }

    it("seeds the fresh session's carry and the forced drops of every stage world", function()
      local st = new_state(1, 2, DEV)
      local p = st.world.prog.players
      assert.are.equal(1, p[1].lives)
      assert.are.equal(1, p[2].lives)
      assert.are.equal(19800, p[1].score)
      assert.are.equal(20000, p[1].next_extra)
      assert.are.equal(2, level_of(st.world, 1))
      assert.are.same({ "helmet", "shovel", "clock" }, st.world.item_kinds)
      local h = st.recording.header
      assert.are.same(
        C.session({ seed = C.CHAIN_SEED, lives = 1, score = 19800, level = 2 }).carry,
        h.carry
      )
      assert.are.same({ "helmet", "shovel", "clock" }, h.item_kinds)
    end)

    it("is recorded in the header, saved by F8 and replays", function()
      local st, ctx = new_state(1, 1, DEV)
      local state = bot.new()
      for _ = 1, 500 do
        st:tick(bot.frame(state, st.world))
      end
      st:keypressed("f8")
      local rec = serialize.decode(serialize.encode(ctx.saved[1]))
      assert.are.equal(2, rec.rules)
      assert.are.same({ "helmet", "shovel", "clock" }, rec.item_kinds)
      assert.are.equal(19800, rec.carry[1].score)
      assert.is_nil(rec.carry[2])
      assert.is_true(replay.verify(rec, ACTIVE, OPTS))
    end)

    it(
      "survives the transition: every stage world gets the forced kinds, with its own carry",
      function()
        local st = new_state(1, 2, { powerups = { "tank" }, level = 1 })
        until_phase(st, "tally")
        ticks(st, arena_state.TALLY_MIN_TICKS)
        st:tick(fire_frame(1))
        assert.are.same({ "tank" }, st.world.item_kinds)
        assert.are.same({ "tank" }, st.recording.header.item_kinds)
        assert.are_not.same(
          C.session({ seed = C.CHAIN_SEED, stage = 2 }).carry,
          st.recording.header.carry
        )
        -- R / F6 / F7 keep them too
        st:keypressed("f6")
        assert.are.same({ "tank" }, st.world.item_kinds)
        st:keypressed("f7")
        assert.are.same({ "tank" }, st.recording.header.item_kinds)
      end
    )

    it("forced drops really drop (a recorded session replays the forced kinds)", function()
      local st, ctx = new_state(1, 2, { powerups = { "star", "grenade", "helmet" } })
      local drops = {}
      local present = st.present
      st.present = function(self, events)
        for _, e in ipairs(events) do
          if e.type == "powerup_spawned" then
            drops[#drops + 1] = e.kind
          end
        end
        return present(self, events)
      end
      play(st, function(s)
        return #drops >= 1 or s.world.outcome
      end)
      assert.are.equal("star", drops[1])
      st:keypressed("f8")
      assert.is_true(replay.verify(serialize.decode(serialize.encode(ctx.saved[1])), ACTIVE, OPTS))
    end)
  end)

  describe("F8", function()
    it("mid-stage saves the ENTRY carry and replays to the saved tick", function()
      local st, ctx = new_state(1, 2)
      until_phase(st, "tally")
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      local entry = campaign.copy_carry(st.session.carry)
      play(st, function(s)
        return s.world.tick >= 700
      end)
      -- the live carry has moved on (the world's counters), the header has not
      assert.are.same(entry, st.recording.header.carry)
      st:keypressed("f8")
      local rec = serialize.decode(serialize.encode(ctx.saved[1]))
      assert.are.same(entry, rec.carry)
      assert.are.equal(2, rec.stage)
      assert.are.equal(campaign.stage_seed(C.CHAIN_SEED, 2), rec.seed)
      local run = assert(replay.run(rec, ACTIVE, OPTS))
      assert.are.equal(st.world.tick, run.world.tick)
      assert.are.equal(sim.hash(st.world), run.final)
      assert.is_true(replay.verify(rec, ACTIVE, OPTS))
      -- the live recording continues and saves again
      ticks(st, 60)
      st:keypressed("f8")
      assert.is_true(replay.verify(serialize.decode(serialize.encode(ctx.saved[2])), ACTIVE, OPTS))
    end)

    it("saves the new stage after the swap, never the finished one", function()
      local st, ctx = new_state(1, 2)
      until_phase(st, "tally")
      ticks(st, arena_state.TALLY_MIN_TICKS)
      st:tick(fire_frame(1))
      ticks(st, 30)
      st:keypressed("f8")
      assert.are.equal(2, ctx.saved[1].stage)
      assert.is_true(replay.verify(serialize.decode(serialize.encode(ctx.saved[1])), ACTIVE, OPTS))
    end)
  end)

  describe("1P stage", function()
    it("keeps the P2-neutral frame rule under rules 2", function()
      local st, ctx = new_state(1, 1)
      for tick = 1, 300 do
        st:tick({
          { dir = (tick < 60) and "up" or nil, fire = false, fire_pressed = tick % 40 == 1 },
          { dir = "left", fire = true, fire_pressed = tick % 7 == 1, pause_pressed = false },
        })
      end
      st:keypressed("f8")
      local rec = serialize.decode(serialize.encode(ctx.saved[1]))
      assert.are.equal(1, rec.players)
      assert.is_nil(rec.carry[2])
      assert.is_true(replay.verify(rec, ACTIVE, OPTS))
      for _, run in ipairs(rec.frames) do
        assert.are.equal("...", run[1]:sub(4, 6))
      end
    end)
  end)

  describe("render-check entry (ctx.entry)", function()
    it("starts the stage from a recorded rules-2 header and reproduces its checkpoints", function()
      local s = C.session({ seed = 5, stage = 2, players = 1, lives = 2, score = 4100, level = 1 })
      local rec, w = C.play(s, 300)
      assert.is_true(replay.verify(rec, ACTIVE, OPTS))
      local st = new_state(2, 1, {
        rules = 2,
        entry = { carry = rec.carry, seed = rec.seed, item_kinds = rec.item_kinds },
      })
      local codes = replay.expand(rec.frames)
      for _, code in ipairs(codes) do
        st:tick(replay.decode_frame(code))
      end
      assert.are.equal(sim.hash(w), sim.hash(st.world))
      assert.are.equal(rec.seed, st.recording.header.seed)
      assert.are.same(rec.carry, st.recording.header.carry)
      assert.are.equal(rec.tuning_id, st.recording.header.tuning_id)
    end)
  end)

  describe("the benchmark restart", function()
    it(
      "restarts a fresh session on the next tick after the outcome, reusing the presentation",
      function()
        local st = new_state(1, 2, { auto_restart = true })
        play(st, function(s)
          return s.world.outcome
        end)
        local pres = st.pres
        local w = st.world
        st:tick(idle())
        assert.are_not.equal(w, st.world)
        assert.are.equal(1, st.restarts)
        assert.are.equal(campaign.stage_seed(C.CHAIN_SEED + 1, 1), st.recording.header.seed)
        assert.are.equal(st.pres.terrain.canvas, pres.terrain.canvas)
        assert.are.equal("play", st.phase)
        assert.is_nil(st.overlay)
        assert.is_nil(st.prep) -- no overlay, so nothing is prepared
        assert.are.same(C.session({ seed = C.CHAIN_SEED + 1 }).carry, st.recording.header.carry)
      end
    )
  end)
end)

describe("campaign flow under rules 3 (the live default since G6)", function()
  -- new_state pins rules = 2 for the G5 specs above; this builds the state
  -- exactly as the app does when no --rules is given.
  local function default_state(stage, players)
    local ctx = {
      stage = stage,
      players = players,
      read_level = levels.read_arena,
      read_stage = levels.read_stage,
      quit = function() end,
      save_replay = function()
        return "mem"
      end,
    }
    local st = arena_state.new(ctx)
    st:enter()
    return st
  end

  it("a stage with no rules runs rules 3: world, header, tuning id and the smoke pin", function()
    local st = default_state(1, 2)
    assert.are.equal(3, st.rules)
    assert.are.equal(3, st.world.rules)
    assert.is_not_nil(st.world.prog)
    assert.are.equal("play", st.phase)
    local h = st.recording.header
    assert.are.equal(3, h.rules)
    assert.are.equal(tuning.id(TU, ACTIVE.version, 3), h.tuning_id)
    for tick = 1, 120 do
      st:tick(args.stage_smoke_frame(tick))
    end
    local info = st:smoke_info()
    local line = ("p1=%s p2=%s hash=%s"):format(info.p1, info.p2, info.hash)
    local src = fs.read("tools/lib/smoke_expect.sh")
    assert.are.equal(src:match('SMOKE_EXPECT_STAGE01_R3_120="([^"]+)"'), line)
    assert.are_not.equal(src:match('SMOKE_EXPECT_STAGE01_R2_120="([^"]+)"'), line)
  end)

  it("explicit --rules=1 and --rules=2 keep their frozen behaviour", function()
    local s1 = new_state(1, 2, { rules = 1 })
    assert.are.equal(1, s1.world.rules)
    assert.is_nil(s1.world.prog)
    assert.is_nil(s1.recording.header.rules)
    local s2 = new_state(1, 2, { rules = 2 })
    assert.are.equal(2, s2.world.rules)
    assert.are.equal(2, s2.recording.header.rules)
  end)

  it("a friendly bullet stuns through the app state, with the HUD fields set", function()
    local st = default_state(1, 2)
    local S = require("tests.sim.stage_helpers")
    local p1, p2 = S.player(st.world, 1), S.player(st.world, 2)
    p2.shield, p1.shield = 0, 0
    for i = 1, #st.world.cells do
      if st.world.cells[i] ~= require("src.sim.terrain").CODE.empty then
        st.world.cells[i] = require("src.sim.terrain").CODE.empty
      end
    end
    p1.x, p1.y, p1.facing = 1024, 1024, "right"
    p2.x, p2.y = 2048, 1024
    st:tick(fire_frame(1))
    local stunned
    for _ = 1, 120 do
      st:tick(idle())
      if p2.stun > 0 then
        stunned = true
        break
      end
    end
    assert.is_true(stunned)
    assert.are.equal(st.world.tuning.stun_ticks, p2.stun)
    local vm = st:view_model()
    assert.is_nil(vm.pad_status)
  end)
end)
