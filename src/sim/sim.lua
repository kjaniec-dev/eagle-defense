-- The simulation entry points: sim.new, sim.step (the only mutator) and
-- sim.hash. Pure Lua (TECHNICAL_DESIGN §4, §5).
--
-- Tick order: [pickup (rules 2)] -> input -> AI decisions (campaign) -> tank
-- movement (with ice; stunned players skipped, rules 3) -> bullet spawn
-- (muzzle destruction, HQ; stunned players cannot fire, rules 3) -> bullet
-- phase (destruction and HQ hits in (d); a friendly hit marks a stun, rules 3)
-- -> removals [6.2 awards, 6.3 player lives, 6.4 timers (rules 2; the stun
-- countdown, rules 3), 6.5 stun application (rules 3)] -> respawns -> enemy
-- spawner (campaign) -> outcome (campaign) -> events. Arena worlds have no enemies, HQ, spawner
-- or outcome, so for them this is exactly the G1-G3 order (G4_PLAN §15);
-- rules 1 runs exactly the G4 order (G5_PLAN §5.1, behind `if w.prog`).

local world = require("src.sim.world")
local move = require("src.sim.move")
local bullets = require("src.sim.bullets")
local destruction = require("src.sim.destruction")
local ai = require("src.sim.ai")
local stage = require("src.sim.stage")
local progress = require("src.sim.progress")
local archetypes = require("src.sim.archetypes")
local rules_mod = require("src.sim.rules")
local stun = require("src.sim.stun")

local M = {}

M.new = world.new
M.hash = world.hash
M.violations = world.violations

local NO_INPUT = { dir = nil, fire = false, fire_pressed = false }

local function input_for(frame, t)
  if t.kind ~= "player" or not frame then
    return NO_INPUT
  end
  return frame[t.slot] or NO_INPUT
end

-- Turret dummies fire on a fixed schedule (GAME_DESIGN §11).
local function turret_fires(w)
  local tu = w.tuning
  local since = w.tick - tu.turret_first_shot
  return since >= 0 and since % tu.turret_period == 0
end

