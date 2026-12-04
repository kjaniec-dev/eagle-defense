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
          elseif d < 1.1 and f == 1 then
            set(g, x, y, c.P("white")) -- a small hot core (not full-bright, T1)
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

-- The explosion (G3 R2 fix pass R2-03/R2-04, owner 2026-11-29: the peak
-- visible fireball is at most 40 px). Every explosion sprite is 40 x 40, so
-- no frame can exceed the approved size; the runtime centres it on the
-- tank's box (presentation only).
M.BLAST = 40

-- Blob-dissolve test: true where a pixel is eaten away at dissolve level
-- `gone` in [0, 1]. Holes open as irregular clumps (smooth value noise on a
-- 3-4 px lattice plus a fine hash), never as a regular checkerboard
-- (R2-04); `bias` (0 = centre, 1 = rim) makes rims thin out first.
local function dissolved(x, y, gone, seed, bias, cell)
  if gone <= 0 then
    return false
  end
  local n = noise.value(x, y, cell or 4, seed) + rand(x, y, seed + 1, 48) - 24
  return n < gone * 300 * (0.55 + 0.9 * (bias or 0.5)) - 20
end

-- Explosion flash (40 x 40, 2 frames): a white core with gold rays. It is
-- drawn only with flash control "full" (T1; src/render/fx.lua).
function M.flash(spec, c)
  local out = {}
  local C = (M.BLAST - 1) / 2
  for f = 0, 1 do
    local g = grid(M.BLAST, M.BLAST)
    for y = 0, M.BLAST - 1 do
      for x = 0, M.BLAST - 1 do
        local dx, dy = x - C, y - C
        local d = math.sqrt(dx * dx + dy * dy)
        local ang = math.atan2(dy, dx)
        local ray = math.abs(math.sin(ang * 4 + 0.4)) > 0.93
        local r = f == 0 and 8 or 10
        if d <= r - 2 then
          set(g, x, y, c.P(f == 0 and "white" or (d < 4 and "white" or "gold5")))
        elseif d <= r and bayer(x, y) < (f == 0 and 12 or 7) then
          set(g, x, y, c.P("gold5"))
        elseif ray and d <= r + 8 - f * 2 and rand(x, y, spec.seed or 2190, 3) > 0 then
          set(g, x, y, c.P(f == 0 and "gold5" or "gold4"))
        end
      end
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

-- Fireball (40 x 40, 10 frames, variants "a" and "b"): an asymmetric
-- cluster of flame lobes that swells to the 40 px peak, burns from white
-- through gold, orange and red, and cools from the rim inwards into dark
-- smoke with glowing embers; the smoke then breaks up in clumps (R2-04).
-- Lit from the top-left; the whole ball drifts slightly up-left as it
-- rises. Only frames 1-2 are white-hot (flash control maps them away, T1).
--   r      overall radius (px); heat  flame temperature scale
--   smoke  the cooled fraction (temperature below it turns to smoke)
--   gone   blob dissolve of the smoke
local FIREBALL = {
  { r = 9.0, heat = 1.15, smoke = 0.00, gone = 0.00 },
  { r = 15.0, heat = 1.05, smoke = 0.00, gone = 0.00 },
  { r = 20.0, heat = 0.94, smoke = 0.03, gone = 0.00 },
  { r = 24.5, heat = 0.84, smoke = 0.08, gone = 0.00 },
  { r = 26.5, heat = 0.74, smoke = 0.17, gone = 0.02 },
  { r = 26.5, heat = 0.63, smoke = 0.30, gone = 0.06 },
  { r = 25.5, heat = 0.52, smoke = 0.46, gone = 0.14 },
  { r = 24.0, heat = 0.42, smoke = 0.64, gone = 0.27 },
  { r = 23.0, heat = 0.32, smoke = 0.82, gone = 0.44 },
  { r = 22.0, heat = 0.24, smoke = 1.00, gone = 0.62 },
}
-- Only the first two frames may burn white (full-bright, T1).
M.FIREBALL_WHITE_FRAMES = 2
M.FIREBALL_FRAMES = #FIREBALL

