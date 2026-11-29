-- Terrain composition plan (G3_PLAN §6, clarification C4). Pure Lua: no
-- `love`; it reads cell codes and returns draw operations, so every mask
-- rule is unit-tested without a GPU (tests/render/terrain_plan_spec.lua).
-- src/render/terrain_view.lua executes the operations into the terrain
-- canvas (static cache), the animated layer and the canopy canvas.
--
-- An operation draws a sub-rectangle of a terrain-atlas sprite:
--   { s = sprite, v = variant, f = frame (1-based), sx, sy, w, h, x, y }
-- with (x, y) relative to the field origin. Every operation of a cell lies
-- inside that cell's 6 x 6 rectangle, and the first one (the base) is
-- opaque and covers it completely, so redrawing a cell replaces it exactly.
--
-- Inputs: `cells` (the world's current codes, read only) and `orig` (the
-- arena's initial codes, a presentation copy taken at arena load), which
-- tells a destroyed neighbour (broken brick face) from a wall perimeter
-- that was always there (clean edge).

local terrain = require("src.sim.terrain")

local M = {}

M.N = 52 -- cells per side (3328 u / 64 u)
M.CELL = 6 -- px per cell at 24 px tiles
M.FIELD = M.N * M.CELL -- 312

local C = terrain.CODE
M.EMPTY, M.BLOCK, M.BRICK, M.STEEL = C.empty, C.block, C.brick, C.steel
M.WATER, M.FOREST, M.ICE = C.water, C.forest, C.ice

-- Presentation clock (ticks per frame); src/render/anim.lua documents the
-- tick-only rule (G3_PLAN §7.3).
M.WATER_PX = 96 -- the water tile repeats every 96 px (4 tiles)
M.WATER_TICKS = 9 -- 8 water frames: a 72-tick loop
M.FOAM_TICKS = 12 -- 4 foam frames
M.GLINT_PERIOD = 150
M.GLINT_TICKS = 5 -- 5 glint frames
M.GLINT_ONE_IN = 23 -- about one ice cell in 23 has a glint slot

M.CHIP_VARIANTS = 3
M.STEEL_VARIANTS = 4
M.BLOCK_VARIANTS = 4
M.BAND_VARIANTS = 4

local WALL = { [C.brick] = true, [C.steel] = true, [C.block] = true }
M.WALL = WALL

-- Small deterministic integer hash (cell coordinates -> [0, n)).
function M.hash(c, r, salt, n)
  local h = (c * 928371 + r * 123457 + salt * 7919 + 17) % 1000003
  h = (h * h + c * 31 + r) % 999983
  return h % n
end

-- Code at (c, r), or nil outside the field.
local function at(cells, c, r)
  if c < 0 or r < 0 or c >= M.N or r >= M.N then
    return nil
  end
  return cells[r * M.N + c + 1]
end
M.at = at

local SIDES = {
  { "n", 0, -1 },
  { "e", 1, 0 },
  { "s", 0, 1 },
  { "w", -1, 0 },
}

local function op(list, s, v, f, sx, sy, w, h, x, y)
  list[#list + 1] = { s = s, v = v, f = f, sx = sx, sy = sy, w = w, h = h, x = x, y = y }
end

-- Base surface of a cell: { sprite, variant, frame, sx, sy }.
local function base(code, c, r)
  local x, y = c * M.CELL, r * M.CELL
  if code == C.brick then
    return "brick", "classic", 1, x, y
  elseif code == C.steel then
    local k = M.hash(math.floor(c / 2), math.floor(r / 2), 3, M.STEEL_VARIANTS)
    return "steel", "plate", k + 1, (c % 2) * M.CELL, (r % 2) * M.CELL
  elseif code == C.block then
    local k = M.hash(math.floor(c / 4), math.floor(r / 4), 5, M.BLOCK_VARIANTS)
    return "block", "module", k + 1, (c % 4) * M.CELL, (r % 4) * M.CELL
  elseif code == C.water then
    return "water", "classic", 1, x % M.WATER_PX, y % M.WATER_PX
  elseif code == C.ice then
    return "ice", "classic", 1, x, y
  end
  return "ground", "classic", 1, x, y -- empty and forest (the canopy is a layer above)
end

-- Wall shadows on a ground or ice cell (walls shade right and down).
local function shadows(list, cells, c, r, surface, x, y)
  local w = WALL[at(cells, c - 1, r) or -1]
  local n = WALL[at(cells, c, r - 1) or -1]
  if w then
    op(list, "shadow", surface, 1, 0, 0, 6, 6, x, y)
  end
  if n then
    op(list, "shadow", surface, 2, 0, 0, 6, 6, x, y)
  end
  if not w and not n and WALL[at(cells, c - 1, r - 1) or -1] then
    op(list, "shadow", surface, 3, 0, 0, 6, 6, x, y)
  end
end

-- Shore overlays of a water cell; `foam` is the 1-based foam frame.
local function shore(list, cells, c, r, foam, x, y)
  local function wet(dc, dr)
    local v = at(cells, c + dc, r + dr)
    return v == nil or v == C.water -- the field edge continues the water
  end
  local n, e, s, w = wet(0, -1), wet(1, 0), wet(0, 1), wet(-1, 0)
  if not n then
    op(list, "shore", "n", foam, 0, 0, 6, 6, x, y)
  end
  if not w then
    op(list, "shore", "w", foam, 0, 0, 6, 6, x, y)
  end
  if not s then
    op(list, "shore", "s", foam, 0, 0, 6, 6, x, y)
  end
  if not e then
    op(list, "shore", "e", foam, 0, 0, 6, 6, x, y)
  end
  if n and w and not wet(-1, -1) then
    op(list, "shore", "nw", foam, 0, 0, 6, 6, x, y)
  end
  if n and e and not wet(1, -1) then
    op(list, "shore", "ne", foam, 0, 0, 6, 6, x, y)
  end
  if s and w and not wet(-1, 1) then
    op(list, "shore", "sw", foam, 0, 0, 6, 6, x, y)
  end
  if s and e and not wet(1, 1) then
    op(list, "shore", "se", foam, 0, 0, 6, 6, x, y)
  end
end

-- The 4-neighbour mask of a brick cell as two side lists: `chip` (the
-- neighbour was brick and is destroyed: broken face) and `edge` (the
-- neighbour was never brick, or is the field edge: clean wall perimeter).
function M.brick_sides(cells, orig, c, r)
  local chip, edge = {}, {}
  for _, sd in ipairs(SIDES) do
    local nc, nr = c + sd[2], r + sd[3]
    local now = at(cells, nc, nr)
    if now ~= C.brick then
      if now ~= nil and at(orig, nc, nr) == C.brick then
        chip[#chip + 1] = sd[1]
      else
        edge[#edge + 1] = sd[1]
      end
    end
  end
  return chip, edge
end

-- Static operations of cell (c, r) for the terrain cache. Water is drawn
-- at frame 1 here; the animated layer redraws it every tick.
function M.static_ops(cells, orig, c, r, list)
  list = list or {}
  local code = at(cells, c, r)
  local x, y = c * M.CELL, r * M.CELL
  local s, v, f, sx, sy = base(code, c, r)
  op(list, s, v, f, sx, sy, M.CELL, M.CELL, x, y)
  if code == C.brick then
    local chip, edge = M.brick_sides(cells, orig, c, r)
    for _, side in ipairs(edge) do
      op(list, "brick_edge", side, 1, 0, 0, 6, 6, x, y)
    end
    for _, side in ipairs(chip) do
      local k = M.hash(c, r, side:byte(), M.CHIP_VARIANTS)
      op(list, "brick_chip", side, k + 1, 0, 0, 6, 6, x, y)
    end
  elseif code == C.steel then
    for _, sd in ipairs(SIDES) do
      local nc, nr = c + sd[2], r + sd[3]
      local same_plate = math.floor(nc / 2) == math.floor(c / 2)
        and math.floor(nr / 2) == math.floor(r / 2)
      if
        not same_plate
        and at(cells, nc, nr) ~= C.steel
        and at(orig, nc, nr) == C.steel
        and at(cells, nc, nr) ~= nil
      then
        op(list, "steel_scar", sd[1], 1, 0, 0, 6, 6, x, y)
      end
    end
  elseif code == C.block then
    for _, sd in ipairs(SIDES) do
      if at(cells, c + sd[2], r + sd[3]) ~= C.block then
        op(list, "block_band", sd[1], 1, 0, 0, 6, 6, x, y)
      end
    end
  elseif code == C.water then
    shore(list, cells, c, r, 1, x, y)
  elseif code == C.ice then
    for _, sd in ipairs(SIDES) do
      local nb = at(cells, c + sd[2], r + sd[3])
      if nb ~= C.ice then
        op(list, "ice_edge", sd[1], 1, 0, 0, 6, 6, x, y)
      end
    end
    shadows(list, cells, c, r, "ice", x, y)
  elseif code == C.empty or code == C.forest then
    shadows(list, cells, c, r, "ground", x, y)
  end
  return list
end

-- Every static operation of the field, cell by cell in row order.
function M.all_static(cells, orig)
  local list = {}
  for r = 0, M.N - 1 do
    for c = 0, M.N - 1 do
      M.static_ops(cells, orig, c, r, list)
    end
  end
  return list
end

-- Animated operations for tick `tick`: water (base frame + shores with
-- lapping foam) and the sparse ice glints. Drawn every frame over the cache.
function M.animated_ops(cells, tick, list)
  list = list or {}
  local wf = math.floor(tick / M.WATER_TICKS) % 8 + 1
  local ff = math.floor(tick / M.FOAM_TICKS) % 4 + 1
  for r = 0, M.N - 1 do
    for c = 0, M.N - 1 do
      local code = cells[r * M.N + c + 1]
      if code == C.water then
        local x, y = c * M.CELL, r * M.CELL
        op(list, "water", "classic", wf, x % M.WATER_PX, y % M.WATER_PX, 6, 6, x, y)
        shore(list, cells, c, r, ff, x, y)
      elseif code == C.ice and M.hash(c, r, 7, M.GLINT_ONE_IN) == 0 then
        local slot = M.hash(c, r, 8, M.GLINT_PERIOD)
        local phase = (tick + slot) % M.GLINT_PERIOD
        local frame = math.floor(phase / M.GLINT_TICKS)
        if frame < 5 then
          local jx, jy = M.hash(c, r, 9, 2), M.hash(c, r, 10, 2)
          op(list, "glint", "classic", frame + 1, 0, 0, 5, 5, c * M.CELL + jx, r * M.CELL + jy)
        end
      end
    end
  end
  return list
end

-- Canopy operations for the forest cells: the opaque canopy texture inside
-- the cell, minus a 2 px band on every exposed side (the neighbour is not
-- forest, or the field edge), where the see-through fringe is drawn.
function M.canopy_ops(cells, list)
  list = list or {}
  for r = 0, M.N - 1 do
    for c = 0, M.N - 1 do
      if cells[r * M.N + c + 1] == C.forest then
        local x, y = c * M.CELL, r * M.CELL
        local open = {}
        for _, sd in ipairs(SIDES) do
          open[sd[1]] = at(cells, c + sd[2], r + sd[3]) ~= C.forest
        end
        local x0 = open.w and 2 or 0
        local x1 = open.e and 4 or 6
        local y0 = open.n and 2 or 0
        local y1 = open.s and 4 or 6
        op(list, "forest", "classic", 1, x + x0, y + y0, x1 - x0, y1 - y0, x + x0, y + y0)
        if open.n then
          op(list, "forest_band_n", "classic", M.hash(c, r, 11, 4) + 1, 0, 0, 6, 2, x, y)
        end
        if open.s then
          op(list, "forest_band_s", "classic", M.hash(c, r, 12, 4) + 1, 0, 0, 6, 2, x, y + 4)
        end
        if open.w then
          op(list, "forest_band_w", "classic", M.hash(c, r, 13, 4) + 1, 0, 0, 2, 6, x, y)
        end
        if open.e then
          op(list, "forest_band_e", "classic", M.hash(c, r, 14, 4) + 1, 0, 0, 2, 6, x + 4, y)
        end
      end
    end
  end
  return list
end

-- Cells to redraw after `destroyed` cells changed (C4): the full
-- 8-neighbourhood of each; with `steel` set (a steel terrain_destroyed
-- event), each cell first expands to its whole 2 x 2 plate, then to that
-- plate's neighbourhood. `into` (optional) is a set to add to. Returns the
-- set { [index] = true } (1-based indices).
function M.dirty(destroyed, steel, into)
  local set = into or {}
  for _, i in ipairs(destroyed) do
    local c, r = (i - 1) % M.N, math.floor((i - 1) / M.N)
    local c0, r0, c1, r1 = c, r, c, r
    if steel then
      c0, r0 = math.floor(c / 2) * 2, math.floor(r / 2) * 2
      c1, r1 = c0 + 1, r0 + 1
    end
    for rr = math.max(0, r0 - 1), math.min(M.N - 1, r1 + 1) do
      for cc = math.max(0, c0 - 1), math.min(M.N - 1, c1 + 1) do
        set[rr * M.N + cc + 1] = true
      end
    end
  end
  return set
end

-- Sorted list of a dirty set's indices.
function M.sorted(set)
  local out = {}
  for i in pairs(set) do
    out[#out + 1] = i
  end
  table.sort(out)
  return out
end

-- Indices whose code differs between two cell arrays (missed-event check).
function M.diff(a, b)
  local out = {}
  for i = 1, M.N * M.N do
    if a[i] ~= b[i] then
      out[#out + 1] = i
    end
  end
  return out
end

return M