-- Advances the world by one fixed tick with the given InputFrame
-- ({ [1] = { dir, fire, fire_pressed }, [2] = ... }; nil means no input).
-- Once a campaign outcome is set, only the tick advances (G4-D7).
function M.step(w, frame)
  w.tick = w.tick + 1
  if w.outcome then
    return
  end
  local campaign = w.mode == "campaign"
  local tu = w.tuning
  local prog = w.prog

  -- Phase 1 (rules 2): power-up pickup, before everything else (G5_PLAN
  -- §5.1, §5.5.1).
  if prog then
    progress.pickup_phase(w, world.emit)
  end
  -- While the Clock runs (a pickup of this tick included) the enemies are
  -- frozen in phases 2-4 (G5_PLAN §5.5.5): no AI decision and no RNG draw,
  -- no movement (a slide in progress is suspended), no fire. They stay
  -- targets and blockers, and the spawner (phase 8) is not part of the AI.
  local frozen = prog ~= nil and prog.clock > 0

  -- AI decisions: every present enemy in tank order (C1).
  if campaign and not frozen then
    ai.phase(w)
  end

  -- Tank movement in entity order, including ice slides (G2 plan §7).
  -- Enemies drive their AI direction at their archetype speed.
  for _, t in ipairs(w.tanks) do
    -- (rules 3) a stunned player neither moves, snaps, turns nor slides
    local stunned = t.kind == "player" and t.stun > 0
    if t.present and not (frozen and t.kind == "enemy") and not stunned then
      if t.kind == "enemy" then
        local x0, y0, sliding = t.x, t.y, t.slide_dir ~= nil
        move.tank_tick(w, t, t.ai_dir, tu.enemy_speed[archetypes.INDEX[t.archetype]])
        ai.after_move(t, x0, y0, sliding)
      else
        move.tank_tick(w, t, input_for(frame, t).dir, tu.player_speed)
      end
    end
  end

  -- Bullet spawn: one shot per fire press (no auto-repeat), turret
  -- schedule, enemy fire requests. Muzzle impacts form one destruction
  -- batch, applied after the last tank (clarification C1).
  local turret_now = turret_fires(w)
  local batch = destruction.new_batch()
  for _, t in ipairs(w.tanks) do
    if t.present then
      if t.kind == "player" then
        -- (rules 3) a press during a stun is lost, never buffered
        if input_for(frame, t).fire_pressed and t.stun == 0 then
          bullets.try_fire(w, t, batch)
        end
      elseif t.kind == "turret" and turret_now then
        bullets.try_fire(w, t, batch)
      elseif t.kind == "enemy" and t.ai_fire and not frozen then
        bullets.try_fire(w, t, batch)
      end
    end
    if t.kind == "enemy" then
      t.ai_fire = false
    end
  end
  destruction.apply(w, batch)

  bullets.phase(w)

  -- Removals: consumed bullets; hit players leave the field and are
  -- scheduled to respawn (next tick in arenas, after player_respawn_delay
  -- in a stage); dead enemies leave the tank list.
  bullets.remove_dead(w)
  -- 6.2 (rules 2): awards for dead enemies in tank order, then drops, before
  -- the player losses of 6.3 (a kill and a death in one tick: kill first).
  if prog then
    progress.award_phase(w, world.emit)
  end
  local delay = campaign and tu.player_respawn_delay or 1
  for _, t in ipairs(w.tanks) do
    if t.hit_pending then
      t.hit_pending = false
      t.present = false
      -- (rules 3) a lost life clears the stun and any pending mark
      if t.kind == "player" then
        stun.clear(t)
      end
      -- 6.3 (rules 2): a life is lost and the level resets; the last life
      -- eliminates the player for good: no respawn is scheduled
      local out = prog and progress.player_lost(w, t, world.emit)
      t.respawn_tick = (not out) and (w.tick + delay) or nil
      t.respawn_reported = false
      move.clear_ice(t)
    end
  end
  if campaign then
    stage.remove_dead(w)
  end
  -- 6.4 (rules 2): timers (shields, the Clock) and the Shovel upkeep
  if prog then
    progress.timers(w, world.emit)
  end
  -- 6.5 (rules 3): pending friendly-fire stuns become stuns, after the timers,
  -- so a stun starts on the next tick and lasts exactly stun_ticks ticks
  if rules_mod.has_stun(w.rules) then
    stun.apply(w, world.emit, move.clear_ice)
  end
  local terminal = campaign and stage.terminal(w)

  -- Respawns (G1-D2): deferred while any tank (or the HQ) occupies the
  -- spawn box; bullets never block a respawn. None once a stage is
  -- terminal (C4).
  if not terminal then
    for _, t in ipairs(w.tanks) do
      if t.respawn_tick and t.respawn_tick <= w.tick and not t.present then
        if move.box_blocked(w, t.spawn_x, t.spawn_y, t) then
          if not t.respawn_reported then
            t.respawn_reported = true
            world.emit(w, { type = "respawn_blocked", tank = t.id })
          end
        else
          t.x, t.y, t.facing = t.spawn_x, t.spawn_y, t.spawn_facing
          t.present = true
          t.respawn_tick = nil
          t.respawn_reported = false
          -- rules 2: the level was reset at the hit and the new tank is
          -- shielded (G5_PLAN §5.2); rules 1 respawns at player_level
          local event = { type = "tank_respawn", tank = t.id, x = t.x, y = t.y }
          if prog then
            t.level = 0
            t.shield = tu.spawn_shield_ticks
            event.shield = t.shield
          else
            t.level = w.player_level
          end
          move.clear_ice(t)
          world.emit(w, event)
        end
      end
    end
  end

  if campaign then
    if not terminal then
      stage.spawner_phase(w, world.emit)
    end
    stage.outcome_phase(w, world.emit)
  end
end

return M
