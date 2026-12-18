local config = require("config.music")
local wav = require("tools.audio_lib.wav")
local frozen = require("tools.lib.frozen")

local function loop_stream(track)
  local stream = love.audio.newSource(track.path, "stream")
  local seek = track.samples - 2205
  stream:setLooping(true)
  stream:seek(seek, "samples")
  assert(stream:tell("samples") == seek, track.id .. " near-end seek")
  assert(stream:play())
  local deadline = love.timer.getTime() + 1
  repeat
    love.timer.sleep(0.01)
  until stream:tell("samples") < seek or love.timer.getTime() > deadline
  assert(stream:tell("samples") < seek and stream:isPlaying(), track.id .. " failed to wrap")
  stream:stop()
  stream:release()
end

return function(out, exercise_streams)
  for _, track in ipairs(config.order) do
    local sound = love.sound.newSoundData(track.path)
    assert(sound:getSampleCount() == track.samples, track.id .. " decoded length")
    assert(
      sound:getSampleRate() == 44100 and sound:getChannelCount() == 2 and sound:getBitDepth() == 16,
      track.id .. " decoded format"
    )
    local bytes = wav.from_pcm(sound:getString(), 2)
    assert(wav.validate(bytes, 2) == track.samples)
    local file = assert(frozen.open_write(out .. "/" .. track.id .. ".wav"))
    assert(file:write(bytes))
    assert(file:close())
    if exercise_streams and track.bar_frames then
      local decoder = love.sound.newDecoder(track.path)
      for _, frame in ipairs(track.bar_frames) do
        assert(decoder:seek((frame + 0.125) / 44100) ~= false, "decoder seek failed")
        local block = assert(decoder:decode())
        for i = 0, 7 do
          for channel = 1, 2 do
            assert(
              block:getSample(i, channel) == sound:getSample(frame + i, channel),
              ("%s decoder seek differs from full decode at %d"):format(track.id, frame)
            )
          end
        end
        block:release()
      end
      decoder:release()
      loop_stream(track)
    end
    sound:release()
    print(
      ("%s: LÖVE decoded %d stereo frames, %d bar seeks"):format(
        track.id,
        track.samples,
        exercise_streams and #(track.bar_frames or {}) or 0
      )
    )
  end
end
