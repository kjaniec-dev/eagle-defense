-- Deterministic integer hashing, value noise and ordered dithering for the
-- procedural art generators (tools/lib/artgen/*). Migrated from the G1
-- spike (tools/mockup/lib/noise.lua) and extended with periodic noise for
-- seamless tiles. Pure LuaJIT (`bit`); no math.random, so every build is
-- byte-identical on every platform.
local bit = require("bit")

local M = {}

-- 32-bit multiply without losing precision in doubles.
local function mul32(a, b)
  local alo = a % 65536
  local ahi = (a - alo) / 65536
  return bit.tobit(bit.tobit(ahi * b) * 65536 + alo * b)
end

-- Hash of integer coordinates -> integer in [0, 2^31).
function M.hash(x, y, seed)
  local h = bit.tobit(x * 374761 + y * 668265 + (seed or 0) * 2246822)
  h = bit.bxor(h, bit.rshift(h, 15))
  h = mul32(h % 4294967296, 2246822519)
  h = bit.bxor(h, bit.rshift(h, 13))
  h = mul32(h % 4294967296, 3266489917)
  h = bit.bxor(h, bit.rshift(h, 16))
  return bit.band(h, 0x7fffffff)
end

-- Hash -> integer in [0, n).
function M.rand(x, y, seed, n)
  return M.hash(x, y, seed) % n
end

-- Value noise in [0, 255], lattice spacing `cell` px, bilinear (integer).
-- With `period` (a multiple of `cell`), the lattice wraps, so the noise
-- tiles seamlessly every `period` px in x and y.
function M.value(x, y, cell, seed, period)
  local gx, gy = math.floor(x / cell), math.floor(y / cell)
  local fx, fy = x - gx * cell, y - gy * cell
  local gx1, gy1 = gx + 1, gy + 1
  if period then
    local n = period / cell
    gx, gy, gx1, gy1 = gx % n, gy % n, gx1 % n, gy1 % n
  end
  local a = M.rand(gx, gy, seed, 256)
  local b = M.rand(gx1, gy, seed, 256)
  local c = M.rand(gx, gy1, seed, 256)
  local d = M.rand(gx1, gy1, seed, 256)
  local top = a * (cell - fx) + b * fx
  local bot = c * (cell - fx) + d * fx
  return math.floor((top * (cell - fy) + bot * fy) / (cell * cell))
end

local BAYER4 = {
  { 0, 8, 2, 10 },
  { 12, 4, 14, 6 },
  { 3, 11, 1, 9 },
  { 15, 7, 13, 5 },
}

-- Ordered-dither threshold in [0, 15].
function M.bayer(x, y)
  return BAYER4[y % 4 + 1][x % 4 + 1]
end

-- Bresenham line, calling fn(x, y) for every pixel.
function M.line(x0, y0, x1, y1, fn)
  local dx, dy = math.abs(x1 - x0), math.abs(y1 - y0)
  local sx, sy = x0 < x1 and 1 or -1, y0 < y1 and 1 or -1
  local err = dx - dy
  while true do
    fn(x0, y0)
    if x0 == x1 and y0 == y1 then
      return
    end
    local e2 = 2 * err
    if e2 > -dy then
      err = err - dy
      x0 = x0 + sx
    end
    if e2 < dx then
      err = err + dx
      y0 = y0 + sy
    end
  end
end

-- A small deterministic stream generator (xorshift32) for layout choices
-- (crack paths, patch positions). Seeded per feature, never shared.
function M.stream(seed)
  local s = bit.tobit(M.hash(seed, 7, 99) + 1)
  return function(n)
    s = bit.bxor(s, bit.lshift(s, 13))
    s = bit.bxor(s, bit.rshift(s, 17))
    s = bit.bxor(s, bit.lshift(s, 5))
    local u = bit.band(s, 0x7fffffff)
    return n and u % n or u
  end
end

return M
