-- Campaign progression (G5_PLAN §4.2, §4.4, §6): the `carry` and
-- `item_kinds` a rules-2 (or rules-3) stage world or stage replay starts from (validation),
-- the session, stage seeds, finish_stage and next_stage. Pure: the session is a
-- plain table owned by the app state; sim.step never sees it.
--
--   carry = { [slot] = { lives, score, level, kills = {4}, pickups } }
--     keys exactly the participating slots ({1} in 1P, {1, 2} in 2P)
--   session = { seed, entry_stage, stage, players, stages, start = { lives,
--     score, level }, carry (the entry carry of `stage`), item_kinds,
--     results (by stage id) }
--
-- Carried between stages: lives, score, upgrade level, lifetime kills and
-- pickups. Derived at world construction (progress.init): next_extra,
-- entry_score; fresh per stage: the stage counters and `capped`. Never
-- carried: shields, the Clock, the Shovel, an uncollected power-up, the item
-- stream, carrier and drop counters, bullets and positions.

local hash = require("src.core.hash")
local powerups = require("src.sim.powerups")
local archetypes = require("src.sim.archetypes")
local config = require("config.campaign")

local M = {}

local FIELDS = { lives = true, score = true, level = true, kills = true, pickups = true }

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

local function in_range(v, lo, hi)
  return is_int(v) and v >= lo and v <= hi
end

-- A strict list: a table whose keys are exactly the integers 1..n (no hole,
-- no other key, no metatable-provided element), optionally of length `n`.
-- `#v` is not enough: it is any border of a sparse table.
local function plain_list(v, n)
  if type(v) ~= "table" then
    return false
  end
  local count = 0
  for k in pairs(v) do
    if not is_int(k) or k < 1 then
      return false
    end
    count = count + 1
  end
  for i = 1, count do
    if rawget(v, i) == nil then
      return false
    end
  end
  return n == nil or count == n
end

-- Validates a carry for `players` participating slots against the tuning
-- values (max_lives, score_max). Returns true, or nil and a message.
function M.check_carry(carry, players, values)
  if type(carry) ~= "table" then
    return nil, "carry: table expected"
  end
  for k in pairs(carry) do
    if not (k == 1 or k == 2) or k > players then
      return nil, ("carry: slot %s does not participate (%dP)"):format(tostring(k), players)
    end
  end
  local alive = false
  for slot = 1, players do
    local c = carry[slot]
    if type(c) ~= "table" then
      return nil,
        ("carry: slot %d missing (keys must be exactly the participating slots)"):format(slot)
    end
    for k in pairs(c) do
      if not FIELDS[k] then
        return nil, ("carry[%d]: unknown field %s"):format(slot, tostring(k))
      end
    end
    if not in_range(c.lives, 0, values.max_lives) then
      return nil, ("carry[%d]: lives must be an integer 0..%d"):format(slot, values.max_lives)
    end
    if not in_range(c.score, 0, values.score_max) then
      return nil, ("carry[%d]: score must be an integer 0..%d"):format(slot, values.score_max)
    end
    if not in_range(c.level, 0, 3) then
      return nil, ("carry[%d]: level must be an integer 0..3"):format(slot)
    end
    if c.lives == 0 and c.level ~= 0 then
      return nil, ("carry[%d]: level must be 0 when lives is 0"):format(slot)
    end
    if not plain_list(c.kills, 4) then
      return nil, ("carry[%d]: kills must be a list of four integers"):format(slot)
    end
    for i = 1, 4 do
      if not in_range(c.kills[i], 0, values.score_max) then
        return nil,
          ("carry[%d]: kills[%d] must be an integer 0..%d"):format(slot, i, values.score_max)
      end
    end
    if not in_range(c.pickups, 0, values.score_max) then
      return nil, ("carry[%d]: pickups must be an integer 0..%d"):format(slot, values.score_max)
    end
    alive = alive or c.lives >= 1
  end
  if not alive then
    return nil, "carry: at least one participating slot needs lives >= 1"
  end
  return true
end

