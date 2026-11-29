-- Projectile occlusion (ART_DIRECTION §2.4; G3_PLAN §18.13 T3): a visible
-- projectile is never fully obscured by effects for more than two
-- consecutive presentation ticks (tools/lib/occlusion.lua; the R3 shader-on
-- tests use the same rule).
--
-- The scene: both players fire up continuously (moving projectiles); every
-- few ticks a 40 px explosion at its peak size is centred on a live shell,
-- with a bullet cancel, an impact and muzzle flashes at the same time
-- (simultaneous effects, all three flash modes). One run adds a forest
-- band across the shells' path, so forest concealment must be excluded,
-- not counted. Every tick is rendered through the real layer painters and
-- rasterised on the CPU (tests/render/raster.lua). Shells that no longer
-- exist in the simulation are never considered.
--
-- Non-vacuous: the same frames WITHOUT the "bullets_over" pass hide shells
-- for well over two consecutive ticks, so the scene is demanding and the
-- pass is what keeps the projectiles readable.

local artbuild = require("tools.lib.artbuild")
local fs = require("tools.lib.fs")
local occlusion = require("tools.lib.occlusion")
local sim = require("src.sim.sim")
local fx = require("src.render.fx")
local conceal = require("src.render.conceal")
local layout = require("src.render.layout")
local arena_view = require("src.render.arena_view")
local presentation = require("src.render.presentation")
local pres_cfg = require("config.presentation")
local gfx_stub = require("tests.render.gfx_stub")
local raster = require("tests.render.raster")
local H = require("tests.sim.helpers")

local grids = raster.atlases(artbuild.build(function(p)
  return fs.read(p)
end))

local FX0, FY0 = pres_cfg.FIELD_X, pres_cfg.FIELD_Y
local FAKE = 9 -- a stand-in player tank id for injected explosions

