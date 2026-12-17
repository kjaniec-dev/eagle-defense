local frozen = require("tools.lib.frozen")
local osc = require("tools.audio_lib.osc")
local wav = require("tools.audio_lib.wav")

local pcm = {}
for i = 0, 66149 do
  for _, hz in ipairs({ 440, 659 }) do
    pcm[#pcm + 1] = math.floor(
      osc.sine(math.floor(i * hz * osc.phase / wav.rate) % osc.phase) / 5
        + osc.sine(math.floor(i * 83 * osc.phase / wav.rate) % osc.phase) / 12
    )
  end
end
local output = assert(frozen.open_write(assert(arg[1])))
assert(output:write(wav.encode(pcm, 2)))
assert(output:close())
