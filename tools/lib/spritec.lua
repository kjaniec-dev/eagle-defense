-- Sprite compiler for source-defined pixel art (G3 Pipeline A, G3-D1).
--
-- Pure Lua: no `love`, no I/O. The LÖVE build tool (tools/build_sprites)
-- reads the data-only sources under art/ with src/core/serialize.decode and
-- hands the decoded tables to this module, which turns them into
-- palette-indexed grids { w, h, px } (px[y * w + x + 1] = palette index,
-- 0 = transparent). Busted tests call the same functions, so the rules are
-- tested without LÖVE.
--
-- Two authoring modes, as in the G1 spike (tools/mockup/lib/sprite.lua):
--
-- 1. Role sprites (tanks, dummies). Each character names a material slot and
--    a role. A role is a fixed tone (1 = deepest .. 5 = specular) or a
--    surface facing. Facings are resolved to tones only AFTER mirroring and
--    rotation, against one fixed top-left light, so every direction is lit
--    from the top-left. A height map adds 1 px contact shadows down-right of
--    raised parts, also after rotation.
--      body  : tones 1 2 3 4 5 (s = 3)  facings q w e / a d / z x c
--      metal : tones 6 7 S 8 9          facings Q W E / A D / Z X C
--      accent: tones % * + !  (2 3 4 5)
--      domes : o (body) O (metal): Lambert-shaded normal of the nearest dome
--      plates: b n v (body) B N V (metal): bevelled from the plate outline
--      '#'   : outline colour, '.' : transparent
--    Slots are mapped to material ramps per variant (art/src/materials.lua).
--    Tracks are animated by cycling a tread pattern (period = #pattern)
--    along the track; frame f shifts it forward by f rows.
--
-- 2. Direct sprites (HQ emblem): each character maps to a palette colour
--    name through a per-sprite legend; optional mirrored halves.
--
-- Every sprite is authored facing up. Directions are quarter turns.

local M = {}

M.DIRS = { "up", "right", "down", "left" }
local DIR_TURNS = { up = 0, right = 1, down = 2, left = 3 }
M.DIR_TURNS = DIR_TURNS

local FACING_CHARS = {
  q = "NW",
  w = "N",
  e = "NE",
  a = "W",
  d = "E",
  z = "SW",
  x = "S",
  c = "SE",
}

-- Light from the top-left (ART_DIRECTION §1, G3_PLAN §5).
M.FACING_TONE = { NW = 5, N = 4, W = 4, NE = 3, SW = 3, E = 2, S = 2, SE = 1 }

local ROT_CW = { N = "E", NE = "SE", E = "S", SE = "SW", S = "W", SW = "NW", W = "N", NW = "NE" }

local LEGEND = {}
for ch, f in pairs(FACING_CHARS) do
  LEGEND[ch] = { "body", f }
  LEGEND[ch:upper()] = { "metal", f }
end
for i = 1, 5 do
  LEGEND[tostring(i)] = { "body", i }
end
LEGEND["s"] = { "body", 3 }
LEGEND["6"] = { "metal", 1 }
LEGEND["7"] = { "metal", 2 }
LEGEND["S"] = { "metal", 3 }
LEGEND["8"] = { "metal", 4 }
LEGEND["9"] = { "metal", 5 }
LEGEND["%"] = { "accent", 2 }
LEGEND["*"] = { "accent", 3 }
LEGEND["+"] = { "accent", 4 }
LEGEND["!"] = { "accent", 5 }
LEGEND["#"] = { "outline", 0 }
-- auto-faceted pixels: the facing comes from the dome that contains them
LEGEND["o"] = { "body", "auto" }
LEGEND["O"] = { "metal", "auto" }
-- bevelled plates: each 4-connected region of one of these characters gets
-- facings from its own outline (edges lit/shaded, flat interior)
LEGEND["b"] = { "body", "bevel", "b" }
LEGEND["n"] = { "body", "bevel", "n" }
LEGEND["v"] = { "body", "bevel", "v" }
LEGEND["B"] = { "metal", "bevel", "B" }
LEGEND["N"] = { "metal", "bevel", "N" }
LEGEND["V"] = { "metal", "bevel", "V" }
M.LEGEND = LEGEND

-- Mirror map for authored characters (west/east facings swap).
-- (A static table: adding keys while traversing with pairs() is undefined
-- behaviour in Lua and made early builds non-deterministic.)
local MIRROR_CHAR = {
  q = "e",
  e = "q",
  a = "d",
  d = "a",
  z = "c",
  c = "z",
  Q = "E",
  E = "Q",
  A = "D",
  D = "A",
  Z = "C",
  C = "Z",
}
M.MIRROR_CHAR = MIRROR_CHAR

-- Palette ---------------------------------------------------------------------

-- Parses a GIMP palette (`R G B<TAB>name` lines). Returns
-- { colors = { { name, r, g, b } ... }, index = { name -> i }, count }.
function M.parse_gpl(text)
  local pal = { colors = {}, index = {} }
  local n = 0
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    local r, g, b, name = line:match("^%s*(%d+)%s+(%d+)%s+(%d+)%s+([%w_]+)%s*$")
    if r then
      n = n + 1
      assert(not pal.index[name], "duplicate palette colour name " .. name)
      pal.colors[n] = { name = name, r = tonumber(r), g = tonumber(g), b = tonumber(b) }
      pal.index[name] = n
    end
  end
  pal.count = n
  assert(n > 0, "palette has no colours")
  return pal
end

function M.idx(pal, name)
  local i = pal.index[name]
  if not i then
    error("unknown palette colour '" .. tostring(name) .. "'", 2)
  end
  return i
end

-- Resolves art/src/materials.lua (decoded) against the palette.
function M.materials(decoded, pal)
  local out = { ramps = {}, outline = {} }
  for name, names in pairs(decoded.ramps) do
    assert(#names == 5, "ramp " .. name .. " must have 5 tones")
    local r = {}
    for i, cname in ipairs(names) do
      r[i] = M.idx(pal, cname)
    end
    out.ramps[name] = r
  end
  for _, cname in ipairs(decoded.outline) do
    out.outline[M.idx(pal, cname)] = true
  end
  return out
end

-- Grids -------------------------------------------------------------------------

local function new_grid(w, h)
  return { w = w, h = h, cells = {} }
end

local function gget(g, x, y)
  if x < 0 or y < 0 or x >= g.w or y >= g.h then
    return nil
  end
  return g.cells[y * g.w + x + 1]
end

local function gset(g, x, y, v)
  g.cells[y * g.w + x + 1] = v
end

local function cell_of(ch, where)
  local leg = LEGEND[ch]
  if not leg then
    error(("unknown sprite char '%s' %s"):format(ch, where), 0)
  end
  return { slot = leg[1], role = leg[2], h = 0, plate = leg[3] }
end

-- Applies the animated tread pattern for `frame` to a copy of the authored
-- rows. tracks = { { x = col, y1 = row, y2 = row, pattern = { "....", ... } } }
-- (0-based authored coordinates).
local function rows_for_frame(def, frame)
  local rows = {}
  for i, r in ipairs(def.rows) do
    rows[i] = r
  end
  for _, t in ipairs(def.tracks or {}) do
    local n = #t.pattern
    for y = t.y1, t.y2 do
      local pat = t.pattern[((y - t.y1 + frame) % n) + 1]
      local r = rows[y + 1]
      rows[y + 1] = r:sub(1, t.x) .. pat .. r:sub(t.x + #pat + 1)
    end
  end
  return rows
end

local function parse(def, frame)
  local rows = rows_for_frame(def, frame or 0)
  local h = #rows
  local hw = #rows[1]
  local w = def.mirror and hw * 2 or hw
  local g = new_grid(w, h)
  for y = 0, h - 1 do
    local row = rows[y + 1]
    if #row ~= hw then
      error(("%s: row %d has width %d, expected %d"):format(def.name, y + 1, #row, hw), 0)
    end
    for x = 0, hw - 1 do
      local ch = row:sub(x + 1, x + 1)
      if ch ~= "." then
        local where = ("in %s row %d"):format(def.name, y + 1)
        gset(g, x, y, cell_of(ch, where))
        if def.mirror then
          gset(g, w - 1 - x, y, cell_of(MIRROR_CHAR[ch] or ch, where))
        end
      end
    end
  end
  -- asymmetric patches after mirroring: { x, y, "chars" } (a run to the right);
  -- '.' clears a pixel, '_' keeps it
  for _, p in ipairs(def.patches or {}) do
    local px, py, s = p[1], p[2], p[3]
    for i = 1, #s do
      local ch = s:sub(i, i)
      if ch == "." then
        gset(g, px + i - 1, py, nil)
      elseif ch ~= "_" then
        gset(g, px + i - 1, py, cell_of(ch, "in " .. def.name .. " patch"))
      end
    end
  end
  -- slot regions: cells of slot `from` (default body; optionally only of
  -- plate character `plate`) inside a rect (authored left-half
  -- coordinates, mirrored) switch to another slot
  for _, r in ipairs(def.regions or {}) do
    local from = r.from or "body"
    for y = r[3], r[5] do
      for x = r[2], r[4] do
        local cell = gget(g, x, y)
        if cell and cell.slot == from and (not r.plate or cell.plate == r.plate) then
          cell.slot = r[1]
        end
        if def.mirror and r.mirror ~= false then
          local mc = gget(g, w - 1 - x, y)
          if mc and mc.slot == from and (not r.plate or mc.plate == r.plate) then
            mc.slot = r[1]
          end
        end
      end
    end
  end
  -- height map: a digit grid with the same size as the authored rows
  if def.height then
    for y = 0, h - 1 do
      local row = def.height[y + 1]
      for x = 0, #row - 1 do
        local d = tonumber(row:sub(x + 1, x + 1)) or 0
        local cell = gget(g, x, y)
        if cell then
          cell.h = d
        end
        if def.mirror then
          local mc = gget(g, w - 1 - x, y)
          if mc then
            mc.h = d
          end
        end
      end
    end
  end
  -- bevelled plates: a pixel's facing comes from which 4-neighbours lie
  -- outside its plate (same plate character); interior pixels take the
  -- plate's flat tone (def.bevel[ch], default 3)
  -- An edge faces a neighbour that is empty, lower (by the height map), or
  -- a different plate at the same height. Higher or same-plate neighbours
  -- (details on the plate, a barrel above it) do not make an edge.
  local function same(me, x, y, ch)
    local c = gget(g, x, y)
    if c == nil or c.h < me.h then
      return false
    end
    if c.role == "bevel" and c.plate ~= ch and c.h == me.h then
      return false
    end
    return true
  end
  local resolved = {}
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local cell = gget(g, x, y)
      if cell and cell.role == "bevel" then
        local ch = cell.plate
        local n, so = not same(cell, x, y - 1, ch), not same(cell, x, y + 1, ch)
        local we, ea = not same(cell, x - 1, y, ch), not same(cell, x + 1, y, ch)
        local f
        if n and we then
          f = "NW"
        elseif n and ea then
          f = "NE"
        elseif so and we then
          f = "SW"
        elseif so and ea then
          f = "SE"
        elseif n then
          f = "N"
        elseif so then
          f = "S"
        elseif we then
          f = "W"
        elseif ea then
          f = "E"
        else
          f = (def.bevel and def.bevel[ch]) or 3
        end
        resolved[#resolved + 1] = { cell, f }
      end
    end
  end
  for _, r in ipairs(resolved) do
    r[1].role = r[2]
  end
  -- domes: 'o'/'O' pixels take a radial facing from the dome around them,
  -- { cx, cy, rx, ry, k = height, bias = tones } in full-width pixel-edge
  -- coordinates (see M.dome_role); tones come from M.lambert after rotation
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local cell = gget(g, x, y)
      if cell and cell.role == "auto" then
        cell.role = M.dome_role(def.domes or {}, x + 0.5, y + 0.5, def.name)
      end
    end
  end
  return g
end

-- Surface normal of the point (px, py) on the nearest dome
-- { cx, cy, rx, ry, k = height, bias = tones } (an ellipsoid cap; larger
-- k = taller; bias brightens the whole dome by whole tones).
-- The normal is resolved to a tone only after rotation (M.lambert), so a
-- dome is lit from the top-left in every direction.
function M.dome_role(domes, px, py, name)
  local best, bd
  for _, d in ipairs(domes) do
    local nx, ny = (px - d[1]) / d[3], (py - d[2]) / d[4]
    local r = math.sqrt(nx * nx + ny * ny)
    if not bd or r < bd then
      best, bd = { nx = nx, ny = ny, r = r, d = d }, r
    end
  end
  if not best then
    error((name or "sprite") .. ": auto pixel without a dome", 0)
  end
  local r = math.min(best.r, 1)
  local nz = math.sqrt(math.max(0, 1 - r * r)) * (best.d.k or 1)
  local nx, ny = best.nx, best.ny
  if best.r > 1 then
    nx, ny = nx / best.r, ny / best.r
  end
  local len = math.sqrt(nx * nx + ny * ny + nz * nz)
  if len == 0 then
    return { n = { 0, 0, 1 }, bias = best.d.bias }
  end
  return { n = { nx / len, ny / len, nz / len }, bias = best.d.bias }
end

-- Light from the top-left and above (G3_PLAN §5).
M.LIGHT = { -0.55, -0.55, 0.63 }
M.LAMBERT_STEPS = { 0.93, 0.76, 0.5, 0.15 } -- tone 5, 4, 3, 2 thresholds

function M.lambert(n)
  local l = M.LIGHT
  local dot = n[1] * l[1] + n[2] * l[2] + n[3] * l[3]
  for i, t in ipairs(M.LAMBERT_STEPS) do
    if dot >= t then
      return 6 - i
    end
  end
  return 1
end

local function rotate_cw(g)
  local n = new_grid(g.h, g.w)
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local cell = gget(g, x, y)
      if cell then
        local role = cell.role
        if type(role) == "string" then
          role = ROT_CW[role]
        elseif type(role) == "table" then
          -- clockwise on screen (y down): (x, y) -> (-y, x)
          role = { n = { -role.n[2], role.n[1], role.n[3] }, bias = role.bias }
        end
        gset(n, g.h - 1 - y, x, { slot = cell.slot, role = role, h = cell.h })
      end
    end
  end
  return n
end

-- Adds a 1 px outline on transparent pixels 4-adjacent to opaque ones,
-- inside the sprite box. Returns the number of pixels added.
function M.add_outline(s, color)
  local add = {}
  local function op(x, y)
    if x < 0 or y < 0 or x >= s.w or y >= s.h then
      return false
    end
    return s.px[y * s.w + x + 1] ~= 0
  end
  for y = 0, s.h - 1 do
    for x = 0, s.w - 1 do
      if s.px[y * s.w + x + 1] == 0 then
        if op(x - 1, y) or op(x + 1, y) or op(x, y - 1) or op(x, y + 1) then
          add[#add + 1] = y * s.w + x + 1
        end
      end
    end
  end
  for _, i in ipairs(add) do
    s.px[i] = color
  end
  return #add
end

-- Compiles a role sprite. `slots` maps slot names to ramps (palette index
-- lists); `outline` is the outline palette index. Returns { w, h, px }.
function M.compile_role(def, slots, outline, dir, frame)
  local g = parse(def, frame)
  for _ = 1, DIR_TURNS[dir or "up"] do
    g = rotate_cw(g)
  end
  -- per-direction hand corrections, in the rotated frame: { x, y, "chars" };
  -- facing characters name absolute facings there
  local fixes = def.fixes and def.fixes[dir or "up"]
  for _, p in ipairs(fixes or {}) do
    for i = 1, #p[3] do
      local ch = p[3]:sub(i, i)
      if ch == "." then
        gset(g, p[1] + i - 1, p[2], nil)
      elseif ch ~= "_" then
        gset(g, p[1] + i - 1, p[2], cell_of(ch, "in " .. def.name .. " fix " .. dir))
      end
    end
  end
  local px = {}
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local cell = gget(g, x, y)
      local v = 0
      if cell then
        if cell.slot == "outline" then
          v = outline
        else
          local tone = cell.role
          if type(tone) == "string" then
            tone = M.FACING_TONE[tone]
          elseif type(tone) == "table" then
            tone = math.min(5, M.lambert(tone.n) + (tone.bias or 0))
          end
          -- contact shadow: a higher part up-left of this pixel shades it
          local ul = gget(g, x - 1, y - 1)
          if ul and ul.h > cell.h and cell.h > 0 then
            tone = tone - 1
          end
          if tone < 1 then
            tone = 1
          end
          local ramp = slots[cell.slot]
          if not ramp then
            error(("%s: no material for slot '%s'"):format(def.name, cell.slot), 0)
          end
          v = ramp[tone]
        end
      end
      px[y * g.w + x + 1] = v
    end
  end
  local s = { w = g.w, h = g.h, px = px }
  if def.auto_outline ~= false then
    -- the outline must fit inside the sprite box (tanks are 24 x 24 incl.
    -- the outline, ART_DIRECTION §3): no body pixel may touch the border
    for y = 0, s.h - 1 do
      for x = 0, s.w - 1 do
        if
          (x == 0 or y == 0 or x == s.w - 1 or y == s.h - 1)
          and px[y * s.w + x + 1] ~= 0
          and px[y * s.w + x + 1] ~= outline
        then
          error(
            ("%s: body pixel at (%d,%d) %s touches the sprite border"):format(
              def.name,
              x,
              y,
              dir or "up"
            ),
            0
          )
        end
      end
    end
    M.add_outline(s, outline)
  end
  return s
end

-- Resolves a variant's slot table ({ slot = ramp name }) to ramps.
function M.slots(variant, mats)
  local out = {}
  for slot, ramp_name in pairs(variant) do
    out[slot] = mats.ramps[ramp_name] or error("unknown ramp '" .. tostring(ramp_name) .. "'", 0)
  end
  return out
end

-- Rotates an anchor point given in pixel-edge coordinates of the up-facing
-- sprite (w x h) by quarter turns: (x, y) -> (h - y, x) per turn.
function M.rotate_point(x, y, w, h, dir)
  for _ = 1, DIR_TURNS[dir or "up"] do
    x, y, w, h = h - y, x, h, w
  end
  return x, y
end

-- Direct sprite: rows of characters, legend maps char -> palette colour name.
-- Optional mirror (left half authored, mirror_map swaps characters), patches
-- { x, y, "chars" } and an automatic outline (def.outline = colour name).
function M.compile_direct(def, pal)
  local rows = def.rows
  local hw = #rows[1]
  local w = def.mirror and (def.mirror_odd and hw * 2 - 1 or hw * 2) or hw
  local h = #rows
  local px = {}
  for i = 1, w * h do
    px[i] = 0
  end
  local function put(x, y, ch)
    if ch == "." then
      px[y * w + x + 1] = 0
    elseif ch ~= "_" then
      local name = def.legend[ch]
      if not name then
        error(("%s: unknown direct char '%s'"):format(def.name, ch), 0)
      end
      px[y * w + x + 1] = M.idx(pal, name)
    end
  end
  for y = 0, h - 1 do
    local row = rows[y + 1]
    if #row ~= hw then
      error(("%s: direct row %d has width %d, expected %d"):format(def.name, y + 1, #row, hw), 0)
    end
    for x = 0, hw - 1 do
      local ch = row:sub(x + 1, x + 1)
      put(x, y, ch)
      if def.mirror then
        put(w - 1 - x, y, def.mirror_map and def.mirror_map[ch] or ch)
      end
    end
  end
  for _, p in ipairs(def.patches or {}) do
    for i = 1, #p[3] do
      put(p[1] + i - 1, p[2], p[3]:sub(i, i))
    end
  end
  local s = { w = w, h = h, px = px }
  if def.outline then
    M.add_outline(s, M.idx(pal, def.outline))
  end
  return s
end

-- Blits sprite `s` onto grid `d` at (x, y); transparent pixels are skipped.
function M.blit(d, s, x, y)
  for sy = 0, s.h - 1 do
    for sx = 0, s.w - 1 do
      local v = s.px[sy * s.w + sx + 1]
      local dx, dy = x + sx, y + sy
      if v ~= 0 and dx >= 0 and dy >= 0 and dx < d.w and dy < d.h then
        d.px[dy * d.w + dx + 1] = v
      end
    end
  end
end

function M.new_grid(w, h, fill)
  local px = {}
  for i = 1, w * h do
    px[i] = fill or 0
  end
  return { w = w, h = h, px = px }
end

return M
