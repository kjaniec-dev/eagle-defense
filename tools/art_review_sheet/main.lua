-- luacheck: std luajit+love, globals love
-- G5 art review sheet (WP6b). From the repo root:
--
--   xvfb-run -a love tools/art_review_sheet [OUT.png]
--
-- Writes the review sheet at 1x to OUT.png (default
-- docs/evidence/G5/art/review_sheet.png) and at 3x to OUT-3x.png, and
-- prints one `ART SHEET OK` line with the SHA-256-free byte counts. The
-- composition is pure Lua (tools/lib/g5sheet.lua) from the built atlases
-- and the runtime's tint ramps, with no clock, no randomness and no GPU, so
-- repeated runs write identical bytes (tests/tools/g5sheet_spec.lua proves
-- the composition; running the tool twice and comparing the files proves
-- the PNG encoder). It is SANDBOX evidence of the art only (no rendering).
-- Exit status 0 = OK, 1 = failure.

local ROOT = love.filesystem.getWorkingDirectory()
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua;" .. package.path

local g5sheet = require("tools.lib.g5sheet")
local palette = require("src.render.palette")
local atlas = require("src.render.atlas")

local function read(path)
  local f = assert(io.open(ROOT .. "/" .. path, "rb"), "cannot read " .. path)
  local s = f:read("*a")
  f:close()
  return s
end

local function write(path, bytes)
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
end

local function reader(meta_path)
  local meta = atlas.decode(read(meta_path), meta_path)
  local img = love.image.newImageData(love.filesystem.newFileData(read(meta.image), meta.image))
  return {
    meta = meta,
    get = function(x, y)
      local r, g, b, a = img:getPixel(x, y)
      return math.floor(r * 255 + 0.5),
        math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5),
        math.floor(a * 255 + 0.5)
    end,
  }
end

local function png(w, h, rgba)
  local data = love.image.newImageData(w, h, "rgba8", rgba)
  return data:encode("png"):getString()
end

function love.load(args)
  local out = args[1] or (ROOT .. "/docs/evidence/G5/art/review_sheet.png")
  local pal = palette.decode(read(palette.PATH))
  local sheet = g5sheet.compose({
    pal = pal,
    units = reader(atlas.UNITS),
    items = reader(atlas.ITEMS),
  })
  local w1, h1, b1 = g5sheet.rgba(sheet, pal, 1)
  local w3, h3, b3 = g5sheet.rgba(sheet, pal, 3)
  os.execute('mkdir -p "' .. out:match("^(.*)/[^/]*$") .. '"')
  local p1 = png(w1, h1, b1)
  local p3 = png(w3, h3, b3)
  write(out, p1)
  write((out:gsub("%.png$", "") .. "-3x.png"), p3)
  print(("ART SHEET OK %dx%d (1x) %dx%d (3x) bytes=%d,%d"):format(w1, h1, w3, h3, #p1, #p3))
  os.exit(0)
end
