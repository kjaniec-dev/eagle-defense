local lighting = require("config.lighting")
local profiles = require("config.presentation").ENVIRONMENTS
local lights = require("src.render.lights")
local plan = require("src.render.terrain_plan")

local function field(fill)
  local cells = {}
  for i = 1, plan.N * plan.N do
    cells[i] = fill
  end
  return cells
end

local function block(cells, c, r, material)
  local i = r * plan.N + c + 1
  for _, offset in ipairs({ 0, 1, plan.N, plan.N + 1 }) do
    cells[i + offset] = material
  end
  return i
end

describe("Winter terrain and Stronghold fixtures", function()
  it("rims every snow-facing ice edge and places at most one glint per four ice cells", function()
    local cells = field(plan.EMPTY)
    for r = 2, 8, 2 do
      for c = 4, 10, 2 do
        block(cells, c, r, plan.ICE)
      end
    end
    cells[2] = plan.ICE -- a single cell must be rimmed but cannot host a glint
    for _, site in ipairs({ { 1, 0, 4 }, { 4, 2, 2 }, { 7, 2, 1 }, { 11, 9, 2 }, { 7, 7, 0 } }) do
      local count = 0
      for _, op in ipairs(plan.static_ops(cells, cells, site[1], site[2], nil, "winter")) do
        count = count + (op.s == "ice_edge" and 1 or 0)
      end
      assert.equal(site[3], count)
    end
    local glints = {}
    for tick = 0, plan.GLINT_PERIOD - 1 do
      for _, op in ipairs(plan.animated_ops(cells, tick, nil, "winter")) do
        if op.s == "glint" then
          glints[math.floor(op.x / 6) .. ":" .. math.floor(op.y / 6)] = true
        end
      end
    end
    local count = 0
    for _ in pairs(glints) do
      count = count + 1
    end
    assert.equal(16, count)
    assert.is_nil(glints["1:0"])
  end)

  it("anchors only to intact aligned steel and empty-facing brick", function()
    local cells = field(plan.WATER)
    local rule = profiles.stronghold.fixtures
    local brick = block(cells, 4, 4, plan.BRICK)
    local steel = block(cells, 20, 20, plan.STEEL)
    assert.equal(steel, plan.fixtures(cells, rule)[1].index)
    cells[brick - plan.N - 1] = plan.EMPTY -- diagonal is insufficient
    assert.equal(1, #plan.fixtures(cells, rule))
    cells[brick - plan.N] = plan.EMPTY
    local sites = plan.fixtures(cells, rule)
    assert.equal(2, #sites)
    assert.same(sites, plan.fixtures(cells, rule))
    cells[brick + 1] = plan.EMPTY
    sites = plan.fixtures(cells, rule)
    assert.equal(1, #sites)
    assert.equal(steel, sites[1].index)
  end)

  it("bounds and separates a dense field of mixed fixture anchors", function()
    local cells = field(plan.EMPTY)
    for r = 0, 49, 4 do
      for c = 0, 49, 4 do
        block(cells, c, r, c % 8 == 0 and plan.STEEL or plan.BRICK)
      end
    end
    local sites = plan.fixtures(cells, profiles.stronghold.fixtures)
    assert.equal(6, #sites)
    for i, site in ipairs(sites) do
      for j = i + 1, #sites do
        local other = sites[j]
        assert.is_true((site.x - other.x) ^ 2 + (site.y - other.y) ^ 2 >= 72 ^ 2)
      end
    end
  end)

  it("keeps the flame clock and the light clock within their approved limits", function()
    local rule = profiles.stronghold.fixtures
    local q = {
      cells = field(plan.EMPTY),
      bullets = {},
      fx0 = 164,
      fy0 = 24,
      bloom = true,
      sources = lighting.sources,
      preset = lighting.presets.cinematic,
      fixture = lighting.environments.stronghold.fixture,
      fixture_kind = rule.sprite,
      fixtures = { { x = 3, y = 3 } },
    }
    local stamps = lights.new()
    for _, flash in ipairs({ "full", "reduced", "off" }) do
      q.flash = flash
      for tick = 0, 95 do
        q.tick = tick
        local frame = plan.fixture_frame(rule, q.tick, q.flash)
        assert.equal(flash == "off" and 1 or math.floor(tick / 12) % 3 + 1, frame)
        lights.collect(stamps, q)
        assert.equal(1, stamps.n)
        assert.equal(2, stamps.ne)
        assert.equal(18, stamps.lights[1].r)
        assert.equal(flash == "full" and tick % 32 < 16 and 2 or 1, stamps.lights[1].s)
      end
    end
  end)
end)
