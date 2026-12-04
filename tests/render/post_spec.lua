-- The R3 post stack on the recording graphics stub (src/render/post.lua;
-- G3_PLAN §10, C2, C3, C5): pass order and canvas targets, exactly one
-- composite draw of the world, no multiply blend, the bloom cap (halved
-- with flash reduced/off), the battlefield scissor of the bloom, the
-- forest stencil only for masked lights, the forest cells zeroed in the
-- shade mask, the ambient fill, and the fallbacks when a shader fails.

local gfx_stub = require("tests.render.gfx_stub")
local post_mod = require("src.render.post")
local lights = require("src.render.lights")
local lighting = require("config.lighting")
local pres = require("config.presentation")

local FX0, FY0, FS = pres.FIELD_X, pres.FIELD_Y, pres.FIELD_PX

local function setup(opts)
  local stub, restore = gfx_stub.install()
  local lg = stub.love.graphics
  local post = post_mod.new(opts)
  local world = lg.newCanvas(640, 360, { dpiscale = 1 })
  local screen = lg.newCanvas(640, 360, { dpiscale = 1 })
  local forest = lg.newMesh({ { 0, 0, 0, 0, 1, 1, 1, 1 } }, "triangles", "static")
  return stub, restore, lg, post, world, screen, forest
end

local function lights_with(masked)
  local ls = lights.new()
  ls.n, ls.ne = 2, 1
  local a, b = ls.lights[1], ls.lights[2]
  a.x, a.y, a.r, a.s, a.masked, a.kind = 150, 90, 6, 2, false, "fireball"
  b.x, b.y, b.r, b.s, b.masked, b.kind = 100, 60, 5, 1, masked, "projectile"
  local e = ls.emissive[1]
  e.x, e.y, e.r, e.cr, e.cg, e.cb, e.a = 75, 45, 2, 1, 0.6, 0.3, 1
  return ls
end

local function frame(post, lg, world, screen, forest, over)
  local f = {
    world = world,
    screen_canvas = screen,
    settings = post_mod.settings({}),
    flash = "full",
    ls = lights_with(true),
    forest = forest,
    draw_shadows = function() end,
  }
  for k, v in pairs(over or {}) do
    f[k] = v
  end
  post_mod.render(post, lg, f)
  return f
end