-- Validates the forced drop kinds: up to powerups.MAX_FORCED of the six
-- kind names, as a strict list (keys exactly 1..n; a hole, an extra key, a
-- non-table or `false` is rejected, never normalised). `nil` (no script) is
-- the caller's business: it must not call this with an absent value. Returns
-- true, or nil and a message.
function M.check_item_kinds(kinds)
  if not plain_list(kinds) then
    return nil, "item_kinds: list expected (keys exactly 1..n, no holes)"
  end
  if #kinds > powerups.MAX_FORCED then
    return nil, ("item_kinds: at most %d kinds"):format(powerups.MAX_FORCED)
  end
  for i, k in ipairs(kinds) do
    if type(k) ~= "string" or not powerups.INDEX[k] then
      return nil, ("item_kinds[%d]: unknown power-up kind %s"):format(i, tostring(k))
    end
  end
  return true
end

-- Salt of the stage seed hash (a contract constant: changing it changes the
-- roster of every stage).
M.STAGE_SALT = 0x57A6E

local TWO32 = 4294967296

-- The campaign order (a copy of config/campaign.lua `stages`).
function M.stages()
  local out = {}
  for i, id in ipairs(config.stages) do
    out[i] = id
  end
  return out
end

-- The environments of the five chapters, in the approved order, and the
-- number of stages in each (G7_PLAN §2.1: environment equals chapter).
M.CHAPTER_ENVS = { "classic", "countryside", "industrial", "winter", "stronghold" }
M.CHAPTER_SIZE = 10

local CHAPTER_FIELDS = { env = true, first = true, last = true }

