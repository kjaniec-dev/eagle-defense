-- G4 stage fuzz (G4_PLAN §15.8, clarification C7). Drives real stages with
-- seeded pseudo-random players and asserts every invariant on every tick:
-- the world invariants (overlap, bullet limits, integers, the campaign
-- roster/cap/HQ/outcome invariants), terrain invariant 9, event-level
-- roster tracking (each enemy id spawned once, destroyed at most once and
-- only after its spawn; ids monotonic), one outcome event per run, and a
-- frozen world after the outcome. A run that reaches its outcome restarts
-- with the next derived seed until the tick budget is spent.
--
-- The players mix random walking/firing segments (1 in 4) with segments of the
-- stage bot (src/app/stage_bot.lua), chosen by the fuzz RNG, so kills and
-- victories occur without any test requiring a random player to win.
--
--   luajit tools/g4_fuzz.lua [--rules=1|2|3] [--tier=gate|extended | --extended] [--out=PATH]
--                             [--stages=1,2|all]   (default 01 and 02)
-- gate:     2 stages x 1P/2P x 2 seeds x 3000 ticks (run by make check
--           through tests/sim/fuzz_spec.lua)
-- extended: 2 stages x 1P/2P x 32 seeds x 18000 ticks (sandbox evidence)
-- Exit 1 on any violation. --out writes the summary as a Lua table.
--
-- --rules=2 (G5_PLAN §10, WP7a) fuzzes the G5 rules: random dev carries
-- (lives 1..9, scores near the extra-life thresholds and the cap, levels
-- 0..3, an out partner), random item_kinds, power-ups forced into the field
-- (powerups.place) near the players, and random damage to the HQ enclosure
-- (so the Shovel meets gaps and parked tanks), under random and bot play.
-- Every tick: world.violations (3, 4, 5, 6, 7, 10, 11, 12, 13), the bullet
-- count transition 4b, terrain invariant 9 (amended) with the tick's events,
-- and the Shovel block transition table. It reports coverage counters and,
-- for the tier, re-runs the first seed of every cell and compares the hash at
-- every checkpoint (determinism). Default (--rules=1) behaviour is unchanged.
--
-- --rules=3 (G6) is the same fuzz under the stun profile: the bots' friendly
-- fire stuns, and every tick also checks invariant 14b (a stunned tank keeps
-- its position and facing and fires nothing). The coverage counters add stun
-- and stun_refresh.

package.path = "./?.lua;" .. package.path
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local tuning = require("src.sim.tuning")
local world_mod = require("src.sim.world")
local rng_mod = require("src.core.rng")
local bot = require("src.app.stage_bot")
local powerups = require("src.sim.powerups")
local campaign = require("src.sim.campaign")
local hq_mod = require("src.sim.hq")
local shovel = require("src.sim.shovel")
local units = require("src.sim.units")
local stun = require("src.sim.stun")
local rules_mod = require("src.sim.rules")

local M = {}

M.TIERS = {
  gate = { seeds = 2, ticks = 3000 },
  extended = { seeds = 32, ticks = 18000 },
}
M.STAGES = { 1, 2 }
M.PLAYERS = { 1, 2 }
M.FROZEN_TICKS = 30

