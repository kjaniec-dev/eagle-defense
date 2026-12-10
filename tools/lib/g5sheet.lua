-- G5 art review sheet (WP6b): a deterministic, CPU-only composition of the
-- G5 presentation art from the built atlases and the runtime's own pure
-- modules (src/render/skin_flash for the carrier and Clock tints). Pure
-- Lua: the caller (tools/art_review_sheet) supplies pixel readers and
-- encodes the PNG, so the layout and the pixels are testable without LÖVE.
--
-- Contents (every sprite at 1 texel per pixel, integer positions):
--   POWER-UPS   the six pick-up icons, both pulse frames
--   SHIELD      the three ring frames over a tank, and the HUD effect icons
--   TINTS       enemy sprites: base, carrier red, carrier white, carrier
--               crimson (reduced flash), Clock ice
-- It is a review aid only. The game never loads it.

local skin_flash = require("src.render.skin_flash")
local pixfont = require("tools.lib.pixfont")

local M = {}

M.WIDTH = 272
M.BG = "ink"
M.LABEL = "white"
M.PANEL = "steel1"

local function new_canvas(w, h, bg)
  local px = {}
  for i = 1, w * h do
    px[i] = bg
  end
  return { w = w, h = h, px = px }
end

local function put(c, x, y, name)
  if x >= 0 and y >= 0 and x < c.w and y < c.h then
    c.px[y * c.w + x + 1] = name
  end
end

local function fill(c, x, y, w, h, name)
  for yy = y, y + h - 1 do
    for xx = x, x + w - 1 do
      put(c, xx, yy, name)
    end
  end
end

local function label(c, s, x, y)
  pixfont.draw(function(px, py, col)
    put(c, px, py, col)
  end, s:upper(), x, y, "small", { color = M.LABEL })
end

-- The palette names of one atlas rectangle: false where transparent.
local function classify(reader, pal, rect, w, h)
  local function get(x, y)
    return reader.get(rect[1] + x, rect[2] + y)
  end
  return skin_flash.classify(get, w, h, pal)
end

local function blit(c, names, w, h, x, y)
  for yy = 0, h - 1 do
    for xx = 0, w - 1 do
      local n = names[yy * w + xx + 1]
      if n then
        put(c, x + xx, y + yy, n)
      end
    end
  end
end

local function sprite(meta, name, variant, dir, frame)
  local s = assert(meta.sprites[name], "g5sheet: no sprite " .. name)
  local r = s.rects[variant][s.dirs and dir or "up"][frame]
  return s, r
end

-- Sorted keys of a table (a deterministic order; never pairs() order).
local function sorted(t)
  local out = {}
  for k in pairs(t) do
    out[#out + 1] = k
  end
  table.sort(out)
  return out
end

M.TINT_SPRITES = {
  { "sentinel", "enemy" },
  { "wasp", "enemy" },
  { "hammer", "enemy" },
  { "bastion", "s4" },
}

-- ctx = { pal, units = reader, items = reader } where a reader is
-- { meta = decoded atlas metadata, get = function(x, y) -> r, g, b, a (0..255) }.
-- Returns the canvas { w, h, px = { palette name ... } }.
function M.compose(ctx)
  local pal = ctx.pal
  local items, units = ctx.items, ctx.units
  local rows = #M.TINT_SPRITES
  local H = 8 + 28 + 8 + 32 + 8 + rows * 28 + 4
  local c = new_canvas(M.WIDTH, H, M.BG)
  local y = 1

  -- power-ups
  label(c, "POWER-UPS (2 PULSE FRAMES)", 2, y)
  y = y + 8
  local x = 2
  for _, kind in ipairs(sorted(items.meta.sprites.powerup.rects)) do
    for frame = 1, 2 do
      local s, r = sprite(items.meta, "powerup", kind, "up", frame)
      local names = classify(items, pal, r, s.w, s.h)
      fill(c, x, y, 22, 22, M.PANEL)
      blit(c, names, s.w, s.h, x + 1, y + 1)
      x = x + 22
    end
  end
  y = y + 28

  -- shield rings over a tank, and the HUD effect icons
  label(c, "SHIELD RING (3 FRAMES) / HUD EFFECT ICONS", 2, y)
  y = y + 8
  x = 2
  local tank_s, tank_r = sprite(units.meta, "sentinel", "enemy", "up", 1)
  local tank = classify(units, pal, tank_r, tank_s.w, tank_s.h)
  for frame = 1, 3 do
    local s, r = sprite(items.meta, "shield", "ring", "up", frame)
    fill(c, x, y, 28, 28, M.PANEL)
    blit(c, tank, tank_s.w, tank_s.h, x + 2, y + 2)
    blit(c, classify(items, pal, r, s.w, s.h), s.w, s.h, x + 2, y + 2)
    x = x + 30
  end
  x = x + 8
  for _, kind in ipairs(sorted(items.meta.sprites.hud_effect.rects)) do
    local s, r = sprite(items.meta, "hud_effect", kind, "up", 1)
    fill(c, x, y, 13, 13, M.PANEL)
    blit(c, classify(items, pal, r, s.w, s.h), s.w, s.h, x + 2, y + 2)
    x = x + 15
  end
  y = y + 32

  -- tints
  label(c, "TINTS: BASE / RED / WHITE / CRIMSON / ICE", 2, y)
  y = y + 8
  for _, e in ipairs(M.TINT_SPRITES) do
    local s, r = sprite(units.meta, e[1], e[2], "up", 1)
    local names, bands = classify(units, pal, r, s.w, s.h)
    x = 2
    fill(c, x, y, 26, 26, M.PANEL)
    blit(c, names, s.w, s.h, x + 1, y + 1)
    for _, ramp_name in ipairs({ "red", "white", "crimson", "ice" }) do
      x = x + 28
      fill(c, x, y, 26, 26, M.PANEL)
      blit(
        c,
        skin_flash.apply(names, bands, skin_flash.TINT_RAMPS[ramp_name]),
        s.w,
        s.h,
        x + 1,
        y + 1
      )
    end
    label(c, e[1] .. " " .. e[2], x + 32, y + 10)
    y = y + 28
  end
  return c
end

-- Raster bytes: RGBA8 of the canvas at an integer zoom (nearest neighbour).
function M.rgba(c, pal, zoom)
  assert(zoom >= 1 and zoom == math.floor(zoom), "g5sheet: integer zoom")
  local rows = {}
  for y = 0, c.h - 1 do
    local row = {}
    for x = 0, c.w - 1 do
      local col = assert(pal.rgb[c.px[y * c.w + x + 1]], "g5sheet: off-palette pixel")
      row[x + 1] = string.char(col[1], col[2], col[3], 255):rep(zoom)
    end
    local line = table.concat(row)
    for _ = 1, zoom do
      rows[#rows + 1] = line
    end
  end
  return c.w * zoom, c.h * zoom, table.concat(rows)
end

return M