local function check_chapters(chapters)
  if not plain_list(chapters, #M.CHAPTER_ENVS) then
    return nil, ("campaign: chapters must be a list of %d chapters"):format(#M.CHAPTER_ENVS)
  end
  for i, env in ipairs(M.CHAPTER_ENVS) do
    local c = chapters[i]
    local first, last = M.CHAPTER_SIZE * (i - 1) + 1, M.CHAPTER_SIZE * i
    local ok = type(c) == "table" and c.env == env and c.first == first and c.last == last
    for k in pairs(ok and c or {}) do
      ok = ok and CHAPTER_FIELDS[k] == true
    end
    if not ok then
      return nil,
        ("campaign: chapter %d must be { env = %q, first = %d, last = %d }"):format(
          i,
          env,
          first,
          last
        )
    end
  end
  return true
end

-- The chapter of stage `n` (1..50): its index and environment.
function M.chapter_of(n)
  assert(in_range(n, 1, 50), "campaign: stage 1..50 expected")
  local index = math.floor((n - 1) / M.CHAPTER_SIZE) + 1
  return index, M.CHAPTER_ENVS[index]
end

-- Validates a campaign catalog (version, order, target, chapters).
-- `exists(id)` (optional) says whether levels/NN.lua exists. The order may be
-- partial (stages 1..k); opts.complete (G7-F) requires all `target` = 50
-- stages. Returns true, or nil and a message.
function M.check_config(cfg, exists, opts)
  if type(cfg) ~= "table" or not plain_list(cfg.stages) or #cfg.stages == 0 then
    return nil, "campaign: stages must be a non-empty list"
  end
  local seen = {}
  for i, id in ipairs(cfg.stages) do
    if not in_range(id, 1, 50) then
      return nil, ("campaign: stages[%d] must be an integer 1..50"):format(i)
    end
    if seen[id] then
      return nil, ("campaign: stage %d listed twice"):format(id)
    end
    seen[id] = true
    if exists and not exists(id) then
      return nil, ("campaign: stage %d has no file levels/%02d.lua"):format(id, id)
    end
  end
  if not in_range(cfg.target, #cfg.stages, 50) then
    return nil, ("campaign: target must be an integer %d..50"):format(#cfg.stages)
  end
  -- identity equals position: the spawn interval and the stage seed read the
  -- stage number, so "stage 7" must be the seventh stage played
  for i, id in ipairs(cfg.stages) do
    if id ~= i then
      return nil,
        ("campaign: stages[%d] = %d: a stage number must equal its position"):format(i, id)
    end
  end
  if not (is_int(cfg.version) and cfg.version >= 1) then
    return nil, "campaign: version must be a positive integer"
  end
  local ok, err = check_chapters(cfg.chapters)
  if not ok then
    return nil, err
  end
  if opts and opts.complete and not (cfg.target == 50 and #cfg.stages == cfg.target) then
    return nil,
      ("campaign: not complete: %d of %s stages listed (all 50 required)"):format(
        #cfg.stages,
        tostring(cfg.target)
      )
  end
  return true
end

-- The seed of stage `stage_id` in a campaign seeded `campaign_seed`: a hash
-- of the two, never zero. It depends on the stage id and never on its
-- position in the session, so stage 02 has one seed whether it follows
-- stage 01 or was entered directly (G5_PLAN §6.2).
function M.stage_seed(campaign_seed, stage_id)
  assert(is_int(campaign_seed), "campaign: campaign seed must be an integer")
  assert(is_int(stage_id) and stage_id >= 1, "campaign: stage id must be a positive integer")
  local v = hash.new():int(campaign_seed % TWO32):int(stage_id):int(M.STAGE_SALT):value()
  if v == 0 then
    v = 1
  end
  return v
end

local function copy_carry_slot(c)
  return {
    lives = c.lives,
    score = c.score,
    level = c.level,
    kills = { c.kills[1], c.kills[2], c.kills[3], c.kills[4] },
    pickups = c.pickups,
  }
end

-- An independent copy of a carry.
function M.copy_carry(carry)
  local out = {}
  for slot, c in pairs(carry) do
    out[slot] = copy_carry_slot(c)
  end
  return out
end

-- The carry of a fresh session: every participating slot starts with
-- `start` = { lives, score, level } and no statistics.
function M.fresh_carry(players, start)
  local carry = {}
  for slot = 1, players do
    carry[slot] = {
      lives = start.lives,
      score = start.score,
      level = start.level,
      kills = { 0, 0, 0, 0 },
      pickups = 0,
    }
  end
  return carry
end

-- A new session. opts = { values (tuning values), seed (campaign seed),
-- stage (entry stage id, in the order), players (1 | 2), lives, score,
-- level (dev entry; default start_lives, 0, 0), item_kinds (forced drop
-- kinds of every stage world, default none), stages (the order; default
-- config/campaign.lua) }. Raises on invalid input.
function M.new_session(opts)
  local values = assert(opts.values, "campaign: tuning values required")
  local stages = opts.stages or M.stages()
  local session = {
    seed = opts.seed or 1,
    entry_stage = opts.stage,
    stage = opts.stage,
    players = opts.players,
    stages = stages,
    start = {
      lives = opts.lives or values.start_lives,
      score = opts.score or 0,
      level = opts.level or 0,
    },
    item_kinds = {},
    results = {},
  }
  assert(session.players == 1 or session.players == 2, "campaign: players must be 1 or 2")
  local listed = false
  for _, id in ipairs(stages) do
    listed = listed or id == opts.stage
  end
  assert(listed, "campaign: stage " .. tostring(opts.stage) .. " is not in the campaign order")
  if opts.item_kinds ~= nil then
    -- validated as given (a hole or `false` must not shrink to a valid list)
    assert(M.check_item_kinds(opts.item_kinds))
    for i, k in ipairs(opts.item_kinds) do
      session.item_kinds[i] = k
    end
  end
  session.carry = M.fresh_carry(session.players, session.start)
  assert(M.check_carry(session.carry, session.players, values))
  return session
end

-- The start of a new campaign: the tuning's default starting lives, score 0
-- and level 0 (R after a game over or the campaign end).
function M.default_start(values)
  return { lives = values.start_lives, score = 0, level = 0 }
end

-- A fresh session on the same seed, players, order and forced drop kinds,
-- starting at `stage` (default the entry stage) with `start` (default the
-- session's own start: the dev entry; F2 never calls this, F6 and F7 keep
-- the start, R passes default_start). Statistics always start at zero.
function M.restart(session, values, stage, start)
  local s = start or session.start
  return M.new_session({
    values = values,
    seed = session.seed,
    stage = stage or session.entry_stage,
    players = session.players,
    lives = s.lives,
    score = s.score,
    level = s.level,
    item_kinds = session.item_kinds,
    stages = session.stages,
  })
end

-- The next stage id of the order after the session's current stage, or nil
-- after the last one.
function M.next_stage(session)
  for i, id in ipairs(session.stages) do
    if id == session.stage then
      return session.stages[i + 1]
    end
  end
  return nil
end

-- The stage after `id` in the order, wrapping around (F6).
function M.cycle_stage(session, id)
  for i, s in ipairs(session.stages) do
    if s == id then
      return session.stages[i % #session.stages + 1]
    end
  end
  return session.stages[1]
end

-- The first stage of the order that belongs to a chapter after that of `id`,
-- or the first stage of the order when there is none (the development
-- chapter jump, Shift+F6).
function M.next_chapter_stage(session, id)
  local chapter = M.chapter_of(id)
  for _, s in ipairs(session.stages) do
    if M.chapter_of(s) > chapter then
      return s
    end
  end
  return session.stages[1]
end

-- The sim.new options of the session's current stage, besides `arena` and
-- `tuning`: the rules profile (`rules`: 2, or 3 for G6; default 2), the player
-- count, the entry carry, the stage seed and the forced drop kinds (none:
-- omitted, so a header carries no item_kinds).
function M.world_opts(session, rules)
  local kinds
  if #session.item_kinds > 0 then
    kinds = {}
    for i, k in ipairs(session.item_kinds) do
      kinds[i] = k
    end
  end
  -- `seed_override[stage]` (render-check replays only) pins the exact world
  -- seed of a recorded header, which cannot be derived back to a campaign
  -- seed.
  local override = session.seed_override and session.seed_override[session.stage]
  return {
    rules = rules or 2,
    players = session.players,
    carry = M.copy_carry(session.carry),
    seed = override or M.stage_seed(session.seed, session.stage),
    item_kinds = kinds,
  }
end

local function tank_of_slot(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- The result of a finished rules-2 stage world, deterministic and pure
-- (G5_PLAN §6.1):
--   { stage, outcome, reason, players, carry_out, tally }
-- carry_out[slot]: lives, score, level (the tank's level at the end of the
-- stage; a player awaiting respawn is already 0, an out player has lives 0
-- and level 0), the lifetime kills and pickups.
-- tally.players[slot]: kills (this stage, per archetype), points per
-- archetype, pickups, pickup_points, stage_score (their sum), total_score
-- (the score) and `capped`; tally.grenaded: the Grenade kills per archetype
-- and tally.grenade their sum. `reason` (defeat only): hq_destroyed (it
-- wins) or players_out. Works on a world without an outcome too (the entry
-- state of the next stage if it ended now), with outcome nil.
function M.finish_stage(w)
  assert(w.prog and w.mode == "campaign", "campaign: finish_stage needs a rules-2 stage world")
  local tu = w.tuning
  local carry_out, rows = {}, {}
  for slot = 1, w.players do
    local p = w.prog.players[slot]
    local t = tank_of_slot(w, slot)
    carry_out[slot] = {
      lives = p.lives,
      score = p.score,
      level = (p.lives > 0 and t) and t.level or 0,
      kills = { p.kills[1], p.kills[2], p.kills[3], p.kills[4] },
      pickups = p.pickups,
    }
    local row = { kills = {}, points = {}, pickups = p.stage_pickups, capped = p.capped }
    local sum = 0
    for i = 1, #archetypes.ORDER do
      row.kills[i] = p.stage_kills[i]
      row.points[i] = p.stage_kills[i] * tu.score_kill[i]
      sum = sum + row.points[i]
    end
    row.pickup_points = p.stage_pickups * tu.score_powerup
    row.stage_score = sum + row.pickup_points
    row.total_score = p.score
    rows[slot] = row
  end
  local grenaded, grenade = {}, 0
  for i = 1, #archetypes.ORDER do
    grenaded[i] = w.prog.grenaded[i]
    grenade = grenade + grenaded[i]
  end
  local reason
  if w.outcome == "defeat" then
    reason = w.hq.alive and "players_out" or "hq_destroyed"
  end
  return {
    stage = w.stage,
    outcome = w.outcome,
    reason = reason,
    players = w.players,
    carry_out = carry_out,
    tally = { players = rows, grenaded = grenaded, grenade = grenade },
  }
end

-- Records the result of the session's current stage (session.results,
-- keyed by stage id, so a retry replaces the earlier result) and, after a
-- victory, moves the session to the next stage: the finished stage's
-- carry_out becomes the entry carry of the next stage. Returns the next
-- stage id; nil after the last stage or when the result is not a victory of
-- the current stage (the session then keeps its stage and entry carry).
function M.advance(session, result)
  if result.stage ~= session.stage then
    return nil
  end
  session.results[result.stage] = result
  if result.outcome ~= "victory" then
    return nil
  end
  local nxt = M.next_stage(session)
  if not nxt then
    return nil
  end
  session.carry = M.copy_carry(result.carry_out)
  session.stage = nxt
  session.seed_override = nil
  return nxt
end

return M
