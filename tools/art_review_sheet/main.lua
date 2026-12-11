-- luacheck: std luajit+love, globals love
-- G5 art review package (WP6b, G5_PLAN §8.7). From the repo root:
--
--   xvfb-run -a love tools/art_review_sheet [OUT_DIR]
--
-- Writes into OUT_DIR (default docs/evidence/G5/art) every panel of
-- tools/lib/g5sheet.lua PANELS, each at 1x and 3x (`-3x.png`), and README.md
-- (the index: what each panel shows and what to judge, the SHA-256 of every
-- file and the checks made while rendering). Extra arguments after OUT_DIR
-- name panel ids to render alone (no README then). SANDBOX evidence only
-- (Linux, Xvfb, software GL), never native. The panels are frames of the
-- real presentation (scenes.lua), pure crops with 1 texel per pixel; the PNG
-- bytes are deterministic, see tools/review_art_sheet.sh for the double run
-- that proves it.
--
-- Exit status 0 = OK, 1 = failure.

local ROOT = love.filesystem.getWorkingDirectory()
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua;" .. package.path

love.errorhandler = function(msg)
  print("ART SHEET FAIL " .. debug.traceback(tostring(msg), 2))
  return function()
    return 1
  end
end

love.graphics.setDefaultFilter("nearest", "nearest")
require("tools.art_review_sheet.rootfs").install(ROOT)

local g5sheet = require("tools.lib.g5sheet")
local palette = require("src.render.palette")
local atlas = require("src.render.atlas")
local panels = require("tools.art_review_sheet.panels")
local rootfs = require("tools.art_review_sheet.rootfs")

local function write(path, bytes)
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
end

local function reader(meta_path)
  local meta = atlas.decode(rootfs.read(meta_path), meta_path)
  local img = love.image.newImageData(meta.image)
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

local function hex(bytes)
  return love.data.encode("string", "hex", love.data.hash("sha256", bytes))
end

-- The static atlas sheet: pure composition, no renderer.
local function atlas_sheet()
  local pal = palette.get()
  local c = g5sheet.compose({
    pal = pal,
    units = reader(atlas.UNITS),
    items = reader(atlas.ITEMS),
  })
  local w1, h1, b1 = g5sheet.rgba(c, pal, 1)
  local w3, h3, b3 = g5sheet.rgba(c, pal, 3)
  return {
    [1] = {
      w = w1,
      h = h1,
      png = love.image.newImageData(w1, h1, "rgba8", b1):encode("png"):getString(),
    },
    [3] = {
      w = w3,
      h = h3,
      png = love.image.newImageData(w3, h3, "rgba8", b3):encode("png"):getString(),
    },
  }
end

function love.load(args)
  local out = args[1] or (ROOT .. "/docs/evidence/G5/art")
  if out:match("%.png$") then
    out = out:match("^(.*)/[^/]*$") or "."
  end
  os.execute('mkdir -p "' .. out .. '"')
  local only = {}
  for i = 2, #args do
    only[args[i]] = true
  end
  local checks, entries = {}, {}
  local function emit(panel, rasters)
    local e = { panel = panel, sizes = {}, sha = {} }
    for _, k in ipairs({ 1, 3 }) do
      local r = rasters[k]
      write(out .. "/" .. g5sheet.zoom_name(panel.file, k), r.png)
      e.sizes[k] = ("%dx%d"):format(r.w, r.h)
      e.sha[k] = hex(r.png)
    end
    entries[#entries + 1] = e
    print(
      ("ART PANEL %s %s sha256_1x=%s sha256_3x=%s"):format(panel.id, e.sizes[1], e.sha[1], e.sha[3])
    )
  end
  local function rasters_of(sh)
    return {
      [1] = { w = sh.w, h = sh.h, png = sh:png(1) },
      [3] = { w = sh.w * 3, h = sh.h * 3, png = sh:png(3) },
    }
  end
  for _, panel in ipairs(g5sheet.PANELS) do
    if not next(only) or only[panel.id] then
      if panel.id == "sheet" then
        emit(panel, atlas_sheet())
      elseif panels[panel.id] then
        emit(panel, rasters_of(panels[panel.id](checks)))
      end
    end
  end
  for _, c in ipairs(checks) do
    print("ART CHECK " .. c)
  end
  if not next(only) then
    write(out .. "/README.md", g5sheet.readme(entries, checks))
  end
  print(("ART SHEET OK panels=%d out=%s"):format(#entries, out))
  os.exit(0)
end
