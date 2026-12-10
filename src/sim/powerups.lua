-- Power-up contract constants (G5_PLAN §4.2, §5.5.3): the six kinds, their
-- order (the order of the item stream's kind draw) and their hash codes.
-- Like archetypes.lua, names and codes are contract; durations and scores
-- are tuning. Also owns the item stream's seed and the placement algorithm
-- (G5_PLAN §5.4); the effects live in src/sim/progress.lua. Pure Lua; this
-- module never draws from any RNG.

local hash = require("src.core.hash")
local units = require("src.sim.units")
local geom = require("src.sim.geom")
local terrain = require("src.sim.terrain")
local hq_mod = require("src.sim.hq")

local M = {}

local T = units.TANK
local TWO32 = 4294967296

M.KINDS = { "star", "grenade", "helmet", "clock", "shovel", "tank" }

M.INDEX = {} -- name -> 1..6
for i, name in ipairs(M.KINDS) do
  M.INDEX[name] = i
end

-- Stable integer codes for the state hash (equal to the index).
M.CODE = M.INDEX

-- Roster positions (1-based entries of the spawn order) whose enemy is a
-- carrier (DOC, G5_PLAN §5.4). A contract constant, not tuning.
M.CARRIER_ROSTER = { 4, 11, 18 }

-- A drop script (replay header `item_kinds`, --powerups) forces the kinds
-- of at most this many drops per stage (three carriers per stage).
M.MAX_FORCED = 3

-- The Star stops here (GAME_DESIGN: upgrade levels 0..3).
M.STAR_MAX = 3

-- Salt of the item stream's seed (G5_PLAN §5.4: hash(seed, 0x1E7E)).
M.ITEM_SALT = 0x1E7E

-- The seed of the item RNG stream of a world seeded with `seed`: a hash of
-- (seed, ITEM_SALT), never zero, so the stream is independent of the world
-- stream the AI and the spawner draw from.
function M.item_seed(seed)
  local v = hash.new():int(seed % TWO32):int(M.ITEM_SALT):value()
  if v == 0 then
    v = 1
  end
  return v
end

-- Test construction (documented as such): puts a power-up of `kind` with its
-- box at (x, y) on the field of a rules-2 world, replacing any existing one,
-- and returns it. It takes the next id and emits no event; gameplay creates
-- power-ups only through carrier drops (src/sim/progress.lua).
function M.place(w, kind, x, y)
  local prog = assert(w.prog, "powerups.place: a rules-2 world is required")
  assert(M.INDEX[kind], "powerups.place: unknown kind " .. tostring(kind))
  assert(
    x == math.floor(x) and y == math.floor(y) and x >= 0 and y >= 0,
    "powerups.place: integer position inside the field required"
  )
  assert(x + T <= units.FIELD and y + T <= units.FIELD, "powerups.place: box outside the field")
  prog.powerup = { id = prog.next_powerup_id, kind = kind, x = x, y = y }
  prog.next_powerup_id = prog.next_powerup_id + 1
  return prog.powerup
end

-- Tank lattice of the reachability fill: positions on the 128 u half-tile
-- grid, 25 x 25 nodes (a tank box of 256 u fits at 0 .. 3072).
local NODES = units.FIELD / units.SNAP - 1

-- A tank box may stand where no wall is: block, steel and water stop it, a
-- brick does not (it can be shot away), as in the level validator.
local WALL = {}
for code = 0, terrain.COUNT - 1 do
  WALL[code + 1] = terrain.BLOCKS_TANKS[code + 1] and terrain.DESTROY[code + 1] ~= "brick"
end

local function node_free(w, i, j)
  local x, y = i * units.SNAP, j * units.SNAP
  return not terrain.box_hits(w.cells, x, y, T, T, WALL) and not hq_mod.overlaps(w, x, y, T, T)
end

-- The nodes (1-based index j * NODES + i + 1) a player tank could reach from
-- the spawn positions of the players that are not out: a 4-neighbour fill,
-- tanks and bullets ignored. Returns a set.
function M.reachable(w)
  local seen, queue, head = {}, {}, 1
  local function push(i, j)
    if i < 0 or j < 0 or i >= NODES or j >= NODES then
      return
    end
    local key = j * NODES + i + 1
    if not seen[key] and node_free(w, i, j) then
      seen[key] = true
      queue[#queue + 1] = key
    end
  end
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and not w.prog.players[t.slot].out then
      push(math.floor(t.spawn_x / units.SNAP), math.floor(t.spawn_y / units.SNAP))
    end
  end
  while head <= #queue do
    local key = queue[head]
    head = head + 1
    local i, j = (key - 1) % NODES, math.floor((key - 1) / NODES)
    push(i, j - 1)
    push(i + 1, j)
    push(i, j + 1)
    push(i - 1, j)
  end
  return seen
end

-- The placement candidates of a drop (G5_PLAN §5.4), computed from the
-- terrain as it is now and without any RNG draw: the tiles (row-major, box
-- 256 x 256 at (256 tx, 256 ty)) whose cells hold no tank-blocking terrain,
-- that overlap neither the HQ nor an enclosure block, and whose own node is
-- reachable. Returns a list of { x, y }.
function M.candidates(w)
  local reach = M.reachable(w)
  local out = {}
  for ty = 0, units.FIELD_TILES - 1 do
    for tx = 0, units.FIELD_TILES - 1 do
      local x, y = tx * units.TILE, ty * units.TILE
      local ok = not terrain.box_hits(w.cells, x, y, units.TILE, units.TILE, terrain.BLOCKS_TANKS)
        and not hq_mod.overlaps(w, x, y, units.TILE, units.TILE)
        and reach[(2 * ty) * NODES + 2 * tx + 1] == true
      if ok then
        for _, b in ipairs(hq_mod.ENCLOSURE) do
          if
            geom.overlaps(
              x,
              y,
              units.TILE,
              units.TILE,
              b[1] * units.SNAP,
              b[2] * units.SNAP,
              units.SNAP,
              units.SNAP
            )
          then
            ok = false
            break
          end
        end
      end
      if ok then
        out[#out + 1] = { x = x, y = y }
      end
    end
  end
  return out
end

return M
