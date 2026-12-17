-- 44.1 kHz K weighting, 400 ms windows with 75% overlap. Short cues are
-- zero-padded. The cubic intersample estimate is diagnostic, not a limiter.
local M = {}
local window = 17640
local shelf = { 1.53084123005, -2.65097999515, 1.16907907992, -1.66365511326, 0.71259542807 }
local high = { 1, -2, 1, -1.98916967363, 0.98919903579 }

local function biquad(coeff)
  local x1, x2, y1, y2 = 0, 0, 0, 0
  return function(x)
    local y = coeff[1] * x + coeff[2] * x1 + coeff[3] * x2 - coeff[4] * y1 - coeff[5] * y2
    x2, x1, y2, y1 = x1, x, y1, y
    return y
  end
end

local function db(value, scale)
  return scale * math.log10(value)
end

function M.measure(samples, channels)
  local peak, true_peak = 0, 0
  local length = #samples / channels
  local accum = { [0] = 0 }
  for ch = 1, channels do
    local k1, k2 = biquad(shelf), biquad(high)
    local sum = 0
    local function sample(i)
      return samples[(i - 1) * channels + ch] or 0
    end
    for i = 1, math.max(window, length) do
      local x = sample(i)
      local y = k2(k1(x / 32768))
      sum = sum + y * y
      accum[i] = (accum[i] or 0) + sum
      peak = math.max(peak, math.abs(x))
      if i <= length then
        local a, b, c = sample(i - 1), sample(i + 1), sample(i + 2)
        for t = 0.25, 0.75, 0.25 do
          local slope = 2 * a - 5 * x + 4 * b - c + t * (3 * (x - b) + c - a)
          local v = x + 0.5 * t * (b - a + t * slope)
          true_peak = math.max(true_peak, math.abs(v))
        end
      end
    end
  end
  local max, blocks = 0, {}
  for i = 0, math.max(0, length - window), window / 4 do
    local block = (accum[i + window] - accum[i]) / window
    max = math.max(max, block)
    if -0.691 + db(block, 10) >= -70 then
      blocks[#blocks + 1] = block
    end
  end
  if length > window and (length - window) % (window / 4) ~= 0 then
    max = math.max(max, (accum[length] - accum[length - window]) / window)
  end
  local total = 0
  for _, block in ipairs(blocks) do
    total = total + block
  end
  local threshold = #blocks > 0 and total / #blocks / 10 or 0
  local count = 0
  total = 0
  for _, block in ipairs(blocks) do
    if block >= threshold then
      total, count = total + block, count + 1
    end
  end
  return {
    momentary = -0.691 + db(max, 10),
    integrated = count > 0 and -0.691 + db(total / count, 10) or -math.huge,
    peak = db(peak / 32768, 20),
    true_peak = db(math.max(peak, true_peak) / 32768, 20),
  }
end

return M
