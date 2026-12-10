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
--   luajit tools/g4_fuzz.lua [--tier=gate|extended] [--out=PATH]
-- gate:     2 stages x 1P/2P x 2 seeds x 3000 ticks (run by make check
--           through tests/sim/fuzz_spec.lua)
-- extended: 2 stages x 1P/2P x 32 seeds x 18000 ticks (sandbox evidence)
-- Exit 1 on any violation. --out writes the summary as a Lua table.

package.path = "./?.lua;" .. package.path
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local tuning = require("src.sim.tuning")
local world_mod = require("src.sim.world")
local rng_mod = require("src.core.rng")
local bot = require("src.app.stage_bot")

local M = {}

M.TIERS = {
  gate = { seeds = 2, ticks = 3000 },
  extended = { seeds = 32, ticks = 18000 },
}
M.STAGES = { 1, 2 }
M.PLAYERS = { 1, 2 }
M.FROZEN_TICKS = 30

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
    ("g4_fuzz: stage %02d %dP seed %d run %d tick %d: %s"):format(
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

-- The whole tier. Returns the summary (cells in stage, players, seed order).
function M.tier(name, opts)
  opts = opts or {}
  local spec = assert(M.TIERS[name], "g4_fuzz: unknown tier " .. tostring(name))
  local active = tuning.load()
  local summary = {
    tier = name,
    tuning_id = active.id,
    seeds = spec.seeds,
    ticks_per_cell = spec.ticks,
    cells = {},
    totals = { ticks = 0, runs = 0, victories = 0, defeats = 0, counts = {} },
  }
  local t0 = os.clock()
  for _, stage in ipairs(M.STAGES) do
    for _, players in ipairs(M.PLAYERS) do
      for seed = 1, spec.seeds do
        local c = M.cell(stage, players, seed, spec.ticks, active)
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
  summary.cpu_seconds = math.floor((os.clock() - t0) * 100 + 0.5) / 100
  return summary
end

local function main(argv)
  local tier, out = "gate", nil
  for _, a in ipairs(argv) do
    local k, v = a:match("^%-%-(%w+)=(.+)$")
    if k == "tier" then
      tier = v
    elseif k == "out" then
      out = v
    else
      io.stderr:write("usage: luajit tools/g4_fuzz.lua [--tier=gate|extended] [--out=PATH]\n")
      os.exit(2)
    end
  end
  local ok, summary = pcall(M.tier, tier, {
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
  if out then
    local serialize = require("src.core.serialize")
    for _, c in ipairs(summary.cells) do
      c.hashes = table.concat(c.hashes, " ")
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
