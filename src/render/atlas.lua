-- Sprite atlases built by `love tools/build_sprites` (G3-D1): the image
-- assets/sprites/<name>.png and its data-only quad metadata
-- assets/sprites/<name>.lua, decoded with src/core/serialize (never
-- dofile/load).
--
-- Graphics state (TECHNICAL_DESIGN §2, §8; G3 plan C2): every image is
-- loaded with an explicit pixel density of 1 texel per internal pixel,
-- nearest filtering, no mipmaps and clamp wrapping. Quads are built once
-- and cached.
--
-- Metadata: sprites[name] = { w, h, frames, dirs, variants = {...},
-- rects[variant][dir][frame] = { x, y } }; a sprite with dirs = false has
-- only the "up" images.

local serialize = require("src.core.serialize")

local M = {}

M.UNITS = "assets/sprites/units.lua"
M.TERRAIN = "assets/sprites/terrain.lua"
M.FX = "assets/sprites/fx.lua"
M.UI = "assets/sprites/ui.lua"
M.ITEMS = "assets/sprites/items.lua" -- G5 items atlas: power-up icons, shield, HUD effect icons

local cache = {}

-- Decodes and validates atlas metadata text. Returns the table, or raises.
function M.decode(text, path)
  assert(type(text) == "string", ("atlas: cannot read %s"):format(path))
  local meta, err = serialize.decode(text)
  assert(meta, ("atlas: %s: %s"):format(path, tostring(err)))
  assert(meta.format == 1, ("atlas: %s: unsupported format"):format(path))
  assert(type(meta.image) == "string", ("atlas: %s: image path missing"):format(path))
  assert(type(meta.sprites) == "table", ("atlas: %s: sprites missing"):format(path))
  return meta
end

local function load(path)
  local lg = love.graphics
  local meta = M.decode(love.filesystem.read(path), path)
  local image = lg.newImage(meta.image, { dpiscale = 1 })
  image:setFilter("nearest", "nearest")
  image:setWrap("clamp", "clamp")
  local iw, ih = image:getPixelDimensions()
  if iw ~= meta.width or ih ~= meta.height then
    image:release()
    error(
      ("atlas: %s is %dx%d, metadata says %dx%d"):format(
        meta.image,
        iw,
        ih,
        meta.width,
        meta.height
      )
    )
  end
  return { path = path, meta = meta, image = image, quads = {} }
end

-- The loaded atlas for a metadata path (default: the units atlas).
function M.get(path)
  path = path or M.UNITS
  local a = cache[path]
  if not a then
    a = load(path)
    cache[path] = a
  end
  return a
end

-- The atlas image (default: the units atlas).
function M.image(path)
  return M.get(path).image
end

-- Sprite metadata (w, h, frames, dirs, variants, ...).
function M.sprite(name, path)
  local s = M.get(path).meta.sprites[name]
  assert(s, ("atlas: unknown sprite %s"):format(tostring(name)))
  return s
end

-- The cached quad of one sprite image. `dir` is ignored for sprites without
-- directions; `frame` is 1-based.
function M.quad(name, variant, dir, frame, path)
  local a = M.get(path)
  local s = a.meta.sprites[name]
  assert(s, ("atlas: unknown sprite %s"):format(tostring(name)))
  if not s.dirs then
    dir = "up"
  end
  local key = ("%s/%s/%s/%d"):format(name, variant, dir, frame)
  local q = a.quads[key]
  if not q then
    local by_dir = s.rects[variant]
    assert(by_dir, ("atlas: sprite %s has no variant %s"):format(name, tostring(variant)))
    local frames = by_dir[dir]
    assert(frames, ("atlas: sprite %s has no direction %s"):format(name, tostring(dir)))
    local r = frames[frame]
    assert(r, ("atlas: sprite %s has no frame %s"):format(name, tostring(frame)))
    q = love.graphics.newQuad(r[1], r[2], s.w, s.h, a.meta.width, a.meta.height)
    a.quads[key] = q
  end
  return q
end

-- A cached quad for a sub-rectangle (sx, sy, w, h) of one sprite image
-- (sprites without directions; frame 1-based). Terrain cells sample 6 x 6
-- windows of field-sized textures this way.
function M.subquad(path, name, variant, frame, sx, sy, w, h)
  local a = M.get(path)
  local key = ("%s/%s/%d/%d,%d,%d,%d"):format(name, variant, frame, sx, sy, w, h)
  local q = a.quads[key]
  if not q then
    local s = a.meta.sprites[name]
    assert(s, ("atlas: unknown sprite %s"):format(tostring(name)))
    local by_dir = s.rects[variant]
    assert(by_dir, ("atlas: sprite %s has no variant %s"):format(name, tostring(variant)))
    local r = by_dir.up[frame]
    assert(r, ("atlas: sprite %s has no frame %s"):format(name, tostring(frame)))
    assert(
      sx >= 0 and sy >= 0 and sx + w <= s.w and sy + h <= s.h,
      "atlas: sub-rectangle outside sprite"
    )
    q = love.graphics.newQuad(r[1] + sx, r[2] + sy, w, h, a.meta.width, a.meta.height)
    a.quads[key] = q
  end
  return q
end

-- Drops the quads and image for this path. The environment owner releases
-- every dependent SpriteBatch before calling this.
function M.release(path)
  local a = cache[path]
  if a then
    cache[path] = nil
    for key, quad in pairs(a.quads) do
      quad:release()
      a.quads[key] = nil
    end
    a.image:release()
    a.image = nil
  end
end

-- Drops every loaded atlas (tests that swap the graphics backend).
function M.reset()
  cache = {}
end

return M
