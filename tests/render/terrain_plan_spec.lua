-- Terrain composition plan (G3_PLAN §6, clarification C4): every mask rule
-- against the mask table, cell-locality of every operation, the dirty set
-- and the missed-event diff. Pure: no LÖVE.

local plan = require("src.render.terrain_plan")
local terrain = require("src.sim.terrain")
local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")

local C = terrain.CODE
local N = plan.N

local function field(fill)
  local cells = {}
  for i = 1, N * N do
    cells[i] = fill or C.empty
  end
  return cells
end

local function idx(c, r)
  return r * N + c + 1
end

local function copy(t)
  local o = {}
  for i, v in ipairs(t) do
    o[i] = v
  end
  return o
end

local function names(ops, sprite)
  local out = {}
  for _, o in ipairs(ops) do
    if o.s == sprite then
      out[#out + 1] = o.v
    end
  end
  table.sort(out)
  return out
end

local SIDES = { n = { 0, -1 }, e = { 1, 0 }, s = { 0, 1 }, w = { -1, 0 } }
local ORDER = { "e", "n", "s", "w" }

describe("render.terrain_plan", function()
  it("every operation lies inside its cell, and the base op is first and covers it", function()
    -- a busy field: every type, and destroyed brick and steel
    local cells = field()
    local kinds = { C.block, C.brick, C.steel, C.water, C.forest, C.ice }
    for r = 4, 47 do
      for c = 4, 47 do
        cells[idx(c, r)] = kinds[(math.floor(c / 3) + math.floor(r / 5)) % #kinds + 1]
      end
    end
    local orig = copy(cells)
    for r = 10, 30, 3 do
      for c = 10, 30, 2 do
        if cells[idx(c, r)] == C.brick then
          cells[idx(c, r)] = C.empty
        end
      end
    end
    for r = 0, N - 1 do
      for c = 0, N - 1 do
        local ops = plan.static_ops(cells, orig, c, r)
        assert.is_true(#ops >= 1)
        local b = ops[1]
        assert.are.same({ c * 6, r * 6, 6, 6 }, { b.x, b.y, b.w, b.h })
        for _, o in ipairs(ops) do
          assert.is_true(o.x >= c * 6 and o.y >= r * 6, ("op %s outside cell"):format(o.s))
          assert.is_true(o.x + o.w <= c * 6 + 6 and o.y + o.h <= r * 6 + 6)
        end
      end
    end
    for _, o in ipairs(plan.canopy_ops(cells)) do
      local c, r = math.floor(o.x / 6), math.floor(o.y / 6)
      assert.are.equal(C.forest, cells[idx(c, r)])
      assert.is_true(o.x + o.w <= c * 6 + 6 and o.y + o.h <= r * 6 + 6)
    end
  end)

  it("brick: all 16 four-neighbour masks x 2 phases pick chip or edge overlays exactly", function()
    for mask = 0, 15 do
      for _, phase in ipairs({ { 20, 20 }, { 21, 21 } }) do
        local c, r = phase[1], phase[2]
        -- a solid brick block around (c, r); the masked neighbours are
        -- destroyed (chip) in one run and were never brick (edge) in the other
        for _, mode in ipairs({ "chip", "edge" }) do
          local orig = field()
          for rr = r - 2, r + 2 do
            for cc = c - 2, c + 2 do
              orig[idx(cc, rr)] = C.brick
            end
          end
          local cells = copy(orig)
          local want = {}
          for bit, side in ipairs(ORDER) do
            if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then
              local d = SIDES[side]
              cells[idx(c + d[1], r + d[2])] = C.empty
              if mode == "edge" then
                orig[idx(c + d[1], r + d[2])] = C.empty
              end
              want[#want + 1] = side
            end
          end
          table.sort(want)
          local ops = plan.static_ops(cells, orig, c, r)
          assert.are.equal("brick", ops[1].s)
          -- the brick texture is sampled at the cell's absolute position
          assert.are.same({ c * 6, r * 6 }, { ops[1].sx, ops[1].sy })
          if mode == "chip" then
            assert.are.same(want, names(ops, "brick_chip"), "mask " .. mask)
            assert.are.same({}, names(ops, "brick_edge"))
          else
            assert.are.same(want, names(ops, "brick_edge"), "mask " .. mask)
            assert.are.same({}, names(ops, "brick_chip"))
          end
          for _, o in ipairs(ops) do
            if o.s == "brick_chip" then
              assert.is_true(o.f >= 1 and o.f <= plan.CHIP_VARIANTS)
            end
          end
        end
      end
    end
  end)

  it("steel: each cell samples its quadrant of one plate; scars face destroyed plates", function()
    local orig = field()
    for r = 10, 15 do
      for c = 10, 15 do
        orig[idx(c, r)] = C.steel
      end
    end
    local cells = copy(orig)
    -- destroy the plate (12, 12)-(13, 13)
    for r = 12, 13 do
      for c = 12, 13 do
        cells[idx(c, r)] = C.empty
      end
    end
    for r = 10, 15 do
      for c = 10, 15 do
        if cells[idx(c, r)] == C.steel then
          local ops = plan.static_ops(cells, orig, c, r)
          assert.are.equal("steel", ops[1].s)
          assert.are.same({ (c % 2) * 6, (r % 2) * 6 }, { ops[1].sx, ops[1].sy })
          -- the same variant for all four cells of a plate
          local k = plan.hash(math.floor(c / 2), math.floor(r / 2), 3, plan.STEEL_VARIANTS) + 1
          assert.are.equal(k, ops[1].f)
          local scars = names(ops, "steel_scar")
          local want = {}
          for side, d in pairs(SIDES) do
            local nc, nr = c + d[1], r + d[2]
            if nc >= 12 and nc <= 13 and nr >= 12 and nr <= 13 then
              want[#want + 1] = side
            end
          end
          table.sort(want)
          assert.are.same(want, scars, ("cell %d,%d"):format(c, r))
        end
      end
    end
  end)

  it("water: every shore mask (4 sides x land/water + outer corners) against the table", function()
    for mask = 0, 255 do
      local cells = field(C.water)
      local c, r = 20, 20
      local around = {
        { 0, -1 },
        { 1, 0 },
        { 0, 1 },
        { -1, 0 },
        { -1, -1 },
        { 1, -1 },
        { -1, 1 },
        { 1, 1 },
      }
      local land = {}
      for bit, d in ipairs(around) do
        if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then
          cells[idx(c + d[1], r + d[2])] = C.empty
          land[bit] = true
        end
      end
      local want = {}
      local sides = { "n", "e", "s", "w" }
      for k = 1, 4 do
        if land[k] then
          want[#want + 1] = sides[k]
        end
      end
      local corners = { { 5, "nw", 1, 4 }, { 6, "ne", 1, 2 }, { 7, "sw", 3, 4 }, { 8, "se", 3, 2 } }
      for _, cc in ipairs(corners) do
        if land[cc[1]] and not land[cc[3]] and not land[cc[4]] then
          want[#want + 1] = cc[2]
        end
      end
      table.sort(want)
      local ops = plan.static_ops(cells, cells, c, r)
      assert.are.equal("water", ops[1].s)
      assert.are.same(want, names(ops, "shore"), "mask " .. mask)
      local anim = plan.animated_ops(cells, 0)
      local mine = {}
      for _, o in ipairs(anim) do
        if o.x == c * 6 and o.y == r * 6 then
          mine[#mine + 1] = o
        end
      end
      assert.are.equal("water", mine[1].s)
      assert.are.same(want, names(mine, "shore"))
    end
  end)

  it("walls cast shadows right and down onto ground and ice only", function()
    for _, wall in ipairs({ C.brick, C.steel, C.block }) do
      for _, surf in ipairs({ C.empty, C.ice, C.forest }) do
        local cells = field(surf)
        cells[idx(9, 10)] = wall -- west of (10, 10)
        cells[idx(10, 9)] = wall -- north of (10, 10)
        cells[idx(19, 19)] = wall -- diagonal of (20, 20) only
        local ops = plan.static_ops(cells, cells, 10, 10)
        local variant = surf == C.ice and "ice" or "ground"
        local fr = {}
        for _, o in ipairs(ops) do
          if o.s == "shadow" then
            assert.are.equal(variant, o.v)
            fr[#fr + 1] = o.f
          end
        end
        assert.are.same({ 1, 2 }, fr)
        local diag = {}
        for _, o in ipairs(plan.static_ops(cells, cells, 20, 20)) do
          if o.s == "shadow" then
            diag[#diag + 1] = o.f
          end
        end
        assert.are.same({ 3 }, diag)
        -- nothing for the cell left of the wall (light from the top-left)
        assert.are.same({}, names(plan.static_ops(cells, cells, 8, 10), "shadow"))
      end
    end
  end)

  it("forest canopy: a 2 px see-through band on every exposed side", function()
    for mask = 0, 15 do
      local cells = field(C.forest)
      local c, r = 30, 30
      local open = {}
      for bit, side in ipairs(ORDER) do
        if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then
          local d = SIDES[side]
          cells[idx(c + d[1], r + d[2])] = C.empty
          open[side] = true
        end
      end
      local mine = {}
      for _, o in ipairs(plan.canopy_ops(cells)) do
        if o.x >= c * 6 and o.x < c * 6 + 6 and o.y >= r * 6 and o.y < r * 6 + 6 then
          mine[#mine + 1] = o
        end
      end
      local core = mine[1]
      assert.are.equal("forest", core.s)
      assert.are.equal(c * 6 + (open.w and 2 or 0), core.x)
      assert.are.equal(r * 6 + (open.n and 2 or 0), core.y)
      assert.are.equal(6 - (open.w and 2 or 0) - (open.e and 2 or 0), core.w)
      assert.are.equal(6 - (open.n and 2 or 0) - (open.s and 2 or 0), core.h)
      local bands = {}
      for _, o in ipairs(mine) do
        local side = o.s:match("^forest_band_(%a)$")
        if side then
          bands[#bands + 1] = side
        end
      end
      table.sort(bands)
      local want = {}
      for _, side in ipairs(ORDER) do
        if open[side] then
          want[#want + 1] = side
        end
      end
      table.sort(want)
      assert.are.same(want, bands, "mask " .. mask)
    end
  end)

  it("dirty set: the 8-neighbourhood; steel expands to its plate's neighbourhood", function()
    local set = plan.sorted(plan.dirty({ idx(10, 10) }, false))
    assert.are.equal(9, #set)
    local steel = plan.sorted(plan.dirty({ idx(11, 11) }, true)) -- plate (10..11, 10..11)
    assert.are.equal(16, #steel)
    assert.is_truthy(steel[1] == idx(9, 9))
    assert.are.equal(idx(12, 12), steel[#steel])
    -- clamped at the field edge
    assert.are.equal(4, #plan.sorted(plan.dirty({ idx(0, 0) }, false)))
    -- a cell's operations depend only on cells inside its 8-neighbourhood:
    -- changing a cell two steps away never changes them
    local cells = field(C.brick)
    local orig = copy(cells)
    local before = serialize.encode(plan.static_ops(cells, orig, 20, 20))
    cells[idx(22, 20)] = C.empty
    cells[idx(20, 22)] = C.empty
    cells[idx(22, 22)] = C.empty
    assert.are.equal(before, serialize.encode(plan.static_ops(cells, orig, 20, 20)))
  end)

  it("diff finds every changed cell (missed-event recovery)", function()
    local a = field(C.brick)
    local b = copy(a)
    assert.are.same({}, plan.diff(a, b))
    b[idx(3, 4)] = C.empty
    b[idx(51, 51)] = C.empty
    assert.are.same({ idx(3, 4), idx(51, 51) }, plan.diff(a, b))
  end)

  it("every operation names an existing atlas image and stays inside it", function()
    local meta = assert(serialize.decode(assert(fs.read("assets/sprites/terrain.lua"))))
    local cells = field()
    local kinds = { C.block, C.brick, C.steel, C.water, C.forest, C.ice, C.empty }
    for r = 0, N - 1 do
      for c = 0, N - 1 do
        cells[idx(c, r)] = kinds[(c * 7 + r * 3 + math.floor(c / 5)) % #kinds + 1]
      end
    end
    local orig = field(C.brick)
    local ops = plan.all_static(cells, orig)
    for tick = 0, 200, 7 do
      plan.animated_ops(cells, tick, ops)
    end
    plan.canopy_ops(cells, ops)
    for _, o in ipairs(ops) do
      local s = meta.sprites[o.s]
      assert.is_truthy(s, o.s)
      assert.is_truthy(s.rects[o.v], o.s .. "/" .. o.v)
      assert.is_truthy(s.rects[o.v].up[o.f], o.s .. "/" .. o.v .. "/" .. o.f)
      assert.is_true(o.sx >= 0 and o.sy >= 0 and o.sx + o.w <= s.w and o.sy + o.h <= s.h)
    end
  end)

  it("animates water, foam and glints by the tick only", function()
    local cells = field(C.ice)
    for c = 0, N - 1 do
      for r = 5, 7 do
        cells[idx(c, r)] = C.water
      end
    end
    local a = serialize.encode(plan.animated_ops(cells, 100))
    assert.are.equal(a, serialize.encode(plan.animated_ops(cells, 100)))
    -- the crests run through 8 distinct states in one 72-tick loop and
    -- then repeat exactly; every crest stamp frame (rise/fall, peak,
    -- sparkle) occurs; every foam phase occurs
    local loop = 8 * plan.WATER_TICKS
    local states, frames, foam = {}, {}, {}
    local function crest_ops(tick)
      local out = {}
      for _, o in ipairs(plan.animated_ops(cells, tick)) do
        if o.s == "water_crest" then
          out[#out + 1] = o
          frames[o.f] = true
        elseif o.s == "shore" and o.v == "s" then
          foam[(o.f - 1) % plan.FOAM_PHASES] = true
        end
      end
      return serialize.encode(out)
    end
    for k = 0, 7 do
      local s = crest_ops(k * plan.WATER_TICKS)
      assert.are.equal(s, crest_ops(k * plan.WATER_TICKS + loop))
      assert.is_nil(states[s], "crest state repeats inside the loop")
      states[s] = true
    end
    for tick = 0, 8 * plan.FOAM_TICKS - 1 do
      crest_ops(tick)
    end
    for f = 1, 3 do
      assert.is_true(frames[f], "crest frame " .. f)
    end
    for ph = 0, plan.FOAM_PHASES - 1 do
      assert.is_true(foam[ph], "foam phase " .. ph)
    end
    local glints = 0
    for tick = 0, plan.GLINT_PERIOD - 1 do
      glints = glints + #names(plan.animated_ops(cells, tick), "glint")
    end
    assert.is_true(glints > 0) -- sparse but present on a large ice field
  end)

  it("animated operations stay inside their cell; water art only on water cells", function()
    local cells = field()
    local kinds = { C.water, C.water, C.empty, C.ice, C.water, C.brick, C.forest }
    for r = 0, N - 1 do
      for c = 0, N - 1 do
        local k = math.floor(c / 3) * 3 + math.floor(r / 2) + (c * r) % 5
        cells[idx(c, r)] = kinds[k % #kinds + 1]
      end
    end
    local water_art = { water = true, water_crest = true, shore = true }
    local crests = 0
    for tick = 0, 8 * plan.WATER_TICKS, 3 do
      local by_cell = {}
      for _, o in ipairs(plan.animated_ops(cells, tick)) do
        local c, r = math.floor(o.x / 6), math.floor(o.y / 6)
        assert.is_true(
          o.x + o.w <= c * 6 + 6 and o.y + o.h <= r * 6 + 6,
          o.s .. " outside its cell"
        )
        if water_art[o.s] then
          assert.are.equal(C.water, cells[idx(c, r)], o.s .. " on a non-water cell")
          local list = by_cell[idx(c, r)] or {}
          by_cell[idx(c, r)] = list
          list[#list + 1] = o
        end
        if o.s == "water_crest" then
          crests = crests + 1
        end
      end
      -- every water cell starts with its opaque base, sampled at the cell's
      -- absolute position (a field texture: no tile)
      for i, list in pairs(by_cell) do
        local c, r = (i - 1) % N, math.floor((i - 1) / N)
        local b = list[1]
        assert.are.same(
          { "water", c * 6, r * 6, 6, 6, c * 6, r * 6 },
          { b.s, b.x, b.y, b.w, b.h, b.sx, b.sy }
        )
      end
    end
    assert.is_true(crests > 100)
  end)

  it("a crest is drawn whole and continuous across the water cells it spans", function()
    local cells = field(C.water)
    local spans = 0
    for tick = 0, 8 * plan.WATER_TICKS - 1, plan.WATER_TICKS do
      local crests = {}
      for _, o in ipairs(plan.animated_ops(cells, tick)) do
        if o.s == "water_crest" then
          local key = ("%d,%d,%s,%d"):format(o.x - o.sx, o.y, o.v, o.f)
          crests[key] = crests[key] or {}
          table.insert(crests[key], o)
        end
      end
      for key, parts in pairs(crests) do
        table.sort(parts, function(p, q)
          return p.x < q.x
        end)
        local cx = parts[1].x - parts[1].sx
        local len = tonumber(parts[1].v:match("len(%d+)"))
        local want = math.max(0, cx)
        for _, p in ipairs(parts) do
          assert.are.equal(want, p.x, "gap in crest " .. key)
          want = p.x + p.w
        end
        assert.are.equal(math.min(cx + len, plan.FIELD), want, "crest " .. key .. " cut short")
        if #parts > 1 then
          spans = spans + 1
        end
      end
    end
    assert.is_true(spans > 50) -- many crests cross a cell boundary
  end)
end)
