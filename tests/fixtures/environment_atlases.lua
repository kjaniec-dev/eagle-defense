-- Test-only, equal-size terrain atlases. Recolour the Classic ground within
-- its own palette group and move its rectangle to the brick slot. Both
-- differences are intentional so that stale images and stale UVs are visible.
local serialize = require("src.core.serialize")
local profiles = require("config.presentation").ENVIRONMENTS

local M = {}
M.NAMES = { "classic", "countryside", "industrial", "winter", "stronghold" }

local ground_colours = {
  countryside = "asph1",
  industrial = "asph2",
  winter = "asph3",
  stronghold = "asph4",
}

function M.install(backend, stage02_env)
  local read, new_image = backend.filesystem.read, backend.graphics.newImage
  local pal = require("src.render.palette").decode(read("assets/sprites/palette.lua"))
  local metadata, images = {}, {}
  for _, name in ipairs(M.NAMES) do
    local colour = ground_colours[name]
    if colour then
      local path = "tests/fixture_terrain_" .. name
      local meta = assert(serialize.decode((read(profiles.classic.terrain))))
      local ground = meta.sprites.ground.rects.classic.up[1]
      local brick = meta.sprites.brick.rects.classic.up[1]
      local swapped = { gx = ground[1], gy = ground[2], bx = brick[1], by = brick[2] }
      ground[1], ground[2], brick[1], brick[2] = brick[1], brick[2], ground[1], ground[2]
      for _, sprite in pairs(meta.sprites) do
        if sprite.rects.classic then
          sprite.rects[name], sprite.rects.classic = sprite.rects.classic, nil
          sprite.variants = { name }
        end
      end
      meta.image = path .. ".png"
      metadata[path .. ".lua"] = serialize.encode(meta)
      images[meta.image] = { rect = swapped, colour = assert(pal.rgb[colour]) }
      profiles[name] = { terrain = path .. ".lua", variant = name }
    end
  end
  backend.filesystem.read = function(path, ...)
    local bytes = metadata[path]
    if stage02_env and path == "levels/02.lua" then
      local stage = assert(serialize.decode((read(path))))
      stage.env = stage02_env
      bytes = serialize.encode(stage)
    end
    if bytes then
      return bytes, #bytes
    end
    return read(path, ...)
  end
  backend.graphics.newImage = function(source, ...)
    local fixture = images[source]
    if not fixture then
      return new_image(source, ...)
    end
    local original = backend.image.newImageData("assets/sprites/terrain.png")
    local w, h = original:getDimensions()
    local data = backend.image.newImageData(w, h)
    data:paste(original, 0, 0, 0, 0, w, h)
    local rect, c = fixture.rect, fixture.colour
    data:paste(original, rect.gx, rect.gy, rect.bx, rect.by, 312, 312)
    for y = rect.by, rect.by + 311 do
      for x = rect.bx, rect.bx + 311 do
        data:setPixel(x, y, c[1] / 255, c[2] / 255, c[3] / 255, 1)
      end
    end
    local img = new_image(data, ...)
    data:release()
    original:release()
    return img
  end
end

return M
