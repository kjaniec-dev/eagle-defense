local osc = require("tools.audio_lib.osc")
local M = {}
local Q = osc.q
local floor = math.floor

local function coef(hz)
  return math.min(24576, 2 * osc.sine(floor(hz * osc.phase / (osc.rate * 2))))
end

function M.new(kind, start_hz, end_hz, size, resonance)
  if not kind then
    return function(x)
      return x
    end
  end
  local from, to = coef(start_hz), coef(end_hz or start_hz)
  local low, band = 0, 0
  if kind == "bp" then
    return function(x, i)
      local f = from + floor((to - from) * i / size)
      low = low + floor(f * band / Q)
      local high = x - low - floor(band / resonance)
      band = band + floor(f * high / Q)
      return band
    end
  end
  return function(x, i)
    local f = from + floor((to - from) * i / size)
    low = low + floor(f * (x - low) / Q)
    return kind == "lp" and low or x - low
  end
end

return M
