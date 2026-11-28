-- G3 asset pipeline (G3-D1, G3_PLAN §8.1, §11.1, clarification C1/C6):
-- the pure compiler, builder, art rules, sheets and APNG writer. The LÖVE
-- side (decoded-RGBA comparison with the committed atlas) runs in
-- `make art-check`.

local apng = require("tools.lib.apng")
local artbuild = require("tools.lib.artbuild")
local artrules = require("tools.lib.artrules")
local artsheet = require("tools.lib.artsheet")
local serialize = require("src.core.serialize")
local spritec = require("tools.lib.spritec")

local function read(path)
  local f = io.open(path, "rb")
  if not f then
    return nil
  end
  local s = f:read("*a")
  f:close()
  return s
end

local PAL =
  spritec.parse_gpl("  0   0   0\tvoid\n 10  20  30\tink\n100 100 100\tmid\n200 200 200\thi\n")

local function ramp(a, b, c, d, e)
  return { a, b, c, d, e }
end
-- tones 1..5 map to distinct indices so tests can read the resolved tone
local SLOTS = { body = ramp(11, 12, 13, 14, 15), metal = ramp(21, 22, 23, 24, 25) }

local function px(g, x, y)
  return g.px[y * g.w + x + 1]
end

local function role(rows, extra)
  local def = { name = "t", rows = rows }
  for k, v in pairs(extra or {}) do
    def[k] = v
  end
  return def
end

describe("spritec palette", function()
  it("parses GIMP palettes in index order and rejects duplicates", function()
    assert.are.equal(4, PAL.count)
    assert.are.equal(3, PAL.index.mid)
    assert.are.same({ name = "hi", r = 200, g = 200, b = 200 }, PAL.colors[4])
    assert.has_error(function()
      spritec.parse_gpl("1 2 3\ta\n4 5 6\ta\n")
    end)
  end)

  it("the master palette has at most 48 colours", function()
    local pal = spritec.parse_gpl(read("art/palette.gpl"))
    assert.is_true(pal.count <= 48)
    assert.are.equal(1, pal.index.void)
  end)
end)

