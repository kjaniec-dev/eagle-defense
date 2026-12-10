-- World construction, state hash and invariant checks.
--
-- The world is a plain table (TECHNICAL_DESIGN §5). Entity lists are arrays
-- iterated in order: tanks are P1, P2, then dummies in creation order;
-- bullets are in spawn order.

local rng_mod = require("src.core.rng")
local events = require("src.core.events")
local hash = require("src.core.hash")
local units = require("src.sim.units")
local geom = require("src.sim.geom")
local terrain = require("src.sim.terrain")
local arena_mod = require("src.sim.arena")
local archetypes = require("src.sim.archetypes")
local stage = require("src.sim.stage")
local rules_mod = require("src.sim.rules")
local campaign_mod = require("src.sim.campaign")

local M = {}

local FACTION = { player = "player", target = "enemy", turret = "enemy" }
local FACTION_CODE = { player = 1, enemy = 2 }
local KIND_CODE = { player = 1, target = 2, turret = 3, enemy = 4 }

-- opts = {
--   arena   = built battlefield (src/sim/arena.build or src/sim/level.parse)
--             or the name of a config arena (default "g1_arena"),
--   tuning  = plain tuning values (src/sim/tuning),
--   seed    = integer (default 1),
--   player_level = 0..3, the players' initial and respawn upgrade level
--             (default: tuning.arena_player_level; G2 clarification C2),
--   players = 1 | 2, campaign battlefields only (required there): the
--             stage's player count; in 1P the P2 tank does not exist
--             (G4_PLAN §15.5),
--   rules   = 1 | 2, the rules profile (src/sim/rules.lua; default 1, the
--             frozen G4 behaviour). Campaign battlefields only: arenas
--             reject any `rules`, 1 included (G5_PLAN §4.1). An unknown
--             value is an assertion failure, never a fallback.
--   carry, item_kinds = rules 2 only, validated here (src/sim/campaign.lua):
--             the entry state of a campaign stage and the forced drop
--             kinds. `carry` and `player_level` are mutually exclusive.
-- }
-- A campaign battlefield (level.parse profile "campaign") adds the stage
-- state of src/sim/stage.lua; the roster shuffle draws from the world RNG
-- here, at creation. Arena worlds never draw from the RNG.
function M.new(opts)
  assert(type(opts) == "table" and type(opts.tuning) == "table", "world: tuning required")
  local arena = opts.arena or "g1_arena"
  if type(arena) == "string" then
    arena = arena_mod.load(arena)
  end
  local tuning = opts.tuning
  local profile, rules_err = rules_mod.resolve(opts.rules)
  assert(profile, "world: " .. tostring(rules_err))
  local level = opts.player_level
  if level == nil then
    level = tuning.arena_player_level
  end
  assert(level == math.floor(level) and level >= 0 and level <= 3, "world: player_level 0..3")
  local w = {
    tick = 0,
    rng = rng_mod.new(opts.seed or 1),
    arena_name = arena.name,
    cells = {},
    tanks = {},
    bullets = {},
    next_bullet_id = 1,
    events = events.new(),
    tuning = tuning,
    -- An initial condition like the tuning (recorded in replays, not hashed).
    player_level = level,
  }
  for i = 1, #arena.cells do
    w.cells[i] = arena.cells[i]
  end
  local campaign = arena.meta ~= nil and arena.meta.profile == "campaign"
  assert(campaign or opts.rules == nil, "world: arenas reject rules (campaign battlefields only)")
  assert(
    profile == 2 or (opts.carry == nil and opts.item_kinds == nil),
    "world: carry and item_kinds belong to rules 2"
  )
  w.rules = profile
  local entities = arena.entities
  if campaign then
    assert(opts.players == 1 or opts.players == 2, "world: players (1 or 2) required for a stage")
    entities = { arena.entities[1], opts.players == 2 and arena.entities[2] or nil }
  end
  for i, e in ipairs(entities) do
    local player = e.kind == "player"
    w.tanks[i] = {
      id = i,
      kind = e.kind,
      slot = e.slot,
      faction = FACTION[e.kind],
      x = e.x,
      y = e.y,
      facing = e.facing,
      present = true,
      level = player and level or 0,
      spawn_x = e.x,
      spawn_y = e.y,
      spawn_facing = e.facing,
      respawn_tick = nil, -- players only: tick of the scheduled respawn
      respawn_reported = false, -- respawn_blocked already emitted
      hit_pending = false, -- hit this tick; removed in the removal phase
      hits = 0, -- times hit by an opposing bullet
      -- Ice (G2 plan §7): direction of the last input move that ended on
      -- ice, and the active slide. Defaults are not hashed (§10).
      ice_dir = nil,
      slide_dir = nil,
      slide_rem = 0,
    }
  end
  if campaign then
    stage.init(w, arena, opts.players)
  end
  if profile == 2 then
    -- Rules 2 (G5_PLAN §4.3). WP1 validates the entry state only; the
    -- progression state itself arrives with WP2 (lives, score, shield) and
    -- WP3 (item stream, power-ups), behind `if w.prog then` seams.
    if opts.carry ~= nil then
      assert(opts.player_level == nil, "world: carry and player_level are mutually exclusive")
      assert(campaign_mod.check_carry(opts.carry, opts.players, tuning))
    end
    local kinds = opts.item_kinds or {}
    assert(campaign_mod.check_item_kinds(kinds))
    w.item_kinds = {} -- immutable copy (F3); hashed from WP2
    for i, k in ipairs(kinds) do
      w.item_kinds[i] = k
    end
    w.prog = {} -- WP2 seam: all rules-2 state lives here
  end
  return w
end

