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
M.WATER_TICKS = 9 -- 8 crest life phases: a 72-tick loop
M.FOAM_TICKS = 6 -- 8 foam phases: a 48-tick loop
M.FOAM_PHASES = 8
M.FOAM_VARIANTS = 3 -- foam profiles per bank side (shore frames = 3 x 8)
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

-- Large-scale water depth at field pixel (x, y), in [0, 255] (255 = the
-- shallowest): integer value noise on two coarse lattices that never wrap
-- inside the field (R2-01). The water texture generator
-- (tools/lib/artgen/terrain.lua) shades its depth zones from it and the
-- crest field below thins out in deep zones, so both follow one map.
M.DEPTH_LATTICE = { 78, 30 }

-- Smoothstep value noise on a square lattice of `l` px, in [0, 255]. All
-- integer arithmetic (exact in doubles), so every platform and the JIT agree.
local function lattice_noise(x, y, l, salt)
  local gx, gy = math.floor(x / l), math.floor(y / l)
  local fx, fy = x - gx * l, y - gy * l
  local l2 = l * l
  local wx = math.floor(fx * fx * (3 * l - 2 * fx) / l) -- 0 .. l2
  local wy = math.floor(fy * fy * (3 * l - 2 * fy) / l)
  local a = M.hash(gx + 3, gy + 3, salt, 256)
  local b = M.hash(gx + 4, gy + 3, salt, 256)
  local c = M.hash(gx + 3, gy + 4, salt, 256)
  local d = M.hash(gx + 4, gy + 4, salt, 256)
  local top = a * (l2 - wx) + b * wx
  local bot = c * (l2 - wx) + d * wx
  return math.floor((top * (l2 - wy) + bot * wy) / (l2 * l2))
end

function M.water_depth(x, y)
  local big = lattice_noise(x, y, M.DEPTH_LATTICE[1], 31)
  local mid = lattice_noise(x, y, M.DEPTH_LATTICE[2], 32)
  return math.floor((big * 3 + mid) / 4)
end

-- Wave crests (R2-01): a field of short crests anchored at absolute
-- positions, never a repeating tile. Crest row r lies inside cell row r
-- (its two pixel rows are at y offsets 1..4), anchors run about every
-- CREST_SPACING px with a hashed jitter and a half-spacing stagger on odd
-- rows; a hash against the local depth decides whether a crest exists.
-- Each crest rises, peaks and falls over CREST_LIFE while it drifts one
-- pixel right per phase, with its own hashed phase. A water cell draws
-- the parts of the crests that overlap it, clipped to the cell, so a
-- crest is continuous across water cells and never spills onto land.
M.CREST_SPACING = 15
M.CREST_JITTER = 7
M.CREST_LEN = { 5, 6, 7, 9 } -- sprite water_crest, variants "len5" ...
M.CREST_LIFE = { 0, 1, 2, 2, 2, 1, 0, 0 } -- per phase: off, shoulder, peak
M.CREST_SPARKLE_ONE_IN = 7