-- The stages named by --stages: nil (the default M.STAGES), "all" (the
-- campaign order) or a comma-separated list of 1..50. nil for bad input.
function M.stages(text)
  if text == nil then
    return M.STAGES
  end
  if text == "all" then
    return campaign.stages()
  end
  local out = {}
  for part in (text .. ","):gmatch("([^,]*),") do
    local n = part:match("^%d+$") and tonumber(part)
    if not n or n < 1 or n > 50 then
      return nil
    end
    out[#out + 1] = n
  end
  return out
end
M.CHECKPOINT_EVERY = 60 -- rules 2: ticks between recorded hashes

local DIRS = { "up", "right", "down", "left" }

-- A random player: segments of 30..240 ticks, each either the stage bot or
-- a random direction (or none) with random fire presses.
local function new_driver(seed)
  return { rng = rng_mod.new(seed), seg = {}, bot = bot.new() }
end

local function driver_frame(d, w)
  local bot_frame = nil
  local frame = {}
  for slot = 1, 2 do
    local s = d.seg[slot]
    if not s or s.left <= 0 then
      s = { left = d.rng:range(30, 240), mode = d.rng:range(1, 4) <= 3 and "bot" or "random" }
      local pick = d.rng:range(0, 4)
      s.dir = pick > 0 and DIRS[pick] or nil
      s.fire = d.rng:range(1, 100)
      d.seg[slot] = s
    end
    s.left = s.left - 1
    if s.mode == "bot" then
      bot_frame = bot_frame or bot.frame(d.bot, w)
      frame[slot] = bot_frame[slot]
    else
      local press = d.rng:range(1, 100) <= math.floor(s.fire / 4)
      if d.rng:range(1, 100) <= 3 then
        local pick = d.rng:range(0, 4)
        s.dir = pick > 0 and DIRS[pick] or nil
      end
      frame[slot] = { dir = s.dir, fire = press, fire_pressed = press }
    end
  end
  if w.players == 1 then
    frame[2] = { dir = nil, fire = false, fire_pressed = false }
  end
  return frame
end

local function fail(ctx, msg)
  error(
    ("g4_fuzz: %sstage %02d %dP seed %d run %d tick %d: %s"):format(
      ctx.rules and ("rules %d "):format(ctx.rules) or "",
      ctx.stage,
      ctx.players,
      ctx.seed,
      ctx.run,
      ctx.tick,
      msg
    ),
    0
  )
end

-- Event-level checks of one run (C4, C5).
local function check_events(ctx, track, events)
  for _, e in ipairs(events) do
    local k = e.type
    track.counts[k] = (track.counts[k] or 0) + 1
    if k == "tank_spawn" then
      if track.spawned[e.tank] then
        fail(ctx, ("tank %d spawned twice"):format(e.tank))
      end
      if e.tank <= track.last_id then
        fail(ctx, ("tank id %d after %d"):format(e.tank, track.last_id))
      end
      track.last_id = e.tank
      track.spawned[e.tank] = true
    elseif k == "tank_destroyed" then
      if not track.spawned[e.tank] then
        fail(ctx, ("tank %d destroyed without a spawn"):format(e.tank))
      end
      if track.removed[e.tank] then
        fail(ctx, ("tank %d destroyed twice"):format(e.tank))
      end
      track.removed[e.tank] = true
    elseif k == "tank_hit" and e.archetype == "armor" and not e.friendly then
      track.counts.armor_hit = (track.counts.armor_hit or 0) + 1
    elseif k == "game_over" or k == "stage_clear" or k == "hq_destroyed" then
      if track[k] then
        fail(ctx, k .. " emitted twice")
      end
      track[k] = true
    end
  end
end

-- One (stage, players, seed) cell: `ticks` ticks of play, restarting after
-- each outcome. Returns its statistics.
function M.cell(stage, players, seed, ticks, active)
  active = active or tuning.load()
  local built = level.load_stage(stage, levels.read_stage)
  local stats = {
    stage = stage,
    players = players,
    seed = seed,
    ticks = 0,
    runs = 0,
    victories = 0,
    defeats = 0,
    counts = {},
    hashes = {},
  }
  local run = 0
  while stats.ticks < ticks do
    run = run + 1
    local run_seed = seed * 1000 + run
    local w = sim.new({ arena = built, tuning = active.values, seed = run_seed, players = players })
    local driver = new_driver(run_seed + 7919)
    local track = { spawned = {}, removed = {}, counts = {}, last_id = 2 }
    local ctx = { stage = stage, players = players, seed = seed, run = run, tick = 0 }
    local prev = world_mod.copy_cells(w.cells)
    while stats.ticks < ticks and not w.outcome do
      local frame = driver_frame(driver, w)
      sim.step(w, frame)
      stats.ticks = stats.ticks + 1
      ctx.tick = w.tick
      local tick_events = w.events:drain()
      local bad = sim.violations(w)
      for _, p in ipairs(world_mod.terrain_violations(prev, w.cells, tick_events)) do
        bad[#bad + 1] = p
      end
      if #bad > 0 then
        fail(ctx, table.concat(bad, "; "))
      end
      for i = 1, #prev do
        prev[i] = w.cells[i]
      end
      check_events(ctx, track, tick_events)
    end
    if w.outcome then
      -- the outcome event, once, and consistent with the world
      local want = w.outcome == "victory" and "stage_clear" or "game_over"
      if not track[want] or track[w.outcome == "victory" and "game_over" or "stage_clear"] then
        fail(ctx, "outcome " .. w.outcome .. " without exactly its event")
      end
      if w.outcome == "victory" then
        stats.victories = stats.victories + 1
        local n = 0
        for _ in pairs(track.removed) do
          n = n + 1
        end
        if n ~= 20 then
          fail(ctx, ("victory with %d enemies destroyed"):format(n))
        end
      else
        stats.defeats = stats.defeats + 1
      end
      -- frozen: only the tick advances, no events (not counted as play)
      local h = sim.hash(w)
      local tick = w.tick
      for _ = 1, M.FROZEN_TICKS do
        sim.step(w, driver_frame(driver, w))
        if #w.events:drain() > 0 then
          fail(ctx, "events after the outcome")
        end
      end
      w.tick = tick
      if sim.hash(w) ~= h then
        fail(ctx, "the world changed after the outcome")
      end
      w.tick = tick + M.FROZEN_TICKS
    end
    for k, v in pairs(track.counts) do
      stats.counts[k] = (stats.counts[k] or 0) + v
    end
    stats.hashes[#stats.hashes + 1] = sim.hash(w)
    stats.runs = run
  end
  return stats
end

-- ---------------------------------------------------------------------------
-- Rules 2 (G5)
-- ---------------------------------------------------------------------------

local ENCLOSURE_CELLS = hq_mod.enclosure_cells()
local ENCLOSURE_SET = {}
for _, c in ipairs(ENCLOSURE_CELLS) do
  ENCLOSURE_SET[c] = true
end

-- A random dev carry (G5_PLAN §6.5): lives 1..9 (extremes weighted), scores
-- at 0, just under the first thresholds, near the cap or anywhere, levels
-- 0..3, lifetime statistics; in 2P the partner is sometimes out (lives 0).
local function random_carry(rng, players, tu, calm)
  local step = tu.extra_life_score
  local carry = {}
  for slot = 1, players do
    local lp = rng:range(1, 4)
    local lives = lp == 1 and 1 or (lp == 2 and tu.max_lives or rng:range(1, tu.max_lives))
    local sp = rng:range(1, 6)
    local score
    if sp == 1 then
      score = 0
    elseif sp <= 3 then
      score = step * rng:range(1, 3) - rng:range(1, 900)
    elseif sp == 4 then
      score = tu.score_max - rng:range(0, 900)
    else
      score = rng:range(0, 3 * step)
    end
    if calm then
      lives = rng:range(1, 2) -- calm runs end by exhausted lives, not by damage
    end
    local out = slot == 2 and rng:range(1, 8) == 1
    local kills = {}
    for i = 1, 4 do
      kills[i] = rng:range(0, 60)
    end
    carry[slot] = {
      lives = out and 0 or lives,
      score = score,
      level = out and 0 or rng:range(0, 3),
      kills = kills,
      pickups = rng:range(0, 25),
    }
  end
  return carry
end

local function random_kinds(rng)
  local kinds = {}
  for i = 1, rng:range(0, powerups.MAX_FORCED) do
    kinds[i] = powerups.KINDS[rng:range(1, #powerups.KINDS)]
  end
  return kinds
end

-- Random damage to the HQ enclosure (legal destruction), so the Shovel meets
-- gaps and tanks parked in them.
local function damage_enclosure(w, prev, xr)
  local n = 0
  for _ = 1, xr:range(1, 6) do
    local c = ENCLOSURE_CELLS[xr:range(1, #ENCLOSURE_CELLS)]
    if w.cells[c] ~= 0 then
      w.cells[c] = 0
      prev[c] = 0
      n = n + 1
    end
  end
  return n
end

-- A power-up placed through the public test construction: a candidate tile
-- (powerups.candidates) overlapping a present player (half of the time) or
-- within three tiles of one (`forced_kind` overrides the kind and lays it
-- under a player); the kind cycles so every kind is exercised (the
-- first power-up of a run is a Helmet, laid under a player, the second a Shovel).
local function force_powerup(w, xr, count, forced_kind)
  -- a third of the time, with a damaged enclosure: a Shovel inside a gap, so
  -- the collector stands on a block and that block waits (wait_steel)
  if not forced_kind and count > 0 and xr:range(1, 3) == 1 then
    local gaps = {}
    for i = 1, #hq_mod.ENCLOSURE do
      local _, _, cells = shovel.block(i)
      for _, c in ipairs(cells) do
        if w.cells[c] == 0 then
          gaps[#gaps + 1] = i
          break
        end
      end
    end
    if #gaps > 0 then
      local x, y = shovel.block(gaps[xr:range(1, #gaps)])
      -- the lowest blocks sit on the last tile row: keep the box in the field
      powerups.place(
        w,
        "shovel",
        math.min(x, units.FIELD - units.TANK),
        math.min(y, units.FIELD - units.TANK)
      )
      return true
    end
  end
  local list = powerups.candidates(w)
  if #list == 0 then
    return false
  end
  local players = {}
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.present then
      players[#players + 1] = t
    end
  end
  local pick
  if #players > 0 then
    local t = players[xr:range(1, #players)]
    local near = {}
    local reach = (count == 0 or forced_kind or xr:range(1, 2) == 1) and 0 or 3 * units.TILE
    for _, c in ipairs(list) do
      if
        c.x + units.TILE > t.x - reach
        and c.x < t.x + units.TANK + reach
        and c.y + units.TILE > t.y - reach
        and c.y < t.y + units.TANK + reach
      then
        near[#near + 1] = c
      end
    end
    if #near > 0 then
      pick = near[xr:range(1, #near)]
    end
  end
  pick = pick or list[xr:range(1, #list)]
  local kind = powerups.KINDS[(count + xr:range(0, 1)) % #powerups.KINDS + 1]
  if forced_kind then
    kind = forced_kind
  elseif count == 0 then
    kind = "helmet" -- shielded players soak up enemy bullets (shield absorbs)
  elseif count == 1 then
    kind = "shovel" -- early, so that it also runs out within a run
  end
  powerups.place(w, kind, pick.x, pick.y)
  return true
end

-- Steers a player toward the power-up on the larger axis; when it did not
-- move for a few ticks it tries the other axis for a while.
local function chase_dir(w, t, st)
  local u = w.prog.powerup
  if not u or not t.present then
    return nil
  end
  if st.last_x == t.x and st.last_y == t.y then
    st.stuck = st.stuck + 1
  else
    st.stuck = 0
  end
  st.last_x, st.last_y = t.x, t.y
  if st.stuck >= 4 then
    st.flip = 30
    st.stuck = 0
  end
  local dx, dy = u.x - t.x, u.y - t.y
  local horizontal = math.abs(dx) >= math.abs(dy)
  if math.abs(dx) < 16 then
    horizontal = false
  elseif math.abs(dy) < 16 then
    horizontal = true
  end
  if st.flip > 0 then
    st.flip = st.flip - 1
    horizontal = not horizontal
  end
  if horizontal then
    return dx < 0 and "left" or "right"
  end
  return dy < 0 and "up" or "down"
end

-- Calm runs: a player drives at the nearest enemy and never fires (a
-- kamikaze), so lives run out while the HQ stands.
local function kamikaze_dir(w, t)
  local best, bd
  for _, e in ipairs(w.tanks) do
    if e.kind == "enemy" and e.present then
      local d = math.abs(e.x - t.x) + math.abs(e.y - t.y)
      if not bd or d < bd then
        best, bd = e, d
      end
    end
  end
  if not best then
    return nil
  end
  local dx, dy = best.x - t.x, best.y - t.y
  if math.abs(dx) >= math.abs(dy) and math.abs(dx) >= 16 or math.abs(dy) < 16 then
    return dx < 0 and "left" or "right"
  end
  return dy < 0 and "up" or "down"
end

-- The block transition table of G5_PLAN §5.6.2 (and its tick placement):
-- `picked` = a Shovel pickup happened this tick (phase 1 fortify), `expired`
-- = the shovel ran out this tick.
local LEGAL_BLOCK = {
  idle = { idle = true },
  steel = { steel = true, idle = true, wait_brick = true },
  wait_steel = { wait_steel = true, steel = true, idle = true, wait_brick = true },
  wait_brick = { wait_brick = true, idle = true },
}

local function block_violations(old, w, events)
  local out = {}
  local picked, expired = false, false
  for _, e in ipairs(events) do
    if e.type == "powerup_taken" and e.kind == "shovel" then
      picked = true
    elseif e.type == "effect_expired" and e.effect == "shovel" then
      expired = true
    end
  end
  local sh = w.prog.shovel
  for i = 1, #sh.blocks do
    local was, now = old[i], sh.blocks[i]
    local legal
    if picked then
      -- fortify, then (same tick) upkeep: an expiry cannot follow a pickup
      legal = now == "steel" or now == "wait_steel" or (now == "wait_brick" and expired)
    else
      legal = LEGAL_BLOCK[was][now]
      -- a block only ever leaves steel / wait_steel by expiry
      if (was == "steel" or was == "wait_steel") and (now == "idle" or now == "wait_brick") then
        legal = expired
      end
      -- wait_steel -> steel is a retry while the shovel runs; wait_brick
      -- only ever resolves to idle
    end
    if not legal then
      out[#out + 1] = ("shovel block %d: %s -> %s (picked %s, expired %s)"):format(
        i,
        was,
        now,
        tostring(picked),
        tostring(expired)
      )
    end
  end
  for _, e in ipairs(events) do
    if e.type == "terrain_changed" then
      local last = 0
      for _, c in ipairs(e.cells) do
        if not ENCLOSURE_SET[c] or c <= last then
          out[#out + 1] = "terrain_changed lists cell " .. c .. " (not an ascending enclosure cell)"
        end
        last = c
      end
    end
  end
  return out
end

-- Coverage counters (rules 2) from one tick's events.
local function count_rules2(track, events)
  local c = track.counts
  local function inc(k)
    c[k] = (c[k] or 0) + 1
  end
  for _, e in ipairs(events) do
    local k = e.type
    if k == "powerup_taken" then
      inc("pickup:" .. e.kind)
    elseif k == "powerup_spawned" then
      inc("drop")
    elseif k == "powerup_failed" then
      inc("no_location")
    elseif k == "powerup_removed" then
      inc("removed:" .. e.reason)
    elseif k == "tank_destroyed" and e.cause == "grenade" then
      inc("grenade_kill")
    elseif k == "tank_hit" and e.shielded then
      inc("shield_absorb")
    elseif k == "player_stunned" then
      inc(e.refreshed and "stun_refresh" or "stun")
    elseif k == "player_life_lost" then
      inc("life_lost")
    elseif k == "player_eliminated" then
      inc("eliminated")
    elseif k == "extra_life" and e.granted then
      inc("extra_life:" .. e.source)
    elseif k == "extra_life" then
      inc("extra_life_refused:" .. tostring(e.reason))
    elseif k == "terrain_changed" then
      inc("shovel_" .. e.cause)
    elseif k == "effect_expired" then
      inc("expired:" .. e.effect)
    elseif k == "shovel_warning" then
      inc("shovel_warning")
    elseif k == "player_upgraded" then
      inc("upgrade")
    elseif k == "game_over" then
      inc("defeat:" .. tostring(e.reason))
    end
  end
end

-- One rules-2 (stage, players, seed) cell: `ticks` ticks of play, restarting
-- after each outcome with a fresh random carry and item_kinds. Returns its
-- statistics (as M.cell, plus `checkpoints`: { { tick, hash } } every
-- M.CHECKPOINT_EVERY ticks and at every run end, for the determinism pass).
function M.cell2(stage, players, seed, ticks, active, rules)
  rules = rules or 2
  active = active or tuning.load()
  local tu = active.values
  local built = level.load_stage(stage, levels.read_stage)
  local stats = {
    stage = stage,
    players = players,
    seed = seed,
    ticks = 0,
    runs = 0,
    victories = 0,
    defeats = 0,
    counts = {},
    hashes = {},
    checkpoints = {},
  }
  -- odd seeds force many power-ups, even seeds a few (and damage the
  -- enclosure the other way round), so both regimes are covered
  local force_every = seed % 2 == 1 and { 120, 360 } or { 600, 1500 }
  local damage_every = seed % 2 == 1 and { 1000, 3000 } or { 400, 1200 }
  local run = 0
  while stats.ticks < ticks do
    run = run + 1
    local run_seed = seed * 1000 + run
    -- xorshift streams of adjacent seeds start alike: scramble the seed
    local crng = rng_mod.new((run_seed * 2654435761 + 104729) % 4294967296)
    for _ = 1, 4 do
      crng:next_u32()
    end
    -- a third of the runs are calm: no enclosure damage, few lives, so that
    -- they end in players_out defeats (the HQ stands)
    local calm = crng:range(1, 3) == 1
    local carry = random_carry(crng, players, tu, calm)
    local kinds = random_kinds(crng)
    local w = sim.new({
      arena = built,
      tuning = tu,
      seed = run_seed,
      players = players,
      rules = rules,
      carry = carry,
      item_kinds = kinds,
    })
    local driver = new_driver(run_seed + 7919)
    local xr = rng_mod.new(run_seed + 31337)
    local chase = { {}, {} }
    for slot = 1, 2 do
      chase[slot] = { stuck = 0, flip = 0, left = 0 }
    end
    local track = { spawned = {}, removed = {}, counts = {}, last_id = 2 }
    local ctx =
      { rules = rules, stage = stage, players = players, seed = seed, run = run, tick = 0 }
    local prev = world_mod.copy_cells(w.cells)
    local next_force = w.tick + xr:range(1, 60) -- the first one early, a Helmet
    local next_damage = w.tick + xr:range(damage_every[1], damage_every[2])
    local forced = 0
    local next_gap = w.tick + xr:range(100, 700)
    while stats.ticks < ticks and not w.outcome do
      local frame = driver_frame(driver, w)
      -- chase segments: steer toward a power-up on the field
      for _, t in ipairs(w.tanks) do
        if t.kind == "player" and t.present then
          local st = chase[t.slot]
          if st.left <= 0 and xr:range(1, 100) <= 2 then
            st.left = xr:range(60, 300)
          end
          if st.left > 0 then
            st.left = st.left - 1
            local d = chase_dir(w, t, st)
            if d then
              frame[t.slot] = { dir = d, fire = false, fire_pressed = false }
            end
          end
        end
      end
      if calm and w.tick >= 200 then
        for _, t in ipairs(w.tanks) do
          if t.kind == "player" and t.present then
            local d = kamikaze_dir(w, t)
            frame[t.slot] = { dir = d, fire = false, fire_pressed = false }
          end
        end
      end
      -- test constructions, before the tick (public functions only)
      if not calm and w.tick >= next_force then
        if force_powerup(w, xr, forced) then
          forced = forced + 1
          track.counts.forced_powerup = (track.counts.forced_powerup or 0) + 1
        end
        next_force = w.tick
          + (forced == 1 and xr:range(60, 240) or xr:range(force_every[1], force_every[2]))
      end
      -- the Shovel while a tank stands on an enclosure block (wait_steel):
      -- armed now and then; while armed the enclosure is damaged until a
      -- tank (an enemy walking in, or a player) is on a block
      if not calm and w.tick >= next_gap then
        local on = false
        for i = 1, #hq_mod.ENCLOSURE do
          on = on or shovel.occupied(w, i)
        end
        if on then
          if force_powerup(w, xr, forced, "shovel") then
            forced = forced + 1
            track.counts.forced_powerup = (track.counts.forced_powerup or 0) + 1
            track.counts.forced_shovel_on_tank = (track.counts.forced_shovel_on_tank or 0) + 1
          end
          next_gap = w.tick + xr:range(300, 900)
        elseif w.tick % 40 == 0 then
          damage_enclosure(w, prev, xr)
        end
      end
      if not calm and w.tick >= next_damage then
        local n = damage_enclosure(w, prev, xr)
        track.counts.enclosure_cells_damaged = (track.counts.enclosure_cells_damaged or 0) + n
        next_damage = w.tick + xr:range(damage_every[1], damage_every[2])
      end
      local before_bullets = world_mod.bullet_counts(w)
      local before_blocks = {}
      for i, b in ipairs(w.prog.shovel.blocks) do
        before_blocks[i] = b
      end
      local held = rules_mod.has_stun(rules) and stun.snapshot(w) or nil
      sim.step(w, frame)
      stats.ticks = stats.ticks + 1
      ctx.tick = w.tick
      local tick_events = w.events:drain()
      local bad = sim.violations(w)
      for _, p in ipairs(world_mod.bullet_rise_violations(w, before_bullets, tick_events)) do
        bad[#bad + 1] = p
      end
      for _, p in ipairs(stun.hold_violations(w, held, tick_events)) do
        bad[#bad + 1] = p -- invariant 14b
      end
      for _, p in ipairs(world_mod.terrain_violations(prev, w.cells, tick_events)) do
        bad[#bad + 1] = p
      end
      for _, p in ipairs(block_violations(before_blocks, w, tick_events)) do
        bad[#bad + 1] = p
      end
      if #bad > 0 then
        fail(ctx, table.concat(bad, "; "))
      end
      for i = 1, #prev do
        prev[i] = w.cells[i]
      end
      check_events(ctx, track, tick_events)
      count_rules2(track, tick_events)
      -- state-based coverage: ticks spent in each Shovel wait state
      for i, b in ipairs(w.prog.shovel.blocks) do
        if b ~= before_blocks[i] and (b == "wait_steel" or b == "wait_brick") then
          track.counts["shovel_enter:" .. b] = (track.counts["shovel_enter:" .. b] or 0) + 1
        end
      end
      if w.prog.shovel.left > 0 then
        track.counts.shovel_active_ticks = (track.counts.shovel_active_ticks or 0) + 1
      end
      if w.prog.clock > 0 then
        track.counts.clock_active_ticks = (track.counts.clock_active_ticks or 0) + 1
      end
      if w.tick % M.CHECKPOINT_EVERY == 0 then
        stats.checkpoints[#stats.checkpoints + 1] = w.tick .. ":" .. sim.hash(w)
      end
    end
    if w.outcome then
      local want = w.outcome == "victory" and "stage_clear" or "game_over"
      if not track[want] or track[w.outcome == "victory" and "game_over" or "stage_clear"] then
        fail(ctx, "outcome " .. w.outcome .. " without exactly its event")
      end
      -- the finished world yields a valid result and carry (campaign.finish_stage)
      local result = campaign.finish_stage(w)
      if result.outcome ~= w.outcome then
        fail(ctx, "finish_stage outcome " .. tostring(result.outcome))
      end
      for slot = 1, players do
        local p = w.prog.players[slot]
        local row = result.tally.players[slot]
        if not p.capped and row.stage_score ~= p.score - p.entry_score then
          fail(ctx, ("tally %d vs score gain %d"):format(row.stage_score, p.score - p.entry_score))
        end
      end
      local any_alive = false
      for slot = 1, players do
        any_alive = any_alive or result.carry_out[slot].lives > 0
      end
      if w.outcome == "victory" then
        stats.victories = stats.victories + 1
        local n = 0
        for _ in pairs(track.removed) do
          n = n + 1
        end
        if n ~= 20 then
          fail(ctx, ("victory with %d enemies destroyed"):format(n))
        end
        if not any_alive then
          fail(ctx, "victory with every player out")
        end
        local ok, err = campaign.check_carry(result.carry_out, players, tu)
        if not ok then
          fail(ctx, "carry_out of a finished stage is not a valid carry: " .. tostring(err))
        end
        local nxt = sim.new({
          arena = built,
          tuning = tu,
          seed = run_seed + 1,
          players = players,
          rules = rules,
          carry = result.carry_out,
        })
        for slot = 1, players do
          local c, p = result.carry_out[slot], nxt.prog.players[slot]
          if c.lives ~= p.lives or c.score ~= p.score or c.pickups ~= p.pickups then
            fail(ctx, "a world built from carry_out does not start from it")
          end
        end
      else
        stats.defeats = stats.defeats + 1
        local reason = result.reason
        if reason == "players_out" then
          if any_alive or not w.hq.alive then
            fail(ctx, "players_out defeat with a player alive or the HQ destroyed")
          end
        elseif reason == "hq_destroyed" then
          if w.hq.alive then
            fail(ctx, "hq_destroyed defeat with the HQ standing")
          end
        else
          fail(ctx, "defeat without a reason")
        end
      end
      -- frozen: only the tick advances, no events (not counted as play)
      local h = sim.hash(w)
      local tick = w.tick
      for _ = 1, M.FROZEN_TICKS do
        sim.step(w, driver_frame(driver, w))
        if #w.events:drain() > 0 then
          fail(ctx, "events after the outcome")
        end
      end
      w.tick = tick
      if sim.hash(w) ~= h then
        fail(ctx, "the world changed after the outcome")
      end
      w.tick = tick + M.FROZEN_TICKS
    end
    for k, v in pairs(track.counts) do
      stats.counts[k] = (stats.counts[k] or 0) + v
    end
    local final = sim.hash(w)
    stats.hashes[#stats.hashes + 1] = final
    stats.checkpoints[#stats.checkpoints + 1] = "end" .. run .. ":" .. final
    stats.runs = run
  end
  return stats
end

-- The whole tier. Returns the summary (cells in stage, players, seed order).
function M.tier(name, opts)
  opts = opts or {}
  local spec = assert(M.TIERS[name], "g4_fuzz: unknown tier " .. tostring(name))
  local rules = opts.rules or 1
  assert(rules == 1 or rules == 2 or rules == 3, "g4_fuzz: --rules must be 1, 2 or 3")
  local run_cell = rules >= 2
      and function(st, pl, sd, tk, ac)
        return M.cell2(st, pl, sd, tk, ac, rules)
      end
    or M.cell
  local active = tuning.load()
  local summary = {
    tier = name,
    rules = rules >= 2 and rules or nil,
    tuning_id = active.id,
    seeds = spec.seeds,
    ticks_per_cell = spec.ticks,
    cells = {},
    totals = { ticks = 0, runs = 0, victories = 0, defeats = 0, counts = {} },
  }
  local t0 = os.clock()
  for _, stage in ipairs(opts.stages or M.STAGES) do
    for _, players in ipairs(M.PLAYERS) do
      for seed = 1, spec.seeds do
        local c = run_cell(stage, players, seed, spec.ticks, active)
        summary.cells[#summary.cells + 1] = c
        local tot = summary.totals
        tot.ticks = tot.ticks + c.ticks
        tot.runs = tot.runs + c.runs
        tot.victories = tot.victories + c.victories
        tot.defeats = tot.defeats + c.defeats
        for k, v in pairs(c.counts) do
          tot.counts[k] = (tot.counts[k] or 0) + v
        end
        if opts.progress then
          opts.progress(c)
        end
      end
    end
  end
  if rules >= 2 then
    -- determinism: the first seed of every (stage, players) cell again, every
    -- checkpoint hash and the final hashes must be identical
    local repeated = 0
    for _, c in ipairs(summary.cells) do
      if c.seed == 1 then
        local again = M.cell2(c.stage, c.players, c.seed, spec.ticks, active, rules)
        local n = math.max(#c.checkpoints, #again.checkpoints)
        for i = 1, n do
          if c.checkpoints[i] ~= again.checkpoints[i] then
            error(
              (
                "g4_fuzz: rules 2 stage %02d %dP seed %d: not deterministic, checkpoint %d "
                .. "differs (%s vs %s)"
              ):format(
                c.stage,
                c.players,
                c.seed,
                i,
                tostring(c.checkpoints[i]),
                tostring(again.checkpoints[i])
              ),
              0
            )
          end
        end
        repeated = repeated + 1
      end
    end
    summary.determinism_cells = repeated
  end
  summary.cpu_seconds = math.floor((os.clock() - t0) * 100 + 0.5) / 100
  return summary
end

local function main(argv)
  local tier, out, rules, stages = "gate", nil, 1, M.STAGES
  for i = 1, #argv do
    local a = argv[i]
    local k, v = a:match("^%-%-(%w+)=(.+)$")
    if a == "--extended" then
      tier = "extended"
    elseif k == "tier" then
      tier = v
    elseif k == "out" then
      out = v
    elseif k == "stages" and M.stages(v) then
      stages = M.stages(v)
    elseif k == "rules" and (v == "1" or v == "2" or v == "3") then
      rules = tonumber(v)
    else
      io.stderr:write(
        "usage: luajit tools/g4_fuzz.lua [--rules=1|2|3] [--tier=gate|extended | --extended]"
          .. " [--out=PATH] [--stages=1,2|all]\n"
      )
      os.exit(2)
    end
  end
  local ok, summary = pcall(M.tier, tier, {
    rules = rules,
    stages = stages,
    progress = function(c)
      print(
        (
          "g4_fuzz: stage %02d %dP seed %2d  %6d ticks  %3d runs  %2d won  %2d lost"
          .. "  kills %4d"
        ):format(
          c.stage,
          c.players,
          c.seed,
          c.ticks,
          c.runs,
          c.victories,
          c.defeats,
          c.counts.tank_destroyed or 0
        )
      )
    end,
  })
  if not ok then
    io.stderr:write(tostring(summary), "\n")
    os.exit(1)
  end
  local t = summary.totals
  local keys = {}
  for k in pairs(t.counts) do
    keys[#keys + 1] = k
  end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do
    parts[#parts + 1] = k .. "=" .. t.counts[k]
  end
  local fmt = "g4_fuzz: %s tier OK  %d cells  %d ticks  %d runs  %d victories  %d defeats"
    .. "  %.2f s CPU"
  if rules >= 2 then
    fmt = ("g4_fuzz: rules %d "):format(rules) .. fmt:sub(#"g4_fuzz: " + 1)
  end
  print(
    fmt:format(
      summary.tier,
      #summary.cells,
      t.ticks,
      t.runs,
      t.victories,
      t.defeats,
      summary.cpu_seconds
    )
  )
  print("g4_fuzz: events " .. table.concat(parts, " "))
  if rules >= 2 then
    print(
      ("g4_fuzz: determinism OK (%d cells re-run, every checkpoint hash identical)"):format(
        summary.determinism_cells
      )
    )
  end
  if out then
    local serialize = require("src.core.serialize")
    for _, c in ipairs(summary.cells) do
      c.hashes = table.concat(c.hashes, " ")
      c.checkpoints = c.checkpoints and #c.checkpoints or nil
    end
    local f = assert(io.open(out, "wb"))
    f:write(serialize.encode(summary))
    f:close()
    print("g4_fuzz: summary written to " .. out)
  end
end

if arg and arg[0] and arg[0]:match("g4_fuzz%.lua$") then
  main(arg)
end

return M
