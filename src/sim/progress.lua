-- Rules-2 progression state and rules (G5_PLAN §4.2, §4.3, §5.2, §5.3, §5.9):
-- lives, spawn shield, elimination, scoring, extra lives, the hash tail and
-- the progression invariants. Pure Lua; nothing here draws from any RNG.
--
-- Everything is reached from the shared engine through `if w.prog then`
-- seams (src/sim/sim.lua, bullets.lua, stage.lua, world.lua); a rules-1
-- world has no `w.prog` and never calls this module.
--
-- The power-up rules (item stream, carriers and drops, the pickup phase and
-- the Star, Grenade, Helmet, Clock and Tank effects, the Clock countdown)
-- live here; the Shovel's rules are in src/sim/shovel.lua, called from the
-- pickup (phase 1) and from the timers (6.4).
--
-- w.prog = {
--   players = { [slot] = { lives, out, score, next_extra, kills = {4},
--                          pickups, stage_kills = {4}, stage_pickups,
--                          entry_score, capped } }   -- participating slots
--   powerup = nil | { id, kind, x, y },              -- at most one
--   next_powerup_id, carriers_spawned, drops,        -- bookkeeping
--   rng,       -- the item RNG stream (own seed, never the AI's)
--   clock,     -- ticks left, 0 = inactive
--   shovel = { left, blocks = { 8 x state } },       -- src/sim/shovel.lua
--   grenaded = { 4 },                                -- Grenade kills
-- }

local rng_mod = require("src.core.rng")
local units = require("src.sim.units")
local geom = require("src.sim.geom")
local terrain = require("src.sim.terrain")
local archetypes = require("src.sim.archetypes")
local powerups = require("src.sim.powerups")
local shovel = require("src.sim.shovel")
local rules_mod = require("src.sim.rules")
local stun = require("src.sim.stun")

local M = {}

local T = units.TANK

local SLOTS = { 1, 2 }
M.BLOCK_COUNT = 8

local BLOCK_CODE = { idle = 0, steel = 1, wait_steel = 2, wait_brick = 3 }

local function zeros4()
  return { 0, 0, 0, 0 }
end

-- The entry state of one participating slot (G5_PLAN §4.3, §6.1): a fresh
-- session (c = nil) or the carry. `next_extra` and `entry_score` are
-- derived, the stage counters and `capped` start fresh.
local function new_player(tu, c)
  local score = c and c.score or 0
  local lives = c and c.lives or tu.start_lives
  local step = tu.extra_life_score
  local kills = zeros4()
  if c then
    for i = 1, 4 do
      kills[i] = c.kills[i]
    end
  end
  return {
    lives = lives,
    out = lives == 0,
    score = score,
    next_extra = step * (math.floor(score / step) + 1),
    kills = kills,
    pickups = c and c.pickups or 0,
    stage_kills = zeros4(),
    stage_pickups = 0,
    entry_score = score,
    capped = false,
  }
end

-- Builds w.prog. opts = { players = 1 | 2, carry = nil | validated carry,
-- seed = the world seed } (absent carry: a fresh session). Called by
-- world.new before the tanks are created, so out players (carry lives = 0)
-- get no tank. Creates the item RNG stream, seeded from the world seed.
function M.init(w, opts)
  local players = {}
  for slot = 1, opts.players do
    players[slot] = new_player(w.tuning, opts.carry and opts.carry[slot] or nil)
  end
  local blocks = {}
  for i = 1, M.BLOCK_COUNT do
    blocks[i] = "idle"
  end
  w.prog = {
    players = players,
    powerup = nil,
    next_powerup_id = 1,
    carriers_spawned = 0,
    drops = 0,
    rng = rng_mod.new(powerups.item_seed(opts.seed or 1)),
    clock = 0,
    shovel = { left = 0, blocks = blocks },
    grenaded = zeros4(),
  }
  return w.prog
end

-- True when every participating player is out (G5_PLAN §5.2).
function M.all_out(w)
  for slot = 1, w.players do
    if not w.prog.players[slot].out then
      return false
    end
  end
  return true
end

-- { [slot] = score } of the participating players (stage_clear / game_over).
function M.scores(w)
  local out = {}
  for slot = 1, w.players do
    out[slot] = w.prog.players[slot].score
  end
  return out
end

-- The Shovel pickup's effect (G5_PLAN §5.6.3), called from the pickup after
-- the score: fortify the eight enclosure blocks (unless a tank stands on
-- one), set `shovel.left` to `shovel_ticks`, re-arm the warning. The rules
-- live in src/sim/shovel.lua.
function M.shovel_fortify(w, _, emit)
  shovel.fortify(w, emit)
end

-- The effect of each power-up kind for the collecting tank `t` (G5_PLAN
-- §5.5.3), run after `powerup_taken` and the 500 points.
local EFFECT = {}

function EFFECT.star(w, t, emit)
  local before = t.level
  t.level = before < powerups.STAR_MAX and before + 1 or powerups.STAR_MAX
  emit(w, { type = "player_upgraded", slot = t.slot, level = t.level, changed = t.level ~= before })
end

-- Every enemy that is present and not dead is destroyed at once, in tank
-- order, with no tank_hit, no score and no carrier drop (F4): it is dead and
-- absent from this instant, so every later phase of the tick (AI, movement,
-- fire, bullets, collision, spawn blocking) already ignores it exactly as it
-- ignores an enemy a bullet killed; only its removal and the roster
-- accounting remain, in phase 6.2. A pending spawn marker is not an enemy.
function EFFECT.grenade(w, t, emit)
  for _, e in ipairs(w.tanks) do
    if e.kind == "enemy" and e.present and not e.dead then
      e.dead = true
      e.present = false
      emit(w, {
        type = "tank_destroyed",
        tank = e.id,
        archetype = e.archetype,
        x = e.x,
        y = e.y,
        by = t.id,
        by_kind = "powerup",
        by_slot = t.slot,
        cause = "grenade",
        roster = e.roster,
      })
    end
  end
end

-- Spawn protection and Helmet share one counter: never stacks, never
-- shortens.
function EFFECT.helmet(w, t)
  local ticks = w.tuning.helmet_ticks
  if t.shield < ticks then
    t.shield = ticks
  end
end

-- Any player's pickup refreshes the one global counter to the full value.
function EFFECT.clock(w)
  w.prog.clock = w.tuning.clock_ticks
end

function EFFECT.shovel(w, t, emit)
  M.shovel_fortify(w, t, emit)
end

function EFFECT.tank(w, t, emit)
  local p = w.prog.players[t.slot]
  local granted = p.lives < w.tuning.max_lives
  if granted then
    p.lives = p.lives + 1
  end
  emit(w, {
    type = "extra_life",
    slot = t.slot,
    lives = p.lives,
    granted = granted,
    source = "powerup",
    reason = (not granted) and "max_lives" or nil,
  })
end

-- A pickup (G5_PLAN §5.5.2): the power-up leaves the field; powerup_taken;
-- the 500 points (and the extra life they may cause); the effect and its own
-- events.
local function collect(w, t, u, emit)
  w.prog.powerup = nil
  emit(w, { type = "powerup_taken", id = u.id, kind = u.kind, slot = t.slot, x = u.x, y = u.y })
  M.award(w, t.slot, w.tuning.score_powerup, { reason = "powerup", x = u.x, y = u.y }, emit)
  EFFECT[u.kind](w, t, emit)
end

-- Phase 1 (G5_PLAN §5.1, §5.5.1): the pickup runs first in the tick, on the
-- positions the previous tick left behind. The lowest-slot present player
-- whose box overlaps the power-up (touching edges do not count) collects it;
-- tanks are listed in slot order, enemies never collect.
function M.pickup_phase(w, emit)
  local u = w.prog.powerup
  if not u then
    return
  end
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.present and geom.overlaps(t.x, t.y, T, T, u.x, u.y, T, T) then
      collect(w, t, u, emit)
      return
    end
  end
end

-- Spawner seam (phase 8): a tank placed for roster position t.roster. The
-- 4th, 11th and 18th are carriers (G5_PLAN §5.4); a placed carrier removes
-- the uncollected power-up (powerup_removed, emitted before tank_spawn).
function M.enemy_placed(w, t, emit)
  local prog = w.prog
  for _, r in ipairs(powerups.CARRIER_ROSTER) do
    if r == t.roster then
      t.carrier = true
      prog.carriers_spawned = prog.carriers_spawned + 1
      local u = prog.powerup
      if u then
        prog.powerup = nil
        emit(w, { type = "powerup_removed", id = u.id, kind = u.kind, reason = "carrier_spawned" })
      end
      return
    end
  end
end

-- Adds `points` to a player's score (cap score_max) and grants the extra
-- lives it crosses (G5_PLAN §5.3): after each award, while score >=
-- next_extra the threshold advances by extra_life_score and one life is
-- granted unless the player is out or at max_lives. Emits `score` and one
-- `extra_life` per threshold. `info` = { reason, archetype, x, y }.
function M.award(w, slot, points, info, emit)
  local tu = w.tuning
  local p = w.prog.players[slot]
  local total = p.score + points
  if total > tu.score_max then
    total = tu.score_max
    p.capped = true
  end
  p.score = total
  if info.reason == "powerup" then
    p.pickups = p.pickups + 1
    p.stage_pickups = p.stage_pickups + 1
  end
  emit(w, {
    type = "score",
    slot = slot,
    points = points,
    reason = info.reason,
    archetype = info.archetype,
    total = total,
    x = info.x,
    y = info.y,
  })
  while p.score >= p.next_extra do
    p.next_extra = p.next_extra + tu.extra_life_score
    local granted, why = false, nil
    if p.out then
      why = "out"
    elseif p.lives >= tu.max_lives then
      why = "max_lives"
    else
      p.lives = p.lives + 1
      granted = true
    end
    emit(w, {
      type = "extra_life",
      slot = slot,
      lives = p.lives,
      granted = granted,
      source = "score", -- the threshold life; the Tank power-up's is "powerup"
      reason = why,
    })
  end
end

-- Phase 6.2 drop processing for one enemy in tank order (G5_PLAN §5.4): a
-- carrier whose first effective hit set `drop_due` (in the bullet phase or
-- at the muzzle; a Grenade never sets it) drops a power-up, after its award
-- and before its removal, also when that hit killed it. Item-stream
-- consumption: candidates first, without a draw; none -> no draw,
-- powerup_failed, the drop is spent and any uncollected power-up stays;
-- otherwise the kind (range 1..6 over powerups.KINDS, overridden by the
-- world's item_kinds entry of this drop, the draw still happens), then the
-- position (range 1..n). A new power-up replaces an uncollected one.
function M.process_drop(w, t, emit)
  if not t.drop_due then
    return
  end
  t.drop_due = nil
  local prog = w.prog
  prog.drops = prog.drops + 1
  local list = powerups.candidates(w)
  if #list == 0 then
    emit(w, { type = "powerup_failed", reason = "no_location", roster = t.roster })
    return
  end
  local kind = powerups.KINDS[prog.rng:range(1, #powerups.KINDS)]
  local at = list[prog.rng:range(1, #list)]
  kind = w.item_kinds[prog.drops] or kind
  local old = prog.powerup
  if old then
    emit(w, { type = "powerup_removed", id = old.id, kind = old.kind, reason = "replaced" })
  end
  local u = { id = prog.next_powerup_id, kind = kind, x = at.x, y = at.y }
  prog.next_powerup_id = u.id + 1
  prog.powerup = u
  emit(w, {
    type = "powerup_spawned",
    id = u.id,
    kind = kind,
    x = u.x,
    y = u.y,
    by = t.id,
    roster = t.roster,
  })
end

-- Phase 6.2 (G5_PLAN §5.1, §5.3): awards for dead enemies in tank (id)
-- order, each to the slot of the killing bullet, whether that player is
-- alive, respawning or out. A dead enemy without `kill_slot` is a Grenade
-- kill: it scores nothing and counts in `grenaded[archetype]`.
function M.award_phase(w, emit)
  local tu = w.tuning
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" then
      if t.dead and t.kill_slot then
        local i = archetypes.INDEX[t.archetype]
        local p = w.prog.players[t.kill_slot]
        p.kills[i] = p.kills[i] + 1
        p.stage_kills[i] = p.stage_kills[i] + 1
        M.award(w, t.kill_slot, tu.score_kill[i], {
          reason = "kill",
          archetype = t.archetype,
          x = t.x,
          y = t.y,
        }, emit)
      elseif t.dead then
        local i = archetypes.INDEX[t.archetype]
        w.prog.grenaded[i] = w.prog.grenaded[i] + 1
      end
      M.process_drop(w, t, emit)
    end
  end
end

-- Phase 6.3 for one player tank whose hit was not absorbed (G5_PLAN §5.2):
-- one life is lost, the upgrade level resets at the hit. Returns true when
-- the player is out for good (no respawn is scheduled by the caller).
function M.player_lost(w, t, emit)
  local p = w.prog.players[t.slot]
  p.lives = p.lives - 1
  t.level = 0
  emit(w, { type = "player_life_lost", slot = t.slot, lives = p.lives, tank = t.id })
  if p.lives <= 0 then
    p.out = true
    emit(w, { type = "player_eliminated", slot = t.slot })
    return true
  end
  return false
end

-- Phase 6.4 (G5_PLAN §5.5.4): timers decrement once per tick, after every
-- phase that reads them. Shields in slot order, then (rules 3) the stun, then
-- the clock, then the shovel.
function M.timers(w, emit)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.shield > 0 then
      t.shield = t.shield - 1
      if t.shield == 0 then
        emit(w, { type = "effect_expired", effect = "shield", slot = t.slot })
      end
    end
  end
  if rules_mod.has_stun(w.rules) then
    stun.countdown(w, emit) -- G6 (rules 3): after the shields, in slot order
  end
  M.clock_timer(w, emit)
  M.shovel_upkeep(w, emit)
end

-- The Clock countdown and its `effect_expired` event; a refresh in the last
-- frozen tick (phase 1) leaves 600 before this decrement, so no event.
function M.clock_timer(w, emit)
  local prog = w.prog
  if prog.clock > 0 then
    prog.clock = prog.clock - 1
    if prog.clock == 0 then
      emit(w, { type = "effect_expired", effect = "clock" })
    end
  end
end

-- Shovel countdown, expiry, retries and the warning (G5_PLAN §5.6.4).
function M.shovel_upkeep(w, emit)
  shovel.upkeep(w, emit)
end

-- Folds the progression state into hasher h (tag 301, G5_PLAN §5.9), after
-- the campaign block. Order: rules, item_kinds (F3: length, kind codes),
-- per participating slot the player fields, the power-up, the counters, the
-- item RNG state, the clock, the shovel and the grenade tallies.
function M.hash(w, h)
  local prog = w.prog
  h:int(301):int(w.rules)
  h:int(#w.item_kinds)
  for _, k in ipairs(w.item_kinds) do
    h:int(powerups.CODE[k])
  end
  for _, slot in ipairs(SLOTS) do
    local p = prog.players[slot]
    if p then
      h:int(p.lives):bool(p.out):int(p.score):int(p.next_extra)
      for i = 1, 4 do
        h:int(p.kills[i])
      end
      h:int(p.pickups)
      for i = 1, 4 do
        h:int(p.stage_kills[i])
      end
      h:int(p.stage_pickups):int(p.entry_score):bool(p.capped)
    end
  end
  local u = prog.powerup
  if u then
    h:int(1):int(u.id):int(powerups.CODE[u.kind]):int(u.x):int(u.y)
  else
    h:int(0)
  end
  h:int(prog.next_powerup_id):int(prog.carriers_spawned):int(prog.drops)
  h:int(prog.rng and prog.rng:get_state() or 0)
  h:int(prog.clock):int(prog.shovel.left)
  for i = 1, M.BLOCK_COUNT do
    h:int(BLOCK_CODE[prog.shovel.blocks[i]])
  end
  for i = 1, 4 do
    h:int(prog.grenaded[i])
  end
end

local function tank_of_slot(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- Progression invariants 11, 12 and 13 (GAME_DESIGN §10; G5_PLAN §5.9).
-- Appends messages to `out`. (Invariant 13's "defeat implies the HQ is
-- destroyed or every player is out" lives in stage.violations.)
function M.violations(w, out)
  local tu, prog = w.tuning, w.prog
  for slot = 1, w.players do
    local p = prog.players[slot]
    local t = tank_of_slot(w, slot)
    local tag = ("player %d"):format(slot)
    if not (p.lives >= 0 and p.lives <= tu.max_lives) then
      out[#out + 1] = ("%s: %d lives (0..%d)"):format(tag, p.lives, tu.max_lives)
    end
    if p.out ~= (p.lives == 0) then
      out[#out + 1] = ("%s: out=%s with %d lives"):format(tag, tostring(p.out), p.lives)
    end
    if t then
      if p.out and (t.present or t.respawn_tick) then
        out[#out + 1] = tag .. ": out but present or awaiting a respawn"
      end
      if t.present and p.lives < 1 then
        out[#out + 1] = tag .. ": present without a life"
      end
      if not p.out and not t.present and not t.respawn_tick then
        out[#out + 1] = tag .. ": absent without a respawn and not out"
      end
      if t.shield < 0 or t.shield > math.max(tu.helmet_ticks, tu.spawn_shield_ticks) then
        out[#out + 1] = ("%s: shield %d"):format(tag, t.shield)
      end
    elseif not p.out then
      out[#out + 1] = tag .. ": no tank but not out"
    end
    local step = tu.extra_life_score
    if p.next_extra ~= step * (math.floor(p.score / step) + 1) then
      out[#out + 1] = ("%s: next_extra %d for score %d"):format(tag, p.next_extra, p.score)
    end
    if p.score < 0 or p.score > tu.score_max then
      out[#out + 1] = ("%s: score %d outside 0..%d"):format(tag, p.score, tu.score_max)
    end
    if not p.capped then
      local tally = p.stage_pickups * tu.score_powerup
      for i = 1, 4 do
        tally = tally + p.stage_kills[i] * tu.score_kill[i]
      end
      if p.score - p.entry_score ~= tally then
        out[#out + 1] = ("%s: score gained %d, tally %d"):format(
          tag,
          p.score - p.entry_score,
          tally
        )
      end
    end
  end
  if prog.clock < 0 or (tu.clock_ticks and prog.clock > tu.clock_ticks) then
    out[#out + 1] = ("clock %d outside 0..%d"):format(prog.clock, tu.clock_ticks or 0)
  end
  local sh = prog.shovel
  if sh.left < 0 or (tu.shovel_ticks and sh.left > tu.shovel_ticks) then
    out[#out + 1] = ("shovel.left %d outside 0..%d"):format(sh.left, tu.shovel_ticks or 0)
  end
  for i = 1, M.BLOCK_COUNT do
    local s = sh.blocks[i]
    local running = s == "steel" or s == "wait_steel"
    if (sh.left > 0) ~= running then
      out[#out + 1] = ("shovel block %d is %s with left = %d"):format(i, s, sh.left)
    end
    if s == "steel" then -- fortified: steel, or shot open by a star-3 player
      local _, _, cells = shovel.block(i)
      for _, c in ipairs(cells) do
        local code = w.cells[c]
        if code ~= terrain.CODE.steel and code ~= terrain.EMPTY then
          out[#out + 1] = ("shovel block %d is steel but cell %d is %s"):format(
            i,
            c,
            tostring(terrain.NAME[code + 1])
          )
        end
      end
    end
  end
  local u = prog.powerup
  if u then
    if not powerups.INDEX[u.kind] then
      out[#out + 1] = ("power-up %d: unknown kind %s"):format(u.id, tostring(u.kind))
    end
    if u.x < 0 or u.y < 0 or u.x + T > units.FIELD or u.y + T > units.FIELD then
      out[#out + 1] = ("power-up %d: outside the field at %d,%d (invariant 5)"):format(
        u.id,
        u.x,
        u.y
      )
    end
    if u.id >= prog.next_powerup_id then
      out[#out + 1] = ("power-up id %d >= next_powerup_id %d"):format(u.id, prog.next_powerup_id)
    end
  end
  if prog.carriers_spawned > 3 or prog.drops > prog.carriers_spawned then
    out[#out + 1] = ("carriers %d, drops %d (at most 3, drops <= carriers)"):format(
      prog.carriers_spawned,
      prog.drops
    )
  end
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.carrier then
      local ok = false
      for _, r in ipairs(powerups.CARRIER_ROSTER) do
        ok = ok or r == t.roster
      end
      if not ok then
        out[#out + 1] = ("enemy %d: carrier at roster position %d"):format(t.id, t.roster)
      end
    end
  end
end

return M
