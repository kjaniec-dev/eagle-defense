-- Item sprites (G5 WP6a): power-up icons on a beveled red plate, the shield
-- overlay and the HUD effect icons. Pure Lua, deterministic (no RNG, no
-- time, arrays iterated in order). The pixel maps live in art/src/items.lua
-- (data only); this file composes them:
--
--   powerup  octagonal plate (the HQ plinth's chamfered silhouette) with a
--            1 px dark outline, a bevel ring lit from the top-left, a flat
--            red body, a one-pixel drop shadow under the glyph and the glyph
--            itself. Two pulse frames: the plate highlight differs.
--   shield   a cool bubble ring with three shimmer frames.
--   hud      9 x 9 effect icons from explicit pixel maps.

local M = {}

local function new_grid(w, h)
  local px = {}
  for i = 1, w * h do
    px[i] = 0
  end
  return { w = w, h = h, px = px }
end

local function get(g, x, y)
  if x < 0 or y < 0 or x >= g.w or y >= g.h then
    return 0
  end
  return g.px[y * g.w + x + 1]
end

local function set(g, x, y, v)
  if x >= 0 and y >= 0 and x < g.w and y < g.h then
    g.px[y * g.w + x + 1] = v
  end
end

-- Character map -> grid with a legend { char -> colour name }; '.' is
-- transparent. Every row must have the same length.
local function stamp(c, rows, legend, what)
  local w = #rows[1]
  local g = new_grid(w, #rows)
  for y, row in ipairs(rows) do
    if #row ~= w then
      error(("%s: row %d has %d columns, expected %d"):format(what, y, #row, w), 0)
    end
    for x = 1, w do
      local ch = row:sub(x, x)
      if ch ~= "." then
        local name = legend[ch]
        if not name then
          error(("%s: row %d: no legend entry for '%s'"):format(what, y, ch), 0)
        end
        set(g, x - 1, y - 1, c.P(name))
      end
    end
  end
  return g
end

-- Octagonal plate mask: a w x h box with the four corners cut by `chamfer`
-- pixels on the 45 degree diagonal (the HQ plinth's language).
local function octagon(w, h, chamfer)
  local m = new_grid(w, h)
  for y = 0, h - 1 do
    local inset = math.max(chamfer - y, y - (h - 1 - chamfer), 0)
    for x = inset, w - 1 - inset do
      set(m, x, y, 1)
    end
  end
  return m
end

local OFF4 = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }

-- Plate for one pulse frame. `p` is the entry's `plate` table:
--   chamfer, body, dark, outline, light = { frame1, frame2 },
--   glints = { { x, y }, ... } (frame 2 only, colour p.glint)
local function plate(c, w, h, p, frame)
  local mask = octagon(w, h, p.chamfer)
  local g = new_grid(w, h)
  local outline = {}
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      if get(mask, x, y) == 1 then
        local edge = false
        for _, o in ipairs(OFF4) do
          if get(mask, x + o[1], y + o[2]) == 0 then
            edge = true
          end
        end
        if edge then
          outline[y * w + x + 1] = true
          set(g, x, y, c.P(p.outline))
        else
          set(g, x, y, c.P(p.body))
        end
      end
    end
  end
  -- bevel ring: the body pixels next to the outline. Lit when the outline
  -- neighbours are up / left, shaded when they are down / right.
  local light = c.P(p.light[frame])
  local dark = c.P(p.dark)
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      if get(g, x, y) == c.P(p.body) then
        local score = 0
        for _, o in ipairs(OFF4) do
          if outline[(y + o[2]) * w + (x + o[1]) + 1] then
            score = score + ((o[1] < 0 or o[2] < 0) and 1 or -1)
          end
        end
        if score > 0 then
          set(g, x, y, light)
        elseif score < 0 then
          set(g, x, y, dark)
        end
      end
    end
  end
  if frame == 2 then
    for _, p2 in ipairs(p.glints) do
      set(g, p2[1], p2[2], c.P(p.glint))
    end
  end
  return g
end

-- Glyph auto-shading: pixels of the glyph's `lit` character become the edge
-- colour (`edge`) when a neighbour to the right or below is empty, `lit`'s
-- own colour on the lit edges and the `fill` colour in the interior.
local function autoshade(rows, ch)
  local h, w = #rows, #rows[1]
  local function filled(x, y)
    if x < 1 or y < 1 or x > w or y > h then
      return false
    end
    return rows[y]:sub(x, x) ~= "."
  end
  local out = {}
  for y = 1, h do
    local line = {}
    for x = 1, w do
      local v = rows[y]:sub(x, x)
      if v == ch then
        if not filled(x + 1, y) or not filled(x, y + 1) then
          v = "E"
        elseif not filled(x - 1, y) or not filled(x, y - 1) then
          v = "L"
        else
          v = "F"
        end
      end
      line[x] = v
    end
    out[y] = table.concat(line)
  end
  return out
end

-- Power-up icons: variants in entry.kinds order, frames 0 and 1. All first
-- (pulse) frames come before the second ones so that the atlas rows read as
-- one pulse state each.
function M.powerup(entry, c)
  local out = {}
  local p = entry.plate
  local at = entry.glyph_at
  local legend = {}
  for k, v in pairs(entry.legend) do
    legend[k] = v
  end
  legend.E = entry.shade.edge
  legend.L = entry.shade.lit
  legend.F = entry.shade.fill
  for frame = 1, 2 do
    for _, kind in ipairs(entry.kinds) do
      local g = plate(c, entry.w, entry.h, p, frame)
      local rows = kind.rows
      if kind.shade then
        rows = autoshade(rows, kind.shade)
      end
      local glyph = stamp(c, rows, legend, "powerup " .. kind.name)
      -- drop shadow: the glyph shifted one pixel down-right, under it
      for y = 0, glyph.h - 1 do
        for x = 0, glyph.w - 1 do
          if get(glyph, x, y) ~= 0 and get(g, at[1] + x + 1, at[2] + y + 1) == c.P(p.body) then
            set(g, at[1] + x + 1, at[2] + y + 1, c.P(entry.shadow))
          end
        end
      end
      for y = 0, glyph.h - 1 do
        for x = 0, glyph.w - 1 do
          local v = get(glyph, x, y)
          if v ~= 0 then
            set(g, at[1] + x, at[2] + y, v)
          end
        end
      end
      out[#out + 1] = { variant = kind.name, frame = frame - 1, grid = g }
    end
  end
  return out
end

-- Shield overlay: a bubble ring (dashes) with an inner hairline ring and
-- sparkles that travel around it: 3 frames. `entry.cols` names the cool
-- palette colours: ring, bright (the travelling dash), spark.
function M.shield(entry, c)
  local w, h = entry.w, entry.h
  local cx, cy = (w - 1) / 2, (h - 1) / 2
  local r_out = entry.radius
  local out = {}
  for f = 0, entry.frames - 1 do
    local g = new_grid(w, h)
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local dx, dy = x - cx, y - cy
        local d = math.sqrt(dx * dx + dy * dy)
        if math.abs(d - r_out) <= entry.thickness then
          -- 12 sectors; every third one is bright, advancing per frame
          local a = math.atan2(dy, dx) + math.pi -- 0 .. 2*pi
          local sector = math.floor(a / (2 * math.pi) * 12) % 12
          local col = entry.cols.ring
          if (sector + f) % 3 == 0 then
            col = entry.cols.bright
          end
          set(g, x, y, c.P(col))
        end
      end
    end
    -- sparkle pixels at fixed positions on the ring, switched per frame
    for _, sp in ipairs(entry.sparks[f + 1]) do
      set(g, sp[1], sp[2], c.P(entry.cols.spark))
    end
    out[#out + 1] = { variant = entry.variant, frame = f, grid = g }
  end
  return out
end

-- HUD effect icons: one variant per kind, one frame.
function M.hud(entry, c)
  local out = {}
  for _, kind in ipairs(entry.kinds) do
    out[#out + 1] = {
      variant = kind.name,
      frame = 0,
      grid = stamp(c, kind.rows, kind.legend, "hud " .. kind.name),
    }
  end
  return out
end

return M
