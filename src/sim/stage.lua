-- Campaign stage state: roster, spawner, enemy removal and the outcome
-- (G4_PLAN §15.5, decisions G4-D3, G4-D4, G4-D7, clarifications C4, C5;
-- GAME_DESIGN §4.4, §4.6, §10; TECHNICAL_DESIGN §5). Pure Lua.
--
-- A world built from a campaign level (src/sim/level.parse, profile
-- "campaign") carries, besides the arena fields:
--   mode = "campaign", stage (level id), players (1 or 2),
--   next_tank_id   monotonic; 1 and 2 are the player slots, enemies take
--                  3, 4, ... in spawn order, never reused
--   hq             src/sim/hq.lua
--   spawner = { roster = { 20 archetype names }, points = { {x, y} x 3,
--               left to right }, next (roster position of the next marker,
--               1..21), rot (rotation position 1..3), cooldown, spawned,
--               destroyed, marker = nil | { roster, archetype, point, x, y,
--               left, deferred }, interval, cap }
--   outcome = nil | "victory" | "defeat", outcome_tick, clear_at (the
--   victory deadline, armed by the 20th removal)
-- Arena worlds have none of these and never call this module.

local units = require("src.sim.units")
local archetypes = require("src.sim.archetypes")
local move = require("src.sim.move")
local geom = require("src.sim.geom")
local progress = require("src.sim.progress")

local M = {}

M.ROSTER_TOTAL = 20
-- Rotation over the three spawn points sorted left to right:
-- center -> right -> left (GAME_DESIGN §4.4, UNV order).
M.ROTATION = { 2, 3, 1 }
M.FIRST_ENEMY_ID = 3

local T = units.TANK

