-- Dynamic lights and emissive sources (src/render/lights.lua; G3 R3,
-- C2, C3, C5): concealment by the source's own box, flash modes applied to
-- running effects, presets, caps and the stamp shapes.

local lights = require("src.render.lights")
local fx = require("src.render.fx")
local lighting = require("config.lighting")
local terrain = require("src.sim.terrain")

local N, FOREST = 52, terrain.CODE.forest
local FX0, FY0 = 164, 24

-- cells with a forest block covering field pixels [x0, x1) x [y0, y1)
local function cells_with_forest(x0, y0, x1, y1)
  local cells = {}
  for i = 1, N * N do
    cells[i] = terrain.EMPTY
  end
  for r = math.floor(y0 / 6), math.floor((y1 - 1) / 6) do
    for c = math.floor(x0 / 6), math.floor((x1 - 1) / 6) do
      cells[r * N + c + 1] = FOREST
    end
  end
  return cells
end

local CELLS = cells_with_forest(120, 120, 180, 180) -- a 60 x 60 forest

local function query(over)
  local q = {
    cells = CELLS,
    fx0 = FX0,
    fy0 = FY0,
    bullets = {},
    fx = nil,
    decor = {},
    tick = 0,
    flash = "full",
    preset = lighting.presets.balanced,
    sources = lighting.sources,
    bloom = true,
  }
  for k, v in pairs(over or {}) do
    q[k] = v
  end
  return q
end

-- a bullet at field pixel (x, y) (3 x 3 box)
local function bullet(x, y, variant)
  return { x = FX0 + x, y = FY0 + y, size = 3, variant = variant or "player" }
end

-- an effect particle of `sprite` at field box (x, y, w, h) showing frame f
local function particle(st, sprite, frame, x, y, w, h, concealed)
  for _, p in ipairs(st.pool) do
    if not p.on then
      p.on, p.sprite, p.variant, p.frame, p.frames = true, sprite, "classic", frame, 10
      p.x, p.y, p.z, p.w, p.h = x * fx.SUB, y * fx.SUB, 0, w, h
      p.delay, p.concealed, p.colors = 0, concealed or false, nil
      return p
    end
  end
end

