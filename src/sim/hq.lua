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
