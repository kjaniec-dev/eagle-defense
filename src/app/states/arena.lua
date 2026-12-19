-- Arena state (G1 arena, G2 terrain arena, G3 showcase) and stage mode (G4
-- campaign stages 01 and 02, `--stage=N --players=1|2`): runs the
-- simulation on fixed ticks with live input, records the InputFrames, feeds
-- presentation effects from sim events and hosts the F5 debug tuning
-- editor.
--
-- Stage mode (G4_PLAN §8): F6 cycles the stages instead of the arenas; F7
-- sets the players' level as in the arenas; R restarts once the stage has
-- an outcome (the result overlay says so), F2 at any time. The world
-- freezes on its outcome; only the benchmark (ctx.auto_restart, perf and
-- soak modes, C6) restarts automatically, on the next tick, with seed
-- SEED + restart count and the presentation's GPU resources reused.
--
-- Rules 2 and later (G5_PLAN §6; rules 3, G6, is the live default of a stage
-- and adds the friendly-fire stun; `ctx.rules = 1` runs the frozen G4
-- behaviour above, with no session; `ctx.rules = 2` the G5 behaviour): the state
-- hosts a campaign
-- SESSION (src/sim/campaign.lua) and its phases play / tally / over /
-- complete. The phases are app state only, never in the sim, a hash or a
-- replay:
--   * victory -> `tally` (the overlay `st.overlay`; fire press of a
--     participating player, or Enter, after TALLY_MIN_TICKS continues), on
--     the last stage -> `complete`; defeat -> `over`;
--   * continue builds a NEW world sim.new{ arena, rules, players,
--     carry = carry_out, seed = stage_seed, item_kinds }, tick 0. The
--     successor is built ahead, behind the overlay (one slice per tick;
--     the GL warm-up per drawn frame), and continue only swaps pointers;
--   * R after `over` / `complete` starts a NEW CAMPAIGN at the session's
--     entry stage: the tuning's default starting lives, score 0, level 0 and
--     fresh kill and pickup statistics (G5 review P2-1; the dev entry
--     --lives/--score/--level is the START of the first session and what
--     F6 and F7 keep, until an R replaces it by the defaults). The campaign
--     seed is kept, so the same stage replays the same world; the explicit
--     --powerups drop script is a development
--     test option, not progression state, and stays active through R, F2,
--     F6 and F7. F2 retries the current stage from its exact entry carry;
--     F6 starts a fresh session (dev-entry start) at the next stage of
--     config/campaign.lua; F7 cycles the fresh-session start level 0-3 and
--     restarts a fresh session at the current stage; F8 saves the CURRENT
--     stage's recording (header: rules, the ENTRY carry, item_kinds).
--   * The finished stage is FROZEN at its outcome (G5 review P2-3): from the
--     tick after the outcome neither sim.step nor the recorder run, so
--     w.tick, the hash and the recording stay exactly as at the outcome
--     however long the overlay stays up, and F8 in tally / over / complete
--     saves the same completed stage whenever it is pressed. The overlay
--     timing (TALLY_MIN_TICKS, the successor preparation, the continue input,
--     the save status) runs on app-only counters (`phase_ticks`); the
--     presentation keeps updating, so effects finish animating.
-- Product installs and terminal results notify the app-owned local profile.
-- The live world and session carry exist only in memory and stage recordings.
--
-- Restart instrumentation (G5 F5, `ctx.restart_profile`, opt-in): each stage
-- start logs its named phases (read and parse, world, presentation state,
-- and, through the ctx.warm hooks at the first draw, the derived flash
-- images and the terrain canvas warm-up) with durations from ctx.clock. It
-- only measures; the simulation never sees it. A sandbox measurement says how
-- the constructors cost HERE and is not evidence of the cause of a native
-- stall: native numbers come from the single owner session, an unresolved
-- optimisation is deferred to G8. The benchmark restart stays immediate and
-- its restart spikes stay measured and reported (no waiver, no exclusion).
--
-- Debug keys (G2 plan §12, clarification C2):
--   F2  restart (keeps the arena, the F7 level and the F5 copy)
--   F5  tuning editor ([ ] select, - = adjust, Backspace reset); every
--       change restarts the arena with the modified copy and marks
--       recordings debug_tuned
--   F6  switch arena (g2_terrain -> g1_arena -> g3_showcase -> g2_terrain);
--       keeps the F7 level and the F5 copy, restarts
--   Shift+F6  (stages; G7 dev selector) a fresh session at the first stage of
--       the next chapter, wrapping to the first; in an arena it is F6
--   F7  players' upgrade level 0 -> 1 -> 2 -> 3 -> 0; restarts the current
--       arena; recorded as player_level, never debug tuning
--   F8  save the recording (arena, arena_id, player_level) to the save
--       directory; the live recording is kept compact by
--       src/app/session_recorder.lua (bounded retained memory, C7)
--   F9  show/hide the debug strip (key help, tick, messages; G3 R2)
--   F10 flash accessibility: full -> reduced -> off -> full (C5, T1;
--       independent control)
--   1   lighting on/off      2  bloom on/off      3  CRT on/off
--   4   all post effects on/off (lights and bloom together)
--   5   lighting preset: subtle -> balanced -> cinematic (R3, C5)
-- The players' level has exactly one control, F7: F5 does not offer it.

