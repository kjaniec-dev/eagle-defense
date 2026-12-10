-- HUD drawing primitives shared by src/ui/hud.lua and src/ui/overlays.lua
-- (G3 R2; extracted unchanged in G5 so the overlays reuse them). Every
-- colour is a palette entry (palette.set) and every sprite is drawn at
-- integer pixels, so the frame stays palette-pure. Text goes through
-- src/ui/text (glyph by glyph, batched by LÖVE's automatic batching).
--
-- Text has two tiers (R2-05): primary values in the brightest tones and
-- secondary labels in one dimmer tier (M.LABEL) that still reads at >= 4.5 : 1
-- on the panel and well backgrounds. Every text draw names its role.

local atlas = require("src.render.atlas")
local palette = require("src.render.palette")
local text = require("src.ui.text")

local M = {}

-- Neutral secondary label tone (R2-05; was metal4, 2.6 : 1 on the panel).
M.LABEL = "metal5"

function M.box(list, name)
  for _, b in ipairs(list) do
    if b[1] == name then
      return b
    end
  end
end

function M.rect(lg, color, x, y, w, h)
  palette.set(lg, color)
  lg.rectangle("fill", x, y, w, h)
end

-- Secondary label (small face): a caption, counter name or hint.
function M.label(lg, s, x, y, color)
  return text.draw(lg, s, x, y, "small", color or M.LABEL, { role = "label" })
end

-- Primary value with the void drop shadow.
function M.value(lg, s, x, y, face, color)
  return text.draw(lg, s, x, y, face, color, { shadow = "void", role = "value" })
end

function M.value_right(lg, s, x_right, y, face, color)
  return text.draw_right(lg, s, x_right, y, face, color, { shadow = "void", role = "value" })
end

function M.value_center(lg, s, x_centre, y, face, color)
  return text.draw_center(lg, s, x_centre, y, face, color, { shadow = "void", role = "value" })
end

-- A sprite of the ui atlas (or `path`, e.g. atlas.ITEMS) at integer pixels.
function M.ui(lg, name, variant, x, y, path)
  lg.setColor(1, 1, 1, 1)
  path = path or atlas.UI
  lg.draw(atlas.image(path), atlas.quad(name, variant, "up", 1, path), x, y)
end

-- A recessed well: dark fill, shadowed top-left, lit bottom-right.
function M.well(lg, x, y, w, h)
  M.rect(lg, "void", x, y, w, h)
  M.rect(lg, "ink", x + 1, y + 1, w - 2, h - 2)
  M.rect(lg, "asph3", x + 1, y + h - 1, w - 1, 1)
  M.rect(lg, "asph3", x + w - 1, y + 1, 1, h - 1)
end

function M.divider(lg, x, y, w, f)
  M.rect(lg, "void", x, y, w, 1)
  M.rect(lg, "asph3", x, y + 1, w, 1)
  M.rect(lg, f.dim, x, y, 12, 1)
end

function M.pad(n, digits)
  local s = tostring(math.max(0, math.floor(n)))
  if #s > digits then
    return string.rep("9", digits)
  end
  return string.rep("0", digits - #s) .. s
end

-- A horizontal bar inside a well: `frac` 0..1 of the inner width w - 2
-- (whole pixels), fill colour `color`, a 1 px highlight `hi` on top.
function M.bar(lg, x, y, w, h, frac, color, hi)
  M.well(lg, x, y, w, h)
  local n = math.floor((w - 2) * math.max(0, math.min(1, frac)))
  if n > 0 then
    M.rect(lg, color, x + 1, y + 1, n, h - 2)
    if hi then
      M.rect(lg, hi, x + 1, y + 1, n, 1)
    end
  end
end

return M