describe("post stack (R3) on the graphics stub", function()
  it("runs bloom, then the composite and the capped add on screen.canvas", function()
    local stub, restore, lg, post, world, screen, forest = setup()
    local ok, err = pcall(function()
      frame(post, lg, world, screen, forest) -- the first frame builds the stamps
      stub.clear()
      frame(post, lg, world, screen, forest)
      assert.are.same(
        { "bloom_blur", "bloom_blur", "bloom_down", "composite", "bloom_add" },
        post.executed
      )
      assert.are.same({}, post.fallbacks)
      -- the world is drawn exactly once, through the composite shader,
      -- with blend replace, into screen.canvas (C2)
      local world_draws = {}
      for _, c in ipairs(stub.calls) do
        if c.name == "draw" and c.args[1] == world then
          world_draws[#world_draws + 1] = c
        end
      end
      assert.are.equal(1, #world_draws)
      assert.are.equal(post.shaders.composite, world_draws[1].shader)
      assert.are.equal("replace", world_draws[1].blend)
      assert.are.equal(screen, world_draws[1].canvas)
      for _, b in ipairs(stub.blend_log) do
        assert.are_not.equal("multiply", b[1])
      end
      -- canvas switches: shade, light, emissive, bloom_a, emissive, bloom_b,
      -- screen (composite and bloom on the same target)
      local switches, last = 0, nil
      for _, c in ipairs(stub.canvas_log) do
        if c ~= last then
          switches = switches + 1
          last = c
        end
      end
      assert.is_true(switches <= 7, "post canvas switches " .. switches)
    end)
    restore()
    assert(ok, err)
  end)

  it("adds bloom only inside the battlefield, capped; reduced and off halve the cap", function()
    local stub, restore, lg, post, world, screen, forest = setup()
    local ok, err = pcall(function()
      for _, mode in ipairs({ "full", "reduced", "off" }) do
        stub.clear()
        frame(post, lg, world, screen, forest, { flash = mode })
        local add = post.shaders.bloom_add
        local cap = lighting.presets.balanced.bloom.cap
        assert.are.equal(mode == "full" and cap or cap / 2, add.sent.u_cap, mode)
        assert.are.equal(lighting.presets.balanced.bloom.intensity, add.sent.u_intensity)
        local adds = 0
        for _, c in ipairs(stub.calls) do
          if c.name == "draw" and c.shader == add then
            adds = adds + 1
            assert.are.same({ FX0, FY0, FS, FS }, c.scissor)
            assert.are.equal("add", c.blend)
            assert.are.equal(screen, c.canvas)
          end
        end
        assert.are.equal(1, adds)
      end
    end)
    restore()
    assert(ok, err)
  end)

  it("erases the shade mask under everything drawn above the shadows (blend subtract)", function()
    local _, restore, lg, post, world, screen, forest = setup()
    local ok, err = pcall(function()
      local seen
      frame(post, lg, world, screen, forest, {
        erase = function()
          seen = { lg.getCanvas(), lg.getBlendMode() }
        end,
      })
      assert.are.same({ post.shade, "subtract" }, seen)
      local sil = post_mod.silhouettes(post, lg)
      assert.is_not_nil(sil.units)
      assert.is_not_nil(sil.fx)
    end)
    restore()
    assert(ok, err)
  end)

  it("sets the light under effects back to neutral: darken, then lighten, at half scale", function()
    local _, restore, lg, post, world, screen, forest = setup()
    local ok, err = pcall(function()
      local seen = {}
      frame(post, lg, world, screen, forest, {
        unlit = function(_, kind)
          seen[#seen + 1] = { kind, lg.getCanvas(), lg.getBlendMode(), lg.getScale() }
        end,
      })
      assert.are.same({
        { "fx_dark", post.light, "darken", 0.5 },
        { "fx_bright", post.light, "lighten", 0.5 },
      }, seen)
      assert.are.equal(1, lg.getScale())
      local sil = post_mod.silhouettes(post, lg)
      assert.is_not_nil(sil.fx_dark)
      assert.is_not_nil(sil.fx_bright)
    end)
    restore()
    assert(ok, err)
  end)

  it(
    "uses the forest stencil only for masked lights, and zeroes the forest in the shade",
    function()
      local stub, restore, lg, post, world, screen, forest = setup()
      local ok, err = pcall(function()
        stub.clear()
        frame(post, lg, world, screen, forest, { ls = lights_with(false) })
        assert.are.equal(0, stub.counts.stencil)
        stub.clear()
        frame(post, lg, world, screen, forest, { ls = lights_with(true) })
        assert.are.equal(1, stub.counts.stencil)
        local masked_draw, forest_on_shade
        for _, c in ipairs(stub.calls) do
          if c.name == "draw" and c.canvas == post.light and c.stencil_test then
            masked_draw = c
          end
          if c.name == "draw" and c.args[1] == forest and c.canvas == post.shade then
            forest_on_shade = c
          end
        end
        assert.is_not_nil(masked_draw)
        assert.are.same({ "equal", 0 }, masked_draw.stencil_test)
        assert.is_not_nil(forest_on_shade)
        assert.are.equal("replace", forest_on_shade.blend)
        assert.are.same({ 0, 0, 0, 0 }, forest_on_shade.color)
      end)
      restore()
      assert(ok, err)
    end
  )

  it("lights off: the plain blit, then bloom; post off: the blit alone", function()
    local stub, restore, lg, post, world, screen, forest = setup()
    local ok, err = pcall(function()
      stub.clear()
      frame(post, lg, world, screen, forest, { settings = post_mod.settings({ lights = false }) })
      assert.are.same(
        { "bloom_blur", "bloom_blur", "bloom_down", "blit", "bloom_add" },
        post.executed
      )
      -- regression: the blit runs with no shader left over from the bloom
      -- chain (found by the real-app toggles check)
      local blits = 0
      for _, c in ipairs(stub.calls) do
        if c.name == "draw" and c.args[1] == world then
          blits = blits + 1
          assert.is_nil(c.shader)
        end
      end
      assert.are.equal(1, blits)
      frame(post, lg, world, screen, forest, {
        settings = post_mod.settings({ lights = false, bloom = false }),
      })
      assert.are.same({ "blit" }, post.executed)
      assert.is_false(post_mod.lights_active(post, post_mod.settings({ lights = false })))
    end)
    restore()
    assert(ok, err)
  end)

  it("a shader that fails to compile disables its pass and is reported as a fallback", function()
    local _, restore, lg, post, world, screen, forest = setup({ faults = { composite = true } })
    local ok, err = pcall(function()
      frame(post, lg, world, screen, forest)
      assert.is_nil(post.shaders.composite)
      assert.truthy(post.errors.composite)
      assert.are.same({ "composite" }, post.fallbacks)
      assert.are.same(
        { "bloom_blur", "bloom_blur", "bloom_down", "blit", "bloom_add" },
        post.executed
      )
    end)
    restore()
    assert(ok, err)
  end)

  it("builds every light stamp up front (texture memory constant in play)", function()
    local stub, restore, lg, post, world, screen, forest = setup()
    local ok, err = pcall(function()
      local set = lights.stamp_set(lighting)
      -- the test frame's lights use stamps from the set
      local ls = lights_with(true)
      ls.lights[1].r, ls.lights[1].s = set[1][1], set[1][2]
      ls.lights[2].r, ls.lights[2].s = set[#set][1], set[#set][2]
      frame(post, lg, world, screen, forest, { ls = ls })
      local n = 0
      for _ in pairs(post.stamps) do
        n = n + 1
      end
      assert.are.equal(#set, n)
      for _, rs in ipairs(set) do
        assert.is_not_nil(post.stamps[rs[1] * 8 + rs[2]])
      end
      local before = #stub.images
      frame(post, lg, world, screen, forest, { flash = "reduced", ls = ls })
      assert.are.equal(before, #stub.images)
    end)
    restore()
    assert(ok, err)
  end)
end)
