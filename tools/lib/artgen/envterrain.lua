-- Original G7 field textures. Only the small overlays with a shared shape
-- signature reuse Classic generators. The Classic generator stays frozen.
local classic = require("tools.lib.artgen.terrain")
local noise = require("tools.lib.artgen.noise")
local grid = require("tools.lib.spritec").new_grid
local plan = require("src.render.terrain_plan")

local M = {}
local rand, value = noise.rand, noise.value

local function put(g, x, y, color)
  if x >= 0 and y >= 0 and x < g.w and y < g.h then
    g.px[y * g.w + x + 1] = color
  end
end

local function fill(g, x, y, w, h, color)
  for dy = 0, h - 1 do
    for dx = 0, w - 1 do
      put(g, x + dx, y + dy, color)
    end
  end
end

local function image(spec, g)
  return { { variant = spec.style, frame = 0, grid = g } }
end

local function line(x, y, x1, y1, plot)
  local dx, dy = math.abs(x1 - x), -math.abs(y1 - y)
  local sx, sy = x < x1 and 1 or -1, y < y1 and 1 or -1
  local err = dx + dy
  while true do
    plot(x, y)
    if x == x1 and y == y1 then
      return
    end
    local e = 2 * err
    if e >= dy then
      x, err = x + sx, err + dy
    end
    if e <= dx then
      y, err = y + sy, err + dx
    end
  end
end

function M.countryside(spec, c)
  local P, seed = c.P, spec.seed
  local grass, shade, dirt, straw = P("leaf5"), P("leaf4"), P("gold1"), P("gold2")
  local g = grid(spec.w, spec.h, grass)
  -- Softly broken mowing windrows cross the field. Clusters of cut grass
  -- follow the rows, with room between them for tank silhouettes.
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local bend = math.floor(value(x, y, 92, seed) / 8)
      local row = (math.floor((x + 5 * y) / 5) + bend) % 32
      local grain = value(x, y, 13, seed + 1)
      local windrow = (row < 4 and grain < 174) or (row < 8 and grain < 120)
      if windrow and (math.floor(x / 2) + y) % 3 == 0 then
        put(g, x, y, shade)
      elseif
        row >= 10
        and row <= 12
        and grain < 125
        and rand(math.floor(x / 2), y, seed + 2, 25) == 0
      then
        put(g, x, y, straw)
      end
    end
  end
  for _, track in ipairs(spec.tracks) do
    for i = 2, #track do
      local a, b = track[i - 1], track[i]
      local horizontal = math.abs(b[1] - a[1]) >= math.abs(b[2] - a[2])
      line(a[1], a[2], b[1], b[2], function(x, y)
        local width = 4 + rand(math.floor(x / 7), math.floor(y / 7), seed + i, 3)
        if horizontal then
          fill(g, x, y - 2, 1, width, dirt)
        else
          fill(g, x - 2, y, width, 1, dirt)
        end
        if rand(x, y, seed + 3, 3) == 0 then
          put(g, horizontal and x or x - 1, horizontal and y - 1 or y, straw)
        end
      end)
    end
  end
  local st = noise.stream(seed + 4)
  for _ = 1, spec.tufts do
    local x, y = st(g.w - 3), st(g.h - 3)
    put(g, x, y + 1, shade)
    put(g, x + 1, y + 2, shade)
    put(g, x + 2, y, shade)
    put(g, x + 2, y + 1, shade)
  end
  for _, stone in ipairs(spec.stones) do
    local x, y = stone[1], stone[2]
    fill(g, x, y + 1, 3, 1, P("ink"))
    put(g, x, y, P("metal3"))
    put(g, x + 1, y, P("metal4"))
  end
  return image(spec, g)
end

