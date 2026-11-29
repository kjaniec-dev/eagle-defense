-- A recording stand-in for the parts of `love.graphics` and
-- `love.filesystem` that src/render and src/ui use, so presentation code
-- runs under busted (no LÖVE). Files are read from the checkout; images
-- report the real PNG dimensions from the file header. Canvases, sprite
-- batches, scissor and blend modes are modelled as plain records.
--
-- Every `draw` call is logged with its arguments, argument count, the
-- current colour, the current canvas and the current blend mode; every
-- other call is counted by name in `counts`. `canvas_log` records every
-- setCanvas target in order, `blend_log` every blend mode set.

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")

local M = {}

local function png_dims(bytes)
  assert(bytes and bytes:sub(1, 8) == "\137PNG\r\n\26\n", "gfx_stub: not a PNG")
  local function u32(i)
    local a, b, c, d = bytes:byte(i, i + 3)
    return ((a * 256 + b) * 256 + c) * 256 + d
  end
  return u32(17), u32(21)
end

local function texture(kind, w, h, extra)
  local t = { type = kind, w = w, h = h }
  for k, v in pairs(extra or {}) do
    t[k] = v
  end
  function t.setFilter(self, min, mag)
    self.filter = { min, mag }
  end
  function t.setWrap(self, u, v)
    self.wrap = { u, v }
  end
  function t.getPixelDimensions(self)
    return self.w, self.h
  end
  function t.getDimensions(self)
    return self.w, self.h
  end
  function t.getWidth(self)
    return self.w
  end
  function t.getHeight(self)
    return self.h
  end
  function t.getDPIScale(self)
    return self.settings and self.settings.dpiscale or 1
  end
  return t
end

