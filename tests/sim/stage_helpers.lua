-- Helpers for G4 stage scenarios (G4_PLAN §10, §15): campaign worlds built
-- from level text, enemies placed under controlled conditions, and a
-- stepping loop that asserts every invariant (including the campaign ones
-- of src/sim/stage.lua and terrain invariant 9) on every tick and tracks
-- the roster at event level (each enemy spawned once, removed once).

local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local stage = require("src.sim.stage")
local world_mod = require("src.sim.world")
local H = require("tests.sim.helpers")

local S = {}

S.EMPTY = string.rep(".", 26)

-- A campaign map: E blocks at the top left/center/right, the HQ in its
-- brick enclosure, P1 at half-tile columns 8-9 and P2 at 16-17 of rows
-- 24-25; `edits` replaces whole rows (1-based) before the markers are set.
function S.map(edits)
  local rows = {}
  for r = 1, 26 do
    rows[r] = S.EMPTY
  end
  for r, row in pairs(edits or {}) do
    assert(#row == 26, "map row " .. r .. ": 26 characters expected")
    rows[r] = row
  end
  local function put(r, c, s)
    local row = rows[r]
    rows[r] = row:sub(1, c) .. s .. row:sub(c + #s + 1)
  end
  for r = 1, 2 do
    put(r, 0, "EE")
    put(r, 12, "EE")
    put(r, 24, "EE")
  end
  put(24, 11, "BBBB")
  put(25, 8, "11.BHHB.22")
  put(26, 8, "11.BHHB.22")
  return rows
end

-- Level text for `rows` with an optional roster and sequence.
function S.text(rows, opts)
  opts = opts or {}
  local roster = opts.roster or { basic = 20, fast = 0, power = 0, armor = 0 }
  local out = {
    "return {",
    ("  id = %d,"):format(opts.id or 1),
    '  env = "classic",',
    '  name = "Test Stage",',
    ("  roster = { basic = %d, fast = %d, power = %d, armor = %d },"):format(
      roster.basic,
      roster.fast,
      roster.power,
      roster.armor
    ),
  }
  if opts.sequence then
    out[#out + 1] = ('  sequence = "%s",'):format(opts.sequence)
  end
  out[#out + 1] = "  map = {"
  for _, r in ipairs(rows) do
    out[#out + 1] = '    "' .. r .. '",'
  end
  out[#out + 1] = "  },"
  out[#out + 1] = "}"
  return table.concat(out, "\n")
end

-- A stage world. opts: rows (26 half-tile rows, default S.map()), roster,
-- sequence, id, players (default 1), seed (default 1), tuning (overrides),
-- player_level, spawner = false (no marker begins: the first one is
-- pushed far beyond any test), stage (a real level id: levels/NN.lua),
-- rules (1 | 2), carry and item_kinds (rules 2: the entry state of a G5
-- stage; carry and player_level are mutually exclusive).
function S.world(opts)
  opts = opts or {}
  local built
  if opts.stage then
    built = level.load_stage(opts.stage, levels.read_stage)
  else
    local problems
    built, problems = level.parse(S.text(opts.rows or S.map(), opts), "campaign")
    assert(built, problems and table.concat(problems, "; "))
  end
  local w = sim.new({
    arena = built,
    tuning = H.tuning(opts.tuning),
    seed = opts.seed or 1,
    players = opts.players or 1,
    player_level = opts.player_level,
    rules = opts.rules,
    carry = opts.carry,
    item_kinds = opts.item_kinds,
  })
  if opts.spawner == false then
    w.spawner.cooldown = 1000000000
  end
  return w, built
end

-- Places an enemy as the spawner would (the next roster entry, a new id),
-- facing `facing` (default down). Its AI is pinned: it keeps `ai_dir`
-- (default its facing) for `turn` ticks (default 10^9) and never fires
-- unless `fire_in` is given. `hold = true` keeps it in place: S.run gives
-- it no direction for each step (and clears the resulting block), so it
-- draws nothing from the RNG unless it fires.
function S.enemy(w, archetype, x, y, opts)
  opts = opts or {}
  local sp = w.spawner
  local id = w.next_tank_id
  w.next_tank_id = id + 1
  local t = stage.new_enemy(w, id, archetype, sp.next, x, y)
  sp.roster[sp.next] = archetype
  sp.next = sp.next + 1
  sp.spawned = sp.spawned + 1
  t.facing = opts.facing or "down"
  t.ai_dir = opts.dir or t.facing
  t.ai_turn = opts.turn or 1000000000
  t.ai_fire_in = opts.fire_in or 1000000000
  t.test_hold = opts.hold or nil
  w.tanks[#w.tanks + 1] = t
  return t
end

-- The tank with id `id` (or nil).
function S.tank(w, id)
  for _, t in ipairs(w.tanks) do
    if t.id == id then
      return t
    end
  end
end

-- A rules-2 carry entry: lives, score, level, kills ({4}, default zeros),
-- pickups (default 0).
function S.carry(lives, score, level_, kills, pickups)
  return {
    lives = lives,
    score = score or 0,
    level = level_ or 0,
    kills = kills or { 0, 0, 0, 0 },
    pickups = pickups or 0,
  }
end

-- Steps n ticks with every invariant asserted after each tick (rules 2 adds
-- the progression invariants 11-13 through world.violations and the bullet
-- count transition 4b, G5_PLAN §5.9); returns all events. Tracks the roster
-- at event level in `track` (optional table): spawned[id], removed[id] and
-- the error list.
function S.run(w, n, frame_of, track)
  local all = {}
  for _ = 1, n do
    local f = frame_of
    if type(frame_of) == "function" then
      f = frame_of(w.tick + 1)
    end
    local prev = world_mod.copy_cells(w.cells)
    local before = world_mod.bullet_counts(w)
    local held = {}
    for _, t in ipairs(w.tanks) do
      if t.test_hold then
        held[#held + 1] = t
        t.ai_dir, t.ai_blocked = nil, false
      end
    end
    sim.step(w, f)
    for _, t in ipairs(held) do
      t.ai_dir, t.ai_blocked = t.facing, false
    end
    local tick_events = w.events:drain()
    H.assert_invariants(w, prev)
    if w.prog then
      local v = world_mod.bullet_rise_violations(w, before, tick_events)
      assert(#v == 0, ("tick %d: %s"):format(w.tick, table.concat(v, "; ")))
    end
    for _, e in ipairs(tick_events) do
      all[#all + 1] = e
      if track then
        S.track(track, e)
      end
    end
  end
  return all
end

-- Event-level roster tracking: every enemy id spawned once, destroyed at
-- most once and only after its spawn.
function S.track(tr, e)
  tr.spawned = tr.spawned or {}
  tr.removed = tr.removed or {}
  tr.errors = tr.errors or {}
  if e.type == "tank_spawn" then
    if tr.spawned[e.tank] then
      tr.errors[#tr.errors + 1] = ("tank %d spawned twice"):format(e.tank)
    end
    tr.spawned[e.tank] = e.tick
  elseif e.type == "tank_destroyed" then
    if not tr.spawned[e.tank] then
      tr.errors[#tr.errors + 1] = ("tank %d destroyed but never spawned"):format(e.tank)
    end
    if tr.removed[e.tank] then
      tr.errors[#tr.errors + 1] = ("tank %d destroyed twice"):format(e.tank)
    end
    tr.removed[e.tank] = e.tick
  end
end

S.H = H
return S
