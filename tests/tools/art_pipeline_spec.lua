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

describe("G3 R1 fix pass (independent review R1-05, R1-06)", function()
  local out = artbuild.build(read)
  local pal = out.palette

  local function images(name, variant, dir)
    local l = {}
    for _, im in ipairs(out.atlases.units.images) do
      if im.name == name and im.variant == variant and (not dir or im.dir == dir) then
        l[#l + 1] = im
      end
    end
    return l
  end

  local function lum(i)
    local c = pal.colors[i]
    return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
  end

  it("ships Bastion from the Blender source (owner's blind A/B choice X)", function()
    local info = out.atlases.units.meta.sprites.bastion
    assert.are.equal("blender", info.kind)
    local def = assert(serialize.decode(assert(read(info.source))))
    assert.are.equal("art/blender/out/bastion.lua", def.data)
    local data = assert(serialize.decode(assert(read(def.data))))
    for _, v in ipairs(info.variants) do
      for _, dir in ipairs(spritec.DIRS) do
        assert.are.equal(3, #data.stages[v][dir], v .. "/" .. dir)
        assert.are.equal(3, #images("bastion", v, dir))
      end
    end
  end)

  it("Bastion hit stages differ structurally, not only by palette", function()
    local def = assert(serialize.decode(assert(read("art/src/units/bastion.lua"))))
    local data = assert(serialize.decode(assert(read(def.data))))
    local order = def.variant_order
    for i = 2, #order do
      local a, b = data.stages[order[i - 1]].up[1], data.stages[order[i]].up[1]
      local changed = 0
      for y = 1, 24 do
        for x = 1, 24 do
          if
            a.mat[y]:sub(x, x) ~= b.mat[y]:sub(x, x) or a.tone[y]:sub(x, x) ~= b.tone[y]:sub(x, x)
          then
            changed = changed + 1
          end
        end
      end
      -- the rendered geometry itself changes (plates torn off, hanging,
      -- dents, scorch, crack), independently of the armour ramp
      assert.is_true(changed >= 6, order[i] .. ": only " .. changed .. " rendered cells changed")
    end
  end)

  it("Bastion armour gets darker stage by stage (luminance cue)", function()
    -- measured on the armour pixels (material 'r' in the rendered data) in
    -- every direction and frame; the hull and turret keep their tones
    local def = assert(serialize.decode(assert(read("art/src/units/bastion.lua"))))
    local data = assert(serialize.decode(assert(read(def.data))))
    local prev
    for _, v in ipairs({ "s4", "s3", "s2", "s1" }) do
      local total, n = 0, 0
      for _, dir in ipairs(spritec.DIRS) do
        for f, im in ipairs(images("bastion", v, dir)) do
          local mat = data.stages[v][dir][f].mat
          for y = 0, 23 do
            for x = 0, 23 do
              local p = im.grid.px[y * 24 + x + 1]
              if p ~= 0 and mat[y + 1]:sub(x + 1, x + 1) == "r" then
                total, n = total + lum(p), n + 1
              end
            end
          end
        end
      end
      local mean = total / n
      if prev then
        assert.is_true(
          mean < prev - 5,
          ("%s armour luminance %.1f not below %.1f"):format(v, mean, prev)
        )
      end
      prev = mean
    end
  end)

  it("refuses a Blender source whose data lacks a declared stage", function()
    local def = assert(serialize.decode(assert(read("art/src/units/bastion.lua"))))
    local data = assert(serialize.decode(assert(read(def.data))))
    data.stages.s1 = nil
    local fake = function(path)
      if path == def.data then
        return serialize.encode(data)
      end
      return read(path)
    end
    assert.has_error(function()
      artbuild.compile_source(def, out.palette, out.materials, fake)
    end, "bastion: no rendered stage s1")
  end)

  it("keeps the Bastion silhouette identical across hit stages", function()
    for _, dir in ipairs(spritec.DIRS) do
      local base = images("bastion", "s4", dir)[1].grid
      for _, v in ipairs({ "s3", "s2", "s1" }) do
        assert.are.equal(
          0,
          artrules.mask_diff(base, images("bastion", v, dir)[1].grid),
          v .. "/" .. dir
        )
      end
    end
  end)

  it("the destroyed HQ is asymmetric and clearly differs from the intact HQ", function()
    local intact = images("hq", "intact")[1].grid
    local ruin = images("hq", "destroyed")[1].grid
    local asym, diff = 0, 0
    for y = 0, 23 do
      for x = 0, 23 do
        local v = ruin.px[y * 24 + x + 1]
        if v ~= ruin.px[y * 24 + (23 - x) + 1] then
          asym = asym + 1
        end
        if v ~= intact.px[y * 24 + x + 1] then
          diff = diff + 1
        end
      end
    end
    -- mirrored cracks (R1) gave 0 asymmetric pixels
    assert.is_true(asym >= 100, "only " .. asym .. " asymmetric pixels")
    assert.is_true(diff >= 200, "only " .. diff .. " pixels differ from the intact HQ")
    -- recognisable emblem fragments survive: white wing, amber beak, crimson shield
    local has = {}
    for i = 1, 24 * 24 do
      if ruin.px[i] ~= 0 then
        has[pal.colors[ruin.px[i]].name] = true
      end
    end
    assert.is_true(has.white and has.gold4 and has.crimson)
  end)

  it("keeps the R1 blind A/B record reproducible (data preserved)", function()
    for _, n in ipairs({ "lancer", "bastion" }) do
      local d = assert(serialize.decode(assert(read("art/blender/ab-r1/" .. n .. ".lua"))))
      assert.are.equal(n, d.name)
      assert.is_table(d.frames.up)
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

  it("honours only the owner-approved hue exceptions, with their exact scopes", function()
    local decl = load(read("art/src/hue_exceptions.lua"))()
    -- the committed declaration is approved and equals the approved record
    assert.matches("^APPROVED", decl.status)
    assert.are.same({}, artrules.hue_exception_problems(decl))
    assert.are.equal(2, #decl.exceptions)
    for i, ap in ipairs(artrules.APPROVED_HUE_EXCEPTIONS) do
      assert.are.same(ap.colors, decl.exceptions[i].colors)
      assert.are.same(ap.sprites, decl.exceptions[i].sprites)
      assert.are.equal(ap.band, decl.exceptions[i].band)
    end
    assert.are.same({ "brick1", "brick2" }, artrules.APPROVED_HUE_EXCEPTIONS[1].colors)
    assert.are.same({ "water1", "water2", "water3" }, artrules.APPROVED_HUE_EXCEPTIONS[2].colors)
    assert.is_table(artrules.hue_exception(decl, "brick", "brick1", "powerup_red"))
    assert.is_table(artrules.hue_exception(decl, "shore", "water3", "enemy_steel"))
    assert.is_table(
      artrules.hue_exception(decl, "shore", "water3", "enemy_steel", "terrain_industrial")
    )
    assert.is_nil(artrules.hue_exception(decl, "shore", "water3", "enemy_steel", "other"))
    -- outside the scope: another sprite, colour or band is not covered
    assert.is_nil(artrules.hue_exception(decl, "steel", "brick1", "powerup_red"))
    assert.is_nil(artrules.hue_exception(decl, "brick", "water1", "powerup_red"))
    assert.is_nil(artrules.hue_exception(decl, "water", "water1", "p1_gold"))
    local function variant(edit)
      local d = load(read("art/src/hue_exceptions.lua"))()
      edit(d)
      return d
    end
    -- a pending (unapproved) declaration covers nothing and is a problem
    local pending = variant(function(d)
      d.status = "PENDING OWNER APPROVAL"
    end)
    assert.are.equal(1, #artrules.hue_exception_problems(pending))
    assert.is_nil(artrules.hue_exception(pending, "brick", "brick1", "powerup_red"))
    -- a widened scope (extra sprite, extra colour, new entry) is rejected
    local wider = variant(function(d)
      d.exceptions[1].sprites[#d.exceptions[1].sprites + 1] = "steel"
    end)
    assert.are.equal(1, #artrules.hue_exception_problems(wider))
    assert.is_nil(artrules.hue_exception(wider, "brick", "brick1", "powerup_red"))
    local more = variant(function(d)
      d.exceptions[2].colors[#d.exceptions[2].colors + 1] = "water4"
    end)
    assert.are.equal(1, #artrules.hue_exception_problems(more))
    local extra = variant(function(d)
      d.exceptions[3] = { colors = { "gold3" }, sprites = { "ground" }, band = "p1_gold" }
    end)
    assert.are.equal(1, #artrules.hue_exception_problems(extra))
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

  it("compare two builds side by side: every after variant, before and after blocks", function()
    -- a "before" that differs from "after" in exactly one sprite pixel
    local before = artbuild.build(read)
    local lancer
    for _, im in ipairs(before.atlases.units.images) do
      if im.name == "lancer" and im.variant == "p1" and im.dir == "up" and im.frame == 0 then
        lancer = im
      end
    end
    lancer.grid = { w = 24, h = 24, px = {} }
    for i = 1, 24 * 24 do
      lancer.grid.px[i] = 0
    end
    lancer.grid.px[13 * 24 + 13] = out.palette.index.white
    local g = artsheet.compare(before, out, "units")
    local c = artsheet.compare(before, out, "units", { closeup = true })
    assert.is_true(g.w > 0 and g.h > 0 and c.w > 0 and c.h > 0)
    -- the altered before pixel is shown: first row, before block, first cell
    -- (pixel (12, 13); label 64 + 2 margin + 2 sprite offset, top 26 + 2)
    assert.are.equal(out.palette.index.white, g.px[(28 + 13) * g.w + (68 + 12) + 1])
    -- refuses builds with different palettes
    local other = artbuild.build(read)
    other.palette = spritec.parse_gpl("1 2 3\tvoid\n")
    assert.has_error(function()
      artsheet.compare(other, out, "units")
    end)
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
      local data =
        assert(serialize.decode(assert(read("art/blender/ab-r1/" .. subj.name .. ".lua"))))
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

describe("G5 items atlas (WP6a, G5_PLAN §8.3)", function()
  local out = artbuild.build(read)
  local items = out.atlases.items
  local KINDS = { "star", "grenade", "helmet", "clock", "shovel", "tank" }

  local function fresh()
    return artbuild.build(read)
  end

  local function find(o, name, variant, frame)
    for _, im in ipairs(o.atlases.items.images) do
      if im.name == name and im.variant == variant and im.frame == frame then
        return im
      end
    end
  end

  local function problems_matching(o, pattern)
    local n = 0
    for _, p in ipairs(artrules.check(o).problems) do
      if p:find(pattern) then
        n = n + 1
      end
    end
    return n
  end

  it("is the fifth atlas and every approved baseline stays pinned", function()
    assert.are.same({
      "units",
      "terrain",
      "fx",
      "ui",
      "items",
      "terrain_countryside",
      "terrain_industrial",
      "terrain_winter",
      "terrain_stronghold",
    }, out.order)
    local spec = assert(serialize.decode(read("art/src/atlases.lua")))
    assert.are.equal(
      "31473cca6e45dc99e9a0b349fc18658648061d889427199bca4c9e27a1e20aee",
      spec.atlases.units.frozen_rgba_sha256
    )
    assert.are.equal(
      "7b44ca7c451f252e5cbce0ad582903e176f58fd21b1641d06031e3d5e1284f44",
      spec.atlases.terrain.frozen_rgba_sha256
    )
    assert.are.equal(
      "f49a24a75b9a003c04c4bb3c81ab0d17e12e460fe6242d69b451e587a3b8f7d1",
      spec.atlases.fx.frozen_rgba_sha256
    )
    assert.are.equal(
      "8a3d355b7e8ce5cc0db5329b1cd61226f2d84f191f66052a40db750909631845",
      spec.atlases.ui.frozen_rgba_sha256
    )
    assert.is_nil(spec.atlases.items.frozen_rgba_sha256)
    assert.are.equal(
      "4893c8b0550d6b82e6dfdce0e7f12406059807703563ead2ce6cac2f014750ef",
      spec.atlases.terrain_countryside.frozen_rgba_sha256
    )
    assert.are.equal(
      "db845f0fbeecd282868b8edf1039aeef90adc8344186265fbb6f91ae48f5ccf5",
      spec.atlases.terrain_industrial.frozen_rgba_sha256
    )
    assert.are.equal(
      "f0d0abf765ed0615005277ff11e725648b067c810b974f397172dc7043943f74",
      spec.atlases.terrain_winter.frozen_rgba_sha256
    )
    assert.are.equal(
      "61f9cf376153836112384cced3e4a2e5e0e951a653a0b3818633da6175d4af1f",
      spec.atlases.terrain_stronghold.frozen_rgba_sha256
    )
  end)

  it("rebuilds identically and matches the committed quad metadata", function()
    local again = fresh().atlases.items
    assert.are.same(items.grid.px, again.grid.px)
    assert.are.equal(serialize.encode(items.meta), serialize.encode(again.meta))
    local committed = assert(serialize.decode(assert(read("assets/sprites/items.lua"))))
    assert.are.equal(serialize.encode(committed), serialize.encode(items.meta))
    assert.are.equal(128, items.meta.width)
    assert.are.equal(0, items.meta.height % 8)
  end)

  it("exposes the quad contract of art/src/items.lua", function()
    local s = items.meta.sprites
    assert.are.same(KINDS, s.powerup.variants)
    assert.are.same({ 20, 20, 2 }, { s.powerup.w, s.powerup.h, s.powerup.frames })
    assert.are.same({ "ring" }, s.shield.variants)
    assert.are.same({ 24, 24, 3 }, { s.shield.w, s.shield.h, s.shield.frames })
    assert.are.same({ "helmet", "clock", "shovel" }, s.hud_effect.variants)
    assert.are.same({ 9, 9, 1 }, { s.hud_effect.w, s.hud_effect.h, s.hud_effect.frames })
    for _, k in ipairs(KINDS) do
      assert.are.equal(2, #s.powerup.rects[k].up, k)
    end
    assert.are.equal(3, #s.shield.rects.ring.up)
    -- every quad lies inside the atlas and no two quads overlap
    local used = {}
    for name, info in pairs(s) do
      for _, dirs in pairs(info.rects) do
        for _, frames in pairs(dirs) do
          for _, r in ipairs(frames) do
            assert.is_true(r[1] >= 0 and r[2] >= 0, name)
            assert.is_true(r[1] + info.w <= items.meta.width, name)
            assert.is_true(r[2] + info.h <= items.meta.height, name)
            for y = r[2], r[2] + info.h - 1 do
              for x = r[1], r[1] + info.w - 1 do
                assert.is_nil(used[y * items.meta.width + x], name)
                used[y * items.meta.width + x] = true
              end
            end
          end
        end
      end
    end
  end)

  it("takes every colour from the master palette (at most 48) with a clean alpha", function()
    assert.is_true(out.palette.count <= 48)
    for _, im in ipairs(items.images) do
      for i = 1, im.grid.w * im.grid.h do
        local v = im.grid.px[i]
        assert.is_true(v == 0 or out.palette.colors[v] ~= nil)
      end
    end
  end)

  it("passes every art rule including powerup, shield and hud_icon", function()
    local report = artrules.check(out)
    assert.are.same({}, report.problems)
    local found = false
    for _, l in ipairs(report.lines) do
      found = found or l:find("items powerup: 6 icons", 1, true) ~= nil
    end
    assert.is_true(found)
  end)

  it("draws the power-up plate as a beveled red octagon with a dark outline", function()
    local pal = out.palette
    local g = find(out, "powerup", "star", 0).grid
    -- chamfered corners are transparent, the straight edges are outline
    assert.are.equal(0, g.px[1])
    assert.are.equal(0, g.px[20])
    assert.are.equal(0, g.px[19 * 20 + 1])
    assert.are.equal(0, g.px[19 * 20 + 20])
    assert.are.equal(pal.index.void, g.px[0 * 20 + 10 + 1])
    assert.are.equal(pal.index.void, g.px[10 * 20 + 0 + 1])
    -- lit NW bevel and shaded SE bevel on the red plate
    assert.are.equal(pal.index.orange, g.px[1 * 20 + 10 + 1])
    assert.are.equal(pal.index.crimson, g.px[18 * 20 + 10 + 1])
    assert.are.equal(pal.index.red, g.px[10 * 20 + 2 + 1])
  end)

  it("pulses by plate highlight only: same silhouette and glyph, different pixels", function()
    for _, k in ipairs(KINDS) do
      local a, b = find(out, "powerup", k, 0).grid, find(out, "powerup", k, 1).grid
      assert.are.equal(0, artrules.mask_diff(a, b), k)
      local differ = 0
      for i = 1, a.w * a.h do
        if a.px[i] ~= b.px[i] then
          differ = differ + 1
        end
      end
      assert.is_true(differ >= 8, k .. ": only " .. differ .. " pixels pulse")
      -- the glyph area (rows and columns 5..14) is identical in both frames
      for y = 5, 14 do
        for x = 5, 14 do
          assert.are.equal(a.px[y * 20 + x + 1], b.px[y * 20 + x + 1], k)
        end
      end
    end
  end)

  it("keeps the shield cool: never P1 gold, P2 teal or power-up red", function()
    local pal = out.palette
    local seen = {}
    for _, im in ipairs(items.images) do
      if im.name == "shield" then
        for i = 1, im.grid.w * im.grid.h do
          local v = im.grid.px[i]
          if v ~= 0 then
            seen[pal.colors[v].name] = true
            assert.is_nil(artrules.reserved_hue(pal.colors[v]), pal.colors[v].name)
          end
        end
      end
    end
    for _, n in ipairs({ "ice2", "foam", "white" }) do
      assert.is_true(seen[n], n)
    end
  end)

  it("every item sprite is original: no frozen-atlas source is reused", function()
    for _, src in ipairs(items.meta.sources) do
      assert.are.equal("art/src/items.lua", src)
    end
  end)

  describe("rules detect violations (non-vacuous)", function()
    it("a power-up edge pixel that is not an outline colour", function()
      local o = fresh()
      local im = find(o, "powerup", "clock", 0)
      im.grid.px[0 * 20 + 10 + 1] = o.palette.index.white
      assert.is_true(problems_matching(o, "outline set") > 0)
    end)

    it("a plate that loses value contrast against the ground ramp", function()
      local o = fresh()
      local saved = o.palette.colors[o.palette.index.red]
      o.palette.colors[o.palette.index.red] = { name = "red", r = 60, g = 30, b = 40 }
      assert.is_true(problems_matching(o, "plate red vs ground") > 0)
      o.palette.colors[o.palette.index.red] = saved
    end)

    it("a glyph that melts into the plate", function()
      local o = fresh()
      for _, f in ipairs({ 0, 1 }) do
        local im = find(o, "powerup", "tank", f)
        for i = 1, im.grid.w * im.grid.h do
          local v = im.grid.px[i]
          local name = v ~= 0 and o.palette.colors[v].name
          if name == "white" or name == "steel5" or name == "steel4" then
            im.grid.px[i] = o.palette.index.red
          end
        end
      end
      assert.is_true(problems_matching(o, "tank") > 0)
    end)

    it("a reserved faction hue on a power-up (P1 gold)", function()
      local o = fresh()
      local im = find(o, "powerup", "star", 0)
      im.grid.px[10 * 20 + 10 + 1] = o.palette.index.gold4
      assert.is_true(problems_matching(o, "reserved hue p1_gold") > 0)
    end)

    it("pulse frames with different silhouettes or identical pixels", function()
      local o = fresh()
      local b = find(o, "powerup", "helmet", 1)
      b.grid.px[0 * 20 + 0 + 1] = o.palette.index.void
      assert.is_true(problems_matching(o, "different silhouettes") > 0)
      o = fresh()
      local a, b2 = find(o, "powerup", "helmet", 0), find(o, "powerup", "helmet", 1)
      b2.grid.px = { unpack(a.grid.px) }
      assert.is_true(problems_matching(o, "pulse frame 2 equals frame 1") > 0)
    end)

    it("two icons with the same glyph silhouette", function()
      local o = fresh()
      for f = 0, 1 do
        local a, b = find(o, "powerup", "star", f), find(o, "powerup", "grenade", f)
        b.grid.px = { unpack(a.grid.px) }
      end
      assert.is_true(problems_matching(o, "glyph silhouettes") > 0)
    end)

    it("a shield with a P2 teal pixel or two equal frames", function()
      local o = fresh()
      local im = find(o, "shield", "ring", 0)
      for i = 1, im.grid.w * im.grid.h do
        if im.grid.px[i] ~= 0 then
          im.grid.px[i] = o.palette.index.teal3
          break
        end
      end
      assert.is_true(problems_matching(o, "shield") > 0)
      o = fresh()
      local a, b = find(o, "shield", "ring", 0), find(o, "shield", "ring", 1)
      b.grid.px = { unpack(a.grid.px) }
      assert.is_true(problems_matching(o, "equals frame") > 0)
    end)

    it("a HUD icon without its outline", function()
      local o = fresh()
      local im = find(o, "hud_effect", "clock", 0)
      im.grid.px[0 * 9 + 3 + 1] = o.palette.index.white
      assert.is_true(problems_matching(o, "hud_effect/clock") > 0)
    end)
  end)
end)
