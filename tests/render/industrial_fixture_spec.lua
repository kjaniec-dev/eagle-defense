local lighting = require("config.lighting")
local profiles = require("config.presentation").ENVIRONMENTS
local lights = require("src.render.lights")
local plan = require("src.render.terrain_plan")

describe("Industrial fixtures (V4)", function()
  local function make_sites()
    local cells = {}
    for i = 1, plan.N * plan.N do
      cells[i] = plan.EMPTY
    end
    for r = 0, plan.N - 2, 4 do
      for c = 0, plan.N - 2, 4 do
        local i = r * plan.N + c + 1
        cells[i], cells[i + 1] = plan.STEEL, plan.STEEL
        cells[i + plan.N], cells[i + plan.N + 1] = plan.STEEL, plan.STEEL
      end
    end
    return cells
  end

  it(
    "uses at most six complete aligned plates, deterministically separated by three tiles",
    function()
      local cells = make_sites()
      local rule = profiles.industrial.fixtures
      local sites = plan.fixtures(cells, rule)
      assert.are.equal(6, #sites)
      assert.same(sites, plan.fixtures(cells, rule))
      for i, a in ipairs(sites) do
        assert.equal(3, a.x % 12)
        assert.equal(3, a.y % 12)
        for j = i + 1, #sites do
          local b = sites[j]
          assert.is_true((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 >= 72 ^ 2)
        end
      end
      for _, offset in ipairs({ 0, 1, plan.N, plan.N + 1 }) do
        local cell = sites[1].index + offset
        cells[cell] = plan.EMPTY
        for _, site in ipairs(plan.fixtures(cells, rule)) do
          assert.not_equal(sites[1].index, site.index)
        end
        cells[cell] = plan.STEEL
      end
    end
  )

  it("uses one steady light step and existing emissive stamp sizes in every flash mode", function()
    local cells = make_sites()
    local settings = {
      cells = cells,
      bullets = {},
      fx0 = 164,
      fy0 = 24,
      bloom = true,
      sources = lighting.sources,
      fixtures = plan.fixtures(cells, profiles.industrial.fixtures),
      fixture = lighting.environments.industrial.fixture,
    }
    local set, emissive = lights.stamp_set(lighting)
    assert.is_true(#set > 0)
    local have = {}
    for _, stamp in ipairs(set) do
      have[stamp[1] .. ":" .. stamp[2]] = true
    end
    assert.is_true(have["18:1"])
    assert.same({ 1, 2, 3, 4 }, emissive)
    local ls = lights.new()
    for _, preset in ipairs(lighting.order) do
      settings.preset = lighting.presets[preset]
      for _, flash in ipairs({ "full", "reduced", "off" }) do
        settings.flash = flash
        lights.collect(ls, settings)
        assert.are.equal(6, ls.n)
        assert.are.equal(12, ls.ne)
        for i = 1, ls.n do
          assert.are.equal(18, ls.lights[i].r)
          assert.are.equal(1, ls.lights[i].s)
        end
      end
    end
  end)
end)
