-- Bitmap text for the HUD (G3 R2): the original pixel font faces from the
-- ui atlas (tools/lib/artgen/ui.lua: big 5 x 7, small 3 x 5, bold 6 x 9
-- digits), drawn glyph by glyph at integer positions and tinted with an
-- exact palette colour (white texel x palette colour = that colour), so
-- text stays palette-pure. Lower case is drawn in upper case.

local atlas = require("src.render.atlas")
local palette = require("src.render.palette")

local M = {}

M.FACES = {
  big = { sprite = "glyph_big", w = 5, h = 7, advance = 6 },
  small = { sprite = "glyph_small", w = 3, h = 5, advance = 4 },
  num = { sprite = "glyph_num", w = 6, h = 9, advance = 7 },
}

-- Pixel width of `s` in a face (no trailing gap).
function M.width(s, face)
  local f = M.FACES[face]
  return #s * f.advance - (f.advance - f.w)
end

local function glyph(f, ch)
  local meta = atlas.sprite(f.sprite, atlas.UI)
  local v = "c" .. ch:byte()
  if meta.rects[v] then
    return v
  end
  v = "c" .. ch:upper():byte()
  if meta.rects[v] then
    return v
  end
  return nil
end

-- Draws `s` at (x, y) in palette colour `color`; opts.shadow names a
-- palette colour drawn 1 px down-right first; opts.role ("label", "value",
-- "decor") classifies HUD text for the contrast test and does not change
-- drawing. Returns the end x.
function M.draw(lg, s, x, y, face, color, opts)
  local f = M.FACES[face]
  local img = atlas.image(atlas.UI)
  if opts and opts.shadow then
    palette.set(lg, opts.shadow)
    for i = 1, #s do
      local v = glyph(f, s:sub(i, i))
      if v then
        lg.draw(img, atlas.quad(f.sprite, v, "up", 1, atlas.UI), x + (i - 1) * f.advance + 1, y + 1)
      end
    end
  end
  palette.set(lg, color)
  for i = 1, #s do
    local v = glyph(f, s:sub(i, i))
    if v then
      lg.draw(img, atlas.quad(f.sprite, v, "up", 1, atlas.UI), x + (i - 1) * f.advance, y)
    end
  end
  lg.setColor(1, 1, 1, 1)
  return x + M.width(s, face)
end

-- Centred variant: the text is centred on x_centre (G4 result overlay).
function M.draw_center(lg, s, x_centre, y, face, color, opts)
  return M.draw(lg, s, x_centre - math.floor(M.width(s, face) / 2), y, face, color, opts)
end

-- Right-aligned variant: the text ends at x_right.
function M.draw_right(lg, s, x_right, y, face, color, opts)
  return M.draw(lg, s, x_right - M.width(s, face), y, face, color, opts)
end

return M