-- The 20-entry spawn order: the level's sequence, or a Fisher-Yates
-- shuffle of the roster counts (base order basic..., fast..., power...,
-- armor...) drawn from `rng` (19 range calls, i = 20 .. 2, j = range(1, i)).
function M.roster(meta, rng)
  local out = {}
  if meta.sequence then
    for i = 1, #meta.sequence do
      out[i] = archetypes.CHAR[meta.sequence:sub(i, i)]
    end
    return out
  end
  for _, name in ipairs(archetypes.ORDER) do
    for _ = 1, meta.roster[name] do
      out[#out + 1] = name
    end
  end
  for i = #out, 2, -1 do
    local j = rng:range(1, i)
    out[i], out[j] = out[j], out[i]
  end
  return out
end

-- Spawn interval of a stage (G4_PLAN §6, §15.5).
function M.interval(tu, stage, players)
  local v = tu.spawn_interval_base - tu.spawn_interval_step * (stage - 1)
  if v < tu.spawn_interval_min then
    v = tu.spawn_interval_min
  end
  if players == 2 then
    v = math.floor(v * tu.spawn_interval_2p_pct / 100)
    if v < 1 then
      v = 1
    end
  end
  return v
end

-- Adds the campaign state to a new world (called by world.new). `built` is
-- a parsed campaign level; `players` is 1 or 2.
function M.init(w, built, players)
  assert(players == 1 or players == 2, "stage: players must be 1 or 2")
  assert(built.hq and #built.enemy_spawns == 3, "stage: a campaign battlefield is required")
  local tu = w.tuning
  w.mode = "campaign"
  w.stage = built.meta.id
  w.players = players
  w.next_tank_id = M.FIRST_ENEMY_ID
  w.hq = { x = built.hq.x, y = built.hq.y, alive = true }
  local points = {}
  for i, e in ipairs(built.enemy_spawns) do
    points[i] = { x = e.x, y = e.y }
  end
  table.sort(points, function(a, b)
    return a.x < b.x
  end)
  w.spawner = {
    roster = M.roster(built.meta, w.rng),
    points = points,
    next = 1,
    rot = 1,
    cooldown = 0,
    spawned = 0,
    destroyed = 0,
    marker = nil,
    interval = M.interval(tu, w.stage, players),
    cap = players == 2 and tu.max_enemies_2p or tu.max_enemies_1p,
  }
  w.outcome = nil
  w.outcome_tick = nil
  w.clear_at = nil
end

-- True once the stage can no longer change its spawns or respawns: the HQ
-- is destroyed or an outcome is set (C4); under rules 2 also when every
-- participating player is out (G5_PLAN §5.2).
function M.terminal(w)
  return w.outcome ~= nil or not w.hq.alive or (w.prog ~= nil and progress.all_out(w))
end

-- Enemies in the tank list (dead ones included until the removals phase).
function M.on_field(w)
  local n = 0
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" then
      n = n + 1
    end
  end
  return n
end

-- A new enemy tank for roster entry `idx` at (x, y), facing down.
function M.new_enemy(w, id, archetype, idx, x, y)
  local tu = w.tuning
  return {
    id = id,
    kind = "enemy",
    faction = "enemy",
    archetype = archetype,
    roster = idx,
    x = x,
    y = y,
    facing = "down",
    present = true,
    level = 0,
    spawn_x = x,
    spawn_y = y,
    spawn_facing = "down",
    respawn_tick = nil,
    respawn_reported = false,
    hit_pending = false,
    hits = 0,
    ice_dir = nil,
    slide_dir = nil,
    slide_rem = 0,
    hp = tu.enemy_hp[archetypes.INDEX[archetype]],
    dead = false,
    -- AI state (C1): no RNG is drawn at spawn; the first decision comes on
    -- the next AI phase.
    ai_dir = "down",
    ai_turn = 0,
    ai_fire_in = tu.ai_decision_period,
    ai_blocked = false,
    ai_fire = false,
  }
end

-- The spawner phase (tick order step 8; skipped by the caller once the
-- stage is terminal). At most one marker is pending.
function M.spawner_phase(w, emit)
  local sp = w.spawner
  if sp.cooldown > 0 then
    sp.cooldown = sp.cooldown - 1
  end
  local m = sp.marker
  if m then
    if m.left > 0 then
      m.left = m.left - 1
    end
    if m.left <= 0 then
      if move.box_blocked(w, m.x, m.y, nil) then
        if not m.deferred then
          m.deferred = true
          emit(w, { type = "spawn_blocked", point = m.point, x = m.x, y = m.y, roster = m.roster })
        end
      else
        local id = w.next_tank_id
        w.next_tank_id = id + 1
        local t = M.new_enemy(w, id, m.archetype, m.roster, m.x, m.y)
        if w.prog then
          progress.enemy_placed(w, t, emit) -- carrier mark; before tank_spawn
        end
        w.tanks[#w.tanks + 1] = t
        sp.spawned = sp.spawned + 1
        sp.marker = nil
        emit(w, {
          type = "tank_spawn",
          tank = id,
          archetype = m.archetype,
          x = m.x,
          y = m.y,
          point = m.point,
          roster = m.roster,
        })
      end
    end
  end
  if
    sp.marker == nil
    and sp.cooldown == 0
    and sp.next <= M.ROSTER_TOTAL
    and M.on_field(w) < sp.cap
  then
    local point = M.ROTATION[sp.rot]
    local p = sp.points[point]
    local archetype = sp.roster[sp.next]
    sp.marker = {
      roster = sp.next,
      archetype = archetype,
      point = point,
      x = p.x,
      y = p.y,
      left = w.tuning.spawn_marker_ticks,
      deferred = false,
    }
    emit(w, {
      type = "enemy_spawn_marker",
      point = point,
      x = p.x,
      y = p.y,
      archetype = archetype,
      roster = sp.next,
    })
    sp.next = sp.next + 1
    sp.rot = sp.rot % 3 + 1
    sp.cooldown = sp.interval
  end
end

-- Removals of dead enemies (tick order step 6): the list stays dense and in
-- id order. The 20th removal arms the victory deadline.
function M.remove_dead(w)
  local sp = w.spawner
  local kept, removed = {}, 0
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.dead then
      removed = removed + 1
    else
      kept[#kept + 1] = t
    end
  end
  if removed == 0 then
    return
  end
  w.tanks = kept
  sp.destroyed = sp.destroyed + removed
  if sp.destroyed == M.ROSTER_TOTAL and w.clear_at == nil then
    w.clear_at = w.tick + w.tuning.stage_clear_delay
  end
end

-- The outcome phase (tick order step 9): defeat is tested before victory,
-- so it wins, also on the deadline tick. Under rules 2 defeat is also "every
-- participating player is out" (reason players_out); the HQ reason wins a
-- same-tick tie (G5_PLAN §5.2). stage_clear and game_over then carry the
-- scores.
function M.outcome_phase(w, emit)
  if w.outcome then
    return
  end
  local kind, event
  if not w.hq.alive then
    kind = "game_over"
    event = { type = kind, stage = w.stage, players = w.players, reason = "hq_destroyed" }
  elseif w.prog and progress.all_out(w) then
    kind = "game_over"
    event = { type = kind, stage = w.stage, players = w.players, reason = "players_out" }
  elseif w.clear_at and w.tick >= w.clear_at then
    kind = "stage_clear"
    event = { type = kind, stage = w.stage, players = w.players, reason = "roster_destroyed" }
  else
    return
  end
  w.outcome = kind == "game_over" and "defeat" or "victory"
  w.outcome_tick = w.tick
  if w.prog then
    event.score = progress.scores(w)
  end
  emit(w, event)
end

local OUTCOME_CODE = { victory = 1, defeat = 2 }
local KIND_CODE = { player = 1, enemy = 2 }

-- Folds the campaign state into hasher h (after the cells; tag 201).
function M.hash(w, h)
  local sp, hq = w.spawner, w.hq
  h:int(201):int(w.stage):int(w.players):int(w.next_tank_id)
  h:int(hq.x):int(hq.y):bool(hq.alive):int(hq.by or -1):int(hq.destroyed_tick or -1)
  h:int(KIND_CODE[hq.by_kind] or 0):int(hq.by_slot or 0):int(hq.bullet or -1)
  h:int(hq.by_archetype and archetypes.CODE[hq.by_archetype] or 0)
  h:int(#sp.roster)
  for _, a in ipairs(sp.roster) do
    h:int(archetypes.CODE[a])
  end
  h:int(sp.next):int(sp.rot):int(sp.cooldown):int(sp.spawned):int(sp.destroyed)
  h:int(sp.interval):int(sp.cap)
  local m = sp.marker
  if m then
    h:int(1):int(m.roster):int(archetypes.CODE[m.archetype]):int(m.point)
    h:int(m.x):int(m.y):int(m.left):bool(m.deferred)
  else
    h:int(0)
  end
  h:int(OUTCOME_CODE[w.outcome] or 0):int(w.outcome_tick or -1):int(w.clear_at or -1)
end

-- Campaign invariants at the end of a tick (GAME_DESIGN §10: 6, 7, 10;
-- G4_PLAN §15.5). Appends messages to `out`.
function M.violations(w, out)
  local sp, hq = w.spawner, w.hq
  local enemies, last_id = 0, 0
  for _, t in ipairs(w.tanks) do
    if t.id <= last_id then
      out[#out + 1] = ("tanks: id %d after id %d (ids must ascend)"):format(t.id, last_id)
    end
    last_id = t.id
    if t.id >= w.next_tank_id then
      out[#out + 1] = ("tank %d: id >= next_tank_id %d"):format(t.id, w.next_tank_id)
    end
    if t.kind == "enemy" then
      enemies = enemies + 1
      if t.dead or not t.present then
        out[#out + 1] = ("enemy %d: dead or absent after the removals phase"):format(t.id)
      end
      if t.hp < 1 then
        out[#out + 1] = ("enemy %d: hp %d"):format(t.id, t.hp)
      end
    elseif t.kind == "player" then
      if t.slot ~= t.id or t.slot > w.players then
        out[#out + 1] = ("player %d: slot %s in a %dP stage"):format(
          t.id,
          tostring(t.slot),
          w.players
        )
      end
    else
      out[#out + 1] = ("tank %d: %s in a campaign stage"):format(t.id, tostring(t.kind))
    end
    if t.present and geom.overlaps(t.x, t.y, T, T, hq.x, hq.y, T, T) then
      out[#out + 1] = ("tank %d overlaps the HQ"):format(t.id)
    end
  end
  if enemies > sp.cap then
    out[#out + 1] = ("spawner: %d enemies on the field, cap %d"):format(enemies, sp.cap)
  end
  if not (sp.destroyed >= 0 and sp.destroyed <= sp.spawned and sp.spawned <= M.ROSTER_TOTAL) then
    out[#out + 1] = ("spawner: spawned %d, destroyed %d"):format(sp.spawned, sp.destroyed)
  end
  if enemies ~= sp.spawned - sp.destroyed then
    out[#out + 1] = ("spawner: %d enemies listed, spawned %d - destroyed %d"):format(
      enemies,
      sp.spawned,
      sp.destroyed
    )
  end
  if sp.next - 1 ~= sp.spawned + (sp.marker and 1 or 0) then
    out[#out + 1] = ("spawner: roster position %d with %d spawned and %s marker"):format(
      sp.next,
      sp.spawned,
      sp.marker and "a" or "no"
    )
  end
  if w.outcome == "victory" and sp.destroyed ~= M.ROSTER_TOTAL then
    out[#out + 1] = ("outcome: victory with %d destroyed"):format(sp.destroyed)
  end
  if not hq.alive and w.outcome ~= "defeat" then
    out[#out + 1] = "outcome: HQ destroyed without defeat in the same tick (invariant 7)"
  end
  if w.outcome == "defeat" and hq.alive and not (w.prog and progress.all_out(w)) then
    out[#out + 1] = "outcome: defeat with an intact HQ and a player left (invariant 13)"
  end
  if (sp.destroyed == M.ROSTER_TOTAL) ~= (w.clear_at ~= nil) then
    out[#out + 1] = "outcome: the clear deadline must be armed exactly by the 20th removal"
  end
end

return M