local function kinds(ls)
  local out = {}
  for i = 1, ls.n do
    out[#out + 1] = ls.lights[i].kind .. (ls.lights[i].masked and "*" or "")
  end
  return table.concat(out, ",")
end

describe("lights: concealment by the source box (C3)", function()
  it("a visible projectile glows and blooms", function()
    local ls = lights.collect(lights.new(), query({ bullets = { bullet(30, 30) } }))
    assert.are.equal("projectile", kinds(ls))
    assert.are.equal(1, ls.ne)
    assert.are.equal(math.floor((FX0 + 31) / 2), ls.lights[1].x)
  end)

  it("a projectile fully inside the forest emits no light and no bloom", function()
    local ls = lights.collect(lights.new(), query({ bullets = { bullet(140, 140) } }))
    assert.are.equal(0, ls.n)
    assert.are.equal(0, ls.ne)
    assert.are.equal(1, ls.stats.hidden)
  end)

  it("a projectile on the forest edge is masked and does not bloom", function()
    local ls = lights.collect(lights.new(), query({ bullets = { bullet(118, 140) } }))
    assert.are.equal("projectile*", kinds(ls))
    assert.are.equal(0, ls.ne)
  end)

  it("a particle emitted by a hidden source never emits, wherever it drifts", function()
    local st = fx.new(1)
    particle(st, "fireball", 1, 20, 20, 40, 40, true)
    local ls = lights.collect(lights.new(), query({ fx = st }))
    assert.are.equal(0, ls.n)
    assert.are.equal(0, ls.ne)
  end)

  it(
    "an explosion box fully under the canopy is hidden; one straddling its edge is masked",
    function()
      local st = fx.new(1)
      particle(st, "fireball", 4, 122, 122, 40, 40)
      particle(st, "fireball", 4, 100, 130, 40, 40)
      local ls = lights.collect(lights.new(), query({ fx = st }))
      assert.are.equal("fireball*", kinds(ls))
      assert.are.equal(0, ls.ne)
    end
  )
end)

describe("lights: flash modes (C5, T1)", function()
  local function explosion(st)
    particle(st, "fireball", 1, 20, 20, 40, 40)
    particle(st, "flash", 1, 20, 20, 40, 40)
    particle(st, "muzzle", 1, 80, 80, 9, 9)
  end

  it("full: every impulse lights and blooms, the flash at 4 steps", function()
    local st = fx.new(1, { flash = "full" })
    explosion(st)
    local ls = lights.collect(lights.new(), query({ fx = st, bullets = { bullet(60, 10) } }))
    assert.are.equal("projectile,fireball,flash,muzzle", kinds(ls))
    assert.are.equal(4, ls.lights[3].s)
    assert.are.equal(4, ls.ne)
  end)

  it("reduced: no full-bright flash, impulses at most one step, emissive halved", function()
    local st = fx.new(1, { flash = "reduced" })
    explosion(st)
    local ls = lights.collect(
      lights.new(),
      query({ fx = st, flash = "reduced", bullets = { bullet(60, 10) } })
    )
    assert.are.equal("projectile,fireball,muzzle", kinds(ls))
    for i = 2, ls.n do
      assert.are.equal(1, ls.lights[i].s)
    end
    -- fireball frame 1 is mapped to frame 3 in reduced (fx.FLASH_MAP)
    local spec = lighting.sources.fireball.frames[3]
    assert.are.equal(math.ceil(spec[1] / 2), ls.lights[2].r)
    assert.are.equal(spec[4] * 0.5, ls.emissive[2].a)
  end)

  it("off: no transient light or bloom at all; the projectile glow stays", function()
    local st = fx.new(1, { flash = "off" })
    explosion(st)
    local ls =
      lights.collect(lights.new(), query({ fx = st, flash = "off", bullets = { bullet(60, 10) } }))
    assert.are.equal("projectile", kinds(ls))
    assert.are.equal(1, ls.ne)
  end)

  it("a mode change applies to an explosion that is already running", function()
    local st = fx.new(1, { flash = "full" })
    explosion(st)
    local ls = lights.new()
    assert.are.equal(3, lights.collect(ls, query({ fx = st })).n)
    fx.set_flash(st, "off")
    assert.are.equal(0, lights.collect(ls, query({ fx = st, flash = "off" })).n)
    fx.set_flash(st, "full")
    assert.are.equal(3, lights.collect(ls, query({ fx = st })).n)
  end)

  it("the beacon pulses only with flash full", function()
    local decor = { { sprite = "hq", x = FX0 + 144, y = FY0 + 288, w = 24, h = 24 } }
    local seen = {}
    for _, mode in ipairs({ "full", "reduced", "off" }) do
      local steps = {}
      for tick = 0, 63, 8 do
        local ls = lights.collect(lights.new(), query({ decor = decor, tick = tick, flash = mode }))
        assert.are.equal(1, ls.n)
        steps[ls.lights[1].s] = true
      end
      seen[mode] = steps
    end
    assert.is_true(seen.full[1] and seen.full[2])
    assert.are.same({ [1] = true }, seen.reduced)
    assert.are.same({ [1] = true }, seen.off)
  end)
end)

describe("lights: presets, caps and stamps", function()
  it("presets scale steps and radius and clamp to 1..4", function()
    local st = fx.new(1)
    particle(st, "flash", 1, 20, 20, 40, 40)
    local sub = lights.collect(lights.new(), query({ fx = st, preset = lighting.presets.subtle }))
    local cin =
      lights.collect(lights.new(), query({ fx = st, preset = lighting.presets.cinematic }))
    assert.are.equal(3, sub.lights[1].s)
    assert.are.equal(4, cin.lights[1].s)
    assert.is_true(sub.lights[1].r < cin.lights[1].r)
  end)

  it("a projectile's glow keeps one step in every preset (C1 on lit frames)", function()
    for _, name in ipairs(lighting.order) do
      local ls = lights.collect(
        lights.new(),
        query({ bullets = { bullet(30, 30) }, preset = lighting.presets[name] })
      )
      assert.are.equal(1, ls.lights[1].s, name)
    end
  end)

  it("drops sources beyond the pool caps and counts them", function()
    local list = {}
    for i = 1, lights.CAP_LIGHTS + 5 do
      list[i] = bullet(i % 100, 10)
    end
    local ls = lights.collect(lights.new(), query({ bullets = list }))
    assert.are.equal(lights.CAP_LIGHTS, ls.n)
    assert.are.equal(lights.CAP_EMISSIVE, ls.ne)
    assert.is_true(ls.stats.dropped > 0)
  end)

  it("light stamps peak at the centre, are symmetric and fall to zero at the rim", function()
    for _, rs in ipairs({ { 4, 1 }, { 9, 2 }, { 18, 4 } }) do
      local r, s = rs[1], rs[2]
      local st = lights.light_stamp(r, s)
      local n = st.w
      assert.are.equal(2 * r + 1, n)
      assert.are.equal(s, st.px[r * n + r + 1])
      assert.are.equal(0, st.px[1])
      for _, v in ipairs(st.px) do
        assert.is_true(v >= 0 and v <= s)
      end
    end
  end)

  it("emissive stamps are 1 at the centre and fall off", function()
    local st = lights.emissive_stamp(2)
    assert.are.equal(1, st.px[2 * 5 + 3])
    assert.is_true(st.px[1] < 0.2)
  end)
end)
