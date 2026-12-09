-- Concealment of a shooter destroyed in the same tick (G4 review P2-2).
--
-- The shot event carries the shooter's box when it fired (tank_x, tank_y;
-- immutable), so fx.source_hidden judges the muzzle flash by the shooter
-- even when the shooter has already left the tank list: an enemy fully
-- under the canopy that fires and is destroyed in the same tick never
-- discloses its position through a muzzle flash sticking out of the
-- forest, its particle or its light/emissive. Driven through the real
-- simulation (an enemy that fires and dies on one tick), the real
-- presentation and the real layer painters rasterised on the CPU
-- (tests/render/raster.lua), with a visible shooter as positive control.

local artbuild = require("tools.lib.artbuild")
local fs = require("tools.lib.fs")
local fx = require("src.render.fx")
local bullets = require("src.sim.bullets")
local conceal = require("src.render.conceal")
local lights = require("src.render.lights")
local lighting = require("config.lighting")
local presentation = require("src.render.presentation")
local gfx_stub = require("tests.render.gfx_stub")
local raster = require("tests.render.raster")
local S = require("tests.sim.stage_helpers")
local H = S.H

local grids = raster.atlases(artbuild.build(function(p)
  return fs.read(p)
end))

-- The enemy's box: (1536, 768) u = field pixels (144, 72), 24 x 24, cells
-- 24..27 x 12..15. It faces left, so its muzzle sticks out of that box.
local EX, EY = 1536, 768

local function scenario(opts)
  local w = S.world({
    spawner = false,
    tuning = { enemy_fire_permille = { 1000, 1000, 1000, 1000 } },
  })
  if opts.forest then
    H.fill(w, 24, 12, 27, 15, "forest")
  end
  local e = S.enemy(w, "basic", EX, EY, { facing = "left", hold = true, fire_in = 1 })
  if opts.kill then
    -- a P1 bullet in flight from below reaches the enemy in this tick,
    -- after the enemy fired (tanks fire before bullets move)
    H.add_bullet(w, 1, EX + 100, EY + 256 + 10, "up", 100)
  end
  return w, e
end

local function step(w)
  return S.run(w, 1, nil)
end

