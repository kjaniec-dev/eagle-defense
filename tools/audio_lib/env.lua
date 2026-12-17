local M = {}
local floor = math.floor
local Q24 = 16777216

function M.samples(ms)
  return floor(ms * 441 / 10 + 0.5)
end

function M.envelope(i, size, attack, decay, sustain, release)
  if i < attack then
    return floor(32768 * i / attack)
  end
  local level = sustain
  if i - attack < decay then
    level = 32768 - floor((32768 - sustain) * (i - attack) / decay)
  end
  if i >= size - release then
    level = floor(level * (size - i - 1) / release)
  end
  return level
end

-- Solve the per-sample exponential ratio in Q24 with integer powering.
local function power(ratio, n)
  local value = Q24
  while n > 0 do
    if n % 2 == 1 then
      value = floor(value * ratio / Q24)
    end
    n = floor(n / 2)
    if n > 0 then
      ratio = floor(ratio * ratio / Q24)
    end
  end
  return value
end

function M.sweep(hz, finish, samples, pitch, exp)
  local a = floor(hz * pitch / 16)
  local b = floor((finish or hz) * pitch / 16)
  if not exp or a == b then
    return function(i)
      return a + floor((b - a) * math.min(i, samples) / samples)
    end
  end
  local top, bottom = math.max(a, b), math.min(a, b)
  local target = floor(bottom * Q24 / top)
  local lo, hi = 0, Q24
  while lo < hi do
    local mid = floor((lo + hi + 1) / 2)
    if power(mid, samples) <= target then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return function(i)
    if i >= samples then
      return b
    end
    if a > b then
      return floor(a * power(lo, i) / Q24)
    end
    return floor(b * power(lo, samples - i) / Q24)
  end
end

return M
