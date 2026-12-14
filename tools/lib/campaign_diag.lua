-- Campaign diagnostics (G7_PLAN §6.3, G7_CAMPAIGN §F, clarification F1):
-- one contract, two tiers. Run from the repository root; used by
-- tools/campaign_diag.lua and tests/sim/campaign_diag_spec.lua.
--
--   gate      every listed stage x {1P, 2P} x campaign seed 1 x 2,400 ticks,
--             HUNT, fresh entry; structural checks only (in make check)
--   extended  seeds 1-16 x E0/E1/E2 x the generic bots, 2P-solo, and the
--             chain over the listed stages; budget max(3 x T, 3 minutes)
--
-- Blocking (report.blocking): invalid content, invariant violations,
-- simulation errors, determinism failures and breaches of the spawner
-- contract. Everything else (report.flags, report.soft) is a reason to
-- look, never proof of a broken stage.
--
-- The runner, CLI and bots are fingerprinted (M.fingerprint) and pinned by
-- the spec. Stage file hashes are reported separately.

local sim = require("src.sim.sim")
local stage_mod = require("src.sim.stage")
local world_mod = require("src.sim.world")
local stun = require("src.sim.stun")
local level = require("src.sim.level")
local campaign = require("src.sim.campaign")
local tuning = require("src.sim.tuning")
local units = require("src.sim.units")
local bots = require("tools.lib.diag_bots")
local lint = require("tools.lib.campaign_lint")
local levels = require("tools.lib.levels")
local fs = require("tools.lib.fs")
local sha256 = require("tools.lib.sha256")
local DESIGN = require("tools.lib.campaign_design")
local config = require("config.campaign")

local M = {}

local TICKS_PER_SECOND = 60
local SEEDS = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 }

M.POLICY = {
  rules = 3,
  checkpoint_every = 60,
  profiles = {
    E0 = { { lives = 3, level = 0 } }, -- fresh
    E1 = { { lives = 3, level = 2 } }, -- veteran
    E2 = { { lives = 9, level = 3 } }, -- endurance: liveness, never difficulty
    SOLO2P = { { lives = 3, level = 1 }, { lives = 0, level = 0 } },
  },
  gate = {
    seeds = { 1 },
    ticks = 2400,
    profiles = { "E0" },
    bots = { { "HUNT" }, { "HUNT" } },
    solo = false,
    chain = false,
  },
  extended = {
    seeds = SEEDS,
    profiles = { "E0", "E1", "E2" },
    bots = { { "HUNT", "GUARD" }, { "HUNT", "PAIR" } },
    solo = true, -- 2P-solo: profile SOLO2P, GUARD
    chain = true, -- the listed stages in order under E2, HUNT, seed 1
  },
  min_budget = 10800,
  budget_factor = 3,
  long_life = 5400,
  idle_ticks = 1800,
  idle_span = 2 * units.SNAP, -- top-left range of a box inside 4 x 4 half-tiles
  deferral_single = 600,
  deferral_pct = 5,
  deferral_allowance = { [47] = { 1200, 10 } }, -- recorded, shown to the owner
  stall_ticks = 3600,
  hq_range = 6 * units.SNAP,
  drop_entry = 18,
}

M.INSTRUMENTS = {
  "tools/lib/campaign_diag.lua",
  "tools/lib/diag_bots.lua",
  "src/app/stage_bot.lua",
  "tools/campaign_diag.lua",
}

function M.fingerprint()
  local parts = {}
  for i, path in ipairs(M.INSTRUMENTS) do
    parts[i] = assert(fs.read(path), path)
  end
  return sha256.hex(table.concat(parts, "\0"))
end

function M.world_seed(seed, stage)
  return campaign.stage_seed(seed, stage)
end

function M.budget(stage, players)
  local d = DESIGN[stage]
  local seconds = players == 2 and d.t2p or d.t1p
  return math.max(M.POLICY.min_budget, M.POLICY.budget_factor * seconds * TICKS_PER_SECOND)
end

function M.carry(profile, players)
  local slots = assert(M.POLICY.profiles[profile], "diag: unknown profile " .. tostring(profile))
  local carry = campaign.fresh_carry(players, { lives = 3, score = 0, level = 0 })
  for slot = 1, players do
    local s = slots[slot] or slots[1]
    carry[slot].lives, carry[slot].level = s.lives, s.level
  end
  return carry
end

-- ---------------------------------------------------------------------------
-- one run

