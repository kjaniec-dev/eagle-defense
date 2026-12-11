-- The HQ (G4_PLAN §15.3, decision G4-D6, clarification C2; TECHNICAL_DESIGN
-- §6). Pure Lua.
--
-- w.hq = { x, y, alive, by, by_kind, by_slot, by_archetype, bullet,
-- destroyed_tick } exists in campaign worlds only (nil in arenas). The HQ
-- is a 256 x 256 u box, not a cell: it blocks tanks (src/sim/move.lua) and
-- bullets, alive or destroyed. A bullet reaches the HQ step only after
-- bounds and terrain (src/sim/destruction.lua): a bullet that overlaps a
-- bullet-blocking cell is a terrain hit even if it also overlaps the HQ, so
-- an enclosure brick always protects it. HQ hits apply in resolution order;
-- the first that meets the intact HQ destroys it and is the attribution, so
-- hq_destroyed is emitted once.

local units = require("src.sim.units")
local geom = require("src.sim.geom")

local M = {}

local T = units.TANK
M.SIZE = T

-- The HQ enclosure (G5_PLAN §5.6.1): the single source, identical in every
-- campaign stage (level.lua requires it brick at load and re-exports it as
-- HQ_ENCLOSURE; the shovel converts exactly these blocks). Eight half-tile
-- blocks, (column, row) 0-based, in list order. Each block is 2 x 2 cells,
-- the box 128 x 128 u at (128 c, 128 r); together 32 cells around the HQ
-- box (half-tile (12, 24), cells x 24-27, y 48-51).
M.ENCLOSURE = {
  { 11, 23 },
  { 12, 23 },
  { 13, 23 },
  { 14, 23 },
  { 11, 24 },
  { 14, 24 },
  { 11, 25 },
  { 14, 25 },
}

-- Cells per half-tile block side.
local BLOCK_CELLS = math.floor(units.SNAP / units.CELL)

-- The 32 enclosure cells as 1-based row-major indices into a cell array
-- (index = row * units.CELLS + column + 1), in ascending order.
function M.enclosure_cells()
  local n = units.CELLS
  local out = {}
  for _, b in ipairs(M.ENCLOSURE) do
    for dr = 0, BLOCK_CELLS - 1 do
      for dc = 0, BLOCK_CELLS - 1 do
        out[#out + 1] = (b[2] * BLOCK_CELLS + dr) * n + b[1] * BLOCK_CELLS + dc + 1
      end
    end
  end
  table.sort(out)
  return out
end

-- True when the box overlaps the HQ of world w (false without an HQ).
function M.overlaps(w, x, y, bw, bh)
  local hq = w.hq
  return hq ~= nil and geom.overlaps(x, y, bw, bh, hq.x, hq.y, T, T)
end

-- Attribution of a bullet's shooter, from the bullet alone (the shooter may
-- have left the tank list): kind, and the player slot or enemy archetype.
-- Player tank ids are their slots (G4_PLAN §15.5).
function M.attribution(b)
  if b.faction == "player" then
    return "player", b.owner, nil
  end
  return "enemy", nil, b.archetype
end

local function center(b)
  local half = math.floor(b.size / 2)
  return b.x + half, b.y + half
end

-- Resolves bullet b against the HQ (after bounds and terrain did not
-- consume it). Returns true when the bullet is consumed.
function M.resolve(w, b, at_spawn, emit)
  if not M.overlaps(w, b.x, b.y, b.size, b.size) then
    return false
  end
  b.alive = false
  local hq = w.hq
  local destroys = hq.alive
  local cx, cy = center(b)
  emit(w, {
    type = "bullet_hit_hq",
    bullet = b.id,
    by = b.owner,
    x = cx,
    y = cy,
    at_spawn = at_spawn,
    destroyed = destroys,
  })
  if destroys then
    local kind, slot, archetype = M.attribution(b)
    hq.alive = false
    hq.by, hq.by_kind, hq.by_slot, hq.by_archetype = b.owner, kind, slot, archetype
    hq.bullet = b.id
    hq.destroyed_tick = w.tick
    emit(w, {
      type = "hq_destroyed",
      x = hq.x,
      y = hq.y,
      by = b.owner,
      by_kind = kind,
      by_slot = slot,
      by_archetype = archetype,
      bullet = b.id,
    })
  end
  return true
end

return M
