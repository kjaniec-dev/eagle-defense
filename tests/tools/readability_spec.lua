-- Projectile readability (G3_PLAN §11.1.5 as clarified by C1, §18.1). The
-- complete projectile silhouette (outline + core, as built) against
-- representative terrain patches (shader-off; the shader-on half of C1 is
-- R3): every asphalt patch, brick intact and chipped, every steel plate,
-- water as drawn (every crest and foam phase), ice with and without a glint, the forest edge band
-- and a scorch decal. Per patch the silhouette passes when every core
-- colour has a contrast of >= 7 : 1 with the outline, and at least one of
-- the two silhouette tones has a WCAG contrast of >= 4.5 : 1 against the
-- patch's median luminance. The measured worst case is printed (recorded
-- with the R2 projectile art; the owner may tune the numbers, C1).

local artbuild = require("tools.lib.artbuild")
local artrules = require("tools.lib.artrules")
local fs = require("tools.lib.fs")
local terrainsheet = require("tools.lib.terrainsheet")
local plan = require("src.render.terrain_plan")
local terrain = require("src.sim.terrain")

local CORE_OUTLINE_MIN = 7
local PATCH_MIN = 4.5

describe("projectile readability (C1)", function()
  local out = artbuild.build(function(p)
    return fs.read(p)
  end)
  local pal = out.palette
  local lum = {}
  for i, c in ipairs(pal.colors) do
    lum[i] = artrules.luminance(c)
  end
  local function find(atlas, name, variant, frame)
    for _, im in ipairs(out.atlases[atlas].images) do
      if
        im.name == name
        and (not variant or im.variant == variant)
        and (not frame or im.frame == frame)
      then
        return im.grid
      end
    end
    error("no image " .. name)
  end
  local function median(grid, x0, y0, w, h)
    local list = {}
    for y = y0, y0 + h - 1 do
      for x = x0, x0 + w - 1 do
        local v = grid.px[y * grid.w + x + 1]
        if v and v ~= 0 then
          list[#list + 1] = lum[v]
        end
      end
    end
    table.sort(list)
    return list[math.floor((#list + 1) / 2)]
  end

  -- representative patches: { label, median luminance }
  local patches = {}
  local ground = find("terrain", "ground")
  for k = 0, 11 do
    local x, y = (k * 53) % 288, (k * 97) % 288
    patches[#patches + 1] = { ("asphalt %d,%d"):format(x, y), median(ground, x, y, 24, 24) }
  end
  local brick = find("terrain", "brick")
  patches[#patches + 1] = { "brick intact", median(brick, 48, 48, 24, 24) }
  for f = 0, 2 do
    patches[#patches + 1] =
      { "brick chipped " .. f, median(find("terrain", "brick_chip", "n", f), 0, 0, 6, 6) }
  end
  for f = 0, 3 do
    patches[#patches + 1] =
      { "steel plate " .. f, median(find("terrain", "steel", "plate", f), 0, 0, 12, 12) }
  end
  -- water as drawn (R2-01): the field texture with the crests of every
  -- crest phase, and the shore foam of every foam phase, composed by the
  -- runtime plan; a field of water with land islands, sampled at 24 x 24
  -- patches in deep, middle and shallow zones and along the banks
  local wcells = {}
  for i = 1, plan.N * plan.N do
    local c, r = (i - 1) % plan.N, math.floor((i - 1) / plan.N)
    local land = (c % 13 == 6 and r % 11 == 5) or (c % 13 == 5 and r % 11 == 6)
    wcells[i] = land and terrain.CODE.empty or terrain.CODE.water
  end
  for f = 0, 7 do
    local tick = f * plan.WATER_TICKS
    local g = terrainsheet.field(out, wcells, wcells, tick)
    for k = 0, 8 do
      local x, y = (k * 101) % 288, (k * 67 + 13) % 288
      patches[#patches + 1] = { ("water t%d %d,%d"):format(tick, x, y), median(g, x, y, 24, 24) }
    end
    -- single foam cells by the islands (6, 5) and (5, 6): an s bank, an e
    -- bank, and an inner corner with both
    local bank = terrainsheet.field(out, wcells, wcells, f * plan.FOAM_TICKS)
    patches[#patches + 1] = { "water s bank t" .. f, median(bank, 36, 24, 6, 6) }
    patches[#patches + 1] = { "water e bank t" .. f, median(bank, 24, 36, 6, 6) }
    patches[#patches + 1] = { "water s+e bank t" .. f, median(bank, 30, 30, 6, 6) }
  end
  local ice = find("terrain", "ice")
  patches[#patches + 1] = { "ice", median(ice, 120, 120, 24, 24) }
  patches[#patches + 1] =
    { "ice glint", median(find("terrain", "glint", "classic", 2), 0, 0, 5, 5) }
  patches[#patches + 1] =
    { "forest edge band", median(find("terrain", "forest_band_n", "classic", 0), 0, 0, 6, 2) }
  patches[#patches + 1] = { "forest canopy", median(find("terrain", "forest"), 100, 100, 24, 24) }
  patches[#patches + 1] =
    { "scorch decal", median(find("terrain", "scorch", "classic", 0), 0, 0, 24, 24) }

  it("every projectile silhouette passes on every patch", function()
    local outline = pal.index.void
    local worst_core, worst_patch = math.huge, math.huge
    local checked = 0
    for _, name in ipairs({ "bullet_v", "bullet_h" }) do
      for _, variant in ipairs({ "player", "fast", "power", "enemy" }) do
        for f = 0, 1 do
          local g = find("fx", name, variant, f)
          local counts = {}
          for _, v in ipairs(g.px) do
            if v ~= 0 and v ~= outline then
              counts[v] = (counts[v] or 0) + 1
            end
            if v ~= 0 and v ~= outline then
              local c = artrules.contrast(lum[v], lum[outline])
              worst_core = math.min(worst_core, c)
              assert.is_true(
                c >= CORE_OUTLINE_MIN,
                ("%s/%s core %s vs outline %.2f"):format(name, variant, pal.colors[v].name, c)
              )
            end
          end
          -- the dominant core tone
          local dom, best = nil, -1
          for v, n in pairs(counts) do
            if n > best or (n == best and v < dom) then
              dom, best = v, n
            end
          end
          for _, p in ipairs(patches) do
            local a = artrules.contrast(lum[dom], p[2])
            local b = artrules.contrast(lum[outline], p[2])
            local c = math.max(a, b)
            worst_patch = math.min(worst_patch, c)
            assert.is_true(c >= PATCH_MIN, ("%s/%s on %s: %.2f"):format(name, variant, p[1], c))
            checked = checked + 1
          end
        end
      end
    end
    print(
      (
        "readability: %d silhouette/patch pairs; worst core-outline %.2f:1 (min %d),"
        .. " worst best-tone vs patch %.2f:1 (min %.1f)"
      ):format(checked, worst_core, CORE_OUTLINE_MIN, worst_patch, PATCH_MIN)
    )
  end)
end)
