local bit = require("bit")
local rng = require("src.core.rng")
local data = require("tools.audio_lib.tables")
local M = {}

M.phase = 4294967296
M.q = 32768
M.rate = 44100
local function wrap(phase)
  return phase % M.phase
end

function M.sine(phase)
  return data.sine[bit.rshift(phase, 20) + 1]
end

local waves = {
  sine = M.sine,
  pulse = function(phase, duty)
    return wrap(phase) < duty and 32767 or -32767
  end,
  triangle = function(phase)
    return 32767 - 2 * math.abs(bit.rshift(phase, 16) - 32768)
  end,
  -- A two-sided polyBLEP corrects the discontinuity at the saw's wrap.
  saw = function(phase, _, increment)
    local p, slope = wrap(phase), 0
    if p < increment then
      local t = math.floor(p * M.q / increment)
      slope = 2 * t - math.floor(t * t / M.q) - M.q
    elseif p > M.phase - increment then
      local t = math.floor((p - M.phase) * M.q / increment)
      slope = 2 * t + math.floor(t * t / M.q) + M.q
    end
    return bit.rshift(p, 16) - 32768 - slope
  end,
}

local function increment(hz_q12)
  return math.floor(hz_q12 * 1048576 / M.rate + 0.5)
end

function M.new(layer, seed, pitch)
  local noise = rng.new(seed)
  if layer.osc == "noise" then
    return function()
      return bit.rshift(noise:next_u32(), 16) - 32768
    end
  end
  local phase, mod, lfo = 0, 0, 0
  local mod_inc = increment(math.floor((layer.mod_hz or 0) * pitch / 16))
  local lfo_inc = increment((layer.lfo_hz or 0) * 4096)
  local duty = (layer.duty or 50) * M.phase / 100
  local wave = waves[layer.osc] or M.sine
  local jitter, jitter_next = 0, 0
  return function(hz_q12, index, fm_depth)
    if layer.jitter and index >= jitter_next then
      jitter = (noise:next_u32() % 201 - 100) * layer.jitter
      jitter_next = index + 1103
    end
    local wobble = math.floor(M.sine(lfo) * (layer.vibrato or 0) / M.q) + jitter
    local inc = increment(math.floor(hz_q12 * (10000 + wobble) / 10000))
    local value = wave(phase + math.floor(M.sine(mod) * fm_depth * 2670177 / 32768), duty, inc)
    phase, mod, lfo = wrap(phase + inc), wrap(mod + mod_inc), wrap(lfo + lfo_inc)
    return value
  end
end

return M
