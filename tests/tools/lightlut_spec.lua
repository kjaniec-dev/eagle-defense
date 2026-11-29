-- The palette-ramp light LUT (G3_PLAN §10.3, C2; R3): built from the real
-- master palette and art/src/light_ramps.lua. The committed PNG is compared
-- with the rebuild (decoded RGBA) by `make art-check`.

local lightlut = require("tools.lib.lightlut")
local artrules = require("tools.lib.artrules")
local spritec = require("tools.lib.spritec")
local fs = require("tools.lib.fs")

local pal = spritec.parse_gpl(assert(fs.read("art/palette.gpl")))
local text = assert(fs.read(lightlut.PATH))

local function at(grid, col, row)
  return grid.px[row * grid.w + col]
end

describe("light LUT", function()
  local grid = lightlut.build(text, pal)

  it("is 48 x 8 with every texel a master-palette index", function()
    assert.are.equal(48, grid.w)
    assert.are.equal(8, grid.h)
    assert.are.equal(48 * 8, #grid.px)
    for _, v in ipairs(grid.px) do
      assert.is_true(v >= 1 and v <= #pal.colors)
    end
  end)

  it("row 3 is the palette itself (neutral light is the identity)", function()
    for i = 1, #pal.colors do
      assert.are.equal(i, at(grid, i, 3))
    end
  end)

  it("never brightens the outline colours (silhouettes keep their dark outline)", function()
    local void, ink = pal.index.void, pal.index.ink
    for row = 3, 7 do
      assert.are.equal(void, at(grid, void, row))
      assert.are.equal(ink, at(grid, ink, row))
    end
    assert.are.equal(void, at(grid, ink, 2))
  end)

  it("never gets darker as the light level rises, and every other colour can change", function()
    for i, c in ipairs(pal.colors) do
      local prev = -1
      local distinct = {}
      for row = 0, 7 do
        local lum = artrules.luminance(pal.colors[at(grid, i, row)])
        assert.is_true(
          lum >= prev - 1e-9,
          c.name .. " row " .. row .. " darker than row " .. (row - 1)
        )
        prev = lum
        distinct[at(grid, i, row)] = true
      end
      local n = 0
      for _ in pairs(distinct) do
        n = n + 1
      end
      assert.is_true(n >= 2 or c.name == "void", c.name .. " is never lit or shaded")
    end
  end)

  it("never lights a terrain colour out of its family into a reserved faction hue", function()
    -- faction sprites (gold, teal, steel, violet, warm effects) light within
    -- their own family, and the approved brick/water exceptions stay inside
    -- their own chains; a terrain colour that leaves its chain (below/above)
    -- must never land in a reserved hue (ART_DIRECTION §2.2)
    local data = require("src.core.serialize").decode(text)
    local terrain_chain = { grey = true, brick = true, water = true, leaf = true, ice = true }
    local terrain_colour = {}
    for _, ch in ipairs(data.chains) do
      for _, name in ipairs(ch.colors) do
        terrain_colour[name] = terrain_chain[ch.name] and ch or nil
      end
    end
    for i, c in ipairs(pal.colors) do
      local own = artrules.reserved_hue(c)
      if not terrain_colour[c.name] then
        goto continue
      end
      for row = 0, 7 do
        local lit = pal.colors[at(grid, i, row)]
        local band = artrules.reserved_hue(lit)
        local inside = false
        for _, name in ipairs(terrain_colour[c.name].colors) do
          inside = inside or name == lit.name
        end
        if band and band ~= own and not inside then
          error(("%s row %d -> %s (%s)"):format(c.name, row, lit.name, band))
        end
      end
      ::continue::
    end
  end)

  it("rejects chains that miss a colour or list one twice", function()
    local missing = text:gsub('"violet2", ', "", 1):gsub('"violet2"', "", 1)
    assert.has_error(function()
      lightlut.build(missing, pal)
    end)
    local twice = text:gsub('colors = { "ice2", "ice3" }', 'colors = { "ice2", "ice3", "foam" }', 1)
    assert.has_error(function()
      lightlut.build(twice, pal)
    end)
  end)

  it("steps continue into the below/above lists, then clamp", function()
    local data = require("src.core.serialize").decode(text)
    local home = lightlut.homes(data.chains, pal)
    assert.are.equal("asph4", lightlut.step(home, "asph3", 1))
    assert.are.equal("ink", lightlut.step(home, "asph1", -1))
    assert.are.equal("ink", lightlut.step(home, "ink", 3))
    assert.are.equal("steel4", lightlut.step(home, "metal5", 1))
    assert.are.equal("white", lightlut.step(home, "metal5", 9))
    assert.are.equal("void", lightlut.step(home, "void", -3))
    assert.are.equal("brick5", lightlut.step(home, "brick5", 4))
    assert.are.equal("steel3", lightlut.step(home, "ice2", -1))
  end)
end)
