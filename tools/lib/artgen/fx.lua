-- Effect sprites (G3 R2, Pipeline A): projectiles and trails, muzzle
-- flashes, impacts, cancel flashes, debris chunks, sparks, the multi-stage
-- tank explosion (flash, fireball, smoke), respawn and the drop shadows and
-- hit flashes derived from the frozen R1 tank sprites. Pure Lua,
-- deterministic (tools/lib/artgen/noise.lua). Effects are exempt from the
-- terrain hue rule (warm flashes are required, ART_DIRECTION §4); projectiles
-- are gameplay sprites and keep the 1 px dark outline (C1).
--
-- Every pixel is an opaque palette colour; translucency (smoke thinning,
-- fading flames) is expressed by ordered dither, never by alpha (C2).

local noise = require("tools.lib.artgen.noise")

local M = {}

local rand, bayer = noise.rand, noise.bayer

local function grid(w, h)
  local px = {}
  for i = 1, w * h do
    px[i] = 0
  end
  return { w = w, h = h, px = px }
end

local function set(g, x, y, v)
  if x >= 0 and y >= 0 and x < g.w and y < g.h then
    g.px[y * g.w + x + 1] = v
  end
end

local function get(g, x, y)
  if x >= 0 and y >= 0 and x < g.w and y < g.h then
    return g.px[y * g.w + x + 1]
  end
  return 0
end

-- Rotates a square-or-not grid 90 degrees clockwise `turns` times.
local function rotate(g, turns)
  for _ = 1, turns % 4 do
    local r = grid(g.h, g.w)
    for y = 0, g.h - 1 do
      for x = 0, g.w - 1 do
        set(r, g.h - 1 - y, x, get(g, x, y))
      end
    end
    g = r
  end
  return g
end

local TURNS = { up = 0, right = 1, down = 2, left = 3 }
M.DIRS = { "up", "right", "down", "left" }

-- Adds a 1 px outline (colour `o`) around the opaque pixels.
local function outline(g, o)
  local out = grid(g.w, g.h)
  for i = 1, g.w * g.h do
    out.px[i] = g.px[i]
  end
  for y = 0, g.h - 1 do
    for x = 0, g.w - 1 do
      if get(g, x, y) == 0 then
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
          if get(g, x + d[1], y + d[2]) ~= 0 then
            set(out, x, y, o)
            break
          end
        end
      end
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Projectiles: 4 x 6 (vertical) / 6 x 4 (horizontal), a bright core inside
-- a dark outline (C1). Core: tip, body, tail colours per variant.
--   player  white core, cool tail         (normal shot)
--   fast    white tip, gold body          (levels 1-2: fast shots)
--   power   white tip, gold body, orange  (level 3: steel-breaking shots)
--   enemy   white tip, orange body, red   (turret shots: hot, dangerous)

local function bullet_up(c, v)
  local g = grid(4, 6)
  local tip, body, tail = c.P(v.tip), c.P(v.body), c.P(v.tail)
  set(g, 1, 1, tip)
  set(g, 2, 1, tip)
  set(g, 1, 2, tip)
  set(g, 2, 2, body)
  set(g, 1, 3, body)
  set(g, 2, 3, body)
  set(g, 1, 4, tail)
  set(g, 2, 4, tail)
  local o = outline(g, c.P("void"))
  -- round the nose: the outline corners stay transparent
  set(o, 0, 0, 0)
  set(o, 3, 0, 0)
  set(o, 0, 5, 0)
  set(o, 3, 5, 0)
  return o
end

