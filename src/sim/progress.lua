-- Rules-2 progression state and rules (G5_PLAN §4.2, §4.3, §5.2, §5.3, §5.9):
-- lives, spawn shield, elimination, scoring, extra lives, the hash tail and
-- the progression invariants. Pure Lua; nothing here draws from any RNG.
--
-- Everything is reached from the shared engine through `if w.prog then`
-- seams (src/sim/sim.lua, bullets.lua, stage.lua, world.lua); a rules-1
-- world has no `w.prog` and never calls this module.
--
-- Functions marked "WP3 seam" or "WP4 seam" are deliberate no-ops that the
-- power-up (WP3) and shovel (WP4) work packages fill in; they are already
-- called at the right point of the tick (G5_PLAN §5.1) so those packages
-- never touch the tick order again.
--
-- w.prog = {
--   players = { [slot] = { lives, out, score, next_extra, kills = {4},
--                          pickups, stage_kills = {4}, stage_pickups,
--                          entry_score, capped } }   -- participating slots
--   powerup = nil | { id, kind, x, y },              -- WP3
--   next_powerup_id, carriers_spawned, drops,        -- WP3 bookkeeping
--   rng,       -- WP3: the item RNG stream (nil until WP3 creates it)
--   clock,     -- WP3: ticks left, 0 = inactive
--   shovel = { left, blocks = { 8 x "idle" } },      -- WP4
--   grenaded = { 4 },                                -- WP3
-- }

local archetypes = require("src.sim.archetypes")
local powerups = require("src.sim.powerups")

local M = {}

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

-- Builds w.prog. opts = { players = 1 | 2, carry = nil | validated carry }
-- (absent carry: a fresh session). Called by world.new before the tanks are
-- created, so out players (carry lives = 0) get no tank.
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
    rng = nil,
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

-- Phase 1 (G5_PLAN §5.1, §5.5.1). WP3 seam: the pickup runs first in the
-- tick, on the positions the previous tick left behind.
function M.pickup_phase(w, emit) -- luacheck: ignore 212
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
      source = info.reason == "powerup" and "powerup" or "score",
      reason = why,
    })
  end
end

-- Phase 6.2 drop processing for one enemy in tank order (G5_PLAN §5.4).
-- WP3 seam: carrier drops (`drop_due`) are processed here, after the
-- enemy's award and before its removal.
function M.process_drop(w, t, emit) -- luacheck: ignore 212
end

-- Phase 6.2 (G5_PLAN §5.1, §5.3): awards for dead enemies in tank (id)
-- order, each to the slot of the killing bullet, whether that player is
-- alive, respawning or out. A dead enemy without `kill_slot` (WP3: a
-- Grenade kill) scores nothing.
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
-- phase that reads them. Shields in slot order, then the clock, then the
-- shovel.
function M.timers(w, emit)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.shield > 0 then
      t.shield = t.shield - 1
      if t.shield == 0 then
        emit(w, { type = "effect_expired", effect = "shield", slot = t.slot })
      end
    end
  end
  M.clock_timer(w, emit)
  M.shovel_upkeep(w, emit)
end

-- WP3 seam: the Clock countdown and its `effect_expired` event.
function M.clock_timer(w, emit) -- luacheck: ignore 212
end

-- WP4 seam: shovel countdown, expiry and block retries (G5_PLAN §5.6.4).
function M.shovel_upkeep(w, emit) -- luacheck: ignore 212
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
      if t.shield < 0 then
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