local sim = require("src.sim.sim")
local campaign = require("src.sim.campaign")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local rules_mod = require("src.sim.rules")
local level = require("src.sim.level")
local arena_mod = require("src.sim.arena")
local tuning_edit = require("src.app.tuning_edit")
local recorder = require("src.app.session_recorder")
local args = require("src.app.args")
local presentation = require("src.render.presentation")
local env = require("src.render.env")
local terrain_view = require("src.render.terrain_view")
local fxm = require("src.render.fx")
local post = require("src.render.post")
local lighting = require("config.lighting")

-- the campaign session, phases and tally belong to every profile with the G5
-- progression (rules 2 and later); the exact profile is only recorded and hashed
local has_prog = rules_mod.has_progression

local M = {}

M.ARENAS = args.ARENAS
M.DEFAULT_ARENA = args.DEFAULT_ARENA
M.TITLES = { g1_arena = "G1 ARENA", g2_terrain = "G2 TERRAIN", g3_showcase = "G3 SHOWCASE" }
M.STAGES = args.STAGES
M.SEED = 1
-- Ticks the F8 save result stays on the HUD.
M.SAVE_STATUS_TTL = 180
-- Controller notices (G6, input/slots.lua) show in the status strip for this many ticks
M.PAD_STATUS_TTL = 240
-- Ticks of the tally before the continue input is accepted (G5_PLAN §6.3).
M.TALLY_MIN_TICKS = 90
-- The pure-Lua slices of building a stage, one per tick when prepared ahead
-- (G5_PLAN §9), and the GL warm-up steps (ctx.warm hooks), one per drawn frame.
M.BUILD_STEPS = { "read_parse", "world", "presentation" }
M.WARM_STEPS = { "environment", "derived", "terrain" }