-- Returns a stub { love, calls, counts, images, quads, canvases, batches,
-- canvas_log, blend_log, clear(), sprite_draws(), sprite_of(quad, image) }.
function M.new()
  local counts = {
    rectangle = 0,
    clear = 0,
    print = 0,
    setFont = 0,
    setColor = 0,
    newFont = 0,
    setScissor = 0,
    newCanvas = 0,
    newSpriteBatch = 0,
  }
  local rec = {
    calls = {},
    counts = counts,
    images = {},
    quads = {},
    canvases = {},
    batches = {},
    canvas_log = {},
    blend_log = {},
  }
  local color = { 1, 1, 1, 1 }
  local current_canvas = nil
  local blend = "alpha"
  local scissor = nil

  local lg = {}
  function lg.newImage(path, settings, ...)
    assert(select("#", ...) == 0, "gfx_stub: unexpected newImage arguments")
    local bytes = assert(fs.read(path), "gfx_stub: cannot read " .. tostring(path))
    local w, h = png_dims(bytes)
    local img = texture("Image", w, h, { path = path, settings = settings })
    rec.images[#rec.images + 1] = img
    return img
  end
  function lg.newCanvas(w, h, settings)
    counts.newCanvas = counts.newCanvas + 1
    local c = texture("Canvas", w, h, { settings = settings, draws = 0 })
    rec.canvases[#rec.canvases + 1] = c
    return c
  end
  function lg.newQuad(x, y, w, h, sw, sh)
    local q = { type = "Quad", x = x, y = y, w = w, h = h, sw = sw, sh = sh }
    rec.quads[#rec.quads + 1] = q
    return q
  end
  function lg.newSpriteBatch(image, size, usage)
    counts.newSpriteBatch = counts.newSpriteBatch + 1
    local b = { type = "SpriteBatch", image = image, size = size, usage = usage, items = {} }
    function b.add(self, q, x, y, ...)
      assert(select("#", ...) == 0, "gfx_stub: SpriteBatch:add with rotation or scale")
      self.items[#self.items + 1] = { q, x, y }
      return #self.items
    end
    function b.clear(self)
      self.items = {}
    end
    function b.getCount(self)
      return #self.items
    end
    rec.batches[#rec.batches + 1] = b
    return b
  end
  function lg.newFont()
    counts.newFont = counts.newFont + 1
    return { type = "Font", setFilter = function() end }
  end
  function lg.setColor(r, g, b, a)
    counts.setColor = counts.setColor + 1
    color[1], color[2], color[3], color[4] = r, g, b, a == nil and 1 or a
  end
  function lg.getColor()
    return color[1], color[2], color[3], color[4]
  end
  function lg.setCanvas(c)
    current_canvas = c
    rec.canvas_log[#rec.canvas_log + 1] = c or "screen"
  end
  function lg.getCanvas()
    return current_canvas
  end
  function lg.setBlendMode(mode, alphamode)
    blend = mode
    rec.blend_log[#rec.blend_log + 1] = { mode, alphamode }
  end
  function lg.getBlendMode()
    return blend
  end
  function lg.setScissor(x, y, w, h)
    counts.setScissor = counts.setScissor + 1
    scissor = x and { x, y, w, h } or nil
  end
  function lg.getScissor()
    if scissor then
      return scissor[1], scissor[2], scissor[3], scissor[4]
    end
  end
  function lg.draw(...)
    local calls = rec.calls
    local target = current_canvas
    if target then
      target.draws = (target.draws or 0) + 1
    end
    calls[#calls + 1] = {
      name = "draw",
      n = select("#", ...),
      args = { ... },
      color = { color[1], color[2], color[3], color[4] },
      canvas = target,
      blend = blend,
      scissor = scissor,
    }
  end
  for _, name in ipairs({ "rectangle", "clear", "print", "setFont" }) do
    lg[name] = function()
      counts[name] = counts[name] + 1
    end
  end

  rec.love = {
    graphics = lg,
    filesystem = {
      read = function(path)
        return fs.read(path)
      end,
    },
  }

  -- Forgets the logged calls (long runs draw thousands of sprites).
  function rec.clear()
    rec.calls = {}
    rec.canvas_log = {}
    rec.blend_log = {}
  end

  -- Reverse lookup of atlas rectangles per atlas image path:
  -- "x,y" -> { atlas, name, variant, dir, frame }.
  local by_atlas = {}
  local function lookup(image_path)
    local meta_path = (image_path or "assets/sprites/units.png"):gsub("%.png$", ".lua")
    local by_rect = by_atlas[meta_path]
    if not by_rect then
      by_rect = {}
      local meta = assert(serialize.decode(assert(fs.read(meta_path))))
      local atlas_name = meta_path:match("([%w_]+)%.lua$")
      for name, s in pairs(meta.sprites) do
        for variant, dirs in pairs(s.rects) do
          for dir, frames in pairs(dirs) do
            for frame, r in ipairs(frames) do
              by_rect[r[1] .. "," .. r[2]] =
                { atlas = atlas_name, name = name, variant = variant, dir = dir, frame = frame }
            end
          end
        end
      end
      by_atlas[meta_path] = by_rect
    end
    return by_rect
  end
  function rec.sprite_of(quad, image)
    return lookup(image and image.path)[quad.x .. "," .. quad.y]
  end

  -- The draw calls of atlas images with a quad, decoded:
  -- { sprite = {atlas, name, variant, dir, frame}, x, y, n, color, canvas }.
  -- `atlas_name` (optional) keeps only draws from that atlas.
  function rec.sprite_draws(from, atlas_name)
    local out = {}
    for i = from or 1, #rec.calls do
      local c = rec.calls[i]
      if c.name == "draw" and type(c.args[1]) == "table" and c.args[1].type == "Image" then
        local q = c.args[2]
        local sprite = q and q.type == "Quad" and rec.sprite_of(q, c.args[1]) or nil
        if not atlas_name or (sprite and sprite.atlas == atlas_name) then
          out[#out + 1] = {
            sprite = sprite,
            quad = q,
            x = c.args[3],
            y = c.args[4],
            n = c.n,
            color = c.color,
            canvas = c.canvas,
          }
        end
      end
    end
    return out
  end

  -- The draw calls whose first argument has `type` (Canvas, SpriteBatch).
  function rec.draws_of(kind)
    local out = {}
    for _, c in ipairs(rec.calls) do
      if c.name == "draw" and type(c.args[1]) == "table" and c.args[1].type == kind then
        out[#out + 1] = c
      end
    end
    return out
  end

  return rec
end

-- Installs a stub as the global `love` and clears the render caches.
-- Returns the stub and a function that restores the previous global.
function M.install()
  local arena_view = require("src.render.arena_view")
  local stub = M.new()
  local previous = rawget(_G, "love")
  rawset(_G, "love", stub.love)
  arena_view.reset()
  return stub, function()
    rawset(_G, "love", previous)
    arena_view.reset()
  end
end

return M
