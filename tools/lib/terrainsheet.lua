-- CPU composition of terrain scenes from the built terrain atlas (G3 R2
-- review material). Pure Lua: it executes the same operation lists as the
-- runtime (src/render/terrain_plan.lua) onto palette-indexed grids, so the
-- review sheets show exactly the plan the game draws. tools/build_sprites
-- --terrain renders them to PNG.

local plan = require("src.render.terrain_plan")
local spritec = require("tools.lib.spritec")

local M = {}

-- name/variant/frame(1-based) -> grid of the terrain atlas images.
local function index(out)
  local idx = {}
  for _, im in ipairs(out.atlases.terrain.images) do
    idx[im.name .. "/" .. im.variant .. "/" .. (im.frame + 1)] = im.grid
  end
  return idx
end
M.index = index

-- Executes operations onto `g` at offset (ox, oy); transparent texels skip.
function M.run(idx, ops, g, ox, oy)
  for _, o in ipairs(ops) do
    local src = idx[o.s .. "/" .. o.v .. "/" .. o.f]
    assert(src, "terrainsheet: no image " .. o.s .. "/" .. o.v .. "/" .. o.f)
    for y = 0, o.h - 1 do
      for x = 0, o.w - 1 do
        local v = src.px[(o.sy + y) * src.w + o.sx + x + 1]
        if v ~= 0 then
          local dx, dy = ox + o.x + x, oy + o.y + y
          if dx >= 0 and dy >= 0 and dx < g.w and dy < g.h then
            g.px[dy * g.w + dx + 1] = v
          end
        end
      end
    end
  end
end

-- The classification frame of a field (C4): terrain cache + animated layer
-- at `tick` + canopy. Returns a 312 x 312 grid.
function M.field(out, cells, orig, tick, opts)
  opts = opts or {}
  local idx = index(out)
  local g = spritec.new_grid(plan.FIELD, plan.FIELD, 0)
  M.run(idx, plan.all_static(cells, orig), g, 0, 0)
  M.run(idx, plan.animated_ops(cells, tick or 0), g, 0, 0)
  if opts.canopy ~= false then
    M.run(idx, plan.canopy_ops(cells), g, 0, 0)
  end
  return g
end

return M
