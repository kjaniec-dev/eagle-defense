-- Cell classification by palette signature (G3_PLAN §6 "Proof", §13.3;
-- clarification C4). Pure Lua. The terrain art keeps each terrain type in
-- its own palette group (tools/lib/artgen/terrain.lua), so the colours of
-- a 6 x 6 cell of the classification frame (terrain cache + animated layer
-- + canopy, no entities, decals, shadows, particles or lights) name its
-- terrain: the group owning the most pixels wins; shared colours (void,
-- ink, white) count for nobody. src/app/render_check.lua compares the
-- result with w.cells in the real app.

local terrain = require("src.sim.terrain")

local M = {}

local C = terrain.CODE

M.GROUPS = {
  [C.empty] = { "asph1", "asph2", "asph3", "asph4" },
  [C.brick] = { "brick1", "brick2", "brick3", "brick4", "brick5" },
  [C.steel] = { "metal3", "metal4", "metal5", "steel5" },
  [C.block] = { "steel1", "steel2", "steel3", "orange" },
  [C.water] = { "water1", "water2", "water3", "water4", "water5" },
  [C.ice] = { "ice2", "ice3", "steel4", "foam" },
  [C.forest] = { "leaf1", "leaf2", "leaf3", "leaf4", "leaf5" },
}

-- "r,g,b" (0..255) -> terrain code, from a palette (src/render/palette).
function M.owner_map(pal, groups)
  local map = {}
  for code, names in pairs(groups or M.GROUPS) do
    for _, name in ipairs(names) do
      local c = assert(pal.rgb[name], "terrain_class: unknown colour " .. name)
      map[c[1] .. "," .. c[2] .. "," .. c[3]] = code
    end
  end
  return map
end

-- Classifies cell (c, r) of a field image. `px(x, y)` returns r, g, b in
-- 0..255 for field pixel (x, y). Returns the code, or nil when no group
-- owns a strict majority of the owned pixels.
function M.classify(map, px, c, r, cell)
  cell = cell or 6
  local counts = {}
  for y = r * cell, r * cell + cell - 1 do
    for x = c * cell, c * cell + cell - 1 do
      local R, G, B = px(x, y)
      local code = map[R .. "," .. G .. "," .. B]
      if code then
        counts[code] = (counts[code] or 0) + 1
      end
    end
  end
  local best, n, tie = nil, 0, false
  for code, k in pairs(counts) do
    if k > n then
      best, n, tie = code, k, false
    elseif k == n then
      tie = true
    end
  end
  if tie then
    return nil
  end
  return best
end

-- Compares a whole field with `cells`. Returns a list of mismatches
-- { index, want, got }.
function M.compare(map, px, cells, n)
  n = n or 52
  local bad = {}
  for r = 0, n - 1 do
    for c = 0, n - 1 do
      local i = r * n + c + 1
      local got = M.classify(map, px, c, r)
      if got ~= cells[i] then
        bad[#bad + 1] = { i, cells[i], got }
      end
    end
  end
  return bad
end

return M
