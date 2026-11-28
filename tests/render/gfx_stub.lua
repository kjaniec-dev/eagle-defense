-- A recording stand-in for the parts of `love.graphics` and
-- `love.filesystem` that src/render uses, so presentation code runs under
-- busted (no LÖVE). Files are read from the checkout; images report the
-- real PNG dimensions from the file header. Every graphics call is logged
-- with its arguments and the colour current at that moment.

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

-- Returns a stub { love = <the love table>, calls = {...}, counts = {...},
-- images = {...}, quads = {...}, clear(), sprite_draws(), sprite_of(quad) }.
-- `calls` logs every `draw` call in full (arguments, argument count and the
-- current colour); every other call is only counted by name in `counts` (a
-- frame of the terrain arena is thousands of rectangles).
function M.new()
  local counts = { rectangle = 0, clear = 0, print = 0, setFont = 0, setColor = 0, newFont = 0 }
  local rec = { calls = {}, counts = counts, images = {}, quads = {} }
  local color = { 1, 1, 1, 1 }

  local lg = {}
  function lg.newImage(path, settings, ...)
    assert(select("#", ...) == 0, "gfx_stub: unexpected newImage arguments")
    local bytes = assert(fs.read(path), "gfx_stub: cannot read " .. tostring(path))
    local w, h = png_dims(bytes)
    local img = { type = "Image", path = path, settings = settings, w = w, h = h }
    function img.setFilter(self, min, mag)
      self.filter = { min, mag }
    end
    function img.setWrap(self, u, v)
      self.wrap = { u, v }
    end
    function img.getPixelDimensions(self)
      return self.w, self.h
    end
    rec.images[#rec.images + 1] = img
    return img
  end
  function lg.newQuad(x, y, w, h, sw, sh)
    local q = { type = "Quad", x = x, y = y, w = w, h = h, sw = sw, sh = sh }
    rec.quads[#rec.quads + 1] = q
    return q
  end
  function lg.newFont()
    counts.newFont = counts.newFont + 1
    return { type = "Font", setFilter = function() end }
  end
  function lg.setColor(r, g, b, a)
    counts.setColor = counts.setColor + 1
    color[1], color[2], color[3], color[4] = r, g, b, a == nil and 1 or a
  end
  function lg.draw(...)
    local calls = rec.calls
    calls[#calls + 1] = {
      name = "draw",
      n = select("#", ...),
      args = { ... },
      color = { color[1], color[2], color[3], color[4] },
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

  -- Forgets the logged calls (long runs draw thousands of rectangles).
  function rec.clear()
    rec.calls = {}
  end

  -- Reverse lookup of the atlas rectangles: "x,y" -> { name, variant, dir, frame }.
  local by_rect
  function rec.sprite_of(quad)
    if not by_rect then
      by_rect = {}
      local meta = assert(serialize.decode(assert(fs.read("assets/sprites/units.lua"))))
      for name, s in pairs(meta.sprites) do
        for variant, dirs in pairs(s.rects) do
          for dir, frames in pairs(dirs) do
            for frame, r in ipairs(frames) do
              by_rect[r[1] .. "," .. r[2]] =
                { name = name, variant = variant, dir = dir, frame = frame }
            end
          end
        end
      end
    end
    return by_rect[quad.x .. "," .. quad.y]
  end

  -- The draw calls of atlas images with a quad, decoded:
  -- { sprite = {name, variant, dir, frame}, x, y, n (argument count), color }.
  function rec.sprite_draws(from)
    local out = {}
    for i = from or 1, #rec.calls do
      local c = rec.calls[i]
      if c.name == "draw" and type(c.args[1]) == "table" and c.args[1].type == "Image" then
        local q = c.args[2]
        out[#out + 1] = {
          sprite = q and q.type == "Quad" and rec.sprite_of(q) or nil,
          quad = q,
          x = c.args[3],
          y = c.args[4],
          n = c.n,
          color = c.color,
        }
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