-- Pushes an event stamped with the current tick.
function M.emit(w, event)
  event.tick = w.tick
  w.events:push(event)
end

-- 32-bit hash of all authoritative state, as 8 hex digits. Used by golden
-- replays and determinism checks.
--
-- Extension rule (G2 plan §10, G2-D1): fields added after G1 are folded
-- after the G1 fields, each with its own tag, and only when they differ
-- from their default. Every state without them hashes exactly as in G1.
function M.hash(w)
  local h = hash.new()
  h:int(w.tick):int(w.rng:get_state()):int(w.next_bullet_id)
  h:int(#w.tanks)
  for _, t in ipairs(w.tanks) do
    h:int(t.id):int(KIND_CODE[t.kind]):int(t.x):int(t.y):int(units.DIRS[t.facing].code)
    h:bool(t.present):int(t.level):int(t.respawn_tick or -1):bool(t.respawn_reported)
    h:int(t.hits)
    if t.ice_dir then
      h:int(101):int(units.DIRS[t.ice_dir].code)
    end
    if t.slide_dir then
      h:int(102):int(units.DIRS[t.slide_dir].code):int(t.slide_rem)
    end
    if t.kind == "enemy" then
      -- G4 (C5): archetype, roster entry, hit points and AI state
      h:int(121):int(archetypes.CODE[t.archetype]):int(t.roster):int(t.hp)
      h:int(units.DIRS[t.ai_dir].code):int(t.ai_turn):int(t.ai_fire_in)
      h:bool(t.ai_blocked):bool(t.ai_fire):bool(t.dead)
    end
  end
  h:int(#w.bullets)
  for _, b in ipairs(w.bullets) do
    h:int(b.id):int(b.owner):int(FACTION_CODE[b.faction]):int(b.x):int(b.y)
    h:int(units.DIRS[b.dir].code):int(b.speed):int(b.size)
    if b.power then
      h:int(111)
    end
    if b.archetype then
      h:int(112):int(archetypes.CODE[b.archetype])
    end
  end
  local solid = 0
  for i = 1, #w.cells do
    if w.cells[i] ~= 0 then
      solid = solid + 1
      h:int(i):int(w.cells[i])
    end
  end
  h:int(solid)
  if w.mode == "campaign" then
    stage.hash(w, h)
  end
  return h:hex()
end

-- Returns a list of invariant violations (empty when the state is valid):
--   * no present tank overlaps a tank-blocking cell (block, brick, steel,
--     water), a bound or another tank (GAME_DESIGN §10, invariant 3);
--   * no tank has more active bullets than its limit;
--   * all coordinates are integers;
--   * campaign worlds: the stage invariants of src/sim/stage.lua (roster,
--     cap, HQ overlap, outcome; GAME_DESIGN §10: 6, 7, 10).
function M.violations(w)
  local out = {}
  local T, F = units.TANK, units.FIELD
  for i, t in ipairs(w.tanks) do
    if t.present then
      if t.x ~= math.floor(t.x) or t.y ~= math.floor(t.y) then
        out[#out + 1] = ("tank %d: non-integer position"):format(t.id)
      end
      if t.x < 0 or t.y < 0 or t.x + T > F or t.y + T > F then
        out[#out + 1] = ("tank %d: outside the field at %d,%d"):format(t.id, t.x, t.y)
      end
      if terrain.box_hits(w.cells, t.x, t.y, T, T, terrain.BLOCKS_TANKS) then
        out[#out + 1] = ("tank %d: overlaps a tank-blocking cell at %d,%d"):format(t.id, t.x, t.y)
      end
      for j = i + 1, #w.tanks do
        local o = w.tanks[j]
        if o.present and geom.overlaps(t.x, t.y, T, T, o.x, o.y, T, T) then
          out[#out + 1] = ("tank %d overlaps tank %d"):format(t.id, o.id)
        end
      end
    end
  end
  local active = {}
  for _, b in ipairs(w.bullets) do
    active[b.owner] = (active[b.owner] or 0) + 1
    if b.x ~= math.floor(b.x) or b.y ~= math.floor(b.y) then
      out[#out + 1] = ("bullet %d: non-integer position"):format(b.id)
    end
  end
  for _, t in ipairs(w.tanks) do
    local limit = M.bullet_limit(w, t)
    if (active[t.id] or 0) > limit then
      out[#out + 1] = ("tank %d: %d active bullets, limit %d"):format(t.id, active[t.id], limit)
    end
  end
  if w.mode == "campaign" then
    stage.violations(w, out)
  end
  return out
end

-- A copy of the cell array, for terrain_violations.
function M.copy_cells(cells)
  local out = {}
  for i = 1, #cells do
    out[i] = cells[i]
  end
  return out
end

-- Invariant 9 (G2 plan §10): terrain changes only by destruction, from a
-- destructible type (brick, steel) to empty, and never back. Compares the
-- cells with the previous tick's copy and returns the violations.
function M.terrain_violations(prev, cells)
  local out = {}
  if #prev ~= #cells then
    out[1] = ("terrain: %d cells, expected %d"):format(#cells, #prev)
    return out
  end
  for i = 1, #cells do
    local a, b = prev[i], cells[i]
    if a ~= b and not (terrain.DESTROY[a + 1] and b == terrain.EMPTY) then
      out[#out + 1] = ("terrain: cell %d changed from %s to %s"):format(
        i,
        tostring(terrain.NAME[a + 1]),
        tostring(terrain.NAME[b + 1])
      )
    end
  end
  return out
end

-- Active-bullet limit of a tank: by upgrade level for players, 1 for dummies.
function M.bullet_limit(w, t)
  if t.kind == "player" then
    return w.tuning.bullet_limit[t.level + 1]
  end
  return 1
end

return M
