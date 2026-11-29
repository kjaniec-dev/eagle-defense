-- Presentation state of one arena load (G3_PLAN §7.3, clarification C8):
-- the derived renderer caches and effect state, kept in presentation
-- state, never on the world table. Pure Lua: `update` runs once per
-- simulated tick from the arena state with that tick's drained events and
-- reads the world; `src/render/arena_view.lua` draws it.
--
--   fx       particles, decals, dummy hit flashes, blocked-respawn markers
--   anim     per-tank track phase (src/render/anim.lua)
--   terrain  the terrain view's dirty set and drawn-codes copy (the GPU
--            canvases are created lazily on the first draw)
--   stats    per-player HUD counters from events (shots, dummy hits, cells)
--   terrain_at_load  terrain type name -> cell count of the arena as loaded
--            (the HUD derives the environment label from it, R2-06; taken
--            once, so destruction never changes the label)

local fx = require("src.render.fx")
local anim = require("src.render.anim")
local terrain_view = require("src.render.terrain_view")
local terrain = require("src.sim.terrain")

local M = {}

-- Terrain type name -> number of cells of that type (read only).
function M.terrain_census(cells)
  local census = {}
  for i = 1, #cells do
    local t = terrain.TYPES[cells[i]]
    local name = t and t.name or "unknown"
    census[name] = (census[name] or 0) + 1
  end
  return census
end

-- opts: { seed, flash = "full" | "reduced", fault_no_recovery }
function M.new(world, opts)
  opts = opts or {}
  local p = {
    fx = fx.new(opts.seed or 1, { flash = opts.flash }),
    anim = anim.new(),
    terrain = terrain_view.new(world.cells, { fault_no_recovery = opts.fault_no_recovery }),
    stats = {},
    terrain_at_load = M.terrain_census(world.cells),
    owner = {}, -- bullet id -> firing tank id, for the tick's attribution
    tick = world.tick,
  }
  for _, t in ipairs(world.tanks) do
    p.stats[t.id] = { shots = 0, hits = 0, cells = 0 }
  end
  anim.update(p.anim, world)
  return p
end

-- One presentation tick. `events` and `world` are read only.
function M.update(p, events, world)
  local stats, owner = p.stats, p.owner
  for _, e in ipairs(events) do
    if e.type == "shot" then
      owner[e.bullet] = e.tank
      if stats[e.tank] then
        stats[e.tank].shots = stats[e.tank].shots + 1
      end
    elseif e.type == "tank_hit" and not e.friendly then
      local target = world.tanks[e.tank]
      local by = stats[e.by]
      if by and target and target.kind ~= "player" then
        by.hits = by.hits + 1
      end
    elseif e.type == "terrain_destroyed" then
      local by = stats[owner[e.bullet] or 0]
      if by then
        by.cells = by.cells + #e.cells
      end
    end
    terrain_view.on_event(p.terrain, e)
  end
  -- a bullet's events all arrive on its last tick; forget finished bullets
  for _, e in ipairs(events) do
    if e.type == "bullet_hit_solid" or e.type == "tank_hit" then
      owner[e.bullet] = nil
    elseif e.type == "bullet_cancel" then
      owner[e.a], owner[e.b] = nil, nil
    end
  end
  fx.update(p.fx, events, world)
  anim.update(p.anim, world)
  p.tick = world.tick
end

return M