-- The crest of row r, slot k: x, y, stamp index, phase; nil if none.
function M.crest(k, r)
  local ax = k * M.CREST_SPACING
    + (r % 2) * math.floor(M.CREST_SPACING / 2)
    + M.hash(k, r, 21, M.CREST_JITTER)
  local ay = r * M.CELL + 1 + M.hash(k, r, 22, 3)
  local density = 22 + math.floor(M.water_depth(ax + 4, ay) * 72 / 255)
  if M.hash(k, r, 23, 100) >= density then
    return nil
  end
  return ax, ay, M.hash(k, r, 25, #M.CREST_LEN) + 1, M.hash(k, r, 24, 8)
end

-- The crests that can overlap each cell (any phase), by 1-based cell
-- index. The crest field depends on positions only, so it is computed
-- once at load: constant data, not state (the animated layer stays a pure
-- function of the cells and the tick).
local CELL_CRESTS = {}
do
  local reach = M.CREST_LEN[#M.CREST_LEN] + M.CREST_JITTER + 8
  local half = math.floor(M.CREST_SPACING / 2)
  for r = 0, M.N - 1 do
    local row = {}
    for c = 0, M.N - 1 do
      local x = c * M.CELL
      local here = {}
      local k0 = math.floor((x - reach - half) / M.CREST_SPACING)
      for k = k0, math.floor((x + 5) / M.CREST_SPACING) do
        local cr = row[k]
        if cr == nil then
          local ax, ay, stamp, phase = M.crest(k, r)
          cr = false
          if ax then
            local sparkle = {}
            for ph = 0, 7 do
              sparkle[ph] = M.hash(k * 8 + ph, r, 26, M.CREST_SPARKLE_ONE_IN) == 0
            end
            local len = M.CREST_LEN[stamp]
            cr = { ax = ax, ay = ay, len = len, v = "len" .. len, phase = phase, sparkle = sparkle }
          end
          row[k] = cr
        end
        -- keep only crests that reach this cell in some visible phase
        if cr and cr.ax + 1 < x + M.CELL and cr.ax + 5 + cr.len > x then
          here[#here + 1] = cr
        end
      end
      CELL_CRESTS[r * M.N + c + 1] = here
    end
  end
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
local function base(code, c, r, variant)
  local x, y = c * M.CELL, r * M.CELL
  if code == C.brick then
    return "brick", variant, 1, x, y
  elseif code == C.steel then
    local k = M.hash(math.floor(c / 2), math.floor(r / 2), 3, M.STEEL_VARIANTS)
    return "steel", "plate", k + 1, (c % 2) * M.CELL, (r % 2) * M.CELL
  elseif code == C.block then
    local k = M.hash(math.floor(c / 4), math.floor(r / 4), 5, M.BLOCK_VARIANTS)
    return "block", "module", k + 1, (c % 4) * M.CELL, (r % 4) * M.CELL
  elseif code == C.water then
    return "water", variant, 1, x, y -- field-sized: no tile repeat
  elseif code == C.ice then
    return "ice", variant, 1, x, y
  end
  return "ground", variant, 1, x, y -- empty and forest (the canopy is a layer above)
end

local function exposed(cells, c, r)
  for i = 0, 1 do
    if
      at(cells, c + i, r - 1) == C.empty
      or at(cells, c + i, r + 2) == C.empty
      or at(cells, c - 1, r + i) == C.empty
      or at(cells, c + 2, r + i) == C.empty
    then
      return true
    end
  end
  return false
end

-- V4. Use complete aligned plates, or exterior brick for braziers.
-- A stable hash ranks candidates before enforcing Euclidean separation.
function M.fixtures(cells, rule)
  local sites = {}
  for r = 0, M.N - 2, 2 do
    for c = 0, M.N - 2, 2 do
      local material = at(cells, c, r)
      if
        (material == C.steel or (rule.brick and material == C.brick))
        and at(cells, c + 1, r) == material
        and at(cells, c, r + 1) == material
        and at(cells, c + 1, r + 1) == material
        and (material == C.steel or exposed(cells, c, r))
      then
        sites[#sites + 1] = {
          x = c * M.CELL + 3,
          y = r * M.CELL + 3,
          rank = M.hash(c, r, 47, 999983),
          index = r * M.N + c + 1,
        }
      end
    end
  end
  table.sort(sites, function(a, b)
    return a.rank < b.rank or (a.rank == b.rank and a.index < b.index)
  end)
  local picked, spacing2 = {}, rule.spacing * rule.spacing
  for _, site in ipairs(sites) do
    local clear = true
    for _, prior in ipairs(picked) do
      local dx, dy = site.x - prior.x, site.y - prior.y
      if dx * dx + dy * dy < spacing2 then
        clear = false
        break
      end
    end
    if clear then
      picked[#picked + 1] = site
      if #picked == rule.cap then
        break
      end
    end
  end
  return picked
end

function M.fixture_frame(rule, tick, flash)
  if rule and rule.frame_ticks and flash ~= "off" then
    return math.floor(tick / rule.frame_ticks) % 3 + 1
  end
  return 1
end

function M.fixture_ops(list, sites, sprite, variant, frame)
  for _, site in ipairs(sites) do
    op(list, sprite, variant, frame or 1, 0, 0, 6, 6, site.x, site.y)
  end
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

-- Shore foam frame (1-based) of water cell (c, r) at foam phase `phase`:
-- one of FOAM_VARIANTS foam profiles per cell, and a per-cell phase offset
-- that advances one step per cell along the bank (the foam runs along the
-- shore as a wave) plus a hashed jitter, so neighbouring banks never lap
-- in lockstep (R2-01).
function M.foam_frame(c, r, phase)
  local k = M.hash(c, r, 16, M.FOAM_VARIANTS)
  local off = c + r + M.hash(c, r, 15, 3)
  return k * M.FOAM_PHASES + (phase + off) % M.FOAM_PHASES + 1
end

-- The clipped crest parts over water cell (c, r) at crest frame `wf`.
local function crests(list, c, r, wf, x)
  for _, cr in ipairs(CELL_CRESTS[r * M.N + c + 1]) do
    local ph = (wf - 1 + cr.phase) % 8
    local life = M.CREST_LIFE[ph + 1]
    if life > 0 then
      local cx = cr.ax + ph
      local lo, hi = math.max(cx, x), math.min(cx + cr.len, x + M.CELL)
      if lo < hi then
        local f = (life == 2 and cr.sparkle[ph]) and 3 or life
        op(list, "water_crest", cr.v, f, lo - cx, 0, hi - lo, 2, lo, cr.ay)
      end
    end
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
function M.static_ops(cells, orig, c, r, list, variant)
  list = list or {}
  local code = at(cells, c, r)
  local x, y = c * M.CELL, r * M.CELL
  local s, v, f, sx, sy = base(code, c, r, variant or "classic")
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
function M.all_static(cells, orig, variant)
  local list = {}
  for r = 0, M.N - 1 do
    for c = 0, M.N - 1 do
      M.static_ops(cells, orig, c, r, list, variant)
    end
  end
  return list
end

-- A water cell with land on its south or east side: its lapping foam
-- replaces the crests there (a crest over the foam rows would make the
-- bank a bright, mid-tone patch, C1 readability).
local function foam_bank(cells, c, r)
  local s, e = at(cells, c, r + 1), at(cells, c + 1, r)
  return (s ~= nil and s ~= C.water) or (e ~= nil and e ~= C.water)
end

-- Animated operations for tick `tick`: water (the depth base, the crest
-- parts over the cell and the shores with lapping foam) and the sparse ice
-- glints. Drawn every frame over the cache.
local function glint_site(cells, c, r, variant)
  if variant ~= "winter" then
    return M.hash(c, r, 7, M.GLINT_ONE_IN) == 0
  end
  -- One candidate in a complete, aligned 2×2 group of ice, with staggered
  -- placement. Even small or discontinuous ice fields respect the cap.
  local x, y = c - c % 2, r - r % 2
  return M.hash(x, y, 7, 4) == (r % 2) * 2 + c % 2
    and at(cells, x, y) == C.ice
    and at(cells, x + 1, y) == C.ice
    and at(cells, x, y + 1) == C.ice
    and at(cells, x + 1, y + 1) == C.ice
end

function M.animated_ops(cells, tick, list, variant)
  variant = variant or "classic"
  list = list or {}
  local wf = math.floor(tick / M.WATER_TICKS) % 8 + 1
  local fp = math.floor(tick / M.FOAM_TICKS) % M.FOAM_PHASES
  for r = 0, M.N - 1 do
    for c = 0, M.N - 1 do
      local code = cells[r * M.N + c + 1]
      if code == C.water then
        local x, y = c * M.CELL, r * M.CELL
        op(list, "water", variant, 1, x, y, 6, 6, x, y)
        if not foam_bank(cells, c, r) then
          crests(list, c, r, wf, x)
        end
        shore(list, cells, c, r, M.foam_frame(c, r, fp), x, y)
      elseif code == C.ice and glint_site(cells, c, r, variant) then
        local slot = M.hash(c, r, 8, M.GLINT_PERIOD)
        local phase = (tick + slot) % M.GLINT_PERIOD
        local frame = math.floor(phase / M.GLINT_TICKS)
        if frame < 5 then
          local jx, jy = M.hash(c, r, 9, 2), M.hash(c, r, 10, 2)
          op(list, "glint", variant, frame + 1, 0, 0, 5, 5, c * M.CELL + jx, r * M.CELL + jy)
        end
      end
    end
  end
  return list
end

-- Canopy operations for the forest cells: the opaque canopy texture inside
-- the cell, minus a 2 px band on every exposed side (the neighbour is not
-- forest, or the field edge), where the see-through fringe is drawn.
function M.canopy_ops(cells, list, variant)
  variant = variant or "classic"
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
        op(list, "forest", variant, 1, x + x0, y + y0, x1 - x0, y1 - y0, x + x0, y + y0)
        if open.n then
          op(list, "forest_band_n", variant, M.hash(c, r, 11, 4) + 1, 0, 0, 6, 2, x, y)
        end
        if open.s then
          op(list, "forest_band_s", variant, M.hash(c, r, 12, 4) + 1, 0, 0, 6, 2, x, y + 4)
        end
        if open.w then
          op(list, "forest_band_w", variant, M.hash(c, r, 13, 4) + 1, 0, 0, 2, 6, x, y)
        end
        if open.e then
          op(list, "forest_band_e", variant, M.hash(c, r, 14, 4) + 1, 0, 0, 2, 6, x + 4, y)
        end
      end
    end
  end
  return list
end

-- The HQ enclosure blocks (G5_PLAN §5.6.1): half-tile (column, row) of the
-- eight 2 x 2-cell blocks, in the sim's list order. A render-side copy
-- (src/sim/hq.lua is a sim mutator module that presentation may not
-- require, tools/lib/render_purity.lua); tests/render/terrain_plan_spec
-- asserts it equals hq.ENCLOSURE.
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

-- The four 1-based cell indices of enclosure block `i` (ascending).
function M.block_cells(i)
  local b = M.ENCLOSURE[i]
  local c0, r0 = b[1] * 2, b[2] * 2
  return {
    r0 * M.N + c0 + 1,
    r0 * M.N + c0 + 2,
    (r0 + 1) * M.N + c0 + 1,
    (r0 + 1) * M.N + c0 + 2,
  }
end

-- Shovel warning overlay operations (G5 F4): the BRICK look over the cells
-- of every enclosure block whose state is `steel` AND that are steel in the
-- authoritative `cells` right now, cell by cell. It never covers a gap (an
-- empty cell, a steel block shot open) or a pending block (`wait_steel`,
-- `wait_brick`): those cells are not solid steel, so painting a wall over
-- them would lie about where a tank can drive. `blocks` is
-- prog.shovel.blocks (read only).
function M.warning_ops(cells, blocks, list, variant)
  variant = variant or "classic"
  list = list or {}
  for i = 1, #M.ENCLOSURE do
    if blocks[i] == "steel" then
      for _, idx in ipairs(M.block_cells(i)) do
        if cells[idx] == C.steel then
          local c, r = (idx - 1) % M.N, math.floor((idx - 1) / M.N)
          local x, y = c * M.CELL, r * M.CELL
          op(list, "brick", variant, 1, x, y, M.CELL, M.CELL, x, y)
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