-- Lobes of variant `v`: centre offsets and radii as fractions of r, chosen
-- so every lobe stays inside the 40 px box (|offset| + radius <= 1).
local function lobes(seed)
  local st = noise.stream(seed)
  local out = { { ox = 0, oy = 0, rr = 0.66 } }
  for k = 1, 5 do
    local a = (k * 1.257) + st(100) / 100
    local off = 0.28 + st(24) / 100
    local rr = 0.36 + st(26) / 100
    if off + rr > 1.0 then
      rr = 1.0 - off
    end
    out[#out + 1] = { ox = math.cos(a) * off, oy = math.sin(a) * off, rr = rr }
  end
  return out
end

-- Depth of a point in the lobe union: 1 at a lobe centre, 0 on its rim,
-- negative outside every lobe.
local function lobe_depth(ls, nx, ny)
  local best = -1
  for _, l in ipairs(ls) do
    local dx, dy = nx - l.ox, ny - l.oy
    local dd = 1 - math.sqrt(dx * dx + dy * dy) / l.rr
    if dd > best then
      best = dd
    end
  end
  return best
end

local SMOKE_RAMP = { "asph4", "metal3", "metal4", "metal5" }

function M.fireball(spec, c)
  local out = {}
  local C = (M.BLAST - 1) / 2
  for vi, v in ipairs({ "a", "b" }) do
    local seed = spec.seed + vi * 31
    local ls = lobes(seed)
    for f, fr in ipairs(FIREBALL) do
      local g = grid(M.BLAST, M.BLAST)
      local r = fr.r
      -- drift up-left as the ball rises (stays inside the box: r <= 19.5)
      local cx = C - math.max(0, f - 5) * 0.25
      local cy = C - math.max(0, f - 4) * 0.35
      for y = 0, M.BLAST - 1 do
        for x = 0, M.BLAST - 1 do
          local dx, dy = x - cx, y - cy
          local lump = (noise.value(x + vi * 50, y, 5, seed + 3) - 128) / 900
          local depth = lobe_depth(ls, dx / r, dy / r) + lump
          -- round off against the 40 px box (never a flat clipped edge)
          local bx, by = x - C, y - C
          depth = math.min(depth, (19.8 - math.sqrt(bx * bx + by * by)) / 4)
          if depth > 0 then
            local grain = (noise.value(x + f * 3, y - f * 2, 3, seed + 2) - 128) / 650
            local lit = -(dx + dy) / (r * 5)
            local t = math.min(1, depth * 1.3) * fr.heat + grain + lit * fr.heat * 0.6
            if f > M.FIREBALL_WHITE_FRAMES then
              t = math.min(t, 0.8) -- gold at most: no white after the flash frames
            end
            -- the cool rim breaks up into soot before the core does
            local rim = depth < 0.12 and f >= 3
            if rim and dissolved(x, y + f, 0.35, seed + 13, 1) then
              t = -1
            end
            if t < 0 then
              t = -1 -- eaten away
            elseif t < fr.smoke * 0.62 then
              -- cooled: smoke (darker where it is fresh and in shadow)
              if not dissolved(x + vi * 7, y + f, fr.gone, seed + 9, 1 - depth) then
                local tone = 2 + math.floor(lit * 4 + 0.5) + (f >= 9 and 1 or 0)
                tone = math.max(1, math.min(#SMOKE_RAMP, tone - (depth > 0.5 and 1 or 0)))
                local col = SMOKE_RAMP[tone]
                -- embers glowing through fresh smoke
                if t > fr.smoke * 0.5 and f <= 8 and rand(x, y, seed + f, 5) == 0 then
                  col = t > fr.smoke * 0.56 and "red" or "crimson"
                end
                set(g, x, y, c.P(col))
              end
            elseif depth > 0.35 or not dissolved(x, y, fr.gone * 0.6, seed + 11, 1 - depth) then
              set(g, x, y, flame(c, t)) -- only the outer flame breaks up
            end
            if t == -1 then
              set(g, x, y, 0)
            end
          end
        end
      end
      out[#out + 1] = { variant = v, frame = f - 1, grid = g }
    end
  end
  return out
end

-- Smoke puff (16 x 16, 7 frames, variants v0 and v1): it leaves the fire
-- glowing from inside (crimson/red core under dark soot), turns into a
-- grey ball that grows and lightens as it drifts, then breaks up in
-- clumps (R2-04: blob dissolve, not a checkerboard fade).
local PUFF = {
  { r = 4.4, glow = 0.70, gone = 0.00, shade = -1 },
  { r = 5.4, glow = 0.42, gone = 0.04, shade = -1 },
  { r = 6.2, glow = 0.12, gone = 0.08, shade = 0 },
  { r = 6.8, glow = 0.00, gone = 0.16, shade = 0 },
  { r = 7.3, glow = 0.00, gone = 0.28, shade = 1 },
  { r = 7.6, glow = 0.00, gone = 0.44, shade = 1 },
  { r = 7.8, glow = 0.00, gone = 0.64, shade = 1 },
}
M.PUFF_FRAMES = #PUFF

function M.smoke(spec, c)
  local out = {}
  for v = 0, 1 do
    for f, fr in ipairs(PUFF) do
      local g = grid(16, 16)
      for y = 0, 15 do
        for x = 0, 15 do
          local dx, dy = x - 7.5, y - 7.5
          local ang = math.atan2(dy, dx)
          local lump = 1
            + (rand(math.floor((ang + 3.2) * 3), v, spec.seed, 100) - 50) / 260
            + (noise.value(x, y + v * 16, 3, spec.seed + 5) - 128) / 1100
          local d = math.sqrt(dx * dx + dy * dy) / (fr.r * lump)
          if d <= 1 and not dissolved(x + v * 16, y + f * 2, fr.gone, spec.seed + 7, d) then
            local lit = -(dx + dy) / fr.r + (noise.value(x + f, y, 3, spec.seed + 9) - 128) / 260
            local tone = 2 + fr.shade + (lit > 0.4 and 1 or 0) - (lit < -0.5 and 1 or 0)
            local col = SMOKE_RAMP[math.max(1, math.min(#SMOKE_RAMP, tone))]
            -- embers glowing through fresh soot: a few crimson clumps
            if d < fr.glow and noise.value(x + v * 9, y, 2, spec.seed + 11) > 150 then
              col = "crimson"
            end
            set(g, x, y, c.P(col))
          end
        end
      end
      out[#out + 1] = { variant = "v" .. v, frame = f - 1, grid = g }
    end
  end
  return out
end

-- Shock ring (40 x 40, 5 frames): the blast kicks up a ring of dust that
-- runs outwards across the ground and thins out in clumps. Dark, never
-- bright, so it stays with every flash setting (impact feel, R2-03).
function M.shock(spec, c)
  local out = {}
  local C = (M.BLAST - 1) / 2
  local RAD = { 9, 12.5, 15.5, 17.5, 19 }
  for f = 0, 4 do
    local g = grid(M.BLAST, M.BLAST)
    local r0 = RAD[f + 1]
    for y = 0, M.BLAST - 1 do
      for x = 0, M.BLAST - 1 do
        local dx, dy = x - C, y - C
        local d = math.sqrt(dx * dx + dy * dy)
        local ang = math.atan2(dy, dx)
        local wob = (noise.value(math.floor((ang + 3.2) * 12), f, 2, spec.seed) - 128) / 90
        local band = math.abs(d - r0 - wob)
        if band < 1.6 - f * 0.15 and d <= 19.5 then
          if not dissolved(x, y, 0.18 + f * 0.17, spec.seed + 3, 0.5, 3) then
            local col = (dx + dy < 0) and "metal3" or "asph4"
            set(g, x, y, c.P(col))
          end
        end
      end
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

-- Respawn (32 x 32, 8 frames): four corner brackets close in on the tank
-- box, a scan line sweeps down, and the box lights up as the tank resolves
-- (frame 7, the only bright frame; flash control maps it away, T1).
-- Neutral cool colours (no faction hue): foam, water5, white.
function M.spawn(spec, c)
  local out = {}
  for f = 0, 7 do
    local g = grid(32, 32)
    local inset = math.max(0, 6 - f) -- brackets converge onto the 24 px box at 4
    local lo, hi = 4 - inset, 27 + inset
    -- steady bracket colour (no per-frame foam/white flicker, T1); only
    -- the resolve frame (7) lights the box white
    local col = c.P("foam")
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
