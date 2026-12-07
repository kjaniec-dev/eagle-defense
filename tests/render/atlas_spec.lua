-- Sprite atlas loader (G3 plan §7.1, C2): explicit pixel density 1,
-- nearest filtering, clamp, data-only metadata, cached quads that match
-- the generated rectangles.

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local pres = require("config.presentation")
local atlas = require("src.render.atlas")
local gfx_stub = require("tests.render.gfx_stub")

local META = assert(serialize.decode(assert(fs.read("assets/sprites/units.lua"))))

describe("render.atlas", function()
  local stub, restore
  before_each(function()
    stub, restore = gfx_stub.install()
  end)
  after_each(function()
    restore()
  end)

  it("loads the units atlas at dpiscale 1 with nearest filtering and clamp", function()
    local img = atlas.image()
    assert.are.equal(1, #stub.images)
    assert.are.equal(META.image, img.path)
    assert.are.same({ dpiscale = 1 }, img.settings) -- no mipmaps, explicit density
    assert.are.same({ "nearest", "nearest" }, img.filter)
    assert.are.same({ "clamp", "clamp" }, img.wrap)
    assert.are.same({ META.width, META.height }, { img.w, img.h }) -- the PNG matches its metadata
    assert.are.equal(img, atlas.image()) -- loaded once
    assert.are.equal(1, #stub.images)
  end)

  it("builds each quad from the generated rectangle and caches it", function()
    local q = atlas.quad("lancer", "p2", "left", 3)
    local r = META.sprites.lancer.rects.p2.left[3]
    assert.are.same(
      { r[1], r[2], 24, 24, META.width, META.height },
      { q.x, q.y, q.w, q.h, q.sw, q.sh }
    )
    assert.are.equal(q, atlas.quad("lancer", "p2", "left", 3))
    assert.are.equal(1, #stub.quads)
  end)

  it("uses the up image for sprites without directions", function()
    local r = META.sprites.target.rects.neutral.up[1]
    for _, dir in ipairs({ "up", "down", "left", "right" }) do
      local q = atlas.quad("target", "neutral", dir, 1)
      assert.are.same({ r[1], r[2] }, { q.x, q.y })
    end
  end)

  it("refuses unknown sprites, variants, directions and frames", function()
    assert.has_error(function()
      atlas.quad("nope", "p1", "up", 1)
    end)
    assert.has_error(function()
      atlas.quad("lancer", "p3", "up", 1)
    end)
    assert.has_error(function()
      atlas.quad("lancer", "p1", "north", 1)
    end)
    assert.has_error(function()
      atlas.quad("lancer", "p1", "up", 4)
    end)
  end)

  it("has the sprites the arenas draw, each exactly one 24 px tank box", function()
    local want = {
      lancer = { variants = { "p1", "p2" }, frames = 3, dirs = true },
      emplacement = { variants = { "neutral" }, frames = 1, dirs = true },
      target = { variants = { "neutral" }, frames = 1, dirs = false },
    }
    for name, w in pairs(want) do
      local s = atlas.sprite(name)
      assert.are.same({ pres.TILE_PX, pres.TILE_PX }, { s.w, s.h }, name)
      assert.are.same(w.variants, s.variants, name)
      assert.are.equal(w.frames, s.frames, name)
      assert.are.equal(w.dirs, s.dirs, name)
      for _, v in ipairs(s.variants) do
        for _, dir in ipairs(w.dirs and { "up", "right", "down", "left" } or { "up" }) do
          assert.are.equal(w.frames, #s.rects[v][dir], name .. " " .. v .. " " .. dir)
        end
      end
    end
  end)

  it("rejects metadata that is not data-only", function()
    assert.has_error(function()
      atlas.decode("return { format = 1, image = os.getenv('HOME'), sprites = {} }", "x.lua")
    end)
    assert.has_error(function()
      atlas.decode(nil, "missing.lua")
    end)
  end)
end)
