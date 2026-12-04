-- The classification frame composed on the CPU from the built atlas and the
-- runtime plan (tools/lib/terrainsheet.lua) classifies back to w.cells,
-- cell for cell: both arenas, every water frame and glint phase, and fields
-- with partial brick and steel destruction (G3_PLAN §6, C4). The real-app
-- GPU path is checked by tools/render_check.sh.

local artbuild = require("tools.lib.artbuild")
local terrainsheet = require("tools.lib.terrainsheet")
local terrain_class = require("src.render.terrain_class")
local palette = require("src.render.palette")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local fs = require("tools.lib.fs")
local terrain = require("src.sim.terrain")

local C = terrain.CODE

describe("terrain classification frame (CPU composition)", function()
  local out = artbuild.build(function(p)
    return fs.read(p)
  end)
  local pal = palette.decode(fs.read("assets/sprites/palette.lua"))
  local map = terrain_class.owner_map(pal)
  local function check(cells, orig, tick)
    local g = terrainsheet.field(out, cells, orig, tick)
    local function px(x, y)
      local c = out.palette.colors[g.px[y * g.w + x + 1]]
      return c.r, c.g, c.b
    end
    return terrain_class.compare(map, px, cells)
  end

  local function arena(name)
    local built = level.load_arena(name, levels.read_arena)
    local cells = {}
    for i, v in ipairs(built.cells) do
      cells[i] = v
    end
    return cells
  end

  for _, name in ipairs({ "g1_arena", "g2_terrain", "g3_showcase" }) do
    it(name .. ": every cell at every water frame and glint phase", function()
      local cells = arena(name)
      for tick = 0, 150, 9 do
        local bad = check(cells, cells, tick)
        assert.are.equal(
          0,
          #bad,
          ("tick %d: %d mismatches, first cell %s"):format(tick, #bad, bad[1] and bad[1][1] or "-")
        )
      end
    end)
  end

  it("partial destruction: chipped brick, removed steel plates, single cells", function()
    local orig = arena("g2_terrain")
    local cells = {}
    for i, v in ipairs(orig) do
      cells[i] = v
    end
    -- knock out every third brick cell and every other steel plate
    local k = 0
    for i, v in ipairs(cells) do
      if v == C.brick then
        k = k + 1
        if k % 3 == 0 then
          cells[i] = C.empty
        end
      end
    end
    for r = 0, 50, 2 do
      for c = 0, 50, 4 do
        local i = r * 52 + c + 1
        if cells[i] == C.steel then
          for _, d in ipairs({ 0, 1, 52, 53 }) do
            cells[i + d] = C.empty
          end
        end
      end
    end
    local bad = check(cells, orig, 37)
    assert.are.equal(0, #bad, ("%d mismatches"):format(#bad))
  end)

  it("a stale frame is caught: classifying the old field against new cells fails", function()
    local orig = arena("g2_terrain")
    local cells = {}
    for i, v in ipairs(orig) do
      cells[i] = v == C.brick and C.empty or v
    end
    local g = terrainsheet.field(out, orig, orig, 0) -- drawn before the destruction
    local function px(x, y)
      local c = out.palette.colors[g.px[y * g.w + x + 1]]
      return c.r, c.g, c.b
    end
    assert.is_true(#terrain_class.compare(map, px, cells) > 100)
  end)
end)
