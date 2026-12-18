local M = { rate = 44100 }

local function le(value, bytes)
  local chars = {}
  for i = 1, bytes do
    chars[i] = string.char(value % 256)
    value = math.floor(value / 256)
  end
  return table.concat(chars)
end

local function uint(bytes, first, size)
  local value = 0
  for i = size - 1, 0, -1 do
    value = value * 256 + bytes:byte(first + i)
  end
  return value
end

function M.from_pcm(pcm, channels)
  local size = #pcm
  assert(size % (channels * 2) == 0, "partial PCM frame")
  return "RIFF"
    .. le(size + 36, 4)
    .. "WAVEfmt "
    .. le(16, 4)
    .. le(1, 2)
    .. le(channels, 2)
    .. le(M.rate, 4)
    .. le(M.rate * 2 * channels, 4)
    .. le(channels * 2, 2)
    .. le(16, 2)
    .. "data"
    .. le(size, 4)
    .. pcm
end

function M.encode(samples, channels)
  local pcm = {}
  for i, s in ipairs(samples) do
    assert(s == math.floor(s) and s >= -32768 and s <= 32767, "PCM sample out of range")
    pcm[i] = string.char(s % 256, math.floor(s / 256) % 256)
  end
  return M.from_pcm(table.concat(pcm), channels)
end

function M.validate(bytes, channels)
  if
    #bytes < 44
    or bytes:sub(1, 4) ~= "RIFF"
    or bytes:sub(9, 16) ~= "WAVEfmt "
    or uint(bytes, 5, 4) ~= #bytes - 8
    or uint(bytes, 17, 4) ~= 16
    or uint(bytes, 21, 2) ~= 1
    or uint(bytes, 23, 2) ~= channels
    or uint(bytes, 25, 4) ~= M.rate
    or uint(bytes, 29, 4) ~= M.rate * 2 * channels
    or uint(bytes, 33, 2) ~= 2 * channels
    or uint(bytes, 35, 2) ~= 16
    or bytes:sub(37, 40) ~= "data"
    or uint(bytes, 41, 4) ~= #bytes - 44
    or (#bytes - 44) % (2 * channels) ~= 0
    or #bytes == 44
  then
    return nil, "invalid PCM 16-bit 44.1 kHz WAV"
  end
  return (#bytes - 44) / (2 * channels)
end

function M.decode(bytes, channels)
  assert(M.validate(bytes, channels))
  local samples = {}
  for i = 45, #bytes, 2 do
    local s = uint(bytes, i, 2)
    samples[#samples + 1] = s < 32768 and s or s - 65536
  end
  return samples
end

return M
