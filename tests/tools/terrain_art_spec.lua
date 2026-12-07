-- R2 fix pass, owner-approved corrections R2-01 (water) and R2-02 (steel)
-- (G3_PLAN §18.13). The water is composed exactly as the game draws it:
-- the built terrain atlas executed through the runtime plan
-- (src/render/terrain_plan via tools/lib/terrainsheet). Each test fails on
-- the R2 art at a217676 (96 px water tile, 4 lockstep foam frames, bright
-- riveted steel).

local artbuild = require("tools.lib.artbuild")
local artrules = require("tools.lib.artrules")
local terrainsheet = require("tools.lib.terrainsheet")
local terrain_class = require("src.render.terrain_class")
local plan = require("src.render.terrain_plan")
local terrain = require("src.sim.terrain")
local fs = require("tools.lib.fs")

local C = terrain.CODE
local N, F = plan.N, plan.FIELD

local function field(fill)
  local cells = {}
  for i = 1, N * N do
    cells[i] = fill
  end
  return cells
end

local function rect(cells, c0, r0, c1, r1, code)
  for r = r0, r1 do
    for c = c0, c1 do
      cells[r * N + c + 1] = code
    end
  end
end

describe("R2 fix pass: water and steel art", function()
  local out = artbuild.build(function(p)
    return fs.read(p)
  end)
  local pal = out.palette
  local P = pal.index
  -- the shore frame layout as built: profiles x lapping phases
  local profiles = plan.FOAM_VARIANTS or 1
  local phases = out.atlases.terrain.meta.sprites.shore.frames / profiles
  local function px(g, x, y)
    return g.px[y * g.w + x + 1]
  end

  -- a long channel: rows 20..25 water across the whole field, land around
  local channel = field(C.empty)
  rect(channel, 0, 20, N - 1, 25, C.water)

  it("water: no spatial period along a 52-cell channel (no 96 px tile)", function()
    for _, tick in ipairs({ 0, 31, 50, 101 }) do
      local g = terrainsheet.field(out, channel, channel, tick)
      -- the channel's interior rows (no shore overlay), every cell-aligned
      -- shift up to half the field: the fraction of equal pixels between x
      -- and x + p. A tiled texture gives 1.0 at its period.
      for p = 12, F / 2, 6 do
        local same, total = 0, 0
        for y = 21 * 6, 25 * 6 - 1 do
          for x = 0, F - 1 - p do
            total = total + 1
            if px(g, x, y) == px(g, x + p, y) then
              same = same + 1
            end
          end
        end
        local limit = p < 24 and 0.9 or 0.75
        assert.is_true(
          same / total < limit,
          ("tick %d: shift %d px repeats %.3f of the channel"):format(tick, p, same / total)
        )
      end
    end
  end)

  it("water: large-scale depth zones follow the field-wide depth map", function()
    local g = terrainsheet.field(out, field(C.water), field(C.water), 0)
    -- per 24 x 24 block: the runtime depth at its centre and the share of
    -- deep (water1) and shallow (water3) pixels
    local blocks = {}
    for by = 0, F - 24, 24 do
      for bx = 0, F - 24, 24 do
        local deep, shallow = 0, 0
        for y = by, by + 23 do
          for x = bx, bx + 23 do
            local v = px(g, x, y)
            deep = deep + (v == P.water1 and 1 or 0)
            shallow = shallow + (v == P.water3 and 1 or 0)
          end
        end
        blocks[#blocks + 1] = {
          depth = plan.water_depth(bx + 12, by + 12),
          deep = deep / 576,
          shallow = shallow / 576,
        }
      end
    end
    table.sort(blocks, function(a, b)
      return a.depth < b.depth
    end)
    local q = math.floor(#blocks / 4)
    local low, high = { deep = 0, shallow = 0 }, { deep = 0, shallow = 0 }
    for i = 1, q do
      low.deep, low.shallow = low.deep + blocks[i].deep / q, low.shallow + blocks[i].shallow / q
      local b = blocks[#blocks + 1 - i]
      high.deep, high.shallow = high.deep + b.deep / q, high.shallow + b.shallow / q
    end
    -- deep zones are much darker than shallow zones, and both kinds exist
    assert.is_true(low.deep > high.deep + 0.3, ("deep %.2f vs %.2f"):format(low.deep, high.deep))
    assert.is_true(
      high.shallow > low.shallow + 0.2,
      ("shallow %.2f vs %.2f"):format(high.shallow, low.shallow)
    )
    local dark, light = 0, 0
    for _, b in ipairs(blocks) do
      dark = dark + (b.deep > 0.5 and 1 or 0)
      light = light + (b.shallow > 0.3 and 1 or 0)
    end
    assert.is_true(dark >= 8 and light >= 8, ("%d deep, %d shallow blocks"):format(dark, light))
  end)

  it("shore foam: cells along a long bank do not lap in lockstep", function()
    -- an s bank: water row 25 of the channel, land below, 52 cells long
    for _, tick in ipairs({ 0, 7, 20, 33 }) do
      local g = terrainsheet.field(out, channel, channel, tick)
      local seen, distinct, same_pairs = {}, 0, 0
      local prev
      for c = 0, N - 1 do
        local t = {}
        for y = 25 * 6 + 3, 25 * 6 + 5 do -- the three foam rows
          for x = c * 6, c * 6 + 5 do
            t[#t + 1] = px(g, x, y)
          end
        end
        local key = table.concat(t, ",")
        if not seen[key] then
          seen[key] = true
          distinct = distinct + 1
        end
        if key == prev then
          same_pairs = same_pairs + 1
        end
        prev = key
      end
      assert.is_true(distinct >= 12, ("tick %d: %d distinct foam cells"):format(tick, distinct))
      assert.is_true(
        same_pairs <= 10,
        ("tick %d: %d identical neighbours"):format(tick, same_pairs)
      )
    end
  end)

  it("shore foam laps continuously: no pixel jumps by more than one step", function()
    -- per foam profile and bank side, the foam extent at each position
    -- along the bank (lit rows contiguous from the edge) changes by at most
    -- one row per phase, also from the last phase back to the first
    local idx = terrainsheet.index(out)
    local lit = { [P.foam] = true, [P.water5] = true, [P.water4] = true }
    local function extent(g, side, a)
      local n = 0
      for depth = 0, 5 do
        local x, y = a, 5 - depth
        if side == "e" then
          x, y = 5 - depth, a
        end
        if not lit[px(g, x, y)] then
          break
        end
        n = n + 1
      end
      return n
    end
    local checked = 0
    for k = 0, profiles - 1 do
      for _, side in ipairs({ "s", "e" }) do
        for ph = 0, phases - 1 do
          local a_img = assert(idx["shore/" .. side .. "/" .. (k * phases + ph + 1)])
          local b_img = assert(idx["shore/" .. side .. "/" .. (k * phases + (ph + 1) % phases + 1)])
          for a = 0, 5 do
            local d = math.abs(extent(a_img, side, a) - extent(b_img, side, a))
            assert.is_true(
              d <= 1,
              ("profile %d %s phase %d pos %d: jump %d"):format(k, side, ph, a, d)
            )
            checked = checked + 1
          end
        end
      end
    end
    assert.are.equal(profiles * 2 * phases * 6, checked)
  end)

  it("animated water loops seamlessly: exact repeat, no frame pops", function()
    -- a channel with s and e banks and an inner corner: the whole animated
    -- layer (crests 72 ticks, foam 48 ticks) repeats every 144 ticks, and
    -- no tick-to-tick step (the wrap included) changes more than 7 % of the
    -- water pixels (the 96 px tile's frame switch changed about 10 %)
    local cells = field(C.empty)
    rect(cells, 0, 20, 40, 25, C.water)
    rect(cells, 30, 26, 40, 30, C.water)
    local function frame(tick)
      return terrainsheet.field(out, cells, cells, tick).px
    end
    local water = {}
    for i = 1, N * N do
      if cells[i] == C.water then
        local c, r = (i - 1) % N, math.floor((i - 1) / N)
        for y = r * 6, r * 6 + 5 do
          for x = c * 6, c * 6 + 5 do
            water[#water + 1] = y * F + x + 1
          end
        end
      end
    end
    local loop = 144
    assert.are.equal(0, loop % (8 * plan.WATER_TICKS))
    assert.are.equal(0, loop % (phases * plan.FOAM_TICKS))
    local first = frame(0)
    local prev, worst = first, 0
    for tick = 1, loop do
      local cur = frame(tick)
      local changed = 0
      for _, i in ipairs(water) do
        if cur[i] ~= prev[i] then
          changed = changed + 1
        end
      end
      worst = math.max(worst, changed / #water)
      prev = cur
    end
    for _, i in ipairs(water) do
      assert.are.equal(first[i], prev[i]) -- tick 144 == tick 0
    end
    assert.is_true(worst <= 0.07, ("a step changes %.3f of the water"):format(worst))
  end)

  it("steel plates: heavy, few highlights and rivets, strong seams", function()
    local lum = function(v)
      return artrules.luminance(pal.colors[v])
    end
    local bright = lum(P.metal5)
    local plates = 0
    for _, im in ipairs(out.atlases.terrain.images) do
      if im.name == "steel" then
        plates = plates + 1
        local g, f = im.grid, im.frame
        assert.are.same({ 12, 12 }, { g.w, g.h }) -- the 2 x 2-cell destruction unit
        local n_bright, n_spec, n_white, rivets, sum = 0, 0, 0, 0, 0
        for y = 0, 11 do
          for x = 0, 11 do
            local v = px(g, x, y)
            sum = sum + lum(v)
            if lum(v) >= bright then
              n_bright = n_bright + 1
              if x >= 2 and x <= 9 and y >= 2 and y <= 9 then
                rivets = rivets + 1 -- a lit pixel inside the face: a rivet head
              end
            end
            n_spec = n_spec + (v == P.steel5 and 1 or 0)
            n_white = n_white + (v == P.white and 1 or 0)
          end
        end
        assert.is_true(n_bright <= 12, ("plate %d: %d bright pixels"):format(f, n_bright))
        assert.is_true(n_spec <= 1 and n_white == 0, ("plate %d: %d specular"):format(f, n_spec))
        assert.is_true(rivets <= 2, ("plate %d: %d rivet heads"):format(f, rivets))
        assert.is_true(sum / 144 <= 0.09, ("plate %d: mean luminance %.3f"):format(f, sum / 144))
        -- a deep seam on the bottom and right; a lit top rim well above it
        local rim = 0
        for a = 0, 11 do
          assert.are.equal(P.void, px(g, a, 11))
          assert.are.equal(P.void, px(g, 11, a))
          rim = rim + lum(px(g, a, 0)) / 11
        end
        assert.is_true(artrules.contrast(rim, lum(P.void)) >= 3)
      end
    end
    assert.are.equal(plan.STEEL_VARIANTS, plates)
  end)

  it("steel stays distinct from the X block and classifies as steel", function()
    local block = {}
    for _, name in ipairs(terrain_class.GROUPS[C.block]) do
      block[P[name]] = true
    end
    local owners = {}
    for code, names in pairs(terrain_class.GROUPS) do
      for _, name in ipairs(names) do
        owners[P[name]] = code
      end
    end
    for _, im in ipairs(out.atlases.terrain.images) do
      if im.name == "steel" then
        -- every 6 x 6 quadrant (one cell) is owned by steel, never block
        for q = 0, 3 do
          local counts = {}
          for y = (q >= 2 and 6 or 0), (q >= 2 and 11 or 5) do
            for x = (q % 2) * 6, (q % 2) * 6 + 5 do
              local v = px(im.grid, x, y)
              assert.is_nil(block[v], "steel uses an X block colour")
              if owners[v] then
                counts[owners[v]] = (counts[owners[v]] or 0) + 1
              end
            end
          end
          for code, n in pairs(counts) do
            assert.are.equal(C.steel, code, ("plate %d quadrant %d: %d px"):format(im.frame, q, n))
          end
          assert.is_true((counts[C.steel] or 0) >= 6)
        end
      end
    end
  end)
end)