function M.industrial(spec, c)
  local P, seed = c.P, spec.seed
  local seam, concrete, worn = P("asph2"), P("asph3"), P("asph4")
  local ink, rust, metal = P("ink"), P("gold1"), P("metal3")
  local g = grid(spec.w, spec.h, concrete)
  local y, row = -19, 0
  while y < g.h do
    local h = spec.slabs[row % #spec.slabs + 1]
    local x, col = -(19 + (row * 11) % 23), 0
    while x < g.w do
      local w = spec.slabs[(col * 5 + row * 3) % #spec.slabs + 1]
      local wear = rand(col, row, seed, 7)
      for by = 1, h - 2 do
        for bx = 1, w - 2 do
          local region = value(x + bx, y + by, 11, seed + 1)
          if (wear >= 4 and region > 131) or (wear >= 2 and region > 172) then
            put(g, x + bx, y + by, worn)
          elseif region < 81 then
            put(g, x + bx, y + by, seam)
          end
        end
      end
      fill(g, x, y, w, 1, ink)
      fill(g, x, y + 1, 1, h - 1, ink)
      fill(g, x + 1, y + h - 1, w - 1, 1, seam)
      if wear % 2 == 0 then
        local ox, oy = x + 5 + wear, y + h - 9
        fill(g, ox, oy, 5, 2, seam)
        fill(g, ox + 1, oy + 2, 3, 1, seam)
        fill(g, ox + 2, oy + 1, 2, 1, ink)
        fill(g, x + 2, y + 4, 1, 2 + wear, rust)
      end
      x, col = x + w, col + 1
    end
    y, row = y + h, row + 1
  end
  for _, drain in ipairs(spec.drains) do
    local x, ry = drain[1], drain[2]
    fill(g, x, ry, 16, 5, seam)
    fill(g, x + 1, ry + 1, 14, 3, ink)
    for dx = 2, 13, 2 do
      fill(g, x + dx, ry + 1, 1, 3, metal)
    end
  end
  local orange = P("orange")
  for _, sign in ipairs(spec.hazards) do
    local x, ry = sign[1], sign[2]
    for stripe = 0, 1 do
      local sx = x + stripe * 12
      -- Paint is a continuous bar with an ink perimeter. Diagonal
      -- steps overlap so a stripe never breaks into projectile-sized dots.
      for dx = -1, 15 do
        fill(g, sx + dx, ry + math.floor(dx / 3) - 2, 1, 5, ink)
      end
      for dx = 0, 14 do
        fill(g, sx + dx, ry + math.floor(dx / 3) - 1, 1, 2, orange)
      end
    end
  end
  return image(spec, g)
end

function M.brick(spec, c)
  local g, seed = grid(spec.w, spec.h, c.P("brick1")), spec.seed
  local rural = spec.style == "countryside"
  local b2, b3, b4, b5 = c.P("brick2"), c.P("brick3"), c.P("brick4"), c.P("brick5")
  for y = 0, g.h - 1, 6 do
    local course = y / 6
    for x = -6 * (course % 2), g.w - 1, 12 do
      local kind = rand(x, course, seed, 12)
      -- Eleven pixels of face, split by wear rather than a second seam.
      -- The shadow below the face and its dark joint form the 2px mortar.
      fill(g, x, y, 11, 4, b3)
      fill(g, x, y + 4, 11, 1, b2)
      if spec.style == "winter" then
        fill(g, x, y, 11, 1, b5)
        fill(g, x + 1, y + 1, 7, 1, b4)
        put(g, x + 8 + kind % 3, y + 2, b2)
      elseif spec.style == "stronghold" then
        fill(g, x + 1, y, 8, 1, b5)
        fill(g, x, y + 1, 2, 3, b2)
        fill(g, x + 3, y + 1, 6 - kind % 3, 1, b4)
        put(g, x + 5 + kind % 4, y + 3, b2)
      elseif rural then
        fill(g, x + 1, y, 6 + kind % 5, 1, b5)
        fill(g, x + 1, y + 1, 3 + kind % 5, 1, b4)
        fill(g, x + 8, y + 2, 3, 2, kind < 5 and b2 or b4)
        put(g, x + kind % 10, y + 3, kind < 5 and b2 or b4)
      else
        fill(g, x, y, 10, 1, b5)
        fill(g, x, y + 1, 10, 1, kind < 8 and b3 or b4)
        put(g, x + 10, y + 2, b2)
        if kind >= 9 then
          fill(g, x + 5, y + 3, 4, 2, b2)
        end
      end
    end
  end
  return image(spec, g)
end

function M.steel(spec, c)
  local rural = spec.style == "countryside"
  local P, out = c.P, {}
  local farm_or_cold = rural or spec.style == "winter"
  local face, frame =
    P(farm_or_cold and "metal4" or "metal5"), P(farm_or_cold and "metal3" or "metal4")
  local bevel, white =
    P(farm_or_cold and "metal5" or "steel4"), P(spec.style == "winter" and "metal5" or "steel5")
  for i = 0, spec.frames - 1 do
    local g = grid(12, 12, frame)
    fill(g, 1, 1, 10, 10, face)
    fill(g, 1, 1, 10, 1, bevel)
    fill(g, 1, 1, 1, 10, bevel)
    fill(g, 0, 11, 12, 1, P("ink"))
    fill(g, 11, 0, 1, 12, P("ink"))
    put(g, 1, 1, white)
    for _, x in ipairs({ 2, 9 }) do
      for _, y in ipairs({ 2, 9 }) do
        put(g, x, y, P("ink"))
        put(g, x + 1, y - 1, bevel)
      end
    end
    if spec.style == "winter" then
      fill(g, 4, 4, 5, 1, frame)
      fill(g, 4, 5, 3 + i % 2, 1, bevel)
      put(g, 8 - i, 7, frame)
    elseif spec.style == "stronghold" then
      fill(g, 3, 6, 6, 2, frame)
      fill(g, 3, 5, 6, 1, bevel)
      for _, x in ipairs({ 2, 9 }) do
        for _, y in ipairs({ 2, 9 }) do
          put(g, x, y + 1, P("ink"))
          put(g, x + 1, y, frame)
        end
      end
    elseif rural then
      fill(g, 3, 4 + i, 3 + i, 1, bevel)
      fill(g, 4 + i, 8, 3, 1, frame)
    else
      -- Recessed reinforcing ribs, shortened on the last variant.
      for x = 4, 8, 3 do
        fill(g, x, 3 + i % 2, 1, 6 - math.floor(i / 2), frame)
        fill(g, x + 1, 3 + i % 2, 1, 5 - math.floor(i / 2), bevel)
      end
    end
    out[#out + 1] = { variant = "plate", frame = i, grid = g }
  end
  return out
end

function M.water(spec, c)
  local g = grid(spec.w, spec.h, c.P("water2"))
  local deep, ripple = c.P("water1"), c.P("water3")
  local rural = spec.style == "countryside"
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local depth = plan.water_depth(x, y)
      local bend = math.floor(value(x, y, 38, spec.seed) / (rural and 14 or 42))
      local streak = (y + bend) % (rural and 11 or 13)
      local wash = value(x, y, 12, spec.seed + 1)
      if spec.style == "winter" and (wash < 145 or (streak >= 3 and streak <= 8)) then
        put(g, x, y, deep)
      elseif spec.style == "stronghold" and streak > 4 and streak < 8 and wash < 142 then
        put(g, x, y, deep)
      elseif depth < 76 and wash < 186 then
        put(g, x, y, deep)
      elseif (streak == 1 or streak == 2) and wash > 123 then
        put(g, x, y, ripple)
      elseif streak > 8 and wash < 87 then
        put(g, x, y, deep)
      end
    end
  end
  return image(spec, g)
end

local function bank_xy(side, a, d)
  if side == "n" then
    return a, d
  elseif side == "s" then
    return a, 5 - d
  elseif side == "w" then
    return d, a
  end
  return 5 - d, a
end

function M.shore(spec, c)
  local out = classic.shore(spec, c)
  local rural = spec.style == "countryside"
  local P = c.P
  local dark, mid, light, foam = P("water1"), P("water3"), P("water5"), P("foam")
  for _, im in ipairs(out) do
    local phase = im.frame % plan.FOAM_PHASES
    local kind = math.floor(im.frame / plan.FOAM_PHASES)
    local side = im.variant
    if #side == 1 then
      if spec.style == "winter" then
        -- Snow shelf inside the outer wet-cell edge and periodically
        -- broken inlets. The luminous crest stays on the water side.
        for a = 0, 5 do
          local x, y = bank_xy(side, a, 0)
          local wet = (a + kind * 2) % 7 == 4
          put(im.grid, x, y, wet and mid or P("steel5"))
          local x1, y1 = bank_xy(side, a, 1)
          put(im.grid, x1, y1, wet and dark or P("ice2"))
          local x2, y2 = bank_xy(side, a, 2)
          put(im.grid, x2, y2, (phase + a) % 8 == 3 and foam or 0)
        end
      elseif rural then
        -- A small cluster of reed stems bends inside the bank, confined
        -- to the darker north/west edge of the wet cell.
        if side == "n" or side == "w" then
          local a = 1 + kind * 2
          for d = 0, 2 + kind % 2 do
            local x, y = bank_xy(side, a - (d == 3 and 1 or 0), d)
            put(im.grid, x, y, dark)
          end
          local x, y = bank_xy(side, math.min(5, a + 1), 2)
          put(im.grid, x, y, mid)
        end
      else
        -- Straight retaining lip, with a seam on one of the three
        -- profiles and a thin catchlight travelling just inside it.
        for a = 0, 5 do
          local x, y = bank_xy(side, a, 0)
          put(im.grid, x, y, a == 1 + kind * 2 and dark or mid)
          local x1, y1 = bank_xy(side, a, 1)
          local x2, y2 = bank_xy(side, a, 2)
          put(im.grid, x1, y1, dark)
          put(im.grid, x2, y2, 0)
          if (side == "s" or side == "e") and (phase + a + 2 * kind) % 8 < 3 then
            put(im.grid, x2, y2, phase == 3 and a == 2 and foam or light)
          end
        end
      end
    end
  end
  return out
end

function M.water_crest(spec, c)
  local out = {}
  for _, length in ipairs(plan.CREST_LEN) do
    for phase = 0, 2 do
      local g = grid(spec.w, spec.h)
      local first = phase == 0 and 1 or 0
      fill(
        g,
        first,
        0,
        length - first,
        1,
        c.P((phase == 0 or spec.style == "winter") and "water4" or "water5")
      )
      if phase == 2 then
        fill(g, 2, 0, math.min(2, length - 2), 1, c.P("foam"))
      end
      out[#out + 1] = { variant = "len" .. length, frame = phase, grid = g }
    end
  end
  return out
end

function M.ice(spec, c)
  local P, seed = c.P, spec.seed
  local g = grid(spec.w, spec.h, P("ice3"))
  local low, sheen = P("ice2"), P("foam")
  local rural = spec.style == "countryside"
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local haze = value(x, y, 47, seed)
      if haze < 75 then
        put(g, x, y, low)
      elseif haze < 79 and (x + y) % 2 == 0 then
        put(g, x, y, low)
      elseif (x + (rural and 2 or 3) * y) % 53 < 3 and haze > 153 then
        put(g, x, y, sheen)
      end
    end
  end
  local st = noise.stream(seed + 1)
  for _ = 1, spec.cracks do
    local x, y = st(g.w), st(g.h)
    local dx, dy = 8 + st(24), st(13) - 16
    local function crack(px, py)
      put(g, px, py + 1, sheen)
      put(g, px, py, low)
    end
    line(x, y, x + dx, y + dy, crack)
    line(x + dx, y + dy, x + dx + 8, y + dy - 14, crack)
    line(x + dx, y + dy, x + dx + 13, y + dy + 3, crack)
  end
  return image(spec, g)
end

function M.forest(spec, c)
  local rural = spec.style == "countryside"
  local low, mid, high =
    c.P("leaf1"), c.P(rural and "leaf2" or "leaf3"), c.P(rural and "leaf3" or "leaf4")
  local g, seed, pitch = grid(spec.w, spec.h, mid), spec.seed, spec.pitch
  -- Jittered overlapping crowns. A broader, dim lower-right lobe and
  -- two smaller highlight shapes give each crown a consistent light side.
  for cy = -1, math.ceil(g.h / pitch) do
    for cx = -1, math.ceil(g.w / pitch) do
      local x = cx * pitch + rand(cx, cy, seed, 11) + (cy % 2) * math.floor(pitch / 2)
      local y = cy * pitch + rand(cx, cy, seed + 1, 10)
      local rx, ry = 4 + rand(cx, cy, seed + 2, rural and 4 or 6), rural and 5 or 7
      for dy = -ry, ry do
        for dx = -rx, rx do
          local edge = dx * dx * ry * ry + dy * dy * rx * rx
          local radius = rx * rx * ry * ry
          local jag = rand(x + dx, y + dy, seed + 3, 5)
          if edge * 10 < radius * (8 + jag) then
            local color = mid
            if (dy + dx >= 3 and edge * 4 > radius * 2) or (dy > 2 and jag == 0) then
              color = low
            elseif dx + dy <= -4 and edge * 4 < radius * 3 then
              color = high
            end
            put(g, x + dx, y + dy, color)
          end
        end
      end
      put(g, x - 2, y - 1, high)
      put(g, x + 1, y - 3, high)
    end
  end
  return image(spec, g)
end

function M.overlay(spec, c)
  local base = spec.side and "forest_band" or spec.name
  local result = classic[base](spec, {
    P = function(name)
      return c.P((spec.replace or {})[name] or name)
    end,
  })
  for _, im in ipairs(result) do
    if im.variant == "classic" then
      im.variant = spec.style
    end
  end
  return result
end

function M.lamp(spec, c)
  local g = grid(spec.w, spec.h)
  local P = c.P
  local roles =
    { ["#"] = P("ink"), o = P("orange"), d = P("metal4"), W = P("white"), s = P("metal5") }
  for y, row in ipairs(spec.rows) do
    for x = 1, #row do
      put(g, x - 1, y - 1, roles[row:sub(x, x)] or 0)
    end
  end
  return image(spec, g)
end

-- Packed snow in lee banks and wind-sculpted tongues. Each shaded band
-- breaks into thin contours on its lit side, leaving broad quiet snow.
function M.winter(spec, c)
  local P, seed = c.P, spec.seed
  local g = grid(spec.w, spec.h, P("steel5"))
  local drift, packed = P("steel4"), P("steel3")
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local cloud = value(x, y, 56, seed)
      local bend = math.floor(value(x, y, 50, seed + 1) / 10)
      local sweep = (y + bend + math.floor(x / 14)) % 14
      if cloud > 129 and (sweep == 0 or (sweep == 1 and (x + y) % 2 == 0)) then
        put(g, x, y, drift)
      elseif cloud > 180 and sweep == 4 and x % 4 ~= 0 then
        put(g, x, y, drift)
      elseif cloud > 158 and rand(x, y, seed, 181) == 0 then
        put(g, x, y, P("white"))
      end
    end
  end
  for _, trail in ipairs(spec.trails) do
    for i = 0, trail[3] do
      local x = trail[1] + i * trail[4]
      local y = trail[2] + i * trail[5] + math.floor(i * i / 22)
      local side = i % 2
      put(g, x + side * 4, y - side * 3, packed)
      put(g, x + side * 4 + 1, y - side * 3, drift)
      put(g, x + side * 4, y - side * 3 + 1, drift)
    end
  end
  for _, post in ipairs(spec.posts) do
    local x, y = post[1], post[2]
    fill(g, x, y, 2, 4, P("metal3"))
    fill(g, x + 1, y + 3, 3, 1, P("ink"))
    put(g, x, y - 1, P("white"))
  end
  return image(spec, g)
end

function M.stronghold(spec, c)
  local P, seed = c.P, spec.seed
  local g = grid(spec.w, spec.h, P("asph2"))
  local seam, earth, worn = P("asph1"), P("gold1"), P("asph3")
  local top, row = -3, 0
  while top < g.h do
    local height = spec.pitches[row % #spec.pitches + 1]
    local x, column = -2 - row % 3 * 4, 0
    while x < g.w do
      local width = spec.pitches[(2 * row + column) % #spec.pitches + 1]
      local ash = value(x, top, 43, seed)
      local ruined = ash < 77
      local lip = ash > 140 and worn or seam
      if ruined then
        -- Scorched silt spreads past the original stone outline. The pale
        -- exposed aggregate is a short broken edge, never a wall course.
        local color = ash < 63 and earth or seam
        for dy = 1, height - 2 do
          for dx = 1, width - 2 do
            local edge = math.min(dx, dy, width - 1 - dx, height - 1 - dy)
            if edge + rand(x + dx, top + dy, seed + 1, 4) > 4 then
              put(g, x + dx, top + dy, color)
            end
          end
        end
        fill(g, x + 3, top + 2, 2 + column % 3, 1, lip)
      else
        fill(g, x, top + 1, 1, height - 2, seam)
        fill(g, x + 1, top, width - 1, 1, seam)
        fill(g, x + 2, top + 1, width - 4, 1, lip)
        if ash > 156 then
          put(g, x + width - 3, top + height - 3, worn)
          fill(g, x + width - 5, top + height - 2, 3, 1, seam)
        end
      end
      x, column = x + width, column + 1
    end
    top, row = top + height, row + 1
  end
  for _, pile in ipairs(spec.rubble) do
    local x, y = pile[1], pile[2]
    for i = 0, 7 do
      local dx, dy = rand(i, x, seed, 29) - 14, rand(i, y, seed, 19) - 9
      local size = 2 + rand(i, x, seed + 1, 3)
      local color = i % 3 == 0 and P("metal3") or seam
      fill(g, x + dx, y + dy, size, 1, color)
      fill(g, x + dx + 1, y + dy + 1, size - 1, 1, color)
    end
    put(g, x + 3, y - 1, P("gold2"))
    put(g, x - 5, y + 7, P("gold2"))
  end
  for _, grate in ipairs(spec.grates) do
    local x, y = grate[1], grate[2]
    fill(g, x, y, 6, 4, P("ink"))
    fill(g, x + 1, y + 1, 4, 1, P("metal3"))
    fill(g, x + 1, y + 3, 4, 1, P("metal3"))
  end
  return image(spec, g)
end

function M.sheet_ice(spec, c)
  local P, seed = c.P, spec.seed
  local g = grid(spec.w, spec.h, P("ice2"))
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      local angle = x + y * 2
      local cloud = value(x, y, 61, seed)
      if (angle % 67 < 11 and cloud > 88) or (angle % 83 == 0 and cloud > 121) then
        put(g, x, y, P("ice3"))
      end
    end
  end
  for _, split in ipairs(spec.splits) do
    local x, y, dx, dy = unpack(split)
    local function crack(px, py)
      put(g, px, py, P("water5"))
      put(g, px, py + 1, P("ice3"))
    end
    line(x, y, x + dx, y + dy, crack)
    line(x + dx, y + dy, x + dx + 12, y + dy - 7, crack)
    line(x + dx, y + dy, x + dx + 5, y + dy + 10, crack)
  end
  return image(spec, g)
end

function M.snow_rim(spec, c)
  local out = classic.ice_edge(spec, c)
  for _, im in ipairs(out) do
    im.grid = grid(spec.w, spec.h)
    for a = 0, 5 do
      local x, y = bank_xy(im.variant, a, 0)
      put(im.grid, x, y, c.P("ink"))
    end
    for a = 1, 4 do
      local x, y = bank_xy(im.variant, a, 1)
      put(im.grid, x, y, c.P("ice3"))
    end
  end
  return out
end

function M.conifers(spec, c)
  local P, seed = c.P, spec.seed
  local g = grid(spec.w, spec.h, P("leaf2"))
  -- Staggered crowns with toothed boughs and snow only on lit tips.
  -- Each row keeps the snow shallow and broken across the needles.
  for row = -1, 22 do
    for col = -1, 18 do
      local x = col * 17 + row % 2 * 8 + rand(col, row, seed, 9)
      local y = row * 15 + rand(col, row, seed + 1, 8)
      local stature = rand(col, row, seed + 2, 3)
      for tier = 0, 2 do
        local tip, reach = y + tier * 4, 3 + tier + stature
        for dy = 0, 5 + stature do
          local width = math.floor(dy * reach / (5 + stature))
          fill(g, x - width, tip + dy, 2 * width + 1, 1, P("leaf1"))
          fill(g, x - width, tip + dy, width + 2, 1, P("leaf3"))
          if dy >= 2 and dy <= 4 then
            local breadth = math.min(width + 1, 2 + (tier + stature + dy) % 3)
            fill(g, x - width, tip + dy, breadth, 1, P("steel5"))
            put(g, x - width, tip + dy, P(dy == 2 and "white" or "steel5"))
            put(g, x - width + breadth, tip + dy, P("leaf4"))
          end
        end
      end
    end
  end
  return image(spec, g)
end

function M.brazier(spec, c)
  local out = {}
  local P = c.P
  local roles = {
    ["#"] = P("ink"),
    d = P("metal4"),
    s = P("metal5"),
    e = P("brick3"),
    f = P("brick5"),
    h = P("gold2"),
  }
  for i, rows in ipairs(spec.poses) do
    local g = grid(spec.w, spec.h)
    for y, row in ipairs(rows) do
      for x = 1, #row do
        put(g, x - 1, y - 1, roles[row:sub(x, x)] or 0)
      end
    end
    out[#out + 1] = { variant = spec.style, frame = i - 1, grid = g }
  end
  return out
end

return M
