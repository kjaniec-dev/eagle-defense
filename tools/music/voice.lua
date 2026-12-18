local osc = require("tools.audio_lib.osc")
local filter = require("tools.audio_lib.filter")
local rng = require("src.core.rng")
local bit = require("bit")
local M = {}
local phase, floor = osc.phase, math.floor
-- Equal-tempered C1 through B7, in unsigned phase units per sample.
local increments = {
  3185015,
  3374406,
  3575058,
  3787642,
  4012867,
  4251485,
  4504291,
  4772130,
  5055896,
  5356535,
  5675051,
  6012507,
  6370030,
  6748811,
  7150117,
  7575285,
  8025735,
  8502970,
  9008582,
  9544261,
  10111792,
  10713070,
  11350103,
  12025015,
  12740059,
  13497623,
  14300233,
  15150569,
  16051469,
  17005939,
  18017165,
  19088521,
  20223584,
  21426141,
  22700205,
  24050030,
  25480119,
  26995246,
  28600467,
  30301139,
  32102938,
  34011878,
  36034330,
  38177043,
  40447168,
  42852281,
  45400411,
  48100060,
  50960238,
  53990491,
  57200933,
  60602278,
  64205876,
  68023757,
  72068660,
  76354085,
  80894335,
  85704563,
  90800821,
  96200119,
  101920476,
  107980983,
  114401866,
  121204555,
  128411753,
  136047513,
  144137319,
  152708170,
  161788671,
  171409126,
  181601643,
  192400238,
  203840952,
  215961966,
  228803732,
  242409110,
  256823506,
  272095026,
  288274639,
  305416341,
  323577341,
  342818251,
  363203285,
  384800477,
}

local function triangle(p)
  return 32767 - 2 * math.abs(bit.rshift(p, 16) - 32768)
end

local function saw(p, step)
  local correction = 0
  if p < step then
    local t = floor(32768 * p / step)
    correction = 2 * t - floor(t * t / 32768) - 32768
  elseif p > phase - step then
    local t = floor(32768 * (p - phase) / step)
    correction = 2 * t + floor(t * t / 32768) + 32768
  end
  return bit.rshift(p, 16) - 32768 - correction
end

function M.new(inst, note, seed, length)
  local p, mod, step = 0, 0, increments[note + 1]
  local wave
  local kind = inst.osc
  if kind == "pulse" then
    local duty = floor(phase * inst.duty / 1000)
    wave = function()
      return p < duty and 32767 or -32767
    end
  elseif kind == "triangle" then
    wave = function()
      return triangle(p)
    end
  elseif kind == "saw" then
    local quantum = 2 ^ (16 - (inst.bits or 16))
    wave = function()
      return floor(saw(p, step) / quantum) * quantum
    end
  elseif kind == "noise" then
    local random = rng.new(seed)
    wave = function()
      return bit.rshift(random:next_u32(), 16) - 32768
    end
  elseif kind == "fm" then
    local mod_step = step * inst.ratio
    wave = function(i)
      local depth = inst.depth * (length - i)
      local value = osc.sine((p + floor(osc.sine(mod) * depth * 1024 / length)) % phase)
      mod = (mod + mod_step) % phase
      return value
    end
  elseif kind == "pad" then
    local second_step = floor(step * 10034 / 10000)
    wave = function()
      local value = floor((triangle(p) + triangle(mod)) / 2)
      mod = (mod + second_step) % phase
      return value
    end
  else
    local from, to = floor(inst.from * phase / 44100), floor(inst.to * phase / 44100)
    local sweep = 2646
    wave = function(i)
      local remaining = math.max(0, sweep - i)
      step = to + floor((from - to) * remaining * remaining / (sweep * sweep))
      return osc.sine(p)
    end
  end
  local low = filter.new(inst.lp and "lp", inst.lp, nil, length)
  local high = filter.new(inst.hp and "hp", inst.hp, nil, length)
  return function(i)
    local x = high(low(wave(i), 0), 0)
    p = (p + step) % phase
    return x
  end
end

return M