describe("spritec role sprites", function()
  -- a 4x4 sprite with a lit NW corner, facing up
  local rows = { "....", ".q..", "....", "...." }

  it("resolves facings against the top-left light after rotation", function()
    -- a west-facing pixel is lit (tone 4) facing up; rotated right it faces
    -- north (still lit); rotated down it faces east (shaded, tone 2)
    local def = role({ ".....", ".a...", ".....", ".....", "....." }, { auto_outline = false })
    assert.are.equal(14, px(spritec.compile_role(def, SLOTS, 1, "up", 0), 1, 1))
    local right = spritec.compile_role(def, SLOTS, 1, "right", 0)
    assert.are.equal(14, px(right, 3, 1)) -- W -> N
    local down = spritec.compile_role(def, SLOTS, 1, "down", 0)
    assert.are.equal(12, px(down, 3, 3)) -- W -> E
    assert.are.equal(
      15,
      px(spritec.compile_role(role(rows, { auto_outline = false }), SLOTS, 1, "up", 0), 1, 1)
    )
  end)

  it("mirrors the left half with west/east facings swapped", function()
    local def = role({ "...", ".a." }, { mirror = true, auto_outline = false })
    local g = spritec.compile_role(def, SLOTS, 1, "up", 0)
    assert.are.equal(6, g.w)
    assert.are.equal(14, px(g, 1, 1)) -- W: lit
    assert.are.equal(12, px(g, 4, 1)) -- mirrored to E: shaded
  end)

  it("keeps the mirror table complete and static (determinism regression)", function()
    for _, pair in ipairs({ { "q", "e" }, { "a", "d" }, { "z", "c" } }) do
      assert.are.equal(pair[2], spritec.MIRROR_CHAR[pair[1]])
      assert.are.equal(pair[1], spritec.MIRROR_CHAR[pair[2]])
      assert.are.equal(pair[2]:upper(), spritec.MIRROR_CHAR[pair[1]:upper()])
      assert.are.equal(pair[1]:upper(), spritec.MIRROR_CHAR[pair[2]:upper()])
    end
  end)

  it("adds a 1 px outline inside the box and rejects body pixels on the border", function()
    local g = spritec.compile_role(role({ "...", ".s.", "..." }), SLOTS, 1, "up", 0)
    assert.are.equal(13, px(g, 1, 1))
    assert.are.equal(1, px(g, 1, 0))
    assert.are.equal(1, px(g, 0, 1))
    assert.are.equal(0, px(g, 0, 0)) -- 4-adjacent only
    assert.has_error(function()
      spritec.compile_role(role({ "s..", "...", "..." }), SLOTS, 1, "up", 0)
    end)
  end)

  it("animates tracks by shifting the tread pattern one row per frame", function()
    local def = role({ "...", "...", "...", "..." }, {
      auto_outline = false,
      tracks = { { x = 0, y1 = 0, y2 = 3, pattern = { "1", "2", "3" } } },
    })
    local f0 = spritec.compile_role(def, SLOTS, 1, "up", 0)
    local f1 = spritec.compile_role(def, SLOTS, 1, "up", 1)
    -- frame 1 shows at row y what frame 0 showed at row y + 1 (moves forward)
    for y = 0, 2 do
      assert.are.equal(px(f0, 0, y + 1), px(f1, 0, y))
    end
  end)

  it("bevels plates from their own outline and keeps the interior flat", function()
    local rows3 = { ".....", ".bbb.", ".bbb.", ".bbb.", "....." }
    local g = spritec.compile_role(
      role(rows3, { auto_outline = false, bevel = { b = 3 } }),
      SLOTS,
      1,
      "up",
      0
    )
    assert.are.equal(15, px(g, 1, 1)) -- NW corner: tone 5
    assert.are.equal(14, px(g, 2, 1)) -- N edge: 4
    assert.are.equal(13, px(g, 2, 2)) -- interior: flat 3
    assert.are.equal(12, px(g, 3, 2)) -- E edge: 2
    assert.are.equal(11, px(g, 3, 3)) -- SE corner: 1
  end)

  it("lights domes from the top-left in every direction", function()
    local rows5 = { ".....", ".ooo.", ".ooo.", ".ooo.", "....." }
    local def = role(rows5, { auto_outline = false, domes = { { 2.5, 2.5, 1.6, 1.6, k = 1 } } })
    for _, dir in ipairs(spritec.DIRS) do
      local g = spritec.compile_role(def, SLOTS, 1, dir, 0)
      assert.is_true(px(g, 1, 1) > px(g, 3, 3), dir)
    end
  end)

  it("rotates anchors with the sprite", function()
    local x, y = spritec.rotate_point(12, 1, 24, 24, "right")
    assert.are.same({ 23, 12 }, { x, y })
    x, y = spritec.rotate_point(12, 1, 24, 24, "down")
    assert.are.same({ 12, 23 }, { x, y })
  end)
end)