local function new_track()
  return {
    alive = {},
    progress = 0,
    marker = nil,
    occupancy = 0,
    at_cap = 0,
    hq_near = 0,
    m = {
      spawned = 0,
      destroyed = 0,
      lives_lost = { 0, 0 },
      eliminated = 0,
      stuns = 0,
      drops = 0,
      pickups = 0,
      drops_failed = 0,
      extra_lives = 0,
      enemy_shots = 0,
      hq_hits = 0,
      max_lifetime = 0,
      idle_enemies = 0,
      inaccessible = 0,
      deferrals = 0,
      max_deferral = 0,
      deferral_total = 0,
      max_gap = 0,
    },
  }
end

-- Closes an enemy's record at `tick` (destroyed, or the run ended).
local function close_enemy(tr, rec, tick)
  local m = tr.m
  local life = tick - rec.born
  m.max_lifetime = math.max(m.max_lifetime, life)
  if rec.was_idle then
    m.idle_enemies = m.idle_enemies + 1
  end
  if life >= M.POLICY.long_life and tick - rec.since >= M.POLICY.idle_ticks then
    m.inaccessible = m.inaccessible + 1
  end
end

local EVENTS = {}

function EVENTS.enemy_spawn_marker(tr, _, w)
  tr.marker = w.tick
end

function EVENTS.tank_spawn(tr, e, w)
  tr.progress = w.tick
  tr.alive[e.tank] = { born = w.tick, since = w.tick, x0 = e.x, x1 = e.x, y0 = e.y, y1 = e.y }
  local late = w.tick - (tr.marker + w.tuning.spawn_marker_ticks)
  if late > 0 then
    tr.m.deferrals = tr.m.deferrals + 1
    tr.m.deferral_total = tr.m.deferral_total + late
    tr.m.max_deferral = math.max(tr.m.max_deferral, late)
  end
end

function EVENTS.tank_destroyed(tr, e, w)
  local rec = tr.alive[e.tank]
  if rec then
    tr.progress = w.tick
    close_enemy(tr, rec, w.tick)
    tr.alive[e.tank] = nil
  end
end

function EVENTS.terrain_destroyed(tr, _, w)
  tr.progress = w.tick
end

function EVENTS.shot(tr, e)
  if tr.alive[e.tank] then
    tr.m.enemy_shots = tr.m.enemy_shots + 1
  end
end

function EVENTS.player_life_lost(tr, e)
  tr.m.lives_lost[e.slot] = tr.m.lives_lost[e.slot] + 1
end

local COUNTED = {
  player_eliminated = "eliminated",
  player_stunned = "stuns",
  powerup_spawned = "drops",
  powerup_taken = "pickups",
  powerup_failed = "drops_failed",
  extra_life = "extra_lives",
  bullet_hit_hq = "hq_hits",
}

local function observe(tr, w, events)
  for _, e in ipairs(events) do
    local handler = EVENTS[e.type]
    if handler then
      handler(tr, e, w)
    elseif COUNTED[e.type] then
      tr.m[COUNTED[e.type]] = tr.m[COUNTED[e.type]] + 1
    elseif e.type == "hq_destroyed" then
      tr.m.hq_destroyed_by = e.by_archetype
    end
  end
  local n, near = 0, false
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" then
      n = n + 1
      near = near or bots.hq_gap(w, t.x, t.y) <= M.POLICY.hq_range
      local rec = tr.alive[t.id]
      if rec then
        rec.x0, rec.x1 = math.min(rec.x0, t.x), math.max(rec.x1, t.x)
        rec.y0, rec.y1 = math.min(rec.y0, t.y), math.max(rec.y1, t.y)
        if rec.x1 - rec.x0 > M.POLICY.idle_span or rec.y1 - rec.y0 > M.POLICY.idle_span then
          rec.x0, rec.x1, rec.y0, rec.y1, rec.since = t.x, t.x, t.y, t.y, w.tick
        elseif w.tick - rec.since >= M.POLICY.idle_ticks then
          rec.was_idle = true
        end
      end
    end
  end
  tr.occupancy = tr.occupancy + n
  tr.at_cap = tr.at_cap + (n >= w.spawner.cap and 1 or 0)
  tr.hq_near = tr.hq_near + (near and 1 or 0)
  if not w.outcome then
    tr.m.max_gap = math.max(tr.m.max_gap, w.tick - tr.progress)
  end
end

-- The spawner contract at the end of a tick: while the stage is live, roster
-- left and fewer enemies than the cap with no cooldown means a pending marker.
local function spawner_breach(w)
  local sp = w.spawner
  return not stage_mod.terminal(w)
    and sp.marker == nil
    and sp.cooldown == 0
    and sp.next <= stage_mod.ROSTER_TOTAL
    and stage_mod.on_field(w) < sp.cap
