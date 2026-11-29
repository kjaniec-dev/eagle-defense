-- Forest concealment by SOURCE visibility (G3_PLAN §18.3 C3, R2 fix pass
-- §18.13 T2). Presentation only: gameplay visibility does not change.
--
-- Differential proof, rendered through the real layer painters and
-- rasterised on the CPU (tests/render/raster.lua): every world-canvas pixel
-- on open ground (a cell that is not forest) is identical whether or not a
-- fully hidden source exists or emits its events. Covered: a hidden tank's
-- muzzle flash that would stick out of the canopy, its drop shadow, a
-- hidden projectile's trail and sprite overhang, particles escaping the
-- canopy from a hidden bullet cancel and from a hidden tank's explosion
-- (persistent smoke and debris that outlive the source), a tank entering
-- and leaving the forest while firing, and blocked-respawn markers. Each
-- case has a control showing the same effect IS visible from an open or
-- partially concealed source (normal feedback and the fair edge stay).

local artbuild = require("tools.lib.artbuild")
local fs = require("tools.lib.fs")
local sim = require("src.sim.sim")
local fx = require("src.render.fx")
local conceal = require("src.render.conceal")
local layout = require("src.render.layout")
local arena_view = require("src.render.arena_view")
local presentation = require("src.render.presentation")
local gfx_stub = require("tests.render.gfx_stub")
local raster = require("tests.render.raster")
local H = require("tests.sim.helpers")

local grids = raster.atlases(artbuild.build(function(p)
  return fs.read(p)
end))

local P1 = { 12, 20 } -- half tiles: P1's box is cells 24..27 x 40..43
local P1_BOX = { 144, 240, 24, 24 } -- field pixels

local function world(dummies)
  return H.world({ arena = H.arena_data({}, H.entities(P1, { 0, 0 }, dummies)) })
end

local function input(p1)
  return H.frame(p1, nil)
end

