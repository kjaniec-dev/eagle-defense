-- The tank explosion after the R2 fix pass (G3_PLAN §18.13 R2-03, R2-04):
--   * the peak visible fireball is about 40 px and never larger (owner,
--     2026-11-29), presentation only;
--   * it is asymmetric (two variants, neither mirror-symmetric);
--   * fire turns into smoke inside the fireball (mixed frames), and smoke
--     thins out in clumps rather than a checkerboard (few isolated pixels);
--   * debris is thrown away from the hit, along the shell's travel;
--   * the particle cap per explosion holds.

local artbuild = require("tools.lib.artbuild")
local fs = require("tools.lib.fs")
local fx = require("src.render.fx")
local H = require("tests.sim.helpers")

local out = artbuild.build(function(p)
  return fs.read(p)
end)
local pal = out.palette

local function images(name)
  local list = {}
  for _, im in ipairs(out.atlases.fx.images) do
    if im.name == name then
      list[#list + 1] = im
    end
  end
  return list
end

local function bbox(g)
  local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      if g.px[y * g.w + x + 1] ~= 0 then
        x0, y0 = math.min(x0, x), math.min(y0, y)
        x1, y1 = math.max(x1, x), math.max(y1, y)
      end
    end
  end
  if x1 < 0 then
    return 0, 0
  end
  return x1 - x0 + 1, y1 - y0 + 1
end

local FLAME = { white = true, gold5 = true, gold4 = true, orange = true, red = true }
local SMOKE = { asph4 = true, metal3 = true, metal4 = true, metal5 = true }

-- Opaque pixels with no opaque 4-neighbour (dither speckle) / all opaque.
local function isolated_share(g)
  local n, iso = 0, 0
  local function at(x, y)
    return x >= 0 and y >= 0 and x < g.w and y < g.h and g.px[y * g.w + x + 1] ~= 0
  end
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      if at(x, y) then
        n = n + 1
        if not (at(x - 1, y) or at(x + 1, y) or at(x, y - 1) or at(x, y + 1)) then
          iso = iso + 1
        end
      end
    end
  end
  return n == 0 and 0 or iso / n, n
end

describe("explosion art (R2-03, R2-04)", function()
  it("peaks at about 40 px and never exceeds 40 px", function()
    assert.are.equal(40, fx.BLAST_PX)
    for _, name in ipairs({ "fireball", "flash", "shock" }) do
      for _, im in ipairs(images(name)) do
        assert.are.equal(40, im.grid.w)
        assert.are.equal(40, im.grid.h)
      end
    end
    local peak = 0
    for _, im in ipairs(images("fireball")) do
      local w, h = bbox(im.grid)
      assert.is_true(w <= 40 and h <= 40)
      peak = math.max(peak, w, h)
    end
    assert.is_true(peak >= 38, "the peak fireball is about 40 px, got " .. peak)
    assert.are.equal(fx.FIREBALL_FRAMES * 2, #images("fireball")) -- two variants
  end)

  it("is asymmetric: no fireball peak frame mirrors onto itself", function()
    for _, im in ipairs(images("fireball")) do
      if im.frame >= 3 and im.frame <= 6 then
        local g, same, total = im.grid, 0, 0
        for y = 0, g.h - 1 do
          for x = 0, g.w - 1 do
            local a = g.px[y * g.w + x + 1] ~= 0
            local b = g.px[y * g.w + (g.w - 1 - x) + 1] ~= 0
            if a or b then
              total = total + 1
              same = same + ((a and b) and 1 or 0)
            end
          end
        end
        assert.is_true(
          same / total < 0.9,
          ("%s frame %d is near-symmetric"):format(im.variant, im.frame)
        )
      end
    end
  end)

  it("turns fire into smoke inside the fireball, then thins out in clumps", function()
    local mixed = 0
    for _, im in ipairs(images("fireball")) do
      local f, s = 0, 0
      for _, v in ipairs(im.grid.px) do
        if v ~= 0 then
          local n = pal.colors[v].name
          f = f + (FLAME[n] and 1 or 0)
          s = s + (SMOKE[n] and 1 or 0)
        end
      end
      if f >= 20 and s >= 20 then
        mixed = mixed + 1
      end
      local share = isolated_share(im.grid)
      assert.is_true(
        share <= 0.04,
        ("fireball %s/%d speckle %.3f"):format(im.variant, im.frame, share)
      )
    end
    assert.is_true(mixed >= 6, "frames where flame and smoke mix: " .. mixed)
    -- the smoke puffs: embers in the first frames, clumpy thinning later
    for _, im in ipairs(images("smoke")) do
      local share, n = isolated_share(im.grid)
      if n >= 20 then
        assert.is_true(
          share <= 0.06,
          ("smoke %s/%d speckle %.3f"):format(im.variant, im.frame, share)
        )
      end
      if im.frame == 0 then
        local ember = false
        for _, v in ipairs(im.grid.px) do
          ember = ember or (v ~= 0 and pal.colors[v].name == "crimson")
        end
        assert.is_true(ember, "the first smoke frame glows from the fire")
      end
    end
  end)
end)

describe("explosion effects (R2-03)", function()
  local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
  local t = w.tanks[1]
  local function explode(hit_dx, hit_dy)
    local st = fx.new(3)
    fx.update(st, {
      {
        type = "tank_hit",
        tank = 1,
        by = 2,
        bullet = 1,
        friendly = false,
        x = t.x + 128 + hit_dx,
        y = t.y + 128 + hit_dy,
      },
    }, w)
    return st
  end

  it("throws debris along the shell's travel", function()
    for _, case in ipairs({
      { -128, 0, 1, 0 },
      { 128, 0, -1, 0 },
      { 0, -128, 0, 1 },
      { 0, 128, 0, -1 },
    }) do
      local st = explode(case[1], case[2])
      local sx, sy = 0, 0
      for _, p in ipairs(st.pool) do
        if p.on and p.sprite == "chunk" then
          sx, sy = sx + p.vx, sy + p.vy
        end
      end
      if case[3] ~= 0 then
        assert.is_true(sx * case[3] > 0, "debris follows the shell (x)")
      else
        assert.is_true(sy * case[4] > 0, "debris follows the shell (y)")
      end
    end
  end)

  it("keeps the per-explosion cap and spawns the full set of stages", function()
    local st = explode(0, 128)
    assert.are.equal(fx.EXPLOSION_CAP, st.stats.spawned)
    local seen = {}
    for _, p in ipairs(st.pool) do
      if p.on then
        seen[p.sprite] = (seen[p.sprite] or 0) + 1
        if p.sprite == "fireball" or p.sprite == "flash" or p.sprite == "shock" then
          assert.are.equal(fx.BLAST_PX, p.w)
        end
      end
    end
    assert.are.same(
      { 1, 1, 1, 7, 10 },
      { seen.fireball, seen.flash, seen.shock, seen.smoke, seen.chunk }
    )
    assert.is_true(seen.dot > 0) -- embers fill up to the cap
  end)
end)