end

local function flags_of(rec, stage)
  local p, m = M.POLICY, rec.metrics
  local allow = p.deferral_allowance[stage] or { p.deferral_single, p.deferral_pct }
  return {
    long_life = m.max_lifetime >= p.long_life or nil,
    idle = m.idle_enemies > 0 or nil,
    h3 = m.inaccessible > 0 or nil,
    h4 = (m.max_deferral >= allow[1] or m.deferral_total * 100 >= allow[2] * rec.ticks) or nil,
    stall = m.max_gap >= p.stall_ticks or nil,
    timeout = rec.outcome == "no outcome" or nil,
    drop_failed = m.drops_failed > 0 or nil,
  }
end

local function simulate(rec, spec, built, values)
  local carry = spec.carry or M.carry(spec.profile, spec.players)
  local w = sim.new({
    arena = built,
    tuning = values,
    seed = M.world_seed(spec.seed, spec.stage),
    players = spec.players,
    rules = M.POLICY.rules,
    carry = campaign.copy_carry(carry),
  })
  local bot = bots.new(spec.bot)
  local tr = new_track()
  local prev = world_mod.copy_cells(w.cells)
  local function block(msg)
    rec.blocking[#rec.blocking + 1] = msg
  end
  for _ = 1, spec.ticks do
    if w.outcome or #rec.blocking > 0 then
      break
    end
    local before = world_mod.bullet_counts(w)
    local held = stun.snapshot(w)
    sim.step(w, bot:frame(w))
    rec.ticks = w.tick
    local events = w.events:drain()
    rec.events = rec.events + #events
    local bad = sim.violations(w)
    for _, p in ipairs(world_mod.bullet_rise_violations(w, before, events)) do
      bad[#bad + 1] = p
    end
    for _, p in ipairs(stun.hold_violations(w, held, events)) do
      bad[#bad + 1] = p
    end
    for _, p in ipairs(world_mod.terrain_violations(prev, w.cells, events)) do
      bad[#bad + 1] = p
    end
    if #bad > 0 then
      block(("invariant at tick %d: %s"):format(w.tick, table.concat(bad, "; ")))
    elseif spawner_breach(w) then
      block(("spawner contract broken at tick %d (deadlock)"):format(w.tick))
    end
    for i = 1, #prev do
      prev[i] = w.cells[i]
    end
    observe(tr, w, events)
    if w.tick % M.POLICY.checkpoint_every == 0 then
      rec.checkpoints[#rec.checkpoints + 1] = sim.hash(w)
    end
  end
  for _, e in pairs(tr.alive) do
    close_enemy(tr, e, w.tick) -- sums and maxima only: order does not matter
  end
  rec.final = sim.hash(w)
  rec.outcome = w.outcome or "no outcome"
  local result = campaign.finish_stage(w)
  rec.reason = result.reason
  rec.carry_out = result.carry_out
  local m = tr.m
  m.spawned, m.destroyed, m.next_entry = w.spawner.spawned, w.spawner.destroyed, w.spawner.next
  local ticks = math.max(1, rec.ticks)
  m.occupancy = tr.occupancy / ticks / w.spawner.cap
  m.at_cap = tr.at_cap / ticks
  m.hq_pressure = tr.hq_near / ticks
  rec.metrics = m
  rec.flags = flags_of(rec, spec.stage)
end

-- Plays one (stage, players, profile, bot, seed) for at most spec.ticks
-- ticks. spec.carry overrides the profile's carry (the chain). env = {
-- built (parsed level), tuning (loaded tuning) }.
function M.run(spec, env)
  local rec = {
    stage = spec.stage,
    players = spec.players,
    seed = spec.seed,
    profile = spec.profile,
    bot = spec.bot,
    limit = spec.ticks,
    ticks = 0,
    outcome = "unavailable",
    events = 0,
    blocking = {},
    checkpoints = {},
    metrics = {},
    flags = {},
  }
  local ok, err = pcall(simulate, rec, spec, env.built, env.tuning.values)
  if not ok then
    rec.blocking[#rec.blocking + 1] = ("simulation error at tick %d: %s"):format(
      rec.ticks,
      tostring(err)
    )
  end
  return rec
end

local function same_run(a, b)
  if a.final ~= b.final or a.events ~= b.events or a.outcome ~= b.outcome then
    return false
  end
  if #a.checkpoints ~= #b.checkpoints then
    return false
  end
  for i = 1, #a.checkpoints do
    if a.checkpoints[i] ~= b.checkpoints[i] then
      return false
    end
  end
  return true
end

-- ---------------------------------------------------------------------------
-- aggregation

local function label(r)
  return ("stage %02d %dP %s %s seed %d"):format(r.stage, r.players, r.profile, r.bot, r.seed)
end

local function median(list)
  if #list == 0 then
    return nil
  end
  table.sort(list)
  local n = #list
  return n % 2 == 1 and list[(n + 1) / 2] or (list[n / 2] + list[n / 2 + 1]) / 2
end

-- Runs grouped by (stage, players, profile, bot), in first-seen order.
function M.cells(runs)
  local out, by_key = {}, {}
  for _, r in ipairs(runs) do
    local key = ("%d:%d:%s:%s"):format(r.stage, r.players, r.profile, r.bot)
    local c = by_key[key]
    if not c then
      c = {
        stage = r.stage,
        players = r.players,
        profile = r.profile,
        bot = r.bot,
        runs = 0,
        won = 0,
        lost = 0,
        timeout = 0,
        destroyed = 0,
        hq_losses = 0,
        max_lifetime = 0,
        max_deferral = 0,
        drops = 0,
        late_runs = 0,
        stuns = 0,
        ticks = 0,
        victory_ticks = {},
      }
      by_key[key] = c
      out[#out + 1] = c
    end
    local m = r.metrics
    c.runs = c.runs + 1
    c.ticks = c.ticks + r.ticks
    c.destroyed = c.destroyed + (m.destroyed or 0)
    c.stuns = c.stuns + (m.stuns or 0)
    c.max_lifetime = math.max(c.max_lifetime, m.max_lifetime or 0)
    c.max_deferral = math.max(c.max_deferral, m.max_deferral or 0)
    if (m.next_entry or 0) > M.POLICY.drop_entry then
      c.late_runs = c.late_runs + 1
      c.drops = c.drops + (m.drops or 0)
    end
    if r.outcome == "victory" then
      c.won = c.won + 1
      c.victory_ticks[#c.victory_ticks + 1] = r.ticks
    elseif r.outcome == "defeat" then
      c.lost = c.lost + 1
      c.hq_losses = c.hq_losses + (r.reason == "hq_destroyed" and 1 or 0)
    else
      c.timeout = c.timeout + 1
    end
  end
  for _, c in ipairs(out) do
    c.mean_destroyed = c.destroyed / c.runs
    c.k = 1 - c.mean_destroyed / stage_mod.ROSTER_TOTAL
    c.median_victory = median(c.victory_ticks)
  end
  return out
end

-- H3 and H4 need two seeds (E2); H5 is listed per E2 run, H6 per run.
local function hard_flags(runs)
  local out, seeds, order = {}, {}, {}
  for _, r in ipairs(runs) do
    if r.profile == "E2" then
      local key = ("%02d %dP"):format(r.stage, r.players)
      if not seeds[key] then
        seeds[key] = { h3 = {}, h4 = {} }
        order[#order + 1] = key
      end
      for _, h in ipairs({ "h3", "h4" }) do
        if r.flags[h] then
          local list = seeds[key][h]
          local listed = false
          for _, s in ipairs(list) do
            listed = listed or s == r.seed
          end
          if not listed then
            list[#list + 1] = r.seed
          end
        end
      end
    end
  end
  local WHAT = { h3 = "inaccessible enemy", h4 = "long or frequent spawn deferrals" }
  for _, key in ipairs(order) do
    for _, h in ipairs({ "h3", "h4" }) do
      local list = seeds[key][h]
      if #list >= 2 then
        out[#out + 1] = ("%s stage %s: %s under E2 (seeds %s)"):format(
          h:upper(),
          key,
          WHAT[h],
          table.concat(list, ", ")
        )
      end
    end
  end
  for _, r in ipairs(runs) do
    if r.profile == "E2" and (r.flags.stall or r.flags.timeout) then
      out[#out + 1] = ("H5 %s: %s"):format(
        label(r),
        r.flags.timeout and "no outcome within the tick limit" or "a stall without progress"
      )
    end
    if r.flags.drop_failed then
      out[#out + 1] = ("H6 %s: a power-up drop failed"):format(label(r))
    end
  end
  return out
end

local function find(cells, stage, players, profile, bot)
  for _, c in ipairs(cells) do
    if c.stage == stage and c.players == players and c.profile == profile and c.bot == bot then
      return c
    end
  end
end

-- K against D over the measured stages (S2): residuals beyond two sigma and
-- consecutive stages whose K rises while D does not.
local function spikes(list, add, what)
  if #list >= 10 then
    local n, sx, sy, sxx, sxy = #list, 0, 0, 0, 0
    for _, c in ipairs(list) do
      local d = DESIGN[c.stage].d
      sx, sy, sxx, sxy = sx + d, sy + c.k, sxx + d * d, sxy + d * c.k
    end
    local div = n * sxx - sx * sx
    local b = div ~= 0 and (n * sxy - sx * sy) / div or 0
    local a = (sy - b * sx) / n
    local ss = 0
    for _, c in ipairs(list) do
      ss = ss + (c.k - a - b * DESIGN[c.stage].d) ^ 2
    end
    local sigma = math.sqrt(ss / n)
    for _, c in ipairs(list) do
      local res = c.k - a - b * DESIGN[c.stage].d
      if math.abs(res) > 2 * sigma then
        add(("S2 stage %02d %s: K %.2f is %+.2f off the fit on D"):format(c.stage, what, c.k, res))
      end
    end
  end
  for i = 2, #list do
    local a, b = list[i - 1], list[i]
    if b.stage == a.stage + 1 and DESIGN[b.stage].d <= DESIGN[a.stage].d and b.k - a.k > 0.15 then
      add(("S2 stage %02d %s: K rises %.2f while D does not"):format(b.stage, what, b.k - a.k))
    end
  end
end

local function soft_flags(cells)
  local out = {}
  local function add(msg)
    out[#out + 1] = msg
  end
  local guard1, pair2 = {}, {}
  for _, c in ipairs(cells) do
    local d = DESIGN[c.stage]
    if c.profile == "E2" and c.median_victory then
      local target = (c.players == 2 and d.t2p or d.t1p) * TICKS_PER_SECOND
      if c.median_victory > 2 * target then
        add(
          ("S1 stage %02d %dP %s: median victory %.0f s, target %.0f s"):format(
            c.stage,
            c.players,
            c.bot,
            c.median_victory / TICKS_PER_SECOND,
            target / TICKS_PER_SECOND
          )
        )
      end
    end
    if c.profile == "E1" and c.players == 1 and c.bot == "GUARD" then
      guard1[#guard1 + 1] = c
      if d.tm <= 0 and c.lost > 0 and c.hq_losses / c.lost > 0.9 then
        add(("S4 stage %02d: %d of %d defeats by HQ loss"):format(c.stage, c.hq_losses, c.lost))
      end
    end
    if c.profile == "E1" and c.players == 2 and c.bot == "PAIR" then
      pair2[#pair2 + 1] = c
      local solo_guard = find(cells, c.stage, 1, "E1", "GUARD")
      if solo_guard and c.k - solo_guard.k > 0.20 then
        add(("S5 stage %02d: K(PAIR) %.2f, K(1P GUARD) %.2f"):format(c.stage, c.k, solo_guard.k))
      end
    end
    if c.profile == "SOLO2P" and c.k > 0.95 then
      add(("S5 stage %02d: 2P-solo K %.2f"):format(c.stage, c.k))
    end
    if c.profile == "E1" and c.late_runs > 0 and c.drops / c.late_runs < 2 then
      add(
        ("S6 stage %02d %dP %s: %.1f drops per run past entry %d"):format(
          c.stage,
          c.players,
          c.bot,
          c.drops / c.late_runs,
          M.POLICY.drop_entry
        )
      )
    end
  end
  spikes(guard1, add, "1P GUARD")
  spikes(pair2, add, "2P PAIR")
  -- S3: Chapter 1 stages against the two anchors
  for _, c in ipairs(guard1) do
    local d = DESIGN[c.stage].d
    for _, anchor in ipairs({ { 2, 4.0 }, { 1, 2.5 } }) do
      local ref = find(cells, anchor[1], 1, "E1", "GUARD")
      if
        ref
        and c.stage <= 10
        and c.stage ~= anchor[1]
        and d <= anchor[2]
        and c.k - ref.k > 0.10
      then
        add(
          ("S3 stage %02d: K %.2f against anchor %02d K %.2f"):format(
            c.stage,
            c.k,
            anchor[1],
            ref.k
          )
        )
      end
    end
  end
  -- S7: friendly-fire stuns per minute against the median over the PAIR cells
  local rates = {}
  for _, c in ipairs(pair2) do
    rates[#rates + 1] = c.ticks > 0 and c.stuns * 3600 / c.ticks or 0
  end
  local mid = median({ unpack(rates) })
  for i, c in ipairs(pair2) do
    if mid and mid > 0 and rates[i] > 2 * mid then
      add(("S7 stage %02d: %.1f stuns per minute, median %.1f"):format(c.stage, rates[i], mid))
    end
  end
  return out
end

-- The heuristic flags of a list of run records: hard (H3-H6) and soft
-- (S1-S7; S2 needs at least ten stages).
function M.aggregate(runs)
  return hard_flags(runs), soft_flags(M.cells(runs))
end

-- ---------------------------------------------------------------------------
-- the matrix

local function bots_for(pol, opts, players)
  if not opts.bots then
    return pol.bots[players]
  end
  local out = {}
  for _, b in ipairs(opts.bots) do
    if b ~= "PAIR" or players == 2 then
      out[#out + 1] = b
    end
  end
  return out
end

local function integer_in(value, low, high)
  return type(value) == "number" and value >= low and value <= high and value % 1 == 0
end

local function valid_axis(values, valid)
  if type(values) ~= "table" or #values == 0 then
    return false
  end
  local n = 0
  for key, value in pairs(values) do
    if not integer_in(key, 1, #values) or not valid(value) then
      return false
    end
    n = n + 1
  end
  return n == #values
end

local function matrix_error(matrix, bots_requested, limit)
  local axes = {
    {
      "stages",
      matrix.stages,
      function(id)
        return integer_in(id, 1, 50)
      end,
    },
    {
      "players",
      matrix.players,
      function(p)
        return p == 1 or p == 2
      end,
    },
    {
      "seeds",
      matrix.seeds,
      function(seed)
        return integer_in(seed, 1, 1000000)
      end,
    },
    {
      "profiles",
      matrix.profiles,
      function(p)
        return p == "E0" or p == "E1" or p == "E2"
      end,
    },
    {
      "bots",
      bots_requested,
      function(b)
        return b == "HUNT" or b == "GUARD" or b == "PAIR"
      end,
    },
  }
  for _, axis in ipairs(axes) do
    if axis[2] ~= nil and not valid_axis(axis[2], axis[3]) then
      return "matrix: " .. axis[1] .. " must be a non-empty list of supported values"
    end
  end
  if limit ~= nil and not integer_in(limit, 1, 10000000) then
    return "matrix: ticks must be an integer in 1..10000000"
  end
end

local function check_content(report, stages, read)
  local ok, err = campaign.check_config(config, function(id)
    return fs.read(level.stage_file(id)) ~= nil
  end)
  if not ok then
    report.blocking[#report.blocking + 1] = "content: " .. err
  end
  local built, names = {}, {}
  for _, id in ipairs(stages) do
    local function block(msg)
      report.blocking[#report.blocking + 1] = ("stage %02d: content: %s"):format(id, msg)
    end
    local stage_text, read_err = read(id)
    if stage_text == nil then
      block(read_err or "stage file is missing")
    else
      local res = lint.check_stage(stage_text)
      if res.id and res.id ~= id then
        block(("the file declares id %d"):format(res.id))
      end
      for _, e in ipairs(res.errors) do
        block(e)
      end
      if res.id == id then
        names[#names + 1] = { id = id, name = res.name }
        report.static[#report.static + 1] = {
          stage = id,
          file_sha256 = sha256.hex(stage_text),
          info = res.info,
        }
        if #res.errors == 0 then
          built[id] = level.parse(stage_text, "campaign")
        end
      end
    end
  end
  for _, e in ipairs(lint.check_names(names)) do
    report.blocking[#report.blocking + 1] = "content: " .. e
  end
  return built
end

local function record_run(report, records, spec, env, prefix)
  local rec = M.run(spec, env)
  rec.stage_id = level.stage_id(env.built, spec.players)
  rec.fingerprint = report.fingerprint
  rec.tuning_id = report.tuning_id
  records[#records + 1] = rec
  report.ticks = report.ticks + rec.ticks
  for _, b in ipairs(rec.blocking) do
    report.blocking[#report.blocking + 1] = prefix .. label(rec) .. ": " .. b
  end
  return rec
end

local function add_run(report, spec, env, rerun)
  local rec = record_run(report, report.runs, spec, env, "")
  if rerun then
    local again = record_run(report, report.reruns, spec, env, "rerun ")
    report.determinism_reruns = #report.reruns
    if not same_run(rec, again) then
      local msg = "determinism: a rerun gave a different result"
      again.blocking[#again.blocking + 1] = msg
      report.blocking[#report.blocking + 1] = "rerun " .. label(rec) .. ": " .. msg
    end
  end
end

local function run_chain(report, stages, players, built, active, limit)
  for _, p in ipairs(players) do
    local carry, last = M.carry("E2", p), nil
    local reached = {}
    for _, id in ipairs(stages) do
      if not built[id] then
        break
      end
      local rec = record_run(report, report.chain_runs, {
        stage = id,
        players = p,
        seed = 1,
        profile = "E2",
        bot = "HUNT",
        carry = carry,
        ticks = limit or M.budget(id, p),
      }, { built = built[id], tuning = active }, "chain ")
      last = rec
      reached[#reached + 1] = id
      if rec.outcome ~= "victory" then
        break
      end
      local ok, err = campaign.check_carry(rec.carry_out, p, active.values)
      if not ok then
        rec.blocking[#rec.blocking + 1] = err
        report.blocking[#report.blocking + 1] = "chain " .. label(rec) .. ": " .. err
        break
      end
      carry = rec.carry_out
    end
    if last then
      report.chain[#report.chain + 1] = {
        players = p,
        stages = #reached,
        of = #stages,
        last = last.stage,
        outcome = last.outcome,
      }
    end
  end
end

-- Executes a tier. opts: tier ("gate" | "extended"), stages, players, seeds,
-- profiles, bots (lists; default the tier's), ticks (override), solo, chain
-- (false to leave them out), read_stage (tests), progress(stage, players).
function M.execute(opts)
  opts = opts or {}
  local tier = opts.tier or "gate"
  local pol = assert(M.POLICY[tier], "diag: unknown tier " .. tostring(tier))
  local active = tuning.load()
  local stages = opts.stages or campaign.stages()
  local players = opts.players or { 1, 2 }
  local seeds = opts.seeds or pol.seeds
  local profiles = opts.profiles or pol.profiles
  local limit = opts.ticks or pol.ticks
  local solo = pol.solo and opts.solo ~= false
  local chain = pol.chain and opts.chain ~= false
  local report = {
    format = 1,
    tier = tier,
    runs = {},
    reruns = {},
    chain_runs = {},
    static = {},
    chain = {},
    blocking = {},
    flags = {},
    soft = {},
    determinism_reruns = 0,
    ticks = 0,
    fingerprint = M.fingerprint(),
    tuning_id = tuning.id_for(active, M.POLICY.rules),
    matrix = {
      stages = stages,
      players = players,
      seeds = seeds,
      profiles = profiles,
      bots = {},
      limit = opts.ticks and ("%s (override)"):format(tostring(opts.ticks))
        or (pol.ticks and tostring(pol.ticks) or "per-stage budget"),
      solo = false,
      chain = chain,
    },
  }
  local err = matrix_error(report.matrix, opts.bots, limit)
  if err then
    report.blocking[1] = err
    return report
  end
  for _, p in ipairs(players) do
    report.matrix.bots[p] = bots_for(pol, opts, p)
    if #report.matrix.bots[p] == 0 then
      report.blocking[#report.blocking + 1] = ("matrix: %dP has no compatible bot"):format(p)
    end
    report.matrix.solo = report.matrix.solo or (solo and p == 2)
  end
  if #report.blocking > 0 then
    return report
  end
  local built = check_content(report, stages, opts.read_stage or levels.read_stage)
  for _, id in ipairs(stages) do
    for _, p in ipairs(built[id] and players or {}) do
      local env = { built = built[id], tuning = active }
      local function cell(profile, bot)
        for i, seed in ipairs(seeds) do
          add_run(report, {
            stage = id,
            players = p,
            seed = seed,
            profile = profile,
            bot = bot,
            ticks = limit or M.budget(id, p),
          }, env, i == 1)
        end
      end
      for _, profile in ipairs(profiles) do
        for _, bot in ipairs(report.matrix.bots[p]) do
          cell(profile, bot)
        end
      end
      if solo and p == 2 then
        cell("SOLO2P", "GUARD")
      end
      if opts.progress then
        opts.progress(id, p)
      end
    end
  end
  if #report.runs == 0 then
    report.blocking[#report.blocking + 1] = "matrix: no runs executed"
  end
  if chain then
    run_chain(report, stages, players, built, active, opts.ticks)
  end
  if tier == "extended" then
    report.flags, report.soft = M.aggregate(report.runs)
  end
  return report
end

-- ---------------------------------------------------------------------------
-- the report

local function join(list)
  local out = {}
  for i, v in ipairs(list) do
    out[i] = tostring(v)
  end
  return table.concat(out, ", ")
end

local function bots_line(matrix)
  local lines, same = {}, true
  local first
  for _, p in ipairs(matrix.players) do
    local s = join(matrix.bots[p] or {})
    first = first or s
    same = same and s == first
    lines[#lines + 1] = ("%dP %s"):format(p, s)
  end
  return same and first or table.concat(lines, "; ")
end

local function seconds(ticks)
  return ticks and ("%.0f"):format(ticks / TICKS_PER_SECOND) or "-"
end

-- The report as Markdown. `elapsed` = { cpu, wall } seconds (optional).
function M.render(report, elapsed)
  local out = {}
  local function add(fmt, ...)
    out[#out + 1] = fmt:format(...)
  end
  local mx = report.matrix
  add("# Campaign diagnostics: %s tier", report.tier)
  add("")
  add("Sandbox evidence: a pure simulation result, not native evidence.")
  add("")
  add("- stages: %s", join(mx.stages))
  add("- players: %s", join(mx.players))
  add("- seeds: %s", join(mx.seeds))
  add("- profiles: %s", join(mx.profiles))
  add("- bots: %s", bots_line(mx))
  add("- tick limit: %s", mx.limit)
  add("- 2P-solo (SOLO2P, GUARD): %s", mx.solo and "yes" or "no")
  add("- chain (E2, HUNT, seed 1): %s", mx.chain and "yes" or "no")
  add(
    "- runs: %d (plus %d determinism rerun%s)",
    #report.runs,
    report.determinism_reruns,
    report.determinism_reruns == 1 and "" or "s"
  )
  add("- chain runs: %d", #report.chain_runs)
  add("- ticks simulated: %d", report.ticks)
  if elapsed then
    add("- CPU seconds: %.1f (wall %d)", elapsed.cpu, elapsed.wall)
  end
  add("- tuning id (rules %d): %s", M.POLICY.rules, report.tuning_id)
  add("- instrument fingerprint: %s", report.fingerprint)
  add("- I5(b), enclosure cells destroyed by enemy bullets: NOT IMPLEMENTED")
  for _, section in ipairs({
    { "Blocking failures", report.blocking },
    { "Flags (investigate, H3-H6)", report.flags },
    { "Soft flags (human review, S1-S7)", report.soft },
  }) do
    add("")
    add("## %s: %d", section[1], #section[2])
    for _, line in ipairs(section[2]) do
      add("- %s", line)
    end
  end
  add("")
  add("## Cells")
  add("")
  add(
    "| stage | players | profile | bot | runs | won | lost | none | mean destroyed |"
      .. " median win s | HQ losses | max life s | max deferral | drops |"
  )
  add("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
  for _, c in ipairs(M.cells(report.runs)) do
    add(
      "| %02d | %d | %s | %s | %d | %d | %d | %d | %.1f | %s | %d | %s | %d | %s |",
      c.stage,
      c.players,
      c.profile,
      c.bot,
      c.runs,
      c.won,
      c.lost,
      c.timeout,
      c.mean_destroyed,
      seconds(c.median_victory),
      c.hq_losses,
      seconds(c.max_lifetime),
      c.max_deferral,
      c.late_runs > 0 and ("%.1f"):format(c.drops / c.late_runs) or "-"
    )
  end
  add("")
  add("## Static geometry (I12)")
  add("")
  add("| stage | path E-HQ, brick passable | brick blocking | drop tiles | B/S/W/F/I %% |")
  add("|---|---|---|---|---|")
  for _, s in ipairs(report.static) do
    local mix = {}
    for i, k in ipairs(lint.TERRAIN) do
      mix[i] = ("%.1f"):format(s.info.composition[k])
    end
    local blocking = {}
    for i = 1, 3 do
      blocking[i] = tostring(s.info.path_brick_blocking[i] or "none")
    end
    add(
      "| %02d | %s | %s | %d | %s |",
      s.stage,
      join(s.info.path_brick_passable),
      table.concat(blocking, ", "),
      s.info.drop_tiles,
      table.concat(mix, " / ")
    )
  end
  if #report.chain > 0 then
    add("")
    add("## Chain")
    add("")
    for _, c in ipairs(report.chain) do
      add(
        "- %dP: %d of %d stages entered; stage %02d ended: %s",
        c.players,
        c.stages,
        c.of,
        c.last,
        c.outcome
      )
    end
  end
  add("")
  return table.concat(out, "\n")
end

return M
