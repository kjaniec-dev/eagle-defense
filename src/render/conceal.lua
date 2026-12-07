-- Forest concealment for presentation (G3_PLAN §7.2, clarification C3).
-- Pure Lua: classifies a pixel box (field pixels) against the forest cells
-- of the world, read only:
--   "hidden"   every 6 x 6 cell the box overlaps is forest canopy
--   "partial"  some are
--   "visible"  none are (cells outside the field count as open)
-- The canopy covers exactly the forest cells, so a source drawn below the
-- canopy whenever it is not "visible" can never put a pixel over a canopy
-- pixel: no hidden tank or bullet is revealed by a flash, trail, particle
-- or smoke (src/render/fx.lua re-classifies every particle every tick at its
-- own position, never frozen at spawn time). No visibility gameplay: this
-- is presentation only (G2-D5).

local terrain = require("src.sim.terrain")

local M = {}

M.N = 52
M.CELL = 6
local FOREST = terrain.CODE.forest

function M.classify(cells, x, y, w, h)
  local c0, r0 = math.floor(x / M.CELL), math.floor(y / M.CELL)
  local c1, r1 = math.floor((x + w - 1) / M.CELL), math.floor((y + h - 1) / M.CELL)
  local total, forest = 0, 0
  for r = r0, r1 do
    for c = c0, c1 do
      total = total + 1
      if c >= 0 and r >= 0 and c < M.N and r < M.N and cells[r * M.N + c + 1] == FOREST then
        forest = forest + 1
      end
    end
  end
  if forest == 0 then
    return "visible"
  elseif forest == total then
    return "hidden"
  end
  return "partial"
end

return M
