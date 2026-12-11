-- luacheck: std luajit+love, globals love
-- A small raster sheet on a LÖVE ImageData for the review panels: filled
-- boxes, small-face labels (tools/lib/pixfont) in palette colours, and crops
-- of real frames pasted at 1 texel per pixel. Everything is integer and
-- nearest; the layout maths (grids, captions, upscale) is the pure, tested
-- part in tools/lib/g5sheet.lua.

local pixfont = require("tools.lib.pixfont")
local palette = require("src.render.palette")
local g5sheet = require("tools.lib.g5sheet")

local M = {}

local Sheet = {}
Sheet.__index = Sheet

local function rgb(name)
  local c = palette.get().rgb[name]
  assert(c, "sheet: unknown palette colour " .. tostring(name))
  return c
end

-- A w x h sheet filled with the palette colour `bg`.
function M.new(w, h, bg)
  local c = rgb(bg or g5sheet.BG)
  local px = string.char(c[1], c[2], c[3], 255)
  local self = setmetatable({ w = w, h = h }, Sheet)
  self.data = love.image.newImageData(w, h, "rgba8", px:rep(w * h))
  return self
end

function Sheet:set(x, y, name)
  if x >= 0 and y >= 0 and x < self.w and y < self.h then
    local c = rgb(name)
    self.data:setPixel(x, y, c[1] / 255, c[2] / 255, c[3] / 255, 1)
  end
end

function Sheet:fill(x, y, w, h, name)
  local c = rgb(name)
  local r, g, b = c[1] / 255, c[2] / 255, c[3] / 255
  for yy = math.max(0, y), math.min(self.h, y + h) - 1 do
    for xx = math.max(0, x), math.min(self.w, x + w) - 1 do
      self.data:setPixel(xx, yy, r, g, b, 1)
    end
  end
end

-- A 1 px outline around the w x h box at (x, y).
function Sheet:outline(x, y, w, h, name)
  self:fill(x, y, w, 1, name)
  self:fill(x, y + h - 1, w, 1, name)
  self:fill(x, y, 1, h, name)
  self:fill(x + w - 1, y, 1, h, name)
end

-- Small-face label (upper-cased) at (x, y); returns its pixel width.
function Sheet:text(s, x, y, color)
  s = s:upper()
  pixfont.draw(function(px, py, col)
    self:set(px, py, col)
  end, s, x, y, "small", { color = color or g5sheet.LABEL })
  return pixfont.width(s, "small")
end

-- Pastes the w x h region (sx, sy) of the ImageData `src` at (dx, dy).
function Sheet:paste(src, sx, sy, w, h, dx, dy)
  assert(dx >= 0 and dy >= 0 and dx + w <= self.w and dy + h <= self.h, "sheet: paste outside")
  self.data:paste(src, dx, dy, sx, sy, w, h)
end

-- Raw RGBA8 bytes of the sheet.
function Sheet:bytes()
  return self.data:getString()
end

-- PNG bytes of the sheet at integer zoom `k` (nearest neighbour).
function Sheet:png(k)
  local bytes, w, h = self:bytes(), self.w, self.h
  if k ~= 1 then
    bytes, w, h = g5sheet.upscale(bytes, w, h, k)
  end
  return love.image.newImageData(w, h, "rgba8", bytes):encode("png"):getString()
end

-- ImageData crops: true when two equal-size regions are byte-identical.
function M.same_region(a, ax, ay, b, bx, by, w, h)
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local r1, g1, b1, a1 = a:getPixel(ax + x, ay + y)
      local r2, g2, b2, a2 = b:getPixel(bx + x, by + y)
      if r1 ~= r2 or g1 ~= g2 or b1 ~= b2 or a1 ~= a2 then
        return false
      end
    end
  end
  return true
end

return M