describe("artbuild on the committed sources", function()
  local out = artbuild.build(read)

  it("builds identically twice (deterministic)", function()
    local again = artbuild.build(read)
    for _, name in ipairs(out.order) do
      assert.are.same(out.atlases[name].grid.px, again.atlases[name].grid.px)
      assert.are.equal(
        serialize.encode(out.atlases[name].meta),
        serialize.encode(again.atlases[name].meta)
      )
    end
  end)

  it("matches the committed quad metadata", function()
    for _, name in ipairs(out.order) do
      local committed = assert(serialize.decode(assert(read("assets/sprites/" .. name .. ".lua"))))
      assert.are.equal(serialize.encode(out.atlases[name].meta), serialize.encode(committed))
    end
  end)

  it("has every R1 hero asset with 4 directions and 3 track frames", function()
    local s = out.atlases.units.meta.sprites
    local want = {
      lancer = { "p1", "p2" },
      sentinel = { "enemy" },
      wasp = { "enemy" },
      hammer = { "enemy" },
      bastion = { "s4", "s3", "s2", "s1" },
    }
    for name, variants in pairs(want) do
      assert.are.equal("tank", s[name].class)
      assert.are.same(variants, s[name].variants)
      for _, v in ipairs(variants) do
        for _, dir in ipairs(spritec.DIRS) do
          assert.are.equal(3, #s[name].rects[v][dir], name .. "/" .. v .. "/" .. dir)
        end
      end
      assert.is_table(s[name].anchors.muzzle.right)
    end
    assert.are.same({ "intact", "destroyed" }, s.hq.variants)
    assert.are.equal(4, #(function()
      local l = {}
      for _, d in ipairs(spritec.DIRS) do
        l[#l + 1] = s.emplacement.rects.neutral[d]
      end
      return l
    end)())
    assert.is_false(s.target.dirs)
  end)

  it("keeps every quad inside the atlas without overlaps", function()
    local meta = out.atlases.units.meta
    local used = {}
    for _, info in pairs(meta.sprites) do
      for _, dirs in pairs(info.rects) do
        for _, frames in pairs(dirs) do
          for _, r in ipairs(frames) do
            assert.is_true(r[1] >= 0 and r[2] >= 0)
            assert.is_true(r[1] + info.w <= meta.width and r[2] + info.h <= meta.height)
            for y = r[2], r[2] + info.h - 1 do
              for x = r[1], r[1] + info.w - 1 do
                local k = y * meta.width + x
                assert.is_nil(used[k])
                used[k] = true
              end
            end
          end
        end
      end
    end
  end)

  it("passes every measurable art rule (G3_PLAN §11.1, C1)", function()
    local report = artrules.check(out)
    assert.are.same({}, report.problems)
  end)

  it("keeps source files data-only (decodable without execution)", function()
    local spec = assert(serialize.decode(read("art/src/atlases.lua")))
    for _, a in pairs(spec.atlases) do
      for _, src in ipairs(a.sources) do
        assert.is_table(serialize.decode(assert(read("art/src/" .. src))), src)
      end
    end
  end)
end)

describe("artrules detects violations (non-vacuous)", function()
  local function fresh()
    return artbuild.build(read)
  end

  local function find(out, name, variant, dir, frame)
    for _, im in ipairs(out.atlases.units.images) do
      if im.name == name and im.variant == variant and im.dir == dir and im.frame == frame then
        return im
      end
    end
  end

  local function problems_matching(out, pattern)
    local n = 0
    for _, p in ipairs(artrules.check(out).problems) do
      if p:find(pattern) then
        n = n + 1
      end
    end
    return n
  end

  it("a non-outline colour on the silhouette edge", function()
    local out = fresh()
    local im = find(out, "lancer", "p1", "up", 0)
    for i = 1, im.grid.w * im.grid.h do
      if im.grid.px[i] == out.palette.index.void then
        im.grid.px[i] = out.palette.index.gold4
        break
      end
    end
    assert.is_true(problems_matching(out, "outline set") > 0)
  end)

  it("a direction whose mask drifts from the rotated up mask", function()
    local out = fresh()
    local im = find(out, "wasp", "enemy", "left", 0)
    local n = 0
    for i = 1, im.grid.w * im.grid.h do
      if im.grid.px[i] == 0 and n < 6 then
        im.grid.px[i] = out.palette.index.void
        n = n + 1
      end
    end
    assert.is_true(problems_matching(out, "rotated up mask") > 0)
  end)

  it("two designs with near-identical silhouettes", function()
    local out = fresh()
    for _, dir in ipairs(spritec.DIRS) do
      local a = find(out, "sentinel", "enemy", dir, 0)
      local b = find(out, "hammer", "enemy", dir, 0)
      a.grid.px = { unpack(b.grid.px) }
    end
    assert.is_true(problems_matching(out, "silhouette IoU") > 0)
  end)

  it("track frames that do not animate", function()
    local out = fresh()
    local a = find(out, "lancer", "p2", "up", 0)
    local b = find(out, "lancer", "p2", "up", 1)
    b.grid.px = { unpack(a.grid.px) }
    assert.is_true(problems_matching(out, "equals frame") > 0)
  end)

  it("shading lit from the wrong side", function()
    local out = fresh()
    local im = find(out, "hammer", "enemy", "down", 0)
    -- mirror the sprite diagonally: the light now comes from the bottom-right
    local g = im.grid
    local copy = { unpack(g.px) }
    for y = 0, g.h - 1 do
      for x = 0, g.w - 1 do
        g.px[y * g.w + x + 1] = copy[(g.h - 1 - y) * g.w + (g.w - 1 - x) + 1]
      end
    end
    assert.is_true(problems_matching(out, "top%-left light") > 0)
  end)

  it("reserved faction hues on terrain", function()
    local pal = spritec.parse_gpl(read("art/palette.gpl"))
    assert.are.equal("p1_gold", artrules.reserved_hue(pal.colors[pal.index.gold3]))
    assert.are.equal("p2_teal", artrules.reserved_hue(pal.colors[pal.index.teal3]))
    assert.is_nil(artrules.reserved_hue(pal.colors[pal.index.brick3]))
    assert.is_nil(artrules.reserved_hue(pal.colors[pal.index.leaf4]))
  end)
end)

describe("review sheets and previews", function()
  local out = artbuild.build(read)

  it("produce sheets for every atlas at 1x/3x/6x plus line-up and close-ups", function()
    local names = {}
    for _, s in ipairs(artsheet.sheets(out)) do
      names[s.name] = s.zooms
      assert.is_true(s.grid.w > 0 and s.grid.h > 0)
    end
    assert.are.same({ 1, 3, 6 }, names["units-sheet"])
    assert.is_table(names["units-lineup"])
    assert.is_table(names["units-closeup"])
  end)

  it("produce one animation per animated variant with a shared palette row", function()
    local anims = artsheet.animations(out)
    assert.are.equal(9, #anims) -- lancer p1/p2, sentinel, wasp, hammer, bastion s4..s1
    for _, a in ipairs(anims) do
      assert.are.equal(12, #a.frames)
      for _, f in ipairs(a.frames) do
        for i = 1, out.palette.count do
          assert.are.equal(i, f.px[i])
        end
      end
    end
  end)
end)

describe("apng", function()
  it("computes the PNG CRC-32", function()
    assert.are.equal(0xCBF43926, apng.crc32("123456789"))
    assert.are.equal(0xAE426082, apng.crc32("IEND"))
  end)

  local function fake_png(idat, plte)
    local ihdr = string.char(0, 0, 0, 2, 0, 0, 0, 2, 8, 3, 0, 0, 0)
    return "\137PNG\r\n\26\n"
      .. apng.chunk("IHDR", ihdr)
      .. apng.chunk("PLTE", plte or "\0\0\0\255\255\255")
      .. apng.chunk("IDAT", idat)
      .. apng.chunk("IEND", "")
  end

  it("assembles acTL, fcTL and fdAT chunks in sequence", function()
    local out = apng.assemble({ fake_png("a"), fake_png("b"), fake_png("c") }, 1, 12)
    local kinds = {}
    for _, c in ipairs(apng.chunks(out)) do
      kinds[#kinds + 1] = c[1]
    end
    assert.are.same(
      { "IHDR", "acTL", "PLTE", "fcTL", "IDAT", "fcTL", "fdAT", "fcTL", "fdAT", "IEND" },
      kinds
    )
  end)

  it("refuses frames whose palettes differ", function()
    assert.has_error(function()
      apng.assemble({ fake_png("a"), fake_png("b", "\1\1\1\255\255\255") }, 1, 12)
    end)
  end)
end)

describe("Blender A/B (G3_PLAN §8.2)", function()
  local blender_ab = require("tools.lib.blender_ab")
  local out = artbuild.build(read)

  it("assigns blind labels deterministically, one of each per subject", function()
    local a, b = blender_ab.labels("seed"), blender_ab.labels("seed")
    assert.are.same(a, b)
    for _, s in ipairs(blender_ab.SUBJECTS) do
      local l = a[s.name]
      assert.are_not.equal(l.X, l.Y)
    end
  end)

  it("maps the quantised renders onto the hand-authored ramps with an outline", function()
    for _, subj in ipairs(blender_ab.SUBJECTS) do
      local data = assert(serialize.decode(assert(read("art/blender/out/" .. subj.name .. ".lua"))))
      local info = out.atlases.units.meta.sprites[subj.name]
      local def = assert(serialize.decode(assert(read(info.source))))
      local slots = spritec.slots(def.variants[subj.variant], out.materials)
      local set = blender_ab.candidate(data, slots, out.palette.index.void)
      for _, dir in ipairs(spritec.DIRS) do
        assert.are.equal(3, #set[dir])
        local g = set[dir][1]
        assert.are.same({}, artrules.outline_violations(g, out.materials.outline))
        for i = 1, g.w * g.h do
          assert.is_true(g.px[i] == 0 or out.palette.colors[g.px[i]] ~= nil)
        end
      end
    end
  end)

  it("measures the hand-authored set as direction-consistent and lit top-left", function()
    local hand = blender_ab.hand(out, "lancer", "p1")
    local m = blender_ab.measure(hand, {}, out.palette, out.materials.outline)
    assert.are.equal(0, m.dir_max)
    assert.are.equal(0, m.light_bad)
    assert.is_true(m.frames_ok)
  end)
end)