local function shots_of(events, id)
  local out = {}
  for _, ev in ipairs(events) do
    if ev.type == "shot" and ev.tank == id then
      out[#out + 1] = ev
    end
  end
  return out
end

local function muzzles(st)
  local out = {}
  for _, p in ipairs(st.pool) do
    if p.on and p.sprite == "muzzle" then
      out[#out + 1] = p
    end
  end
  return out
end

-- Muzzle light and emissive sources this frame.
local function muzzle_light(st, w)
  local ls = lights.collect(lights.new(), {
    cells = w.cells,
    fx0 = 0,
    fy0 = 0,
    bullets = {},
    fx = st,
    decor = {},
    tick = 0,
    flash = "full",
    preset = lighting.presets.balanced,
    sources = lighting.sources,
    bloom = true,
  })
  local l, e = 0, 0
  for i = 1, ls.n do
    l = l + (ls.lights[i].kind == "muzzle" and 1 or 0)
  end
  for i = 1, ls.ne do
    e = e + (ls.emissive[i].kind == "muzzle" and 1 or 0)
  end
  return l, e
end

-- A copy of the event list with the shot event's shooter box removed (the
-- pre-fix event shape): proves the scenario is not vacuous.
local function without_box(events)
  local out = {}
  for i, ev in ipairs(events) do
    if ev.type == "shot" then
      local c = {}
      for k, v in pairs(ev) do
        c[k] = v
      end
      c.tank_x, c.tank_y = nil, nil
      out[i] = c
    else
      out[i] = ev
    end
  end
  return out
end

local stub, restore

-- Worst open-ground difference over `ticks` presentation ticks between a
-- presentation that gets `events` on the first tick and one that gets them
-- without the enemy's shot (the "source never fired" side).
local function open_ground_diff(w, events, enemy_id, ticks)
  local A, B = presentation.new(w), presentation.new(w)
  local without_shot = {}
  for _, ev in ipairs(events) do
    if not (ev.type == "shot" and ev.tank == enemy_id) then
      without_shot[#without_shot + 1] = ev
    end
  end
  local worst = 0
  for k = 1, ticks do
    presentation.update(A, k == 1 and events or {}, w)
    presentation.update(B, k == 1 and without_shot or {}, w)
    local ra = raster.frame(stub, { world = w, pres = A }, grids)
    local rb = raster.frame(stub, { world = w, pres = B }, grids)
    worst = math.max(worst, raster.open_diff(ra, rb, w.cells).count)
  end
  return worst
end

describe("shot concealment by the shooter's box (G4 review P2-2)", function()
  setup(function()
    stub, restore = gfx_stub.install()
  end)
  teardown(function()
    restore()
  end)

  it("the shot event carries the shooter's box and keeps its other fields", function()
    local w, e = scenario({ forest = false })
    local shot = shots_of(step(w), e.id)[1]
    assert.is_not_nil(shot)
    assert.are.same({ e.id, "left", EX, EY }, { shot.tank, shot.dir, shot.tank_x, shot.tank_y })
    -- the bullet id and its spawn centre, as before
    local b = w.bullets[#w.bullets]
    assert.are.equal(b.id, shot.bullet)
    local sx, sy = bullets.spawn_position(e, b.size)
    local half = math.floor(b.size / 2)
    assert.are.same({ sx + half, sy + half }, { shot.x, shot.y })
    -- the shooter box is the tank's own, not the bullet's
    assert.are_not.same({ shot.x, shot.y }, { shot.tank_x, shot.tank_y })
  end)

  it("a fully hidden shooter destroyed in the same tick shows no muzzle flash", function()
    local w, e = scenario({ forest = true, kill = true })
    local cls = conceal.classify(w.cells, 144, 72, 24, 24)
    assert.are.equal("hidden", cls)
    local events = step(w)
    -- the scenario: the enemy fired, was destroyed and left the list
    local shot = shots_of(events, e.id)[1]
    assert.is_not_nil(shot)
    local destroyed = H.of_type(events, "tank_destroyed")
    assert.are.equal(1, #destroyed)
    assert.are.equal(e.id, destroyed[1].tank)
    assert.is_nil(S.tank(w, e.id))
    assert.is_nil(fx.tank_by_id(w, e.id))
    -- its muzzle sticks out of the forest: judged by the muzzle alone it
    -- would be shown
    local st = fx.new(1)
    fx.update(st, { shot }, w)
    local m = muzzles(st)
    assert.are.equal(1, #m)
    local x, y = fx.position(m[1])
    assert.are_not.equal("hidden", conceal.classify(w.cells, x, y, m[1].w, m[1].h))
    -- hidden by the shooter's box: no layer, no light, no emissive
    assert.is_true(fx.source_hidden(shot, w))
    assert.is_true(m[1].concealed)
    assert.are.equal("none", m[1].layer)
    assert.are.same({ 0, 0 }, { muzzle_light(st, w) })
    -- every open-ground pixel is the same as if the enemy never fired
    assert.are.equal(0, open_ground_diff(w, events, e.id, 6))

    -- non-vacuous: the pre-fix event shape (no shooter box) falls back to
    -- the bullet box and discloses the shooter
    local old = without_box(events)
    assert.is_false(fx.source_hidden(shots_of(old, e.id)[1], w))
    assert.is_true(open_ground_diff(w, old, e.id, 6) > 0)
  end)

  it("a fully hidden living shooter shows no muzzle flash either", function()
    local w, e = scenario({ forest = true, kill = false })
    local events = step(w)
    assert.is_not_nil(S.tank(w, e.id))
    local shot = shots_of(events, e.id)[1]
    local st = fx.new(1)
    fx.update(st, { shot }, w)
    local m = muzzles(st)
    assert.are.equal(1, #m)
    assert.are.equal("none", m[1].layer)
    assert.are.same({ 0, 0 }, { muzzle_light(st, w) })
    assert.are.equal(0, open_ground_diff(w, events, e.id, 6))
  end)

  it("positive control: a visible shooter's muzzle flash, light and bloom show", function()
    for _, kill in ipairs({ false, true }) do
      local w, e = scenario({ forest = false, kill = kill })
      local events = step(w)
      assert.are.equal(kill, S.tank(w, e.id) == nil)
      local shot = shots_of(events, e.id)[1]
      local st = fx.new(1)
      fx.update(st, { shot }, w)
      local m = muzzles(st)
      assert.are.equal(1, #m)
      assert.is_false(m[1].concealed)
      assert.are.equal("above", m[1].layer)
      local l, em = muzzle_light(st, w)
      assert.is_true(l > 0 and em > 0)
      assert.is_true(open_ground_diff(w, events, e.id, 6) > 0)
    end
  end)

  it("presentation forgets a bullet's owner on its HQ hit", function()
    local w = S.world({ spawner = false })
    local p = presentation.new(w)
    presentation.update(
      p,
      { { type = "shot", tank = 1, bullet = 41, dir = "down", x = 0, y = 0 } },
      w
    )
    assert.are.equal(1, p.owner[41])
    presentation.update(p, {
      { type = "bullet_hit_hq", bullet = 41, by = 1, x = 0, y = 0, destroyed = false },
    }, w)
    assert.is_nil(p.owner[41])
    local n = 0
    for _ in pairs(p.owner) do
      n = n + 1
    end
    assert.are.equal(0, n)
  end)
end)
