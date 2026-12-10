-- The G5 art review sheet composition (tools/lib/g5sheet.lua): pure,
-- deterministic and palette-exact. The tool (tools/art_review_sheet) feeds
-- it the real atlases; here the atlas pixels are synthetic palette texels
-- over the real atlas metadata, so the layout and the determinism are
-- proven without LÖVE. The PNG byte identity of the tool is checked by
-- running it twice (see the tool's header).

local g5sheet = require("tools.lib.g5sheet")
local palette = require("src.render.palette")
local atlas = require("src.render.atlas")
local hash = require("src.core.hash")
local fs = require("tools.lib.fs")

local pal = palette.decode(fs.read(palette.PATH))

local function reader(path)
  local meta = atlas.decode(fs.read(path), path)
  local n = #pal.names
  return {
    meta = meta,
    get = function(x, y)
      if (x + y) % 5 == 0 then
        return 0, 0, 0, 0
      end
      local c = pal.rgb[pal.names[(x * 7 + y * 13) % n + 1]]
      return c[1], c[2], c[3], 255
    end,
  }
end

local function ctx()
  return { pal = pal, units = reader(atlas.UNITS), items = reader(atlas.ITEMS) }
end

describe("g5sheet", function()
  it("composes the same canvas every time", function()
    local a = g5sheet.compose(ctx())
    local b = g5sheet.compose(ctx())
    assert.are.same(a, b)
    local _, _, bytes_a = g5sheet.rgba(a, pal, 1)
    local _, _, bytes_b = g5sheet.rgba(b, pal, 1)
    assert.are.equal(hash.string(bytes_a), hash.string(bytes_b))
  end)

  it("uses palette colours only and has the documented size", function()
    local c = g5sheet.compose(ctx())
    assert.are.equal(g5sheet.WIDTH, c.w)
    assert.are.equal(#c.px, c.w * c.h)
    for i = 1, #c.px do
      assert.is_truthy(pal.rgb[c.px[i]], "off-palette pixel " .. i)
    end
  end)

  it("the 3x raster is the exact nearest-neighbour upscale of the 1x raster", function()
    local c = g5sheet.compose(ctx())
    local w1, h1, b1 = g5sheet.rgba(c, pal, 1)
    local w3, h3, b3 = g5sheet.rgba(c, pal, 3)
    assert.are.equal(w1 * 3, w3)
    assert.are.equal(h1 * 3, h3)
    assert.are.equal(w3 * h3 * 4, #b3)
    for _, p in ipairs({ { 0, 0 }, { 17, 33 }, { w1 - 1, h1 - 1 }, { 100, 120 } }) do
      local o1 = (p[2] * w1 + p[1]) * 4 + 1
      for dy = 0, 2 do
        for dx = 0, 2 do
          local o3 = ((p[2] * 3 + dy) * w3 + p[1] * 3 + dx) * 4 + 1
          assert.are.equal(b1:sub(o1, o1 + 3), b3:sub(o3, o3 + 3))
        end
      end
    end
    assert.has_error(function()
      g5sheet.rgba(c, pal, 1.5)
    end)
  end)
end)
