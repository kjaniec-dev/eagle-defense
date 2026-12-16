-- Offline checks for the installed G7 terrain atlas candidates.
local art = require("tools.lib.artrules")
local profiles = require("config.presentation").ENVIRONMENTS
local C = require("src.sim.terrain").CODE
local lutmod = require("tools.lib.lightlut")

local M = {}
local shared = { void = true, ink = true, white = true }
local fields = {
  ground = C.empty,
  brick = C.brick,
  steel = C.steel,
  water = C.water,
  ice = C.ice,
  forest = C.forest,
}
local medians = {
  countryside = {
    ground = "leaf5",
    brick = "brick3",
    steel = "metal4",
    water = "water2",
    ice = "ice3",
    forest = "leaf2",
  },
  industrial = {
    ground = "asph3",
    brick = "brick3",
    steel = "metal5",
    water = "water2",
    ice = "ice3",
    forest = "leaf3",
  },
  winter = {
    ground = "steel5",
    brick = "brick3",
    steel = "metal4",
    water = "water1",
    ice = "ice2",
    forest = "leaf2",
  },
  stronghold = {
    ground = "asph2",
    brick = "brick3",
    steel = "metal5",
    water = "water2",
    ice = "ice3",
    forest = "leaf3",
  },
}
local limits = {
  countryside = { leaf4 = 0.25, gold1 = 0.20, gold2 = 0.10 },
  industrial = { gold1 = 0.05, metal3 = 0.15, orange = 0.03 },
  winter = { steel4 = 0.20, steel3 = 0.08, white = 0.05 },
  stronghold = { gold1 = 0.20, gold2 = 0.03, metal3 = 0.10 },
}
local grounds = {
  countryside = { "leaf5", "gold1", "ice3" },
  industrial = { "asph2", "asph3", "asph4", "ice3" },
  winter = { "steel5", "steel4", "ice2" },
  stronghold = { "asph1", "asph2", "asph3", "gold1", "ice3" },
  classic = { "asph1", "asph2", "asph3", "asph4", "ice3" },
}
local tones = {
  { "P1", "ink", "gold3", "gold4" },
  { "P2", "ink", "teal3", "teal4" },
  { "enemy", "ink", "steel3", "steel4" },
  { "armour 4", "ink", "violet2", "steel4" },
  { "armour 1", "ink", "steel1", "violet1" },
  { "power-up", "ink", "red", "white" },
  { "HQ", "ink", "steel3", "steel5" },
  { "Clock/Stun", "ink", "ice2", "ice3" },
}

function M.ground_band(luminance)
  return luminance >= 0.085 and luminance <= 0.125
end

local function lab(c)
  local function lin(v)
    v = v / 255
    return v <= 0.04045 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4
  end
  local function f(v)
    return v > 216 / 24389 and v ^ (1 / 3) or ((24389 / 27) * v + 16) / 116
  end
  local r, g, b = lin(c.r), lin(c.g), lin(c.b)
  local x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047)
  local y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
  local z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883)
  return { 116 * y - 16, 500 * (x - y), 200 * (y - z) }
end

local function distance(a, b)
  a, b = lab(a), lab(b)
  return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2)
end

local function pixel(g, x, y)
  return g.px[y * g.w + x + 1]
end

local function counts(g)
  local histogram = {}
  for _, ink in ipairs(g.px) do
    histogram[ink] = (histogram[ink] or 0) + 1
  end
  return histogram
end

