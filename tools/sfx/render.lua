local env = require("tools.audio_lib.env")
local osc = require("tools.audio_lib.osc")
local filter = require("tools.audio_lib.filter")
local fx = require("tools.audio_lib.fx")
local config = require("config.audio")
local serialize = require("src.core.serialize")
local fs = require("tools.lib.fs")

local M = { version = 1 }
local Q = osc.q
local floor = math.floor

local layer_fields = {
  osc = true,
  at = true,
  ms = true,
  hz = true,
  to = true,
  sweep = true,
  exp = true,
  gain = true,
  a = true,
  d = true,
  s = true,
  r = true,
  duty = true,
  mod_hz = true,
  fm = true,
  fm_to = true,
  lfo_hz = true,
  vibrato = true,
  tremolo = true,
  cutoff = true,
  cutoff_to = true,
  filter = true,
  resonance = true,
  crush = true,
  hold = true,
  jitter = true,
  loop_cycles = true,
  lfo_cycles = true,
}
local waves = { pulse = true, triangle = true, sine = true, saw = true, fm = true, noise = true }
local filters = { lp = true, hp = true, bp = true }
local function fields(value, allowed)
  assert(type(value) == "table", "parameter table required")
  for key in pairs(value) do
    assert(allowed[key], "unknown parameter: " .. tostring(key))
  end
end

local function integer(x, min, max)
  assert(
    type(x) == "number" and x == floor(x) and x >= min and x <= max,
    "integer parameter out of range"
  )
end

local function optional_int(obj, key, min, max)
  if obj[key] ~= nil then
    integer(obj[key], min, max)
  end
end