-- A read-only view of world `w` with some bullets removed and some tanks
-- absent (the "source does not exist" side of the differential).
local function without(w, drop_bullet, drop_tank)
  local bullets, tanks = {}, {}
  for _, b in ipairs(w.bullets) do
    if not (drop_bullet and drop_bullet(b)) then
      bullets[#bullets + 1] = b
    end
  end
  for i, t in ipairs(w.tanks) do
    if drop_tank and drop_tank(t) then
      local c = {}
      for k, v in pairs(t) do
        c[k] = v
      end
      c.present = false
      tanks[i] = c
    else
      tanks[i] = t
    end
  end
  return setmetatable({ bullets = bullets, tanks = tanks }, { __index = w })
end

local stub, restore
local function frame(st)
  return raster.frame(stub, st, grids)
end

-- Drives the sim and two presentation states: A gets every event, B the
-- events `drop` rejects removed. `each(k, A, B)` runs after every tick.
local function pair(w, ticks, frame_of, drop, each)
  local A, B = presentation.new(w), presentation.new(w)
  for k = 1, ticks do
    sim.step(w, frame_of(k))
    local ev = w.events:drain()
    local evb = {}
    for _, e in ipairs(ev) do
      if not drop(e, k) then
        evb[#evb + 1] = e
      end
    end
    presentation.update(A, ev, w)
    presentation.update(B, evb, w)
    each(k, A, B)
  end
end

-- Open-ground difference between A and B on the same world `wa`/`wb`.
local function diff(wa, A, wb, B)
  local ra = frame({ world = wa, pres = A })
  local rb = frame({ world = wb, pres = B })
  return raster.open_diff(ra, rb, wa.cells).count
end

describe("forest concealment by source visibility (T2)", function()
  setup(function()
    stub, restore = gfx_stub.install()
  end)
  teardown(function()
    restore()
  end)

  it("a fully hidden tank's muzzle flash never shows past the canopy", function()
    for _, case in ipairs({
      { name = "hidden", rows = { 40, 43 }, want_zero = true },
      { name = "partial", rows = { 42, 43 }, want_zero = false },
      { name = "open", rows = nil, want_zero = false },
    }) do
      local w = world()
      if case.rows then
        H.fill(w, 24, case.rows[1], 27, case.rows[2], "forest")
      end
      local cls = conceal.classify(w.cells, P1_BOX[1], P1_BOX[2], P1_BOX[3], P1_BOX[4])
      assert.are.equal(case.name == "open" and "visible" or case.name, cls)
      local worst, muzzle_layers = 0, {}
      pair(w, 6, function(k)
        return input({ press = k == 1 })
      end, function(e)
        return e.type == "shot" and e.tank == 1
      end, function(_, A, B)
        worst = math.max(worst, diff(w, A, w, B))
        for _, p in ipairs(A.fx.pool) do
          if p.on and p.sprite == "muzzle" and p.delay == 0 then
            muzzle_layers[p.layer] = true
          end
        end
      end)
      if case.want_zero then
        assert.are.equal(0, worst, case.name .. ": the hidden shot showed on open ground")
        -- the muzzle sticks out of the canopy, so it is suppressed, not just
        -- drawn below it
        assert.is_true(muzzle_layers.none)
        assert.is_nil(muzzle_layers.above)
      else
        assert.is_true(worst > 0, case.name .. ": the visible muzzle flash must show")
      end
    end
  end)

  it("a fully hidden tank's drop shadow is clipped to its forest cells", function()
    local w = world()
    H.fill(w, 24, 40, 27, 43, "forest") -- exactly P1's box
    local p = presentation.new(w)
    -- the shadow sits 2 px down-right of the box: it reaches open cells
    local sx, sy = P1_BOX[1] + 2 + 23, P1_BOX[2] + 2 + 23
    assert.is_true(raster.open_pixel(w.cells, 164 + sx, 24 + sy))
    local hidden_p1 = function(t)
      return t.id == 1
    end
    assert.are.equal(0, diff(w, p, without(w, nil, hidden_p1), p))
    -- control: without the forest the tank and its shadow show
    local w2 = world()
    local p2 = presentation.new(w2)
    assert.is_true(diff(w2, p2, without(w2, nil, hidden_p1), p2) > 0)
  end)

  it("hidden projectiles: no trail, overhang or cancel particle on open ground", function()
    -- a forest block whose left edge is column 20 (x = 120 px); two
    -- opposing shells travel inside it, flush with that edge, and cancel
    local function setup_world()
      local w = world({ { "turret", 24, 0 } })
      H.fill(w, 20, 8, 31, 32, "forest")
      H.add_bullet(w, 1, 1280, 26 * 64, "up", 17)
      H.add_bullet(w, 3, 1280, 9 * 64, "down", 17)
      return w
    end
    local w = setup_world()
    local hidden_ids = {}
    for _, b in ipairs(w.bullets) do
      hidden_ids[b.id] = true
      local bx, by = layout.px(b.x, 24), layout.px(b.y, 24)
      local s = math.max(1, layout.px(b.size, 24))
      assert.are.equal("hidden", conceal.classify(w.cells, bx, by, s, s))
      -- non-vacuous: the 4 x 6 sprite overhangs onto the open column 19
      local sname, _, sx = arena_view.bullet_geometry({ x = bx, y = by, dir = b.dir })
      assert.are.equal("bullet_v", sname)
      assert.is_true(sx < 120)
    end
    local cancelled, escaped = false, 0
    pair(w, 40, function()
      return input(nil)
    end, function(e)
      return e.type == "bullet_cancel"
    end, function(_, A, B)
      local wb = without(w, function(b)
        return hidden_ids[b.id]
      end)
      assert.are.equal(0, diff(w, A, wb, B), "a hidden shell showed on open ground")
      for _, p in ipairs(A.fx.pool) do
        if p.on and p.concealed then
          cancelled = true
          local x, y = fx.position(p)
          if x and conceal.classify(w.cells, x, y, p.w, p.h) ~= "hidden" then
            escaped = escaped + 1
            assert.are.equal("none", p.layer)
          end
        end
      end
    end)
    assert.is_true(cancelled, "the shells cancelled inside the forest")
    assert.is_true(escaped > 0, "non-vacuous: cancel particles left the canopy")
    -- control: the same cancel on open ground shows
    local w2 = world({ { "turret", 24, 0 } })
    H.add_bullet(w2, 1, 1280, 26 * 64, "up", 17)
    H.add_bullet(w2, 3, 1280, 9 * 64, "down", 17)
    local shown = 0
    pair(w2, 40, function()
      return input(nil)
    end, function(e)
      return e.type == "bullet_cancel"
    end, function(_, A, B)
      shown = shown + diff(w2, A, w2, B)
    end)
    assert.is_true(shown > 0)
  end)

  it("a hidden tank's explosion: smoke and debris never show outside the canopy", function()
    local function setup_world(forest)
      local w = world({ { "turret", 24, 0 } })
      if forest then
        H.fill(w, 22, 34, 29, 45, "forest") -- P1 and the shell's last stretch
      end
      -- a turret shell flying down onto P1
      H.add_bullet(w, 3, 12 * 128 + 112, 17 * 128, "down", 17)
      return w
    end
    for _, forest in ipairs({ true, false }) do
      local w = setup_world(forest)
      local hit, outside, total = false, 0, 0
      pair(w, 100, function()
        return input(nil)
      end, function(e)
        return e.type == "tank_hit" and e.tank == 1
      end, function(_, A, B)
        local d = diff(w, A, w, B)
        total = total + d
        if forest then
          assert.are.equal(0, d, "the hidden explosion showed on open ground")
        end
        for _, p in ipairs(A.fx.pool) do
          if p.on and p.sprite == "fireball" then
            hit = true
          end
          if p.on and p.concealed and p.layer == "none" then
            outside = outside + 1
          end
        end
      end)
      assert.is_true(hit, "P1 exploded")
      if forest then
        assert.is_true(outside > 0, "non-vacuous: explosion particles left the canopy")
      else
        assert.is_true(total > 0, "control: an open explosion shows")
      end
    end
  end)

  it("entering and leaving the forest while firing never reveals a hidden shot", function()
    local w = world()
    H.fill(w, 20, 26, 31, 33, "forest") -- a band P1 drives into and out of
    H.fill(w, 20, 24, 31, 25, "steel") -- stops P1's shells right above it
    local hidden_shots, open_shots = 0, 0
    local function p1_hidden()
      local t = w.tanks[1]
      return conceal.classify(w.cells, layout.px(t.x, 24), layout.px(t.y, 24), 24, 24) == "hidden"
    end
    pair(w, 240, function(k)
      return input({ dir = k <= 110 and "up" or "down", press = k % 8 == 1 })
    end, function(e)
      if e.type == "shot" and e.tank == 1 then
        if p1_hidden() then
          hidden_shots = hidden_shots + 1
          return true
        end
        open_shots = open_shots + 1
      end
      return false
    end, function(k, A, B)
      assert.are.equal(0, diff(w, A, w, B), "tick " .. k)
    end)
    assert.is_true(hidden_shots > 0, "P1 fired while hidden")
    assert.is_true(open_shots > 0, "P1 fired in the open")
  end)

  it("a blocked-respawn marker never shows a hidden spawn", function()
    for _, case in ipairs({
      { rows = { 40, 43 }, layer = "none", zero = true },
      { rows = { 42, 43 }, layer = "below", zero = false },
      { rows = nil, layer = "above", zero = false },
    }) do
      local w = world()
      if case.rows then
        H.fill(w, 24, case.rows[1], 27, case.rows[2], "forest")
      end
      local A, B = presentation.new(w), presentation.new(w)
      presentation.update(A, { { type = "respawn_blocked", tank = 1 } }, w)
      presentation.update(B, {}, w)
      assert.are.equal(case.layer, A.fx.blocked[1])
      -- P1 itself is not drawn on either side (it waits off the field)
      local wv = without(w, nil, function(t)
        return t.id == 1
      end)
      local d = diff(wv, A, wv, B)
      if case.zero then
        assert.are.equal(0, d)
      else
        assert.is_true(d > 0)
      end
    end
  end)
end)