local function verify_hazards(g, p, expect)
  local seen, number = {}, 0
  local neighbors = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
  for i, v in ipairs(g.px) do
    if v == p.orange and not seen[i] then
      number = number + 1
      local queue = { i }
      seen[i] = true
      local columns, xmin, xmax, head = {}, g.w, 0, 1
      while head <= #queue do
        local k = queue[head]
        head = head + 1
        local x, y = (k - 1) % g.w, math.floor((k - 1) / g.w)
        xmin, xmax = math.min(xmin, x), math.max(xmax, x)
        columns[x] = (columns[x] or 0) + 1
        for _, step in ipairs(neighbors) do
          local nx, ny = x + step[1], y + step[2]
          local idx = ny * g.w + nx + 1
          local next_color = nx >= 0 and nx < g.w and pixel(g, nx, ny)
          expect(next_color == p.ink or next_color == p.orange, "hazard paint must be ink-bordered")
          if next_color == p.orange and not seen[idx] then
            seen[idx] = true
            queue[#queue + 1] = idx
          end
        end
      end
      expect(xmax - xmin + 1 >= 12, "hazard stripe shorter than 12 pixels")
      for _, width in pairs(columns) do
        expect(width >= 2, "hazard stripe thinner than 2 pixels")
      end
    end
  end
  expect(number > 0, "hazard paint absent")
end

local function verify_material(name, im, p, owners, lum, expect)
  local g, code = im.grid, fields[im.name]
  local histogram = counts(g)
  local median = p[medians[name][im.name]]
  local share = (histogram[median] or 0) / #g.px
  for v, n in pairs(histogram) do
    expect((histogram[median] or 0) >= n, "%s has an unexpected modal colour (%d)", im.name, v)
  end
  local passed, total = 0, 0
  for by = 0, g.h - 1, 6 do
    for bx = 0, g.w - 1, 6 do
      local own, other, drift = 0, 0, 0
      for dy = 0, 5 do
        for dx = 0, 5 do
          local v = pixel(g, bx + dx, by + dy)
          drift = drift + (v == p.steel4 and 1 or 0)
          if owners[v] == code then
            own = own + 1
          elseif owners[v] then
            other = other + 1
          end
        end
      end
      expect(own >= other, "%s cell (%d,%d) classifies as another material", im.name, bx, by)
      if name == "winter" and im.name == "ground" then
        expect(drift <= 18, "snow drift dominates a cell at (%d,%d)", bx, by)
      end
      passed, total = passed + (own > other and 1 or 0), total + 1
    end
  end
  expect(passed / total >= 0.99, "%s material classification below 99%%", im.name)

  if im.name == "ground" then
    local mid = 0
    for v, n in pairs(histogram) do
      local fraction = n / #g.px
      if M.ground_band(lum[v]) then
        mid = mid + fraction
        expect(fraction <= 0.25, "dominant ground colour is in the prohibited luminance band")
      end
      local stones = name == "countryside" and (v == p.metal3 or v == p.metal4)
      local snow_detail = name == "winter" and (v == p.white or v == p.metal3)
      expect(
        owners[v] == code or v == p.ink or stones or snow_detail,
        "ground uses a foreign colour (%d)",
        v
      )
      if stones then
        expect(n >= 6 and n <= 8, "stone colour exceeds the approved stone count")
      end
    end
    expect(mid <= 0.10, "ground exceeds 10%% mid-band")
    for color, cap in pairs(limits[name]) do
      expect((histogram[p[color]] or 0) / #g.px <= cap, "ground exceeds cap for %s", color)
    end
    if name == "countryside" then
      expect(share >= 0.45, "ground is below 45%% leaf5")
    elseif name == "industrial" then
      verify_hazards(g, p, expect)
    elseif name == "winter" then
      expect(share >= 0.55, "ground is below 55%% steel5")
      expect((histogram[p.metal3] or 0) <= 24, "fence stubs exceed the allowed area")
    end
  elseif im.name == "forest" then
    local snow = 0
    for v in pairs(histogram) do
      if name == "winter" and (v == p.white or v == p.steel5) then
        snow = snow + histogram[v]
      else
        expect(owners[v] == C.forest, "canopy interior contains a hole or non-canopy colour")
      end
    end
    if name == "winter" then
      expect(snow > 0 and snow / #g.px <= 0.30, "conifer snow-cap proportion")
    end
  elseif im.name == "brick" then
    for x = 0, g.w - 1 do
      for y = 0, g.h - 1, 6 do
        expect(pixel(g, x, y + 5) == p.brick1, "brick has broken mortar")
        if (x + (y / 6 % 2) * 6) % 12 == 2 then
          expect(pixel(g, x, y) == p.brick5, "running bond is missing a lit top")
          expect(pixel(g, x, y + 4) == p.brick2, "running bond is missing mortar shade")
        end
      end
    end
  elseif im.name == "steel" then
    for a = 0, 11 do
      expect(pixel(g, 11, a) == p.ink and pixel(g, a, 11) == p.ink, "steel has a broken dark seam")
    end
    local bevel = name == "winter" and p.metal5 or p.steel5
    expect(pixel(g, 1, 1) == bevel, "steel lacks its bevel")
    expect(name ~= "winter" or not histogram[p.steel5], "steel uses snow's median")
    for _, x in ipairs({ 2, 9 }) do
      for _, y in ipairs({ 2, 9 }) do
        expect(pixel(g, x, y) == p.ink, "steel lacks one of its four bolts")
      end
    end
  elseif im.name == "ice" then
    if name == "winter" then
      expect(
        histogram[p.water5] and (histogram[p.ice3] or 0) > 0,
        "sheet ice lacks deep cracks or sheen"
      )
      expect((histogram[p.ice3] or 0) / #g.px <= 0.25, "ice sheen exceeds 25%%")
    else
      expect(histogram[p.ice2] and histogram[p.foam], "ice lacks cracks or sheen")
    end
  end
end

local function readability(name, p, lum, lut, expect)
  local function best(group, bg, ambient)
    local row = (3 + ambient) * lut.w
    local peak, background = 0, lum[lut.px[row + p[bg]]]
    for i = 2, #group do
      peak = math.max(peak, art.contrast(lum[lut.px[row + p[group[i]]]], background))
    end
    return peak
  end
  for _, ambient in ipairs({ 0, -1 }) do
    for _, group in ipairs(tones) do
      local classic = math.huge
      for _, bg in ipairs(grounds.classic) do
        classic = math.min(classic, best(group, bg, ambient))
      end
      local target = math.min(3, 0.95 * classic)
      for _, bg in ipairs(grounds[name]) do
        local score = best(group, bg, ambient)
        expect(
          score >= target,
          "%s on %s at ambient %d: %.2f < %.2f",
          group[1],
          bg,
          ambient,
          score,
          target
        )
      end
    end
  end
end

function M.check(out, ramp_data)
  local p, colors, problems, lines = out.palette.index, out.palette.colors, {}, {}
  local lum = {}
  for i, color in ipairs(colors) do
    lum[i] = art.luminance(color)
  end
  local lut = lutmod.build(ramp_data, out.palette)
  for _, name in ipairs({ "countryside", "industrial", "winter", "stronghold" }) do
    local atlas = out.atlases["terrain_" .. name]
    local function expect(ok, label, ...)
      if not ok and #problems < 30 then
        problems[#problems + 1] = name .. ": " .. label:format(...)
      end
    end
    local owners, subset = {}, {}
    for code, group in pairs(profiles[name].groups) do
      for _, color in ipairs(group) do
        expect(not owners[p[color]], "overlapping terrain colour %s", color)
        owners[p[color]] = code
      end
    end
    for _, color in ipairs(atlas.subset) do
      expect(
        not subset[p[color]] and (owners[p[color]] or shared[color]),
        "unexpected subset colour %s",
        color
      )
      subset[p[color]] = true
    end
    for v in pairs(owners) do
      expect(subset[v], "owned colour absent from subset (%d)", v)
    end
    local classic = out.atlases.terrain.meta.sprites
    for sprite, meta in pairs(atlas.meta.sprites) do
      local base = classic[sprite]
      if sprite == "lamp" or sprite == "brazier" then
        local expected = name == "industrial" and sprite == "lamp" and 1
          or name == "stronghold" and sprite == "brazier" and 3
        expect(meta.w == 6 and meta.h == 6 and meta.frames == expected, "%s schema", sprite)
      else
        expect(
          base and base.frames == meta.frames and base.w == meta.w and base.h == meta.h,
          "%s schema differs from Classic",
          sprite
        )
      end
    end
    for sprite in pairs(classic) do
      local omit = sprite == "block" or sprite == "block_band"
      expect((atlas.meta.sprites[sprite] ~= nil) ~= omit, "wrong schema membership for %s", sprite)
    end
    local fixture = profiles[name].fixtures
    if fixture then
      expect(atlas.meta.sprites[fixture.sprite], "missing fixture sprite")
    end
    expect(atlas.meta.width == 1024 and atlas.meta.height <= 768, "atlas exceeds size budget")
    for _, im in ipairs(atlas.images) do
      for v in pairs(counts(im.grid)) do
        expect(v == 0 or subset[v], "%s uses an out-of-subset colour (%d)", im.name, v)
      end
      if fields[im.name] then
        verify_material(name, im, p, owners, lum, expect)
      end
      if name == "winter" and im.name == "ice_edge" then
        local side = im.variant
        for i = 0, 5 do
          local x = side == "w" and 0 or side == "e" and 5 or i
          local y = side == "n" and 0 or side == "s" and 5 or i
          expect(pixel(im.grid, x, y) == p.ink, "broken ink rim on Winter side %s", side)
          if i > 0 and i < 5 then
            x = side == "w" and 1 or side == "e" and 4 or i
            y = side == "n" and 1 or side == "s" and 4 or i
            expect(pixel(im.grid, x, y) == p.ice3, "missing ice bevel on Winter side %s", side)
          end
        end
      end
    end
    local field_names = { "ground", "brick", "steel", "water", "ice", "forest" }
    for i, a in ipairs(field_names) do
      for j = i + 1, #field_names do
        local b = field_names[j]
        local d = distance(colors[p[medians[name][a]]], colors[p[medians[name][b]]])
        expect(d >= 22, "%s / %s: ΔE %.2f < 22", a, b, d)
        if a == "ground" and b == "forest" then
          expect(d >= 30, "forest/ground ΔE below 30")
          local contrast = art.contrast(lum[p[medians[name][a]]], lum[p[medians[name][b]]])
          expect(contrast >= 1.7, "forest/ground contrast %.2f < 1.7", contrast)
        end
      end
    end
    readability(name, p, lum, lut, expect)
    lines[#lines + 1] = name
      .. ": subset, material signatures, classification and V2 readability checked"
  end
  return { problems = problems, lines = lines }
end

return M
