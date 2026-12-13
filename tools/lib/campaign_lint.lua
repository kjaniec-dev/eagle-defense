-- Campaign content rules (G7_PLAN §2.3, G7_CAMPAIGN §E.1, clarification F1).
-- They sit on top of the authoritative loader (src/sim/level.lua: dimensions,
-- markers, HQ enclosure, reachability, V-S), which they do not change.
--
--   * every campaign stage: canonical placement (L1), environment equals
--     chapter, each player spawn reaches each enemy spawn with brick passable,
--     and unique names (check_names);
--   * stages 03-50: the creative lint L2-L9. Stages 01 and 02 are frozen byte
--     for byte, so their findings are reported as warnings, never errors.
--
-- L7 and L8 compare with the design data (tools/lib/campaign_design.lua).
-- Coordinates are half-tiles (column, row), 0-based, as in the level files.

local serialize = require("src.core.serialize")
local level = require("src.sim.level")
local campaign = require("src.sim.campaign")
local sim = require("src.sim.sim")
local tuning = require("src.sim.tuning")
local powerups = require("src.sim.powerups")
local units = require("src.sim.units")
local DESIGN = require("tools.lib.campaign_design")

local M = {}

M.LEGACY_LAST = 2 -- stages 01..LEGACY_LAST are frozen: lint is report-only
M.ENEMY_COLS = { 0, 12, 24 }
M.PLAYERS = { { 8, 24 }, { 16, 24 } }
M.HQ = { 12, 24 }
M.SYMMETRY_SWAP = { ["1"] = "2", ["2"] = "1" }
M.MIX_TOLERANCE = 4 -- percentage points (L8)
M.MIN_DROP_TILES = 20 -- L9
M.MAX_DEAD_END = 2 -- tank positions (L6)
M.TERRAIN = { "B", "S", "W", "F", "I" }

local HALF = level.HALF
local NODES = HALF - 1 -- tank positions per axis

local function cell(grid, c, r)
  if c < 0 or r < 0 or c >= HALF or r >= HALF then
    return nil
  end
  return grid[r + 1]:sub(c + 1, c + 1)
end

-- A half-tile no tank can ever share: a wall of any kind, or the field edge.
local function blocking(ch)
  return ch == nil or ch == "B" or ch == "S" or ch == "W" or ch == "H"
end

local function block_is(grid, c, r, ch)
  return cell(grid, c, r) == ch
    and cell(grid, c + 1, r) == ch
    and cell(grid, c, r + 1) == ch
    and cell(grid, c + 1, r + 1) == ch
end

