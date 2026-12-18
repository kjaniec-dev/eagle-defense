local data = require("tools.audio_lib.tables")
local M = {}

function M.clip(x, drive, ceiling)
  local index = math.min(1023, math.floor(math.abs(x) * drive * 1023 / (32768 * 256 * 4)))
  local value = math.floor(data.clip[index + 1] * ceiling / 32768)
  return x < 0 and -value or value
end

function M.echo(samples, delay, feedback)
  for i = delay + 1, #samples do
    samples[i] = samples[i] + math.floor(samples[i - delay] * feedback / 32768)
  end
end

return M
