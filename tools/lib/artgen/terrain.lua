-- Classic environment terrain generators (G3 R2, Pipeline A). Pure Lua:
-- each generator turns its data-only spec (art/src/terrain.lua) into
-- palette-indexed grids. Everything is deterministic (integer hashes from
-- tools/lib/artgen/noise.lua, no math.random), so the atlas rebuilds
-- byte-identically. The visual language follows the G1 spike that the G1
-- art review praised (tools/mockup/art/terrain.lua): light from the top-left,
-- grooves dark with a lit lower-right lip, raised edges lit on the top-left.
--
-- Palette groups (the real-app cell classifier, src/render/terrain_class.lua,
-- relies on them; every terrain cell is dominated by its own group):
--   ground  asph1 asph2 asph3 asph4        brick  brick1..brick5
--   steel   metal3 metal4 metal5 steel5
--   block   steel1 steel2 steel3 orange    water  water1..water5 (+ foam)
--   ice     ice2 ice3 steel4               forest leaf1..leaf5
-- void and ink are shared (outlines, deep cracks).
--
-- Field textures (ground, brick, ice, forest canopy) are 312 x 312: one per
-- field, so a cell samples the texture at its own absolute position and the
-- pattern never repeats or re-tiles after destruction (G3_PLAN §6).

local noise = require("tools.lib.artgen.noise")
local plan = require("src.render.terrain_plan")

local M = {}

local rand, value, bayer = noise.rand, noise.value, noise.bayer

local function grid(w, h, fill)
  local px = {}
  for i = 1, w * h do
    px[i] = fill or 0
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
end