-- The canonical 2 x 2 columns of the three enemy spawns, as single columns.
local function spawn_cols()
  local out = {}
  for _, c in ipairs(M.ENEMY_COLS) do
    out[#out + 1] = c
    out[#out + 1] = c + 1
  end
  return out
end

local function rule_placement(grid, add)
  local function want(ch, c, r)
    if not block_is(grid, c, r, ch) then
      add(("L1 canonical markers: %q expected at column %d row %d"):format(ch, c, r))
    end
  end
  for _, c in ipairs(M.ENEMY_COLS) do
    want("E", c, 0)
  end
  want("1", M.PLAYERS[1][1], M.PLAYERS[1][2])
  want("2", M.PLAYERS[2][1], M.PLAYERS[2][2])
  want("H", M.HQ[1], M.HQ[2])
end

local function rule_apron(grid, add)
  for _, c in ipairs(spawn_cols()) do
    local ch = cell(grid, c, 2)
    if ch ~= "." and ch ~= "F" then
      add(("L2 spawn apron: column %d row 2 must be . or F, got %s"):format(c, ch))
    end
  end
end

local function rule_throat(grid, add)
  for _, c in ipairs(spawn_cols()) do
    for r = 3, 4 do
      local ch = cell(grid, c, r)
      if ch == "S" or ch == "W" then
        add(("L3 spawn throat: %s at column %d row %d"):format(ch, c, r))
      end
    end
  end
end

local function rule_player_throat(grid, add)
  local function empty(c, r)
    if cell(grid, c, r) ~= "." then
      add(("L4 player throat: column %d row %d must be ."):format(c, r))
    end
  end
  for _, c in ipairs({ 8, 9, 16, 17 }) do
    empty(c, 23)
    for r = 21, 22 do
      local ch = cell(grid, c, r)
      if ch == "S" or ch == "W" then
        add(("L4 player throat: %s at column %d row %d"):format(ch, c, r))
      end
    end
  end
  for _, c in ipairs({ 10, 15 }) do
    empty(c, 24)
    empty(c, 25)
  end
end

-- A free half-tile squeezed between two blocking ones is dead space: a tank
-- needs two, and a grid-aligned shot straddles two.
local function rule_clearance(grid, add)
  local dead, first = 0, nil
  for r = 0, HALF - 1 do
    for c = 0, HALF - 1 do
      if not blocking(cell(grid, c, r)) then
        local across = blocking(cell(grid, c - 1, r)) and blocking(cell(grid, c + 1, r))
        local down = blocking(cell(grid, c, r - 1)) and blocking(cell(grid, c, r + 1))
        if across or down then
          dead = dead + 1
          first = first or { c, r }
        end
      end
    end
  end
  if dead > 0 then
    add(
      ("L5 two-wide clearance: %d half-tiles in 1-wide strips, first at column %d row %d"):format(
        dead,
        first[1],
        first[2]
      )
    )
  end
end

local STEPS = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }

-- Passable tank positions adjacent to node `k` (row-major, 1-based).
local function neighbours(open, k)
  local i, j = (k - 1) % NODES, math.floor((k - 1) / NODES)
  local out = {}
  for _, d in ipairs(STEPS) do
    local ni, nj = i + d[1], j + d[2]
    if ni >= 0 and nj >= 0 and ni < NODES and nj < NODES and open[nj * NODES + ni + 1] then
      out[#out + 1] = nj * NODES + ni + 1
    end
  end
  return out
end

-- Dead-end chains longer than M.MAX_DEAD_END positions (L6): with brick
-- passable only steel or water can bound them, and the AI cannot shoot out.
local function rule_pockets(open, add)
  for k = 1, NODES * NODES do
    if open[k] and #neighbours(open, k) == 1 then
      local prev, cur, length = nil, k, 0
      while cur do
        local nb = neighbours(open, cur)
        if #nb > 2 then
          break -- the junction is not part of the dead end
        end
        length = length + 1
        local nxt
        for _, n in ipairs(nb) do
          if n ~= prev then
            nxt = n
          end
        end
        prev, cur = cur, nxt
      end
      if length > M.MAX_DEAD_END then
        add(
          ("L6 pocket: dead end of %d tank positions at column %d row %d"):format(
            length,
            (k - 1) % NODES,
            math.floor((k - 1) / NODES)
          )
        )
      end
    end
  end
end

local function mirror_differences(grid)
  local out = {}
  for r = 0, HALF - 1 do
    for c = 0, HALF / 2 - 1 do
      local west, east = cell(grid, c, r), cell(grid, HALF - 1 - c, r)
      if east ~= (M.SYMMETRY_SWAP[west] or west) then
        out[#out + 1] = { c, r }
      end
    end
  end
  return out
end

-- Percent of the 676 half-tiles per terrain.
function M.composition(grid)
  local mix = {}
  for _, k in ipairs(M.TERRAIN) do
    local _, n = table.concat(grid):gsub(k, "")
    mix[k] = 100 * n / (HALF * HALF)
  end
  return mix
end

local function rule_composition(grid, design, add)
  local mix = M.composition(grid)
  for _, k in ipairs(M.TERRAIN) do
    local want = design.mix[k] or 0
    if math.abs(mix[k] - want) > M.MIX_TOLERANCE then
      add(
        ("L8 composition: %s is %.1f %% of the field, the mix line says %g %%"):format(
          k,
          mix[k],
          want
        )
      )
    end
  end
end

-- Whole tiles that could take a power-up at the start of the stage (L9).
function M.drop_tiles(built)
  local w = sim.new({
    arena = built,
    tuning = tuning.load().values,
    seed = 1,
    players = 2,
    rules = 3,
  })
  return #powerups.candidates(w)
end

-- The bounding box of the HQ enclosure in half-tiles: columns [x0, x1),
-- rows [y0, y1).
local function enclosure_box()
  local x0, y0, x1, y1 = HALF, HALF, 0, 0
  for _, p in ipairs(level.HQ_ENCLOSURE) do
    x0, y0 = math.min(x0, p[1]), math.min(y0, p[2])
    x1, y1 = math.max(x1, p[1] + 1), math.max(y1, p[2] + 1)
  end
  return x0, y0, x1, y1
end

-- Fewest half-tile steps from tank position `from` to the HQ approach (a
-- position whose box shares an edge with the enclosure), or nil; the measure
-- of G7_CAMPAIGN §B.4. `brick_blocks`: brick blocks as steel and water do.
local function path_to_hq(grid, from, brick_blocks)
  local x0, y0, x1, y1 = enclosure_box()
  local function free(c, r)
    if c < 0 or r < 0 or c > HALF - 2 or r > HALF - 2 then
      return false
    end
    for dr = 0, 1 do
      for dc = 0, 1 do
        local ch = cell(grid, c + dc, r + dr)
        if ch == "S" or ch == "W" or ch == "H" or (ch == "B" and brick_blocks) then
          return false
        end
      end
    end
    return true
  end
  local function approach(c, r)
    local beside = r + 2 > y0 and r < y1 and (c + 2 == x0 or c == x1)
    local above = r + 2 == y0 and c + 2 > x0 and c < x1
    return above or beside
  end
  local dist = { [from[2] * HALF + from[1]] = 0 }
  local queue, head = { from }, 1
  while head <= #queue do
    local p = queue[head]
    head = head + 1
    local d = dist[p[2] * HALF + p[1]]
    if approach(p[1], p[2]) then
      return d
    end
    for _, s in ipairs(STEPS) do
      local c, r = p[1] + s[1], p[2] + s[2]
      if free(c, r) and not dist[r * HALF + c] then
        dist[r * HALF + c] = d + 1
        queue[#queue + 1] = { c, r }
      end
    end
  end
  return nil
end

-- Components of the tank-position graph with brick passable: every player
-- spawn must share one with every enemy spawn.
local function rule_player_reach(built, open, add)
  local comp, count = {}, 0
  for k = 1, NODES * NODES do
    if open[k] and not comp[k] then
      count = count + 1
      comp[k] = count
      local stack = { k }
      while #stack > 0 do
        local cur = table.remove(stack)
        for _, n in ipairs(neighbours(open, cur)) do
          if not comp[n] then
            comp[n] = count
            stack[#stack + 1] = n
          end
        end
      end
    end
  end
  local function node(p)
    return (p.y / units.SNAP) * NODES + p.x / units.SNAP + 1
  end
  for slot = 1, 2 do
    local own = comp[node(built.entities[slot])]
    for i, e in ipairs(built.enemy_spawns) do
      if own == nil or comp[node(e)] ~= own then
        add(("player spawn: player %d cannot reach enemy spawn %d"):format(slot, i))
      end
    end
  end
end

-- Checks one campaign level text. opts.design overrides the stage's design
-- entry (tests). Returns { id, name, errors, warnings, info }.
function M.check_stage(text, opts)
  opts = opts or {}
  local res = { errors = {}, warnings = {}, info = {} }
  local built, problems = level.parse(text, "campaign")
  if not built then
    for _, p in ipairs(problems) do
      res.errors[#res.errors + 1] = p
    end
    return res
  end
  local data = serialize.decode(text, { max_bytes = level.MAX_BYTES })
  local grid = data.map
  local id = built.meta.id
  res.id, res.name = id, built.name
  local design = opts.design or DESIGN[id]

  local function err(msg)
    res.errors[#res.errors + 1] = msg
  end
  local function lint(msg)
    if id <= M.LEGACY_LAST then
      res.warnings[#res.warnings + 1] = "frozen stage, reported only: " .. msg
    else
      err(msg)
    end
  end

  rule_placement(grid, err)
  local _, env = campaign.chapter_of(id)
  if built.meta.env ~= env then
    err(("env: stage %02d belongs to chapter %s, not %s"):format(id, env, built.meta.env))
  end
  local graph = level.enclosure_graphs(built.cells, built.hq)
  rule_player_reach(built, graph.open, err)

  rule_apron(grid, lint)
  rule_throat(grid, lint)
  rule_player_throat(grid, lint)
  rule_clearance(grid, lint)
  rule_pockets(graph.open, lint)
  if design.sym == "M" then
    local diff = mirror_differences(grid)
    if #diff > 0 then
      lint(
        ("L7 symmetry: %d half-tiles differ from their mirror, first at column %d row %d"):format(
          #diff,
          diff[1][1],
          diff[1][2]
        )
      )
    end
  elseif design.sym == "M*" then
    res.info.mirror_exceptions = #mirror_differences(grid)
  end
  rule_composition(grid, design, lint)
  local tiles = M.drop_tiles(built)
  if tiles < M.MIN_DROP_TILES then
    lint(
      ("L9 drop space: %d whole tiles can take a power-up, %d needed"):format(
        tiles,
        M.MIN_DROP_TILES
      )
    )
  end

  res.info.composition = M.composition(grid)
  res.info.drop_tiles = tiles
  res.info.path_brick_passable, res.info.path_brick_blocking = {}, {}
  local spawns = {}
  for i, e in ipairs(built.enemy_spawns) do
    spawns[i] = { e.x / units.SNAP, e.y / units.SNAP }
  end
  table.sort(spawns, function(a, b)
    return a[1] < b[1]
  end)
  for i, s in ipairs(spawns) do
    res.info.path_brick_passable[i] = path_to_hq(grid, s, false)
    res.info.path_brick_blocking[i] = path_to_hq(grid, s, true)
    if not res.info.path_brick_blocking[i] then
      local msg = "open path: the enemy spawn at column %d needs digging to reach the HQ"
      res.warnings[#res.warnings + 1] = msg:format(s[1])
    end
  end
  return res
end

-- Stage names are unique across the campaign (case ignored). `list` is
-- { { id, name }, ... }. Returns a list of problems.
function M.check_names(list)
  local seen, out = {}, {}
  for _, s in ipairs(list) do
    local key = s.name:lower()
    if seen[key] then
      out[#out + 1] = ("name: stages %02d and %02d are both %q"):format(seen[key], s.id, s.name)
    else
      seen[key] = s.id
    end
  end
  return out
end

return M
