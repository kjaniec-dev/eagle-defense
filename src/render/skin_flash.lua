-- Hit-flash silhouettes of skinned target dummies (G3 showcase, plan §8.4).
--
-- The frozen fx atlas has hit-flash sprites only for the target and the
-- emplacement, and the four atlases must not change (G3 §18.14,
-- frozen_rgba_sha256). A skinned dummy (Sentinel, Wasp, Hammer, Bastion
-- s1) therefore gets its flash derived at run time from the frozen units
-- atlas, by the same rule the art pipeline uses for the committed flashes
-- (tools/lib/artgen/fx.lua `hitflash`): the first track frame of each
-- direction, outline pixels (void, ink) kept, every other opaque pixel
-- lifted to a palette tone chosen by its luminance band. Frame 1 is the
-- full flash, frame 2 the reduced one (fx.hitflash_frame; flash "off" draws
-- none). Every output texel is a master-palette colour, so the shader-off
-- frame stays palette-pure (C2). tests/render/skin_flash_spec.lua proves
-- that this rule reproduces the committed target and emplacement flashes
-- texel for texel.
--
-- `derive` is pure; `get` builds (once per sprite and variant) a derived
-- renderer cache: one image of 4 directions x 2 frames, laid out left to
-- right (direction-major), and its quads. Nothing here touches the world.

local atlas = require("src.render.atlas")
local palette = require("src.render.palette")

local M = {}

M.DIRS = { "up", "right", "down", "left" }
M.FRAMES = 2
M.OUTLINE = { void = true, ink = true }
-- Luminance band (dark, mid, light) -> palette tone, per frame.
M.RAMPS = {
  { "steel5", "white", "white" }, -- 1: full
  { "steel3", "steel4", "steel5" }, -- 2: reduced
}

-- Luminance band 1..3 of an RGB colour (0..255), as in the art pipeline.
function M.band(r, g, b)
  local lum = r * 0.3 + g * 0.59 + b * 0.11
  return lum < 70 and 1 or (lum < 150 and 2 or 3)
end

-- The flash texels of one w x h source image. get(x, y) -> r, g, b, a
-- (bytes 0..255); pal = src/render/palette.decode output. Returns a
-- row-major list of palette names, false where transparent. Raises on a
-- source colour outside the palette.
function M.derive(get, w, h, pal, frame)
  local ramp = assert(M.RAMPS[frame], "skin_flash: frame 1 or 2")
  local by_rgb = {}
  for _, name in ipairs(pal.names) do
    local c = pal.rgb[name]
    by_rgb[c[1] .. "," .. c[2] .. "," .. c[3]] = name
  end
  local out = {}
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local r, g, b, a = get(x, y)
      local v = false
      if a ~= 0 then
        local name = by_rgb[r .. "," .. g .. "," .. b]
        assert(name, ("skin_flash: colour %d,%d,%d is not in the palette"):format(r, g, b))
        v = M.OUTLINE[name] and name or ramp[M.band(r, g, b)]
      end
      out[y * w + x + 1] = v
    end
  end
  return out
end

-- Column of (direction, frame) in the derived image.
function M.slot(dir, frame)
  for i, d in ipairs(M.DIRS) do
    if d == dir then
      return (i - 1) * M.FRAMES + frame - 1
    end
  end
  error("skin_flash: unknown direction " .. tostring(dir))
end

local cache = {}
local source -- the units atlas pixels (ImageData), read once

local function byte(v)
  return math.floor(v * 255 + 0.5)
end

-- The derived flash image of a units sprite variant (cached):
-- { image, quads = { [dir .. frame] = quad }, name, variant, w, h }.
function M.get(name, variant)
  local key = name .. "/" .. variant
  local e = cache[key]
  if e then
    return e
  end
  local s = atlas.sprite(name)
  local a = atlas.get()
  source = source or love.image.newImageData(a.meta.image)
  local pal = palette.get()
  local w, h = s.w, s.h
  local data = love.image.newImageData(w * #M.DIRS * M.FRAMES, h)
  for _, dir in ipairs(M.DIRS) do
    local r = s.rects[variant][s.dirs and dir or "up"][1]
    local function get(x, y)
      local R, G, B, A = source:getPixel(r[1] + x, r[2] + y)
      return byte(R), byte(G), byte(B), byte(A)
    end
    for f = 1, M.FRAMES do
      local px = M.derive(get, w, h, pal, f)
      local ox = M.slot(dir, f) * w
      for y = 0, h - 1 do
        for x = 0, w - 1 do
          local v = px[y * w + x + 1]
          if v then
            local c = pal.rgb[v]
            data:setPixel(ox + x, y, c[1] / 255, c[2] / 255, c[3] / 255, 1)
          end
        end
      end
    end
  end
  local image = love.graphics.newImage(data, { dpiscale = 1 })
  image:setFilter("nearest", "nearest")
  image:setWrap("clamp", "clamp")
  e = { image = image, quads = {}, by_quad = {}, name = name, variant = variant, w = w, h = h }
  local iw = w * #M.DIRS * M.FRAMES
  for _, dir in ipairs(M.DIRS) do
    for f = 1, M.FRAMES do
      local q = love.graphics.newQuad(M.slot(dir, f) * w, 0, w, h, iw, h)
      e.quads[dir .. f] = q
      e.by_quad[q] = { atlas = "skin_flash", name = "hitflash_" .. name, variant = dir, frame = f }
    end
  end
  cache[key] = e
  return e
end

-- Image and quad of the flash of `name`/`variant` facing `dir`, frame 1
-- (full) or 2 (reduced).
function M.quad(name, variant, dir, frame)
  local e = M.get(name, variant)
  return e.image, e.quads[dir .. frame]
end

-- What a derived image + quad shows (tests: the recording graphics stub),
-- or nil when the image is not a derived flash.
function M.describe(image, quad)
  for _, e in pairs(cache) do
    if e.image == image then
      return e.by_quad[quad]
    end
  end
  return nil
end

-- Drops the derived images (tests that swap the graphics backend).
function M.reset()
  cache = {}
  source = nil
end

return M
