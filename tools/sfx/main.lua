local render = require("tools.sfx.render")
local config = require("config.audio")
local wav = require("tools.audio_lib.wav")
local loudness = require("tools.audio_lib.loudness")
local fs = require("tools.lib.fs")

local check, selected = false, {}
for _, flag in ipairs(arg) do
  if flag == "--check" then
    check = true
  else
    assert(config.cues[flag], "unknown SFX cue: " .. flag)
    selected[flag] = true
  end
end
local all = next(selected) == nil
local cues, files, bytes_total = 0, 0, 0
for _, id in ipairs(config.order) do
  if all or selected[id] then
    cues = cues + 1
    local recipe = render.load(id)
    for variant = 1, #recipe.variants do
      local samples = render.samples(recipe, variant)
      local bytes = wav.encode(samples, 1)
      local path = config.asset(id, variant)
      local report = loudness.measure(samples, 1)
      local target = config.cues[id].target
      assert(
        math.abs(report.momentary - target) <= 1.5,
        ("%s: %.2f LUFS-M, target %g"):format(path, report.momentary, target)
      )
      assert(report.peak <= -1, ("%s: %.2f dBFS exceeds ceiling"):format(path, report.peak))
      if recipe.loop then
        local boundary = math.abs(samples[1] - samples[#samples])
        local worst = 0
        for i = 2, #samples do
          worst = math.max(worst, math.abs(samples[i] - samples[i - 1]))
        end
        assert(boundary <= worst and boundary < 180, "tread loop seam transient")
      end
      if check then
        assert(fs.read(path) == bytes, "synthesis mismatch: " .. path)
      else
        local output = assert(io.open(path, "wb"))
        assert(output:write(bytes))
        assert(output:close())
      end
      files, bytes_total = files + 1, bytes_total + #bytes
    end
  end
end
if all then
  assert(cues == 39 and files == 64, "approved SFX inventory mismatch")
  assert(#fs.list_files("art/audio/sfx", "%.lua$") == cues, "unexpected SFX recipes")
  assert(#fs.list_files("assets/audio/sfx", "%.wav$") == files, "unexpected SFX assets")
end
local summary = ("audio-check: %d cues, %d WAVs, %d bytes"):format(cues, files, bytes_total)
print(summary .. ", format, LUFS-M, sample peaks and loop seam passed")