-- The world the effects read on a tick: the real world plus a fake player
-- tank at field pixel box (x, y) for an injected explosion (fx reads the
-- target's box; nothing is written).
local function with_fake(w, x, y)
  local tanks = {}
  for i, t in ipairs(w.tanks) do
    tanks[i] = t
  end
  tanks[FAKE] = {
    id = FAKE,
    kind = "player",
    x = math.floor(x * 256 / 24),
    y = math.floor(y * 256 / 24),
    present = false,
  }
  return setmetatable({ tanks = tanks }, { __index = w })
end

local function run_scene(opts)
  local w = H.world({
    arena = H.arena_data({}, H.entities({ 12, 22 }, { 18, 22 }, { { "turret", 24, 0 } })),
    player_level = 3, -- two shells in flight per player, fast
  })
  if opts.forest then
    H.fill(w, 20, 20, 51, 25, "forest")
  end
  local p = presentation.new(w, { flash = opts.flash })
  local with_over, without_over = occlusion.tracker(), occlusion.tracker()
  local peak_overlap, considered_ticks, excluded = 0, 0, 0
  local stub = opts.stub
  for k = 1, opts.ticks do
    sim.step(w, H.frame({ press = k % 6 == 1 }, { press = k % 6 == 4 }))
    local events = w.events:drain()
    local fw = w
    if k % 5 == 0 and #w.bullets > 0 then
      -- an explosion centred on a live shell, plus simultaneous effects
      local b = w.bullets[(k / 5) % #w.bullets + 1]
      local bx, by = layout.px(b.x, 24), layout.px(b.y, 24)
      fw = with_fake(w, bx - 12, by - 12)
      events[#events + 1] =
        { type = "tank_hit", tank = FAKE, by = 3, bullet = -k, friendly = false, x = b.x, y = b.y }
      events[#events + 1] = { type = "bullet_cancel", a = -k, b = -k - 1, x = b.x, y = b.y + 300 }
      events[#events + 1] = {
        type = "bullet_hit_solid",
        bullet = -k - 2,
        kind = "solid",
        terrain = "steel",
        x = b.x,
        y = b.y - 200,
      }
    end
    presentation.update(p, events, fw)
    local st = { world = w, pres = p }
    local r = raster.frame(stub, st, grids)
    local r_no = r.again(function(i, _, marks)
      return i >= marks.bullets_over[1] and i <= marks.bullets_over[2]
    end)
    -- shell sprite draws of this frame, by position
    local view = layout.build(w, 24, FX0, FY0)
    for i, vb in ipairs(view.bullets) do
      local sname, _, sx, sy = arena_view.bullet_geometry(vb)
      local cls = conceal.classify(w.cells, vb.x - FX0, vb.y - FY0, vb.size, vb.size)
      local calls, pixels = {}, nil
      for ci, c in ipairs(stub.calls) do
        if c.name == "draw" and c.args[2] and c.args[3] == sx and c.args[4] == sy then
          local s = stub.sprite_of(c.args[2], c.args[1])
          if s and s.name == sname then
            calls[ci] = true
            pixels = pixels or raster.pixels(c, grids)
          end
        end
      end
      local open = function(x, y)
        return raster.open_pixel(w.cells, x, y)
      end
      local id = w.bullets[i].id
      if cls == "hidden" or not pixels then
        excluded = excluded + 1
        with_over.observe(id, k, "excluded")
        without_over.observe(id, k, "excluded")
      else
        local function shows_in(rr)
          return function(x, y)
            return calls[rr.owner[y * rr.w + x + 1]] == true
          end
        end
        local shown, considered = occlusion.count(pixels, shows_in(r), open)
        if considered == 0 then
          with_over.observe(id, k, "excluded")
          without_over.observe(id, k, "excluded")
        else
          considered_ticks = considered_ticks + 1
          with_over.observe(id, k, shown == 0 and "obscured" or "shown")
          local shown_no = occlusion.count(pixels, shows_in(r_no), open)
          without_over.observe(id, k, shown_no == 0 and "obscured" or "shown")
        end
        -- a fireball at its peak (frames 4-7: 35-40 px) over this shell
        for _, q in ipairs(p.fx.pool) do
          local f = q.on and q.sprite == "fireball" and fx.draw_frame(p.fx, q)
          if f and f >= 4 and f <= 7 then
            local qx, qy = fx.position(q)
            local cx, cy = vb.x - FX0, vb.y - FY0
            if cx >= qx and cy >= qy and cx < qx + q.w and cy < qy + q.h then
              peak_overlap = peak_overlap + 1
            end
          end
        end
      end
    end
  end
  return {
    with_over = with_over,
    without_over = without_over,
    peak_overlap = peak_overlap,
    considered = considered_ticks,
    excluded = excluded,
  }
end

describe("projectile occlusion by effects (T3)", function()
  local stub, restore
  setup(function()
    stub, restore = gfx_stub.install()
  end)
  teardown(function()
    restore()
  end)

  for _, flash in ipairs({ "full", "reduced", "off" }) do
    it(("no visible shell is hidden for more than 2 ticks (flash %s)"):format(flash), function()
      local res = run_scene({ stub = stub, flash = flash, ticks = 150 })
      assert.is_true(res.considered > 100, "shells were in flight")
      assert.is_true(res.peak_overlap > 10, "peak-size fireballs covered shells")
      -- the rule holds (here: never obscured at all)
      assert.is_true(res.with_over.ok(), "obscured streak " .. res.with_over.max)
      assert.are.equal(0, res.with_over.obscured)
      -- non-vacuous: without the bullets_over pass the effects hide shells
      -- for longer than the limit
      assert.is_true(
        res.without_over.max > occlusion.MAX_HIDDEN_TICKS,
        "the scene must be demanding: streak " .. res.without_over.max
      )
    end)
  end

  it("excludes forest concealment and still keeps partly concealed shells visible", function()
    local res = run_scene({ stub = stub, flash = "full", ticks = 150, forest = true })
    assert.is_true(res.excluded > 0, "shells passed fully hidden through the forest")
    assert.is_true(res.with_over.ok(), "obscured streak " .. res.with_over.max)
    assert.are.equal(0, res.with_over.obscured)
    assert.is_true(res.without_over.max > occlusion.MAX_HIDDEN_TICKS)
  end)

  it("the streak tracker counts consecutive ticks per shell", function()
    local tr = occlusion.tracker()
    tr.observe(1, 1, "obscured")
    tr.observe(1, 2, "obscured")
    tr.observe(2, 2, "obscured")
    assert.is_true(tr.ok())
    tr.observe(1, 3, "excluded") -- concealment or removal ends a streak
    tr.observe(1, 4, "obscured")
    tr.observe(1, 5, "obscured")
    assert.is_true(tr.ok())
    tr.observe(1, 6, "obscured")
    assert.is_false(tr.ok())
    assert.are.same({ id = 1, tick = 6 }, tr.worst)
    local shown, considered = occlusion.count({ { 0, 0 }, { 1, 0 }, { 2, 0 } }, function(x)
      return x == 1
    end, function(x)
      return x < 2
    end)
    assert.are.same({ 1, 2 }, { shown, considered })
  end)
end)
