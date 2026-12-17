local loud = require("tools.audio_lib.loudness")
local M = {}

function M.seam(samples)
  local steps = {}
  local width = math.min(#samples / 2 - 1, 1200)
  for ch = 1, 2 do
    for i = 1, width do
      local first = 2 * (i - 1) + ch
      local last = #samples - 2 * i - 2 + ch
      steps[#steps + 1] = math.abs(samples[first] - samples[first + 2])
      steps[#steps + 1] = math.abs(samples[last] - samples[last + 2])
    end
  end
  table.sort(steps)
  local step =
    math.max(math.abs(samples[1] - samples[#samples - 1]), math.abs(samples[2] - samples[#samples]))
  local p99 = steps[math.ceil(#steps * 0.99)]
  assert(
    step <= math.max(128, p99 + 64),
    ("loop boundary step %d exceeds nearby step p99 %d"):format(step, p99)
  )
  return step, p99
end

function M.track(id, samples, loop)
  local stats = loud.measure(samples, 2)
  local target = id == "fanfare_complete" and -17 or -19
  assert(
    math.abs(stats.integrated - target) <= 1,
    ("%s: %.2f LUFS-I, target %d"):format(id, stats.integrated, target)
  )
  assert(
    stats.peak <= -1 and stats.true_peak <= -0.5,
    ("%s: peak %.2f dBFS, estimate %.2f dBTP"):format(id, stats.peak, stats.true_peak)
  )
  if loop then
    stats.step, stats.p99 = M.seam(samples)
  end
  return stats
end

return M