function M.bullet(spec, c)
  local out = {}
  for _, v in ipairs(spec.variants) do
    local up = bullet_up(c, v)
    local dirs = spec.axis == "v" and { "up", "down" } or { "left", "right" }
    for f, dir in ipairs(dirs) do
      out[#out + 1] = { variant = v.name, frame = f - 1, grid = rotate(up, TURNS[dir]) }
    end
  end
  return out
end

-- Trails: 2 x 3 (vertical) / 3 x 2 (horizontal) behind the projectile, two
-- shimmer frames per direction; frames: 1-2 first direction, 3-4 second.
-- Pixels thin out away from the projectile (dither), in the variant's tail
-- colours. The projectile's direction is "up": the trail sits below it.
function M.trail(spec, c)
  local out = {}
  for _, v in ipairs(spec.variants) do
    local a, b = c.P(v.trail[1]), c.P(v.trail[2])
    local dirs = spec.axis == "v" and { "up", "down" } or { "left", "right" }
    for di, dir in ipairs(dirs) do
      for f = 0, 1 do
        local g = grid(2, 3)
        -- row 0 touches the projectile tail
        set(g, f, 0, a)
        set(g, 1 - f, 0, b)
        set(g, (f + 1) % 2, 1, b)
        if v.long then
          set(g, f, 2, b)
        end
        out[#out + 1] = { variant = v.name, frame = (di - 1) * 2 + f, grid = rotate(g, TURNS[dir]) }
      end
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Muzzle flash (9 x 9, pointing up; variants = direction): a bright star
-- with flame petals, then a smaller flare, then a smoke wisp.

local MUZZLE = {
  {
    "....W....",
    "...WYW...",
    "..OYWYO..",
    ".O.YWY.O.",
    "...YWY...",
    "..O.Y.O..",
    ".........",
    ".........",
    ".........",
  },
  {
    ".........",
    "....Y....",
    "...YWY...",
    "..O.Y.O..",
    "...OYO...",
    ".........",
    ".........",
    ".........",
    ".........",
  },
  {
    ".........",
    ".........",
    "....s....",
    "...s.S...",
    "....S....",
    ".........",
    ".........",
    ".........",
    ".........",
  },
}

local function stamp(c, rows, map)
  local g = grid(#rows[1], #rows)
  for y, row in ipairs(rows) do
    for x = 1, #row do
      local ch = row:sub(x, x)
      if map[ch] then
        set(g, x - 1, y - 1, c.P(map[ch]))
      end
    end
  end
  return g
end

local FLASH_MAP = { W = "white", Y = "gold5", O = "orange", s = "metal5", S = "metal4", R = "red" }

function M.muzzle(spec, c)
  local out = {}
  for _, dir in ipairs(M.DIRS) do
    for f, rows in ipairs(MUZZLE) do
      out[#out + 1] =
        { variant = dir, frame = f - 1, grid = rotate(stamp(c, rows, FLASH_MAP), TURNS[dir]) }
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Radial effects drawn from a temperature field: the bullet-cancel flash,
-- impacts, the explosion flash and fireball, smoke and the respawn.

-- Colour of a temperature t in [0, 1] (flame ramp).
local function flame(c, t)
  if t > 0.82 then
    return c.P("white")
  elseif t > 0.62 then
    return c.P("gold5")
  elseif t > 0.44 then
    return c.P("gold4")
  elseif t > 0.28 then
    return c.P("orange")
  elseif t > 0.14 then
    return c.P("red")
  end
  return c.P("crimson")
end

-- Bullet-cancel flash (11 x 11, 5 frames): a white burst, an expanding
-- ring of gold sparks, then scattered embers.
function M.cancel(spec, c)
  local out = {}
  local R = { 2.2, 3.6, 4.6, 5.2, 5.4 }
  for f = 0, 4 do
    local g = grid(11, 11)
    for y = 0, 10 do
      for x = 0, 10 do
        local dx, dy = x - 5, y - 5
        local d = math.sqrt(dx * dx + dy * dy)
        local ray = (dx == 0 or dy == 0 or math.abs(dx) == math.abs(dy))
        if f == 0 then
          if d <= R[1] then
            set(g, x, y, c.P(d < 1.2 and "white" or "gold5"))
          elseif ray and d <= 4 then
            set(g, x, y, c.P("gold4"))
          end
        elseif f <= 2 then
          if math.abs(d - R[f + 1]) < 0.7 and (ray or rand(x, y, spec.seed + f, 3) == 0) then
            set(g, x, y, c.P(f == 1 and "gold5" or "gold4"))
          elseif d < 1.5 and f == 1 then
            set(g, x, y, c.P("white"))
          end
        else
          if math.abs(d - R[f + 1]) < 0.8 and ray and rand(x, y, spec.seed + f, 2) == 0 then
            set(g, x, y, c.P(f == 3 and "orange" or "red"))
          end
        end
      end
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

-- Impact puffs (7 x 7, 4 frames) per terrain: brick (warm dust), steel
-- (white-cyan spark star), bound (small spark at the field edge).
function M.impact(spec, c)
  local out = {}
  local kinds = {
    brick = { "gold5", "brick5", "brick4", "brick3" },
    steel = { "white", "foam", "water5", "steel4" },
    bound = { "white", "gold5", "orange", "red" },
  }
  for _, kind in ipairs({ "brick", "steel", "bound" }) do
    local cols = kinds[kind]
    for f = 0, 3 do
      local g = grid(7, 7)
      for y = 0, 6 do
        for x = 0, 6 do
          local dx, dy = x - 3, y - 3
          local d = math.sqrt(dx * dx + dy * dy)
          local r = 1 + f * 0.9
          local star = (dx == 0 or dy == 0) or (kind == "steel" and math.abs(dx) == math.abs(dy))
          if kind == "brick" then
            if d <= r and bayer(x, y) < 16 - f * 4 then
              set(g, x, y, c.P(cols[math.min(4, f + 1 + (d > r - 1 and 1 or 0))]))
            end
          elseif star and d <= r + 0.5 and d >= f - 0.5 then
            set(g, x, y, c.P(cols[math.min(4, f + 1)]))
          end
        end
      end
      out[#out + 1] = { variant = kind, frame = f, grid = g }
    end
  end
  return out
end

-- Single-pixel particles (sparks, embers): variants = palette colours.
function M.dot(spec, c)
  local out = {}
  for _, name in ipairs(spec.colors) do
    local g = grid(1, 1)
    set(g, 0, 0, c.P(name))
    out[#out + 1] = { variant = name, frame = 0, grid = g }
  end
  return out
end

-- Debris chunks (3 x 3): irregular, lit top-left, dark bottom-right.
-- Variants: brick, metal; frames = shapes.
function M.chunk(spec, c)
  local out = {}
  local ramps = {
    brick = { "brick5", "brick4", "brick3", "brick1" },
    metal = { "metal5", "metal4", "metal3", "ink" },
  }
  local shapes = {
    { "##.", "###", ".##" },
    { "##", "##", ".." },
    { ".#.", "###", "##." },
    { "###", "##.", "#.." },
    { "##.", "##.", "..." },
    { "#..", "##.", ".##" },
  }
  for _, kind in ipairs({ "brick", "metal" }) do
    local ramp = ramps[kind]
    for f, rows in ipairs(shapes) do
      local g = grid(3, 3)
      for y, row in ipairs(rows) do
        for x = 1, #row do
          if row:sub(x, x) == "#" then
            local lx, ly = x - 1, y - 1
            local t = lx + ly
            local col = t == 0 and ramp[1] or (t <= 2 and ramp[2] or ramp[3])
            local below = rows[y + 1] and rows[y + 1]:sub(x, x) == "#"
            local right = row:sub(x + 1, x + 1) == "#"
            if not below and not right then
              col = ramp[4]
            end
            set(g, lx, ly, c.P(col))
          end
        end
      end
      out[#out + 1] = { variant = kind, frame = f - 1, grid = g }
    end
  end
  return out
end

-- Explosion flash (32 x 32, 2 frames): a white core with gold rays.
-- Reduced-flash mode never draws it (C5).
function M.flash(spec, c)
  local out = {}
  for f = 0, 1 do
    local g = grid(32, 32)
    for y = 0, 31 do
      for x = 0, 31 do
        local dx, dy = x - 15.5, y - 15.5
        local d = math.sqrt(dx * dx + dy * dy)
        local ang = math.atan2(dy, dx)
        local ray = math.abs(math.sin(ang * 4)) > 0.92
        local r = f == 0 and 7 or 9
        if d <= r - 2 then
          set(g, x, y, c.P(f == 0 and "white" or (d < 3 and "white" or "gold5")))
        elseif d <= r and bayer(x, y) < (f == 0 and 12 or 7) then
          set(g, x, y, c.P("gold5"))
        elseif ray and d <= r + 6 - f * 2 and bayer(x, y) < 10 then
          set(g, x, y, c.P(f == 0 and "gold5" or "gold4"))
        end
      end
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

-- Fireball (32 x 32, 8 frames): a lumpy flame ball that swells, burns from
-- white through gold, orange and red, then breaks up into a dark smoke ring
-- (dithered holes), lit from the top-left.
function M.fireball(spec, c)
  local out = {}
  local RAD = { 5, 8, 10.5, 12, 12.8, 13.2, 13.2, 12.8 }
  local HOT = { 1.0, 0.95, 0.85, 0.72, 0.58, 0.44, 0.32, 0.22 }
  for f = 0, 7 do
    local g = grid(32, 32)
    local r0 = RAD[f + 1]
    for y = 0, 31 do
      for x = 0, 31 do
        local dx, dy = x - 15.5, y - 15.5
        local ang = math.atan2(dy, dx)
        local lump = 1
          + (rand(math.floor((ang + 3.2) * 3), 0, spec.seed, 100) - 50) / 400
          + (rand(math.floor((ang + 3.2) * 7), 1, spec.seed, 100) - 50) / 600
        local d = math.sqrt(dx * dx + dy * dy) / (r0 * lump)
        if d <= 1 then
          local grain = (noise.value(x + f * 3, y - f * 2, 4, spec.seed + 2) - 128) / 700
          local lit = -(dx + dy) / (r0 * 6)
          local t = (1 - d) * 1.15 * HOT[f + 1] + grain + lit
          -- the rim cools into smoke as the ball ages
          local smoke = f >= 4 and d > 0.95 - (f - 4) * 0.13
          local holes = f >= 5 and bayer(x, y) < (f - 4) * 3 and d > 0.4
          if not holes then
            if smoke then
              local s = (dx + dy < 0) and "metal4" or "metal3"
              if bayer(x, y) < 5 then
                s = "asph4"
              end
              set(g, x, y, c.P(s))
            else
              set(g, x, y, flame(c, t))
            end
          end
        end
      end
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

-- Smoke puff (12 x 12, 6 frames): a soft grey ball that grows, drifts and
-- thins out through ordered dither. Two variants of lumpiness.
function M.smoke(spec, c)
  local out = {}
  for v = 0, 1 do
    for f = 0, 5 do
      local g = grid(12, 12)
      local r = 2.4 + f * 0.65
      for y = 0, 11 do
        for x = 0, 11 do
          local dx, dy = x - 5.5, y - 5.5
          local ang = math.atan2(dy, dx)
          local lump = 1 + (rand(math.floor((ang + 3.2) * 3), v, spec.seed, 100) - 50) / 300
          local d = math.sqrt(dx * dx + dy * dy) / (r * lump)
          if d <= 1 and bayer(x, y) >= math.max(0, f - 1) * 3 then
            local lit = -(dx + dy) / r
            local col = lit > 0.5 and "metal5" or (lit > -0.3 and "metal4" or "metal3")
            if d > 0.85 and lit < 0 then
              col = "asph4"
            end
            set(g, x, y, c.P(col))
          end
        end
      end
      out[#out + 1] = { variant = "v" .. v, frame = f, grid = g }
    end
  end
  return out
end

-- Respawn (32 x 32, 8 frames): four corner brackets close in on the tank
-- box, a scan line sweeps down, and the box flashes as the tank resolves.
-- Neutral cool colours (no faction hue): foam, water5, white.
function M.spawn(spec, c)
  local out = {}
  for f = 0, 7 do
    local g = grid(32, 32)
    local inset = math.max(0, 6 - f) -- brackets converge onto the 24 px box at 4
    local lo, hi = 4 - inset, 27 + inset
    local col = c.P(f % 2 == 0 and "foam" or "white")
    local L = 5
    for k = 0, L - 1 do
      for _, p in ipairs({
        { lo + k, lo },
        { lo, lo + k },
        { hi - k, lo },
        { hi, lo + k },
        { lo + k, hi },
        { lo, hi - k },
        { hi - k, hi },
        { hi, hi - k },
      }) do
        set(g, p[1], p[2], col)
      end
    end
    if f >= 1 and f <= 5 then
      local sy = 4 + (f - 1) * 6
      for x = 5, 26 do
        if bayer(x, sy) < 12 then
          set(g, x, sy, c.P("water5"))
        end
        if bayer(x, sy - 1) < 4 then
          set(g, x, sy - 1, c.P("foam"))
        end
      end
    end
    if f == 6 then
      for x = 4, 27 do
        set(g, x, 4, c.P("white"))
        set(g, x, 27, c.P("white"))
      end
      for y = 4, 27 do
        set(g, 4, y, c.P("white"))
        set(g, 27, y, c.P("white"))
      end
    end
    -- sparkles converge with the brackets
    local st = noise.stream(spec.seed + f)
    for _ = 1, 6 - math.floor(f / 2) do
      local a = st(628) / 100
      local rr = 15 - f * 1.4
      set(g, math.floor(15.5 + math.cos(a) * rr), math.floor(15.5 + math.sin(a) * rr), c.P("white"))
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

-- Blocked-respawn marker (28 x 28, 2 frames): pulsing corner brackets
-- around the occupied spawn box.
function M.spawn_mark(spec, c)
  local out = {}
  for f = 0, 1 do
    local g = grid(28, 28)
    local col = c.P(f == 0 and "foam" or "water4")
    for k = 0, 5 do
      for _, p in ipairs({
        { k, 0 },
        { 0, k },
        { 27 - k, 0 },
        { 27, k },
        { k, 27 },
        { 0, 27 - k },
        { 27 - k, 27 },
        { 27, 27 - k },
      }) do
        set(g, p[1], p[2], col)
      end
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

------------------------------------------------------------------------------
-- Derived from the frozen R1 sprites (read from the units atlas built just
-- before; the units atlas itself is unchanged).

local function unit_images(ctx, name)
  local list = {}
  for _, im in ipairs(ctx.built.units.images) do
    if im.name == name then
      list[#list + 1] = im
    end
  end
  return list
end

-- Drop shadows (shader-off form, C2): the sprite's silhouette as a void
-- checkerboard, two parities so the dither stays fixed to the screen as the
-- tank moves (parity = (x + y) mod 2 of the draw position). Variants are
-- directions; frames 1-2 = parity 0/1. Drawn 2 px down-right of the sprite.
function M.shadow(spec, c)
  local out = {}
  local VOID = c.P("void")
  local first = {}
  for _, im in ipairs(unit_images(c, spec.unit)) do
    local key = im.dir
    if not first[key] and im.frame == 0 then
      first[key] = im
    end
  end
  for _, dir in ipairs(M.DIRS) do
    local im = first[dir] or first.up
    for parity = 0, 1 do
      local g = grid(im.grid.w, im.grid.h)
      for y = 0, g.h - 1 do
        for x = 0, g.w - 1 do
          if im.grid.px[y * g.w + x + 1] ~= 0 and (x + y + parity) % 2 == 0 then
            set(g, x, y, VOID)
          end
        end
      end
      out[#out + 1] = { variant = dir, frame = parity, grid = g }
    end
  end
  return out
end

-- Hit flash of a dummy (never destroyed: it lights up and sparks): the
-- sprite with every non-outline pixel lifted to a bright tone (a light ramp
-- keyed by the original luminance order), outline kept. Variants are
-- directions; frame 1 = full flash, frame 2 = reduced (C5 reduced-flash).
function M.hitflash(spec, c)
  local out = {}
  local outline_set = { [c.P("void")] = true, [c.P("ink")] = true }
  local full = { "steel5", "white", "white" }
  local reduced = { "steel3", "steel4", "steel5" }
  local first = {}
  for _, im in ipairs(unit_images(c, spec.unit)) do
    if not first[im.dir] and im.frame == 0 then
      first[im.dir] = im
    end
  end
  for _, dir in ipairs(M.DIRS) do
    local im = first[dir] or first.up
    for f, ramp in ipairs({ full, reduced }) do
      local g = grid(im.grid.w, im.grid.h)
      for y = 0, g.h - 1 do
        for x = 0, g.w - 1 do
          local v = im.grid.px[y * g.w + x + 1]
          if v ~= 0 then
            if outline_set[v] then
              set(g, x, y, v)
            else
              local col = c.pal.colors[v]
              local lum = col.r * 0.3 + col.g * 0.59 + col.b * 0.11
              local k = lum < 70 and 1 or (lum < 150 and 2 or 3)
              set(g, x, y, c.P(ramp[k]))
            end
          end
        end
      end
      out[#out + 1] = { variant = dir, frame = f - 1, grid = g }
    end
  end
  return out
end

return M
