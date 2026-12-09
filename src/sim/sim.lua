-- The simulation entry points: sim.new, sim.step (the only mutator) and
-- sim.hash. Pure Lua (TECHNICAL_DESIGN §4, §5).
--
-- Tick order: input -> AI decisions (campaign) -> tank movement (with ice)
-- -> bullet spawn (muzzle destruction, HQ) -> bullet phase (destruction and
-- HQ hits in (d)) -> removals -> respawns -> enemy spawner (campaign) ->
-- outcome (campaign) -> events. Arena worlds have no enemies, HQ, spawner
-- or outcome, so for them this is exactly the G1-G3 order (G4_PLAN §15).

local world = require("src.sim.world")
local move = require("src.sim.move")
local bullets = require("src.sim.bullets")
local destruction = require("src.sim.destruction")
local ai = require("src.sim.ai")
local stage = require("src.sim.stage")
local archetypes = require("src.sim.archetypes")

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

  -- AI decisions: every present enemy in tank order (C1).
  if campaign then
    ai.phase(w)
  end

  -- Tank movement in entity order, including ice slides (G2 plan §7).
  -- Enemies drive their AI direction at their archetype speed.
  for _, t in ipairs(w.tanks) do
    if t.present then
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
        if input_for(frame, t).fire_pressed then
          bullets.try_fire(w, t, batch)
        end
      elseif t.kind == "turret" and turret_now then
        bullets.try_fire(w, t, batch)
      elseif t.kind == "enemy" and t.ai_fire then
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
  local delay = campaign and tu.player_respawn_delay or 1
  for _, t in ipairs(w.tanks) do
    if t.hit_pending then
      t.hit_pending = false
      t.present = false
      t.respawn_tick = w.tick + delay
      t.respawn_reported = false
      move.clear_ice(t)
    end
  end
  if campaign then
    stage.remove_dead(w)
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
          t.level = w.player_level
          move.clear_ice(t)
          world.emit(w, { type = "tank_respawn", tank = t.id, x = t.x, y = t.y })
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