local function array(items)
  assert(type(items) == "table" and #items > 0, "non-empty parameter array required")
  for key in pairs(items) do
    integer(key, 1, #items)
  end
end

function M.validate(recipe, id)
  local def = assert(config.cues[id], "unknown SFX cue")
  fields(recipe, {
    id = true,
    generator = true,
    seed = true,
    length_ms = true,
    variants = true,
    layers = true,
    drive = true,
    fade = true,
    echo = true,
    feedback = true,
    loop = true,
  })
  assert(
    recipe.id == id and recipe.generator == M.version and recipe.length_ms == def.length_ms,
    "recipe identity, generator or duration mismatch"
  )
  integer(recipe.seed, 1, 2147483647)
  optional_int(recipe, "drive", 1, 2048)
  optional_int(recipe, "echo", 1, recipe.length_ms - 1)
  optional_int(recipe, "feedback", 1, 32767)
  optional_int(recipe, "fade", 1, recipe.length_ms - 1)
  assert((recipe.loop == true) == (id == "tread_loop"), "invalid loop")
  array(recipe.variants)
  assert(#recipe.variants == def.variants, "wrong variant count")
  for _, v in ipairs(recipe.variants) do
    fields(v, { pitch = true, seed = true, norm_gain_q16 = true })
    integer(v.pitch, 55000, 75000)
    integer(v.seed, 0, 100000)
    integer(v.norm_gain_q16, 1, 1048576)
  end
  array(recipe.layers)
  for _, l in ipairs(recipe.layers) do
    fields(l, layer_fields)
    assert(waves[l.osc], "unknown oscillator")
    if l.filter then
      assert(filters[l.filter], "unknown filter")
      integer(l.cutoff, 1, 10000)
    end
    optional_int(l, "cutoff_to", 1, 10000)
    optional_int(l, "resonance", 1, 8)
    integer(l.ms, 1, recipe.length_ms)
    integer(l.at or 0, 0, recipe.length_ms - l.ms)
    integer(l.gain, 1, 65536)
    for _, key in ipairs({ "a", "d", "r" }) do
      optional_int(l, key, 0, l.ms)
    end
    for _, key in ipairs({ "hz", "to", "mod_hz", "lfo_hz" }) do
      optional_int(l, key, 1, 18000)
    end
    optional_int(l, "sweep", 1, l.ms)
    optional_int(l, "s", 0, Q)
    optional_int(l, "duty", 1, 99)
    optional_int(l, "tremolo", 1, Q)
    optional_int(l, "vibrato", 1, 1000)
    optional_int(l, "jitter", 1, 80)
    optional_int(l, "fm", 0, 2048)
    optional_int(l, "fm_to", 0, 2048)
    optional_int(l, "crush", 1, 512)
    optional_int(l, "hold", 1, 32)
    optional_int(l, "loop_cycles", 1, 200)
    optional_int(l, "lfo_cycles", 1, 100)
    assert(l.exp == nil or type(l.exp) == "boolean", "invalid sweep")
  end
  return recipe
end

function M.load(id)
  local bytes = assert(fs.read("art/audio/sfx/" .. id .. ".lua"))
  local recipe = assert(serialize.decode(bytes))
  return M.validate(recipe, id)
end

local function synth_layer(out, recipe, l, variant, layer_number)
  local size, first = env.samples(l.ms), env.samples(l.at or 0)
  if recipe.id == "player_stunned" and variant.seed ~= 0 then
    size = math.floor(size * 5 / 8)
  end
  local attack = env.samples(l.a or 2)
  local decay = env.samples(l.d or l.ms - (l.a or 2))
  local release = math.min(size - 1, env.samples(l.r or math.min(8, l.ms)))
  local sustain = l.s or 0
  local signal = osc.new(l, recipe.seed + variant.seed * 131 + layer_number * 977, variant.pitch)
  local freq = env.sweep(l.hz or 1, l.to, env.samples(l.sweep or l.ms), variant.pitch, l.exp)
  local equalize = filter.new(l.filter, l.cutoff, l.cutoff_to, size, l.resonance or 2)
  local depth = l.fm or 0
  local depth_change = (l.fm_to or depth) - depth
  local crush, hold = l.crush or 1, l.hold or 1
  local held = 0

  -- Run the same noise period through the filter twice before retaining it.
  -- Both the oscillator cycles and the filtered noise are periodic at 500 ms.
  local cycle
  if recipe.loop and l.osc == "noise" then
    cycle = {}
    for i = 0, size - 1 do
      cycle[i] = signal()
    end
    for _ = 1, 2 do
      for i = 0, size - 1 do
        equalize(cycle[i], i)
      end
    end
  elseif recipe.loop then
    for i = 0, size - 1 do
      local phase = floor(i * l.loop_cycles * osc.phase / size) % osc.phase
      equalize(phase < osc.phase / 2 and 32767 or -32767, i)
    end
  end
  for i = 0, size - 1 do
    local x
    if cycle then
      x = cycle[i]
    elseif recipe.loop then
      local phase = floor(i * l.loop_cycles * osc.phase / size) % osc.phase
      x = phase < osc.phase / 2 and 32767 or -32767
    else
      x = signal(freq(i), i, depth + floor(depth_change * i / size))
    end
    x = equalize(x, i)
    if i % hold == 0 then
      held = floor(x / crush) * crush
    end
    local amplitude = recipe.loop and Q or env.envelope(i, size, attack, decay, sustain, release)
    if l.tremolo then
      local phase = l.lfo_cycles and floor(i * l.lfo_cycles * osc.phase / size)
        or floor(i * l.lfo_hz * osc.phase / osc.rate)
      amplitude =
        floor(amplitude * (Q - l.tremolo + floor(l.tremolo * (Q + osc.sine(phase)) / 65536)) / Q)
    end
    local j = first + i + 1
    out[j] = out[j] + floor(held * amplitude * l.gain / 1073741824)
  end
end

function M.raw(recipe, variant)
  local samples = {}
  for i = 1, env.samples(recipe.length_ms) do
    samples[i] = 0
  end
  for index, layer in ipairs(recipe.layers) do
    synth_layer(samples, recipe, layer, recipe.variants[variant], index)
  end
  if recipe.echo then
    fx.echo(samples, env.samples(recipe.echo), recipe.feedback)
  end
  return samples
end

function M.master(recipe, raw, gain)
  local out = {}
  local fade = recipe.loop and 0 or env.samples(recipe.fade or 5)
  for i, sample in ipairs(raw) do
    local x = floor(sample * gain / 65536)
    if recipe.drive then
      x = fx.clip(x, recipe.drive, 29162)
    end
    if i > #raw - fade then
      x = floor(x * (#raw - i) / fade)
    end
    out[i] = x
  end
  return out
end

function M.samples(recipe, variant)
  return M.master(recipe, M.raw(recipe, variant), recipe.variants[variant].norm_gain_q16)
end

return M
