local ffi = require("ffi")
local env = require("tools.audio_lib.env")
local fx = require("tools.audio_lib.fx")
local voice = require("tools.music.voice")
local M = { version = 1 }
local floor = math.floor
local Q = 32768

local function zero_toward(value, denominator)
  if value < 0 then
    return -floor(-value / denominator)
  end
  return floor(value / denominator)
end

local function note_events(track, name, add)
  local position, active = 0, nil
  local function gate(finish)
    if active and active.volume > 0 then
      add(active, finish)
    end
    active = nil
  end
  for _, pattern in ipairs(track.data.order) do
    local line = track.patterns[pattern][name]
    for i = 1, track.sizes[pattern] do
      local cell = line and line[i]
      local sample = track.offsets[position]
      if cell and sample < track.samples then
        gate(sample)
        if not cell.off then
          active = { first = sample, note = cell.note, volume = cell.volume }
        end
      end
      position = position + 1
    end
  end
  gate(track.samples)
end

local function mix_note(buffers, inst, event, finish, shift, limit, seed)
  local first = event.first + shift
  local held = finish - event.first
  local attack, decay, release = env.samples(inst.a), env.samples(inst.d), env.samples(inst.r)
  local length = held + release
  if first >= limit or first + length <= 0 then
    return
  end
  local next_sample = voice.new(inst, event.note, seed, length)
  local l_gain = floor(inst.gain * event.volume * (100 - math.max(0, inst.pan)) / 1500)
  local r_gain = floor(inst.gain * event.volume * (100 + math.min(0, inst.pan)) / 1500)
  local last_level = env.envelope(held - 1, length, attack, decay, inst.s, 0)
  local left, right, send = buffers[1], buffers[2], buffers[3]
  local send_gain = inst.send or 0
  for i = 0, math.min(length, limit - first) - 1 do
    local level
    if i < held then
      level = env.envelope(i, length, attack, decay, inst.s, 0)
    else
      level = floor(last_level * (length - i - 1) / release)
    end
    local sample = floor(next_sample(i) * level / Q)
    local at = first + i
    if at >= 0 then
      left[at] = left[at] + floor(sample * l_gain / Q)
      right[at] = right[at] + floor(sample * r_gain / Q)
      send[at] = send[at] + floor(sample * math.max(l_gain, r_gain) * send_gain / (Q * Q))
    end
  end
end

local function limit(sample)
  local magnitude = math.abs(sample)
  if magnitude <= 24576 then
    return sample
  end
  local value = 24576 + fx.clip(magnitude - 24576, 256, 4096)
  return sample < 0 and -value or value
end

function M.samples(track, excerpt, gain_override)
  local data, frames = track.data, track.samples
  local size = excerpt and math.min(track.offsets[4 * track.rows_per_bar] or frames, frames)
    or frames
  local loop = data.loop == "whole"
  local echo = data.echo
  local delay = echo and env.samples(echo.ms) or 1
  -- With feedback at most 1/2, 32 delays decay any int32 input to zero.
  -- Short checks warm just the tail needed by the echo and release envelopes.
  local warm = loop and (excerpt and math.min(frames, delay * 64 + 66150) or frames) or 0
  local count = warm + size
  local buffers = {}
  for i = 1, 3 do
    buffers[i] = ffi.new("int32_t[?]", count)
  end
  for number, name in ipairs(track.voices) do
    local inst = data.instruments[name]
    note_events(track, name, function(event, finish)
      local seed = event.first + number * 8191 + 1
      if loop then
        mix_note(buffers, inst, event, finish, warm - frames, count, seed)
      end
      mix_note(buffers, inst, event, finish, warm, count, seed)
    end)
  end
  local ring = ffi.new("int32_t[?]", delay * 2)
  local out = {}
  local master = gain_override or data.gain_q16
  local tail = env.samples(100)
  for i = 0, count - 1 do
    local l, r = buffers[1][i], buffers[2][i]
    if echo then
      local at = i % (delay * 2)
      local opposite = (at + delay) % (delay * 2)
      local a, b = ring[at], ring[opposite]
      local input = buffers[3][i]
      ring[at] = input + zero_toward(a * echo.feedback, Q)
      l = l + zero_toward(a * echo.mix, Q)
      r = r + zero_toward(b * echo.mix, Q)
    end
    if i >= warm then
      local edge = not loop and math.min(tail, frames - (i - warm) - 1) or tail
      local gain = floor(master * edge / tail)
      out[#out + 1] = limit(zero_toward(l * gain, 65536))
      out[#out + 1] = limit(zero_toward(r * gain, 65536))
    end
  end
  return out
end

return M
