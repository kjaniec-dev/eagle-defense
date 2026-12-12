-- Helpers for G4 stage scenarios (G4_PLAN §10, §15): campaign worlds built
-- from level text, enemies placed under controlled conditions, and a
-- stepping loop that asserts every invariant (including the campaign ones
-- of src/sim/stage.lua and terrain invariant 9) on every tick and tracks
-- the roster at event level (each enemy spawned once, removed once).

local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local stage = require("src.sim.stage")
local progress = require("src.sim.progress")
local world_mod = require("src.sim.world")
local rules_mod = require("src.sim.rules")
local stun = require("src.sim.stun")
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

-- Writes `str` into row r (1-based) at column c (0-based) of `rows`.
function S.put(rows, r, c, str)
  local row = rows[r]
  rows[r] = row:sub(1, c) .. str .. row:sub(c + #str + 1)
end

-- A campaign map in which player 1 (half-tile columns 8-9, rows 24-25) is
-- walled in by steel: its tank can never leave its own tile (4, 12), so
-- that tile is the only placement candidate of a power-up.
function S.walled_p1_map()
  local rows = S.map()
  S.put(rows, 24, 8, "SS")
  S.put(rows, 25, 7, "S")
  S.put(rows, 26, 7, "S")
  S.put(rows, 25, 10, "S")
  S.put(rows, 26, 10, "S")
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
-- rules (1 | 2 | 3), carry and item_kinds (rules 2 and 3: the entry state of
-- a stage; carry and player_level are mutually exclusive).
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
  if w.prog then
    -- as the spawner does: roster positions 4, 11 and 18 are carriers (rules 2)
    progress.enemy_placed(w, t, world_mod.emit)
  end
  w.tanks[#w.tanks + 1] = t
  return t
end

-- Advances the roster by n entries as if n enemies had spawned and been
-- destroyed, so the next S.enemy (or marker) is roster position n + 1
-- (a way to reach the carrier positions 4, 11 and 18).
function S.skip_roster(w, n)
  local sp = w.spawner
  sp.next = sp.next + n
  sp.spawned = sp.spawned + n
  sp.destroyed = sp.destroyed + n
end

-- The player tank of `slot` (nil when it does not exist).
function S.player(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- A player bullet inserted directly (the tank may be absent or out).
function S.player_bullet(w, slot, x, y, dir, speed)
  local b = {
    id = w.next_bullet_id,
    owner = slot,
    faction = "player",
    x = x,
    y = y,
    size = w.tuning.bullet_size,
    dir = dir,
    speed = speed,
    alive = true,
  }
  w.next_bullet_id = w.next_bullet_id + 1
  w.bullets[#w.bullets + 1] = b
  return b
end

-- A player bullet that reaches enemy e from the left in the next tick.
function S.shoot_enemy(w, slot, e)
  return S.player_bullet(w, slot, e.x - 37, e.y + 100, "right", 17)
end

-- A hostile bullet (owned by enemy `shooter`) that reaches tank t from the
-- left in the next tick.
function S.shoot_player(w, shooter, t)
  return H.add_bullet(w, shooter.id, t.x - 37, t.y + 100, "right", 17)
end

-- Steps until the player's shield is gone.
function S.unshield(w, t)
  while t.shield > 0 do
    S.run(w, 1, nil)
  end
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
    local stunned = rules_mod.has_stun(w.rules) and stun.snapshot(w) or nil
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
    H.assert_invariants(w, prev, tick_events)
    if w.prog then
      local v = world_mod.bullet_rise_violations(w, before, tick_events)
      assert(#v == 0, ("tick %d: %s"):format(w.tick, table.concat(v, "; ")))
    end
    -- invariant 14b (rules 3): a stunned tank neither moves, turns nor fires
    local held_bad = stun.hold_violations(w, stunned, tick_events)
    assert(#held_bad == 0, ("tick %d: %s"):format(w.tick, table.concat(held_bad, "; ")))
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