-- Draws a meandering polyline crack: `steps` segments from (x, y), each a
-- few px long, the heading drifting; calls fn(x, y) per pixel.
local function crack(stream, x, y, steps, seg, fn)
  local dirs =
    { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
  local d = stream(8)
  for _ = 1, steps do
    d = (d + stream(3) - 1) % 8
    local len = seg[1] + stream(seg[2] - seg[1] + 1)
    local nx, ny = x + dirs[d + 1][1] * len, y + dirs[d + 1][2] * len
    noise.line(x, y, nx, ny, fn)
    x, y = nx, ny
  end
  return x, y
end

------------------------------------------------------------------------------
-- Ground: dark asphalt. Soft large-scale mottling, aggregate, cracks with a
-- lit lip, sealed tar patches, oil stains, drain grates, a manhole cover and
-- loose pebbles. Low contrast: the ground must stay calm behind the tanks.

function M.ground(spec, c)
  local W, H, S = spec.w, spec.h, spec.seed
  local A1, A2, A3, A4 = c.P("asph1"), c.P("asph2"), c.P("asph3"), c.P("asph4")
  local INK = c.P("ink")
  local g = grid(W, H)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local v = (value(x, y, 52, S + 1) * 4 + value(x, y, 17, S + 2) * 3 + value(x, y, 6, S + 3))
        / 8
      v = v + (bayer(x, y) - 7.5) * 2.2
      local col
      if v < 92 then
        col = A1
      elseif v < 150 then
        col = A2
      else
        col = A3
      end
      local r = rand(x, y, S + 4, 1000)
      if r < 38 then
        col = (col == A1) and A2 or A4 -- aggregate glints
      elseif r < 70 then
        col = A1 -- pits
      elseif r < 73 then
        col = INK
      end
      g.px[y * W + x + 1] = col
    end
  end
  local st = noise.stream(S + 10)
  -- sealed tar patches (repairs): smooth darker rectangles with a crisp,
  -- slightly irregular border
  for _ = 1, spec.patches do
    local pw, ph = 8 + st(14), 6 + st(12)
    local px0, py0 = st(W - pw), st(H - ph)
    for y = py0, py0 + ph - 1 do
      for x = px0, px0 + pw - 1 do
        local edge = x == px0 or y == py0 or x == px0 + pw - 1 or y == py0 + ph - 1
        if not (edge and rand(x, y, S + 11, 4) == 0) then
          local v = rand(x, y, S + 12, 100)
          set(g, x, y, edge and A1 or (v < 6 and A3 or (v < 30 and A1 or A2)))
        end
      end
    end
    -- lit lower/right seam where the patch meets the old surface
    for x = px0, px0 + pw - 1 do
      if rand(x, py0, S + 13, 3) > 0 then
        set(g, x, py0 + ph, A4)
      end
    end
  end
  -- oil stains: dark soft blobs
  for _ = 1, spec.stains do
    local cx, cy, r = 6 + st(W - 12), 6 + st(H - 12), 2 + st(3)
    for y = cy - r - 1, cy + r + 1 do
      for x = cx - r - 2, cx + r + 2 do
        local dx, dy = (x - cx) * 0.75, y - cy
        local d = math.sqrt(dx * dx + dy * dy)
        if d < r * 0.5 then
          set(g, x, y, INK)
        elseif d < r then
          set(g, x, y, A1)
        elseif d < r + 1 and bayer(x, y) < 8 then
          set(g, x, y, A1)
        end
      end
    end
  end
  -- cracks: dark seam, lit lower-right lip (grooves catch the light on
  -- their far wall)
  for k = 1, spec.cracks do
    local cs = noise.stream(S + 100 + k)
    local x, y = cs(W), cs(H)
    local function seam(px, py)
      if get(g, px, py) then
        set(g, px, py, rand(px, py, S + 14, 5) == 0 and INK or A1)
        if rand(px, py, S + 15, 3) == 0 and get(g, px + 1, py + 1) ~= A1 then
          set(g, px + 1, py + 1, A4)
        end
      end
    end
    local ex, ey = crack(cs, x, y, 4 + cs(5), { 2, 5 }, seam)
    if cs(2) == 0 then
      crack(cs, ex, ey, 2 + cs(3), { 1, 3 }, seam) -- branch
    end
  end
  -- drain grates: a lit frame and dark slots
  for _ = 1, spec.grates do
    local gx, gy = 4 + st(W - 14), 4 + st(H - 12)
    for y = 0, 5 do
      for x = 0, 8 do
        local col
        if y == 0 or x == 0 then
          col = A4
        elseif y == 5 or x == 8 then
          col = INK
        elseif x % 2 == 0 then
          col = A3
        else
          col = INK
        end
        set(g, gx + x, gy + y, col)
      end
    end
  end
  -- manhole covers: round, rim lit top-left, cross-hatched face
  for _ = 1, spec.manholes do
    local cx, cy = 10 + st(W - 20), 10 + st(H - 20)
    for y = -6, 6 do
      for x = -6, 6 do
        local d = math.sqrt(x * x + y * y)
        local col
        if d <= 4.6 then
          col = ((x + y) % 3 == 0 or (x - y) % 3 == 0) and A1 or A3
        elseif d <= 5.6 then
          col = (x + y < 0) and A4 or INK
        elseif d <= 6.3 then
          col = (x + y < 0) and A1 or A3
        end
        if col then
          set(g, cx + x, cy + y, col)
        end
      end
    end
  end
  -- loose pebbles: a lit stone with a contact shadow down-right
  for _ = 1, spec.pebbles do
    local x, y = st(W - 3), st(H - 3)
    set(g, x, y, A4)
    if st(2) == 0 then
      set(g, x + 1, y, A3)
    end
    set(g, x + 1, y + 1, INK)
  end
  return { { variant = "classic", frame = 0, grid = g } }
end

------------------------------------------------------------------------------
-- Brick: courses one cell (6 px) tall, bricks two cells (12 px) long, half
-- bond, 1 px mortar on the bottom and right of each brick, so every joint
-- falls on a cell edge and the pattern stays continuous across the field.
-- Each brick has its own tint, a top-left bevel, texture flecks; a few are
-- sooty, cracked or replaced. Large-scale weathering darkens whole zones.

local function brick_at(x, y)
  local course = math.floor(y / 6)
  local off = (course % 2) * 6
  return math.floor((x + off) / 12), course, (x + off) % 12, y - course * 6
end

function M.brick(spec, c)
  local W, H, S = spec.w, spec.h, spec.seed
  local B = { c.P("brick1"), c.P("brick2"), c.P("brick3"), c.P("brick4"), c.P("brick5") }
  local g = grid(W, H)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local id, course, bx, by = brick_at(x, y)
      local col
      if by == 5 or bx == 11 then
        -- mortar: dark, with a rare lighter (crumbling) grain
        col = rand(x, y, S + 1, 9) == 0 and B[2] or B[1]
      else
        local kind = rand(id, course, S + 2, 100)
        local weather = value(x, y, 40, S + 3)
        -- face tone index into B (3 = base)
        local t = 3
        if kind < 22 then
          t = 4 -- lighter brick
        elseif kind < 30 then
          t = 2 -- sooty / dark-fired brick
        end
        if weather < 70 and t > 2 and rand(id, course, S + 4, 3) > 0 then
          t = t - 1 -- weathered zone
        end
        local pr = rand(x, y, S + 5, 100)
        if by == 0 then
          -- top bevel: catches the light, fades out toward the right end
          t = (bx < 9 and pr < 75) and math.min(t + 2, 5) or math.min(t + 1, 5)
        elseif bx == 0 then
          t = math.min(t + 1, 5)
        elseif by == 4 or bx == 10 then
          t = math.max(t - 1, 2) -- lower-right inner shade
        elseif pr < 8 then
          t = math.max(t - 1, 2)
        elseif pr < 13 then
          t = math.min(t + 1, 5)
        end
        col = B[t]
        -- chipped corners and a hairline crack on a few bricks
        if bx == 10 and by == 0 and rand(id, course, S + 6, 3) == 0 then
          col = B[1]
        elseif bx == 0 and by == 4 and rand(id, course, S + 7, 3) == 0 then
          col = B[2]
        end
        if kind >= 97 and bx >= 3 and bx <= 7 and by >= 1 and by <= 3 then
          local cx = 3 + rand(id, course, S + 8, 3)
          if bx == cx + (by - 1) then
            col = B[2]
          end
        end
      end
      g.px[y * W + x + 1] = col
    end
  end
  return { { variant = "classic", frame = 0, grid = g } }
end

-- Side overlays (6 x 6, transparent elsewhere). Variant = side n/e/s/w.
local SIDES = { "n", "e", "s", "w" }

-- Maps a side's (along, depth) coordinates to cell (x, y): depth 0 is the
-- exposed edge.
local function side_xy(side, along, depth, size)
  size = size or 6
  if side == "n" then
    return along, depth
  elseif side == "s" then
    return along, size - 1 - depth
  elseif side == "w" then
    return depth, along
  end
  return size - 1 - depth, along
end

-- Clean wall perimeter (the neighbour was never brick): lit top/left rim,
-- dark bottom/right edge so the wall reads as raised above the ground.
function M.brick_edge(spec, c)
  local out = {}
  local B4, B5, VOID, INK = c.P("brick4"), c.P("brick5"), c.P("void"), c.P("ink")
  for _, side in ipairs(SIDES) do
    local g = grid(6, 6)
    for a = 0, 5 do
      local x, y = side_xy(side, a, 0)
      local col
      if side == "n" then
        col = rand(a, 1, spec.seed, 4) == 0 and B4 or B5
      elseif side == "w" then
        col = B4
      elseif side == "s" then
        col = VOID
      else
        col = INK
      end
      set(g, x, y, col)
    end
    out[#out + 1] = { variant = side, frame = 0, grid = g }
  end
  return out
end

-- Broken faces (the neighbour was brick and is destroyed): a jagged
-- fracture 1-3 px deep. Knocked-out pixels show the shadowed ground below
-- (asph1); the fracture face is lit when it faces the light (n, w) and dark
-- when it faces away (s, e); crumbs of exposed core sit behind it.
-- `frames` variants per side, picked per cell by a hash at run time.
function M.brick_chip(spec, c)
  local out = {}
  local A1, B1, B2, B3, B4, B5 =
    c.P("asph1"), c.P("brick1"), c.P("brick2"), c.P("brick3"), c.P("brick4"), c.P("brick5")
  for si, side in ipairs(SIDES) do
    local lit = side == "n" or side == "w"
    for f = 0, spec.frames - 1 do
      local g = grid(6, 6)
      local s = spec.seed + si * 31 + f * 7
      local prev = 1
      for a = 0, 5 do
        -- depth of the hole at this column: 0..2, smooth-ish
        local d = rand(a, f, s, 7)
        local depth = d < 2 and 0 or (d < 5 and 1 or 2)
        if math.abs(depth - prev) > 1 then
          depth = prev + (depth > prev and 1 or -1)
        end
        prev = depth
        for k = 0, depth - 1 do
          local x, y = side_xy(side, a, k)
          set(g, x, y, (k == 0 and rand(a, k, s + 1, 3) == 0) and B1 or A1)
        end
        local x, y = side_xy(side, a, depth)
        set(g, x, y, lit and (rand(a, f, s + 2, 3) == 0 and B5 or B4) or B1)
        local x2, y2 = side_xy(side, a, depth + 1)
        if rand(a, f, s + 3, 2) == 0 then
          set(g, x2, y2, lit and B3 or B2)
        end
      end
      out[#out + 1] = { variant = side, frame = f, grid = g }
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Wall shadows cast onto the neighbouring surface (light from the top-left,
-- so walls shade the cells to their right and below). 2 px: one solid, one
-- dithered on the absolute checkerboard (cell origins are even, so the
-- local parity equals the screen parity). Variant = surface; frames = the
-- side the wall is on: 1 = w, 2 = n, 3 = nw corner only.

function M.shadow(spec, c)
  local out = {}
  for _, surf in ipairs(spec.surfaces) do
    local dark = c.P(surf.color)
    for f, side in ipairs({ "w", "n", "nw" }) do
      local g = grid(6, 6)
      for y = 0, 5 do
        for x = 0, 5 do
          local on
          if side == "w" then
            on = x == 0 or (x == 1 and (x + y) % 2 == 0)
          elseif side == "n" then
            on = y == 0 or (y == 1 and (x + y) % 2 == 0)
          else
            on = (x == 0 and y == 0) or ((x + y) == 1 and (x + y) % 2 == 1 and x < 2 and y < 2)
          end
          if on then
            set(g, x, y, dark)
          end
        end
      end
      out[#out + 1] = { variant = surf.name, frame = f - 1, grid = g }
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Steel: heavy industrial plates, 12 x 12 = the 2 x 2-cell steel
-- destruction unit (R2-02: darker mass, few specular pixels, few rivets,
-- strong edges). A dark metal3 face; a deep seam (void) on the bottom and
-- right with a shadowed bevel (ink) inside it, and a lit rim on the top
-- (metal5 only towards the top-left corner, then metal4) and on the left
-- (metal4); one steel5 glint on the corner. Rivets are 2 x 2 domes (one
-- metal5 head pixel, metal4 flanks, an ink shadow), at most two per plate,
-- far apart. Face texture per variant, all in metal4/ink on metal3: low
-- diamond tread, brushed streaks, a welded seam, a pressed dent.

local STEEL_RIVETS = {
  { { 2, 2 }, { 8, 8 } }, -- tread: one diagonal
  { { 8, 2 }, { 2, 8 } }, -- brushed: the other diagonal
  {}, -- welded: none
  { { 2, 2 } }, -- dented: one
}

function M.steel(spec, c)
  local out = {}
  local VOID, INK, M3, M4, M5, S5 =
    c.P("void"), c.P("ink"), c.P("metal3"), c.P("metal4"), c.P("metal5"), c.P("steel5")
  local B, last = 12, 11
  for v = 0, spec.frames - 1 do
    local g = grid(B, B)
    for by = 0, last do
      for bx = 0, last do
        local col
        if by == last or bx == last then
          col = VOID -- the deep seam between plates
        elseif by == 0 then
          col = (bx == 0) and S5 or (bx <= 4 and M5 or M4)
        elseif bx == 0 then
          col = by <= 2 and M5 or M4
        elseif by == last - 1 or bx == last - 1 then
          col = INK -- shadowed lower/right bevel
        else
          col = M3
          if v == 0 then
            -- low diamond tread: sparse raised lugs
            if (bx + by) % 4 == 0 and (bx - by) % 4 == 0 and bx > 1 and by > 1 then
              col = M4
            end
          elseif v == 1 then
            -- brushed: a few long faint horizontal streaks
            if (by == 4 or by == 7) and bx >= 2 + rand(by, 0, spec.seed + 1, 3) and bx <= 8 then
              col = M4
            end
          elseif v == 2 then
            -- welded seam across the plate: a groove and a dull bead
            if bx == 5 then
              col = INK
            elseif bx == 6 and by % 2 == 0 then
              col = M4
            end
          else
            -- dented: a pressed hollow, shadowed top-left, lit lower-right lip
            local dx, dy = bx - 6, by - 6
            local d = dx * dx + dy * dy
            if d <= 5 then
              if dx + dy <= -2 then
                col = INK
              elseif dx + dy >= 2 then
                col = M4
              end
            end
          end
        end
        set(g, bx, by, col)
      end
    end
    for _, p in ipairs(STEEL_RIVETS[v % #STEEL_RIVETS + 1]) do
      set(g, p[1], p[2], M5)
      set(g, p[1] + 1, p[2], M4)
      set(g, p[1], p[2] + 1, M4)
      set(g, p[1] + 1, p[2] + 1, INK)
    end
    out[#out + 1] = { variant = "plate", frame = v, grid = g }
  end
  return out
end

-- Damage on a plate edge that faced a destroyed plate: scorched, bent rim.
function M.steel_scar(spec, c)
  local out = {}
  local INK, M3, VOID = c.P("ink"), c.P("metal3"), c.P("void")
  for si, side in ipairs(SIDES) do
    local g = grid(6, 6)
    for a = 0, 5 do
      local r = rand(a, si, spec.seed, 6)
      local x, y = side_xy(side, a, 0)
      set(g, x, y, r < 2 and VOID or INK)
      if r < 3 then
        local x2, y2 = side_xy(side, a, 1)
        set(g, x2, y2, M3)
      end
    end
    out[#out + 1] = { variant = side, frame = 0, grid = g }
  end
  return out
end

------------------------------------------------------------------------------
-- X block: the indestructible industrial block, deliberately unlike steel:
-- dark slate armoured modules (not bright riveted plates), 24 x 24, sampled
-- at absolute (x mod 24, y mod 24) so a block region reads as one built
-- structure of modules. `frames` module variants (cross brace, vent slats,
-- recessed panel, braced and scarred), picked per 24 px module by a hash.
-- The orange/black hazard band runs only along the region's perimeter
-- (block_band overlays), so large block walls stay calm.

function M.block(spec, c)
  local out = {}
  local VOID, INK = c.P("void"), c.P("ink")
  local S1, S2, S3 = c.P("steel1"), c.P("steel2"), c.P("steel3")
  for v = 0, spec.frames - 1 do
    local g = grid(24, 24)
    for y = 0, 23 do
      for x = 0, 23 do
        local col
        local rim = math.min(x, y, 23 - x, 23 - y)
        if rim == 0 then
          col = (x == 23 or y == 23) and VOID or S3
        elseif rim == 1 then
          col = (x == 22 or y == 22) and INK or S2
        else
          col = rand(x, y, spec.seed + v, 9) == 0 and S2 or S1
          if v == 0 or v == 3 then
            local d1, d2 = x - y, x + y - 23
            local on1 = math.abs(d1) <= 1 and rim >= 3
            local on2 = math.abs(d2) <= 1 and rim >= 3
            if on1 or on2 then
              col = S2
              if (on1 and d1 == -1) or (on2 and d2 == -1) then
                col = S3
              elseif (on1 and d1 == 1) or (on2 and d2 == 1) then
                col = INK
              end
            end
          elseif v == 1 then
            if x >= 6 and x <= 17 and y >= 7 and y <= 16 then
              local k = (y - 7) % 3
              col = k == 0 and VOID or (k == 1 and S1 or S3)
              if x == 6 or x == 17 then
                col = INK
              end
            end
          else
            if rim == 5 then
              col = (x == 18 or y == 18) and S3 or INK
            elseif rim > 5 then
              col = (rim == 6 and (x == 17 or y == 17)) and S3 or S2
            end
          end
          if v == 3 then
            -- a scrape across the brace, lit on its lower lip
            if y == x - 6 and x > 8 and x < 19 then
              col = INK
            elseif y == x - 5 and x > 8 and x < 19 then
              col = S3
            end
          end
        end
        set(g, x, y, col)
      end
    end
    for _, p in ipairs({ { 3, 3 }, { 19, 3 }, { 3, 19 }, { 19, 19 } }) do
      set(g, p[1], p[2], S3)
      set(g, p[1] + 1, p[2], S2)
      set(g, p[1], p[2] + 1, S2)
      set(g, p[1] + 1, p[2] + 1, VOID)
    end
    out[#out + 1] = { variant = "module", frame = v, grid = g }
  end
  return out
end

-- Hazard band along a block region's perimeter (6 x 6 per side): a lit rim,
-- then diagonal orange/black stripes (period 6 on x + y; cell origins are
-- multiples of 6, so the stripes run on across cells), then a dark seam.
function M.block_band(spec, c)
  local out = {}
  local VOID, INK, S3, OR = c.P("void"), c.P("ink"), c.P("steel3"), c.P("orange")
  for _, side in ipairs(SIDES) do
    local g = grid(6, 6)
    for a = 0, 5 do
      for depth = 0, 3 do
        local x, y = side_xy(side, a, depth)
        local col
        if depth == 0 then
          col = (side == "n" or side == "w") and S3 or VOID
        elseif depth == 3 then
          col = INK
        else
          col = ((x + y) % 6 < 3) and OR or VOID
        end
        set(g, x, y, col)
      end
    end
    out[#out + 1] = { variant = side, frame = 0, grid = g }
  end
  return out
end

------------------------------------------------------------------------------
-- Water (R2-01): a field-sized (312 x 312) depth texture, sampled per cell
-- at the cell's absolute position like the ground, so it never repeats
-- across the field. Its depth zones follow the runtime's large-scale depth
-- map (src/render/terrain_plan.water_depth: deep = water1, shallow =
-- water3), broken up by finer value noise and an ordered dither. The
-- animated wave crests are not part of the texture: the runtime places
-- short crest stamps (water_crest) on a non-repeating field over it.

function M.water(spec, c)
  local W1, W2, W3 = c.P("water1"), c.P("water2"), c.P("water3")
  local S = spec.seed
  local g = grid(spec.w, spec.h)
  -- integer weights (x 300 of a 0..255 tone), so no float rounding can
  -- move a pixel across a threshold on another platform
  local WF, WD, WC, WB = spec.fine, spec.depth, spec.contrast, spec.dither
  local T1, T2 = spec.deep * 300, spec.shallow * 300
  for y = 0, spec.h - 1 do
    for x = 0, spec.w - 1 do
      local fine3 = value(x, y, 24, S + 1) * 2 + value(x, y, 10, S + 2)
      local depth = plan.water_depth(x, y)
      local v = fine3 * WF + depth * 3 * WD + (depth - 128) * 3 * WC + (bayer(x, y) * 2 - 15) * WB
      g.px[y * spec.w + x + 1] = v < T1 and W1 or (v < T2 and W2 or W3)
    end
  end
  return { { variant = "classic", frame = 0, grid = g } }
end

-- Wave crest stamps (9 x 2; variant "len<n>" = a crest n px long, left
-- aligned). Row 1 is the crest, row 2 its shoulders. Frame 0: rising or
-- falling (a water4 line); frame 1: the peak (water5 crest, water4
-- shoulders); frame 2: the peak with a foam sparkle. Only water4, water5
-- and foam: no reserved-hue colour (water1..3 stay in water and shore).
local CREST_STAMPS = {
  [5] = { ".122.", "1...1" },
  [6] = { ".1221.", "1....1" },
  [7] = { ".12221.", "1.....1" },
  [9] = { ".1222221.", "1.......1" },
}

function M.water_crest(spec, c)
  local out = {}
  local W4, W5, FOAM = c.P("water4"), c.P("water5"), c.P("foam")
  for _, len in ipairs(plan.CREST_LEN) do
    local stamp = assert(CREST_STAMPS[len], "water_crest: no stamp of length " .. len)
    for f = 0, 2 do
      local g = grid(spec.w, spec.h)
      for ry, row in ipairs(stamp) do
        for rx = 1, #row do
          local ch = row:sub(rx, rx)
          local col
          if f == 0 then
            col = ch == "2" and W4 or nil
          elseif ch == "2" then
            col = (f == 2 and rx == 3) and FOAM or W5
          elseif ch == "1" then
            col = W4
          end
          if col then
            set(g, rx - 1, ry - 1, col)
          end
        end
      end
      out[#out + 1] = { variant = "len" .. len, frame = f, grid = g }
    end
  end
  return out
end

-- Shore overlays for water cells (6 x 6). Variant = side of the land:
-- n/w banks: the bank's shadow on the water (static); s/e banks: foam that
-- laps the shore; ne/nw/se/sw: the outer corner where only the diagonal
-- neighbour is land. Frames: `variants` foam profiles x 8 phases (frame =
-- profile * 8 + phase); the runtime picks the profile and a phase offset
-- per cell (terrain_plan.foam_frame). Each foam pixel breathes in and out
-- on a triangle from its own offset (never jumping back), so the loop is
-- continuous. At most one row of foam per bank, so a shore cell stays water
-- by palette majority (foam counts for ice). The deeper rows are water5,
-- dithered, never the mid-tone water4: a bank cell's median stays dark or
-- light, so projectiles keep their contrast on it (C1).
local FOAM_REACH = { 0, 0, 1, 2, 3, 3, 2, 1 }

function M.shore(spec, c)
  local out = {}
  local W1, W2, W4, W5, FOAM =
    c.P("water1"), c.P("water2"), c.P("water4"), c.P("water5"), c.P("foam")
  local phases = #FOAM_REACH
  assert(phases == plan.FOAM_PHASES and spec.variants == plan.FOAM_VARIANTS, "shore: frame layout")
  for k = 0, spec.variants - 1 do
    for ph = 0, phases - 1 do
      local f = k * phases + ph
      for _, side in ipairs({ "n", "w", "s", "e" }) do
        local g = grid(6, 6)
        for a = 0, 5 do
          if side == "n" or side == "w" then
            local x, y = side_xy(side, a, 0)
            set(g, x, y, W1)
            local x2, y2 = side_xy(side, a, 1)
            set(g, x2, y2, (x2 + y2) % 2 == 0 and W1 or W2)
          else
            local off = rand(a, k, spec.seed, 3) + (k == 2 and math.floor(a / 3) or 0)
            local reach = FOAM_REACH[(ph + off) % phases + 1]
            local x, y = side_xy(side, a, 0)
            set(g, x, y, reach >= 1 and FOAM or W5)
            local x2, y2 = side_xy(side, a, 1)
            if reach >= 2 or (reach == 1 and a % 2 == ph % 2) then
              set(g, x2, y2, W5)
            end
            if reach == 3 and a % 2 == 1 then
              local x3, y3 = side_xy(side, a, 2)
              set(g, x3, y3, W5)
            end
          end
        end
        out[#out + 1] = { variant = side, frame = f, grid = g }
      end
      for _, corner in ipairs({ "nw", "ne", "sw", "se" }) do
        local g = grid(6, 6)
        local x = corner:sub(2, 2) == "w" and 0 or 5
        local y = corner:sub(1, 1) == "n" and 0 or 5
        if corner:sub(1, 1) == "n" then
          set(g, x, y, W1)
        else
          local reach = FOAM_REACH[(ph + k) % phases + 1]
          set(g, x, y, reach >= 2 and FOAM or W5)
          set(g, x + (x == 0 and 1 or -1), y, W4)
        end
        out[#out + 1] = { variant = corner, frame = f, grid = g }
      end
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Ice: a pale sheet with soft thinner (darker) zones, diagonal sheen
-- streaks, crack networks (dark seam, lit lip) and frost specks.

function M.ice(spec, c)
  local W, H, S = spec.w, spec.h, spec.seed
  local I2, I3, S4, FOAM, WH, W4 =
    c.P("ice2"), c.P("ice3"), c.P("steel4"), c.P("foam"), c.P("white"), c.P("water4")
  local g = grid(W, H)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local v = (value(x, y, 48, S + 1) * 3 + value(x, y, 16, S + 2)) / 4
      local col = v < 90 and I2 or (v < 95 and S4 or I3)
      -- diagonal sheen bands
      local d = (x + y + math.floor(value(x, y, 60, S + 3) / 8)) % 64
      if d < 5 then
        local edge = math.min(d, 4 - d)
        if edge >= 1 or bayer(x, y) < 5 then
          col = (edge == 2 and rand(x, y, S + 4, 3) == 0) and WH or FOAM
        end
      elseif d == 10 and rand(x, y, S + 5, 3) == 0 then
        col = FOAM
      end
      local fr = rand(x, y, S + 6, 1000)
      if fr < 4 then
        col = WH
      elseif fr < 9 then
        col = I2
      end
      g.px[y * W + x + 1] = col
    end
  end
  for k = 1, spec.cracks do
    local cs = noise.stream(S + 200 + k)
    local x, y = cs(W), cs(H)
    local function seam(px, py)
      if get(g, px, py) then
        set(g, px, py, rand(px, py, S + 7, 4) == 0 and W4 or I2)
        if rand(px, py, S + 8, 2) == 0 then
          set(g, px + 1, py + 1, WH)
        end
      end
    end
    local ex, ey = crack(cs, x, y, 3 + cs(4), { 3, 7 }, seam)
    crack(cs, ex, ey, 2 + cs(3), { 2, 4 }, seam)
  end
  return { { variant = "classic", frame = 0, grid = g } }
end

-- Ice sheet rim: lit top/left edge, darker bottom/right lip.
function M.ice_edge(spec, c)
  local out = {}
  local I2, WH, FOAM = c.P("ice2"), c.P("white"), c.P("foam")
  for _, side in ipairs(SIDES) do
    local g = grid(6, 6)
    for a = 0, 5 do
      local x, y = side_xy(side, a, 0)
      local col
      if side == "n" or side == "w" then
        col = rand(a, 0, spec.seed, 3) == 0 and WH or FOAM
      else
        col = I2
      end
      set(g, x, y, col)
    end
    out[#out + 1] = { variant = side, frame = 0, grid = g }
  end
  return out
end

-- A star glint for the ice (5 x 5): rises, flares, fades.
function M.glint(spec, c)
  local out = {}
  local WH, FOAM, I3 = c.P("white"), c.P("foam"), c.P("ice3")
  local shapes = {
    { { 2, 2, FOAM } },
    { { 2, 2, WH }, { 1, 2, FOAM }, { 3, 2, FOAM }, { 2, 1, FOAM }, { 2, 3, FOAM } },
    {
      { 2, 2, WH },
      { 1, 2, WH },
      { 3, 2, WH },
      { 2, 1, WH },
      { 2, 3, WH },
      { 0, 2, FOAM },
      { 4, 2, FOAM },
      { 2, 0, FOAM },
      { 2, 4, FOAM },
    },
    { { 2, 2, WH }, { 1, 1, FOAM }, { 3, 3, FOAM }, { 1, 3, I3 }, { 3, 1, I3 } },
    { { 2, 2, FOAM } },
  }
  for f = 0, spec.frames - 1 do
    local g = grid(5, 5)
    for _, p in ipairs(shapes[f + 1] or {}) do
      set(g, p[1], p[2], p[3])
    end
    out[#out + 1] = { variant = "classic", frame = f, grid = g }
  end
  return out
end

------------------------------------------------------------------------------
-- Forest canopy: overlapping leaf clusters of varied size on a jittered
-- lattice, each lit from the top-left with a darker south-east rim, deep
-- shadow in the gaps, leaf clumps on a 2 px grain; some clusters are darker
-- (lower layer), a few brighter (sunlit crowns). Opaque everywhere: the
-- see-through edge band is a separate overlay (forest_band).

function M.forest(spec, c)
  local W, H, S = spec.w, spec.h, spec.seed
  local L = { c.P("leaf1"), c.P("leaf2"), c.P("leaf3"), c.P("leaf4"), c.P("leaf5") }
  local blobs = {}
  local SP = 7
  local n = math.floor(W / SP) + 2
  for j = -1, n do
    for i = -1, n do
      local cx = i * SP + (j % 2) * 3 + rand(i, j, S + 1, 4) - 1
      local cy = j * SP + rand(i, j, S + 2, 4) - 1
      local kind = rand(i, j, S + 3, 10)
      blobs[#blobs + 1] = {
        x = cx,
        y = cy,
        r = 3.6 + rand(i, j, S + 4, 30) / 10,
        seed = rand(i, j, S + 5, 1000),
        shift = kind < 2 and -1 or (kind == 9 and 1 or 0),
        order = rand(i, j, S + 6, 1000),
      }
    end
  end
  table.sort(blobs, function(a, b)
    if a.order ~= b.order then
      return a.order < b.order
    end
    return a.y * 10000 + a.x < b.y * 10000 + b.x
  end)
  -- spatial buckets keep the per-pixel search short
  local BK = 12
  local buckets = {}
  for _, b in ipairs(blobs) do
    for by = math.floor((b.y - 7) / BK), math.floor((b.y + 7) / BK) do
      for bx = math.floor((b.x - 7) / BK), math.floor((b.x + 7) / BK) do
        local key = by * 1000 + bx
        local list = buckets[key] or {}
        buckets[key] = list
        list[#list + 1] = b
      end
    end
  end
  local g = grid(W, H)
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local list = buckets[math.floor(y / BK) * 1000 + math.floor(x / BK)] or {}
      local best
      for k = #list, 1, -1 do
        local b = list[k]
        local dx, dy = x - b.x, y - b.y
        if dx * dx + dy * dy <= b.r * b.r then
          best = b
          break
        end
      end
      local t
      if not best then
        t = 1
      else
        local dx, dy = x - best.x, y - best.y
        local d = math.sqrt(dx * dx + dy * dy) / best.r
        local light = -(dx + dy) / (best.r * 1.4142)
        local tex = rand(math.floor(x / 2) + best.seed, math.floor(y / 2), S + 7, 100)
        light = light + (tex - 50) / 260
        if d > 0.8 and light < -0.1 then
          t = 1
        elseif light > 0.5 and d > 0.35 and tex > 50 then
          t = 5
        elseif light > 0.12 then
          t = 4
        elseif light > -0.38 then
          t = 3
        else
          t = 2
        end
        t = math.max(1, math.min(5, t + best.shift))
        if t == 5 and best.shift < 0 then
          t = 4
        end
      end
      g.px[y * W + x + 1] = L[t]
    end
  end
  return { { variant = "classic", frame = 0, grid = g } }
end

-- The canopy's see-through edge band (2 px deep) per exposed side: leafy
-- fringe with holes, so a tank at the very edge of a forest shows through a
-- few pixels (a fair hint, ART_DIRECTION §2.5). Lit fringe on n/w, darker
-- on s/e. Strips: n/s 6 x 2, w/e 2 x 6. `frames` variants per side.
function M.forest_band(spec, c)
  local out = {}
  local L1, L2, L3, L4 = c.P("leaf1"), c.P("leaf2"), c.P("leaf3"), c.P("leaf4")
  for si, side in ipairs(SIDES) do
    local lit = side == "n" or side == "w"
    for f = 0, (side == spec.side) and spec.frames - 1 or -1 do
      local horiz = side == "n" or side == "s"
      local g = grid(horiz and 6 or 2, horiz and 2 or 6)
      for a = 0, 5 do
        for depth = 0, 1 do
          local x, y
          if horiz then
            x, y = a, (side == "n") and depth or (1 - depth)
          else
            x, y = (side == "w") and depth or (1 - depth), a
          end
          local r = rand(a, depth, spec.seed + si * 17 + f * 5, 100)
          local hole = depth == 0 and r < 50 or (depth == 1 and r < 18)
          if not hole then
            local col
            if depth == 0 then
              col = lit and (r > 80 and L4 or L3) or L1
            else
              col = lit and (r > 70 and L4 or L3) or L2
            end
            set(g, x, y, col)
          end
        end
      end
      out[#out + 1] = { variant = "classic", frame = f, grid = g }
    end
  end
  return out
end

------------------------------------------------------------------------------
-- Decals (their own layer and palette group: ash, dust and soot, plus a few
-- dark crumbs; never the bright brick faces, so rubble never reads as an
-- intact wall).

-- Rubble on a cleared brick cell (6 x 6): `frames` variants x fade stages.
-- Frame = variant * stages + stage (stage 0 = fresh).
function M.rubble(spec, c)
  local out = {}
  local VOID, INK, A1, A4, M3, B2 =
    c.P("void"), c.P("ink"), c.P("asph1"), c.P("asph4"), c.P("metal3"), c.P("brick2")
  for v = 0, spec.variants - 1 do
    for stage = 0, spec.stages - 1 do
      local g = grid(6, 6)
      for y = 0, 5 do
        for x = 0, 5 do
          local r = rand(x, y, spec.seed + v * 13, 100)
          local keep = bayer(x, y) >= stage * 6
          if keep then
            local col
            if r < 10 then
              col = B2
            elseif r < 16 then
              col = A4
            elseif r < 22 then
              col = M3
            elseif r < 34 then
              col = A1
            elseif r < 38 then
              col = INK
            end
            if col then
              set(g, x, y, col)
              if
                (col == B2 or col == A4)
                and x < 5
                and y < 5
                and rand(x, y, spec.seed + 1, 2) == 0
              then
                set(g, x + 1, y + 1, VOID)
              end
            end
          end
        end
      end
      out[#out + 1] = { variant = "classic", frame = v * spec.stages + stage, grid = g }
    end
  end
  return out
end

-- Scorch mark under a tank explosion (24 x 24): soot ring, cracked centre.
-- Frame = variant * stages + stage.
function M.scorch(spec, c)
  local out = {}
  local VOID, INK, A1, M3 = c.P("void"), c.P("ink"), c.P("asph1"), c.P("metal3")
  for v = 0, spec.variants - 1 do
    for stage = 0, spec.stages - 1 do
      local g = grid(24, 24)
      for y = 0, 23 do
        for x = 0, 23 do
          local dx, dy = x - 11.5, y - 11.5
          local ang = math.atan2(dy, dx)
          local wob = 1 + (rand(math.floor((ang + 3.2) * 4), v, spec.seed, 100) - 50) / 220
          local d = math.sqrt(dx * dx + dy * dy) / (10 * wob)
          local col
          if d < 0.35 then
            col = rand(x, y, spec.seed + v + 1, 4) == 0 and VOID or INK
          elseif d < 0.7 then
            col = bayer(x, y) < 12 and INK or A1
          elseif d < 1.0 then
            col = bayer(x, y) < 6 and A1 or nil
          end
          if col and rand(x, y, spec.seed + v + 2, 30) == 0 then
            col = M3 -- soot specks
          end
          if col and bayer(x, y) >= 16 - stage * 5 then
            col = nil -- fading out (dithered)
          end
          if col then
            set(g, x, y, col)
          end
        end
      end
      -- radial streaks
      local st = noise.stream(spec.seed + v * 7)
      for _ = 1, 7 do
        local a = st(628) / 100
        local r0, r1 = 5 + st(3), 9 + st(3)
        for r = r0, r1 do
          local x = math.floor(11.5 + math.cos(a) * r + 0.5)
          local y = math.floor(11.5 + math.sin(a) * r + 0.5)
          if bayer(x, y) < 16 - stage * 5 then
            set(g, x, y, INK)
          end
        end
      end
      out[#out + 1] = { variant = "classic", frame = v * spec.stages + stage, grid = g }
    end
  end
  return out
end

return M
