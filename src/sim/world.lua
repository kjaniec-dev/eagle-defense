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
local progress = require("src.sim.progress")
local hq_mod = require("src.sim.hq")
local stun_mod = require("src.sim.stun")

local M = {}

local FACTION = { player = "player", target = "enemy", turret = "enemy" }
local FACTION_CODE = { player = 1, enemy = 2 }
local KIND_CODE = { player = 1, target = 2, turret = 3, enemy = 4 }

-- The 32 HQ-enclosure cells (hq.ENCLOSURE): the only cells terrain invariant
-- 9 lets the Shovel convert.
local ENCLOSURE_SET = {}
for _, c in ipairs(hq_mod.enclosure_cells()) do
  ENCLOSURE_SET[c] = true
end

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
--   rules   = 1 | 2 | 3, the rules profile (src/sim/rules.lua; default 1, the
--             frozen G4 behaviour; 3 adds the G6 friendly-fire stun). Campaign battlefields only:
--             arenas
--             reject any `rules`, 1 included (G5_PLAN §4.1). An unknown
--             value is an assertion failure, never a fallback.
--   carry, item_kinds = rules 2 and 3, validated here (src/sim/campaign.lua):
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
  local progressive = rules_mod.has_progression(profile)
  assert(
    progressive or (opts.carry == nil and opts.item_kinds == nil),
    "world: carry and item_kinds belong to rules 2 and later"
  )
  w.rules = profile
  local entities = arena.entities
  if campaign then
    assert(opts.players == 1 or opts.players == 2, "world: players (1 or 2) required for a stage")
    entities = { arena.entities[1], opts.players == 2 and arena.entities[2] or nil }
  end
  local prog
  if progressive then
    -- Rules 2 and later (G5_PLAN §4.3): the progression state is built before the
    -- tanks, so a player that is out in the carry gets no tank.
    if opts.carry ~= nil then
      assert(opts.player_level == nil, "world: carry and player_level are mutually exclusive")
      assert(campaign_mod.check_carry(opts.carry, opts.players, tuning))
    end
    local kinds = opts.item_kinds
    if kinds == nil then
      kinds = {}
    end
    assert(campaign_mod.check_item_kinds(kinds)) -- as given: `false` is not "none"
    w.item_kinds = {} -- immutable copy (F3), hashed
    for i, k in ipairs(kinds) do
      w.item_kinds[i] = k
    end
    prog = progress.init(w, {
      players = opts.players,
      carry = opts.carry,
      seed = opts.seed or 1,
    })
  end
  for i, e in ipairs(entities) do
    local player = e.kind == "player"
    local entry = player and prog and prog.players[e.slot] or nil
    if not (entry and entry.out) then
      local start_level = level
      if entry and opts.carry then
        start_level = opts.carry[e.slot].level
      end
      w.tanks[#w.tanks + 1] = {
        -- rules 2 skips out players, so a player's id is its slot (G4_PLAN
        -- §15.5); everything else keeps the entity position as its id
        id = entry and e.slot or i,
        kind = e.kind,
        slot = e.slot,
        faction = FACTION[e.kind],
        x = e.x,
        y = e.y,
        facing = e.facing,
        present = true,
        level = player and start_level or 0,
        -- G5: spawn shield ticks left (players; every participating player
        -- starts a rules-2 stage shielded, G5_PLAN §5.2)
        shield = entry and tuning.spawn_shield_ticks or 0,
        spawn_x = e.x,
        spawn_y = e.y,
        spawn_facing = e.facing,
        respawn_tick = nil, -- players only: tick of the scheduled respawn
        respawn_reported = false, -- respawn_blocked already emitted
        hit_pending = false, -- hit this tick; removed in the removal phase
        hits = 0, -- times hit by an opposing bullet
        -- G6 (rules 3, players only; src/sim/stun.lua): stun ticks left and
        -- the pending mark of this tick's friendly hit. Hashed only under
        -- rules 3 and only when stun > 0.
        stun = 0,
        stun_pending = false,
        -- Ice (G2 plan §7): direction of the last input move that ended on
        -- ice, and the active slide. Defaults are not hashed (§10).
        ice_dir = nil,
        slide_dir = nil,
        slide_rem = 0,
      }
    end
  end
  if campaign then
    stage.init(w, arena, opts.players)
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
    if w.prog and t.shield and t.shield > 0 then
      h:int(141):int(t.shield) -- G5: spawn or Helmet shield ticks left
    end
    if t.stun and t.stun > 0 and rules_mod.has_stun(w.rules) then
      h:int(142):int(t.stun) -- G6 (rules 3): friendly-fire stun ticks left
    end
    if t.kind == "enemy" then
      -- G4 (C5): archetype, roster entry, hit points and AI state
      h:int(121):int(archetypes.CODE[t.archetype]):int(t.roster):int(t.hp)
      h:int(units.DIRS[t.ai_dir].code):int(t.ai_turn):int(t.ai_fire_in)
      h:bool(t.ai_blocked):bool(t.ai_fire):bool(t.dead)
      if w.prog and t.carrier then
        h:int(131) -- G5: power-up carrier
      end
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
  if w.prog then
    progress.hash(w, h)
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
  if w.prog then
    -- Rules 2 (G5_PLAN §5.9, F1): the limit is validated at the moment of
    -- firing, never against the level now (a player may fire at level 3
    -- and be reset to level 0 later in the same tick). Every bullet records
    -- the `cap` of the tank that fired it, and a slot's count only rises
    -- through a firing, so the live count never exceeds the cap of the
    -- slot's newest live bullet; surplus bullets only drain.
    local newest, owners = {}, {}
    for _, b in ipairs(w.bullets) do
      if b.alive ~= false then
        if not newest[b.owner] then
          owners[#owners + 1] = b.owner
        end
        newest[b.owner] = b
      end
    end
    for _, owner in ipairs(owners) do
      local b = newest[owner]
      if b.cap and active[owner] > b.cap then
        out[#out + 1] = ("tank %d: %d active bullets, cap %d of its newest bullet"):format(
          owner,
          active[owner],
          b.cap
        )
      end
    end
  else
    for _, t in ipairs(w.tanks) do
      local limit = M.bullet_limit(w, t)
      if (active[t.id] or 0) > limit then
        out[#out + 1] = ("tank %d: %d active bullets, limit %d"):format(t.id, active[t.id], limit)
      end
    end
  end
  if w.mode == "campaign" then
    stage.violations(w, out)
  end
  if w.prog then
    progress.violations(w, out)
    stun_mod.violations(w, out) -- invariant 14a (rules 3 bounds; none otherwise)
  end
  return out
end

-- Live bullets per owner (invariant 4b, G5_PLAN §5.9): a count table and
-- the owners in first-bullet order.
function M.bullet_counts(w)
  local n, owners = {}, {}
  for _, b in ipairs(w.bullets) do
    if b.alive ~= false then
      if not n[b.owner] then
        owners[#owners + 1] = b.owner
      end
      n[b.owner] = (n[b.owner] or 0) + 1
    end
  end
  return n, owners
end

-- Invariant 4b (rules 2, F1): across a tick, an owner's live bullet count
-- rises only through firings (`shot` events of that tank in the tick's
-- events); with no shot it never rises, an over-limit count only drains.
-- `before` is M.bullet_counts at the start of the tick.
function M.bullet_rise_violations(w, before, tick_events)
  local out = {}
  local shots = {}
  for _, e in ipairs(tick_events) do
    if e.type == "shot" then
      shots[e.tank] = (shots[e.tank] or 0) + 1
    end
  end
  local counts, owners = M.bullet_counts(w)
  for _, owner in ipairs(owners) do
    local now = counts[owner]
    if now > (before[owner] or 0) + (shots[owner] or 0) then
      out[#out + 1] = ("tank %d: active bullets rose from %d to %d with %d shots"):format(
        owner,
        before[owner] or 0,
        now,
        shots[owner] or 0
      )
    end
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

-- Invariant 9 (G2 plan §10; amended by G5_PLAN §5.6.9): terrain changes only
-- by destruction, from a destructible type (brick, steel) to empty, and
-- never back, with one exception: a cell of the HQ enclosure (hq.ENCLOSURE)
-- may become steel or brick when that tick's events (`tick_events`) include a
-- `terrain_changed` listing the cell (the Shovel, src/sim/shovel.lua).
-- Compares the cells with the previous tick's copy and returns the
-- violations. Without `tick_events` (or without a terrain_changed in them, as in
-- every arena and rules-1 world) the invariant is exactly the G2 text.
function M.terrain_violations(prev, cells, tick_events)
  local out = {}
  if #prev ~= #cells then
    out[1] = ("terrain: %d cells, expected %d"):format(#cells, #prev)
    return out
  end
  local announced
  for i = 1, #cells do
    local a, b = prev[i], cells[i]
    if a ~= b and not (terrain.DESTROY[a + 1] and b == terrain.EMPTY) then
      if announced == nil then
        announced = {}
        for _, e in ipairs(tick_events or {}) do
          if e.type == "terrain_changed" then
            for _, c in ipairs(e.cells) do
              announced[c] = true
            end
          end
        end
      end
      local legal = ENCLOSURE_SET[i]
        and (b == terrain.CODE.steel or b == terrain.CODE.brick)
        and announced[i]
      if not legal then
        out[#out + 1] = ("terrain: cell %d changed from %s to %s"):format(
          i,
          tostring(terrain.NAME[a + 1]),
          tostring(terrain.NAME[b + 1])
        )
      end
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
