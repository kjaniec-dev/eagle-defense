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

  describe("the consolidated review package", function()
    it("lists every panel once, with a PNG name and something to judge", function()
      local ids, files = {}, {}
      for _, p in ipairs(g5sheet.PANELS) do
        assert.is_nil(ids[p.id], "duplicate id " .. p.id)
        assert.is_nil(files[p.file], "duplicate file " .. p.file)
        ids[p.id], files[p.file] = true, true
        assert.is_truthy(p.file:match("^review_[%w_]+%.png$"), p.file)
        assert.is_true(#p.title > 0 and #p.judge > 40)
      end
      for _, id in ipairs({ "items", "cues", "shovel", "hud", "overlays", "worst" }) do
        assert.is_true(ids[id], "missing panel " .. id)
      end
    end)

    it("has a builder in the tool for every panel but the pure atlas sheet", function()
      local src = fs.read("tools/art_review_sheet/panels.lua")
      for _, p in ipairs(g5sheet.PANELS) do
        if p.id ~= "sheet" then
          assert.is_truthy(src:find("function M." .. p.id .. "(checks)", 1, true), p.id)
        end
      end
    end)

    it("names the zoomed files", function()
      assert.are.equal("review_items.png", g5sheet.zoom_name("review_items.png", 1))
      assert.are.equal("review_items-3x.png", g5sheet.zoom_name("review_items.png", 3))
    end)

    it("lays out a grid inside its reported extent", function()
      local g = g5sheet.grid(7, 3, 10, 6, 2, 4, 5)
      assert.are.equal(7, #g.cells)
      assert.are.same({ 4, 5 }, g.cells[1])
      assert.are.same({ 4 + 2 * 12, 5 }, g.cells[3])
      assert.are.same({ 4, 5 + 2 * 8 }, g.cells[7])
      assert.are.equal(4 + 2 * 12 + 10, g.w)
      assert.are.equal(5 + 2 * 8 + 6, g.h)
      for _, c in ipairs(g.cells) do
        assert.is_true(c[1] + 10 <= g.w and c[2] + 6 <= g.h)
      end
      assert.has_error(function()
        g5sheet.grid(1, 0, 1, 1, 0, 0, 0)
      end)
    end)

    it("upscales RGBA bytes by nearest neighbour", function()
      local px = {
        string.char(1, 2, 3, 255),
        string.char(4, 5, 6, 255),
        string.char(7, 8, 9, 255),
        string.char(10, 11, 12, 255),
      }
      local out, w, h = g5sheet.upscale(table.concat(px), 2, 2, 3)
      assert.are.equal(6, w)
      assert.are.equal(6, h)
      assert.are.equal(6 * 6 * 4, #out)
      local function at(x, y)
        local o = (y * w + x) * 4 + 1
        return out:sub(o, o + 3)
      end
      for y = 0, 5 do
        for x = 0, 5 do
          assert.are.equal(px[math.floor(y / 3) * 2 + math.floor(x / 3) + 1], at(x, y))
        end
      end
      local same = g5sheet.upscale(table.concat(px), 2, 2, 1)
      assert.are.equal(table.concat(px), same)
      assert.has_error(function()
        g5sheet.upscale(table.concat(px), 2, 2, 2.5)
      end)
      assert.has_error(function()
        g5sheet.upscale("abc", 2, 2, 1)
      end)
    end)

    it("writes a deterministic README that keeps the sandbox caveat", function()
      local entries = {}
      for i, p in ipairs(g5sheet.PANELS) do
        entries[i] = {
          panel = p,
          sizes = { [1] = "10x10", [3] = "30x30" },
          sha = { [1] = ("%064x"):format(i), [3] = ("%064x"):format(i + 100) },
        }
      end
      local a = g5sheet.readme(entries, { "one check", "another check" })
      local b = g5sheet.readme(entries, { "one check", "another check" })
      assert.are.equal(a, b)
      assert.is_truthy(
        a:find("Sandbox evidence only", 1, true) or a:find("**Sandbox evidence only.**", 1, true)
      )
      assert.is_truthy(a:find("NOT native rendering", 1, true))
      for _, p in ipairs(g5sheet.PANELS) do
        assert.is_truthy(a:find("`" .. p.file .. "`", 1, true), p.file)
        assert.is_truthy(a:find("`" .. g5sheet.zoom_name(p.file, 3) .. "`", 1, true), p.file)
      end
      assert.is_truthy(a:find("- one check", 1, true))
    end)
  end)
end)