-- One --restart-profile log line (G5 F5): `phases` is a list of { name, ms }.
function M.format_profile(label, phases)
  local parts, total = {}, 0
  for _, ph in ipairs(phases) do
    parts[#parts + 1] = ("%s=%.2fms"):format(ph[1], ph[2])
    total = total + ph[2]
  end
  return ("restart-profile: %s %s total=%.2fms"):format(label, table.concat(parts, " "), total)
end

-- The next arena in the F6 cycle.
function M.next_arena(name)
  for i, a in ipairs(M.ARENAS) do
    if a == name then
      return M.ARENAS[i % #M.ARENAS + 1]
    end
  end
  return M.ARENAS[1]
end

-- ctx.read_level(name) -> text reads levels/arenas/<name>.lua (the app uses
-- love.filesystem, tests tools/lib/levels); ctx.arena is the initial arena
-- (default g2_terrain). ctx.stage (with ctx.players, default 1) opens a
-- campaign stage instead, read through ctx.read_stage(id) -> text.
-- The flash mode after `mode` in the F10 cycle (full -> reduced -> off).
function M.next_flash(mode)
  local modes = fxm.FLASH_MODES
  for i, m in ipairs(modes) do
    if m == mode then
      return modes[i % #modes + 1]
    end
  end
  return modes[1]
end

-- The stage after `id` in the F6 cycle (stage mode).
function M.next_stage(id)
  for i, s in ipairs(M.STAGES) do
    if s == id then
      return M.STAGES[i % #M.STAGES + 1]
    end
  end
  return M.STAGES[1]
end

-- The InputFrame a 1P stage plays (G4 review P2-1): P1 as given, P2
-- neutral. Written into `out` (a table the state owns and reuses, so the
-- tick allocates nothing); the caller's frame is never modified. The sim
-- and the recorder only read a frame during the tick.
function M.one_player_frame(frame, out)
  out = out or {}
  out[1] = frame[1]
  local p2 = out[2]
  if not p2 then
    p2 = {}
    out[2] = p2
  end
  p2.dir, p2.fire, p2.fire_pressed, p2.pause_pressed = nil, false, false, false
  return out
end

-- The lighting preset after `name` (key 5).
function M.next_preset(name)
  local order = lighting.order
  for i, n in ipairs(order) do
    if n == name then
      return order[i % #order + 1]
    end
  end
  return order[1]
end

function M.new(ctx)
  local state = {}

  local function now()
    return (ctx.clock or os.clock)()
  end

  -- --restart-profile (G5 F5): a profile collects the named phases of one
  -- stage start; it only measures, it never touches the world.
  local function prof_new(label)
    if ctx.restart_profile then
      return { label = label, phases = {} }
    end
  end

  local function timed(prof, name, fn, ...)
    if not prof then
      return fn(...)
    end
    local t0 = now()
    local a = fn(...)
    prof.phases[#prof.phases + 1] = { name, (now() - t0) * 1000 }
    return a
  end

  local function prof_flush(prof)
    if prof and not prof.flushed then
      prof.flushed = true
      (ctx.log or print)(M.format_profile(prof.label, prof.phases))
    end
  end

  -- What a stage world is built from (captured when the build starts, so a
  -- prepared successor is built from exactly the arguments `continue` would
  -- use). `sess` is the session (or the successor's entry state).
  function state:plan(stage, sess)
    local active = self.edit:active()
    local plan = { stage = stage, active = active, players = self.players, flash = self.flash }
    plan.env = ctx.env -- the --env override (presentation only; never in plan.sim)
    if has_prog(self.rules) then
      plan.sim = campaign.world_opts(sess, self.rules)
      plan.seed = plan.sim.seed
      plan.tuning_id = tuning.id(active.values, active.version, self.rules)
    else
      plan.seed = M.SEED + self.restarts
      plan.sim = { players = self.players, player_level = self.player_level, seed = plan.seed }
      plan.tuning_id = active.id
    end
    -- the identity of the arguments: a prepared successor is used only while
    -- this still matches
    plan.key = serialize.encode({
      stage = stage,
      env = plan.env,
      sim = plan.sim,
      tuning = plan.tuning_id,
      modified = self.edit:modified(),
    })
    return plan
  end

  -- One slice of building a stage into `parts` (see M.BUILD_STEPS).
  function state:build_step(parts, step, prof, reuse)
    local plan = parts.plan
    if step == "read_parse" then
      parts.built = timed(prof, step, level.load_stage, plan.stage, ctx.read_stage)
      -- the environment the stage is presented in (G7_PLAN §2.6)
      parts.env = plan.env or parts.built.meta.env
    elseif step == "world" then
      timed(prof, step, function()
        local opts = {}
        for k, v in pairs(plan.sim) do
          opts[k] = v
        end
        opts.arena = parts.built
        opts.tuning = plan.active.values
        parts.world = sim.new(opts)
        parts.name = parts.built.name
        local o = plan.sim
        parts.recording = recorder.new({
          name = "stage",
          stage = plan.stage,
          players = plan.players,
          stage_id = level.stage_id(parts.built, plan.players),
          -- rules 1 recordings stay legacy files: no rules, carry or item_kinds
          rules = has_prog(self.rules) and self.rules or nil,
          carry = o.carry,
          item_kinds = o.item_kinds,
          player_level = o.player_level,
          seed = plan.seed,
          tuning_id = plan.tuning_id,
          tuning_version = plan.active.version,
          debug_tuned = self.edit:modified(),
        })
      end)
    elseif step == "presentation" then
      -- Derived presentation state (effects, track phases, the terrain
      -- cache's dirty set); never on the world (C8). The presentation RNG is
      -- seeded per stage load, independent of the sim RNG.
      parts.pres = timed(prof, step, presentation.new, parts.world, {
        seed = plan.seed,
        env = parts.env,
        flash = plan.flash,
        fault_no_recovery = ctx.faults and ctx.faults["no-terrain-recovery"],
        reuse = reuse,
      })
    end
  end

  local function warm_environment(pres)
    if ctx.environments then
      env.prepare(ctx.environments, pres.terrain.profile)
    end
  end

  function state:discard_preparation()
    local pres = self.prep and self.prep.parts.pres
    if pres then
      terrain_view.release(pres.terrain)
    end
    if ctx.environments then
      env.discard(ctx.environments)
    end
    if ctx.audio then
      ctx.audio.discard()
    end
    self.prep = nil
  end

  function state:install_presentation(pres, prof)
    local profile = pres.terrain.profile
    timed(prof, "environment", warm_environment, pres)
    if self.pres then
      terrain_view.release(self.pres.terrain)
    end
    if ctx.environments then
      env.activate(ctx.environments, profile)
    end
    self.pres = pres
    if ctx.product then
      pres.shake_enabled = self.shake
      presentation.motion(pres, self.world, self.interpolate)
    end
  end

  -- Makes built parts the live stage. Resets the per-stage counters and the
  -- session phase.
  function state:install(parts, prof, continuing)
    self.world = parts.world
    self.recording = parts.recording
    self:install_presentation(parts.pres, prof)
    self.stage_name = parts.name
    self.env = parts.env
    self.counts = { shots = 0, cancels = 0, destroyed = 0 }
    if self.pres.fx and parts.plan.flash ~= self.flash then
      fxm.set_flash(self.pres.fx, self.flash) -- F10 pressed while it was prepared
    end
    self.phase, self.phase_ticks = has_prog(self.rules) and "play" or nil, 0 -- (rules 2 only)
    self.overlay, self.result, self.prep = nil, nil, nil
    self.warm_pending = nil
    if ctx.audio then
      ctx.audio.signal("stage_start", {
        env = self.env,
        stage = self.stage,
        fresh = not continuing,
        players = self.players,
        world = self.world,
      })
    end
  end

  -- reuse: the previous presentation state hands over its GPU resources
  -- (benchmark restarts only).
  function state:start(reuse)
    self:discard_preparation()
    local reason = self.start_reason or "start"
    self.start_reason = nil
    if self.stage then
      if has_prog(self.rules) then
        self.stage = self.session.stage
      end
      local prof = prof_new(("stage %02d %s"):format(self.stage, reason))
      local parts = { plan = self:plan(self.stage, self.session) }
      for _, step in ipairs(M.BUILD_STEPS) do
        self:build_step(parts, step, prof, reuse)
      end
      if ctx.faults and ctx.faults["stale-env"] and self.pres then
        -- Render-check fault: keep binding the previous stage's atlas.
        parts.pres.terrain.profile = self.pres.terrain.profile
      end
      self:install(parts, prof)
      if prof then
        if ctx.warm then
          self.warm_pending = prof
        else
          prof_flush(prof)
        end
      end
    else
      local prof = prof_new(("arena %s %s"):format(self.arena_name, reason))
      local active = self.edit:active()
      local seed = M.SEED + self.restarts
      self.env = nil -- arenas have no environment metadata
      local built = timed(prof, "read_parse", level.load_arena, self.arena_name, ctx.read_level)
      timed(prof, "world", function()
        self.world = sim.new({
          arena = built,
          tuning = active.values,
          seed = seed,
          player_level = self.player_level,
        })
        self.recording = recorder.new({
          name = "arena",
          arena = self.arena_name,
          arena_id = arena_mod.id(built),
          player_level = self.player_level,
          seed = seed,
          tuning_id = active.id,
          tuning_version = active.version,
          debug_tuned = self.edit:modified(),
        })
      end)
      self.counts = { shots = 0, cancels = 0, destroyed = 0 }
      local pres = timed(prof, "presentation", presentation.new, self.world, {
        seed = seed,
        flash = self.flash,
        fault_no_recovery = ctx.faults and ctx.faults["no-terrain-recovery"],
        reuse = reuse,
      })
      self:install_presentation(pres, prof)
      if ctx.audio then
        ctx.audio.signal("stage_start", { fresh = true, players = 2, world = self.world })
      end
      prof_flush(prof)
    end
  end

  -- A new session (rules 2) entering `stage` with the dev-entry start state.
  function state:new_session(stage, start)
    local old = self.session
    local seed = M.SEED + self.restarts
    self.session = campaign.new_session({
      values = self.edit.values,
      seed = seed,
      stage = stage,
      players = self.players,
      lives = (start or self.dev).lives,
      score = (start or self.dev).score,
      level = (start or self.dev).level,
      item_kinds = old and old.item_kinds or self.dev.item_kinds,
      stages = old and old.stages,
    })
    self.stage = stage
  end

  function state:enter(route)
    local stage = route and route.stage or ctx.stage
    self.edit = tuning_edit.new(tuning.load())
    self.stage = stage
    self.players = route and route.players or ctx.players or 1
    self.restarts = 0
    self.arena_name = not stage and (ctx.arena or M.DEFAULT_ARENA) or nil
    self.rules = stage and (ctx.rules or rules_mod.LIVE) or nil
    self.flash = ctx.flash or "full"
    self.debug_strip = ctx.debug_hud ~= false
    -- G6 (C1): the participating players decide which controller slots exist
    -- (a 1P stage has one; arenas and 2P stages have two)
    if ctx.set_participants then
      ctx.set_participants(self.stage and self.players == 1 and 1 or 2)
    end
    self.hud_preview = ctx.hud_preview == true
    -- post effects (R3): independent toggles; they survive F2/F6/F7
    self.post = post.settings(ctx.post)
    -- F7 level; starts at the committed default (C2), or at a replayed
    -- golden's recorded level (render check)
    self.player_level = self.edit.base.values.arena_player_level
    if ctx.player_level ~= nil then
      self.player_level = ctx.player_level
    end
    if has_prog(self.rules) then
      -- dev entry (G5_PLAN §6.5): the fresh session's carry and the forced
      -- drop kinds of every stage world
      self.dev = {
        lives = ctx.lives,
        score = ctx.score,
        level = ctx.level,
        item_kinds = ctx.powerups,
      }
      self:new_session(stage)
      if ctx.entry then
        -- render check of a rules-2 golden: the recorded entry state
        local e = ctx.entry
        if e.carry then
          self.session.carry = campaign.copy_carry(e.carry)
        end
        self.session.item_kinds = e.item_kinds or {}
        self.session.seed_override = { [stage] = e.seed }
      end
    end
    if ctx.product then
      self.ranked = route.ranked and stage == 1
      self.terminal = false
      self.pad_status, self.save_status = nil, nil
      self:apply_product_settings(ctx.product.settings)
      self:begin_transition("entry", self.session)
    else
      self.start_reason = "enter"
      self:start()
    end
  end

  -- The stage ended (rules 2): the session phase, the overlay and, after a
  -- victory with a next stage, the start of building the successor.
  function state:enter_result()
    local res = campaign.finish_stage(self.world)
    self.result = res
    self.phase_ticks = 0
    if res.outcome == "victory" then
      local nxt = campaign.next_stage(self.session)
      if nxt then
        self.phase = "tally"
        self.overlay = self:tally_overlay(res)
        local entry = {
          seed = self.session.seed,
          stage = nxt,
          players = self.players,
          carry = res.carry_out,
          item_kinds = self.session.item_kinds,
        }
        local prof = prof_new(("stage %02d prepared"):format(nxt))
        self.prep = {
          parts = { plan = self:plan(nxt, entry) },
          prof = prof,
          next = 1,
          warm = 1,
        }
        if ctx.product then
          self.overlay.next_stage = nxt
          local _, chapter = campaign.chapter_of(nxt)
          self.overlay.next_chapter = chapter
        else
          self:prepare_slice() -- the outcome tick: the first slice
        end
      else
        campaign.advance(self.session, res)
        self.phase = "complete"
        self.overlay = self:complete_overlay(res)
      end
    else
      campaign.advance(self.session, res)
      self.phase = "over"
      self.overlay = {
        kind = "game_over",
        reason = res.reason,
        stage = res.stage,
        players = res.players,
        scores = self:scores(res),
      }
    end
    if ctx.audio then
      ctx.audio.signal(self.phase, res)
    end
    if ctx.product then
      ctx.product:rebase()
      if self.phase == "over" or self.phase == "complete" then
        ctx.product:terminal_result(self)
      end
    end
  end

  function state:scores(res)
    local scores = {}
    for slot = 1, res.players do
      scores[slot] = res.carry_out[slot].score
    end
    return scores
  end

  function state:tally_overlay(res)
    local rows = {}
    for slot, r in ipairs(res.tally.players) do
      rows[slot] = {
        kills = r.kills,
        points = r.points,
        pickups = r.pickups,
        pickup_points = r.pickup_points,
        stage_score = r.stage_score,
        total_score = r.total_score,
      }
    end
    return {
      kind = "tally",
      stage = res.stage,
      players = res.players,
      rows = rows,
      grenade = res.tally.grenade,
      ready = false,
    }
  end

  function state:complete_overlay(res)
    local kills = {}
    for slot = 1, res.players do
      kills[slot] = res.carry_out[slot].kills
    end
    return {
      kind = "campaign_complete",
      players = res.players,
      scores = self:scores(res),
      kills = kills,
    }
  end

  -- One build slice of the prepared successor (per tick, G5_PLAN §9).
  function state:prepare_slice()
    local prep = self.prep
    if not prep or prep.next > #M.BUILD_STEPS then
      return
    end
    self:build_step(prep.parts, M.BUILD_STEPS[prep.next], prep.prof)
    prep.next = prep.next + 1
  end

  -- One GL warm-up step per drawn frame for the prepared successor: the
  -- terrain atlas, derived flash images and terrain canvases. With
  -- --restart-profile, time the rest of the warm-up on the first frame.
  function state:warm_frame()
    local hooks = ctx.warm
    if not hooks and not ctx.environments and not ctx.product then
      return
    end
    local pending = self.warm_pending
    if pending then
      for i = 2, #M.WARM_STEPS do
        local name = M.WARM_STEPS[i]
        timed(pending, name, hooks[name], self.pres, self.world)
      end
      self.warm_pending = nil
      prof_flush(pending)
      return
    end
    local prep = self.prep
    if prep and prep.next > #M.BUILD_STEPS and prep.warm <= #M.WARM_STEPS then
      local name = M.WARM_STEPS[prep.warm]
      prep.warm = prep.warm + 1
      if name == "environment" then
        timed(prep.prof, name, function()
          warm_environment(prep.parts.pres)
          if ctx.audio then
            ctx.audio.prepare(prep.parts.env, ctx.product ~= nil)
          end
        end)
      elseif hooks then
        timed(prep.prof, name, hooks[name], prep.parts.pres, prep.parts.world)
      end
    end
  end

  -- The continue input of the tally: the fire press of a participating
  -- player that is not out.
  function state:continue_pressed(frame)
    for slot = 1, self.players do
      local p = self.world.prog.players[slot]
      if not p.out and frame[slot] and frame[slot].fire_pressed then
        return true
      end
    end
    return false
  end

  -- Tally -> the next stage: the session moves on (carry_out becomes the
  -- entry carry) and the prepared successor replaces the live stage; its
  -- tick starts at 0. Anything not prepared yet is built now.
  function state:continue()
    local prep = self.prep
    local t0 = now()
    local nxt = campaign.advance(self.session, self.result)
    assert(nxt, "arena: continue without a next stage")
    self.stage = nxt
    local plan = self:plan(nxt, self.session)
    local parts, prof
    if prep and prep.parts.plan.key == plan.key then
      parts, prof = prep.parts, prep.prof
      for step = prep.next, #M.BUILD_STEPS do
        self:build_step(parts, M.BUILD_STEPS[step], prof)
      end
    else
      -- the arguments changed during the tally: rebuild
      self:discard_preparation()
      prof = prof_new(("stage %02d continue"):format(nxt))
      parts = { plan = plan }
      for _, step in ipairs(M.BUILD_STEPS) do
        self:build_step(parts, step, prof)
      end
    end
    self:install(parts, (not self.prep or self.prep.warm == 1) and prof or nil, true)
    if prof then
      prof.phases[#prof.phases + 1] = { "swap", (now() - t0) * 1000 }
      prof_flush(prof)
    end
  end

  function state:apply_product_settings(settings)
    self.post = post.settings(settings)
    self.flash = settings.flash
    self.interpolate = settings.interpolation
    self.shake = settings.shake
    if self.pres then
      fxm.set_flash(self.pres.fx, self.flash)
      self.pres.shake_enabled = self.shake
      if not self.shake then
        self.pres.shake_until = nil
      end
      presentation.motion(self.pres, self.world, self.interpolate)
    end
  end

  function state:begin_transition(kind, entry)
    local plan = self:plan(entry.stage, entry)
    if not self.prep or self.prep.parts.plan.key ~= plan.key then
      self:discard_preparation()
      self.prep = {
        parts = { plan = plan },
        prof = prof_new(("stage %02d %s"):format(entry.stage, kind)),
        next = 1,
        warm = 1,
      }
    end
    self.transition = { kind = kind, stage = entry.stage, time = 0, out = 0 }
    ctx.product:rebase()
  end

  function state:product_continue()
    if self.phase ~= "tally" or self.transition or not self.overlay.ready then
      return
    end
    local entry = {
      stage = campaign.next_stage(self.session),
      seed = self.session.seed,
      players = self.players,
      carry = self.result.carry_out,
      item_kinds = self.session.item_kinds,
    }
    self:begin_transition("successor", entry)
  end

  function state:product_retry()
    self:begin_transition("retry", self.session)
  end

  function state:cancel_transition(message)
    local transition = self.transition
    if not transition or transition.installed then
      return
    end
    self:discard_preparation()
    self.transition = nil
    ctx.product:transition_canceled(transition.kind, message)
  end

  -- This is called once per drawn frame, before the stage card. The next
  -- app tick is the only place that can commit finished preparation.
  function state:prepare_product_frame()
    local t, prep = self.transition, self.prep
    if not t or t.installed or not prep then
      return
    end
    local work = prep.next <= #M.BUILD_STEPS and self.prepare_slice or self.warm_frame
    local ok, err = pcall(work, self)
    if not ok then
      print("Stage preparation failed: " .. tostring(err))
      self:cancel_transition("Stage could not load. Try again")
    end
  end

  function state:advance_transition(dt)
    local t = self.transition
    local motion = not ctx.product.settings.reduced_motion
    t.time = t.time + dt
    if t.installed then
      t.out = t.out + dt
      if t.out >= (motion and 0.12 or 0) then
        self.transition = nil
        ctx.product:rebase()
      end
      return
    end
    local prep = self.prep
    if
      not prep
      or prep.next <= #M.BUILD_STEPS
      or prep.warm <= #M.WARM_STEPS
      or t.time < (motion and 0.24 or 0)
    then
      return
    end
    local started = now()
    if t.kind == "successor" then
      assert(campaign.advance(self.session, self.result) == t.stage)
    elseif t.kind == "retry" then
      self.ranked = false
    end
    self.stage = t.stage
    self:install(prep.parts, nil, t.kind == "successor")
    t.installed = true
    if prep.prof then
      prep.prof.phases[#prep.prof.phases + 1] = { "swap", (now() - started) * 1000 }
      prof_flush(prep.prof)
    end
    ctx.product:installed(self)
  end

  function state:exit()
    if not ctx.product then
      return
    end
    self:discard_preparation()
    if self.pres then
      terrain_view.release(self.pres.terrain)
      self.pres = nil
    end
    if ctx.environments then
      env.release(ctx.environments)
    end
    ctx.audio.leave()
    self.world, self.recording, self.session, self.transition = nil, nil, nil, nil
  end

  -- A fresh rules-2 session at `stage` (R, F6, F7, the benchmark restart).
  function state:fresh_session(stage, start)
    self.session = campaign.restart(self.session, self.edit.values, stage, start)
    self.stage = stage
  end

  function state:tick(frame)
    if ctx.product then
      if self.transition or not self.world then
        return
      end
      if
        self.phase == "play"
        and (frame[1].pause_pressed or self.players == 2 and frame[2].pause_pressed)
      then
        ctx.product:pause(self)
        return
      end
    elseif frame[1].pause_pressed then
      ctx.quit()
      return
    end
    if self.world.outcome and ctx.auto_restart then
      -- benchmark only (C6): the stage restarts on the tick after its outcome
      self.restarts = self.restarts + 1
      if has_prog(self.rules) then
        self:new_session(self.session.entry_stage, self.session.start)
      end
      self.start_reason = "benchmark restart"
      self:start(self.pres)
    end
    if ctx.frame_for then
      -- a scripted player that reads the world (the stage benchmark bot)
      frame = ctx.frame_for(self.world, frame)
    end
    if self.stage and self.players == 1 then
      -- G4 review P2-1: a 1P stage has no P2, so P2 input is neutral for
      -- the simulation and the F8 recording alike (replay.check rejects P2
      -- input in a 1P stage recording)
      self.frame_1p = M.one_player_frame(frame, self.frame_1p)
      frame = self.frame_1p
    end
    if not self:stage_frozen() then
      sim.step(self.world, frame)
      recorder.record(self.recording, frame, self.world)
    end
    self:present(self.world.events:drain()) -- (frozen: nothing new to drain)
    if has_prog(self.rules) and not ctx.auto_restart then
      self:session_tick(frame) -- (the benchmark restarts instead)
    end
    local ss = self.save_status
    if ss then
      ss.ttl = ss.ttl - 1
      if ss.ttl <= 0 then
        self.save_status = nil
      end
    end
    -- controller notices (G6): the newest ones replace the last, TTL in ticks
    local notes = ctx.take_notices and ctx.take_notices()
    if notes and #notes > 0 then
      -- `notes` keeps every notice of the tick; the strip draws a bounded, prioritised
      -- selection of them (hud.fit_notices), `text` is the full line for reference
      self.pad_status = { text = table.concat(notes, "  "), notes = notes, ttl = M.PAD_STATUS_TTL }
    elseif self.pad_status then
      self.pad_status.ttl = self.pad_status.ttl - 1
      if self.pad_status.ttl <= 0 then
        self.pad_status = nil
      end
    end
  end

  -- True once an interactive rules-2 stage has ended: its world and recorder
  -- stay as they were at the outcome tick (see the header). The benchmark
  -- restarts instead (ctx.auto_restart); rules 1 is the frozen G4 behaviour.
  function state:stage_frozen()
    return has_prog(self.rules) and not ctx.auto_restart and self.phase ~= "play"
  end

  -- The session phases (rules 2, app state only).
  function state:session_tick(frame)
    if self.phase == "play" then
      if self.world.outcome then
        self:enter_result()
      end
      return
    end
    self.phase_ticks = self.phase_ticks + 1
    if self.phase ~= "tally" then
      return
    end
    if not ctx.product then
      self:prepare_slice()
    end
    if self.phase_ticks >= M.TALLY_MIN_TICKS then
      self.overlay.ready = true
      if self:continue_pressed(frame) then
        if ctx.product then
          self:product_continue()
        else
          self:continue()
        end
      end
    end
  end

  function state:animate_result()
    self.pres.shake_until = nil
    self:present({})
  end

  -- Presentation update for one sim tick (G3 plan §7.3): HUD counters,
  -- effects and animation from the tick's drained events and the world.
  -- Reads the world, never writes it (tests/app/presentation_purity_spec).
  function state:present(events)
    if ctx.audio then
      ctx.audio.events(events, self.world)
    end
    for _, e in ipairs(events) do
      if e.type == "shot" then
        self.counts.shots = self.counts.shots + 1
      elseif e.type == "bullet_cancel" then
        self.counts.cancels = self.counts.cancels + 1
      elseif e.type == "terrain_destroyed" then
        self.counts.destroyed = self.counts.destroyed + #e.cells
      end
    end
    if ctx.faults and ctx.faults["drop-terrain-event"] and not self.dropped_event then
      -- Debug fault (render-check mutation proof only): the presentation
      -- never sees the first terrain_destroyed event, as if it were lost.
      local kept = {}
      for _, e in ipairs(events) do
        if e.type == "terrain_destroyed" and not self.dropped_event then
          self.dropped_event = true
        else
          kept[#kept + 1] = e
        end
      end
      events = kept
    end
    local fw = self.world
    if ctx.present_extra then
      -- perf stress only: presentation-only events through a read-only
      -- proxy world (src/app/perf.lua); the simulation never sees them
      events, fw = ctx.present_extra(self.world.tick, events, self.world)
    end
    presentation.update(self.pres, events, fw)
  end

  -- True when R restarts (G4: a stage with an outcome; rules 2: after a
  -- game over or the campaign end).
  function state:can_restart()
    if has_prog(self.rules) then
      return self.phase == "over" or self.phase == "complete"
    end
    return self.stage ~= nil and self.world.outcome ~= nil
  end

  function state:keypressed(key)
    if ctx.product and key ~= "f8" then
      return
    end
    if key == "shift_f6" and not self.stage then
      key = "f6"
    end
    local edit = self.edit
    local changed = false
    if key == "f2" then
      self.start_reason = "F2 retry"
      self:start()
    elseif key == "r" and self.stage and self:can_restart() then
      if has_prog(self.rules) then
        -- a new campaign (G5 review P2-1): default lives, score 0, level 0
        self:fresh_session(self.session.entry_stage, campaign.default_start(self.edit.values))
      end
      self.start_reason = "R restart"
      self:start()
    elseif key == "return" and has_prog(self.rules) then
      if self.phase == "tally" and self.phase_ticks >= M.TALLY_MIN_TICKS then
        self:continue()
      end
    elseif key == "f6" and self.stage then
      if has_prog(self.rules) then
        self:fresh_session(campaign.cycle_stage(self.session, self.session.stage))
      else
        self.stage = M.next_stage(self.stage)
      end
      self.start_reason = "F6 stage"
      self:start()
    elseif key == "shift_f6" then
      if has_prog(self.rules) then
        self:fresh_session(campaign.next_chapter_stage(self.session, self.session.stage))
      else
        self.stage = campaign.next_chapter_stage({ stages = M.STAGES }, self.stage)
      end
      self.start_reason = "Shift+F6 chapter"
      self:start()
    elseif key == "f6" then
      self.arena_name = M.next_arena(self.arena_name)
      self:start()
    elseif key == "f7" then
      if has_prog(self.rules) then
        -- the fresh session's start level 0 -> 1 -> 2 -> 3 -> 0, at the
        -- current stage
        local s = self.session.start
        self:fresh_session(
          self.session.stage,
          { lives = s.lives, score = s.score, level = (s.level + 1) % 4 }
        )
        self.dev.level = self.session.start.level
      else
        self.player_level = (self.player_level + 1) % 4
      end
      self.start_reason = "F7 level"
      self:start()
    elseif key == "f5" then
      edit:toggle()
    elseif key == "f9" then
      self.debug_strip = not self.debug_strip
    elseif key == "f10" then
      -- flash accessibility control (C5, T1): full -> reduced -> off ->
      -- full, independent of every other toggle; it applies at once, also
      -- to effects already running
      self.flash = M.next_flash(self.flash)
      fxm.set_flash(self.pres.fx, self.flash)
    elseif key == "1" then
      self.post.lights = not self.post.lights
    elseif key == "2" then
      self.post.bloom = not self.post.bloom
    elseif key == "3" then
      self.post.crt = not self.post.crt
    elseif key == "4" then
      local on = not (self.post.lights or self.post.bloom)
      self.post.lights, self.post.bloom = on, on
    elseif key == "5" then
      self.post.preset = M.next_preset(self.post.preset)
    elseif key == "f8" then
      -- Save an independent snapshot; the live recording continues as is.
      local path, err = ctx.save_replay(recorder.snapshot(self.recording, self.world))
      if path then
        self.save_status = { ok = true, text = "REPLAY SAVED", ttl = M.SAVE_STATUS_TTL }
        print("arena: recording saved to " .. path)
      else
        self.save_status = { ok = false, text = "REPLAY SAVE FAILED", ttl = M.SAVE_STATUS_TTL }
        print("arena: recording NOT saved: " .. tostring(err))
      end
    elseif edit.open then
      if key == "[" then
        edit:select(-1)
      elseif key == "]" then
        edit:select(1)
      elseif key == "-" then
        changed = edit:adjust(-1)
      elseif key == "=" then
        changed = edit:adjust(1)
      elseif key == "backspace" then
        changed = edit:reset()
      end
    end
    if changed then
      self.start_reason = "F5 tuning"
      self:start()
    end
  end

  -- The draw input of one frame. `world` (optional) replaces the world for
  -- this frame only: the shader check draws read-only copies (an entity
  -- removed or moved) to prove concealment; the real world is untouched.
  function state:view_model(world)
    return {
      world = world or self.world,
      pres = self.pres,
      counts = self.counts,
      flash = self.flash,
      debug_strip = self.debug_strip,
      hud_preview = self.hud_preview,
      post = self.post,
      edit = self.edit,
      modified = self.edit:modified(),
      save_status = self.save_status,
      pad_status = self.pad_status,
      audio_status = ctx.audio_status and ctx.audio.status() or nil,
      title = self.stage and ("STAGE %02d"):format(self.stage) or M.TITLES[self.arena_name],
      stage_name = self.stage_name,
      env = self.env,
      env_override = self.env and ctx.env or nil,
      overlay = self.overlay,
      motion_alpha = not world and not self.transition and ctx.product and ctx.product:alpha()
        or nil,
      shake = self.shake,
      controls = ctx.product and ctx.product.settings.bindings or nil,
      pad_owners = ctx.product and ctx.product.devices.slots.owner or nil,
      probe = self.probe,
    }
  end

  function state:draw()
    if ctx.product then
      self:prepare_product_frame()
      if self.transition then
        local t = self.transition
        local motion = not ctx.product.settings.reduced_motion
        if t.installed and motion then
          require("src.render.arena_view").draw(self:view_model())
        end
        require("src.ui.menu").stage_card(love.graphics, t, campaign.chapter_of(t.stage), motion)
        return
      elseif not self.world then
        return
      end
    else
      self:warm_frame()
    end
    require("src.render.arena_view").draw(self:view_model())
  end

  -- Smoke report fields: player positions (u; "-" for a player that does
  -- not exist, P2 in a 1P stage), the state hash and the arena (or
  -- "stageNN-<players>p").
  function state:smoke_info()
    local pos = {}
    for _, t in ipairs(self.world.tanks) do
      if t.kind == "player" then
        pos[t.slot] = ("%d,%d"):format(t.x, t.y)
      end
    end
    return {
      p1 = pos[1] or "-",
      p2 = pos[2] or "-",
      hash = sim.hash(self.world),
      arena = self.stage and ("stage%02d-%dp"):format(self.stage, self.players) or self.arena_name,
    }
  end

  return state
end

return M
