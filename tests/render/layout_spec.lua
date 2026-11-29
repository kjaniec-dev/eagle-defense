-- Render layers and terrain cells (G2 plan §8, G2-D5): the forest layer is
-- drawn after tanks and bullets, cells are exactly 6 px at 24 px tiles and
-- 8 px at 32 px, and presentation never mutates the world.

local layout = require("src.render.layout")
local sim = require("src.sim.sim")
local H = require("tests.sim.helpers")

local function terrain_world()
  local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
  local kinds = { "block", "brick", "steel", "water", "forest", "ice" }
  for i, k in ipairs(kinds) do
    H.fill(w, i * 4, 10, i * 4 + 1, 11, k)
  end
  H.fill(w, 24, 40, 27, 43, "forest") -- over P1 (x 1536..1792, y 2560..2816)
  H.add_bullet(w, 1, 1600, 2600, "up", 17)
  return w
end

describe("render.layout layers", function()
  it("draws ground, tanks, bullets, forest, effects, HUD in that order", function()
    assert.are.same({ "ground", "tanks", "bullets", "forest", "effects", "hud" }, layout.G2_LAYERS)
    local pos = {}
    for i, name in ipairs(layout.LAYERS) do
      pos[name] = i
    end
    assert.is_true(pos.forest > pos.tanks and pos.forest > pos.bullets)
    assert.is_true(pos.ground < pos.tanks)
  end)

  it("puts forest cells on their own layer and every other type on the ground layer", function()
    local view = layout.build(terrain_world(), 24, 0, 0)
    local ground, forest = {}, 0
    for _, c in ipairs(view.cells) do
      ground[c.kind] = (ground[c.kind] or 0) + 1
    end
    for _, c in ipairs(view.forest) do
      assert.are.equal("forest", c.kind)
      forest = forest + 1
    end
    assert.are.same({ block = 4, brick = 4, steel = 4, water = 4, ice = 4 }, ground)
    assert.are.equal(4 + 16, forest)
    -- the forest over P1 covers its tank and its bullet
    assert.are.equal(2, #view.tanks) -- P1 and P2 present
    assert.are.equal(1, #view.bullets)
  end)

  for _, case in ipairs({ { 24, 6 }, { 32, 8 } }) do
    it(("draws every cell as exactly %d px at %d px tiles"):format(case[2], case[1]), function()
      local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
      for i = 1, #w.cells do
        w.cells[i] = 2 -- brick everywhere (layout does not check overlaps)
      end
      local view = layout.build(w, case[1], 164, 24)
      assert.are.equal(52 * 52, #view.cells)
      for _, c in ipairs(view.cells) do
        assert(c.w == case[2] and c.h == case[2], "cell size")
        assert(c.x == 164 + c.col * case[2] and c.y == 24 + c.row * case[2], "cell position")
      end
    end)
  end

  it("never mutates the world, at either tile size", function()
    local w = terrain_world()
    local before = sim.hash(w)
    for _, px in ipairs({ 24, 32 }) do
      layout.build(w, px, 0, 0)
    end
    assert.are.equal(before, sim.hash(w))
  end)
end)

describe("render.arena_view painters", function()
  local gfx_stub = require("tests.render.gfx_stub")
  local presentation = require("src.render.presentation")
  local plan = require("src.render.terrain_plan")

  local function draw_ctx(w)
    local edit = require("src.app.tuning_edit").new(require("src.sim.tuning").load())
    return {
      world = w,
      pres = presentation.new(w),
      counts = { shots = 0, cancels = 0, destroyed = 0 },
      edit = edit,
      modified = false,
      title = "TEST",
    }
  end

  it("paints the layers in layout.LAYERS order, forest after tanks and bullets", function()
    local stub, restore = gfx_stub.install()
    local view = require("src.render.arena_view")
    local order = {}
    local real = {}
    for name, fn in pairs(view.PAINTERS) do
      real[name] = fn
      view.PAINTERS[name] = function(d)
        order[#order + 1] = name
        return fn(d)
      end
    end
    local w = terrain_world()
    local before = sim.hash(w)
    local ok, err = pcall(view.draw, draw_ctx(w))
    for name, fn in pairs(real) do
      view.PAINTERS[name] = fn
    end
    restore()
    assert(ok, err)
    assert.are.same(layout.LAYERS, order)
    assert.is_true(#stub.calls > 0)
    assert.are.equal(before, sim.hash(w)) -- drawing never mutates the sim
  end)

  it("draws the forest canopy over a tank in that cell", function()
    local stub, restore = gfx_stub.install()
    local view = require("src.render.arena_view")
    local w = terrain_world()
    view.draw(draw_ctx(w))
    local world_canvas = view.world_canvas()
    restore()
    -- P1's tank sprite (24 px at 164 + 144, 24 + 240) is drawn into the
    -- world canvas, and the canopy canvas is drawn into it afterwards
    local tank_i, canopy_i
    for i, c in ipairs(stub.calls) do
      if c.canvas == world_canvas then
        local a1 = c.args[1]
        if a1.type == "Image" and a1.path == "assets/sprites/units.png" then
          if c.args[3] == 164 + 144 and c.args[4] == 24 + 240 then
            tank_i = i
          end
        elseif a1.type == "Canvas" and c.args[2] == 164 and c.args[3] == 24 then
          canopy_i = i -- the last field-sized canvas drawn is the canopy
        end
      end
    end
    assert.is_truthy(tank_i)
    assert.is_truthy(canopy_i)
    assert.is_true(canopy_i > tank_i)
    -- and the canopy covers the forest cell at column 24, row 40
    local covered = false
    for _, o in ipairs(plan.canopy_ops(w.cells)) do
      local px, py = 144 + 2, 240 + 2
      if o.s == "forest" and px >= o.x and px < o.x + o.w and py >= o.y and py < o.y + o.h then
        covered = true
      end
    end
    assert.is_true(covered)
  end)

  it("keeps the G2 layer order as a subsequence (G3 adds passes, never reorders)", function()
    local pos = {}
    for i, name in ipairs(layout.LAYERS) do
      pos[name] = i
    end
    local last = 0
    for _, name in ipairs(layout.G2_LAYERS) do
      assert.is_truthy(pos[name], name)
      assert.is_true(pos[name] > last)
      last = pos[name]
    end
    assert.is_true(pos.post < pos.hud) -- the HUD is drawn after post-FX
    assert.is_true(pos.fx_below < pos.forest and pos.forest < pos.effects)
  end)

  it("lists every layer exactly once (a layer painted twice could cover tanks)", function()
    local seen = {}
    for i, name in ipairs(layout.LAYERS) do
      assert.is_nil(seen[name], name .. " appears twice")
      seen[name] = i
    end
    assert.is_true(seen.forest > seen.tanks and seen.forest > seen.bullets)
  end)
end)
